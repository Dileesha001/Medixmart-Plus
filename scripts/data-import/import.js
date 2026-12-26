'use strict';

const fs = require('node:fs');
const { readRows } = require('./csv');
const { importStock } = require('./stock');

async function main() {
  const [path, ...args] = process.argv.slice(2);
  const apply = args[0] === '--apply';
  if (apply || args[0] === '--dry-run') args.shift();
  const report = args[0] === '--report' && args[1];
  if (!path || path.startsWith('-') || args.length !== (report ? 2 : 0)) {
    throw Error('Usage: node import.js FILE.csv [--dry-run|--apply] [--report NEW.json]');
  }
  const rows = readRows(fs.readFileSync(path));
  const db = require('../../medixmart-backend/src/config/db');
  let client;
  let fd;
  try {
    client = await db.getClient();
    if (report) fd = fs.openSync(report, 'wx', 0o600);
    const target = (await client.query('SELECT current_database() AS name')).rows[0].name;
    const summary = await importStock(client, rows, apply);
    const json = JSON.stringify({ target, ...summary }, null, 2);
    console.log(json);
    if (report) fs.writeFileSync(fd, json + '\n');
    if (summary.invalid) process.exitCode = 2;
  } finally {
    client?.release();
    await db.pool.end();
    if (fd !== undefined) fs.closeSync(fd);
  }
}

main().catch(error => {
  console.error(error.code ? 'Import error: ' + error.code + '. Check the file, DB and report path.' : error.message);
  process.exitCode = 1;
});
