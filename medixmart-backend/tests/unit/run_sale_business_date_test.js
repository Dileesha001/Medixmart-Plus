const assert = require('assert');
const Module = require('module');
const path = require('path');

const BUSINESS_DATE = '2026-01-02';
let scenario = { mode: 'auto', expiryDate: BUSINESS_DATE, medicineActive: true };
let calls = [];
let businessDateCalls = 0;
let activeClient = null;

const db = {
  async getClient() {
    activeClient = {
      releaseCount: 0,
      async query(sql, params = []) {
        calls.push({ sql, params, client: activeClient });
        if (sql === 'BEGIN' || sql === 'COMMIT' || sql === 'ROLLBACK') return { rows: [] };

        if (sql.includes('FROM medicines')) {
          return { rows: [{ id: 3, name: 'Medicine', is_active: scenario.medicineActive }] };
        }
        if (sql.includes('FROM customers')) {
          return { rows: [{ id: 17, name: 'Customer', credit_limit: 1000, current_balance: 0, is_active: true }] };
        }

        if (sql.includes('FROM batches b')) {
          if (scenario.mode === 'explicit') {
            return {
              rows: [{
                id: params[0],
                batch_number: `B-${params[0]}`,
                current_quantity: 4,
                selling_price: '3.00',
                expiry_date: scenario.expiryDate,
                is_expired: scenario.expiryDate < BUSINESS_DATE,
                is_active: true,
                medicine_name: 'Medicine'
              }]
            };
          }
          if (!scenario.medicineActive || scenario.expiryDate < BUSINESS_DATE) return { rows: [] };
          return {
            rows: [{
              id: 11,
              batch_number: 'FEFO-11',
              current_quantity: 4,
              selling_price: '3.00',
              expiry_date: scenario.expiryDate,
              medicine_name: 'Medicine'
            }]
          };
        }

        if (sql.includes('INSERT INTO sales')) return { rows: [{ id: 5, invoice_number: 'INV-1' }] };
        if (sql.includes('INSERT INTO sale_items')) return { rows: [{ id: 7 }] };
        return { rows: [] };
      },
      release() { this.releaseCount += 1; }
    };
    return activeClient;
  }
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  if (request === '../utils/businessDate') {
    return () => {
      businessDateCalls += 1;
      return BUSINESS_DATE;
    };
  }
  return originalLoad.call(this, request, parent, isMain);
};
const saleService = require(path.resolve(__dirname, '../../src/services/sale.service'));
Module._load = originalLoad;

function resetTestState(nextScenario) {
  scenario = nextScenario;
  calls = [];
  businessDateCalls = 0;
  activeClient = null;
}

function assertClientReleasedOnce() {
  assert.strictEqual(activeClient.releaseCount, 1, 'Sale transaction client must be released exactly once');
  assert.ok(calls.every((call) => call.client === activeClient), 'All sale transaction queries must use one client');
}

function assertExplicitDateQuery() {
  const dateQuery = calls.find((call) => call.sql.includes('FROM batches b'));
  assert.ok(dateQuery, 'Expected an explicit batch lookup query');
  assert.match(dateQuery.sql, /TO_CHAR\(b\.expiry_date,\s*'YYYY-MM-DD'\)\s+AS expiry_date/i);
  assert.match(dateQuery.sql, /b\.expiry_date < \$3::date AS is_expired/i);
  assert.match(dateQuery.sql, /m\.is_active = TRUE/i);
  assert.strictEqual(dateQuery.params[2], BUSINESS_DATE, 'Explicit expiry check must use the sale business date');
  return dateQuery;
}

function assertPostgresDateParserShiftsInColombo() {
  const previousTimezone = process.env.TZ;
  try {
    process.env.TZ = 'Asia/Colombo';
    const pgDate = require('pg').types.getTypeParser(1082, 'text')(BUSINESS_DATE);
    assert.ok(pgDate instanceof Date);
    assert.strictEqual(
      pgDate.toISOString().slice(0, 10),
      '2026-01-01',
      'The PostgreSQL DATE parser creates local midnight, which serializes to the prior UTC date in Colombo'
    );
  } finally {
    if (previousTimezone === undefined) delete process.env.TZ;
    else process.env.TZ = previousTimezone;
  }
}

async function run() {
  // A DATE parsed as local midnight shifts to the prior UTC date in Colombo.
  // The explicit-batch query now returns a date-only SQL string instead.
  assertPostgresDateParserShiftsInColombo();

  for (const expiryDate of ['2026-01-01', BUSINESS_DATE, '2026-01-03']) {
    resetTestState({ mode: 'explicit', expiryDate, medicineActive: true });
    if (expiryDate < BUSINESS_DATE) {
      await assert.rejects(
        saleService.createSale({ items: [{ medicine_id: 3, batch_id: 11, quantity: 1 }] }, 2),
        (error) => error.name === 'ValidationError' && error.details.some((detail) => detail.field === 'batch_id')
      );
      assert.strictEqual(calls.filter((call) => call.sql === 'ROLLBACK').length, 1);
      assert.strictEqual(calls.some((call) => call.sql.startsWith('INSERT INTO sales')), false);
    } else {
      const sale = await saleService.createSale({ items: [{ medicine_id: 3, batch_id: 11, quantity: 1 }] }, 2);
      assert.strictEqual(sale.items.length, 1);
      assert.strictEqual(calls.filter((call) => call.sql === 'COMMIT').length, 1);
    }
    const explicitQuery = assertExplicitDateQuery();
    assert.deepStrictEqual(explicitQuery.params, [11, 3, BUSINESS_DATE]);
    assert.strictEqual(businessDateCalls, 1);
    assertClientReleasedOnce();
  }
  console.log('[PASS] Explicit batches reject yesterday and accept today/tomorrow using SQL business-date comparison');

  resetTestState({ mode: 'explicit', expiryDate: BUSINESS_DATE, medicineActive: true });
  const multiItemSale = await saleService.createSale({
    items: [
      { medicine_id: 3, batch_id: 11, quantity: 1 },
      { medicine_id: 4, batch_id: 12, quantity: 1 }
    ]
  }, 2);
  assert.strictEqual(multiItemSale.items.length, 2);
  assert.strictEqual(businessDateCalls, 1, 'One business date must be captured for the entire sale transaction');
  assert.deepStrictEqual(
    calls.filter((call) => call.sql.includes('FROM batches b')).map((call) => call.params[2]),
    [BUSINESS_DATE, BUSINESS_DATE]
  );
  assertClientReleasedOnce();
  console.log('[PASS] One business date is reused for all sale items');

  for (const expiryDate of ['2026-01-01', BUSINESS_DATE, '2026-01-03']) {
    resetTestState({ mode: 'auto', expiryDate, medicineActive: true });
    if (expiryDate < BUSINESS_DATE) {
      await assert.rejects(
        saleService.createSale({ items: [{ medicine_id: 3, quantity: 1 }] }, 2),
        (error) => error.name === 'ValidationError' && error.details.some((detail) => detail.field === 'quantity')
      );
      assert.strictEqual(calls.filter((call) => call.sql === 'ROLLBACK').length, 1);
      assert.strictEqual(calls.some((call) => call.sql.startsWith('INSERT INTO sales')), false);
    } else {
      const sale = await saleService.createSale({ items: [{ medicine_id: 3, quantity: 1 }] }, 2);
      assert.strictEqual(sale.items.length, 1);
      assert.strictEqual(calls.filter((call) => call.sql === 'COMMIT').length, 1);
    }
    const eligibilityQuery = calls.find((call) => call.sql.includes('FROM batches b') && call.sql.includes('ORDER BY b.expiry_date'));
    assert.match(eligibilityQuery.sql, /b\.expiry_date >= \$2::date/);
    assert.match(eligibilityQuery.sql, /m\.is_active = TRUE/);
    assert.deepStrictEqual(eligibilityQuery.params, [3, BUSINESS_DATE]);
    assert.strictEqual(businessDateCalls, 1);
    assertClientReleasedOnce();
  }
  console.log('[PASS] Automatic FEFO rejects yesterday and accepts today/tomorrow with the same business date');

  for (const mode of ['explicit', 'auto']) {
    resetTestState({ mode, expiryDate: BUSINESS_DATE, medicineActive: false });
    await assert.rejects(
      saleService.createSale({
        payment_type: 'credit',
        customer_id: 17,
        items: [{ medicine_id: 3, ...(mode === 'explicit' ? { batch_id: 11 } : {}), quantity: 1 }]
      }, 2),
      (error) => error.name === 'ValidationError' && error.details.some((detail) => detail.field === 'medicine_id')
    );
    assert.ok(calls.some((call) => call.sql.includes('FROM medicines') && /FOR UPDATE/i.test(call.sql)));
    assert.strictEqual(calls.filter((call) => call.sql === 'ROLLBACK').length, 1);
    assert.strictEqual(calls.some((call) => call.sql.startsWith('INSERT INTO sales')), false);
    assert.strictEqual(calls.some((call) => call.sql.startsWith('UPDATE batches')), false);
    assert.strictEqual(calls.some((call) => call.sql.startsWith('UPDATE customers')), false);
    assertClientReleasedOnce();
  }
  console.log('[PASS] Inactive medicines are rejected before explicit or automatic allocation');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
