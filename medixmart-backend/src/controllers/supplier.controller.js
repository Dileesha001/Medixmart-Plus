/**
 * Suppliers Controller.
 * Manages supplier directory listing, retrieval, creation, updates,
 * active/inactive status toggling, and safe soft-deactivation.
 */
const db = require('../config/db');
const { successResponse, paginatedResponse } = require('../utils/response');
const { ValidationError, NotFoundError } = require('../utils/errors');

const PHONE_ALLOWED_PATTERN = /^[+\d\s\-()]+$/;
const EMAIL_PATTERN = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const MAX_SUPPLIER_ID = 2147483647;

const SUPPLIER_COLUMNS = `
  id,
  name,
  contact_person,
  phone,
  email,
  address,
  is_active,
  created_at,
  updated_at
`;

/**
 * Parse and validate a positive integer route parameter ID.
 * @param {string} rawId
 * @returns {number}
 */
const parseSupplierId = (rawId) => {
  const rawValue = String(rawId === undefined || rawId === null ? '' : rawId);
  if (!/^\d+$/.test(rawValue)) {
    throw new ValidationError('Supplier ID must be a valid positive integer.', [
      { field: 'id', message: 'Invalid supplier ID format.' }
    ]);
  }
  const parsed = Number(rawValue);
  if (!Number.isSafeInteger(parsed) || parsed <= 0 || parsed > MAX_SUPPLIER_ID) {
    throw new ValidationError('Supplier ID must be a valid positive integer.', [
      { field: 'id', message: 'Supplier ID must be greater than zero.' }
    ]);
  }
  return parsed;
};

/**
 * Validate supplier text/contact fields matching client & schema rules.
 * @param {object} input
 * @param {boolean} requireMandatory
 * @returns {Array<{ field: string, message: string }>}
 */
const validateSupplierFields = (input, requireMandatory) => {
  const errors = [];
  const { name, contact_person, phone, email, address, is_active } = input;

  // Name validation
  if (requireMandatory || name !== undefined) {
    if (typeof name !== 'string' || name.trim() === '') {
      errors.push({ field: 'name', message: 'Supplier name is required.' });
    } else if (name.trim().length < 2) {
      errors.push({ field: 'name', message: 'Supplier name must be at least 2 characters.' });
    } else if (name.trim().length > 100) {
      errors.push({ field: 'name', message: 'Supplier name cannot exceed 100 characters.' });
    }
  }

  // Phone validation
  if (requireMandatory || phone !== undefined) {
    if (typeof phone !== 'string' || phone.trim() === '') {
      errors.push({ field: 'phone', message: 'Phone number is required.' });
    } else {
      const trimmedPhone = phone.trim();
      const digitsCount = trimmedPhone.replace(/\D/g, '').length;
      if (trimmedPhone.length > 20) {
        errors.push({ field: 'phone', message: 'Phone number cannot exceed 20 characters.' });
      } else if (!PHONE_ALLOWED_PATTERN.test(trimmedPhone) || digitsCount < 7) {
        errors.push({ field: 'phone', message: 'Enter a valid phone number (at least 7 digits).' });
      }
    }
  }

  // Contact person validation (optional)
  if (contact_person !== undefined && contact_person !== null) {
    if (typeof contact_person !== 'string') {
      errors.push({ field: 'contact_person', message: 'Contact person must be a string.' });
    } else if (contact_person.trim().length > 100) {
      errors.push({ field: 'contact_person', message: 'Contact person cannot exceed 100 characters.' });
    }
  }

  // Email validation (optional)
  if (email !== undefined && email !== null) {
    if (typeof email !== 'string') {
      errors.push({ field: 'email', message: 'Email address must be a string.' });
    } else {
      const trimmedEmail = email.trim();
      if (trimmedEmail !== '') {
        if (trimmedEmail.length > 100) {
          errors.push({ field: 'email', message: 'Email cannot exceed 100 characters.' });
        } else if (!EMAIL_PATTERN.test(trimmedEmail)) {
          errors.push({ field: 'email', message: 'Enter a valid email address.' });
        }
      }
    }
  }

  // Address validation (optional)
  if (address !== undefined && address !== null && typeof address !== 'string') {
    errors.push({ field: 'address', message: 'Address must be a string.' });
  }

  // Active flag validation (strict boolean when provided on update)
  if (is_active !== undefined && typeof is_active !== 'boolean') {
    errors.push({ field: 'is_active', message: 'is_active must be a boolean value.' });
  }

  return errors;
};

/**
 * Trim optional string values, converting blank strings to null.
 * @param {string|null|undefined} value
 * @returns {string|null}
 */
const normalizeOptionalString = (value) => {
  if (value === undefined || value === null) return null;
  const trimmed = value.trim();
  return trimmed === '' ? null : trimmed;
};

/**
 * List and search suppliers with active-status filtering, sorting, and pagination.
 * GET /api/suppliers
 * Accessible to Admin and Pharmacist.
 */
const listSuppliers = async (req, res) => {
  const {
    search,
    is_active,
    page = 1,
    limit = 20,
    sortBy = 'name',
    sortOrder = 'asc'
  } = req.query;

  const pageNum = Math.max(1, parseInt(page, 10) || 1);
  const limitNum = Math.min(100, Math.max(1, parseInt(limit, 10) || 20));
  const offset = (pageNum - 1) * limitNum;

  // Allowed sort columns whitelist against SQL injection
  const allowedSortCols = {
    name: 'name',
    created_at: 'created_at'
  };
  const sortCol = Object.prototype.hasOwnProperty.call(allowedSortCols, sortBy)
    ? allowedSortCols[sortBy]
    : 'name';
  const sortDir = String(sortOrder).toLowerCase() === 'desc' ? 'DESC' : 'ASC';

  const conditions = [];
  const params = [];
  let paramIdx = 1;

  // Filter: search across name, phone, and contact_person
  if (typeof search === 'string' && search.trim() !== '') {
    conditions.push(
      `(name ILIKE $${paramIdx} OR phone ILIKE $${paramIdx} OR COALESCE(contact_person, '') ILIKE $${paramIdx})`
    );
    params.push(`%${search.trim()}%`);
    paramIdx++;
  }

  // Filter: is_active ('true' | 'false' | 'all', default: active only)
  if (is_active !== undefined) {
    const normalizedStatus = String(is_active).trim().toLowerCase();
    if (normalizedStatus === 'true') {
      conditions.push('is_active = TRUE');
    } else if (normalizedStatus === 'false') {
      conditions.push('is_active = FALSE');
    } else if (normalizedStatus === 'all') {
      // No active-status filter applied
    } else {
      throw new ValidationError("Invalid 'is_active' filter. Allowed values: true, false, all.", [
        { field: 'is_active', message: "Must be 'true', 'false', or 'all'." }
      ]);
    }
  } else {
    conditions.push('is_active = TRUE');
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  const countQuery = `
    SELECT COUNT(*) AS total
    FROM suppliers
    ${whereClause}
  `;
  const countResult = await db.query(countQuery, params);
  const totalRecords = parseInt(countResult.rows[0].total, 10);

  const dataQuery = `
    SELECT ${SUPPLIER_COLUMNS}
    FROM suppliers
    ${whereClause}
    ORDER BY ${sortCol} ${sortDir}, id ASC
    LIMIT $${paramIdx} OFFSET $${paramIdx + 1}
  `;
  params.push(limitNum, offset);

  const dataResult = await db.query(dataQuery, params);

  return paginatedResponse(res, dataResult.rows, {
    page: pageNum,
    limit: limitNum,
    total: totalRecords
  });
};

/**
 * Get single supplier by ID.
 * GET /api/suppliers/:id
 * Accessible to Admin and Pharmacist.
 */
const getSupplierById = async (req, res) => {
  const id = parseSupplierId(req.params.id);

  const result = await db.query(
    `SELECT ${SUPPLIER_COLUMNS} FROM suppliers WHERE id = $1`,
    [id]
  );

  if (result.rows.length === 0) {
    throw new NotFoundError(`Supplier with ID '${id}' was not found.`);
  }

  return successResponse(res, result.rows[0], {}, 200);
};

/**
 * Create a new supplier.
 * POST /api/suppliers
 * Restricted to Admin.
 */
const createSupplier = async (req, res) => {
  const { name, contact_person, phone, email, address } = req.body || {};

  const errors = validateSupplierFields(
    { name, contact_person, phone, email, address },
    true
  );
  if (errors.length > 0) {
    throw new ValidationError('Invalid supplier details provided.', errors);
  }

  const queryText = `
    INSERT INTO suppliers (
      name,
      contact_person,
      phone,
      email,
      address,
      is_active
    )
    VALUES ($1, $2, $3, $4, $5, TRUE)
    RETURNING ${SUPPLIER_COLUMNS}
  `;

  const values = [
    name.trim(),
    normalizeOptionalString(contact_person),
    phone.trim(),
    normalizeOptionalString(email),
    normalizeOptionalString(address)
  ];

  const result = await db.query(queryText, values);

  return successResponse(res, result.rows[0], {}, 201);
};

/**
 * Update supplier details (including is_active toggle used by Flutter).
 * PUT /api/suppliers/:id
 * Restricted to Admin.
 */
const updateSupplier = async (req, res) => {
  const id = parseSupplierId(req.params.id);
  const { name, contact_person, phone, email, address, is_active } = req.body || {};

  const errors = validateSupplierFields(
    { name, contact_person, phone, email, address, is_active },
    false
  );
  if (errors.length > 0) {
    throw new ValidationError('Invalid supplier details provided.', errors);
  }

  const existingRes = await db.query(
    `SELECT ${SUPPLIER_COLUMNS} FROM suppliers WHERE id = $1`,
    [id]
  );

  if (existingRes.rows.length === 0) {
    throw new NotFoundError(`Supplier with ID '${id}' was not found.`);
  }

  const existing = existingRes.rows[0];

  const queryText = `
    UPDATE suppliers
    SET
      name = $1,
      contact_person = $2,
      phone = $3,
      email = $4,
      address = $5,
      is_active = $6,
      updated_at = CURRENT_TIMESTAMP
    WHERE id = $7
    RETURNING ${SUPPLIER_COLUMNS}
  `;

  const values = [
    name !== undefined ? name.trim() : existing.name,
    contact_person !== undefined ? normalizeOptionalString(contact_person) : existing.contact_person,
    phone !== undefined ? phone.trim() : existing.phone,
    email !== undefined ? normalizeOptionalString(email) : existing.email,
    address !== undefined ? normalizeOptionalString(address) : existing.address,
    is_active !== undefined ? is_active : existing.is_active,
    id
  ];

  const result = await db.query(queryText, values);

  return successResponse(res, result.rows[0], {}, 200);
};

/**
 * Soft-deactivate a supplier (preserves batch foreign-key references).
 * PATCH /api/suppliers/:id/deactivate
 * Restricted to Admin.
 */
const deactivateSupplier = async (req, res) => {
  const id = parseSupplierId(req.params.id);

  const result = await db.query(
    `UPDATE suppliers
     SET is_active = FALSE, updated_at = CURRENT_TIMESTAMP
     WHERE id = $1
     RETURNING id, name, is_active, updated_at`,
    [id]
  );

  if (result.rows.length === 0) {
    throw new NotFoundError(`Supplier with ID '${id}' was not found.`);
  }

  return successResponse(
    res,
    {
      supplier: result.rows[0],
      message: `Supplier '${result.rows[0].name}' has been safely deactivated.`
    },
    {},
    200
  );
};

module.exports = {
  listSuppliers,
  getSupplierById,
  createSupplier,
  updateSupplier,
  deactivateSupplier
};
