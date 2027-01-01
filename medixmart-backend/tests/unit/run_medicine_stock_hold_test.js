/**
 * Focused Unit Test: Medicine `is_expired_hold` Stock Aggregation (PR #37 Fix)
 *
 * Verifies:
 * 1. Expired batches only (current_quantity > 0)  -> is_expired_hold = true,  available_stock = 0
 * 2. Expired and valid batches together           -> is_expired_hold = false, available_stock > 0
 * 3. Valid batches only                           -> is_expired_hold = false, available_stock > 0
 * 4. No batches (or only depleted / inactive)     -> is_expired_hold = false, available_stock = 0
 * 5. Expired (qty > 0) + depleted valid (qty = 0) -> is_expired_hold = true,  available_stock = 0
 * 6. Emitted SQL matches expected structure and contains no undefined $N placeholders.
 *
 * Uses Node built-ins only so it can run with or without PostgreSQL.
 */
const assert = require('assert');
const Module = require('module');
const path = require('path');

const TODAY = '2026-12-26';

const categories = [{ id: 1, name: 'General' }];
const medicines = [
  { id: 1, category_id: 1, name: 'ExpiredOnly', generic_name: null, brand: null, dosage_form: 'Tablet', strength: '500mg', selling_price: '10.00', cost_price: '6.00', reorder_level: 10, is_active: true },
  { id: 2, category_id: 1, name: 'ExpiredAndValid', generic_name: null, brand: null, dosage_form: 'Tablet', strength: '500mg', selling_price: '10.00', cost_price: '6.00', reorder_level: 10, is_active: true },
  { id: 3, category_id: 1, name: 'ValidOnly', generic_name: null, brand: null, dosage_form: 'Tablet', strength: '500mg', selling_price: '10.00', cost_price: '6.00', reorder_level: 10, is_active: true },
  { id: 4, category_id: 1, name: 'NoBatches', generic_name: null, brand: null, dosage_form: 'Tablet', strength: '500mg', selling_price: '10.00', cost_price: '6.00', reorder_level: 10, is_active: true },
  { id: 5, category_id: 1, name: 'ExpiredAndDepletedValid', generic_name: null, brand: null, dosage_form: 'Tablet', strength: '500mg', selling_price: '10.00', cost_price: '6.00', reorder_level: 10, is_active: true }
];
const batches = [
  // Case 1: Expired batches only, positive quantity
  { id: 101, medicine_id: 1, batch_number: 'B-EXP-1', current_quantity: 12, expiry_date: '2026-12-25', is_active: true },
  // Case 2: Expired and valid batches together
  { id: 201, medicine_id: 2, batch_number: 'B-MIX-EXP', current_quantity: 10, expiry_date: '2026-11-01', is_active: true },
  { id: 202, medicine_id: 2, batch_number: 'B-MIX-VAL', current_quantity: 25, expiry_date: '2027-08-15', is_active: true },
  // Case 3: Valid batches only
  { id: 301, medicine_id: 3, batch_number: 'B-VAL-1', current_quantity: 40, expiry_date: '2027-06-30', is_active: true },
  // Case 4: No batches (medicine id 4 has none)
  // Case 5: Active expired batch (qty > 0) + depleted valid batch (qty = 0)
  { id: 501, medicine_id: 5, batch_number: 'B-ED-EXP', current_quantity: 5, expiry_date: '2026-10-01', is_active: true },
  { id: 502, medicine_id: 5, batch_number: 'B-ED-DEP', current_quantity: 0, expiry_date: '2027-12-01', is_active: true }
];

function computeStockFields(sql, medicineId, params) {
  const dateMatch = sql.match(/b\.expiry_date >= \$(\d+)/);
  assert.ok(dateMatch, 'SQL must compare expiry against a business-date parameter');
  const businessDate = params[Number(dateMatch[1]) - 1];
  assert.match(businessDate, /^\d{4}-\d{2}-\d{2}$/);
  // Confirm SQL implements: has_expired AND available_stock = 0 (not bare BOOL_OR)
  assert.ok(
    /COALESCE\(BOOL_OR\(b\.expiry_date < \$\d+\), FALSE\)/.test(sql),
    'SQL must check expired batches against the business date'
  );
  assert.ok(
    /AND COALESCE\(SUM\(b\.current_quantity\) FILTER \(WHERE b\.expiry_date >= \$\d+\), 0\) = 0/.test(sql),
    'SQL must require available_stock = 0 for is_expired_hold'
  );
  assert.ok(
    /COALESCE\(SUM\(b\.current_quantity\) FILTER \(WHERE b\.expiry_date >= \$\d+\), 0\)::int AS available_stock/.test(sql),
    'SQL must preserve available_stock calculation'
  );

  // Evaluate exact SQL semantics: WHERE b.is_active = TRUE AND b.current_quantity > 0
  const activeStocked = batches.filter(
    (b) => b.medicine_id === medicineId && b.is_active === true && b.current_quantity > 0
  );
  const valid = activeStocked
    .filter((b) => b.expiry_date >= businessDate)
    .sort((a, b) => a.expiry_date.localeCompare(b.expiry_date) || a.id - b.id);
  const availableStock = valid.reduce((sum, b) => sum + b.current_quantity, 0);
  const hasExpired = activeStocked.some((b) => b.expiry_date < businessDate);
  const isExpiredHold = hasExpired && availableStock === 0;

  return {
    available_stock: availableStock,
    earliest_batch_number: valid[0] ? valid[0].batch_number : null,
    earliest_expiry_date: valid[0] ? valid[0].expiry_date : null,
    is_expired_hold: isExpiredHold
  };
}

function assertNoUndefinedSqlParams(sql, params) {
  const placeholders = [...sql.matchAll(/\$(\d+)/g)].map((m) => Number(m[1]));
  const unique = [...new Set(placeholders)];
  for (const idx of unique) {
    assert.ok(idx >= 1 && idx <= params.length, `SQL placeholder $${idx} has no matching param (params.length=${params.length})`);
    assert.notStrictEqual(params[idx - 1], undefined, `SQL param $${idx} is undefined`);
  }
}

const fakeDb = {
  query: async (sql, params = []) => {
    assertNoUndefinedSqlParams(sql, params);

    if (sql.includes('COUNT(*)')) {
      return { rows: [{ total: String(medicines.length) }] };
    }
    if (sql.includes('WHERE m.id = $2')) {
      const m = medicines.find((x) => x.id === Number(params[1]));
      if (!m) return { rows: [] };
      const cat = categories.find((c) => c.id === m.category_id);
        return { rows: [{ ...m, category_name: cat ? cat.name : null, ...computeStockFields(sql, m.id, params) }] };
    }
    return {
      rows: medicines.map((m) => {
        const cat = categories.find((c) => c.id === m.category_id);
        return { ...m, category_name: cat ? cat.name : null, ...computeStockFields(sql, m.id, params) };
      })
    };
  }
};

const origLoad = Module._load;
Module._load = function (req, parent, isMain) {
  if (req === '../config/db') return fakeDb;
  if (req === '../config/environment') return { business: { timezone: 'Asia/Colombo' } };
  if (req === '../utils/businessDate') return () => TODAY;
  return origLoad.call(this, req, parent, isMain);
};

let ctrl;
try {
  ctrl = require(path.resolve(__dirname, '../../src/controllers/medicine.controller'));
} finally {
  Module._load = origLoad;
}

function makeRes() {
  return {
    statusCode: 200,
    body: null,
    status(c) { this.statusCode = c; return this; },
    json(b) { this.body = b; return this; }
  };
}

async function run() {
  console.log('====================================================');
  console.log(' Starting Medicine is_expired_hold Unit Tests');
  console.log('====================================================');

  // List endpoint
  const listRes = makeRes();
  await ctrl.listMedicines({ query: { page: '1', limit: '20' } }, listRes);
  assert.strictEqual(listRes.statusCode, 200);
  const byId = Object.fromEntries(listRes.body.data.map((m) => [m.id, m]));

  // Case 1: Expired batches only, positive quantity -> TRUE
  assert.strictEqual(byId[1].available_stock, 0);
  assert.strictEqual(byId[1].is_expired_hold, true);
  assert.strictEqual(byId[1].earliest_batch_number, null);
  console.log('[PASS] Case 1: Expired batches only (qty > 0) -> is_expired_hold=true, available_stock=0');

  // Case 2: Expired and valid batches together -> FALSE
  assert.strictEqual(byId[2].available_stock, 25);
  assert.strictEqual(byId[2].is_expired_hold, false);
  assert.strictEqual(byId[2].earliest_batch_number, 'B-MIX-VAL');
  assert.strictEqual(byId[2].earliest_expiry_date, '2027-08-15');
  console.log('[PASS] Case 2: Expired + valid batches -> is_expired_hold=false, available_stock=25');

  // Case 3: Valid batches only -> FALSE
  assert.strictEqual(byId[3].available_stock, 40);
  assert.strictEqual(byId[3].is_expired_hold, false);
  assert.strictEqual(byId[3].earliest_batch_number, 'B-VAL-1');
  console.log('[PASS] Case 3: Valid batches only -> is_expired_hold=false, available_stock=40');

  // Case 4: No batches -> FALSE
  assert.strictEqual(byId[4].available_stock, 0);
  assert.strictEqual(byId[4].is_expired_hold, false);
  assert.strictEqual(byId[4].earliest_batch_number, null);
  console.log('[PASS] Case 4: No batches -> is_expired_hold=false, available_stock=0');

  // Edge case 5: Expired (qty > 0) + depleted valid (qty = 0) -> TRUE
  assert.strictEqual(byId[5].available_stock, 0);
  assert.strictEqual(byId[5].is_expired_hold, true);
  console.log('[PASS] Case 5: Expired (qty > 0) + depleted valid (qty = 0) -> is_expired_hold=true');

  // Detail endpoint check for Case 1 and Case 2
  const detailExp = makeRes();
  await ctrl.getMedicineById({ params: { id: '1' } }, detailExp);
  assert.strictEqual(detailExp.body.data.is_expired_hold, true);
  assert.strictEqual(detailExp.body.data.available_stock, 0);

  const detailMix = makeRes();
  await ctrl.getMedicineById({ params: { id: '2' } }, detailMix);
  assert.strictEqual(detailMix.body.data.is_expired_hold, false);
  assert.strictEqual(detailMix.body.data.available_stock, 25);
  console.log('[PASS] GET /api/medicines/:id matches list aggregation for both expired-only and mixed cases');

  console.log('====================================================');
  console.log(' All Medicine is_expired_hold unit tests passed!');
  console.log('====================================================');
}

run().catch((err) => {
  console.error('[TEST FAILED]', err);
  process.exit(1);
});
