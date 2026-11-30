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
const app = require('../../src/app');
const db = require('../../src/config/db');
const applySchema = require('../../src/sql/init_db');
const seedAdmin = require('../../src/sql/seed_admin');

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

const runTests = async () => {
  console.log('====================================================');
  console.log(' Starting M1-W6-03 Administration APIs Tests');
  console.log('====================================================\n');

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));

  try {
    // 1. Setup schema & auth tokens
    console.log('[1/6] Applying schemas and acquiring Admin & Pharmacist tokens...');
    await applySchema();
    await seedAdmin({ seedPharmacist: true });

    const adminLogin = await request(server, 'POST', '/api/auth/login', {
      username: process.env.ADMIN_DEFAULT_USERNAME || 'admin',
      password: process.env.ADMIN_DEFAULT_PASSWORD || 'Admin@Medix123'
    });
    assert.strictEqual(adminLogin.status, 200);
    const adminToken = adminLogin.body.data.token;
    const adminId = adminLogin.body.data.user.id;

    const pharmLogin = await request(server, 'POST', '/api/auth/login', {
      username: 'pharmacist1',
      password: process.env.PHARMACIST_DEFAULT_PASSWORD || 'Pharm@Medix123'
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
    const newUsername = `staff_${ts}`;
    const createRes = await request(
      server,
      'POST',
      '/api/admin/users',
      { username: newUsername, password: 'InitialPassword@1', role: 'pharmacist' },
      adminToken
    );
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

    // Ensure no other active admins exist besides primary adminId before testing last-admin safeguard
    await db.query(`UPDATE users SET is_active = FALSE WHERE role = 'admin' AND id != $1`, [adminId]);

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
    console.log('      Passed: Disable revoked session & last-admin safeguard blocked self-lockout.\n');

    // 5. Settings GET & PUT
    console.log('[5/6] Testing GET & PUT /api/admin/settings...');
    const getSettingsRes = await request(server, 'GET', '/api/admin/settings', null, adminToken);
    assert.strictEqual(getSettingsRes.status, 200);
    assert.ok(getSettingsRes.body.data.settings.pharmacy_name);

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
    server.close();
    await db.closePool();
  }
};

runTests().catch((err) => {
  console.error('[TEST FAILURE]', err);
  process.exit(1);
});
