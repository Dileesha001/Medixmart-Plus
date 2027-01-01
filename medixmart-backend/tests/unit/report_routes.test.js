const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

// Isolated route-handler tests: no live database or external dependencies.
// Authentication and PostgreSQL execution require separate integration tests.
const source = fs.readFileSync(path.join(__dirname, '../../src/routes/report.routes.js'), 'utf8');
function harness(rows = []) {
  const handlers = {};
  const calls = [];
  const middleware = [];
  const auth = () => {};
  const role = (...roles) => { middleware.push(roles); return () => {}; };
  const router = { use: () => {}, get: (url, handler) => { handlers[url] = handler; } };
  const dependencies = {
    express: { Router: () => router },
    '../config/db': { query: async (sql, params) => { calls.push({ sql, params }); return { rows }; } },
    '../config/environment': { business: { timezone: 'Asia/Colombo' } },
    '../middleware/auth': auth,
    '../middleware/roles': role,
    '../utils/asyncHandler': fn => fn,
    '../utils/response': { successResponse: (_res, data) => JSON.parse(JSON.stringify(data)) },
    '../utils/errors': require('../../src/utils/errors')
  };
  vm.runInNewContext(source, { module: { exports: {} }, require: name => {
    assert.ok(Object.hasOwn(dependencies, name), 'Unexpected dependency: ' + name);
    return dependencies[name];
  } });
  return { handlers, calls, middleware };
}

test('report routes declare the same roles as the sales API', () => {
  const h = harness();
  assert.deepEqual(h.middleware, [['admin', 'pharmacist']]);
  assert.deepEqual(Object.keys(h.handlers), ['/sales', '/stock']);
});

test('invalid and reversed sales dates never query the database', async () => {
  const h = harness();
  for (const query of [
    {}, { from: '2026-02-30', to: '2026-03-01' },
    { from: '2026-12-31', to: '2026-01-01' },
    { from: '2024-01-01', to: '2026-01-01' },
    { from: ['2026-01-01'], to: '2026-01-01' }
  ]) {
    await assert.rejects(h.handlers['/sales']({ query }, {}), { name: 'ValidationError' });
  }
  assert.equal(h.calls.length, 0);
});

test('sales totals retain exact cents and parameterize inclusive local dates', async () => {
  const h = harness([
    { total_amount: '0.10', paid_amount: '0.10', credit_amount: '0.00' },
    { total_amount: '0.20', paid_amount: '0.05', credit_amount: '0.15' }
  ]);
  const data = await h.handlers['/sales']({ query: { from: '2026-12-01', to: '2026-12-31' } }, {});
  assert.deepEqual(data.totals, { transactions: 2, total_amount: '0.30', paid_amount: '0.15', credit_amount: '0.15' });
  assert.equal(JSON.stringify(h.calls[0].params), JSON.stringify(['2026-12-01', '2026-12-31', 'Asia/Colombo']));
  assert.match(h.calls[0].sql, /\$2::date \+ 1/);
});

test('empty sales and stock return zero totals', async () => {
  const h = harness();
  const sales = await h.handlers['/sales']({ query: { from: '2026-12-01', to: '2026-12-01' } }, {});
  assert.deepEqual(sales.totals, { transactions: 0, total_amount: '0.00', paid_amount: '0.00', credit_amount: '0.00' });
  const stock = await h.handlers['/stock']({}, {});
  assert.deepEqual(stock.totals, { medicines: 0, total_stock: 0, sellable_stock: 0, low_stock: 0 });
});

test('stock separates physical stock and sellable stock and includes threshold equality', async () => {
  const h = harness([
    { total_stock: '20', sellable_stock: '5', reorder_level: 5 },
    { total_stock: '12', sellable_stock: '12', reorder_level: 5 },
    { total_stock: '0', sellable_stock: '0', reorder_level: 0 }
  ]);
  const data = await h.handlers['/stock']({}, {});
  assert.deepEqual(data.rows.map(r => r.low_stock), [true, false, true]);
  assert.deepEqual(data.totals, { medicines: 3, total_stock: 32, sellable_stock: 17, low_stock: 2 });
  assert.match(h.calls[0].sql, /b\.expiry_date >= \(CURRENT_TIMESTAMP AT TIME ZONE \$1\)::date/);
  assert.equal(JSON.stringify(h.calls[0].params), JSON.stringify(['Asia/Colombo']));
  assert.match(h.calls[0].sql, /b\.is_active = TRUE/);
});

test('row limits fail rather than returning silently truncated totals', async () => {
  const h = harness(Array(10001).fill({}));
  await assert.rejects(h.handlers['/sales']({ query: { from: '2026-12-01', to: '2026-12-01' } }, {}), { name: 'ValidationError' });
  await assert.rejects(h.handlers['/stock']({}, {}), { name: 'ValidationError' });
});
