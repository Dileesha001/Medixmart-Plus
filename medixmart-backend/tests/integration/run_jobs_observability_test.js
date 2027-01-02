/**
 * Integration Test: M1-W6-02 Scheduled Jobs, Observability, Prod Guard & Graceful Shutdown
 *
 * Tests:
 * 1. GET /api/jobs/status RBAC (Pharmacist 403, Admin 200) and live job telemetry.
 * 2. job_execution_logs persistence when expiryJob.triggerNow() executes.
 * 3. Production-mode guard (/api/test/* blocked with 403 DEV_ENDPOINT_DISABLED when NODE_ENV=production).
 * 4. Database-level duplicate birthday greeting prevention (uq_customer_message_per_day).
 * 5. Graceful shutdown sequence (stops cron jobs, drains HTTP & jobs, closes pool cleanly).
 */
const assert = require('assert');
const http = require('http');
const crypto = require('crypto');
const bcrypt = require('bcrypt');
const app = require('../../src/app');
const db = require('../../src/config/db');
const config = require('../../src/config/environment');
const applySchema = require('../../src/sql/init_db');
const assertIntegrationDatabase = require('./helpers/databaseSafety');
const expiryJob = require('../../src/jobs/expiryJob');
const jobManager = require('../../src/jobs');

const cleanupFixtures = async ({ users, customers, messageLogs }) => {
  if (!users.length && !customers.length && !messageLogs.length) return;
  const client = await db.getClient();
  let discardClient;
  try {
    await client.query('BEGIN');
    await client.query('SELECT id FROM users WHERE id = ANY($1::int[]) FOR UPDATE', [users]);
    await client.query('SELECT id FROM customers WHERE id = ANY($1::int[]) FOR UPDATE', [customers]);
    // Customer deletion cascades to messages. Block it if any untracked message exists.
    const otherMessages = await client.query(
      `SELECT id FROM customer_message_logs WHERE customer_id = ANY($1::int[]) AND NOT (id = ANY($2::int[]))`,
      [customers, messageLogs]
    );
    const otherReferences = await client.query(
      `SELECT id FROM sales WHERE user_id = ANY($1::int[]) OR customer_id = ANY($2::int[])
       UNION ALL SELECT id FROM credit_payments WHERE recorded_by = ANY($1::int[]) OR customer_id = ANY($2::int[])
       UNION ALL SELECT id FROM admin_audit_logs WHERE actor_user_id = ANY($1::int[])
       UNION ALL SELECT id FROM pharmacy_settings WHERE updated_by = ANY($1::int[])`, [users, customers]
    );
    if (otherMessages.rows.length || otherReferences.rows.length) {
      throw new Error('Unexpected records reference jobs fixtures; cleanup blocked.');
    }
    await client.query('DELETE FROM customer_message_logs WHERE id = ANY($1::int[]) AND customer_id = ANY($2::int[])',
      [messageLogs, customers]);
    await client.query(
      "DELETE FROM alerts WHERE reference_table = 'customers' AND reference_id = ANY($1::int[]) AND alert_type = 'birthday'",
      [customers]
    );
    await client.query('DELETE FROM customers WHERE id = ANY($1::int[])', [customers]);
    await client.query('DELETE FROM users WHERE id = ANY($1::int[])', [users]);
    await client.query('COMMIT');
  } catch (error) {
    try { await client.query('ROLLBACK'); } catch (rollbackError) { discardClient = rollbackError; }
    throw error;
  } finally {
    client.release(discardClient);
  }
};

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
  console.log(' Starting M1-W6-02 Jobs & Observability Tests');
  console.log('====================================================\n');

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const originalNodeEnv = process.env.NODE_ENV;
  let poolClosedByShutdown = false;
  let fixturesCleaned = false;
  const fixtures = { users: [], customers: [], messageLogs: [] };
  const runId = `${Date.now()}_${crypto.randomBytes(6).toString('hex')}`;
  const adminUsername = `jobs_admin_${runId}`;
  const pharmUsername = `jobs_pharm_${runId}`;
  const password = 'JobsFixture@1';

  try {
    // 1. Setup schema & auth tokens
    console.log('[1/5] Applying schemas and acquiring Admin & Pharmacist tokens...');
    await assertIntegrationDatabase(db);
    await applySchema();
    const passwordHash = await bcrypt.hash(password, 10);
    for (const [username, role] of [[adminUsername, 'admin'], [pharmUsername, 'pharmacist']]) {
      const user = await db.query(
        'INSERT INTO users (username, password_hash, role, is_active) VALUES ($1, $2, $3, TRUE) RETURNING id',
        [username, passwordHash, role]
      );
      fixtures.users.push(user.rows[0].id);
    }

    const adminLogin = await request(server, 'POST', '/api/auth/login', {
      username: adminUsername,
      password
    });
    assert.strictEqual(adminLogin.status, 200);
    const adminToken = adminLogin.body.data.token;

    const pharmLogin = await request(server, 'POST', '/api/auth/login', {
      username: pharmUsername,
      password
    });
    assert.strictEqual(pharmLogin.status, 200);
    const pharmToken = pharmLogin.body.data.token;
    console.log('      Tokens acquired.\n');

    // 2. Trigger expiryJob and check /api/jobs/status + job_execution_logs
    console.log('[2/5] Triggering expiryJob and verifying GET /api/jobs/status & audit logs...');
    const execResult = await expiryJob.triggerNow();
    assert.strictEqual(execResult.success, true);

    const pharmJobsRes = await request(server, 'GET', '/api/jobs/status', null, pharmToken);
    assert.strictEqual(pharmJobsRes.status, 403, 'Pharmacist must be denied /api/jobs/status');

    const adminJobsRes = await request(server, 'GET', '/api/jobs/status', null, adminToken);
    assert.strictEqual(adminJobsRes.status, 200);
    assert.ok(adminJobsRes.body.data.jobs.expiryJob, 'expiryJob status must be present');
    assert.strictEqual(adminJobsRes.body.data.jobs.expiryJob.lastRunStatus, 'success');
    assert.ok(
      adminJobsRes.body.data.recentLogs.some((l) => l.job_name === 'expiryJob' && l.status === 'success'),
      'job_execution_logs must record expiryJob success run'
    );
    console.log('      Passed: Admin observability endpoint and job_execution_logs verified.\n');

    // 3. Production guard for /api/test/*
    console.log('[3/5] Testing /api/test/* production-mode guard...');
    process.env.NODE_ENV = 'production';
    const prodTestRes = await request(server, 'POST', '/api/test/send-birthday', {});
    assert.strictEqual(prodTestRes.status, 403, 'Production mode must block /api/test/* with 403');
    assert.strictEqual(prodTestRes.body.error.code, 'DEV_ENDPOINT_DISABLED');
    const prodBirthday = await request(server, 'POST', '/api/test/birthday', null, adminToken);
    assert.strictEqual(prodBirthday.status, 403);
    assert.strictEqual(prodBirthday.body.error.code, 'DEV_ENDPOINT_DISABLED');

    process.env.NODE_ENV = originalNodeEnv || 'development';
    const devTestRes = await request(server, 'POST', '/api/test/send-birthday', {});
    assert.strictEqual(devTestRes.status, 404, 'Non-production should pass devOnly guard and hit 404 when unmounted');
    assert.strictEqual((await request(server, 'POST', '/api/test/birthday')).status, 401);
    assert.strictEqual(
      (await request(server, 'POST', '/api/test/birthday', null, pharmToken)).status, 403
    );
    console.log('      Passed: devOnly middleware blocks /api/test/* in production.\n');

    // 4. Duplicate birthday messaging guard
    console.log('[4/5] Testing database-level same-day duplicate birthday greeting guard...');
    const custRes = await db.query(
      `INSERT INTO customers (name, phone, date_of_birth)
       VALUES ($1, $2, timezone($3, CURRENT_TIMESTAMP)::date)
       RETURNING id`,
      [`BirthdayCust ${runId}`, `071${crypto.randomInt(10000000).toString().padStart(7, '0')}`, config.business.timezone]
    );
    const custId = custRes.rows[0].id;
    fixtures.customers.push(custId);

    const runBirthday = () => request(server, 'POST', '/api/test/birthday', null, adminToken);
    const firstRun = await runBirthday();
    assert.strictEqual(firstRun.status, 200);
    assert.ok(firstRun.body.data.remindersCreated >= 1);
    const repeat = await runBirthday();
    assert.strictEqual(repeat.status, 200);
    assert.strictEqual(repeat.body.data.remindersCreated, 0);
    const alerts = await db.query(
      `SELECT count(*)::int AS total FROM alerts
       WHERE alert_type = 'birthday' AND reference_table = 'customers' AND reference_id = $1
         AND timezone($2, created_at)::date = timezone($2, CURRENT_TIMESTAMP)::date`,
      [custId, config.business.timezone]
    );
    assert.strictEqual(alerts.rows[0].total, 1);

    const originalGetClient = db.getClient;
    try {
      db.getClient = async () => { throw new AggregateError([]); };
      const failed = await runBirthday();
      assert.strictEqual(failed.status, 500);
      assert.strictEqual(failed.body.error.code, 'BIRTHDAY_CHECK_FAILED');
      assert.strictEqual(failed.body.error.message, 'Could not check customer birthdays.');
    } finally {
      db.getClient = originalGetClient;
    }

    // FCM is accepted while invalid channels and cross-channel duplicates are rejected.
    const firstMessage = await db.query(
      `INSERT INTO customer_message_logs (customer_id, message_type, channel, sent_date, status, message_preview)
       VALUES ($1, 'birthday', 'fcm', CURRENT_DATE, 'sent', 'Happy Birthday!') RETURNING id`,
      [custId]
    );
    fixtures.messageLogs.push(firstMessage.rows[0].id);

    await assert.rejects(
      db.query(
        `INSERT INTO customer_message_logs (customer_id, message_type, channel, sent_date)
         VALUES ($1, 'birthday', 'invalid', CURRENT_DATE + 1)`,
        [custId]
      ),
      { code: '23514', constraint: 'customer_message_logs_channel_check' }
    );
    await assert.rejects(
      db.query(
        `INSERT INTO customer_message_logs (customer_id, message_type, channel, sent_date, status, message_preview)
         VALUES ($1, 'birthday', 'sms', CURRENT_DATE, 'sent', 'Happy Birthday Again!') RETURNING id`,
        [custId]
      ),
      { code: '23505', constraint: 'uq_customer_message_per_day' }
    );
    console.log('      Passed: uq_customer_message_per_day blocked duplicate birthday greeting.\n');

    // 5. Graceful shutdown sequence
    // Shutdown closes the pool, so clean up before exercising it.
    await cleanupFixtures(fixtures);
    fixturesCleaned = true;
    console.log('[5/5] Testing jobManager.stopAll() & gracefulShutdown sequence...');
    expiryJob.start({ cronExpression: '0 6 * * *', runOnStartup: false });
    assert.strictEqual(expiryJob.getStatus().isScheduled, true);

    // Close our test server cleanly before testing server.js gracefulShutdown
    await new Promise((resolve) => server.close(resolve));

    const { gracefulShutdown } = require('../../src/server');
    let exitCode = null;
    await gracefulShutdown('SIGTERM', {
      exitFn: (code) => { exitCode = code; },
      timeoutMs: 5000
    });
    poolClosedByShutdown = true;

    assert.strictEqual(expiryJob.getStatus().isScheduled, false, 'Scheduled job must be stopped during shutdown');
    assert.strictEqual(exitCode, 0, 'Graceful shutdown must exit cleanly with code 0');
    console.log('      Passed: Graceful shutdown stopped jobs, drained pool, and exited with code 0.\n');

    console.log('====================================================');
    console.log(' All M1-W6-02 Jobs & Observability Tests Passed (5/5)!');
    console.log('====================================================');
  } finally {
    try {
      if (!fixturesCleaned) await cleanupFixtures(fixtures);
    } finally {
      if (originalNodeEnv === undefined) delete process.env.NODE_ENV;
      else process.env.NODE_ENV = originalNodeEnv;
      jobManager.stopAll();
      if (server.listening) server.close();
      if (!poolClosedByShutdown) await db.closePool();
    }
  }
};

runTests().catch((err) => {
  console.error('[TEST FAILURE]', err);
  process.exit(1);
});
