/**
 * Expiry Alert SQL Engine & Service Integration Test Suite.
 * Verifies production expiry generation, transitions, and alert API behavior.
 */
const crypto = require('crypto');
const request = require('supertest');
const assert = require('assert');
const app = require('../../src/app');
const db = require('../../src/config/db');
const alertService = require('../../src/services/alert.service');
const applySchema = require('../../src/sql/init_db');
const seedUsers = require('../../src/sql/seed_admin');

const emptyStats = () => ({
  expired_alerts_created: 0,
  warning_alerts_created: 0,
  alerts_auto_resolved: 0
});

const cleanupFixtures = async (fixtures) => {
  const batchIds = [...new Set(fixtures.batchIds)];
  if (!fixtures.supplierId && !fixtures.categoryId && !fixtures.medicineId && batchIds.length === 0) return;

  const client = await db.getClient();
  try {
    await client.query('BEGIN');
    await client.query(
      `DELETE FROM alerts
       WHERE (reference_table = 'batches' AND reference_id = ANY($1::int[]))
          OR (reference_table = 'medicines' AND reference_id = $2)`,
      [batchIds, fixtures.medicineId]
    );
    if (batchIds.length > 0) {
      await client.query('DELETE FROM batches WHERE id = ANY($1::int[])', [batchIds]);
    }
    // Batch DELETE can recreate a low-stock warning via the stock trigger.
    if (fixtures.medicineId) {
      await client.query("DELETE FROM alerts WHERE reference_table = 'medicines' AND reference_id = $1", [fixtures.medicineId]);
      await client.query('DELETE FROM medicines WHERE id = $1', [fixtures.medicineId]);
    }
    if (fixtures.supplierId) {
      await client.query('DELETE FROM suppliers WHERE id = $1', [fixtures.supplierId]);
    }
    if (fixtures.categoryId) {
      await client.query('DELETE FROM categories WHERE id = $1', [fixtures.categoryId]);
    }
    await client.query('COMMIT');
  } catch (error) {
    try {
      await client.query('ROLLBACK');
    } catch (_) {
      // Preserve the cleanup error.
    }
    throw error;
  } finally {
    client.release();
  }
};

async function runExpiryEngineTests() {
  console.log('====================================================');
  console.log(' Starting production expiry alert integration tests');
  console.log('====================================================');

  const runId = `${Date.now()}-${crypto.randomBytes(8).toString('hex')}`;
  const fixtures = { supplierId: null, categoryId: null, medicineId: null, batchIds: [] };

  try {
    console.log('\n[1/7] Applying database schema and ensuring test users...');
    await applySchema();
    await seedUsers({ seedPharmacist: true });

    const pharmLogin = await request(app)
      .post('/api/auth/login')
      .send({ username: 'pharmacist1', password: 'Pharm@Medix123' });
    assert.strictEqual(pharmLogin.statusCode, 200);
    const pharmToken = pharmLogin.body.data.token;

    console.log('\n[2/7] Creating uniquely named supplier, category, medicine, and batches...');
    const supplierResult = await db.query(
      `INSERT INTO suppliers (name, contact_person, phone)
       VALUES ($1, 'Expiry Fixture Contact', '0112999888')
       RETURNING id`,
      [`Expiry Fixture Supplier ${runId}`]
    );
    fixtures.supplierId = supplierResult.rows[0].id;

    const categoryResult = await db.query(
      `INSERT INTO categories (name, description)
       VALUES ($1, 'Expiry engine test fixture')
       RETURNING id`,
      [`Expiry Fixture Category ${runId}`]
    );
    fixtures.categoryId = categoryResult.rows[0].id;

    const medicineResult = await db.query(
      `INSERT INTO medicines (name, generic_name, brand, strength, category_id, selling_price, cost_price)
       VALUES ($1, 'Salbutamol', 'Ventolin', '100mcg', $2, 350.00, 280.00)
       RETURNING id`,
      [`Expiry Fixture Medicine ${runId}`, fixtures.categoryId]
    );
    fixtures.medicineId = medicineResult.rows[0].id;

    const insertBatch = async (label, initialQuantity, currentQuantity, expiryExpression, isActive = true) => {
      const activeColumn = isActive ? '' : ', is_active';
      const activeValue = isActive ? '' : ', FALSE';
      const result = await db.query(
        `INSERT INTO batches (
           medicine_id, supplier_id, batch_number, initial_quantity, current_quantity,
           purchase_price, selling_price, expiry_date${activeColumn}
         ) VALUES (
           $1, $2, $3, $4, $5, 280.00, 350.00, ${expiryExpression}${activeValue}
         ) RETURNING id`,
        [fixtures.medicineId, fixtures.supplierId, `EXP-${label}-${runId}`, initialQuantity, currentQuantity]
      );
      const batchId = result.rows[0].id;
      fixtures.batchIds.push(batchId);
      return batchId;
    };

    // Run global checks on the approved disposable catalog before inserting fixtures.
    await alertService.generateExpiryAlerts(7);
    const baselineSummary = await alertService.getAlertSummary();
    const batchAId = await insertBatch('EXPIRED', 50, 50, "CURRENT_DATE - INTERVAL '10 days'");
    const batchBId = await insertBatch('WARNING', 100, 100, "CURRENT_DATE + INTERVAL '3 months'");
    await insertBatch('SAFE', 200, 200, "CURRENT_DATE + INTERVAL '12 months'");
    await insertBatch('DEPLETED', 50, 0, "CURRENT_DATE + INTERVAL '2 months'");
    await insertBatch('INACTIVE', 30, 30, "CURRENT_DATE - INTERVAL '5 days'", false);

    console.log('\n[3/7] Generating expiry alerts for the disposable catalog...');
    const { rows: [admin] } = await db.query(
      "SELECT id, role, token_version FROM users WHERE is_active AND role = 'admin' ORDER BY id LIMIT 1"
    );
    assert.ok(admin);
    const adminToken = require('jsonwebtoken').sign(
      { sub: admin.id, role: admin.role, token_version: admin.token_version },
      require('../../src/config/environment').jwt.secret, { expiresIn: '5m' }
    );
    const trigger = await request(app).post('/api/alerts/generate-expiry')
      .auth(adminToken, { type: 'bearer' })
      .send({ months_ahead: 7 }).expect(200);
    const firstRun = trigger.body.data.stats;
    assert.strictEqual(firstRun.expired_alerts_created, 1);
    assert.strictEqual(firstRun.warning_alerts_created, 1);

    const activeAlerts = await db.query(
      `SELECT id, alert_type, severity, reference_table, reference_id
       FROM alerts
       WHERE reference_table = 'batches'
         AND reference_id = ANY($1::int[])
         AND is_resolved = FALSE
         AND alert_type IN ('expired', 'expiry_warning')
       ORDER BY alert_type, reference_id`,
      [fixtures.batchIds]
    );
    assert.strictEqual(activeAlerts.rows.length, 2);
    const expiredAlert = activeAlerts.rows.find((alert) => alert.reference_id === batchAId);
    const warningAlert = activeAlerts.rows.find((alert) => alert.reference_id === batchBId);
    assert.ok(expiredAlert);
    assert.strictEqual(expiredAlert.alert_type, 'expired');
    assert.strictEqual(expiredAlert.severity, 'danger');
    assert.ok(warningAlert);
    assert.strictEqual(warningAlert.alert_type, 'expiry_warning');
    assert.strictEqual(warningAlert.severity, 'warning');

    const firstSummary = await alertService.getAlertSummary();
    assert.strictEqual(firstSummary.total_active, baselineSummary.total_active + 2);
    assert.strictEqual(firstSummary.danger_count, baselineSummary.danger_count + 1);
    assert.strictEqual(firstSummary.warning_count, baselineSummary.warning_count + 1);

    console.log('\n[4/7] Checking production idempotency...');
    const secondRun = await alertService.generateExpiryAlerts(7);
    assert.deepStrictEqual(secondRun, emptyStats());
    const fixtureActiveCount = await db.query(
      `SELECT COUNT(*)::int AS count
       FROM alerts
       WHERE reference_table = 'batches'
         AND reference_id = ANY($1::int[])
         AND is_resolved = FALSE
         AND alert_type IN ('expired', 'expiry_warning')`,
      [fixtures.batchIds]
    );
    assert.strictEqual(fixtureActiveCount.rows[0].count, 2);

    console.log('\n[5/7] Checking production auto-resolution on depletion...');
    await db.query('UPDATE batches SET current_quantity = 0 WHERE id = $1', [batchBId]);
    const depletedRun = await alertService.generateExpiryAlerts(7);
    assert.strictEqual(depletedRun.alerts_auto_resolved, 1);
    const resolvedWarning = await db.query(
      `SELECT is_resolved, resolved_at
       FROM alerts
       WHERE reference_table = 'batches' AND reference_id = $1 AND alert_type = 'expiry_warning'`,
      [batchBId]
    );
    assert.strictEqual(resolvedWarning.rows.length, 1);
    assert.strictEqual(resolvedWarning.rows[0].is_resolved, true);
    assert.ok(resolvedWarning.rows[0].resolved_at !== null);

    console.log('\n[6/7] Checking production warning-to-expired transition...');
    const graduationBatchId = await insertBatch('GRAD', 40, 40, "CURRENT_DATE + INTERVAL '1 month'");
    await alertService.generateExpiryAlerts(7);
    await db.query("UPDATE batches SET expiry_date = CURRENT_DATE - INTERVAL '1 day' WHERE id = $1", [graduationBatchId]);
    const graduationRun = await alertService.generateExpiryAlerts(7);
    assert.strictEqual(graduationRun.expired_alerts_created, 1);
    assert.strictEqual(graduationRun.alerts_auto_resolved, 1);

    const graduationAlerts = await db.query(
      `SELECT alert_type, severity, is_resolved
       FROM alerts
       WHERE reference_table = 'batches' AND reference_id = $1
       ORDER BY id ASC`,
      [graduationBatchId]
    );
    assert.strictEqual(graduationAlerts.rows.length, 2);
    assert.strictEqual(graduationAlerts.rows[0].alert_type, 'expiry_warning');
    assert.strictEqual(graduationAlerts.rows[0].is_resolved, true);
    assert.strictEqual(graduationAlerts.rows[1].alert_type, 'expired');
    assert.strictEqual(graduationAlerts.rows[1].severity, 'danger');
    assert.strictEqual(graduationAlerts.rows[1].is_resolved, false);

    console.log('\n[7/7] Checking alert API reads, fixture alert resolution, and role restriction...');
    const listRes = await request(app)
      .get('/api/alerts?is_resolved=false&alert_type=expired&limit=100')
      .set('Authorization', `Bearer ${pharmToken}`);
    assert.strictEqual(listRes.statusCode, 200);
    assert.strictEqual(listRes.body.success, true);
    assert.ok(Array.isArray(listRes.body.data));

    const targetAlert = activeAlerts.rows.find(
      (alert) => alert.reference_table === 'batches' && alert.reference_id === batchAId
    );
    assert.ok(targetAlert, 'The resolve target must belong to this test\'s expired batch.');
    // The paginated global list is checked for shape above; target ownership comes from the production query.

    const summaryRes = await request(app)
      .get('/api/alerts/summary')
      .set('Authorization', `Bearer ${pharmToken}`);
    assert.strictEqual(summaryRes.statusCode, 200);
    assert.strictEqual(summaryRes.body.data.total_active, baselineSummary.total_active + 2);
    assert.strictEqual(summaryRes.body.data.danger_count, baselineSummary.danger_count + 2);
    assert.strictEqual(summaryRes.body.data.warning_count, baselineSummary.warning_count);

    const resolveRes = await request(app)
      .patch(`/api/alerts/${targetAlert.id}/resolve`)
      .set('Authorization', `Bearer ${pharmToken}`);
    assert.strictEqual(resolveRes.statusCode, 200);
    assert.strictEqual(resolveRes.body.data.alert.is_resolved, true);
    assert.strictEqual(resolveRes.body.data.alert.id, targetAlert.id);

    const pharmTriggerRes = await request(app)
      .post('/api/alerts/generate-expiry')
      .set('Authorization', `Bearer ${pharmToken}`)
      .send({ months_ahead: 7 });
    assert.strictEqual(pharmTriggerRes.statusCode, 403);
    assert.strictEqual(pharmTriggerRes.body.error.code, 'AUTH_FORBIDDEN_ROLE');

    console.log('\n====================================================');
    console.log(' Fixture-scoped expiry alert integration tests passed.');
    console.log('====================================================');
  } finally {
    try {
      await cleanupFixtures(fixtures);
    } finally {
      await db.closePool();
    }
  }
}

if (require.main === module) {
  runExpiryEngineTests()
    .then(() => process.exit(0))
    .catch((err) => {
      console.error('\n[TEST FAILED] Fixture-scoped expiry alert test error:', err.message);
      process.exit(1);
    });
}

module.exports = runExpiryEngineTests;
