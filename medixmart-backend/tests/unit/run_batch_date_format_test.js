/**
 * Focused controller tests for batch date-only formatting.
 * Uses Node built-ins and a mocked database so PostgreSQL is not required.
 */
const assert = require('assert');
const Module = require('module');
const path = require('path');

let calls = [];
let failureMode = null;
let activeClient = null;
const dateRows = {
  received_date: '2026-01-01',
  expiry_date: '2027-01-01'
};
const db = {
  getClient: async () => {
    activeClient = {
      released: false,
      releaseCount: 0,
      query: async (sql, params = []) => {
        calls.push({ sql, params, client: activeClient });
        if (sql === 'ROLLBACK' && failureMode && failureMode.rollbackError) {
          throw failureMode.rollbackError;
        }
        if (sql === 'BEGIN' || sql === 'COMMIT' || sql === 'ROLLBACK') return { rows: [] };
        if (sql.includes('FROM medicines')) {
          if (failureMode === 'medicine') return { rows: [] };
          return { rows: [{ id: 1, name: 'Medicine', is_active: true }] };
        }
        if (sql.includes('FROM suppliers')) {
          if (failureMode === 'supplier') return { rows: [] };
          return { rows: [{ id: 2, name: 'Supplier', is_active: true }] };
        }
        if (sql.includes('generate_expiry_alerts_for_batches')) {
          if (failureMode?.kind === 'expiry') throw failureMode.error;
          return { rows: [] };
        }
        if (sql.includes('INSERT INTO batches')) {
          if (failureMode && failureMode.kind === 'insert') throw failureMode.error;
          return { rows: [{ id: 9, medicine_id: 1, supplier_id: 2, batch_number: 'B-9', initial_quantity: 5, current_quantity: 5, purchase_price: '1.00', selling_price: '2.00', ...dateRows, is_active: true, created_at: 'created', updated_at: 'updated' }] };
        }
        throw new Error(`Unexpected client query: ${sql}`);
      },
      release() { this.releaseCount += 1; this.released = true; }
    };
    return activeClient;
  },
  query: async (sql, params = []) => {
    calls.push({ sql, params, client: null });
    if (sql.includes('COUNT(*)')) return { rows: [{ total: '1' }] };
    return { rows: [{ id: 9, medicine_id: 1, supplier_id: 2, batch_number: 'B-9', current_quantity: 5, estimated_return_value: '5.00', supplier_name: 'Supplier', ...dateRows }] };
  }
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  if (request === '../config/environment') return { business: { timezone: 'Asia/Colombo', expiryWindowMonths: 3 } };
  if (request === '../utils/businessDate') return () => '2026-12-26';
  return originalLoad.call(this, request, parent, isMain);
};
let controller;
try {
  controller = require(path.resolve(__dirname, '../../src/controllers/batch.controller'));
} finally {
  Module._load = originalLoad;
}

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

const validCreateRequest = { body: { medicine_id: 1, supplier_id: 2, batch_number: 'B-9', initial_quantity: 5, purchase_price: '1.00', selling_price: '2.00', received_date: '2026-01-01', expiry_date: '2027-01-01' } };

async function expectCreateFailure(mode, expectedField, originalError = null) {
  calls = [];
  failureMode = typeof mode === 'object'
    ? mode
    : mode === 'insert'
      ? { kind: 'insert', error: originalError }
      : mode;
  const failureKind = typeof failureMode === 'object' ? failureMode.kind : failureMode;
  const expected = failureMode.error || null;
  let caught;
  try {
    await controller.createBatch(validCreateRequest, response());
  } catch (error) {
    caught = error;
  }
  if (expected) assert.strictEqual(caught, expected, 'The original insert error must be rethrown');
  else {
    assert.strictEqual(caught.name, 'ValidationError');
    assert.ok(caught.details.some((detail) => detail.field === expectedField));
  }
  const labels = calls.map((call) => {
    if (call.sql === 'BEGIN' || call.sql === 'COMMIT' || call.sql === 'ROLLBACK') return call.sql;
    if (call.sql.includes('FROM medicines')) return 'MEDICINE';
    if (call.sql.includes('FROM suppliers')) return 'SUPPLIER';
    if (call.sql.includes('INSERT INTO batches')) return 'INSERT';
    if (call.sql.includes('generate_expiry_alerts_for_batches')) return 'EXPIRY';
    return 'UNKNOWN';
  });
  const expectedLabels = failureKind === 'medicine'
    ? ['BEGIN', 'MEDICINE', 'ROLLBACK']
    : failureKind === 'supplier'
      ? ['BEGIN', 'MEDICINE', 'SUPPLIER', 'ROLLBACK']
      : ['BEGIN', 'MEDICINE', 'SUPPLIER', 'INSERT', 'ROLLBACK'];
  if (failureKind === 'expiry') expectedLabels.splice(-1, 0, 'EXPIRY');
  assert.deepStrictEqual(labels, expectedLabels);
  assert.strictEqual(activeClient.released, true);
  assert.strictEqual(activeClient.releaseCount, 1, 'client.release() must be called exactly once');
  assert.ok(calls.every((call) => call.client === activeClient), 'All transaction queries must use one client');
  failureMode = null;
}

async function testBatchNumericTypeValidation() {
  await assert.rejects(
    controller.createBatch({ body: { ...validCreateRequest.body, initial_quantity: 2147483648 } }, response()),
    error => error.details.some(d => d.field === 'initial_quantity' && d.message.includes('2147483647'))
  );
  const invalidValues = [[9], { toString: () => '9' }, true];
  for (const field of ['medicine_id', 'supplier_id', 'initial_quantity', 'purchase_price', 'selling_price']) {
    for (const value of invalidValues) {
      calls = [];
      const body = { ...validCreateRequest.body, [field]: value };
      await assert.rejects(
        controller.createBatch({ body }, response()),
        (error) => error.name === 'ValidationError' && error.details.some((detail) => detail.field === field),
        `${field} should reject non-primitive numeric input`
      );
      assert.strictEqual(calls.length, 0, 'Invalid field types must fail before database access');
    }
  }

  for (const id of [[9], { toString: () => '9' }, true]) {
    calls = [];
    await assert.rejects(
      controller.getBatchById({ params: { id } }, response()),
      (error) => error.name === 'ValidationError'
    );
    assert.strictEqual(calls.length, 0, 'Invalid batch ID types must fail before database access');
  }
  console.log('[PASS] Batch IDs, quantities, and prices reject arrays, objects, and booleans before database access');
}

async function run() {
  console.log('Starting batch date-format controller tests');

  calls = [];
  for (const query of [{ page: '1x' }, { page: '21474838', limit: '100' }, { status: ['expired'] },
    { medicine_id: ['1'] }, { include_empty: ['true'] }, { limit: '1.2' }]) {
    await assert.rejects(controller.listBatches({ query }, response()), { name: 'ValidationError' });
  }
  for (const query of [{ months: ['1'] }, { page: '21474838', limit: '100' }, { group_by: ['supplier'] }]) {
    await assert.rejects(controller.listExpiringBatches({ query }, response()), { name: 'ValidationError' });
  }
  assert.equal(calls.length, 0);
  for (const [status, include_empty, hidesEmpty] of [
    ['all', 'false', false], ['expired', 'true', false], ['expired', 'false', true],
    ['expiring_soon', 'true', false], ['available', 'false', true]
  ]) {
    calls = [];
    await controller.listBatches({ query: { status, include_empty } }, response());
    assert.equal(calls[0].sql.includes('b.current_quantity > 0'), hidesEmpty);
  }
  calls = [];
  const listRes = response();
  await controller.listBatches({ query: {} }, listRes);
  assert.strictEqual(listRes.statusCode, 200);
  assertDateStrings(listRes.body.data[0]);
  assertDateFormattingSql(calls.find((call) => call.sql.includes('FROM batches b') && call.sql.includes('LIMIT')));
  const listQuery = calls.find((call) => call.sql.includes('FROM batches b') && call.sql.includes('LIMIT'));
  assert.match(listQuery.sql, /INTERVAL '1 month'/);
  assert.ok(listQuery.params.includes(3), 'Batch list should use configured expiry window');
  calls = [];
  await controller.listBatches({ query: { status: 'expiring_soon' } }, response());
  const expiringListQuery = calls.find((call) => call.sql.includes('LIMIT'));
  assert.ok(expiringListQuery.params.includes(3), 'expiring_soon list filter should use configured window');
  assert.match(expiringListQuery.sql, /b\.expiry_date <= \(\$\d+::date \+ \(\$\d+::int \* INTERVAL '1 month'\)\)/);
  console.log('[PASS] GET /api/batches returns date-only strings and formats both SQL fields');

  calls = [];
  await controller.listExpiringBatches({ query: { include_empty: 'true', include_expired: 'true' } }, response());
  assert.match(calls[0].sql, /WHEN b\.current_quantity = 0 THEN 'depleted'\s+WHEN b\.expiry_date </);
  calls = [];
  const expiringRes = response();
  await controller.listExpiringBatches({ query: {} }, expiringRes);
  assert.strictEqual(expiringRes.statusCode, 200);
  assertDateStrings(expiringRes.body.data[0]);
  assertDateFormattingSql(calls[0]);
  assert.strictEqual(calls[0].params[1], 3, 'Default expiring endpoint uses configured window');
  calls = [];
  await controller.listExpiringBatches({ query: { months: '5' } }, response());
  assert.strictEqual(calls[0].params[1], 5, 'Expiring endpoint should honor explicit months override');
  for (const months of ['0', '37', 'abc']) {
    await assert.rejects(
      controller.listExpiringBatches({ query: { months } }, response()),
      (error) => error.name === 'ValidationError'
    );
  }
  console.log('[PASS] GET /api/batches/expiring returns date-only strings and formats both SQL fields');

  calls = [];
  const detailRes = response();
  await controller.getBatchById({ params: { id: '9' } }, detailRes);
  assert.strictEqual(detailRes.statusCode, 200);
  assertDateStrings(detailRes.body.data);
  assertDateFormattingSql(calls[0]);
  assert.match(calls[0].sql, /INTERVAL '1 month'/);
  assert.strictEqual(calls[0].params[2], 3, 'Detail status should use configured expiry window');
  console.log('[PASS] GET /api/batches/:id returns date-only strings and formats both SQL fields');

  calls = [];
  failureMode = null;
  const createRes = response();
  await controller.createBatch(validCreateRequest, createRes);
  assert.strictEqual(createRes.statusCode, 201);
  assertDateStrings(createRes.body.data);
  const insertCall = calls.find((call) => call.sql.includes('INSERT INTO batches'));
  assertDateFormattingSql(insertCall);
  assert.deepStrictEqual(Object.keys(createRes.body.data).sort(), ['batch_number', 'created_at', 'current_quantity', 'expiry_date', 'id', 'initial_quantity', 'is_active', 'medicine_id', 'purchase_price', 'received_date', 'selling_price', 'supplier_id', 'updated_at'].sort());
  assert.deepStrictEqual(calls.map((call) => call.sql === 'BEGIN' || call.sql === 'COMMIT' ? call.sql : call.sql.includes('FROM medicines') ? 'MEDICINE' : call.sql.includes('FROM suppliers') ? 'SUPPLIER' : call.sql.includes('INSERT INTO batches') ? 'INSERT' : call.sql.includes('generate_expiry_alerts_for_batches') ? 'EXPIRY' : 'UNKNOWN'), ['BEGIN', 'MEDICINE', 'SUPPLIER', 'INSERT', 'EXPIRY', 'COMMIT']);
  assert.deepStrictEqual(calls[4].params, [3, [9]]);
  assert.match(calls.find((call) => call.sql.includes('FROM medicines')).sql, /FOR UPDATE/i, 'Medicine status must be locked through batch creation');
  assert.match(calls.find((call) => call.sql.includes('FROM suppliers')).sql, /FOR UPDATE/i, 'Supplier status must be locked through batch creation');
  assert.ok(calls.every((call) => call.client === activeClient), 'All createBatch queries must use the same client');
  assert.strictEqual(activeClient.released, true);
  assert.strictEqual(activeClient.releaseCount, 1, 'client.release() must be called exactly once after success');
  console.log('[PASS] POST /api/batches preserves response and date formatting; uses one client in transaction order and releases it');

  await expectCreateFailure({ kind: 'expiry', error: new Error('reconciliation failure') });
  console.log('[PASS] Expiry reconciliation failure rolls back the receipt before client release');
  await expectCreateFailure('medicine', 'medicine_id');
  console.log('[PASS] Medicine validation failure rolls back, releases client, and preserves ValidationError');
  await expectCreateFailure('supplier', 'supplier_id');
  console.log('[PASS] Supplier validation failure rolls back, releases client, and preserves ValidationError');
  const insertError = new Error('insert failed');
  await expectCreateFailure('insert', null, insertError);
  console.log('[PASS] Insert failure rolls back, releases client, and rethrows the original error');
  const rollbackInsertError = new Error('original insert failed');
  const rollbackError = new Error('rollback failed');
  await expectCreateFailure({ kind: 'insert', error: rollbackInsertError, rollbackError }, null);
  console.log('[PASS] Original insert error is preserved when rollback also fails; client releases exactly once');

  await testBatchNumericTypeValidation();

  console.log('All batch date-format controller tests passed');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
