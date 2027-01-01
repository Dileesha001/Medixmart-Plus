const assert = require('assert');
const Module = require('module');
const path = require('path');

const config = { business: { timezone: 'Asia/Colombo' }, isProduction: true };
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/environment') return config;
  return originalLoad.call(this, request, parent, isMain);
};
let getBusinessDate;
try {
  getBusinessDate = require(path.resolve(__dirname, '../../src/utils/businessDate'));
} finally {
  Module._load = originalLoad;
}

assert.strictEqual(getBusinessDate(new Date('2026-01-01T18:29:59.000Z')), '2026-01-01');
assert.strictEqual(getBusinessDate(new Date('2026-01-01T18:30:00.000Z')), '2026-01-02');
assert.strictEqual(getBusinessDate(new Date('2026-01-01T17:59:59.000Z')), '2026-01-01');
console.log('[PASS] Business date follows configured timezone immediately before and after Colombo midnight');

const envPath = require.resolve('../../src/config/environment');
const envCacheEntry = require.cache[envPath];
const requiredValues = {
  PORT: '3000', DB_HOST: 'localhost', DB_PORT: '5432', DB_NAME: 'medixmart',
  DB_USER: 'test', DB_PASSWORD: 'test', JWT_SECRET: 'test-secret', TIMEZONE: 'Not/A_Timezone'
};
const previousValues = Object.fromEntries(Object.keys(requiredValues).map((key) => [key, process.env[key]]));
Object.assign(process.env, requiredValues);
Module._load = function (request, parent, isMain) {
  if (request === 'dotenv') return { config() {} };
  return originalLoad.call(this, request, parent, isMain);
};
try {
  delete require.cache[envPath];
  assert.throws(() => require(envPath), /Invalid TIMEZONE/);
} finally {
  delete require.cache[envPath];
  Module._load = originalLoad;
  for (const [key, value] of Object.entries(previousValues)) {
    if (value === undefined) delete process.env[key];
    else process.env[key] = value;
  }
  if (envCacheEntry) require.cache[envPath] = envCacheEntry;
}
console.log('[PASS] Invalid TIMEZONE configuration is rejected during startup');

function loadEnvironmentWithExpiryWindow(value) {
  const envPath = require.resolve('../../src/config/environment');
  const resolvedEnvPath = require.resolve(envPath);
  const cachedEnvironment = require.cache[resolvedEnvPath];
  const testEnv = {
    PORT: '3000', DB_HOST: 'localhost', DB_PORT: '5432', DB_NAME: 'medixmart_test',
    DB_USER: 'test', DB_PASSWORD: 'test', JWT_SECRET: 'test-secret', TIMEZONE: 'Asia/Colombo'
  };
  const keys = [...Object.keys(testEnv), 'EXPIRY_WINDOW_MONTHS'];
  const previousValues = Object.fromEntries(keys.map((key) => [key, process.env[key]]));
  const previousLoad = Module._load;

  Object.assign(process.env, testEnv);
  if (value === undefined) delete process.env.EXPIRY_WINDOW_MONTHS;
  else process.env.EXPIRY_WINDOW_MONTHS = value;

  Module._load = function (request, parent, isMain) {
    if (request === 'dotenv') return { config() {} };
    return previousLoad.call(this, request, parent, isMain);
  };
  delete require.cache[resolvedEnvPath];
  try {
    return require(envPath);
  } finally {
    delete require.cache[resolvedEnvPath];
    Module._load = previousLoad;
    for (const [key, previousValue] of Object.entries(previousValues)) {
      if (previousValue === undefined) delete process.env[key];
      else process.env[key] = previousValue;
    }
    if (cachedEnvironment) require.cache[resolvedEnvPath] = cachedEnvironment;
  }
}

assert.strictEqual(loadEnvironmentWithExpiryWindow(undefined).business.expiryWindowMonths, 7);
assert.strictEqual(loadEnvironmentWithExpiryWindow('1').business.expiryWindowMonths, 1);
assert.strictEqual(loadEnvironmentWithExpiryWindow('36').business.expiryWindowMonths, 36);
for (const value of ['', '0', '37', '2abc', '1.5', '-1', '999999999999999999999']) {
  assert.throws(
    () => loadEnvironmentWithExpiryWindow(value),
    /EXPIRY_WINDOW_MONTHS must be an integer between 1 and 36/,
    `Invalid expiry window ${JSON.stringify(value)} should fail startup validation`
  );
}
console.log('[PASS] Expiry window defaults to 7 and strictly accepts only configured integers from 1 through 36');

let poolConfig;
class FakePool {
  constructor(value) { poolConfig = value; }
  on() {}
  async query() { return { rows: [] }; }
  async connect() { return { release() {} }; }
  async end() {}
}
Module._load = function (request, parent, isMain) {
  if (request === 'pg') return { Pool: FakePool };
  if (request === './environment') return config;
  return originalLoad.call(this, request, parent, isMain);
};
try {
  require('../../src/config/db');
} finally {
  Module._load = originalLoad;
}
assert.strictEqual(poolConfig.options, '-c timezone=Asia/Colombo');
console.log('[PASS] Shared PostgreSQL Pool starts connections with configured business timezone');
