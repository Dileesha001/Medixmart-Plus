/**
 * Alert Controller.
 * Exposes endpoints for alert feeds, dashboard summaries, resolution,
 * and on-demand expiry calculation runs.
 */
const alertService = require('../services/alert.service');
const { successResponse, paginatedResponse } = require('../utils/response');
const { ValidationError } = require('../utils/errors');

const { ALERT_TYPES, ALERT_SEVERITIES, parsePositiveInteger, MAX_INT } = alertService;

const parseBooleanFilter = (value, field) => {
  if (value === true || value === 'true') return true;
  if (value === false || value === 'false') return false;
  throw new ValidationError(`${field} must be true or false.`, [
    { field, message: 'Must be true or false.' }
  ]);
};

/**
 * List alerts with optional filters and pagination.
 * GET /api/alerts
 */
const listAlerts = async (req, res) => {
  const {
    is_resolved,
    alert_type,
    severity,
    page = 1,
    limit = 20
  } = req.query;

  const pageNum = page === undefined ? 1 : parsePositiveInteger(page, 'page');
  const requestedLimit = limit === undefined ? 20 : parsePositiveInteger(limit, 'limit');
  const limitNum = Math.min(100, requestedLimit);
  const offset = (pageNum - 1) * limitNum;
  if (!Number.isSafeInteger(offset) || offset > MAX_INT) {
    throw new ValidationError('Pagination offset exceeds the supported range.', [
      { field: 'page', message: 'Page is too high for the selected limit.' }
    ]);
  }

  const resolvedFilter = is_resolved !== undefined ? parseBooleanFilter(is_resolved, 'is_resolved') : false;
  if (alert_type !== undefined && !ALERT_TYPES.has(alert_type)) {
    throw new ValidationError('Invalid alert_type filter.', [{ field: 'alert_type', message: 'Unsupported alert type.' }]);
  }
  if (severity !== undefined && !ALERT_SEVERITIES.has(severity)) {
    throw new ValidationError('Invalid severity filter.', [{ field: 'severity', message: 'Unsupported alert severity.' }]);
  }

  const { alerts, total } = await alertService.getAlerts({
    is_resolved: resolvedFilter,
    alert_type,
    severity,
    limit: limitNum,
    offset
  });

  return paginatedResponse(res, alerts, {
    page: pageNum,
    limit: limitNum,
    total,
    totalPages: Math.ceil(total / limitNum),
    hasNext: offset + limitNum < total,
    hasPrev: pageNum > 1
  });
};

/**
 * Get active alerts summary for dashboard counters.
 * GET /api/alerts/summary
 */
const getAlertSummary = async (req, res) => {
  const summary = await alertService.getAlertSummary();
  return successResponse(res, summary, {}, 200);
};

/**
 * Resolve an active alert.
 * PATCH /api/alerts/:id/resolve
 */
const resolveAlert = async (req, res) => {
  const alertId = parsePositiveInteger(req.params.id, 'id');

  const updatedAlert = await alertService.resolveAlert(alertId);
  return successResponse(res, {
    message: 'Alert marked as resolved.',
    alert: updatedAlert
  }, {}, 200);
};

/**
 * Trigger the expiry alert engine on-demand.
 * POST /api/alerts/generate-expiry
 * Admin only.
 */
const runExpiryEngine = async (req, res) => {
  const { months_ahead } = req.body || {};
  const parsedMonths = months_ahead !== undefined ? parsePositiveInteger(months_ahead, 'months_ahead') : undefined;

  if (parsedMonths !== undefined && parsedMonths > 36) {
    throw new ValidationError('months_ahead must be between 1 and 36.', [
      { field: 'months_ahead', message: 'Must be between 1 and 36.' }
    ]);
  }

  const result = await alertService.generateExpiryAlerts(parsedMonths);

  return successResponse(res, {
    message: 'Expiry alert engine executed successfully.',
    stats: {
      expired_alerts_created: result.expired_alerts_created,
      warning_alerts_created: result.warning_alerts_created,
      alerts_auto_resolved: result.alerts_auto_resolved
    }
  }, {}, 200);
};

/**
 * Trigger a full-catalog low-stock alert scan on-demand.
 * POST /api/alerts/generate-low-stock
 * Admin only.
 */
const runLowStockEngine = async (req, res) => {
  const result = await alertService.generateLowStockAlerts();

  return successResponse(res, {
    message: 'Low-stock alert engine executed successfully.',
    stats: {
      medicines_checked: result.medicines_checked,
      low_stock_alerts_created: result.low_stock_alerts_created,
      low_stock_alerts_resolved: result.low_stock_alerts_resolved
    }
  }, {}, 200);
};

module.exports = {
  listAlerts,
  getAlertSummary,
  resolveAlert,
  runExpiryEngine,
  runLowStockEngine
};

