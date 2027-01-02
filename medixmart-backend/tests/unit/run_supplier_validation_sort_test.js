/**
 * Focused unit tests for supplier ID bounds and safe sort selection.
 * Uses Node built-ins and a mocked database.
 */
const assert = require('assert');
const Module = require('module');
const path = require('path');

const queries = [];
const db = {
  query: async (sql, params = []) => {
    queries.push({ sql, params });
    if (sql.includes('COUNT(*)')) return { rows: [{ total: '0' }] };
    return { rows: [{ id: Number(params[0]) || 1, name: 'Supplier' }] };
  }
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  return originalLoad.call(this, request, parent, isMain);
};
const controller = require(path.resolve(__dirname, '../../src/controllers/supplier.controller'));
Module._load = originalLoad;

function response() {
  return { statusCode: 200, body: null, status(code) { this.statusCode = code; return this; }, json(body) { this.body = body; return this; } };
}

async function expectValidationError(promise) {
  await assert.rejects(promise, (error) => error.name === 'ValidationError');
}

async function testSupplierIds() {
  const validIds = ['1', '2147483647'];
  for (const value of validIds) {
    queries.length = 0;
    const res = response();
    await controller.getSupplierById({ params: { id: value } }, res);
    assert.strictEqual(queries[0].params[0], Number(value));
  }

  const invalidIds = ['0', '-1', '1.5', 'abc', '2147483648', '9007199254740992'];
  for (const value of invalidIds) {
    await expectValidationError(controller.getSupplierById({ params: { id: value } }, response()));
  }
  console.log('[PASS] Supplier IDs accept 1..2147483647 and reject invalid, oversized, and unsafe values');
}

async function testSupplierSorting() {
  for (const query of [{ page: '1x' }, { page: '21474838', limit: '100' }, { search: ['a'] }, { sortBy: ['name'] }]) {
    await expectValidationError(controller.listSuppliers({ query }, response()));
  }
  const validSorts = [
    ['name', 'ORDER BY name ASC, id ASC'],
    ['created_at', 'ORDER BY created_at ASC, id ASC']
  ];
  for (const [sortBy, expected] of validSorts) {
    queries.length = 0;
    await controller.listSuppliers({ query: { sortBy } }, response());
    assert.ok(queries[1].sql.includes(expected), `Expected ${sortBy} sorting`);
  }

  for (const sortBy of ['constructor', 'toString', '__proto__', 'not_allowed']) {
    queries.length = 0;
    await controller.listSuppliers({ query: { sortBy } }, response());
    assert.ok(queries[1].sql.includes('ORDER BY name ASC, id ASC'), `${sortBy} should fall back to name`);
  }
  console.log('[PASS] Allowed sort columns work; invalid and prototype values fall back to name');
}

async function testSupplierSearchIncludesEmail() {
  queries.length = 0;
  await controller.listSuppliers({ query: { search: 'supplier@example.test' } }, response());
  const dataQuery = queries.find((query) => query.sql.includes('ORDER BY'));
  assert.match(dataQuery.sql, /COALESCE\(email, ''\) ILIKE \$\d+/i);
  assert.ok(dataQuery.params.includes('%supplier@example.test%'));
  console.log('[PASS] Supplier search includes email using a parameterized pattern');
}

async function run() {
  console.log('Starting supplier validation and sorting tests');
  await testSupplierIds();
  await testSupplierSorting();
  await testSupplierSearchIncludesEmail();
  console.log('All supplier validation and sorting tests passed');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
