/**
 * PostgreSQL Connection Pool.
 * Manages connections, transactions, and error propagation.
 */
const path = require('path');
const { Pool } = require('pg');
const config = require('./environment');

const optInValue = process.env.INTEGRATION_TEST_OPT_IN;
const launchedPath = process.argv[1] ? path.resolve(process.argv[1]).toLowerCase() : '';
const integrationDirectory = `${path.resolve(__dirname, '../../tests/integration')}${path.sep}`.toLowerCase();
const isIntegrationScript = launchedPath.startsWith(integrationDirectory);
// These dev suites own their DB_* contract (temporary tables or a guarded empty postest DB).
const devSuite = [
  'customer_birthday.test.js', 'health.test.js', 'run_reports_test.js'
].some(name => launchedPath === path.join(integrationDirectory, name));
const posSuite = launchedPath === path.join(integrationDirectory, 'customer_credit_checkout.test.js')
  && process.env.POS_CREDIT_TEST === '1' && /^postest_[0-9a-f]{10}$/.test(config.db.database);
const importTestPath = path.resolve(__dirname, '../../../scripts/data-import/import.test.js').toLowerCase();
const isStockImportScript = launchedPath === importTestPath;
const stockSuite = isStockImportScript && (
  process.env.STOCK_IMPORT_TEST === '1' ||
  (process.env.STOCK_SCHEMA_TEST === '1' && /^csvtest_[0-9a-f]{10}$/.test(config.db.database))
);
const isTestProcess = (isIntegrationScript && !devSuite && !posSuite) || (isStockImportScript && !stockSuite);
const integrationMode = optInValue === '1';

if ((optInValue !== undefined && optInValue !== '1') || (isTestProcess && !integrationMode)) {
  throw new Error('[DB] Integration database opt-in is required and must equal 1; no pool was created.');
}

const integrationTest = {
  enabled: integrationMode,
  approvedDatabaseName: null
};

let poolConfig = config.db;
if (integrationMode) {
  const requiredIntegrationVars = [
    'INTEGRATION_TEST_DB_HOST',
    'INTEGRATION_TEST_DB_PORT',
    'INTEGRATION_TEST_DB_NAME',
    'INTEGRATION_TEST_DB_USER',
    'INTEGRATION_TEST_DB_PASSWORD',
    'INTEGRATION_TEST_APPROVED_DB_NAME'
  ];
  const missingIntegrationVars = requiredIntegrationVars.filter((name) => {
    const value = process.env[name];
    return value === undefined || value.trim() === '';
  });
  if (missingIntegrationVars.length > 0) {
    throw new Error('[DB] Integration database configuration is incomplete; pool was not created.');
  }

  const integrationPortText = process.env.INTEGRATION_TEST_DB_PORT.trim();
  const integrationPort = Number(integrationPortText);
  if (!/^\d+$/.test(integrationPortText) || !Number.isSafeInteger(integrationPort) || integrationPort < 1 || integrationPort > 65535) {
    throw new Error('[DB] Integration database configuration is invalid; pool was not created.');
  }

  const integrationDatabaseName = process.env.INTEGRATION_TEST_DB_NAME.trim();
  const approvedDatabaseName = process.env.INTEGRATION_TEST_APPROVED_DB_NAME.trim();
  if (integrationDatabaseName !== approvedDatabaseName) {
    throw new Error('[DB] Integration database approval does not match its configured target; pool was not created.');
  }

  // Integration mode uses only dedicated integration values for connection
  // identity. Ordinary DB_* connection values are never used as fallback.
  poolConfig = {
    host: process.env.INTEGRATION_TEST_DB_HOST.trim(),
    port: integrationPort,
    database: integrationDatabaseName,
    user: process.env.INTEGRATION_TEST_DB_USER.trim(),
    password: process.env.INTEGRATION_TEST_DB_PASSWORD,
    max: 5,
    idleTimeoutMillis: 30000,
    connectionTimeoutMillis: 5000
  };
  integrationTest.approvedDatabaseName = approvedDatabaseName;
}

const pool = new Pool({
  ...poolConfig,
  // PostgreSQL applies this at startup to every physical pool connection.
  options: `-c timezone=${config.business.timezone}`
});

if (!integrationMode && !devSuite && !posSuite && !stockSuite &&
    (process.env.NODE_ENV === 'test' || process.env.NODE_TEST_CONTEXT !== undefined)) {
  // Allow test modules to import configuration without opening an unapproved connection.
  pool.connect = () => {
    throw new Error('[DB] Test database access requires explicit integration opt-in.');
  };
}

// Only log bounded codes and local context. Driver messages can contain credentials or addresses.
pool.on('error', (error) => {
  const code = typeof error?.code === 'string' && /^(?:[0-9A-Z]{5}|ECONNRESET|ECONNREFUSED|ETIMEDOUT|EPIPE|ENOTFOUND|EHOSTUNREACH|EAI_AGAIN)$/.test(error.code)
    ? error.code : 'UNKNOWN';
  console.error('[DB] Unexpected database pool error.', { code, action: 'idle connection' });
});

let closePoolPromise;
/** Gracefully close the pool. Safe to call more than once. */
const closePool = () => {
  if (!closePoolPromise) {
    closePoolPromise = pool.end().then(() => {
      console.log('[DB] Connection pool closed.');
    });
  }
  return closePoolPromise;
};

let integrationVerificationPromise;
/**
 * Verify the actual database selected by this pool before any integration SQL.
 * The verification query uses the raw pool to avoid recursively calling query().
 */
const verifyIntegrationDatabase = () => {
  if (!integrationMode) {
    return Promise.reject(new Error('[DB] Integration database opt-in is required; no test SQL was executed.'));
  }

  if (!integrationVerificationPromise) {
    integrationVerificationPromise = (async () => {
      try {
        const result = await pool.query('SELECT current_database() AS database_name');
        const actualDatabaseName = result.rows && result.rows[0] && result.rows[0].database_name;
        if (actualDatabaseName !== integrationTest.approvedDatabaseName) {
          throw new Error('database mismatch');
        }
      } catch (_) {
        try {
          await closePool();
        } catch (_) {
          // Keep the verification error sanitized if pool shutdown also fails.
        }
        throw new Error('[DB] Integration database verification failed; no test SQL was executed.');
      }
    })();
  }
  return integrationVerificationPromise;
};

/**
 * Execute one parameterized query. Integration mode verifies the live database
 * before the first query in this process.
 */
const query = async (text, params) => {
  if (integrationMode) await verifyIntegrationDatabase();
  const start = Date.now();
  const res = await pool.query(text, params);
  const duration = Date.now() - start;
  if (!config.isProduction && duration > 100) {
    console.warn(`[DB SLOW QUERY] ${duration}ms: ${text.slice(0, 100)}`);
  }
  return res;
};

/** Acquire a client only after integration database verification. */
const getClient = async () => {
  if (integrationMode) await verifyIntegrationDatabase();
  return await pool.connect();
};

/** Verify connectivity without exposing connection settings in logs. */
const testConnection = async () => {
  try {
    if (integrationMode) await verifyIntegrationDatabase();
    const res = await pool.query('SELECT NOW() AS now, current_database() AS db, current_user AS user');
    return {
      ok: true,
      timestamp: res.rows[0].now,
      database: res.rows[0].db,
      user: res.rows[0].user
    };
  } catch (err) {
    return {
      ok: false,
      error: integrationMode ? 'Integration database verification failed.' : 'Database connection failed.'
    };
  }
};

module.exports = {
  pool,
  query,
  getClient,
  testConnection,
  closePool,
  integrationTest,
  verifyIntegrationDatabase
};