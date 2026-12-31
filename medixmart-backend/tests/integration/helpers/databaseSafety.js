/**
 * Shared integration database safety guard.
 * Delegates to the pool's verified actual-database check.
 */
const assertIntegrationDatabase = async (db) => {
  if (!db || !db.integrationTest || db.integrationTest.enabled !== true || typeof db.verifyIntegrationDatabase !== 'function') {
    throw new Error('[DB] Integration database opt-in is required; no test SQL was executed.');
  }

  try {
    await db.verifyIntegrationDatabase();
  } catch (_) {
    try {
      await db.closePool();
    } catch (_) {
      // Preserve the sanitized safety error even if pool shutdown also fails.
    }
    throw new Error('[DB] Integration database verification failed; schema initialization was blocked.');
  }
};

module.exports = assertIntegrationDatabase;