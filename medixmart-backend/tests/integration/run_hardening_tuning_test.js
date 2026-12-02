/**
 * Integration Test: M1-W7-02 API Security Hardening & Database Query Tuning
 *
 * Tests:
 * 1. Helmet HTTP security headers (CSP, X-Frame-Options, X-Content-Type-Options, Referrer-Policy).
 * 2. Brute-force protection on POST /api/auth/login (6th failed attempt returns 429 RATE_LIMIT_EXCEEDED).
 * 3. EXPLAIN ANALYZE execution-time verification (< 50ms) across critical queries:
 *    - Medicine search
 *    - FEFO batch allocation
 *    - Sales reporting
 *    - Active expiry/stock alerts feed
 */
const assert = require('assert');
const http = require('http');
const app = require('../../src/app');
const db = require('../../src/config/db');
const applySchema = require('../../src/sql/init_db');

const request = (server, method, path, body = null) => {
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

    const req = http.request(options, (res) => {
      let data = '';
      res.on('data', (chunk) => { data += chunk; });
      res.on('end', () => {
        try {
          resolve({ status: res.statusCode, headers: res.headers, body: JSON.parse(data) });
        } catch {
          resolve({ status: res.statusCode, headers: res.headers, body: data });
        }
      });
    });

    req.on('error', reject);
    if (body) req.write(JSON.stringify(body));
    req.end();
  });
};

const runExplainAnalyze = async (label, sql, params = []) => {
  const res = await db.query(`EXPLAIN (ANALYZE, FORMAT JSON) ${sql}`, params);
  const plan = res.rows[0]['QUERY PLAN'][0];
  const execMs = plan['Execution Time'];
  console.log(`      - ${label}: Execution Time = ${execMs.toFixed(3)}ms`);
  assert.ok(execMs < 50, `${label} exceeded 50ms target (${execMs}ms)`);
  return execMs;
};

const runTests = async () => {
  console.log('====================================================');
  console.log(' Starting M1-W7-02 Hardening & Tuning Tests');
  console.log('====================================================\n');

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));

  try {
    // 1. Apply migrations (including 09_create_performance_indexes.sql)
    console.log('[1/3] Applying schemas & performance indexes...');
    await applySchema();

    // 2. Verify Helmet security headers
    console.log('\n[2/3] Verifying Helmet HTTP security headers...');
    const healthRes = await request(server, 'GET', '/api/health');
    assert.strictEqual(healthRes.status, 200);
    assert.ok(healthRes.headers['content-security-policy'], 'CSP header must be present');
    assert.strictEqual(healthRes.headers['x-frame-options'], 'DENY', 'X-Frame-Options must be DENY');
    assert.strictEqual(healthRes.headers['x-content-type-options'], 'nosniff', 'X-Content-Type-Options must be nosniff');
    assert.strictEqual(healthRes.headers['referrer-policy'], 'no-referrer', 'Referrer-Policy must be no-referrer');
    console.log('      Passed: Helmet CSP, Frameguard, NoSniff, and Referrer-Policy verified.');

    // 3. Verify Login Brute-Force Rate Limiting (429 on 6th failed attempt)
    console.log('\n[3/3] Testing brute-force rate limiter on POST /api/auth/login...');
    for (let i = 1; i <= 5; i++) {
      const attempt = await request(server, 'POST', '/api/auth/login', {
        username: 'nonexistent_bruteforce_user',
        password: 'WrongPassword123'
      });
      assert.strictEqual(attempt.status, 401, `Attempt ${i} should return 401 before limit`);
    }

    const blockedAttempt = await request(server, 'POST', '/api/auth/login', {
      username: 'nonexistent_bruteforce_user',
      password: 'WrongPassword123'
    });
    assert.strictEqual(blockedAttempt.status, 429, '6th failed attempt must return 429 Too Many Requests');
    assert.strictEqual(blockedAttempt.body.error.code, 'RATE_LIMIT_EXCEEDED');
    console.log('      Passed: 6th consecutive failed login blocked with 429 RATE_LIMIT_EXCEEDED.');

    // 4. EXPLAIN ANALYZE on critical queries
    console.log('\n[4/4] Running EXPLAIN ANALYZE on critical queries (< 50ms target)...');
    await runExplainAnalyze(
      'Medicine Search Query',
      `SELECT id, name, generic_name, selling_price, reorder_level
       FROM medicines
       WHERE is_active = TRUE AND LOWER(name) LIKE LOWER($1)
       ORDER BY name ASC LIMIT 20`,
      ['paracetamol%']
    );

    await runExplainAnalyze(
      'FEFO Batch Allocation Query',
      `SELECT id, batch_number, current_quantity, selling_price, expiry_date
       FROM batches
       WHERE medicine_id = $1 AND current_quantity > 0 AND is_active = TRUE AND expiry_date >= CURRENT_DATE
       ORDER BY expiry_date ASC, id ASC`,
      [1]
    );

    await runExplainAnalyze(
      'Sales Reporting Query',
      `SELECT id, invoice_number, total_amount, payment_type, payment_status, created_at
       FROM sales
       WHERE created_at >= CURRENT_DATE - INTERVAL '30 days'
       ORDER BY created_at DESC LIMIT 50`
    );

    await runExplainAnalyze(
      'Active Alerts Feed Query',
      `SELECT id, alert_type, severity, title, created_at
       FROM alerts
       WHERE is_resolved = FALSE
       ORDER BY created_at DESC LIMIT 50`
    );

    console.log('\n====================================================');
    console.log(' All M1-W7-02 Hardening & Tuning Tests Passed (4/4)!');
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

