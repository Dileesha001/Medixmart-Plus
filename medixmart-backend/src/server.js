/**
 * Server entry point.
 * Binds the Express app to host and port, handles startup verification and graceful shutdown.
 */
const http = require('http');
const os = require('os');
const config = require('./config/environment');
const db = require('./config/db');
const app = require('./app');
const jobManager = require('./jobs');

const server = http.createServer(app);
let isShuttingDown = false;

const startServer = async () => {
  try {
    // Test database connection at startup
    const dbTest = await db.testConnection();
    if (dbTest.ok) {
      console.log(`[DB] Connected to PostgreSQL '${dbTest.database}' as '${dbTest.user}'`);
    } else {
      console.warn(`[DB WARNING] Database connection failed at startup: ${dbTest.error}`);
    }

    // Bind to 0.0.0.0 (or configured HOST) to enable local network (LAN) access for desktop & Android
    server.listen(config.port, config.host, () => {
      console.log(`=======================================================`);
      console.log(` Medixmart Plus Backend API`);
      console.log(` Running in:       ${config.env} mode`);
      console.log(` Listening on:     ${config.host}:${config.port}`);
      console.log(` Local Loopback:   http://127.0.0.1:${config.port}`);

      // Enumerate and display active IPv4 interfaces for mobile and cross-device testing
      const interfaces = os.networkInterfaces();
      for (const name of Object.keys(interfaces)) {
        for (const net of interfaces[name]) {
          if (net.family === 'IPv4' && !net.internal) {
            console.log(` LAN Interface:    http://${net.address}:${config.port} (${name})`);
          }
        }
      }

      console.log(` Android Emulator: http://10.0.2.2:${config.port}`);
      console.log(` Health check:     http://127.0.0.1:${config.port}/api/health`);
      console.log(` Timezone:         ${config.business.timezone}`);
      console.log(`=======================================================`);

      // Initialize all registered background jobs
      jobManager.startAll();
    });
  } catch (err) {
    console.error('[FATAL] Error starting server:', err);
    process.exit(1);
  }
};

// Graceful shutdown logic (idempotent, drains HTTP, waits for in-flight jobs, closes DB pool)
const gracefulShutdown = async (signal, options = {}) => {
  const exitFn = options.exitFn || process.exit;
  const timeoutMs = options.timeoutMs || 10000;

  if (isShuttingDown) {
    console.log(`[SHUTDOWN] Already shutting down (ignored duplicate ${signal}).`);
    return;
  }
  isShuttingDown = true;

  console.log(`\n[SHUTDOWN] Received ${signal}. Pausing scheduled jobs and closing HTTP server...`);
  jobManager.stopAll();

  const forceTimer = setTimeout(() => {
    console.error('[SHUTDOWN] Forced shutdown after timeout.');
    exitFn(1);
  }, timeoutMs);
  if (typeof forceTimer.unref === 'function') {
    forceTimer.unref();
  }

  const finishDrain = async () => {
    try {
      const drained = await jobManager.waitForIdle(5000);
      if (!drained) {
        console.warn('[SHUTDOWN WARNING] Background job did not finish within drain window; proceeding to close pool.');
      }
      await db.closePool();
      clearTimeout(forceTimer);
      console.log('[SHUTDOWN] Database pool closed. Exiting process.');
      exitFn(0);
    } catch (err) {
      clearTimeout(forceTimer);
      console.error('[SHUTDOWN ERROR] Error during database shutdown:', err);
      exitFn(1);
    }
  };

  if (server.listening) {
    server.close(async () => {
      console.log('[SHUTDOWN] HTTP server closed.');
      await finishDrain();
    });
    if (typeof server.closeIdleConnections === 'function') {
      server.closeIdleConnections();
    }
  } else {
    await finishDrain();
  }
};

if (require.main === module) {
  process.on('SIGINT', () => gracefulShutdown('SIGINT'));
  process.on('SIGTERM', () => gracefulShutdown('SIGTERM'));

  process.on('unhandledRejection', (reason, promise) => {
    console.error('[UNHANDLED REJECTION]', reason);
  });

  process.on('uncaughtException', (err) => {
    console.error('[UNCAUGHT EXCEPTION]', err);
    process.exit(1);
  });

  startServer();
}

module.exports = {
  server,
  startServer,
  gracefulShutdown
};

