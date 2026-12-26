/**
 * Focused controller tests for batch date-only formatting.
 * Uses Node built-ins and a mocked database so PostgreSQL is not required.
 */
const assert = require('assert');
const Module = require('module');
const path = require('path');

const calls = [];
const dateRows = {
  received_date: '2026-01-01',
  expiry_date: '2027-01-01'
};
// UTC-midnight Date inputs would shift to the previous local calendar day in
// time zones west of UTC if serialized with local Date getters.
const timezoneEdgeDates = {
  received_date: new Date('2026-01-01T00:00:00.000Z'),
  expiry_date: new Date('2027-01-01T00:00:00.000Z')
};
const db = {
  query: async (sql, params = []) => {
    calls.push({ sql, params });
    if (sql.includes('COUNT(*)')) return { rows: [{ total: '1' }] };
    if (sql.includes('SELECT id, name, is_active FROM medicines')) {
      return { rows: [{ id: 1, name: 'Medicine', is_active: true }] };
    }
    if (sql.includes('SELECT id, name, is_active FROM suppliers')) {
      return { rows: [{ id: 2, name: 'Supplier', is_active: true }] };
    }
    if (sql.includes('INSERT INTO batches')) {
      assert.strictEqual(timezoneEdgeDates.received_date.toISOString(), '2026-01-01T00:00:00.000Z');
      return { rows: [{ id: 9, medicine_id: 1, supplier_id: 2, batch_number: 'B-9', initial_quantity: 5, current_quantity: 5, purchase_price: '1.00', selling_price: '2.00', ...dateRows, is_active: true, created_at: 'created', updated_at: 'updated' }] };
    }
    return { rows: [{ id: 9, medicine_id: 1, supplier_id: 2, batch_number: 'B-9', current_quantity: 5, estimated_return_value: '5.00', supplier_name: 'Supplier', ...dateRows }] };
  }
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  return originalLoad.call(this, request, parent, isMain);
};
const controller = require(path.resolve(__dirname, '../../src/controllers/batch.controller'));
Module._load = originalLoad;

function response() {
  return { statusCode: 200, body: null, status(code) { this.statusCode = code; return this; }, json(body) { this.body = body; return this; } };
}
function assertDateStrings(row) {
  assert.strictEqual(row.received_date, '2026-01-01');
  assert.strictEqual(row.expiry_date, '2027-01-01');
  assert.strictEqual(typeof row.received_date, 'string');
  assert.strictEqual(typeof row.expiry_date, 'string');
}
function assertDateFormattingSql(call) {
  assert.match(call.sql, /TO_CHAR\(\s*(?:b\.)?received_date,\s*'YYYY-MM-DD'\)\s+AS\s+received_date/i);
  assert.match(call.sql, /TO_CHAR\(\s*(?:b\.)?expiry_date,\s*'YYYY-MM-DD'\)\s+AS\s+expiry_date/i);
}

async function run() {
  console.log('Starting batch date-format controller tests');

  calls.length = 0;
  const listRes = response();
  await controller.listBatches({ query: {} }, listRes);
  assert.strictEqual(listRes.statusCode, 200);
  assertDateStrings(listRes.body.data[0]);
  assertDateFormattingSql(calls.find((call) => call.sql.includes('FROM batches b') && call.sql.includes('LIMIT')));
  console.log('[PASS] GET /api/batches returns date-only strings and formats both SQL fields');

  calls.length = 0;
  const expiringRes = response();
  await controller.listExpiringBatches({ query: {} }, expiringRes);
  assert.strictEqual(expiringRes.statusCode, 200);
  assertDateStrings(expiringRes.body.data[0]);
  assertDateFormattingSql(calls[0]);
  console.log('[PASS] GET /api/batches/expiring returns date-only strings and formats both SQL fields');

  calls.length = 0;
  const detailRes = response();
  await controller.getBatchById({ params: { id: '9' } }, detailRes);
  assert.strictEqual(detailRes.statusCode, 200);
  assertDateStrings(detailRes.body.data);
  assertDateFormattingSql(calls[0]);
  console.log('[PASS] GET /api/batches/:id returns date-only strings and formats both SQL fields');

  calls.length = 0;
  const createRes = response();
  await controller.createBatch({ body: { medicine_id: 1, supplier_id: 2, batch_number: 'B-9', initial_quantity: 5, purchase_price: '1.00', selling_price: '2.00', received_date: '2026-01-01', expiry_date: '2027-01-01' } }, createRes);
  assert.strictEqual(createRes.statusCode, 201);
  assertDateStrings(createRes.body.data);
  assertDateFormattingSql(calls.find((call) => call.sql.includes('INSERT INTO batches')));
  assert.deepStrictEqual(Object.keys(createRes.body.data).sort(), ['batch_number', 'created_at', 'current_quantity', 'expiry_date', 'id', 'initial_quantity', 'is_active', 'medicine_id', 'purchase_price', 'received_date', 'selling_price', 'supplier_id', 'updated_at'].sort());
  console.log('[PASS] POST /api/batches preserves its direct created-batch response structure and formats dates');

  console.log('All batch date-format controller tests passed');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
