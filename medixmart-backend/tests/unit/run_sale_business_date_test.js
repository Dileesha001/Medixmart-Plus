const assert = require('assert');
const Module = require('module');
const path = require('path');

const BUSINESS_DATE = '2026-01-02';
const calls = [];
const client = {
  async query(sql, params = []) {
    calls.push({ sql, params });
    if (sql === 'BEGIN' || sql === 'COMMIT' || sql === 'ROLLBACK') return { rows: [] };
    if (sql.includes('FROM batches b') && sql.includes('ORDER BY b.expiry_date')) {
      return { rows: [{ id: 11, batch_number: 'FEFO-11', current_quantity: 4, selling_price: '3.00', expiry_date: '2026-01-02', medicine_name: 'Medicine' }] };
    }
    if (sql.includes('INSERT INTO sales')) return { rows: [{ id: 5, invoice_number: 'INV-1' }] };
    if (sql.includes('INSERT INTO sale_items')) return { rows: [{ id: 7 }] };
    return { rows: [] };
  },
  release() {}
};
const db = { getClient: async () => client };
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  if (request === '../utils/businessDate') return () => BUSINESS_DATE;
  return originalLoad.call(this, request, parent, isMain);
};
const saleService = require(path.resolve(__dirname, '../../src/services/sale.service'));
Module._load = originalLoad;

async function run() {
  await saleService.createSale({ items: [{ medicine_id: 3, quantity: 1 }] }, 2);
  const eligibilityQuery = calls.find((call) => call.sql.includes('FROM batches b') && call.sql.includes('ORDER BY b.expiry_date'));
  assert.ok(eligibilityQuery.sql.includes('b.expiry_date >= $2::date'));
  assert.deepStrictEqual(eligibilityQuery.params, [3, BUSINESS_DATE]);
  console.log('[PASS] Sale FEFO eligibility receives the shared business date as a SQL parameter');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
