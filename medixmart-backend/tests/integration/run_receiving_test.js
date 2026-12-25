const assert = require('node:assert/strict');
const request = require('supertest');
const jwt = require('jsonwebtoken');
const db = require('../../src/config/db');
const app = require('../../src/app');
const config = require('../../src/config/environment');

async function run() {
  const client = await db.getClient();
  const original = db.query;
  try {
    await client.query('BEGIN');
    db.query = client.query.bind(client);
    const tag = 'receive-test-' + Date.now();
    const admin = (await db.query("SELECT id FROM users WHERE role='admin' AND is_active LIMIT 1")).rows[0];
    const token = jwt.sign({sub: admin.id}, config.jwt.secret, {expiresIn:'2m'});
    const auth = req => req.set('Authorization', 'Bearer ' + token);
    await request(app).post('/api/batches').send({}).expect(401);
    const supplier = (await auth(request(app).post('/api/suppliers')).send({name:tag,phone:'0000000000'}).expect(201)).body.data;
    const list = await auth(request(app).get('/api/suppliers')).query({search:tag,is_active:'true'}).expect(200);
    assert.equal(list.body.data[0].id,supplier.id);
    const category = await db.query('INSERT INTO categories(name) VALUES($1) RETURNING id',[tag]);
    const med = await db.query('INSERT INTO medicines(name,category_id,selling_price) VALUES($1,$2,22) RETURNING id',[tag,category.rows[0].id]);
    const payload = {medicine_id:med.rows[0].id,supplier_id:supplier.id,batch_number:tag,
      initial_quantity:12,purchase_price:'10.25',selling_price:'25.75',received_date:'2025-01-01',expiry_date:'2099-01-01'};
    const send = data => auth(request(app).post('/api/batches')).send({...payload,...data});
    for (const invalid of [{selling_price:null},{selling_price:'12.345'},{initial_quantity:-1},{expiry_date:'2020-01-01'},{received_date:'2099-01-01'},{expiry_date:'2026-02-30'}]) {
      const result = await send(invalid);
      assert.ok([400,422].includes(result.status),result.text);
    }
    const saved = await send({}).expect(201);
    const stock = await db.query('SELECT *,received_date::text AS received,expiry_date::text AS expiry FROM batches WHERE medicine_id=$1',[payload.medicine_id]);
    assert.equal(stock.rowCount,1);
    const row = stock.rows[0];
    assert.equal(row.id,saved.body.data.id);
    assert.equal(row.current_quantity,12);
    assert.equal(row.supplier_id,supplier.id);
    assert.equal(row.purchase_price,'10.25');
    assert.equal(row.selling_price,'25.75');
    assert.equal(row.received,payload.received_date);
    assert.equal(row.expiry,payload.expiry_date);
    const item = await auth(request(app).get('/api/medicines/'+payload.medicine_id)).expect(200);
    assert.equal(Number(item.body.data.available_stock),12);
    await send({}).expect(409);
    console.log('Receive stock integration passed');
  } finally {
    db.query = original;
    await client.query('ROLLBACK');
    client.release();
  }
}
run().catch(e=>{console.error(e);process.exitCode=1;}).finally(()=>db.closePool());