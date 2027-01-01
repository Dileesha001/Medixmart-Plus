const assert = require('node:assert/strict');
const request = require('supertest');
const jwt = require('jsonwebtoken');
const app = require('../../src/app');
const db = require('../../src/config/db');
const config = require('../../src/config/environment');


// Pin all queries for this request to one connection with a deliberately
// different session date. Temporary tables shadow the real inventory tables;
// the transaction is rolled back even if assertions fail.
async function verifyStockBusinessDate(token) {
  const client = await db.getClient();
  const originalQuery = db.query;
  let discardClient = false;
  try {
    await client.query('BEGIN');
    let dates;
    // These offsets are 26 hours apart, so at least one session date
    // differs from the business date regardless of the test execution time.
    for (const zone of ['Etc/GMT+12', 'Pacific/Kiritimati']) {
      await client.query("SELECT set_config('TimeZone', $1, true)", [zone]);
      const result = await client.query(
        "SELECT CURRENT_DATE::text AS session_day, (CURRENT_TIMESTAMP AT TIME ZONE $1)::date::text AS business_day",
        [config.business.timezone]
      );
      dates = result.rows[0];
      if (dates.session_day !== dates.business_day) break;
    }
    assert.notEqual(dates.session_day, dates.business_day,
      'Regression fixture requires different session and pharmacy dates.');

    await client.query('SET LOCAL search_path TO pg_temp, public');
    await client.query(`
      CREATE TEMP TABLE categories (id int PRIMARY KEY, name text) ON COMMIT DROP;
      CREATE TEMP TABLE medicines (
        id int PRIMARY KEY, name text, category_id int, reorder_level int, is_active boolean
      ) ON COMMIT DROP;
      CREATE TEMP TABLE batches (
        medicine_id int, current_quantity int, expiry_date date, is_active boolean
      ) ON COMMIT DROP;
      INSERT INTO pg_temp.categories VALUES (1, 'Test category');
      INSERT INTO pg_temp.medicines VALUES (1, 'Timezone fixture', 1, 5, true);
    `);
    await client.query(`
      INSERT INTO pg_temp.batches VALUES
        (1, 4, $1::date - 1, true),
        (1, 2, $1::date, true),
        (1, 3, $1::date + 1, true)
    `, [dates.business_day]);

    db.query = (sql, params) => client.query(sql, params);
    const response = await request(app).get('/api/reports/stock')
      .set('Authorization', 'Bearer ' + token);
    assert.equal(response.status, 200, JSON.stringify(response.body));
    const { rows, totals } = response.body.data;
    assert.equal(rows.length, 1);
    assert.equal(rows[0].total_stock, 9);
    assert.equal(rows[0].sellable_stock, 5,
      'Yesterday must be excluded and today must be included in pharmacy time.');
    assert.equal(rows[0].low_stock, true);
    assert.deepEqual(totals, { medicines: 1, total_stock: 9, sellable_stock: 5, low_stock: 1 });
    console.log('[TEST] Business-date regression passed:', dates);
  } finally {
    db.query = originalQuery;
    try {
      await client.query('ROLLBACK');
    } catch (err) {
      discardClient = true;
      throw err;
    } finally {
      client.release(discardClient);
    }
  }
}

async function run() {
  // Use an existing seeded account in a local development database; no writes.
  const health = await request(app).get('/api/health');
  assert.equal(health.status, 200, 'A connected local database is required.');
  for (const endpoint of ['/api/reports/stock', '/api/reports/sales?from=2026-01-01&to=2026-01-01']) {
    const unauthenticated = await request(app).get(endpoint);
    assert.equal(unauthenticated.status, 401);
  }
  const { rows } = await db.query(
    "SELECT id, role, token_version FROM users WHERE is_active = TRUE AND role = 'admin' ORDER BY id LIMIT 1"
  );
  assert.ok(rows.length, 'Seed an active admin in the test database first.');
  const user = rows[0];
  const token = jwt.sign({ sub: user.id, role: user.role, token_version: user.token_version }, config.jwt.secret, { expiresIn: '5m' });
  const auth = (endpoint) => request(app).get(endpoint).set('Authorization', 'Bearer ' + token);
  const invalid = await auth('/api/reports/sales?from=2026-02-30&to=2026-03-01');
  assert.equal(invalid.status, 400);
  const invalidToken = await request(app).get('/api/reports/stock').set('Authorization', 'Bearer invalid');
  assert.equal(invalidToken.status, 401);

  const parts = new Intl.DateTimeFormat('en-CA', { timeZone: config.business.timezone, year: 'numeric', month: '2-digit', day: '2-digit' }).formatToParts(new Date());
  const value = type => parts.find(part => part.type === type).value;
  const day = [value('year'), value('month'), value('day')].join('-');
  const sales = await auth('/api/reports/sales?from=' + day + '&to=' + day);
  assert.equal(sales.status, 200);
  assert.equal(sales.body.success, true);
  const s = sales.body.data;
  assert.equal(s.totals.transactions, s.rows.length);
  for (const field of ['total_amount', 'paid_amount', 'credit_amount']) {
    const cents = s.rows.reduce((sum, row) => sum + Math.round(Number(row[field]) * 100), 0);
    assert.equal(s.totals[field], (cents / 100).toFixed(2));
  }
  const stock = await auth('/api/reports/stock');
  assert.equal(stock.status, 200);
  assert.equal(stock.body.success, true);
  const t = stock.body.data;
  assert.equal(t.totals.medicines, t.rows.length);
  for (const field of ['total_stock', 'sellable_stock']) {
    assert.equal(t.totals[field], t.rows.reduce((sum, row) => sum + row[field], 0));
  }
  for (const row of t.rows) {
    assert.ok(row.total_stock >= row.sellable_stock && row.sellable_stock >= 0);
    assert.equal(row.low_stock, row.sellable_stock <= row.reorder_level);
  }
  assert.equal(t.totals.low_stock, t.rows.filter(row => row.low_stock).length);
  await verifyStockBusinessDate(token);
  console.log('[TEST] Reports HTTP and PostgreSQL checks passed.');
}
run().catch(err => { console.error('[TEST FAILED]', err.message); process.exitCode = 1; })
  .finally(() => db.closePool());
