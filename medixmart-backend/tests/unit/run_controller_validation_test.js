const assert = require('assert');
const Module = require('module');
const path = require('path');

const calls = [];
const db = {
  async query(sql, params = []) {
    calls.push({ sql, params });
    if (sql.startsWith('SELECT * FROM medicines')) {
      return { rows: [{ id: 9, category_id: 2, name: 'Medicine', generic_name: null, brand: null, dosage_form: 'Tablet', strength: null, selling_price: 10, cost_price: 5, reorder_level: 3, is_active: true }] };
    }
    if (sql.startsWith('SELECT id FROM categories')) return { rows: [{ id: 2 }] };
    if (sql.startsWith('INSERT INTO medicines')) return { rows: [{ id: 10, category_id: params[0], name: params[1], generic_name: params[2], brand: params[3], dosage_form: params[4], strength: params[5], selling_price: params[6], cost_price: params[7], reorder_level: params[8] }] };
    if (sql.startsWith('UPDATE medicines')) return { rows: [{ id: 9, is_active: params[9], cost_price: params[7], reorder_level: params[8] }] };
    if (sql.includes('COUNT(*) AS total')) return { rows: [{ total: '0' }] };
    if (sql.includes('LEFT JOIN LATERAL')) return { rows: [] };
    return { rows: [] };
  }
};
const alertCalls = [];
const ALERT_TYPES = new Set(['expiry_warning', 'expired', 'low_stock', 'credit_overdue', 'birthday']);
const ALERT_SEVERITIES = new Set(['info', 'warning', 'danger']);
const parsePositiveInteger = (value, field) => {
  if (typeof value !== 'number' && typeof value !== 'string') {
    const error = new Error(`${field} must be a positive integer.`);
    error.name = 'ValidationError';
    throw error;
  }
  const text = String(value === undefined || value === null ? '' : value).trim();
  if (!/^\d+$/.test(text) || !Number.isSafeInteger(Number(text)) || Number(text) <= 0 || Number(text) > 2147483647) {
    const error = new Error(`${field} must be a positive integer.`);
    error.name = 'ValidationError';
    throw error;
  }
  return Number(text);
};
const alertService = {
  ALERT_TYPES,
  ALERT_SEVERITIES,
  parsePositiveInteger,
  MAX_INT: 2147483647,
  async getAlerts(filters) { alertCalls.push({ method: 'getAlerts', filters }); return { alerts: [], total: 0 }; },
  async resolveAlert(id) { alertCalls.push({ method: 'resolveAlert', id }); return { id }; },
  async generateExpiryAlerts(months) { alertCalls.push({ method: 'generateExpiryAlerts', months }); return { expired_alerts_created: 0, warning_alerts_created: 0, alerts_auto_resolved: 0 }; }
};

const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/db') return db;
  if (request === '../utils/businessDate') return () => '2026-01-01';
  if (request === '../services/alert.service') return alertService;
  return originalLoad.call(this, request, parent, isMain);
};
const medicineController = require(path.resolve(__dirname, '../../src/controllers/medicine.controller'));
const alertController = require(path.resolve(__dirname, '../../src/controllers/alert.controller'));
Module._load = originalLoad;

function response() {
  return { statusCode: 200, body: null, status(code) { this.statusCode = code; return this; }, json(body) { this.body = body; return this; } };
}
async function rejectsValidation(promise) {
  await assert.rejects(promise, (error) => error.name === 'ValidationError');
}

async function run() {
  const invalidMedicineBodies = [
    { category_id: '2abc', name: 'Medicine', selling_price: 10 },
    { category_id: 2, name: 'Medicine', selling_price: '10abc' },
    { category_id: 2, name: 'Medicine', selling_price: '' },
    { category_id: 2, name: 'Medicine', selling_price: '-10' },
    { category_id: 2, name: 'Medicine', selling_price: [10] },
    { category_id: 2, name: 'Medicine', selling_price: {} },
    { category_id: 2, name: 'Medicine', selling_price: true },
    { category_id: 2, name: 'Medicine', selling_price: null },
    { category_id: 2, name: 'Medicine', selling_price: 10, cost_price: '4x' },
    { category_id: 2, name: 'Medicine', selling_price: 10, reorder_level: '2.5' },
    { category_id: 2, name: 'Medicine', selling_price: 10, brand: 42 },
    { category_id: 2, name: 'Medicine', selling_price: 10, reorder_level: [2] },
    { category_id: 2, name: 'Medicine', selling_price: 10, reorder_level: {} },
    { category_id: 2, name: 'Medicine', selling_price: 10, reorder_level: true },
    { category_id: 2, name: 'Medicine', selling_price: 10, reorder_level: null }
  ];
  for (const body of invalidMedicineBodies) {
    const before = calls.length;
    await rejectsValidation(medicineController.createMedicine({ body }, response()));
    assert.strictEqual(calls.length, before, 'Invalid create input must be rejected before database queries');
  }
  await rejectsValidation(medicineController.updateMedicine({ params: { id: '9x' }, body: {} }, response()));
  await rejectsValidation(medicineController.updateMedicine({ params: { id: '9' }, body: { cost_price: '7x' } }, response()));
  await rejectsValidation(medicineController.updateMedicine({ params: { id: '9' }, body: { reorder_level: 2.5 } }, response()));
  await rejectsValidation(medicineController.updateMedicine({ params: { id: '9' }, body: { strength: 100 } }, response()));

  calls.length = 0;
  await rejectsValidation(medicineController.updateMedicine({ params: { id: '9' }, body: { is_active: 'all' } }, response()));
  await rejectsValidation(medicineController.updateMedicine({ params: { id: '9' }, body: { dosage_form: ['Tablet'] } }, response()));
  const updateRes = response();
  await medicineController.updateMedicine({ params: { id: '9' }, body: { is_active: 'false', cost_price: '7.25', reorder_level: '0' } }, updateRes);
  assert.strictEqual(calls[0].params[0], 9);
  assert.strictEqual(calls[1].params[7], 7.25);
  assert.strictEqual(calls[1].params[8], 0);
  assert.strictEqual(calls[1].params[9], false);
  assert.strictEqual(updateRes.statusCode, 200);
  console.log('[PASS] Medicine IDs, numeric fields, optional text, and boolean updates are strictly validated');

  const invalidPagination = [
    { page: '2abc' }, { limit: '10abc' }, { page: '-2' },
    { limit: '-10' }, { page: '1.5' }, { limit: '2.5' },
    { page: [2] }, { limit: {} }, { page: true }, { limit: null },
    { page: '2147483648' }, { limit: '2147483648' },
    { page: '9007199254740992' }, { limit: '9007199254740992' }
  ];
  for (const query of invalidPagination) {
    const before = calls.length;
    await rejectsValidation(medicineController.listMedicines({ query }, response()));
    assert.strictEqual(calls.length, before, 'Invalid medicine pagination must be rejected before database queries');
  }

  calls.length = 0;
  const defaultMedicineRes = response();
  await medicineController.listMedicines({ query: {} }, defaultMedicineRes);
  assert.deepStrictEqual(calls.at(-1).params, ['2026-01-01', 20, 0]);
  assert.strictEqual(defaultMedicineRes.body.meta.page, 1);
  assert.strictEqual(defaultMedicineRes.body.meta.limit, 20);

  calls.length = 0;
  const pagedMedicineRes = response();
  await medicineController.listMedicines({ query: { page: '3', limit: '10' } }, pagedMedicineRes);
  assert.deepStrictEqual(calls.at(-1).params, ['2026-01-01', 10, 20]);
  assert.strictEqual(pagedMedicineRes.body.meta.page, 3);
  assert.strictEqual(pagedMedicineRes.body.meta.limit, 10);

  calls.length = 0;
  await medicineController.listMedicines({ query: { page: 2, limit: 10 } }, response());
  assert.deepStrictEqual(calls.at(-1).params, ['2026-01-01', 10, 10]);

  calls.length = 0;
  const cappedMedicineRes = response();
  await medicineController.listMedicines({ query: { limit: '500' } }, cappedMedicineRes);
  assert.strictEqual(calls.at(-1).params[1], 100);
  assert.strictEqual(cappedMedicineRes.body.meta.limit, 100);

  calls.length = 0;
  const maxMedicineOffsetRes = response();
  await medicineController.listMedicines(
    { query: { page: '21474837', limit: '100' } },
    maxMedicineOffsetRes
  );
  assert.strictEqual(maxMedicineOffsetRes.statusCode, 200);
  assert.deepStrictEqual(calls.at(-1).params, ['2026-01-01', 100, 2147483600]);

  calls.length = 0;
  await rejectsValidation(medicineController.listMedicines(
    { query: { page: '21474838', limit: '100' } },
    response()
  ));
  assert.strictEqual(calls.length, 0, 'Offset above MAX_INT must be rejected before database queries');

  const medicineSortCases = [
    ['name', 'm.name'],
    ['selling_price', 'm.selling_price'],
    ['reorder_level', 'm.reorder_level'],
    ['created_at', 'm.created_at'],
    ['id', 'm.id']
  ];
  for (const [sortBy, expectedColumn] of medicineSortCases) {
    calls.length = 0;
    await medicineController.listMedicines(
      { query: { sortBy, sortOrder: 'desc' } },
      response()
    );
    const dataQuery = calls.find((call) => call.sql.includes('LEFT JOIN LATERAL'));
    assert.ok(dataQuery.sql.indexOf('LIMIT') < dataQuery.sql.indexOf('LEFT JOIN LATERAL'));
    assert.match(dataQuery.sql, /WHERE b\.medicine_id = m\.id/);
    assert.ok(dataQuery.sql.includes(`ORDER BY ${expectedColumn} DESC`));
  }

  for (const sortBy of ['constructor', 'toString', '__proto__']) {
    calls.length = 0;
    await medicineController.listMedicines({ query: { sortBy } }, response());
    const dataQuery = calls.find((call) => call.sql.includes('LEFT JOIN LATERAL'));
    assert.ok(dataQuery.sql.includes('ORDER BY m.name ASC'));
  }

  for (const [is_active, expectedCondition] of [
    ['true', 'm.is_active = TRUE'],
    ['false', 'm.is_active = FALSE'],
    ['all', null], ['ALL', null], ['False', 'm.is_active = FALSE'], ['TrUe', 'm.is_active = TRUE']
  ]) {
    calls.length = 0;
    const medicineStatusRes = response();
    await medicineController.listMedicines({ query: { is_active } }, medicineStatusRes);
    assert.strictEqual(medicineStatusRes.statusCode, 200);
    const countQuery = calls.find((call) => call.sql.includes('COUNT(*) AS total'));
    const dataQuery = calls.find((call) => call.sql.includes('LEFT JOIN LATERAL'));
    assert.ok(countQuery && dataQuery, 'Both medicine list queries should execute');
    if (expectedCondition) {
      assert.ok(countQuery.sql.includes(expectedCondition));
      assert.ok(dataQuery.sql.includes(expectedCondition));
    } else {
      assert.ok(!countQuery.sql.includes('m.is_active = TRUE'));
      assert.ok(!countQuery.sql.includes('m.is_active = FALSE'));
      assert.ok(!dataQuery.sql.includes('m.is_active = TRUE'));
      assert.ok(!dataQuery.sql.includes('m.is_active = FALSE'));
    }
  }

  for (const is_active of ['yes', '0', 'falsey', 0, null]) {
    const before = calls.length;
    await rejectsValidation(medicineController.listMedicines({ query: { is_active } }, response()));
    assert.strictEqual(calls.length, before, 'Invalid is_active must be rejected before database queries');
  }

  calls.length = 0;
  for (const query of [{ search: ['a', 'b'] }, { sortOrder: ['asc', 'desc'] }, { is_active: ['all'] }, { sortBy: {} }]) {
    await rejectsValidation(medicineController.listMedicines({ query }, response()));
  }
  assert.strictEqual(calls.length, 0);
  const createRes = response();
  await medicineController.createMedicine({ body: {
    category_id: '2', name: '  Test medicine  ', generic_name: 'Generic', brand: 'Brand',
    dosage_form: '   ', strength: '250 mg', selling_price: '10.25', cost_price: '5.50', reorder_level: '4'
  } }, createRes);
  assert.deepStrictEqual(calls[1].params, [2, 'Test medicine', 'Generic', 'Brand', 'Tablet', '250 mg', 10.25, 5.5, 4]);
  assert.strictEqual(createRes.statusCode, 201);
  console.log('[PASS] Medicine pagination is strict, defaults and cap are preserved, and create parameters map correctly');

  for (const query of [
    { page: '2abc' }, { limit: '10abc' }, { page: '-1' },
    { limit: '-10' }, { page: '1.5' }, { limit: '2.5' },
    { page: [2] }, { limit: {} }, { page: true }, { limit: null },
    { page: '21474838', limit: '100' }
  ]) {
    const before = alertCalls.length;
    await rejectsValidation(alertController.listAlerts({ query }, response()));
    assert.strictEqual(alertCalls.length, before, 'Invalid alert pagination must be rejected before service calls');
  }
  for (const is_resolved of ['False', 'yes', '0', 'falsey']) {
    await rejectsValidation(alertController.listAlerts({ query: { is_resolved } }, response()));
  }
  await rejectsValidation(alertController.listAlerts({ query: { alert_type: 'unknown' } }, response()));
  await rejectsValidation(alertController.listAlerts({ query: { severity: 'critical' } }, response()));
  await rejectsValidation(alertController.resolveAlert({ params: { id: '12abc' } }, response()));
  await rejectsValidation(alertController.resolveAlert({ params: { id: '0' } }, response()));
  await rejectsValidation(alertController.runExpiryEngine({ body: { months_ahead: '7months' } }, response()));
  await rejectsValidation(alertController.runExpiryEngine({ body: { months_ahead: 0 } }, response()));
  await rejectsValidation(alertController.runExpiryEngine({ body: { months_ahead: 37 } }, response()));

  const alertsRes = response();
  await alertController.listAlerts({ query: { is_resolved: 'false', alert_type: 'expired', severity: 'danger', page: '3', limit: '500' } }, alertsRes);
  assert.strictEqual(alertCalls[0].filters.is_resolved, false);
  assert.strictEqual(alertCalls[0].filters.alert_type, 'expired');
  assert.strictEqual(alertCalls[0].filters.severity, 'danger');
  assert.strictEqual(alertCalls[0].filters.limit, 100);
  assert.strictEqual(alertCalls[0].filters.offset, 200);
  assert.strictEqual(alertsRes.body.meta.page, 3);
  assert.strictEqual(alertsRes.body.meta.limit, 100);
  const defaultAlertsRes = response();
  await alertController.listAlerts({ query: {} }, defaultAlertsRes);
  assert.strictEqual(alertCalls[1].filters.limit, 20);
  assert.strictEqual(alertCalls[1].filters.offset, 0);
  assert.strictEqual(defaultAlertsRes.body.meta.page, 1);
  const maxValidOffsetRes = response();
  await alertController.listAlerts({ query: { page: '21474837', limit: '100' } }, maxValidOffsetRes);
  assert.strictEqual(alertCalls.at(-1).filters.offset, 2147483600);
  assert.strictEqual(maxValidOffsetRes.body.meta.page, 21474837);
  const expiryResponse = response();
  await alertController.runExpiryEngine({ body: { months_ahead: '7' } }, expiryResponse);
  assert.strictEqual(alertCalls.at(-1).months, 7);
  assert.strictEqual(expiryResponse.statusCode, 200);
  assert.strictEqual(expiryResponse.body.success, true);
  assert.deepStrictEqual(expiryResponse.body.data.stats, { expired_alerts_created: 0, warning_alerts_created: 0, alerts_auto_resolved: 0 });
  console.log('[PASS] Alert IDs, filters, and expiry-window values are strictly validated');
}

run().catch((error) => {
  console.error('[TEST FAILED]', error);
  process.exit(1);
});
