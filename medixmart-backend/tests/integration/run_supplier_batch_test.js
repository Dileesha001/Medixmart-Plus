const assert = require('node:assert/strict');
const { randomBytes } = require('node:crypto');
const bcrypt = require('bcrypt');
const request = require('supertest');
const app = require('../../src/app');
const db = require('../../src/config/db');
const guard = require('./helpers/databaseSafety');
const applySchema = require('../../src/sql/init_db');
const businessDate = require('../../src/utils/businessDate');

const tag = randomBytes(8).toString('hex');
const users = [];
const batches = [];
let categoryId, medicineId, supplierId;

async function login(role) {
  const username = role + '_' + tag;
  const password = randomBytes(24).toString('hex');
  const user = await db.query(
    'INSERT INTO users (username, password_hash, role) VALUES ($1,$2,$3) RETURNING id',
    [username, await bcrypt.hash(password, 10), role]
  );
  users.push(user.rows[0].id);
  const login = await request(app).post('/api/auth/login').send({ username, password }).expect(200);
  return (method, path) => request(app)[method](path).auth(login.body.data.token, { type: 'bearer' });
}

async function cleanup() {
  if (!users.length) return;
  const client = await db.getClient();
  try {
    await client.query('BEGIN');
    await client.query('DELETE FROM batches WHERE id = ANY($1::int[]) AND medicine_id = $2', [batches, medicineId]);
    // Deleting stock invokes the low-stock trigger again.
    await client.query(
      "DELETE FROM alerts WHERE (reference_table = 'batches' AND reference_id = ANY($1::int[])) OR (reference_table = 'medicines' AND reference_id = $2)",
      [batches, medicineId]
    );
    if (medicineId) await client.query('DELETE FROM medicines WHERE id = $1', [medicineId]);
    if (supplierId) await client.query('DELETE FROM suppliers WHERE id = $1', [supplierId]);
    if (categoryId) await client.query('DELETE FROM categories WHERE id = $1', [categoryId]);
    await client.query('DELETE FROM users WHERE id = ANY($1::int[])', [users]);
    await client.query('COMMIT');
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
}

async function run() {
  await guard(db);
  await applySchema();
  const admin = await login('admin');
  const pharm = await login('pharmacist');
  const supplier = { name: 'Supply ' + tag, phone: '0771234567', email: tag + '@example.org' };
  await request(app).get('/api/suppliers').expect(401);
  await pharm('post', '/api/suppliers').send(supplier).expect(403);
  const created = await admin('post', '/api/suppliers').send(supplier).expect(201);
  supplierId = created.body.data.id;
  const supplierPath = '/api/suppliers/' + supplierId;
  await pharm('put', supplierPath).send(supplier).expect(403);
  await pharm('patch', supplierPath + '/deactivate').expect(403);
  await admin('put', supplierPath).send({ ...supplier, contact_person: 'Inventory' }).expect(200);
  assert.equal((await pharm('get', supplierPath).expect(200)).body.data.contact_person, 'Inventory');
  const suppliers = async is_active => (await pharm('get', '/api/suppliers')
    .query({ search: supplier.email, is_active }).expect(200)).body.data.map(row => row.id);
  assert.deepEqual(await suppliers('true'), [supplierId]);
  assert.deepEqual(await suppliers('false'), []);

  categoryId = (await db.query('INSERT INTO categories(name) VALUES ($1) RETURNING id', ['Category ' + tag])).rows[0].id;
  const medicine = { dosage_form: '   ', category_id: categoryId, name: 'Stock ' + tag, selling_price: 15, cost_price: 10, reorder_level: 5 };
  medicineId = (await admin('post', '/api/medicines').send(medicine).expect(201)).body.data.id;
  const medicinePath = '/api/medicines/' + medicineId;
  const initial = (await admin('get', medicinePath).expect(200)).body.data;
  assert.equal(initial.dosage_form, 'Tablet');
  await admin('put', medicinePath).send({ dosage_form: 'Capsule' }).expect(200);
  const unchanged = await admin('put', medicinePath).send({ dosage_form: '  ' }).expect(200);
  assert.equal(unchanged.body.data.dosage_form, 'Capsule');
  const today = businessDate();
  const future = days => new Date(Date.parse(today) + days * 86400000).toISOString().slice(0, 10);
  const receipt = {
    medicine_id: medicineId, supplier_id: supplierId, batch_number: 'late-' + tag,
    initial_quantity: 3, purchase_price: 10, selling_price: 15, received_date: today, expiry_date: future(12)
  };
  const receive = async (body, status) => {
    const result = await pharm('post', '/api/batches').send(body);
    if (result.status === 201) batches.push(result.body.data.id);
    assert.equal(result.status, status, JSON.stringify(result.body.error));
    return result.body.data;
  };
  await request(app).post('/api/batches').send(receipt).expect(401);
  for (const invalid of [{ initial_quantity: [1] }, { purchase_price: [3] }, { expiry_date: today }]) {
    await receive({ ...receipt, ...invalid }, 400);
  }
  const lowStock = async () => (await db.query(
    "SELECT id FROM alerts WHERE reference_table='medicines' AND reference_id=$1 AND alert_type='low_stock' AND NOT is_resolved",
    [medicineId]
  )).rows;
  const late = await receive(receipt, 201);
  await pharm('get', '/api/batches/' + late.id).expect(200);
  await request(app).get('/api/batches/' + late.id).expect(401);
  assert.equal(late.current_quantity, 3);
  const [low] = await lowStock();
  assert.ok(low);
  await receive(receipt, 409);
  const early = await receive({ ...receipt, batch_number: 'early-' + tag, expiry_date: future(2) }, 201);
  assert.deepEqual(await lowStock(), []);
  assert.equal((await db.query('SELECT is_resolved FROM alerts WHERE id=$1', [low.id])).rows[0].is_resolved, true);
  const warnings = await db.query(
    "SELECT reference_id FROM alerts WHERE reference_table='batches' AND reference_id=ANY($1::int[]) AND alert_type='expiry_warning' AND NOT is_resolved",
    [batches]
  );
  assert.deepEqual(warnings.rows.map(row => row.reference_id).sort((a, b) => a - b), [...batches].sort((a, b) => a - b));
  const ids = rows => rows.map(row => row.id);
  const list = await pharm('get', '/api/batches').query({ medicine_id: medicineId, supplier_id: supplierId }).expect(200);
  assert.deepEqual(ids(list.body.data), [early.id, late.id]);
  const grouped = await pharm('get', '/api/batches/expiring').query({ supplier_id: supplierId, group_by: 'supplier' }).expect(200);
  const page = await pharm('get', '/api/batches/expiring')
    .query({ supplier_id: supplierId, page: '2', limit: '1' }).expect(200);
  assert.deepEqual(ids(page.body.data), [late.id]);
  assert.equal(page.body.meta.has_next, false);
  assert.equal(grouped.body.data.length, 1);
  assert.equal(grouped.body.data[0].supplier_id, supplierId);
  assert.deepEqual(ids(grouped.body.data[0].batches), [early.id, late.id]);
  // Exercise expired-only and mixed inventory through the real list/detail SQL.
  await db.query("UPDATE batches SET received_date = CURRENT_DATE - 2, expiry_date = CURRENT_DATE - 1 WHERE id = ANY($1::int[])", [batches]);
  const held = (await pharm('get', medicinePath).expect(200)).body.data;
  assert.equal(held.available_stock, 0);
  assert.equal(held.is_expired_hold, true);
  assert.equal(held.earliest_batch_number, null);
  await db.query('UPDATE batches SET expiry_date = $1 WHERE id = $2', [future(2), early.id]);
  const detail = await pharm('get', medicinePath).expect(200);
  const catalog = await pharm('get', '/api/medicines').query({ search: tag, is_active: 'ALL' }).expect(200);
  for (const row of [detail.body.data, catalog.body.data.find(m => m.id === medicineId)]) {
    assert.equal(row.available_stock, 3);
    assert.equal(row.earliest_batch_number, early.batch_number);
    assert.equal(row.earliest_expiry_date, future(2));
    assert.equal(row.is_expired_hold, false);
  }
  await db.query('UPDATE batches SET current_quantity = 0 WHERE id = $1', [late.id]);
  const byStatus = async (status, include_empty) => (await pharm('get', '/api/batches')
    .query({ medicine_id: medicineId, status, include_empty }).expect(200)).body.data;
  assert.deepEqual(ids(await byStatus('all', 'false')), [late.id, early.id]);
  assert.deepEqual(ids(await byStatus('expired', 'false')), []);
  assert.deepEqual(ids(await byStatus('expired', 'true')), [late.id]);
  const expiredPage = await pharm('get', '/api/batches/expiring')
    .query({ supplier_id: supplierId, include_expired: true, include_empty: true }).expect(200);
  assert.deepEqual(ids(expiredPage.body.data), [late.id, early.id]);
  assert.equal(expiredPage.body.data[0].expiry_status, 'depleted');
  await admin('patch', supplierPath + '/deactivate').expect(200);
  assert.deepEqual(await suppliers('true'), []);
  assert.deepEqual(await suppliers('false'), [supplierId]);
  assert.deepEqual(await suppliers('all'), [supplierId]);
  await receive({ ...receipt, batch_number: 'inactive-s-' + tag }, 400);
  await admin('put', supplierPath).send({ ...supplier, is_active: true }).expect(200);
  await admin('patch', medicinePath + '/deactivate').expect(200);
  await receive({ ...receipt, batch_number: 'inactive-m-' + tag }, 400);
  assert.equal((await db.query('SELECT count(*)::int AS n FROM batches WHERE medicine_id=$1', [medicineId])).rows[0].n, 2);
}

run().finally(async () => {
  try { await cleanup(); } finally { await db.closePool(); }
}).catch(error => {
  console.error('[FAIL] Supplier and batch integration', error.code || error.name, error.stack?.split('\n').find(line => line.includes('run_supplier_batch_test')));
  process.exitCode = 1;
});
