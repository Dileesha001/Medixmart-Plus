/**
 * Integration Test: M1-W6-01 Post-Sale Low-Stock Alert Engine
 *
 * Tests:
 * 1. Stock above reorder_level produces no low_stock alert.
 * 2. POS sale dropping sellable stock <= reorder_level auto-creates single 'warning' low_stock alert.
 * 3. Subsequent sale dropping stock to 0 escalates the same alert to 'danger' (Out of Stock) without duplicates.
 * 4. Failed/rolled-back sale does not leave orphaned low_stock alerts.
 * 5. Expired batches are excluded from available sellable stock calculation.
 * 6. Stock replenishment above reorder_level auto-resolves the active low_stock alert.
 * 7. RBAC enforcement on POST /api/alerts/generate-low-stock (Pharmacist 403, Admin 200).
 */
const assert = require('assert');
const http = require('http');
const crypto = require('crypto');
const bcrypt = require('bcrypt');
const app = require('../../src/app');
const db = require('../../src/config/db');
const applySchema = require('../../src/sql/init_db');
const assertIntegrationDatabase = require('./helpers/databaseSafety');

// Batch deletion fires the low-stock trigger, so remove fixture alerts last.
const cleanupFixtures = async (fixtures) => {
  const { users, categories, suppliers, medicines, batches, customers, sales, saleItems } = fixtures;
  if (!Object.values(fixtures).some((ids) => ids.length)) return;
  const client = await db.getClient();
  let discardClient;
  try {
    await client.query('BEGIN');
    // Lock fixture parents before checking dependent rows.
    for (const [table, ids] of [['users', users], ['categories', categories], ['suppliers', suppliers],
      ['medicines', medicines], ['batches', batches], ['customers', customers], ['sales', sales]]) {
      await client.query(`SELECT id FROM ${table} WHERE id = ANY($1::int[]) FOR UPDATE`, [ids]);
    }
    // Never cascade into an unexpected sale item or null out an unrelated payment.
    const items = await client.query(
      `SELECT id, sale_id, medicine_id, batch_id FROM sale_items
       WHERE sale_id = ANY($1::int[]) OR medicine_id = ANY($2::int[]) OR batch_id = ANY($3::int[])`,
      [sales, medicines, batches]
    );
    if (items.rows.some((row) => !saleItems.includes(row.id) || !sales.includes(row.sale_id) ||
      !medicines.includes(row.medicine_id) || !batches.includes(row.batch_id))) {
      throw new Error('Unexpected sale items reference low-stock fixtures; cleanup blocked.');
    }
    const payments = await client.query(
      `SELECT id FROM credit_payments WHERE sale_id = ANY($1::int[])
       OR customer_id = ANY($2::int[]) OR recorded_by = ANY($3::int[])`,
      [sales, customers, users]
    );
    const otherSales = await client.query(
      `SELECT id FROM sales WHERE (user_id = ANY($1::int[]) OR customer_id = ANY($2::int[]))
       AND NOT (id = ANY($3::int[]))`, [users, customers, sales]
    );
    const userReferences = await client.query(
      `SELECT id FROM admin_audit_logs WHERE actor_user_id = ANY($1::int[])
       UNION ALL SELECT id FROM pharmacy_settings WHERE updated_by = ANY($1::int[])`, [users]
    );
    const messages = await client.query(
      'SELECT id FROM customer_message_logs WHERE customer_id = ANY($1::int[])', [customers]
    );
    if (payments.rows.length || otherSales.rows.length || userReferences.rows.length || messages.rows.length) {
      throw new Error('Unexpected records reference low-stock fixtures; cleanup blocked.');
    }
    await client.query('DELETE FROM sale_items WHERE id = ANY($1::int[])', [saleItems]);
    await client.query('DELETE FROM sales WHERE id = ANY($1::int[])', [sales]);
    await client.query('DELETE FROM batches WHERE id = ANY($1::int[])', [batches]);
    const alerts = await client.query(
      `SELECT id FROM alerts WHERE reference_table = 'medicines' AND reference_id = ANY($1::int[])`, [medicines]
    );
    await client.query('DELETE FROM alerts WHERE id = ANY($1::int[])', [alerts.rows.map((row) => row.id)]);
    await client.query('DELETE FROM medicines WHERE id = ANY($1::int[])', [medicines]);
    await client.query('DELETE FROM customers WHERE id = ANY($1::int[])', [customers]);
    await client.query('DELETE FROM suppliers WHERE id = ANY($1::int[])', [suppliers]);
    await client.query('DELETE FROM categories WHERE id = ANY($1::int[])', [categories]);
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

    if (token) {
      options.headers.Authorization = `Bearer ${token}`;
    }

    const req = http.request(options, (res) => {
      let data = '';
      res.on('data', (chunk) => {
        data += chunk;
      });
      res.on('end', () => {
        try {
          resolve({ status: res.statusCode, body: JSON.parse(data) });
        } catch (err) {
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
  console.log(' Starting M1-W6-01 Low-Stock Alert Engine Tests');
  console.log('====================================================\n');

  const server = http.createServer(app);
  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const runId = `${Date.now()}_${crypto.randomBytes(6).toString('hex')}`;
  const fixtures = { users: [], categories: [], suppliers: [], medicines: [], batches: [], customers: [], sales: [], saleItems: [] };
  const insertFixture = async (sql, params, ids) => {
    const result = await db.query(sql, params);
    const id = result.rows[0].id;
    ids.push(id);
    return id;
  };
  const captureSale = (response) => {
    if (response.status !== 201) return;
    fixtures.sales.push(response.body.data.sale.id);
    fixtures.saleItems.push(...response.body.data.items.map((item) => item.id));
  };

  try {
    // 1. Initialize schema & acquire auth tokens
    console.log('[1/7] Applying schemas and acquiring Admin & Pharmacist tokens...');
    await assertIntegrationDatabase(db);
    await applySchema();
    const password = 'LowStockFixture@1';
    const passwordHash = await bcrypt.hash(password, 10);
    const adminUsername = `ls_admin_${runId}`;
    const pharmUsername = `ls_pharm_${runId}`;
    for (const [username, role] of [[adminUsername, 'admin'], [pharmUsername, 'pharmacist']]) {
      await insertFixture(
        `INSERT INTO users (username, password_hash, role, is_active) VALUES ($1, $2, $3, TRUE) RETURNING id`,
        [username, passwordHash, role], fixtures.users
      );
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
    console.log('      Tokens acquired successfully.\n');

    // 2. Setup fixtures
    console.log('[2/7] Creating test category, supplier, and medicine (reorder_level = 10)...');
    const ts = runId;
    const categoryId = await insertFixture(
      `INSERT INTO categories (name) VALUES ($1) RETURNING id`,
      [`LowStockCat ${ts}`], fixtures.categories
    );

    const supplierId = await insertFixture(
      `INSERT INTO suppliers (name, phone) VALUES ($1, $2) RETURNING id`,
      [`LowStockSup ${ts}`, '0770001122'], fixtures.suppliers
    );

    const medId = await insertFixture(
      `INSERT INTO medicines (category_id, name, strength, selling_price, cost_price, reorder_level)
       VALUES ($1, $2, '500mg', 25.00, 15.00, 10)
       RETURNING id`,
      [categoryId, `Amoxil LowStock ${ts}`], fixtures.medicines
    );

    // Insert initial batch with 20 units (> reorder_level 10)
    await insertFixture(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 20, 20, 15.00, 25.00, CURRENT_DATE + INTERVAL '365 days') RETURNING id`,
      [medId, supplierId, `B-LS-1-${ts}`], fixtures.batches
    );

    const initialAlerts = await db.query(
      `SELECT * FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1 AND alert_type = 'low_stock' AND is_resolved = FALSE`,
      [medId]
    );
    assert.strictEqual(initialAlerts.rows.length, 0, 'No low_stock alert should exist when stock (20) > reorder_level (10)');
    console.log('      Passed: Initial stock (20 > 10) produced 0 low_stock alerts.\n');

    // 3. POS sale reducing stock below reorder_level (20 - 12 = 8 <= 10)
    console.log('[3/7] Executing POS sale of 12 units (remaining: 8 <= reorder_level: 10)...');
    const sale1 = await request(
      server,
      'POST',
      '/api/sales',
      {
        payment_type: 'cash',
        items: [{ medicine_id: medId, quantity: 12 }]
      },
      adminToken
    );
    captureSale(sale1);
    assert.strictEqual(sale1.status, 201, `Expected 201, got ${JSON.stringify(sale1.body)}`);

    const warnAlerts = await db.query(
      `SELECT * FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1 AND alert_type = 'low_stock' AND is_resolved = FALSE`,
      [medId]
    );
    assert.strictEqual(warnAlerts.rows.length, 1, 'Exactly 1 active low_stock alert should be created');
    assert.strictEqual(warnAlerts.rows[0].severity, 'warning');
    assert(warnAlerts.rows[0].title.startsWith('Low Stock:'), `Unexpected title: ${warnAlerts.rows[0].title}`);
    assert(warnAlerts.rows[0].message.includes('8 sellable unit(s)'), `Unexpected message: ${warnAlerts.rows[0].message}`);
    console.log(`      Passed: Auto-created warning alert ID ${warnAlerts.rows[0].id}.\n`);

    // 4. Subsequent sale dropping stock to 0 (idempotency + severity escalation)
    console.log('[4/7] Selling remaining 8 units (stock -> 0) and checking idempotency & escalation...');
    const sale2 = await request(
      server,
      'POST',
      '/api/sales',
      {
        payment_type: 'cash',
        items: [{ medicine_id: medId, quantity: 8 }]
      },
      adminToken
    );
    captureSale(sale2);
    assert.strictEqual(sale2.status, 201);

    const dangerAlerts = await db.query(
      `SELECT * FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1 AND alert_type = 'low_stock' AND is_resolved = FALSE`,
      [medId]
    );
    assert.strictEqual(dangerAlerts.rows.length, 1, 'Must still be only 1 active low_stock alert (no duplicates)');
    assert.strictEqual(dangerAlerts.rows[0].id, warnAlerts.rows[0].id, 'Should update existing alert in place');
    assert.strictEqual(dangerAlerts.rows[0].severity, 'danger', 'Severity should escalate to danger at 0 stock');
    assert(dangerAlerts.rows[0].title.startsWith('Out of Stock:'), `Expected Out of Stock title, got ${dangerAlerts.rows[0].title}`);
    console.log('      Passed: Alert escalated to danger (Out of Stock) with zero duplicates.\n');

    // 5. Rolled-back sale must not leave orphaned low_stock alerts
    console.log('[5/7] Testing transaction rollback safety on failed credit sale...');
    const medBId = await insertFixture(
      `INSERT INTO medicines (category_id, name, strength, selling_price, cost_price, reorder_level)
       VALUES ($1, $2, '10mg', 100.00, 60.00, 5)
       RETURNING id`,
      [categoryId, `RollbackMed ${ts}`], fixtures.medicines
    );

    await insertFixture(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 10, 10, 60.00, 100.00, CURRENT_DATE + INTERVAL '365 days') RETURNING id`,
      [medBId, supplierId, `B-RB-${ts}`], fixtures.batches
    );

    const custId = await insertFixture(
      `INSERT INTO customers (name, phone, credit_limit, current_balance)
       VALUES ($1, $2, 100.00, 90.00) RETURNING id`,
      [`LowStockCust ${ts}`, `077${crypto.randomInt(10000000).toString().padStart(7, '0')}`], fixtures.customers
    );

    // Attempting 8 units = Rs 800 on credit -> breaches limit -> must rollback
    const failedSale = await request(
      server,
      'POST',
      '/api/sales',
      {
        customer_id: custId,
        payment_type: 'credit',
        items: [{ medicine_id: medBId, quantity: 8 }]
      },
      adminToken
    );
    assert.strictEqual(failedSale.status, 400);

    const rbAlerts = await db.query(
      `SELECT * FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1 AND alert_type = 'low_stock' AND is_resolved = FALSE`,
      [medBId]
    );
    assert.strictEqual(rbAlerts.rows.length, 0, 'Rolled-back sale must not persist a low_stock alert');
    console.log('      Passed: Failed sale cleanly rolled back low_stock alert creation.\n');

    // 6. Expired batches must NOT count toward sellable stock
    console.log('[6/7] Verifying expired batches do not resolve low_stock alert...');
    await insertFixture(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 50, 50, 15.00, 25.00, CURRENT_DATE - INTERVAL '5 days') RETURNING id`,
      [medId, supplierId, `B-LS-EXP-${ts}`], fixtures.batches
    );

    const afterExpiredCheck = await db.query(
      `SELECT * FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1 AND alert_type = 'low_stock' AND is_resolved = FALSE`,
      [medId]
    );
    assert.strictEqual(afterExpiredCheck.rows.length, 1, 'Expired batch of 50 units must not resolve low_stock alert');
    console.log('      Passed: Expired stock ignored in available sellable stock calculation.\n');

    // 7. Replenishment above reorder_level auto-resolves alert + RBAC on generate-low-stock
    console.log('[7/7] Testing auto-resolution upon valid stock replenishment & RBAC on /api/alerts/generate-low-stock...');
    await insertFixture(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 25, 25, 15.00, 25.00, CURRENT_DATE + INTERVAL '365 days') RETURNING id`,
      [medId, supplierId, `B-LS-REPL-${ts}`], fixtures.batches
    );

    const resolvedCheck = await db.query(
      `SELECT is_resolved, resolved_at FROM alerts WHERE id = $1`,
      [warnAlerts.rows[0].id]
    );
    assert.strictEqual(resolvedCheck.rows[0].is_resolved, true, 'Alert must auto-resolve when stock (25) > reorder_level (10)');
    assert(resolvedCheck.rows[0].resolved_at !== null, 'resolved_at timestamp must be populated');

    // RBAC check
    const pharmGen = await request(server, 'POST', '/api/alerts/generate-low-stock', {}, pharmToken);
    assert.strictEqual(pharmGen.status, 403, 'Pharmacist must be denied admin scan endpoint');

    const adminGen = await request(server, 'POST', '/api/alerts/generate-low-stock', {}, adminToken);
    assert.strictEqual(adminGen.status, 200, 'Admin must be permitted to run low-stock scan');
    assert(typeof adminGen.body.data.stats.medicines_checked === 'number');
    console.log('      Passed: Auto-resolution and Admin RBAC verified.\n');

    console.log('====================================================');
    console.log(' All M1-W6-01 Low-Stock Alert Tests Passed (7/7)!');
    console.log('====================================================');
  } finally {
    try {
      await cleanupFixtures(fixtures);
    } finally {
      server.close();
      await db.closePool();
    }
  }
};

runTests().catch((err) => {
  console.error('[TEST FAILURE]', err);
  process.exit(1);
});
