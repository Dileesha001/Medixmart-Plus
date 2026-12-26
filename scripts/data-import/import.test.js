'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { readRows, validate } = require('./csv');
const { importStock } = require('./stock');
const sample = fs.readFileSync(path.join(__dirname, 'example.csv'), 'utf8').trim();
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
      await db.pool.end();
    }
  });
