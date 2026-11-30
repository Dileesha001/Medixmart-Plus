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

  try {
    // 1. Initialize schema & acquire auth tokens
    console.log('[1/7] Applying schemas and acquiring Admin & Pharmacist tokens...');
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
    console.log('      Tokens acquired successfully.\n');

    // 2. Setup fixtures
    console.log('[2/7] Creating test category, supplier, and medicine (reorder_level = 10)...');
    const ts = Date.now();
    const catRes = await db.query(
      `INSERT INTO categories (name) VALUES ($1) RETURNING id`,
      [`LowStockCat ${ts}`]
    );
    const categoryId = catRes.rows[0].id;

    const supRes = await db.query(
      `INSERT INTO suppliers (name, phone) VALUES ($1, $2) RETURNING id`,
      [`LowStockSup ${ts}`, '0770001122']
    );
    const supplierId = supRes.rows[0].id;

    const medRes = await db.query(
      `INSERT INTO medicines (category_id, name, strength, selling_price, cost_price, reorder_level)
       VALUES ($1, $2, '500mg', 25.00, 15.00, 10)
       RETURNING id`,
      [categoryId, `Amoxil LowStock ${ts}`]
    );
    const medId = medRes.rows[0].id;

    // Insert initial batch with 20 units (> reorder_level 10)
    await db.query(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 20, 20, 15.00, 25.00, CURRENT_DATE + INTERVAL '365 days')`,
      [medId, supplierId, `B-LS-1-${ts}`]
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
    const medBRes = await db.query(
      `INSERT INTO medicines (category_id, name, strength, selling_price, cost_price, reorder_level)
       VALUES ($1, $2, '10mg', 100.00, 60.00, 5)
       RETURNING id`,
      [categoryId, `RollbackMed ${ts}`]
    );
    const medBId = medBRes.rows[0].id;

    await db.query(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 10, 10, 60.00, 100.00, CURRENT_DATE + INTERVAL '365 days')`,
      [medBId, supplierId, `B-RB-${ts}`]
    );

    const custRes = await db.query(
      `INSERT INTO customers (name, phone, credit_limit, current_balance)
       VALUES ($1, $2, 100.00, 90.00) RETURNING id`,
      [`LowStockCust ${ts}`, `077${ts.toString().slice(-7)}`]
    );
    const custId = custRes.rows[0].id;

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
    await db.query(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 50, 50, 15.00, 25.00, CURRENT_DATE - INTERVAL '5 days')`,
      [medId, supplierId, `B-LS-EXP-${ts}`]
    );

    const afterExpiredCheck = await db.query(
      `SELECT * FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1 AND alert_type = 'low_stock' AND is_resolved = FALSE`,
      [medId]
    );
    assert.strictEqual(afterExpiredCheck.rows.length, 1, 'Expired batch of 50 units must not resolve low_stock alert');
    console.log('      Passed: Expired stock ignored in available sellable stock calculation.\n');

    // 7. Replenishment above reorder_level auto-resolves alert + RBAC on generate-low-stock
    console.log('[7/7] Testing auto-resolution upon valid stock replenishment & RBAC on /api/alerts/generate-low-stock...');
    await db.query(
      `INSERT INTO batches (medicine_id, supplier_id, batch_number, initial_quantity, current_quantity, purchase_price, selling_price, expiry_date)
       VALUES ($1, $2, $3, 25, 25, 15.00, 25.00, CURRENT_DATE + INTERVAL '365 days')`,
      [medId, supplierId, `B-LS-REPL-${ts}`]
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
    server.close();
    await db.closePool();
  }
};

runTests().catch((err) => {
  console.error('[TEST FAILURE]', err);
  process.exit(1);
});
