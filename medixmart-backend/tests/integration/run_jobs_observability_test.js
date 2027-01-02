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
const app = require('../../src/app');
const db = require('../../src/config/db');
const config = require('../../src/config/environment');
const applySchema = require('../../src/sql/init_db');
const seedAdmin = require('../../src/sql/seed_admin');
const expiryJob = require('../../src/jobs/expiryJob');
const jobManager = require('../../src/jobs');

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

  try {
    // 1. Setup schema & auth tokens
    console.log('[1/5] Applying schemas and acquiring Admin & Pharmacist tokens...');
    await applySchema();
    await seedAdmin({ seedPharmacist: true });

    const adminLogin = await request(server, 'POST', '/api/auth/login', {
      username: process.env.ADMIN_DEFAULT_USERNAME || 'admin',
      password: process.env.ADMIN_DEFAULT_PASSWORD || 'Admin@Medix123'
    });
    assert.strictEqual(adminLogin.status, 200);
    const adminToken = adminLogin.body.data.token;

    const pharmLogin = await request(server, 'POST', '/api/auth/login', {
      username: 'pharmacist1',
      password: process.env.PHARMACIST_DEFAULT_PASSWORD || 'Pharm@Medix123'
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
    const ts = Date.now();
    const custRes = await db.query(
      `INSERT INTO customers (name, phone, date_of_birth)
       VALUES ($1, $2, timezone($3, CURRENT_TIMESTAMP)::date)
       RETURNING id`,
      [`BirthdayCust ${ts}`, `071${ts.toString().slice(-7)}`, config.business.timezone]
    );
    const custId = custRes.rows[0].id;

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
    await db.query(
      `INSERT INTO customer_message_logs (customer_id, message_type, channel, sent_date, status, message_preview)
       VALUES ($1, 'birthday', 'fcm', CURRENT_DATE, 'sent', 'Happy Birthday!')`,
      [custId]
    );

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
         VALUES ($1, 'birthday', 'sms', CURRENT_DATE, 'sent', 'Happy Birthday Again!')`,
        [custId]
      ),
      { code: '23505', constraint: 'uq_customer_message_per_day' }
    );
    console.log('      Passed: uq_customer_message_per_day blocked duplicate birthday greeting.\n');

    // 5. Graceful shutdown sequence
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
    process.env.NODE_ENV = originalNodeEnv;
    jobManager.stopAll();
    if (server.listening) {
      server.close();
    }
    if (!poolClosedByShutdown) {
      await db.closePool();
    }
  }
};

runTests().catch((err) => {
  console.error('[TEST FAILURE]', err);
  process.exit(1);
});
