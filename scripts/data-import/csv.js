'use strict';

const { parse } = require('csv-parse/sync');

const columns = [
  'category', 'medicine_name', 'strength', 'dosage_form', 'supplier_name',
  'supplier_phone', 'batch_number', 'initial_quantity', 'purchase_price',
  'selling_price', 'received_date', 'expiry_date'
];

function validDate(value) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return false;
  const date = new Date(value);
  return Number.isFinite(+date) && date.toISOString().slice(0, 10) === value;
}

function validate(row, today) {
  const errors = [];
  const limits = { category: 100, medicine_name: 150, strength: 50, dosage_form: 50,
    supplier_name: 100, supplier_phone: 20, batch_number: 50 };
  for (const [key, max] of Object.entries(limits)) {
    if (!row[key] || row[key].length > max) errors.push(key + ': required, max ' + max + ' characters');
  }
  if (row.supplier_phone && (!/^[+\d ()-]+$/.test(row.supplier_phone) || row.supplier_phone.replace(/\D/g, '').length < 7)) {
    errors.push('supplier_phone: use at least seven digits');
  }
  if (!/^\d+$/.test(row.initial_quantity) || +row.initial_quantity < 1 || +row.initial_quantity > 2147483647) {
    errors.push('initial_quantity: expected a positive 32-bit integer');
  }
  for (const key of ['purchase_price', 'selling_price']) {
    if (!/^\d{1,8}(\.\d{1,2})?$/.test(row[key])) errors.push(key + ': invalid amount');
  }
  if (!validDate(row.received_date) || row.received_date > today) errors.push('received_date: expected today or earlier');
  if (!validDate(row.expiry_date) || row.expiry_date <= today) errors.push('expiry_date: expected a future date');
  return errors;
}

function readRows(buffer) {
  const text = new TextDecoder('utf-8', { fatal: true }).decode(buffer);
  if (text.includes('\0')) throw Error('Invalid NUL character in CSV');
  let records;
  try {
    records = parse(text, { bom: true, record_delimiter: ['\r\n', '\n'], skip_empty_lines: true, trim: true, info: true, relax_column_count: true });
  } catch (err) {
    throw Error('Malformed CSV near line ' + (err.lines || 1));
  }
  const header = records.shift()?.record.map(s => s.trim().toLowerCase()) || [];
  if (header.length !== columns.length || !columns.every(key => header.includes(key))) {
    throw Error('Expected each header exactly once: ' + columns.join(','));
  }
  if (!records.length) throw Error('No data rows');
  return records.map(({ record, info }) => ({
    line: info.lines,
    fields: Object.fromEntries(header.map((key, i) => [key, record[i]?.trim() || ''])),
    errors: [
      ...(record.length === header.length ? [] : ['Wrong column count']),
      ...(record.some(value => /[\r\n]/.test(value)) ? ['Embedded newline in field'] : [])
    ]
  }));
}

module.exports = { readRows, validate };
