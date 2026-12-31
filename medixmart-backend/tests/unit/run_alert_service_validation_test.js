const assert = require('assert');
const Module = require('module');
const path = require('path');

const calls = [];
const db = {
  async query(sql, params = []) {
    calls.push({ sql, params });
    if (sql.includes('COUNT(*)::int AS total')) return { rows: [{ total: 0 }] };
    if (sql.includes('generate_expiry_alerts_for_batches')) {
      return { rows: [{ expired_alerts_created: 1, warning_alerts_created: 2, alerts_auto_resolved: 3 }] };
    }
    return { rows: [] };
  }
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  if (request === '../config/environment') return { business: { expiryWindowMonths: 7 } };
  return originalLoad.call(this, request, parent, isMain);
};
const alertService = require(path.resolve(__dirname, '../../src/services/alert.service'));
Module._load = originalLoad;

async function rejectsValidation(promise) {
  await assert.rejects(promise, (error) => error.name === 'ValidationError');
}

async function run() {
  const invalidFilters = [
    { alert_type: 'unsupported' },
    { severity: 'critical' },
    { limit: '10abc' },
    { limit: -1 },
    { limit: 1.5 },
    { limit: 0 },
    { offset: '2abc' },
    { offset: -1 },
    { offset: 1.5 },
    { offset: 2147483648 },
    { offset: Number.MAX_SAFE_INTEGER + 1 },
    { limit: [2] },
    { limit: {} },
    { limit: true },
    { limit: null },
    { offset: [2] },
    { offset: {} },
    { offset: true },
    { offset: null },
    { is_resolved: 'false' }
  ];
  for (const filters of invalidFilters) {
    const before = calls.length;
    await rejectsValidation(alertService.getAlerts(filters));
    assert.strictEqual(calls.length, before, 'Invalid direct service filters must be rejected before database queries');
  }

  const validResult = await alertService.getAlerts({
    is_resolved: false,
    alert_type: 'expired',
    severity: 'danger',
    limit: '500',
    offset: '2'
  });
  assert.deepStrictEqual(validResult, { alerts: [], total: 0 });
  assert.strictEqual(calls.length, 2);
  assert.deepStrictEqual(calls[0].params, [false, 'expired', 'danger', 100, 2]);
  assert.deepStrictEqual(calls[1].params, [false, 'expired', 'danger']);
  assert.match(calls[0].sql, /a\.alert_type = \$2/);
  assert.match(calls[0].sql, /a\.severity = \$3/);
  assert.match(calls[0].sql, /LIMIT \$4 OFFSET \$5/);

  calls.length = 0;
  await alertService.getAlerts();
  assert.strictEqual(calls.length, 2);
  assert.deepStrictEqual(calls[0].params, [false, 50, 0]);
  assert.deepStrictEqual(calls[1].params, [false]);

  calls.length = 0;
  await alertService.getAlerts({ limit: 15, offset: 1 });
  assert.deepStrictEqual(calls[0].params, [false, 15, 1]);

  calls.length = 0;
  await alertService.getAlerts({ offset: 2147483647 });
  assert.deepStrictEqual(calls[0].params, [false, 50, 2147483647]);
  calls.length = 0;
  await assert.rejects(alertService.generateExpiryAlertsForBatches(7, null), (error) => error.name === 'ValidationError');
  await assert.rejects(alertService.generateExpiryAlertsForBatches(7, [1, 0]), (error) => error.name === 'ValidationError');
  await assert.rejects(alertService.generateExpiryAlertsForBatches(7, [1, '2abc']), (error) => error.name === 'ValidationError');
  await assert.rejects(alertService.generateExpiryAlertsForBatches(7, {}), (error) => error.name === 'ValidationError');
  await assert.rejects(alertService.generateExpiryAlertsForBatches(0, [1]), (error) => error.name === 'ValidationError');
  assert.strictEqual(calls.length, 0, 'Invalid scoped batch IDs must be rejected before SQL');

  await alertService.generateExpiryAlerts(7);
  assert.strictEqual(calls.length, 1);
  assert.strictEqual(calls[0].sql, 'SELECT * FROM generate_expiry_alerts($1)');
  assert.deepStrictEqual(calls[0].params, [7], 'The existing global service retains its original SQL signature');
  calls.length = 0;

  const emptyScopedResult = await alertService.generateExpiryAlertsForBatches(7, []);
  assert.deepStrictEqual(emptyScopedResult, {
    expired_alerts_created: 0,
    warning_alerts_created: 0,
    alerts_auto_resolved: 0
  });
  assert.strictEqual(calls.length, 0, 'An empty scoped batch list must not execute SQL');

  const scopedResult = await alertService.generateExpiryAlertsForBatches(7, [12, '13', 12]);
  assert.deepStrictEqual(scopedResult, { expired_alerts_created: 1, warning_alerts_created: 2, alerts_auto_resolved: 3 });
  assert.strictEqual(calls.length, 1);
  assert.match(calls[0].sql, /generate_expiry_alerts_for_batches\(\$1, \$2::int\[\]\)/);
  assert.deepStrictEqual(calls[0].params, [7, [12, 13]], 'Scoped IDs are validated, de-duplicated and parameterized');
  console.log('[PASS] Alert service validates direct filters, preserves defaults and limit cap, and parameterizes SQL');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
