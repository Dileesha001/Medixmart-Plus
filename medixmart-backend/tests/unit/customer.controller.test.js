const { test, beforeEach } = require('node:test');
const assert = require('node:assert/strict');

const dbPath = require.resolve('../../src/config/db');
let queries;
let replies;
require.cache[dbPath] = {
  id: dbPath,
  filename: dbPath,
  loaded: true,
  exports: {
    query: async (sql, values) => {
      queries.push({ sql, values });
      const reply = replies.shift();
      if (reply instanceof Error) throw reply;
      return reply;
    }
  }
};
const customer = require('../../src/controllers/customer.controller');

beforeEach(() => {
  queries = [];
  replies = [];
});

function response() {
  return {
    status(code) { this.code = code; return this; },
    json(body) { this.body = body; return this; }
  };
}

test('creates a customer with an initial credit limit', async () => {
  replies.push({ rows: [{ id: 1, name: 'Test Customer' }] });
  const res = response();
  await customer.createCustomer({ body: { name: ' Test Customer ', phone: '0771234567' } }, res);
  assert.equal(res.code, 201);
  assert.deepEqual(queries[0].values, ['Test Customer', '0771234567', null, 5000]);
  assert.equal(res.body.data.id, 1);
});

test('rejects invalid dates and missing names', async () => {
  await assert.rejects(customer.createCustomer({ body: { name: '', phone: '0771234567' } }, response()), { code: 'VALIDATION_ERROR' });
  await assert.rejects(customer.createCustomer({ body: { name: 'Test', phone: '0771234567', date_of_birth: '2020-02-31' } }, response()), { code: 'VALIDATION_ERROR' });
  assert.equal(queries.length, 0);
});

test('reports duplicate phone numbers', async () => {
  replies.push(Object.assign(new Error('duplicate'), { code: '23505' }));
  await assert.rejects(customer.createCustomer({ body: { name: 'Test', phone: '0771234567' } }, response()), { code: 'RESOURCE_CONFLICT' });
});

test('lists customers with pagination metadata', async () => {
  replies.push({ rows: [{ total: '21' }] }, { rows: [{ id: 1 }] });
  const res = response();
  await customer.listCustomers({ query: { search: 'Test', page: '1', limit: '20' } }, res);
  assert.equal(res.body.meta.totalRecords, 21);
  assert.equal(res.body.meta.hasNextPage, true);
  assert.deepEqual(queries[1].values, ['%Test%', 20, 0]);
});

test('omits redundant ILIKE filter when customer search is empty', async () => {
  replies.push({ rows: [{ total: '5' }] }, { rows: [{ id: 1 }] });
  const res = response();
  await customer.listCustomers({ query: { page: '1', limit: '20' } }, res);
  assert.equal(res.body.meta.totalRecords, 5);
  assert.doesNotMatch(queries[0].sql, /ILIKE/);
  assert.deepEqual(queries[0].values, []);
  assert.deepEqual(queries[1].values, [20, 0]);
});

test('returns not found for a missing customer', async () => {
  replies.push({ rows: [] });
  await assert.rejects(customer.getCustomer({ params: { id: '12' } }, response()), { code: 'RESOURCE_NOT_FOUND' });
});
