/**
 * Central Background Job Manager & Observability Registry.
 * Coordinates lifecycle (start, stop, graceful drain) and status reporting
 * across all scheduled background jobs (expiryJob, future birthdayJob, etc.).
 */
const expiryJob = require('./expiryJob');
const birthdayJob = require('./birthdayJob');
const db = require('../config/db');

// Registry of active job modules exposing { start, stop, getStatus }
const registeredJobs = new Map([
  ['expiryJob', expiryJob],
  ['birthdayJob', birthdayJob]
]);

/**
 * Register an additional background job (e.g., Member 5's birthdayJob).
 * @param {string} name
 * @param {object} jobModule
 */
const registerJob = (name, jobModule) => {
  registeredJobs.set(name, jobModule);
};

/**
 * Start all registered scheduled jobs.
 */
const startAll = () => {
  for (const [name, job] of registeredJobs.entries()) {
    if (typeof job.start === 'function') {
      job.start();
    } else {
      console.warn(`[JOB:MANAGER] Registered job '${name}' does not implement start().`);
    }
  }
};

/**
 * Stop all registered cron schedules so no new triggers fire.
 */
const stopAll = () => {
  for (const [name, job] of registeredJobs.entries()) {
    if (typeof job.stop === 'function') {
      try {
        job.stop();
      } catch (err) {
        console.error(`[JOB:MANAGER ERROR] Failed stopping job '${name}':`, err.message);
      }
    }
  }
};

/**
 * Check if any registered background job is currently mid-execution.
 * @returns {boolean}
 */
const hasRunningJobs = () => {
  for (const job of registeredJobs.values()) {
    if (typeof job.getStatus === 'function' && job.getStatus().isRunning) {
      return true;
    }
  }
  return false;
};

/**
 * Wait until all in-flight background jobs finish or timeout expires.
 * @param {number} [timeoutMs=5000]
 * @returns {Promise<boolean>} true if drained cleanly, false if timed out
 */
const waitForIdle = async (timeoutMs = 5000) => {
  const deadline = Date.now() + timeoutMs;
  while (hasRunningJobs()) {
    if (Date.now() >= deadline) {
      return false;
    }
    await new Promise((resolve) => setTimeout(resolve, 100));
  }
  return true;
};

/**
 * Retrieve live status for all registered jobs and recent execution audit logs.
 */
const getObservabilityReport = async () => {
  const jobs = {};
  for (const [name, job] of registeredJobs.entries()) {
    jobs[name] = typeof job.getStatus === 'function' ? job.getStatus() : { status: 'unknown' };
  }

  let recentLogs = [];
  try {
    const logsRes = await db.query(
      `SELECT id, job_name, trigger_source, status, summary, error_message, duration_ms, started_at, completed_at
       FROM job_execution_logs
       ORDER BY started_at DESC
       LIMIT 20`
    );
    recentLogs = logsRes.rows;
  } catch (err) {
    // Non-fatal if table not yet migrated in a minimal test
    recentLogs = [];
  }

  return {
    activeCount: registeredJobs.size,
    anyRunning: hasRunningJobs(),
    jobs,
    recentLogs
  };
};

module.exports = {
  registerJob,
  startAll,
  stopAll,
  hasRunningJobs,
  waitForIdle,
  getObservabilityReport
};

