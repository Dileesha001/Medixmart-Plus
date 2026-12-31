/**
 * Alert Management Service.
 * Provides programmatic execution of the expiry calculation engine,
 * alert retrieval, filtering, and resolution.
 */
const db = require('../config/db');
const config = require('../config/environment');
const { NotFoundError, ValidationError } = require('../utils/errors');

const MAX_INT = 2147483647;
const ALERT_TYPES = new Set(['expiry_warning', 'expired', 'low_stock', 'credit_overdue', 'birthday']);
const ALERT_SEVERITIES = new Set(['info', 'warning', 'danger']);

const parsePositiveInteger = (value, field) => {
  if (typeof value !== 'number' && typeof value !== 'string') {
    throw new ValidationError(`${field} must be a positive integer.`);
  }
  const text = String(value === undefined || value === null ? '' : value).trim();
  if (!/^\d+$/.test(text)) throw new ValidationError(`${field} must be a positive integer.`);
  const parsed = Number(text);
  if (!Number.isSafeInteger(parsed) || parsed <= 0 || parsed > MAX_INT) {
    throw new ValidationError(`${field} must be a positive integer.`);
  }
  return parsed;
};

const parseNonNegativeInteger = (value, field) => {
  if (typeof value !== 'number' && typeof value !== 'string') {
    throw new ValidationError(`${field} must be a non-negative integer.`);
  }
  const text = String(value === undefined || value === null ? '' : value).trim();
  if (!/^\d+$/.test(text)) throw new ValidationError(`${field} must be a non-negative integer.`);
  const parsed = Number(text);
  if (!Number.isSafeInteger(parsed) || parsed > MAX_INT) {
    throw new ValidationError(`${field} must be a non-negative integer.`);
  }
  return parsed;
};

const validateEnum = (value, allowedValues, field, label) => {
  if (value !== undefined && !allowedValues.has(value)) {
    throw new ValidationError(`Invalid ${field} filter.`, [
      { field, message: `Unsupported ${label}.` }
    ]);
  }
};

/**
 * Execute the stored procedure to generate expiry and return-window alerts.
 * @param {number} [monthsAhead] - Expiry window in months (defaults to config.business.expiryWindowMonths or 7)
 * @returns {Promise<{ expired_alerts_created: number, warning_alerts_created: number, alerts_auto_resolved: number }>}
 */
const validateExpiryWindow = (monthsAhead) => {
  const windowMonths = monthsAhead !== undefined ? monthsAhead : (config.business.expiryWindowMonths || 7);
  if (!Number.isInteger(windowMonths) || windowMonths < 1 || windowMonths > 36) {
    throw new ValidationError('months_ahead must be between 1 and 36.', [
      { field: 'months_ahead', message: 'Must be between 1 and 36.' }
    ]);
  }
  return windowMonths;
};

const generateExpiryAlerts = async (monthsAhead) => {
  const windowMonths = validateExpiryWindow(monthsAhead);
  const query = 'SELECT * FROM generate_expiry_alerts($1)';
  const result = await db.query(query, [windowMonths]);
  return result.rows[0];
};

/**
 * Internal fixture-scoped expiry calculation. An empty ID array is a safe no-op;
 * this method is not used by the production admin endpoint.
 */
const generateExpiryAlertsForBatches = async (monthsAhead, batchIds) => {
  const windowMonths = validateExpiryWindow(monthsAhead);
  if (!Array.isArray(batchIds)) {
    throw new ValidationError('batch_ids must be an array of positive integer IDs.', [
      { field: 'batch_ids', message: 'Must be an array of positive integer IDs.' }
    ]);
  }

  const parsedBatchIds = [...new Set(batchIds.map((id, index) => parsePositiveInteger(id, `batch_ids[${index}]`)))];
  if (parsedBatchIds.length === 0) {
    return { expired_alerts_created: 0, warning_alerts_created: 0, alerts_auto_resolved: 0 };
  }

  const result = await db.query(
    'SELECT * FROM generate_expiry_alerts_for_batches($1, $2::int[])',
    [windowMonths, parsedBatchIds]
  );
  return result.rows[0];
};

/**
 * Check and reconcile low-stock alert state for a single medicine.
 * Accepts an optional pg PoolClient to participate in an active transaction.
 * @param {number} medicineId
 * @param {import('pg').PoolClient} [client]
 * @returns {Promise<{ medicine_id: number, available_stock: number, reorder_level: number, alert_created: boolean, alert_resolved: boolean } | null>}
 */
const checkLowStockForMedicine = async (medicineId, client = null) => {
  const executor = client || db;
  const result = await executor.query('SELECT * FROM check_low_stock($1)', [medicineId]);
  return result.rows[0] || null;
};

/**
 * Execute a full-catalog low-stock scan across all medicines.
 * @returns {Promise<{ medicines_checked: number, low_stock_alerts_created: number, low_stock_alerts_resolved: number }>}
 */
const generateLowStockAlerts = async () => {
  const result = await db.query('SELECT * FROM generate_low_stock_alerts()');
  return result.rows[0];
};

/**
 * Retrieve active or historical alerts with optional filtering.
 * @param {object} [filters]
 * @param {boolean} [filters.is_resolved=false]
 * @param {string} [filters.alert_type]
 * @param {string} [filters.severity]
 * @param {number} [filters.limit=50]
 * @param {number} [filters.offset=0]
 */
const getAlerts = async (filters = {}) => {
  const {
    is_resolved = false,
    alert_type,
    severity,
    limit = 50,
    offset = 0
  } = filters;

  if (typeof is_resolved !== 'boolean') {
    throw new ValidationError('is_resolved must be a boolean value.', [
      { field: 'is_resolved', message: 'Must be true or false.' }
    ]);
  }

  validateEnum(alert_type, ALERT_TYPES, 'alert_type', 'alert type');
  validateEnum(severity, ALERT_SEVERITIES, 'severity', 'alert severity');
  const parsedLimit = Math.min(100, parsePositiveInteger(limit, 'limit'));
  const parsedOffset = parseNonNegativeInteger(offset, 'offset');

  const conditions = [];
  const params = [];
  let paramIdx = 1;

  if (is_resolved !== undefined) {
    conditions.push(`a.is_resolved = $${paramIdx}`);
    params.push(is_resolved);
    paramIdx++;
  }

  if (alert_type !== undefined) {
    conditions.push(`a.alert_type = $${paramIdx}`);
    params.push(alert_type);
    paramIdx++;
  }

  if (severity !== undefined) {
    conditions.push(`a.severity = $${paramIdx}`);
    params.push(severity);
    paramIdx++;
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  const dataQuery = `
    SELECT 
      a.id,
      a.alert_type,
      a.severity,
      a.title,
      a.message,
      a.reference_table,
      a.reference_id,
      a.is_resolved,
      a.resolved_at,
      a.created_at
    FROM alerts a
    ${whereClause}
    ORDER BY 
      CASE a.severity
        WHEN 'danger' THEN 1
        WHEN 'warning' THEN 2
        WHEN 'info' THEN 3
        ELSE 4
      END,
      a.created_at DESC
    LIMIT $${paramIdx} OFFSET $${paramIdx + 1}
  `;

  params.push(parsedLimit, parsedOffset);

  const countQuery = `
    SELECT COUNT(*)::int AS total
    FROM alerts a
    ${whereClause}
  `;

  const [dataRes, countRes] = await Promise.all([
    db.query(dataQuery, params),
    db.query(countQuery, params.slice(0, paramIdx - 1))
  ]);

  return {
    alerts: dataRes.rows,
    total: countRes.rows[0].total
  };
};

/**
 * Resolve an active alert by ID.
 * @param {number} alertId
 */
const resolveAlert = async (alertId) => {
  const updateQuery = `
    UPDATE alerts
    SET is_resolved = TRUE,
        resolved_at = CURRENT_TIMESTAMP
    WHERE id = $1
    RETURNING id, alert_type, severity, title, is_resolved, resolved_at
  `;
  const result = await db.query(updateQuery, [alertId]);

  if (result.rows.length === 0) {
    throw new NotFoundError(`Alert with ID ${alertId} was not found.`);
  }

  return result.rows[0];
};

/**
 * Get count summary of active alerts for dashboard widgets.
 */
const getAlertSummary = async () => {
  const query = `
    SELECT 
      COUNT(*)::int AS total_active,
      COUNT(*) FILTER (WHERE severity = 'danger')::int AS danger_count,
      COUNT(*) FILTER (WHERE severity = 'warning')::int AS warning_count,
      COUNT(*) FILTER (WHERE severity = 'info')::int AS info_count,
      COUNT(*) FILTER (WHERE alert_type = 'expired')::int AS expired_count,
      COUNT(*) FILTER (WHERE alert_type = 'expiry_warning')::int AS expiring_soon_count,
      COUNT(*) FILTER (WHERE alert_type = 'low_stock')::int AS low_stock_count
    FROM alerts
    WHERE is_resolved = FALSE
  `;
  const result = await db.query(query);
  return result.rows[0];
};

module.exports = {
  generateExpiryAlerts,
  generateExpiryAlertsForBatches,
  checkLowStockForMedicine,
  generateLowStockAlerts,
  getAlerts,
  resolveAlert,
  getAlertSummary,
  ALERT_TYPES,
  ALERT_SEVERITIES,
  parsePositiveInteger,
  MAX_INT
};
