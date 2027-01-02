/**
 * Environment configuration and startup validator.
 * Validates required configuration before allowing the server to boot.
 */
const path = require('path');
const dotenv = require('dotenv');

// Load .env file from medixmart-backend root
dotenv.config({ path: path.resolve(__dirname, '../../.env') });

const requiredEnvVars = [
  'PORT',
  'DB_HOST',
  'DB_PORT',
  'DB_NAME',
  'DB_USER',
  'DB_PASSWORD',
  'JWT_SECRET'
];

const missing = requiredEnvVars.filter((varName) => !process.env[varName] || process.env[varName].trim() === '');

if (missing.length > 0) {
  const errorMessage = `[FATAL] Missing required environment variables: ${missing.join(', ')}. Server startup aborted.`;
  console.error(errorMessage);
  throw new Error(errorMessage);
}

const businessTimezone = process.env.TIMEZONE || 'Asia/Colombo';
try {
  new Intl.DateTimeFormat('en-US', { timeZone: businessTimezone });
} catch (_) {
  throw new Error(`[FATAL] Invalid TIMEZONE value '${businessTimezone}'. Use a valid IANA timezone.`);
}

const expiryWindowRaw = process.env.EXPIRY_WINDOW_MONTHS;
let expiryWindowMonths = 7;
if (expiryWindowRaw !== undefined) {
  const normalizedExpiryWindow = expiryWindowRaw.trim();
  const parsedExpiryWindow = Number(normalizedExpiryWindow);
  if (
    !/^\d+$/.test(normalizedExpiryWindow) ||
    !Number.isSafeInteger(parsedExpiryWindow) ||
    parsedExpiryWindow < 1 ||
    parsedExpiryWindow > 36
  ) {
    throw new Error('[FATAL] EXPIRY_WINDOW_MONTHS must be an integer between 1 and 36.');
  }
  expiryWindowMonths = parsedExpiryWindow;
}

const config = {
  env: process.env.NODE_ENV || 'development',
  isProduction: process.env.NODE_ENV === 'production',
  host: process.env.HOST || '0.0.0.0',
  port: parseInt(process.env.PORT, 10) || 3000,
  
  db: {
    host: process.env.DB_HOST,
    port: parseInt(process.env.DB_PORT, 10) || 5432,
    database: process.env.DB_NAME,
    user: process.env.DB_USER,
    password: process.env.DB_PASSWORD,
    max: parseInt(process.env.DB_MAX_CONNECTIONS, 10) || 20,
    idleTimeoutMillis: parseInt(process.env.DB_IDLE_TIMEOUT_MS, 10) || 30000,
    connectionTimeoutMillis: parseInt(process.env.DB_CONNECTION_TIMEOUT_MS, 10) || 5000
  },
  
  jwt: {
    secret: process.env.JWT_SECRET,
    expiresIn: process.env.JWT_EXPIRES_IN || '8h'
  },
  
  cors: {
    origin: process.env.CORS_ORIGIN || '*'
  },
  
  business: {
    timezone: businessTimezone,
    expiryWindowMonths
  },
  
  jobs: {
    expiryCron: process.env.EXPIRY_JOB_CRON || '0 6 * * *',
    runExpiryOnStartup: process.env.EXPIRY_JOB_RUN_ON_STARTUP !== 'false'
  }
};

module.exports = config;

