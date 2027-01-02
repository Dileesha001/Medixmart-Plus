/**
 * Batches Controller.
 * Manages FEFO batch listing, configured expiring/return-candidate queries,
 * single-batch inspection, and authenticated stock receipt intake.
 *
 * Uses existing harmonized `batches` columns and preserves database triggers
 * (e.g. trg_check_low_stock_after_batch_change).
 */
const db = require('../config/db');
const listPagination = require('../utils/inventoryPagination');
const config = require('../config/environment');
const alertService = require('../services/alert.service');
const getBusinessDate = require('../utils/businessDate');
const { successResponse, paginatedResponse } = require('../utils/response');
const { ValidationError, NotFoundError } = require('../utils/errors');

const MAX_INT = 2147483647;
const MAX_MONEY = 99999999.99;
const ISO_DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/;
const MONEY_PATTERN = /^\d+(\.\d{1,2})?$/;

const ALLOWED_STATUSES = new Set([
  'available',
  'active',
  'expiring_soon',
  'expired',
  'depleted',
  'inactive',
  'all'
]);

const BATCH_SELECT_COLUMNS = `
  b.id,
  b.medicine_id,
  m.name AS medicine_name,
  m.generic_name AS medicine_generic_name,
  m.strength AS medicine_strength,
  m.dosage_form AS medicine_dosage_form,
  m.reorder_level AS medicine_reorder_level,
  b.supplier_id,
  s.name AS supplier_name,
  s.phone AS supplier_phone,
  s.email AS supplier_email,
  b.batch_number,
  b.initial_quantity,
  b.current_quantity,
  b.purchase_price,
  b.selling_price,
  TO_CHAR(b.received_date, 'YYYY-MM-DD') AS received_date,
  TO_CHAR(b.expiry_date, 'YYYY-MM-DD') AS expiry_date,
  b.is_active,
  b.created_at,
  b.updated_at
`;

/**
 * Parse and validate a positive integer ID (route param or query param).
 * @param {any} rawValue
 * @param {string} fieldName
 * @returns {number}
 */
const parsePositiveInt = (rawValue, fieldName) => {
  const str = toStrictNumericString(rawValue);
  if (!/^\d+$/.test(str)) {
    throw new ValidationError(`${fieldName} must be a valid positive integer.`, [
      { field: fieldName, message: 'Invalid positive integer.' }
    ]);
  }
  const parsed = Number(str);
  if (!Number.isSafeInteger(parsed) || parsed <= 0 || parsed > MAX_INT) {
    throw new ValidationError(`${fieldName} must be a valid positive integer.`, [
      { field: fieldName, message: `Must be between 1 and ${MAX_INT}.` }
    ]);
  }
  return parsed;
};

/**
 * Convert only primitive numbers or strings to a validation string.
 * Objects and arrays must not become valid inputs through String coercion.
 * @param {any} rawValue
 * @returns {string}
 */
const toStrictNumericString = (rawValue) => {
  if (typeof rawValue === 'string') return rawValue.trim();
  if (typeof rawValue === 'number' && Number.isFinite(rawValue)) return String(rawValue);
  return '';
};

/**
 * Parse strict boolean-like query parameter ('true' | 'false').
 * @param {any} rawValue
 * @param {string} fieldName
 * @param {boolean} defaultValue
 * @returns {boolean}
 */
const parseBooleanQuery = (rawValue, fieldName, defaultValue) => {
  if (rawValue === undefined) return defaultValue;
  const normalized = String(rawValue).trim().toLowerCase();
  if (normalized === 'true') return true;
  if (normalized === 'false') return false;
  throw new ValidationError(`Invalid '${fieldName}' parameter. Allowed values: true, false.`, [
    { field: fieldName, message: "Must be 'true' or 'false'." }
  ]);
};

/**
 * Validate a strict calendar date string (YYYY-MM-DD).
 * Rejects impossible calendar dates such as 2026-02-31.
 * @param {any} rawValue
 * @param {string} fieldName
 * @returns {{ valid: boolean, value?: string, message?: string }}
 */
const validateIsoDate = (rawValue, fieldName) => {
  if (typeof rawValue !== 'string' || rawValue.trim() === '') {
    return { valid: false, message: `${fieldName} is required.` };
  }
  const trimmed = rawValue.trim();
  if (!ISO_DATE_PATTERN.test(trimmed)) {
    return { valid: false, message: `${fieldName} must use YYYY-MM-DD format.` };
  }
  const [year, month, day] = trimmed.split('-').map(Number);
  const candidate = new Date(Date.UTC(year, month - 1, day));
  if (
    candidate.getUTCFullYear() !== year ||
    candidate.getUTCMonth() + 1 !== month ||
    candidate.getUTCDate() !== day
  ) {
    return { valid: false, message: `${fieldName} is not a valid calendar date.` };
  }
  return { valid: true, value: trimmed };
};

/**
 * Validate a non-negative monetary amount matching NUMERIC(10, 2).
 * Accepts numeric values or decimal strings (matching Flutter BatchService).
 * @param {any} rawValue
 * @param {string} fieldName
 * @returns {{ valid: boolean, value?: string, message?: string }}
 */
const validateMoney = (rawValue, fieldName) => {
  const str = toStrictNumericString(rawValue);
  if (str === '') {
    return { valid: false, message: `${fieldName} is required.` };
  }
  if (!MONEY_PATTERN.test(str)) {
    return {
      valid: false,
      message: `${fieldName} must be a valid non-negative amount with at most 2 decimal places.`
    };
  }
  const num = Number(str);
  if (!Number.isFinite(num) || num < 0 || num > MAX_MONEY) {
    return {
      valid: false,
      message: `${fieldName} must be between 0.00 and ${MAX_MONEY.toFixed(2)}.`
    };
  }
  return { valid: true, value: num.toFixed(2) };
};

/**
 * List batches with filtering and pagination, ordered strictly by FEFO.
 * GET /api/batches
 * Accessible to Admin and Pharmacist.
 */
const listBatches = async (req, res) => {
  const {
    medicine_id,
    supplier_id,
    status,
    include_empty
  } = req.query;

  const { pageNum, limitNum, offset } = listPagination(req.query);

  const includeEmpty = parseBooleanQuery(include_empty, 'include_empty', false);
  const normalizedStatus = status !== undefined ? String(status).trim().toLowerCase() : undefined;

  if (normalizedStatus !== undefined && !ALLOWED_STATUSES.has(normalizedStatus)) {
    throw new ValidationError(
      `Invalid 'status' filter. Allowed values: ${Array.from(ALLOWED_STATUSES).join(', ')}.`,
      [{ field: 'status', message: 'Unsupported batch status filter.' }]
    );
  }

  const today = getBusinessDate();
  const conditions = [];
  const params = [];
  let paramIdx = 1;

  if (medicine_id !== undefined) {
    conditions.push(`b.medicine_id = $${paramIdx}`);
    params.push(parsePositiveInt(medicine_id, 'medicine_id'));
    paramIdx++;
  }

  if (supplier_id !== undefined) {
    conditions.push(`b.supplier_id = $${paramIdx}`);
    params.push(parsePositiveInt(supplier_id, 'supplier_id'));
    paramIdx++;
  }

  // Apply status filter (defaults to active batches; hides empty unless include_empty=true)
  switch (normalizedStatus) {
    case 'available':
    case 'active':
      conditions.push('b.is_active = TRUE');
      if (!includeEmpty) conditions.push('b.current_quantity > 0');
      conditions.push(`b.expiry_date >= $${paramIdx}::date`);
      params.push(today);
      paramIdx++;
      break;
    case 'expiring_soon':
      conditions.push('b.is_active = TRUE');
      if (!includeEmpty) conditions.push('b.current_quantity > 0');
      conditions.push(`b.expiry_date >= $${paramIdx}::date`);
      conditions.push(`b.expiry_date <= ($${paramIdx}::date + ($${paramIdx + 1}::int * INTERVAL '1 month'))`);
      params.push(today);
      paramIdx++;
      params.push(config.business.expiryWindowMonths);
      paramIdx++;
      break;
    case 'expired':
      conditions.push('b.is_active = TRUE');
      if (!includeEmpty) conditions.push('b.current_quantity > 0');
      conditions.push(`b.expiry_date < $${paramIdx}::date`);
      params.push(today);
      paramIdx++;
      break;
    case 'depleted':
      conditions.push('b.is_active = TRUE');
      conditions.push('b.current_quantity = 0');
      break;
    case 'inactive':
      conditions.push('b.is_active = FALSE');
      break;
    case 'all':
      // Explicit all includes inactive and depleted lots.
      break;
    default:
      conditions.push('b.is_active = TRUE');
      if (!includeEmpty) conditions.push('b.current_quantity > 0');
      break;
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  const countQuery = `
    SELECT COUNT(*) AS total
    FROM batches b
    ${whereClause}
  `;
  const countResult = await db.query(countQuery, params);
  const totalRecords = parseInt(countResult.rows[0].total, 10);

  const todayParamIdx = paramIdx;
  const monthsParamIdx = paramIdx + 1;
  const limitParamIdx = paramIdx + 2;
  const offsetParamIdx = paramIdx + 3;

  const dataQuery = `
    SELECT
      ${BATCH_SELECT_COLUMNS},
      (b.expiry_date - $${todayParamIdx}::date)::int AS days_to_expiry,
      CASE
        WHEN b.is_active = FALSE THEN 'inactive'
        WHEN b.current_quantity = 0 THEN 'depleted'
        WHEN b.expiry_date < $${todayParamIdx}::date THEN 'expired'
        WHEN b.expiry_date <= ($${todayParamIdx}::date + ($${monthsParamIdx}::int * INTERVAL '1 month')) THEN 'expiring_soon'
        ELSE 'valid'
      END AS expiry_status
    FROM batches b
    JOIN medicines m ON b.medicine_id = m.id
    JOIN suppliers s ON b.supplier_id = s.id
    ${whereClause}
    ORDER BY b.expiry_date ASC, b.id ASC
    LIMIT $${limitParamIdx} OFFSET $${offsetParamIdx}
  `;

  const dataResult = await db.query(dataQuery, [...params, today, config.business.expiryWindowMonths, limitNum, offset]);

  return paginatedResponse(res, dataResult.rows, {
    page: pageNum,
    limit: limitNum,
    total: totalRecords
  });
};

/**
 * List batches approaching expiry (configured return window by default).
 * GET /api/batches/expiring
 * Accessible to Admin and Pharmacist.
 * Must be mounted BEFORE GET /api/batches/:id.
 */
const listExpiringBatches = async (req, res) => {
  const {
    months = config.business.expiryWindowMonths,
    supplier_id,
    include_expired,
    include_empty,
    group_by
  } = req.query;

  const { pageNum, limitNum, offset } = listPagination(req.query);
  const monthsStr = String(months).trim();
  if (!/^\d+$/.test(monthsStr)) {
    throw new ValidationError('months must be a positive integer between 1 and 36.', [
      { field: 'months', message: 'Invalid months parameter.' }
    ]);
  }
  const monthsAhead = parseInt(monthsStr, 10);
  if (monthsAhead < 1 || monthsAhead > 36) {
    throw new ValidationError('months must be between 1 and 36.', [
      { field: 'months', message: 'Must be between 1 and 36.' }
    ]);
  }

  const includeEmpty = parseBooleanQuery(include_empty, 'include_empty', false);
  const includeExpired = parseBooleanQuery(include_expired, 'include_expired', false);

  const normalizedGroupBy = group_by !== undefined ? String(group_by).trim().toLowerCase() : 'none';
  if (normalizedGroupBy !== 'none' && normalizedGroupBy !== 'supplier') {
    throw new ValidationError("Invalid 'group_by' parameter. Allowed values: supplier.", [
      { field: 'group_by', message: "Only 'supplier' grouping is supported." }
    ]);
  }

  const today = getBusinessDate();
  const params = [today, monthsAhead];
  const conditions = [
    'b.is_active = TRUE',
    "b.expiry_date <= ($1::date + ($2::int * INTERVAL '1 month'))"
  ];

  if (!includeEmpty) conditions.push('b.current_quantity > 0');
  if (!includeExpired) {
    conditions.push('b.expiry_date >= $1::date');
  }

  if (supplier_id !== undefined) {
    conditions.push(`b.supplier_id = $${params.length + 1}`);
    params.push(parsePositiveInt(supplier_id, 'supplier_id'));
  }

  const dataQuery = `
    SELECT
      ${BATCH_SELECT_COLUMNS},
      (b.expiry_date - $1::date)::int AS days_to_expiry,
      CASE
        WHEN b.current_quantity = 0 THEN 'depleted'
        WHEN b.expiry_date < $1::date THEN 'expired'
        ELSE 'expiring_soon'
      END AS expiry_status,
      ROUND(b.current_quantity * b.purchase_price, 2) AS estimated_return_value
    FROM batches b
    JOIN medicines m ON b.medicine_id = m.id
    JOIN suppliers s ON b.supplier_id = s.id
    WHERE ${conditions.join(' AND ')}
    ORDER BY b.expiry_date ASC, b.id ASC
    LIMIT $${params.length + 1} OFFSET $${params.length + 2}
  `;

  const result = await db.query(dataQuery, [...params, limitNum + 1, offset]);
  const rows = result.rows.slice(0, limitNum);

  const totalUnits = rows.reduce((sum, r) => sum + Number(r.current_quantity || 0), 0);
  const totalReturnValue = Number(
    rows.reduce((sum, r) => sum + Number(r.estimated_return_value || 0), 0).toFixed(2)
  );

  const meta = {
    page: pageNum,
    limit: limitNum,
    has_next: result.rows.length > limitNum,
    months: monthsAhead,
    include_empty: includeEmpty,
    include_expired: includeExpired,
    group_by: normalizedGroupBy === 'supplier' ? 'supplier' : null,
    total_batches: rows.length,
    total_units: totalUnits,
    estimated_return_value: totalReturnValue.toFixed(2)
  };

  if (normalizedGroupBy === 'supplier') {
    const groupsMap = new Map();
    for (const row of rows) {
      if (!groupsMap.has(row.supplier_id)) {
        groupsMap.set(row.supplier_id, {
          supplier_id: row.supplier_id,
          supplier_name: row.supplier_name,
          supplier_phone: row.supplier_phone,
          supplier_email: row.supplier_email,
          batch_count: 0,
          total_units: 0,
          estimated_return_value: 0,
          batches: []
        });
      }
      const group = groupsMap.get(row.supplier_id);
      group.batch_count += 1;
      group.total_units += Number(row.current_quantity || 0);
      group.estimated_return_value = Number(
        (group.estimated_return_value + Number(row.estimated_return_value || 0)).toFixed(2)
      );
      group.batches.push(row);
    }

    const grouped = Array.from(groupsMap.values())
      .map((g) => ({
        ...g,
        estimated_return_value: g.estimated_return_value.toFixed(2)
      }))
      .sort((a, b) => a.supplier_name.localeCompare(b.supplier_name));

    return successResponse(res, grouped, meta, 200);
  }

  return successResponse(res, rows, meta, 200);
};

/**
 * Get a single batch by ID with medicine and supplier details.
 * GET /api/batches/:id
 * Accessible to Admin and Pharmacist.
 */
const getBatchById = async (req, res) => {
  const id = parsePositiveInt(req.params.id, 'id');
  const today = getBusinessDate();

  const queryText = `
    SELECT
      ${BATCH_SELECT_COLUMNS},
      (b.expiry_date - $2::date)::int AS days_to_expiry,
      CASE
        WHEN b.is_active = FALSE THEN 'inactive'
        WHEN b.current_quantity = 0 THEN 'depleted'
        WHEN b.expiry_date < $2::date THEN 'expired'
        WHEN b.expiry_date <= ($2::date + ($3::int * INTERVAL '1 month')) THEN 'expiring_soon'
        ELSE 'valid'
      END AS expiry_status
    FROM batches b
    JOIN medicines m ON b.medicine_id = m.id
    JOIN suppliers s ON b.supplier_id = s.id
    WHERE b.id = $1
  `;

  const result = await db.query(queryText, [id, today, config.business.expiryWindowMonths]);

  if (result.rows.length === 0) {
    throw new NotFoundError(`Batch with ID '${id}' was not found.`);
  }

  return successResponse(res, result.rows[0], {}, 200);
};

/**
 * Receive a new stock batch.
 * POST /api/batches
 * Accessible to Admin and Pharmacist.
 *
 * Returns the created batch directly in `response.data` so Flutter's
 * BatchService.receive() can read `response.data.id`.
 * Database trigger trg_check_low_stock_after_batch_change automatically
 * reconciles low-stock alerts on insert.
 */
const createBatch = async (req, res) => {
  const {
    medicine_id,
    supplier_id,
    batch_number,
    initial_quantity,
    purchase_price,
    selling_price,
    received_date,
    expiry_date
  } = req.body || {};

  const errors = [];

  // Validate medicine_id
  let parsedMedicineId = null;
  const medicineIdText = toStrictNumericString(medicine_id);
  if (!/^\d+$/.test(medicineIdText)) {
    errors.push({ field: 'medicine_id', message: 'Valid medicine_id is required.' });
  } else {
    parsedMedicineId = Number(medicineIdText);
    if (!Number.isSafeInteger(parsedMedicineId) || parsedMedicineId <= 0 || parsedMedicineId > MAX_INT) {
      errors.push({ field: 'medicine_id', message: 'medicine_id must be a positive integer.' });
    }
  }

  // Validate supplier_id
  let parsedSupplierId = null;
  const supplierIdText = toStrictNumericString(supplier_id);
  if (!/^\d+$/.test(supplierIdText)) {
    errors.push({ field: 'supplier_id', message: 'Valid supplier_id is required.' });
  } else {
    parsedSupplierId = Number(supplierIdText);
    if (!Number.isSafeInteger(parsedSupplierId) || parsedSupplierId <= 0 || parsedSupplierId > MAX_INT) {
      errors.push({ field: 'supplier_id', message: 'supplier_id must be a positive integer.' });
    }
  }

  // Validate batch_number
  const cleanBatchNumber = typeof batch_number === 'string' ? batch_number.trim() : '';
  if (cleanBatchNumber === '') {
    errors.push({ field: 'batch_number', message: 'Batch number is required.' });
  } else if (cleanBatchNumber.length > 50) {
    errors.push({ field: 'batch_number', message: 'Batch number cannot exceed 50 characters.' });
  }

  // Validate initial_quantity
  let parsedQuantity = null;
  const quantityText = toStrictNumericString(initial_quantity);
  if (!/^-?\d+$/.test(quantityText)) {
    errors.push({ field: 'initial_quantity', message: 'Quantity must be a positive integer.' });
  } else {
    parsedQuantity = Number(quantityText);
    if (!Number.isSafeInteger(parsedQuantity) || parsedQuantity <= 0 || parsedQuantity > MAX_INT) {
      errors.push({ field: 'initial_quantity', message: `Quantity must be between 1 and ${MAX_INT}.` });
    }
  }

  // Validate purchase_price and selling_price
  const purchaseCheck = validateMoney(purchase_price, 'Purchase price');
  if (!purchaseCheck.valid) {
    errors.push({ field: 'purchase_price', message: purchaseCheck.message });
  }

  const sellingCheck = validateMoney(selling_price, 'Selling price');
  if (!sellingCheck.valid) {
    errors.push({ field: 'selling_price', message: sellingCheck.message });
  }

  // Validate received_date and expiry_date (Asia/Colombo calendar date rules)
  const today = getBusinessDate();

  const receivedCheck = validateIsoDate(received_date, 'Received date');
  if (!receivedCheck.valid) {
    errors.push({ field: 'received_date', message: receivedCheck.message });
  } else if (receivedCheck.value > today) {
    errors.push({ field: 'received_date', message: 'Received date cannot be in the future.' });
  }

  const expiryCheck = validateIsoDate(expiry_date, 'Expiry date');
  if (!expiryCheck.valid) {
    errors.push({ field: 'expiry_date', message: expiryCheck.message });
  } else if (expiryCheck.value <= today) {
    errors.push({ field: 'expiry_date', message: 'Expiry date must be a future date.' });
  } else if (receivedCheck.valid && expiryCheck.value <= receivedCheck.value) {
    errors.push({ field: 'expiry_date', message: 'Expiry date must be after received date.' });
  }

  if (errors.length > 0) {
    throw new ValidationError('Invalid batch details provided.', errors);
  }

  // Insert batch; current_quantity initializes to initial_quantity.
  // Unique constraint uq_medicine_batch (medicine_id, batch_number) is mapped
  // by global error middleware to 409 DUPLICATE_ENTRY.
  const insertQuery = `
    INSERT INTO batches (
      medicine_id,
      supplier_id,
      batch_number,
      initial_quantity,
      current_quantity,
      purchase_price,
      selling_price,
      received_date,
      expiry_date,
      is_active
    )
    VALUES ($1, $2, $3, $4, $4, $5, $6, $7, $8, TRUE)
    RETURNING
      id,
      medicine_id,
      supplier_id,
      batch_number,
      initial_quantity,
      current_quantity,
      purchase_price,
      selling_price,
      TO_CHAR(received_date, 'YYYY-MM-DD') AS received_date,
      TO_CHAR(expiry_date, 'YYYY-MM-DD') AS expiry_date,
      is_active,
      created_at,
      updated_at
  `;

  const values = [
    parsedMedicineId,
    parsedSupplierId,
    cleanBatchNumber,
    parsedQuantity,
    purchaseCheck.value,
    sellingCheck.value,
    receivedCheck.value,
    expiryCheck.value
  ];

  const client = await db.getClient();
  let transactionStarted = false;
  let created;
  try {
    await client.query('BEGIN');
    transactionStarted = true;

    // Verify referenced medicine exists and is active within this transaction.
    const medRes = await client.query(
      'SELECT id, name, is_active FROM medicines WHERE id = $1 FOR UPDATE',
      [parsedMedicineId]
    );
    if (medRes.rows.length === 0) {
      throw new ValidationError(`Medicine with ID '${parsedMedicineId}' does not exist.`, [
        { field: 'medicine_id', message: 'Medicine not found.' }
      ]);
    }
    if (!medRes.rows[0].is_active) {
      throw new ValidationError(`Medicine '${medRes.rows[0].name}' is inactive and cannot receive new stock.`, [
        { field: 'medicine_id', message: 'Cannot receive stock for an inactive medicine.' }
      ]);
    }

    // Verify referenced supplier exists and is active within this transaction.
    const supRes = await client.query(
      'SELECT id, name, is_active FROM suppliers WHERE id = $1 FOR UPDATE',
      [parsedSupplierId]
    );
    if (supRes.rows.length === 0) {
      throw new ValidationError(`Supplier with ID '${parsedSupplierId}' does not exist.`, [
        { field: 'supplier_id', message: 'Supplier not found.' }
      ]);
    }
    if (!supRes.rows[0].is_active) {
      throw new ValidationError(`Supplier '${supRes.rows[0].name}' is inactive and cannot be used for new stock.`, [
        { field: 'supplier_id', message: 'Cannot receive stock from an inactive supplier.' }
      ]);
    }

    const insertResult = await client.query(insertQuery, values);
    created = insertResult.rows[0];
    // Reconcile this receipt atomically using the scheduled engine's rules.
    await alertService.generateExpiryAlertsForBatches(config.business.expiryWindowMonths, [created.id], client);
    await client.query('COMMIT');
    transactionStarted = false;
  } catch (error) {
    if (transactionStarted) {
      try {
        await client.query('ROLLBACK');
      } catch (_) {
        // Preserve and rethrow the original transaction error.
      }
    }
    throw error;
  } finally {
    client.release();
  }

  // Return batch directly in data so Flutter reads response.data.id
  return successResponse(
    res,
    created,
    {},
    201
  );
};

module.exports = {
  listBatches,
  listExpiringBatches,
  getBatchById,
  createBatch
};
