/** Verify startup timezone on new and reused real PostgreSQL pool connections. */
const assert = require('assert');
const db = require('../../src/config/db');
const config = require('../../src/config/environment');

async function run() {
  const clients = await Promise.all([db.getClient(), db.getClient()]);
  const backendPids = [];
  try {
    for (const client of clients) {
      const result = await client.query('SELECT current_setting(\'TimeZone\') AS timezone, pg_backend_pid() AS backend_pid');
      assert.strictEqual(result.rows[0].timezone, config.business.timezone);
      backendPids.push(result.rows[0].backend_pid);
    }
  } finally {
    clients.forEach((client) => client.release());
  }

  const reused = await db.getClient();
  try {
    const result = await reused.query('SELECT current_setting(\'TimeZone\') AS timezone, pg_backend_pid() AS backend_pid');
    assert.strictEqual(result.rows[0].timezone, config.business.timezone);
    assert.ok(backendPids.includes(result.rows[0].backend_pid), 'The subsequent checkout should reuse a released physical connection');
  } finally {
    reused.release();
    await db.closePool();
  }
  console.log('[PASS] New and reused pooled PostgreSQL connections use configured business timezone');
}

run().catch(async (error) => {
  console.error('[TEST FAILED]', error);
  await db.closePool();
  process.exit(1);
});
