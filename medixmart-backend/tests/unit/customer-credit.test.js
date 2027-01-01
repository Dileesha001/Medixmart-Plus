const { test, beforeEach } = require('node:test');
const assert = require('node:assert/strict');
const dbPath = require.resolve('../../src/config/db');
let calls, replies, released;
const client = {
  async query(sql, values) {
    calls.push({ sql, values });
    const result = replies.shift();
    if (result instanceof Error) throw result;
    return result || { rows: [] };
  },
  release() { released = true; }
};
require.cache[dbPath] = {
  id: dbPath, filename: dbPath, loaded: true,
  exports: { getClient: async () => client }
};
const { recordPayment } = require('../../src/controllers/customer.controller');
beforeEach(() => { calls = []; replies = []; released = false; });
function response() {
  return { status(code) { this.code = code; return this; }, json(body) { this.body = body; } };
}
test('payment and balance update commit together', async () => {
  replies.push({}, { rows: [{ sufficient: true }] }, { rows: [{ id: 8 }] }, { rows: [{ current_balance: '25.00' }] }, {});
  const res = response();
  await recordPayment({ params: { id: '1' }, user: { id: 2 }, body: { amount: '5.00', payment_method: 'cash' } }, res);
  assert.equal(res.code, 201);
  assert.equal(res.body.data.current_balance, '25.00');
  assert.equal(calls[0].sql, 'BEGIN');
  assert.equal(calls.at(-1).sql, 'COMMIT');
  assert.equal(released, true);
});
test('overpayment rolls back without recording a payment', async () => {
  replies.push({}, { rows: [{ sufficient: false }] }, {});
  await assert.rejects(recordPayment({ params: { id: '1' }, user: { id: 2 }, body: { amount: '50', payment_method: 'cash' } }, response()), { code: 'VALIDATION_ERROR' });
  assert.equal(calls.at(-1).sql, 'ROLLBACK');
  assert.equal(released, true);
  assert.equal(calls.length, 3);
});
test('rejects invalid payment amounts before opening a transaction', async () => {
  await assert.rejects(recordPayment({ params: { id: '1' }, body: { amount: '-1', payment_method: 'cash' } }, response()), { code: 'VALIDATION_ERROR' });
  assert.equal(calls.length, 0);
});
