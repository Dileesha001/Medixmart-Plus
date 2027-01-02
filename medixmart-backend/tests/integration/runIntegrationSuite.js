/**
 * Guarded cross-platform runner for PostgreSQL integration scripts.
 * Children run sequentially in the established package.json order.
 */
const { spawn } = require('child_process');
const path = require('path');
const assertIntegrationDatabase = require('./helpers/databaseSafety');

const integrationScripts = [
  'run_health_test.js',
  'run_auth_test.js',
  'run_rbac_test.js',
  'run_error_test.js',
  'run_inventory_test.js',
  'run_security_lifecycle_test.js',
  'run_connectivity_test.js',
  'run_schema_harmonization_test.js',
  'run_expiry_engine_test.js',
  'run_expiry_job_test.js',
  'run_sale_concurrency_test.js',
  'run_low_stock_alert_test.js',
  'run_jobs_observability_test.js',
  'run_admin_api_test.js',
  'run_hardening_tuning_test.js',
  'run_business_timezone_pool_test.js',
  'customer_birthday.test.js',
  'run_reports_test.js',
  'run_supplier_batch_test.js'
];

const runScript = (scriptName) => new Promise((resolve, reject) => {
  const scriptPath = path.join(__dirname, scriptName);
  const child = spawn(process.execPath, [scriptPath], {
    cwd: path.resolve(__dirname, '../..'),
    env: process.env,
    stdio: 'inherit',
    shell: false
  });

  child.once('error', () => reject(new Error(`[INTEGRATION] Could not start ${scriptName}.`)));
  child.once('close', (code) => {
    if (code === 0) resolve();
    else reject(new Error(`[INTEGRATION] ${scriptName} failed; remaining tests were not started.`));
  });
});

const runIntegrationSuite = async () => {
  let db;
  try {
    // db.js rejects missing/invalid opt-in and incomplete dedicated settings
    // before constructing a pool. Verify the live target before launching tests.
    db = require('../../src/config/db');
    await assertIntegrationDatabase(db);
    await db.closePool();

    // POS requires empty tables before any other fixture is inserted.
    if (process.env.POS_CREDIT_TEST === '1') {
      await runScript('customer_credit_checkout.test.js');
    }
    for (const scriptName of integrationScripts) {
      console.log(`[INTEGRATION] Running ${scriptName}`);
      await runScript(scriptName);
    }
  } catch (error) {
    console.error(error && error.message ? error.message : '[INTEGRATION] Suite aborted safely.');
    if (db) {
      try {
        await db.closePool();
      } catch (_) {
        // Keep runner output free of driver connection details.
      }
    }
    process.exitCode = 1;
  }
};

runIntegrationSuite();