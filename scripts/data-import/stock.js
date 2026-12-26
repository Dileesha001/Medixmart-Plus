'use strict';

const { validate } = require('./csv');
const normalize = value => (value || '').trim().toLowerCase();
const key = (...parts) => JSON.stringify(parts.map(normalize));
const phone = value => value.replace(/\D/g, '');

// Null denotes an ambiguous legacy identity; never guess which record to update.
function index(rows, identity) {
  const map = new Map();
  for (const row of rows) {
    const id = identity(row);
    map.set(id, map.has(id) ? null : row);
  }
  return map;
}

async function plan(client, rows) {
  const query = async sql => (await client.query(sql)).rows;
  const [{ today }] = await query("SELECT (now() AT TIME ZONE 'Asia/Colombo')::date::text AS today");
  const categories = index(await query('SELECT id,name FROM categories'), r => key(r.name));
  const suppliers = index(await query('SELECT id,name,phone,is_active FROM suppliers'), r => key(r.name));
  const medicines = index(await query(
    'SELECT id,name,strength,category_id,dosage_form,is_active FROM medicines'
  ), r => key(r.name, r.strength));
  const batches = index(await query(
    'SELECT medicine_id,supplier_id,batch_number,initial_quantity,purchase_price,selling_price,' +
    'received_date::text,expiry_date::text,is_active FROM batches'
  ), r => key(String(r.medicine_id), r.batch_number));

  const results = [];
  const inserts = [];
  const seen = new Map();
  for (const { line, fields: r, errors } of rows) {
    const issues = [...errors, ...validate(r, today)];
    const result = { line, status: 'planned', issues };
    results.push(result);
    if (issues.length) continue;

    const categoryKey = key(r.category);
    const supplierKey = key(r.supplier_name);
    const medicineKey = key(r.medicine_name, r.strength);
    const batchKey = key(medicineKey, r.batch_number);
    const category = categories.get(categoryKey);
    const supplier = suppliers.get(supplierKey);
    const medicine = medicines.get(medicineKey);
    if (category === null) issues.push('Ambiguous category');
    if (supplier === null || (supplier && (!supplier.is_active || phone(supplier.phone) !== phone(r.supplier_phone)))) {
      issues.push('Supplier ambiguous, inactive or phone mismatch');
    }
    if (medicine === null || (medicine && (!medicine.is_active ||
        medicine.category_id !== category?.id || key(medicine.dosage_form) !== key(r.dosage_form)))) {
      issues.push('Medicine ambiguous, inactive or category/form mismatch');
    }
    if (issues.length) continue;

    const batch = medicine?.id > 0 ? batches.get(key(String(medicine.id), r.batch_number)) : undefined;
    const signature = JSON.stringify([supplierKey, +r.initial_quantity, +r.purchase_price,
      +r.selling_price, r.received_date, r.expiry_date]);
    if (batch !== undefined) {
      if (batch && batch.is_active && batch.supplier_id === supplier?.id &&
          batch.initial_quantity === +r.initial_quantity && +batch.purchase_price === +r.purchase_price &&
          +batch.selling_price === +r.selling_price && batch.received_date === r.received_date &&
          batch.expiry_date === r.expiry_date) {
        result.status = 'already_imported';
      } else issues.push('Existing batch conflicts with CSV');
      continue;
    }
    if (seen.has(batchKey)) {
      if (seen.get(batchKey) === signature) result.status = 'duplicate_in_file';
      else issues.push('Conflicting duplicate in file');
      continue;
    }
    seen.set(batchKey, signature);
    // Temporary identities also let later rows validate against planned masters.
    const cat = category || { id: -line };
    const sup = supplier || { id: -line, phone: r.supplier_phone, is_active: true };
    const med = medicine || { id: -line, category_id: cat.id, dosage_form: r.dosage_form, is_active: true };
    categories.set(categoryKey, cat);
    suppliers.set(supplierKey, sup);
    medicines.set(medicineKey, med);
    inserts.push({ r, cat, sup, med, result });
  }
  for (const row of results) if (row.issues.length) row.status = 'invalid';
  return { results, inserts };
}

async function insert(client, { r, cat, sup, med }) {
  const id = async (sql, params) => (await client.query(sql + ' RETURNING id', params)).rows[0].id;
  if (cat.id < 0) cat.id = await id('INSERT INTO categories(name) VALUES($1)', [r.category]);
  if (sup.id < 0) sup.id = await id('INSERT INTO suppliers(name,phone) VALUES($1,$2)', [r.supplier_name, r.supplier_phone]);
  if (med.id < 0) med.id = await id(
    'INSERT INTO medicines(category_id,name,strength,dosage_form,cost_price,selling_price) VALUES($1,$2,$3,$4,$5,$6)',
    [cat.id, r.medicine_name, r.strength, r.dosage_form, r.purchase_price, r.selling_price]);
  await client.query(
    'INSERT INTO batches(medicine_id,supplier_id,batch_number,initial_quantity,current_quantity,' +
    'purchase_price,selling_price,received_date,expiry_date) VALUES($1,$2,$3,$4,$4,$5,$6,$7,$8)',
    [med.id, sup.id, r.batch_number, r.initial_quantity, r.purchase_price, r.selling_price, r.received_date, r.expiry_date]);
}

async function importStock(client, rows, apply = false) {
  await client.query(apply ? 'BEGIN' : 'BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY');
  try {
    if (apply) {
      await client.query("SET LOCAL lock_timeout = '5s'");
      await client.query('LOCK TABLE categories,suppliers,medicines,batches IN SHARE ROW EXCLUSIVE MODE');
    }
    const { results, inserts } = await plan(client, rows);
    const invalid = results.filter(row => row.issues.length).length;
    const commit = apply && !invalid;
    if (commit) {
      for (const item of inserts) await insert(client, item);
    }
    await client.query(commit ? 'COMMIT' : 'ROLLBACK');
    if (commit) for (const item of inserts) item.result.status = 'inserted';
    return { mode: apply ? 'apply' : 'dry-run', committed: commit, invalid,
      skipped: results.length - invalid - inserts.length, batches: inserts.length,
      units: inserts.reduce((n, item) => n + Number(item.r.initial_quantity), 0), results };
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  }
}

module.exports = { importStock };
