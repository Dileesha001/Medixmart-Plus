/**
 * Database Schema Initializer.
 * Applies base tables and migrations.
 */
const fs = require('fs');
const path = require('path');
const db = require('../config/db');
const assertIntegrationDatabase = require('../../tests/integration/helpers/databaseSafety');

const applySchema = async () => {
  // Imported use is the integration-test path. Require an explicit opt-in and
  // verify the live database before even reading or executing schema scripts.
  // Direct `node src/sql/init_db.js` retains the existing development workflow.
  if (require.main !== module || db.integrationTest.enabled) {
    await assertIntegrationDatabase(db);
  }

  const sqlDir = __dirname;
  const files = fs
    .readdirSync(sqlDir)
    .filter((f) => /^\d+_.*\.sql$/.test(f))
    .sort();

  for (const file of files) {
    const filePath = path.join(sqlDir, file);
    const sql = fs.readFileSync(filePath, 'utf8');
    console.log(`[DB] Applying schema from ${file}...`);
    await db.query(sql);
    console.log(`[DB] Successfully applied ${file}.`);
  }
};

if (require.main === module) {
  applySchema()
    .then(async () => {
      await db.closePool();
      process.exit(0);
    })
    .catch(async (err) => {
      console.error('[DB ERROR] Failed to apply schema:', err.message);
      await db.closePool();
      process.exit(1);
    });
}

module.exports = applySchema;
