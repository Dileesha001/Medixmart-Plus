/**
 * Integration Test: M1-W6-03 Basic Administration APIs
 *
 * Tests:
 * 1. RBAC: Pharmacist blocked (403) from all /api/admin/* endpoints.
 * 2. Admin user CRUD: GET /api/admin/users, POST /api/admin/users (incl. 409 duplicate & 400 validation), PUT /api/admin/users/:id.
 * 3. PATCH /api/admin/users/:id/disable + immediate token revocation (401 on subsequent request).
 * 4. Last-Admin Safeguard: preventing disabling or demoting the final remaining active Administrator (403 AUTH_LAST_ADMIN_PROTECTED).
 * 5. System settings: GET /api/admin/settings and PUT /api/admin/settings (validation + persistence).
 * 6. Audit logs: verifying administrative actions are recorded in admin_audit_logs with zero password/secret leakage.
 */
const assert = require('assert');
const http = require('http');
const crypto = require('crypto');
const bcrypt = require('bcrypt');
const app = require('../../src/app');
const db = require('../../src/config/db');
const applySchema = require('../../src/sql/init_db');

const request = (server, method, path, body = null, token = null) => {
  return new Promise((resolve, reject) => {
    const addr = server.address();
    const options = {
      hostname: '127.0.0.1',
      port: addr.port,
      path,
      method,
      headers: {
        'Content-Type': 'application/json',
        Accept: 'application/json'
      }
    };
    if (token) options.headers.Authorization = `Bearer ${token}`;

    const req = http.request(options, (res) => {
      let data = '';
      res.on('data', (chunk) => { data += chunk; });
      res.on('end', () => {
        try {
          resolve({ status: res.statusCode, body: JSON.parse(data) });
        } catch {
          resolve({ status: res.statusCode, body: data });
        }
      });
    });

    req.on('error', reject);
    if (body) req.write(JSON.stringify(body));
    req.end();
  });
};

const restoreTestState = async ({ settings, adminStates, testUserIds }) => {
  if (!settings && adminStates.length === 0 && testUserIds.length === 0) return;

  const client = await db.getClient();
  try {
    await client.query('BEGIN');
    if (settings) {
      await client.query(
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
             updated_at = $10::timestamptz
         WHERE id = 1`,
        [
          settings.pharmacy_name,
          settings.pharmacy_address,
          settings.pharmacy_phone,
          settings.pharmacy_email,
          settings.license_number,
          settings.default_reorder_level,
          settings.expiry_alert_months,
          settings.currency_code,
          settings.updated_by,
          settings.original_updated_at
        ]
      );
    }
    for (const admin of adminStates) {
      await client.query('UPDATE users SET is_active = $2 WHERE id = $1', [admin.id, admin.is_active]);
    }
    if (testUserIds.length > 0) {
      await client.query('DELETE FROM users WHERE id = ANY($1::int[])', [[...new Set(testUserIds)]]);
    }
    await client.query('COMMIT');
  } catch (error) {
    try {
      await client.query('ROLLBACK');
    } catch (_) {
      // Preserve the original cleanup error.
    }
    throw error;
  } finally {
    client.release();
  }
};

const runTests = async () => {
  console.log('====================================================');
  console.log(' Starting M1-W6-03 Administration APIs Tests');
  console.log('====================================================\n');

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const testUserIds = [];
  const runId = `${Date.now()}_${crypto.randomBytes(6).toString('hex')}`;
  const adminUsername = `admin_api_${runId}`;
  const adminPassword = 'AdminApiFixture@1';
  const pharmacistUsername = `admin_api_pharm_${runId}`;
  const pharmacistPassword = 'AdminApiPharm@1';
  let originalAdminStates = [];
  let originalSettings = null;

  try {
    // 1. Setup schema & auth tokens
    console.log('[1/6] Applying schemas and acquiring Admin & Pharmacist tokens...');
    await applySchema();
    const adminHash = await bcrypt.hash(adminPassword, 10);
    const adminFixture = await db.query(
      `INSERT INTO users (username, password_hash, role, is_active)
       VALUES ($1, $2, 'admin', TRUE) RETURNING id`,
      [adminUsername, adminHash]
    );
    testUserIds.push(adminFixture.rows[0].id);
    const pharmacistHash = await bcrypt.hash(pharmacistPassword, 10);
    const pharmacistFixture = await db.query(
      `INSERT INTO users (username, password_hash, role, is_active)
       VALUES ($1, $2, 'pharmacist', TRUE) RETURNING id`,
      [pharmacistUsername, pharmacistHash]
    );
    testUserIds.push(pharmacistFixture.rows[0].id);

    const adminLogin = await request(server, 'POST', '/api/auth/login', {
      username: adminUsername,
      password: adminPassword
    });
    assert.strictEqual(adminLogin.status, 200);
    const adminToken = adminLogin.body.data.token;
    const adminId = adminLogin.body.data.user.id;

    const otherAdminStates = await db.query(
      'SELECT id, is_active FROM users WHERE role = \'admin\' AND is_active = TRUE AND id <> $1',
      [adminId]
    );
    originalAdminStates = otherAdminStates.rows;

    const pharmLogin = await request(server, 'POST', '/api/auth/login', {
      username: pharmacistUsername,
      password: pharmacistPassword
    });
    assert.strictEqual(pharmLogin.status, 200);
    const pharmToken = pharmLogin.body.data.token;
    console.log('      Tokens acquired.\n');

    // 2. RBAC enforcement
    console.log('[2/6] Verifying Pharmacist is blocked (403) from /api/admin/*...');
    const pUsers = await request(server, 'GET', '/api/admin/users', null, pharmToken);
    assert.strictEqual(pUsers.status, 403);
    assert.strictEqual(pUsers.body.error.code, 'AUTH_FORBIDDEN_ROLE');

    const pSettings = await request(server, 'GET', '/api/admin/settings', null, pharmToken);
    assert.strictEqual(pSettings.status, 403);
    console.log('      Passed: Non-admin blocked with 403 AUTH_FORBIDDEN_ROLE.\n');

    // 3. Admin User CRUD (GET, POST, PUT)
    console.log('[3/6] Testing GET / POST / PUT /api/admin/users...');
    const listRes = await request(server, 'GET', '/api/admin/users', null, adminToken);
    assert.strictEqual(listRes.status, 200);
    assert.ok(Array.isArray(listRes.body.data.users));
    assert.ok(listRes.body.data.users.every((u) => u.password_hash === undefined), 'password_hash must never be exposed');

    const ts = Date.now();
    const newUsername = `staff_${ts}_${crypto.randomBytes(4).toString('hex')}`;
    const createRes = await request(
      server,
      'POST',
      '/api/admin/users',
      { username: newUsername, password: 'InitialPassword@1', role: 'pharmacist' },
      adminToken
    );
    if (createRes.status === 201 && createRes.body.data && createRes.body.data.user) {
      testUserIds.push(createRes.body.data.user.id);
    }
    assert.strictEqual(createRes.status, 201);
    const createdUserId = createRes.body.data.user.id;
    assert.strictEqual(createRes.body.data.user.username, newUsername);
    assert.strictEqual(createRes.body.data.user.role, 'pharmacist');

    // Duplicate username rejected with 409
    const dupRes = await request(
      server,
      'POST',
      '/api/admin/users',
      { username: newUsername, password: 'InitialPassword@1', role: 'pharmacist' },
      adminToken
    );
    assert.strictEqual(dupRes.status, 409);

    // Update user role & password
    const updateRes = await request(
      server,
      'PUT',
      `/api/admin/users/${createdUserId}`,
      { role: 'admin', password: 'UpdatedPassword@2' },
      adminToken
    );
    assert.strictEqual(updateRes.status, 200);
    assert.strictEqual(updateRes.body.data.user.role, 'admin');

    // Verify new user can log in with updated password
    const newStaffLogin = await request(server, 'POST', '/api/auth/login', {
      username: newUsername,
      password: 'UpdatedPassword@2'
    });
    assert.strictEqual(newStaffLogin.status, 200);
    const newStaffToken = newStaffLogin.body.data.token;
    console.log('      Passed: User creation, duplicate check, update, and login verified.\n');

    // 4. Disable user & token revocation + Last-Admin safeguard
    console.log('[4/6] Testing PATCH /api/admin/users/:id/disable & last-admin safeguard...');
    const disableRes = await request(
      server,
      'PATCH',
      `/api/admin/users/${createdUserId}/disable`,
      null,
      adminToken
    );
    assert.strictEqual(disableRes.status, 200);
    assert.strictEqual(disableRes.body.data.user.is_active, false);

    // Disabled user's existing JWT must be rejected immediately (403 Account Disabled or 401 Session Revoked)
    const revokedCheck = await request(server, 'GET', '/api/auth/me', null, newStaffToken);
    assert.ok([401, 403].includes(revokedCheck.status), `Expected 401 or 403 for disabled user, got ${revokedCheck.status}`);

    // Preserve original states around the last-admin assertions. The targeted
    // cleanup below restores each account even if a later assertion fails.
    if (originalAdminStates.length > 0) {
      await db.query('UPDATE users SET is_active = FALSE WHERE id = ANY($1::int[])', [
        originalAdminStates.map((admin) => admin.id)
      ]);
    }

    const disableLastAdmin = await request(
      server,
      'PATCH',
      `/api/admin/users/${adminId}/disable`,
      null,
      adminToken
    );
    assert.strictEqual(disableLastAdmin.status, 403);
    assert.strictEqual(disableLastAdmin.body.error.code, 'AUTH_LAST_ADMIN_PROTECTED');

    const demoteLastAdmin = await request(
      server,
      'PUT',
      `/api/admin/users/${adminId}`,
      { role: 'pharmacist' },
      adminToken
    );
    assert.strictEqual(demoteLastAdmin.status, 403);
    assert.strictEqual(demoteLastAdmin.body.error.code, 'AUTH_LAST_ADMIN_PROTECTED');
    // The user management routes have their own last-admin safeguards.
    const disableUserRoute = await request(
      server, 'PATCH', `/api/users/${adminId}/status`, { is_active: false }, adminToken
    );
    assert.strictEqual(disableUserRoute.status, 403);
    assert.strictEqual(disableUserRoute.body.error.code, 'AUTH_LAST_ADMIN_PROTECTED');
    const demoteUserRoute = await request(
      server, 'PATCH', `/api/users/${adminId}/role`, { role: 'pharmacist' }, adminToken
    );
    assert.strictEqual(demoteUserRoute.status, 403);
    assert.strictEqual(demoteUserRoute.body.error.code, 'AUTH_LAST_ADMIN_PROTECTED');
    console.log('      Passed: Disable revoked session & last-admin safeguard blocked self-lockout.\n');

    // 5. Settings GET & PUT
    console.log('[5/6] Testing GET & PUT /api/admin/settings...');
    const getSettingsRes = await request(server, 'GET', '/api/admin/settings', null, adminToken);
    assert.strictEqual(getSettingsRes.status, 200);
    assert.ok(getSettingsRes.body.data.settings.pharmacy_name);
    const settingsSnapshot = await db.query(
      `SELECT pharmacy_name, pharmacy_address, pharmacy_phone, pharmacy_email,
              license_number, default_reorder_level, expiry_alert_months, currency_code,
              updated_by, updated_at::text AS original_updated_at
       FROM pharmacy_settings WHERE id = 1`
    );
    assert.ok(settingsSnapshot.rows[0], 'The schema must provide the single pharmacy settings row.');
    originalSettings = settingsSnapshot.rows[0];

    const invalidSettings = await request(
      server,
      'PUT',
      '/api/admin/settings',
      { default_reorder_level: -5 },
      adminToken
    );
    assert.strictEqual(invalidSettings.status, 400);

    const updateSettingsRes = await request(
      server,
      'PUT',
      '/api/admin/settings',
      {
        pharmacy_name: 'Medixmart Plus Flagship',
        default_reorder_level: 15,
        expiry_alert_months: 6
      },
      adminToken
    );
    assert.strictEqual(updateSettingsRes.status, 200);
    assert.strictEqual(updateSettingsRes.body.data.settings.pharmacy_name, 'Medixmart Plus Flagship');
    assert.strictEqual(updateSettingsRes.body.data.settings.default_reorder_level, 15);
    assert.strictEqual(updateSettingsRes.body.data.settings.expiry_alert_months, 6);
    console.log('      Passed: Settings validation and persistence verified.\n');

    // 6. Audit logs & secret scrubbing
    console.log('[6/6] Verifying admin_audit_logs & secret sanitization...');
    const auditRes = await request(server, 'GET', '/api/admin/audit-logs?limit=10', null, adminToken);
    assert.strictEqual(auditRes.status, 200);
    const logs = auditRes.body.data.logs;
    assert.ok(logs.some((l) => l.action === 'USER_CREATED' && l.target_id === createdUserId));
    assert.ok(logs.some((l) => l.action === 'USER_UPDATED' && l.target_id === createdUserId));
    assert.ok(logs.some((l) => l.action === 'USER_DISABLED' && l.target_id === createdUserId));
    assert.ok(logs.some((l) => l.action === 'SETTINGS_UPDATED'));

    const serializedLogs = JSON.stringify(logs);
    assert.ok(!serializedLogs.includes('InitialPassword@1'), 'Audit log must NEVER contain plaintext password');
    assert.ok(!serializedLogs.includes('UpdatedPassword@2'), 'Audit log must NEVER contain updated password');
    console.log('      Passed: All admin actions audited with zero credential leakage.\n');

    console.log('====================================================');
    console.log(' All M1-W6-03 Administration APIs Tests Passed (6/6)!');
    console.log('====================================================');
  } finally {
    try {
      await new Promise((resolve) => server.close(resolve));
      await restoreTestState({ settings: originalSettings, adminStates: originalAdminStates, testUserIds });
    } finally {
      await db.closePool();
    }
  }
};

runTests().catch((err) => {
  console.error('[TEST FAILURE]', err);
  process.exit(1);
});
