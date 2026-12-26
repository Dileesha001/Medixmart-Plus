'use strict';

const fs = require('node:fs');
const { readRows } = require('./csv');
const { importStock } = require('./stock');

async function run(argv, connect = () => require('../../medixmart-backend/src/config/db')) {
  const [path, ...args] = argv;
  const apply = args[0] === '--apply';
  if (apply || args[0] === '--dry-run') args.shift();
  const report = args[0] === '--report' && args[1];
  if (!path || path.startsWith('-') || (report && report.startsWith('-')) ||
      args.length !== (report ? 2 : 0)) {
    throw Error('Usage: node import.js FILE.csv [--dry-run|--apply] [--report NEW.json]');
  }

  let step = 'CSV input';
  let db;
  let client;
  let fd;
  let written = false;
  let failure;
  try {
    const rows = readRows(fs.readFileSync(path));
    step = 'database connection';
    db = connect();
    client = await db.getClient();
    step = 'report creation';
    if (report) fd = fs.openSync(report, 'wx', 0o600);
    step = 'database import';
    const target = (await client.query('SELECT current_database() AS name')).rows[0].name;
    const summary = await importStock(client, rows, apply);
    step = summary.committed ? 'report output after commit' : 'report output';
    const json = JSON.stringify({ target, ...summary }, null, 2);
    console.log(json);
    if (report) {
      fs.writeFileSync(fd, json + '\n');
      written = true;
    }
    return summary.invalid ? 2 : 0;
  } catch (error) {
    failure = error;
    const reason = error.code || (step === 'CSV input' ? error.message : 'operation failed');
    throw new Error(step + ': ' + reason, { cause: error });
  } finally {
    // Only remove a file this invocation created exclusively and never finished.
    let cleanupError;
    if (fd !== undefined) {
      try { fs.closeSync(fd); } catch (error) { cleanupError = error; }
      if (!written) {
        try { fs.unlinkSync(report); } catch { console.error('Check incomplete report before retrying.'); }
      }
    }
    try { client?.release(); } catch (error) { cleanupError ??= error; }
    try { await db?.pool.end(); } catch (error) { cleanupError ??= error; }
    if (cleanupError && !failure) throw Error('Resource cleanup failed. Check output before retrying.');
  }
}

if (require.main === module) {
  run(process.argv.slice(2)).then(code => { process.exitCode = code; }).catch(error => {
    console.error('Import error: ' + error.message);
    process.exitCode = 1;
  });
}

module.exports = { run };
