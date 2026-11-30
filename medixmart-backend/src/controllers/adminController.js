/**
 * Administration Controller.
 * Provides Admin-only user CRUD, last-admin lockout protection,
 * pharmacy system settings management, and sanitized audit logging.
 */
const bcrypt = require('bcrypt');
const db = require('../config/db');
const { successResponse } = require('../utils/response');
const { ValidationError, NotFoundError, ForbiddenError, ConflictError } = require('../utils/errors');

const BCRYPT_SALT_ROUNDS = 10;

/**
 * Helper: Record an administrative action in admin_audit_logs.
 * Explicitly strips any password/secret fields before persisting.
 */
const recordAuditLog = async (clientOrDb, { actorUserId, action, targetType, targetId = null, details = {}, ipAddress = null }) => {
  const sanitized = { ...details };
  delete sanitized.password;
  delete sanitized.password_hash;
  delete sanitized.token;
  delete sanitized.jwt;
  delete sanitized.secret;

  await clientOrDb.query(
    `INSERT INTO admin_audit_logs (actor_user_id, action, target_type, target_id, details, ip_address)
     VALUES ($1, $2, $3, $4, $5::jsonb, $6)`,
    [actorUserId, action, targetType, targetId, JSON.stringify(sanitized), ipAddress]
  );
};

/**
 * Helper: Verify that disabling or demoting targetUser will not leave 0 active admins.
 */
const assertNotLastActiveAdmin = async (executor, targetUser, nextRole, nextIsActive) => {
  const wasUsableAdmin = targetUser.role === 'admin' && targetUser.is_active === true;
  const remainsUsableAdmin = nextRole === 'admin' && nextIsActive === true;

  if (wasUsableAdmin && !remainsUsableAdmin) {
    const countRes = await executor.query(
      `SELECT COUNT(*)::int AS count
       FROM users
       WHERE role = 'admin' AND is_active = TRUE AND id != $1`,
      [targetUser.id]
    );
    if (countRes.rows[0].count === 0) {
      throw new ForbiddenError(
        'Cannot disable or demote the last remaining active Administrator account. Self-lockout prevented.',
        'AUTH_LAST_ADMIN_PROTECTED'
      );
    }
  }
};

/**
 * GET /api/admin/users
 */
const listUsers = async (req, res) => {
  const result = await db.query(
    `SELECT id, username, role, is_active, token_version, password_changed_at, created_at, updated_at
     FROM users
     ORDER BY id ASC`
  );
  return successResponse(res, { users: result.rows }, { total: result.rows.length }, 200);
};

/**
 * POST /api/admin/users
 */
const createUser = async (req, res) => {
  const { username, password, role, is_active = true } = req.body;

  if (!username || typeof username !== 'string' || username.trim().length < 3) {
    throw new ValidationError('Username is required and must be at least 3 characters.');
  }
  if (!password || typeof password !== 'string' || password.length < 8) {
    throw new ValidationError('Password is required and must be at least 8 characters.');
  }
  if (!['admin', 'pharmacist'].includes(role)) {
    throw new ValidationError('Role must be either "admin" or "pharmacist".');
  }
  if (typeof is_active !== 'boolean') {
    throw new ValidationError('Field "is_active" must be a boolean.');
  }

  const normalizedUsername = username.trim();
  const passwordHash = await bcrypt.hash(password, BCRYPT_SALT_ROUNDS);

  const client = await db.getClient();
  try {
    await client.query('BEGIN');

    const insertRes = await client.query(
      `INSERT INTO users (username, password_hash, role, is_active)
       VALUES ($1, $2, $3, $4)
       RETURNING id, username, role, is_active, token_version, created_at, updated_at`,
      [normalizedUsername, passwordHash, role, is_active]
    );
    const createdUser = insertRes.rows[0];

    await recordAuditLog(client, {
      actorUserId: req.user.id,
      action: 'USER_CREATED',
      targetType: 'users',
      targetId: createdUser.id,
      details: { username: createdUser.username, role: createdUser.role, is_active: createdUser.is_active },
      ipAddress: req.ip
    });

    await client.query('COMMIT');
    return successResponse(res, { message: 'User created successfully.', user: createdUser }, {}, 201);
  } catch (err) {
    await client.query('ROLLBACK');
    if (err.code === '23505') {
      throw new ConflictError(`Username '${normalizedUsername}' already exists.`);
    }
    throw err;
  } finally {
    client.release();
  }
};

/**
 * PUT /api/admin/users/:id
 */
const updateUser = async (req, res) => {
  const userId = parseInt(req.params.id, 10);
  if (isNaN(userId)) {
    throw new ValidationError('Invalid user ID parameter.');
  }

  const { username, role, is_active, password } = req.body;

  if (username !== undefined && (typeof username !== 'string' || username.trim().length < 3)) {
    throw new ValidationError('Username must be at least 3 characters.');
  }
  if (role !== undefined && !['admin', 'pharmacist'].includes(role)) {
    throw new ValidationError('Role must be either "admin" or "pharmacist".');
  }
  if (is_active !== undefined && typeof is_active !== 'boolean') {
    throw new ValidationError('Field "is_active" must be a boolean.');
  }
  if (password !== undefined && (typeof password !== 'string' || password.length < 8)) {
    throw new ValidationError('Password must be at least 8 characters.');
  }

  const client = await db.getClient();
  try {
    await client.query('BEGIN');

    const existingRes = await client.query(
      'SELECT id, username, role, is_active, token_version FROM users WHERE id = $1 FOR UPDATE',
      [userId]
    );
    if (existingRes.rows.length === 0) {
      throw new NotFoundError(`User with ID ${userId} was not found.`);
    }

    const current = existingRes.rows[0];
    const nextUsername = username !== undefined ? username.trim() : current.username;
    const nextRole = role !== undefined ? role : current.role;
    const nextIsActive = is_active !== undefined ? is_active : current.is_active;

    await assertNotLastActiveAdmin(client, current, nextRole, nextIsActive);

    const passwordChanged = password !== undefined;
    const securityChanged = passwordChanged || nextRole !== current.role || nextIsActive !== current.is_active;
    const nextTokenVersion = securityChanged ? current.token_version + 1 : current.token_version;

    let updateRes;
    if (passwordChanged) {
      const newHash = await bcrypt.hash(password, BCRYPT_SALT_ROUNDS);
      updateRes = await client.query(
        `UPDATE users
         SET username = $1,
             role = $2,
             is_active = $3,
             password_hash = $4,
             password_changed_at = CURRENT_TIMESTAMP,
             token_version = $5,
             updated_at = CURRENT_TIMESTAMP
         WHERE id = $6
         RETURNING id, username, role, is_active, token_version, password_changed_at, updated_at`,
        [nextUsername, nextRole, nextIsActive, newHash, nextTokenVersion, userId]
      );
    } else {
      updateRes = await client.query(
        `UPDATE users
         SET username = $1,
             role = $2,
             is_active = $3,
             token_version = $4,
             updated_at = CURRENT_TIMESTAMP
         WHERE id = $5
         RETURNING id, username, role, is_active, token_version, password_changed_at, updated_at`,
        [nextUsername, nextRole, nextIsActive, nextTokenVersion, userId]
      );
    }

    const updatedUser = updateRes.rows[0];

    await recordAuditLog(client, {
      actorUserId: req.user.id,
      action: 'USER_UPDATED',
      targetType: 'users',
      targetId: userId,
      details: {
        username: updatedUser.username,
        role: updatedUser.role,
        is_active: updatedUser.is_active,
        password_reset: passwordChanged
      },
      ipAddress: req.ip
    });

    await client.query('COMMIT');
    return successResponse(res, { message: 'User updated successfully.', user: updatedUser }, {}, 200);
  } catch (err) {
    await client.query('ROLLBACK');
    if (err.code === '23505') {
      throw new ConflictError(`Username '${username.trim()}' already exists.`);
    }
    throw err;
  } finally {
    client.release();
  }
};

/**
 * PATCH /api/admin/users/:id/disable
 */
const disableUser = async (req, res) => {
  const userId = parseInt(req.params.id, 10);
  if (isNaN(userId)) {
    throw new ValidationError('Invalid user ID parameter.');
  }

  const client = await db.getClient();
  try {
    await client.query('BEGIN');

    const existingRes = await client.query(
      'SELECT id, username, role, is_active FROM users WHERE id = $1 FOR UPDATE',
      [userId]
    );
    if (existingRes.rows.length === 0) {
      throw new NotFoundError(`User with ID ${userId} was not found.`);
    }

    const targetUser = existingRes.rows[0];
    await assertNotLastActiveAdmin(client, targetUser, targetUser.role, false);

    const updateRes = await client.query(
      `UPDATE users
       SET is_active = FALSE,
           token_version = token_version + 1,
           updated_at = CURRENT_TIMESTAMP
       WHERE id = $1
       RETURNING id, username, role, is_active, token_version, updated_at`,
      [userId]
    );

    const disabledUser = updateRes.rows[0];

    await recordAuditLog(client, {
      actorUserId: req.user.id,
      action: 'USER_DISABLED',
      targetType: 'users',
      targetId: userId,
      details: { username: disabledUser.username, role: disabledUser.role },
      ipAddress: req.ip
    });

    await client.query('COMMIT');
    return successResponse(res, { message: 'User account disabled successfully.', user: disabledUser }, {}, 200);
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
};

/**
 * GET /api/admin/settings
 */
const getSettings = async (req, res) => {
  const result = await db.query(
    `SELECT id, pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_email,
            license_number, default_reorder_level, expiry_alert_months, currency_code,
            updated_by, updated_at
     FROM pharmacy_settings
     WHERE id = 1`
  );
  return successResponse(res, { settings: result.rows[0] }, {}, 200);
};

/**
 * PUT /api/admin/settings
 */
const updateSettings = async (req, res) => {
  const {
    pharmacy_name,
    pharmacy_address,
    pharmacy_phone,
    pharmacy_email,
    license_number,
    default_reorder_level,
    expiry_alert_months,
    currency_code
  } = req.body;

  if (pharmacy_name !== undefined && (typeof pharmacy_name !== 'string' || pharmacy_name.trim().length === 0)) {
    throw new ValidationError('pharmacy_name cannot be empty.');
  }
  if (default_reorder_level !== undefined && (!Number.isInteger(default_reorder_level) || default_reorder_level < 0)) {
    throw new ValidationError('default_reorder_level must be a non-negative integer.');
  }
  if (expiry_alert_months !== undefined && (!Number.isInteger(expiry_alert_months) || expiry_alert_months < 1 || expiry_alert_months > 36)) {
    throw new ValidationError('expiry_alert_months must be an integer between 1 and 36.');
  }

  const client = await db.getClient();
  try {
    await client.query('BEGIN');

    const currentRes = await client.query('SELECT * FROM pharmacy_settings WHERE id = 1 FOR UPDATE');
    const current = currentRes.rows[0];

    const updatedRes = await client.query(
      `UPDATE pharmacy_settings
       SET pharmacy_name = $1,
           pharmacy_address = $2,
           pharmacy_phone = $3,
           pharmacy_email = $4,
           license_number = $5,
           default_reorder_level = $6,
           expiry_alert_months = $7,
           currency_code = $8,
           updated_by = $9,
           updated_at = CURRENT_TIMESTAMP
       WHERE id = 1
       RETURNING id, pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_email,
                 license_number, default_reorder_level, expiry_alert_months, currency_code,
                 updated_by, updated_at`,
      [
        pharmacy_name !== undefined ? pharmacy_name.trim() : current.pharmacy_name,
        pharmacy_address !== undefined ? pharmacy_address : current.pharmacy_address,
        pharmacy_phone !== undefined ? pharmacy_phone : current.pharmacy_phone,
        pharmacy_email !== undefined ? pharmacy_email : current.pharmacy_email,
        license_number !== undefined ? license_number : current.license_number,
        default_reorder_level !== undefined ? default_reorder_level : current.default_reorder_level,
        expiry_alert_months !== undefined ? expiry_alert_months : current.expiry_alert_months,
        currency_code !== undefined ? currency_code : current.currency_code,
        req.user.id
      ]
    );

    const updatedSettings = updatedRes.rows[0];

    await recordAuditLog(client, {
      actorUserId: req.user.id,
      action: 'SETTINGS_UPDATED',
      targetType: 'pharmacy_settings',
      targetId: 1,
      details: {
        pharmacy_name: updatedSettings.pharmacy_name,
        default_reorder_level: updatedSettings.default_reorder_level,
        expiry_alert_months: updatedSettings.expiry_alert_months,
        currency_code: updatedSettings.currency_code
      },
      ipAddress: req.ip
    });

    await client.query('COMMIT');
    return successResponse(res, { message: 'Pharmacy settings updated successfully.', settings: updatedSettings }, {}, 200);
  } catch (err) {
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
};

/**
 * GET /api/admin/audit-logs
 */
const listAuditLogs = async (req, res) => {
  const limit = Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 25));
  const result = await db.query(
    `SELECT l.id, l.actor_user_id, u.username AS actor_username, l.action,
            l.target_type, l.target_id, l.details, l.ip_address, l.created_at
     FROM admin_audit_logs l
     LEFT JOIN users u ON l.actor_user_id = u.id
     ORDER BY l.created_at DESC, l.id DESC
     LIMIT $1`,
    [limit]
  );
  return successResponse(res, { logs: result.rows }, { total: result.rows.length }, 200);
};

module.exports = {
  listUsers,
  createUser,
  updateUser,
  disableUser,
  getSettings,
  updateSettings,
  listAuditLogs
};

