// Run with the configured test PostgreSQL instance.
process.env.TZ = 'Asia/Colombo';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const db = require('../../src/config/db');
const customer = require('../../src/controllers/customer.controller');

function response() {
  return {
    status(code) { this.code = code; return this; },
    json(body) { this.body = body; return this; }
  };
}

test('customer birthdays survive create, read and edit in Asia/Colombo', async () => {
  const client = await db.getClient();
  const originalQuery = db.query;
  try {
    await client.query('BEGIN');
    await client.query(`CREATE TEMP TABLE customers (
      id SERIAL PRIMARY KEY, name text, phone text, date_of_birth date,
      credit_limit numeric DEFAULT 5000, current_balance numeric DEFAULT 0,
      is_active boolean DEFAULT true, created_at timestamp DEFAULT now(),
      updated_at timestamp DEFAULT now()
    ) ON COMMIT DROP`);
    db.query = (sql, values) => client.query(sql, values);
    const input = { name: 'Birthday Test', phone: '0771234567', date_of_birth: '2000-01-02' };
    const created = response();
    await customer.createCustomer({ body: input }, created);
    const id = created.body.data.id;
    assert.equal(created.body.data.date_of_birth, input.date_of_birth);
    const read = response();
    await customer.getCustomer({ params: { id } }, read);
    assert.equal(read.body.data.date_of_birth, input.date_of_birth);
    const list = response();
    await customer.listCustomers({ query: {} }, list);
    assert.equal(list.body.data[0].date_of_birth, input.date_of_birth);
    const updated = response();
    await customer.updateCustomer({ params: { id }, body: {
      ...input, name: 'Edited', date_of_birth: read.body.data.date_of_birth
    } }, updated);
    assert.equal(updated.body.data.date_of_birth, input.date_of_birth);
    const stored = await client.query("SELECT to_char(date_of_birth, 'YYYY-MM-DD') AS dob FROM customers WHERE id=$1", [id]);
    assert.equal(stored.rows[0].dob, input.date_of_birth);
    const noBirthday = response();
    await customer.updateCustomer({ params: { id }, body: { ...input, date_of_birth: null } }, noBirthday);
    assert.equal(noBirthday.body.data.date_of_birth, null);
  } finally {
    db.query = originalQuery;
    try { await client.query('ROLLBACK'); } finally {
      client.release();
      await db.closePool();
    }
  }
});
