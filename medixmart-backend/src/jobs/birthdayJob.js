const cron = require('node-cron');
const db = require('../config/db');
const config = require('../config/environment');

let task = null;
let isRunning = false;
let lastRunTime = null;
let lastRunStatus = 'idle';
const expression = '0 8 * * *';

// Create staff-facing reminders. External delivery requires an agreed provider.
async function runBirthdayCheck() {
  if (isRunning) return { skipped: true };
  isRunning = true;
  let client;
  try {
    client = await db.getClient();
    await client.query('BEGIN');
    await client.query('SELECT pg_advisory_xact_lock(74109501)');
    const timezone = config.business.timezone;
    const result = await client.query(
      `INSERT INTO alerts (alert_type, severity, title, message, reference_table, reference_id)
       SELECT 'birthday', 'info', 'Customer birthday', c.name || ' has a birthday today.', 'customers', c.id
       FROM customers c
       WHERE c.is_active = TRUE AND c.date_of_birth IS NOT NULL
         AND EXTRACT(MONTH FROM c.date_of_birth) = EXTRACT(MONTH FROM timezone($1, CURRENT_TIMESTAMP))
         AND EXTRACT(DAY FROM c.date_of_birth) = EXTRACT(DAY FROM timezone($1, CURRENT_TIMESTAMP))
         AND NOT EXISTS (
           SELECT 1 FROM alerts a WHERE a.alert_type = 'birthday'
             AND a.reference_table = 'customers' AND a.reference_id = c.id
             AND timezone($1, a.created_at)::date = timezone($1, CURRENT_TIMESTAMP)::date
         )`, [timezone]);
    await client.query('COMMIT');
    lastRunStatus = 'success';
    lastRunTime = new Date().toISOString();
    return { remindersCreated: result.rowCount };
  } catch (error) {
    if (client) await client.query('ROLLBACK');
    lastRunStatus = 'failed';
    console.error('[JOB:BIRTHDAY]', error.message);
    return { error: error.message };
  } finally {
    if (client) client.release();
    isRunning = false;
  }
}

function start() {
  if (task) return task;
  task = cron.schedule(expression, runBirthdayCheck, { timezone: config.business.timezone });
  setImmediate(runBirthdayCheck);
  return task;
}

function stop() {
  if (task) task.stop();
  task = null;
}

function getStatus() {
  return { isScheduled: Boolean(task), isRunning, cronExpression: expression,
    timezone: config.business.timezone, lastRunTime, lastRunStatus };
}

module.exports = { start, stop, getStatus, runBirthdayCheck };
