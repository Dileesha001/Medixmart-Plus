'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { readRows, validate } = require('./csv');
const { importStock } = require('./stock');
const sample = fs.readFileSync(path.join(__dirname, 'example.csv'), 'utf8').replaceAll('\r\n', '\n').trim();
const parse = str => readRows(Buffer.from(str));
const first = sample.split('\n')[1];

test('UTF-8 BOM, quoted commas, CRLF and phone leading zero', () => {
  const rows = parse('\uFEFF' + sample.replaceAll('\n', '\r\n'));
  assert.equal(rows[0].fields.supplier_name, 'Sample, Distributors');
  assert.equal(rows[0].fields.supplier_phone, '0110000000');
  assert.equal(rows[1].line, 3);
});

test('invalid files and row width', () => {
  assert.throws(() => parse(sample.replace('strength', 'category')), /header/);
  assert.throws(() => parse(sample + '\n"broken'), /Malformed/);
  assert.throws(() => parse(sample.split('\n')[0]), /No data/);
  assert.equal(parse(sample + '\na,b').at(-1).errors.length, 1);
});

test('calendar, quantity, phone, price and text boundaries', () => {
  const check = overrides => validate({ ...parse(sample)[0].fields, ...overrides }, '2026-12-25');
  assert.deepEqual(check({}), []);
  for (const change of [{ initial_quantity: '0' }, { initial_quantity: '1.5' },
    { initial_quantity: '2147483648' }, { selling_price: '-3' }, { purchase_price: '3.001' },
    { expiry_date: '2026-12-25' }, { received_date: '2026-02-30' }, { received_date: '2026-12-26' },
    { supplier_phone: '1' }, { batch_number: 'A'.repeat(51) }]) {
    assert.ok(check(change).length);
  }
});

test('PostgreSQL dry run, atomic writes, duplicates and rerun after sale',
  { skip: process.env.STOCK_IMPORT_TEST !== '1' }, async () => {
    const db = require('../../medixmart-backend/src/config/db');
    const client = await db.getClient();
    try {
      // Shadow real tables for the whole session. Never write to the pharmacy tables.
      await client.query('SET search_path TO pg_temp');
      await client.query("SET DateStyle TO 'SQL, DMY'");
      for (const table of ['categories','suppliers','medicines','batches']) {
        await client.query('CREATE TEMP TABLE ' + table + ' (LIKE public.' + table + ' INCLUDING ALL)');
        await client.query('ALTER TABLE ' + table + ' ALTER COLUMN id DROP DEFAULT, ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY');
      }
      const count = async () => (await client.query('SELECT count(*)::int AS n FROM batches')).rows[0].n;
      const run = (text, apply = true) => importStock(client, parse(text), apply);
      const preview = await run(sample, false);
      assert.equal(preview.units, 30);
      assert.equal(await count(), 0);
      assert.equal((await run(sample + '\n' + first.replace(',10,', ',5,'))).invalid, 1);
      assert.equal((await run(sample.replace('TRAIN-B,20', 'TRAIN-B,-1'))).committed, false);
      assert.equal(await count(), 0);
      await client.query("ALTER TABLE batches ADD CONSTRAINT force_error CHECK(batch_number <> 'TRAIN-B')");
      await assert.rejects(run(sample), { code: '23514' });
      assert.equal(await count(), 0);
      assert.equal((await client.query('SELECT * FROM suppliers')).rowCount, 0);
      await client.query('ALTER TABLE batches DROP CONSTRAINT force_error');
      const result = await run(sample + '\n' + first);
      assert.equal(result.skipped, 1);
      assert.equal(await count(), 2);
      await client.query("UPDATE batches SET current_quantity=2 WHERE batch_number='TRAIN-A'");
      assert.equal((await run(sample)).skipped, 2);
      assert.equal((await run(sample.replace(',10,', ',15,'))).invalid, 1);
      assert.equal((await client.query("SELECT current_quantity FROM batches WHERE batch_number='TRAIN-A'")).rows[0].current_quantity, 2);
    } finally {
      client.release(true);
    }
  });

const { run: runCli } = require('./import');

test('mixed line endings, embedded newlines and blank phones', () => {
  const mixed = sample.replace('\n', '\r\n') + '\n' + first;
  assert.deepEqual(parse(mixed).map(row => row.line), [2, 3, 4]);
  const bad = parse(sample.replace('Sample, Distributors', 'Sample,\nDistributors'));
  assert.deepEqual(bad[0].errors, ['Embedded newline in field']);
  assert.equal(validate({ ...parse(sample)[0].fields, supplier_phone: '' }, '2026-12-25').length, 1);
});

test('flags cannot become report filenames', async () => {
  for (const flag of ['--apply', '--dry-run', '-x', '']) {
    await assert.rejects(runCli(['example.csv', '--report', flag]), /Usage/);
  }
});

test('rollback failure preserves the database error', async () => {
  const cause = Error('lock timeout');
  const client = { async query(sql) {
    if (sql === 'BEGIN') return;
    if (sql === 'ROLLBACK') throw Error('connection lost');
    throw cause;
  } };
  await assert.rejects(importStock(client, [], true), error => error === cause);
});

test('failed import frees its report path before pool shutdown and protects existing files', async t => {
  const dir = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'stock-report-'));
  const file = path.join(dir, 'report.json');
  t.after(() => {
    if (fs.existsSync(file)) fs.unlinkSync(file);
    fs.rmdirSync(dir);
  });
  const args = [path.join(__dirname, 'example.csv'), '--apply', '--report', file];
  const atShutdown = [];
  const connect = () => ({
    getClient: async () => ({
      query: async sql => {
        if (sql.startsWith('SELECT current_database')) return { rows: [{ name: 'test' }] };
        if (sql.startsWith('LOCK')) throw Object.assign(Error('private row'), { code: '55P03' });
      },
      release() {}
    }),
    pool: { async end() {
      atShutdown.push(fs.existsSync(file));
      throw Error('shutdown failed');
    } }
  });
  for (let i = 0; i < 2; i++) {
    await assert.rejects(runCli(args, connect), /^Error: database import: 55P03$/);
  }
  assert.deepEqual(atShutdown, [false, false]);
  fs.writeFileSync(file, 'original');
  await assert.rejects(runCli(args, connect), /report creation: EEXIST/);
  assert.equal(fs.readFileSync(file, 'utf8'), 'original');
});

// Run only in a fresh, disposable database with migrations already applied.
test('real schema verifies alerts, search, FEFO, cash, credit, split payments and re-import',
  { skip: process.env.STOCK_SCHEMA_TEST !== '1' }, async () => {
    const db = require('../../medixmart-backend/src/config/db');
    const apply = async rows => {
      const client = await db.getClient();
      try {
        return await importStock(client, rows, true);
      } finally {
        client.release(true);
      }
    };
    const target = (await db.query('SELECT current_database() AS name')).rows[0].name;
    assert.match(target, /^csvtest_[0-9a-f]{10}$/);
    assert.equal((await db.query('SELECT id FROM medicines LIMIT 1')).rowCount, 0);
    const alerts = async () => (await db.query("SELECT id FROM alerts WHERE alert_type='low_stock'")).rowCount;
    assert.equal((await apply(parse(sample))).committed, true);
    assert.equal(await alerts(), 0);
    assert.equal((await db.query(
      'SELECT b.id FROM batches b JOIN medicines m ON m.id=b.medicine_id JOIN suppliers s ON s.id=b.supplier_id'
    )).rowCount, 2);
    const low = (sample.split('\n')[0] + '\n' + first).replace('Training Tablets', 'Other Tablets');
    await apply(parse(low));
    assert.equal(await alerts(), 1);

    const { listMedicines } = require('../../medixmart-backend/src/controllers/medicine.controller');
    const { createSale, getSaleById } = require('../../medixmart-backend/src/services/sale.service');
    let response;
    await listMedicines({ query: { search: 'Training Tablets' } }, {
      status(code) { assert.equal(code, 200); return this; },
      json(body) { response = body; }
    });
    assert.equal(response.data.length, 1);
    const medicineId = response.data[0].id;
    const balances = async () => (await db.query(
      'SELECT batch_number, initial_quantity, current_quantity FROM batches WHERE medicine_id=$1 ORDER BY batch_number',
      [medicineId]
    )).rows.map(b => [b.batch_number, b.initial_quantity, b.current_quantity]);
    assert.deepEqual(await balances(), [['TRAIN-A', 10, 10], ['TRAIN-B', 20, 20]]);

    const cashier = await db.query(
      "INSERT INTO users (username, password_hash, role) VALUES ('csv_fixture', 'disabled', 'pharmacist') RETURNING id"
    );
    const result = await createSale({
      payment_type: 'cash', items: [{ medicine_id: medicineId, quantity: 15 }]
    }, cashier.rows[0].id);
    const receipt = await getSaleById(result.sale.id);
    assert.equal(Number(receipt.sale.total_amount), 300);
    assert.equal(receipt.sale.payment_status, 'paid');
    assert.equal(Number(receipt.sale.paid_amount), 300);
    assert.equal(await alerts(), 1);
    assert.deepEqual(receipt.items.map(i => [i.batch_number, i.quantity]),
      [['TRAIN-A', 10], ['TRAIN-B', 5]]);
    const remaining = [['TRAIN-A', 10, 0], ['TRAIN-B', 20, 15]];
    assert.deepEqual(await balances(), remaining);
    assert.equal((await apply(parse(sample))).skipped, 2);
    assert.deepEqual(await balances(), remaining);

    // The imported stock now has 15 units left at 20.00 each.
    const customer = await db.query(
      "INSERT INTO customers (name, phone, credit_limit) VALUES ('CSV customer', '0770000001', 100) RETURNING id"
    );
    const customerId = customer.rows[0].id;
    const debt = async () => Number((await db.query(
      'SELECT current_balance FROM customers WHERE id = $1', [customerId]
    )).rows[0].current_balance);
    const checkout = (quantity, options = {}) => createSale({
      customer_id: customerId, payment_type: 'credit',
      items: [{ medicine_id: medicineId, quantity }], ...options
    }, cashier.rows[0].id);

    const credit = await checkout(3, { discount_amount: 5 });
    const { sale: unpaid } = await getSaleById(credit.sale.id);
    assert.equal(unpaid.customer_id, customerId);
    assert.equal(unpaid.payment_status, 'unpaid');
    assert.equal(Number(unpaid.discount_amount), 5);
    assert.equal(Number(unpaid.total_amount), 55);
    assert.equal(Number(unpaid.paid_amount), 0);
    assert.equal(Number(unpaid.credit_amount), 55);
    assert.equal(await debt(), 55);

    // Another 60 on credit exceeds the limit. No invoice, debt or stock change.
    const saleCount = async () => (await db.query(
      'SELECT count(*)::int AS n FROM sales WHERE customer_id = $1', [customerId]
    )).rows[0].n;
    await assert.rejects(checkout(3), /credit limit exceeded/i);
    assert.equal(await saleCount(), 1);
    assert.equal(await debt(), 55);
    assert.deepEqual(await balances(), [['TRAIN-A', 10, 0], ['TRAIN-B', 20, 12]]);

    // Paying 15 now leaves exactly 45 on credit, reaching the limit.
    const split = await checkout(3, { payment_type: 'split', paid_amount: 15 });
    const partial = await getSaleById(split.sale.id);
    assert.equal(partial.sale.payment_status, 'partial');
    assert.equal(Number(partial.sale.total_amount), 60);
    assert.equal(Number(partial.sale.paid_amount), 15);
    assert.equal(Number(partial.sale.credit_amount), 45);
    assert.deepEqual(partial.items.map(i => [i.batch_number, i.quantity]), [['TRAIN-B', 3]]);
    assert.equal((await apply(parse(sample))).skipped, 2);
    assert.equal(await debt(), 100);
    assert.equal(await saleCount(), 2);
    assert.deepEqual(await balances(), [['TRAIN-A', 10, 0], ['TRAIN-B', 20, 9]]);
  });

test.after(async () => {
  if (process.env.STOCK_IMPORT_TEST === '1' || process.env.STOCK_SCHEMA_TEST === '1') {
    await require('../../medixmart-backend/src/config/db').pool.end();
  }
});
