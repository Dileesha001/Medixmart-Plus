const assert = require('assert');
const Module = require('module');
const path = require('path');

const config = { business: { timezone: 'Asia/Colombo' }, isProduction: true };
const originalLoad = Module._load;
Module._load = function (request, parent, isMain) {
  if (request === '../config/environment') return config;
  return originalLoad.call(this, request, parent, isMain);
};
const getBusinessDate = require(path.resolve(__dirname, '../../src/utils/businessDate'));
Module._load = originalLoad;

assert.strictEqual(getBusinessDate(new Date('2026-01-01T18:29:59.000Z')), '2026-01-01');
assert.strictEqual(getBusinessDate(new Date('2026-01-01T18:30:00.000Z')), '2026-01-02');
assert.strictEqual(getBusinessDate(new Date('2026-01-01T17:59:59.000Z')), '2026-01-01');
console.log('[PASS] Business date follows configured timezone immediately before and after Colombo midnight');

const envPath = path.resolve(__dirname, '../../src/config/environment');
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
delete require.cache[envPath];
assert.throws(() => require(envPath), /Invalid TIMEZONE/);
delete require.cache[envPath];
Module._load = originalLoad;
for (const [key, value] of Object.entries(previousValues)) {
  if (value === undefined) delete process.env[key];
  else process.env[key] = value;
}
if (envCacheEntry) require.cache[envPath] = envCacheEntry;
console.log('[PASS] Invalid TIMEZONE configuration is rejected during startup');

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
require(path.resolve(__dirname, '../../src/config/db'));
Module._load = originalLoad;
assert.strictEqual(poolConfig.options, '-c timezone=Asia/Colombo');
console.log('[PASS] Shared PostgreSQL Pool starts connections with configured business timezone');
