/**
 * Medicines Controller.
 * Manages medicine catalogue search, retrieval, creation, updates, and soft-deactivation.
 */
const db = require('../config/db');
const listPagination = require('../utils/inventoryPagination');
const getBusinessDate = require('../utils/businessDate');
const { successResponse, paginatedResponse } = require('../utils/response');
const { ValidationError, NotFoundError } = require('../utils/errors');

const MAX_INT = 2147483647;
const MAX_PRICE = 99999999.99;
const MEDICINE_TEXT_LIMITS = {
  name: 150,
  generic_name: 150,
  brand: 100,
  dosage_form: 50,
  strength: 50
};

const parsePositiveId = (value, field) => {
  if (typeof value !== 'number' && typeof value !== 'string') {
    throw new ValidationError(`${field} must be a valid positive integer.`, [
      { field, message: 'Invalid positive integer.' }
    ]);
  }
  const text = String(value === undefined || value === null ? '' : value).trim();
  if (!/^\d+$/.test(text)) {
    throw new ValidationError(`${field} must be a valid positive integer.`, [
      { field, message: 'Invalid positive integer.' }
    ]);
  }
  const parsed = Number(text);
  if (!Number.isSafeInteger(parsed) || parsed <= 0 || parsed > MAX_INT) {
    throw new ValidationError(`${field} must be a valid positive integer.`, [
      { field, message: `Must be between 1 and ${MAX_INT}.` }
    ]);
  }
  return parsed;
};

const parseNonNegativeNumber = (value, field) => {
  if (typeof value !== 'number' && typeof value !== 'string') {
    throw new ValidationError(`${field} must be a non-negative number.`, [
      { field, message: 'Enter a valid non-negative number.' }
    ]);
  }
  const text = typeof value === 'string' ? value.trim() : String(value);
  if (!/^(?:\d+(?:\.\d*)?|\.\d+)$/.test(text)) {
    throw new ValidationError(`${field} must be a non-negative number.`, [
      { field, message: 'Enter a valid non-negative number.' }
    ]);
  }
  const parsed = Number(text);
  if (!Number.isFinite(parsed) || parsed > MAX_PRICE) {
    throw new ValidationError(`${field} must be a non-negative number within the supported range.`, [
      { field, message: `Must be between 0 and ${MAX_PRICE}.` }
    ]);
  }
  return parsed;
};

const parseNonNegativeInteger = (value, field) => {
  if (typeof value !== 'number' && typeof value !== 'string') {
    throw new ValidationError(`${field} must be a non-negative integer.`, [
      { field, message: 'Enter a valid non-negative integer.' }
    ]);
  }
  const text = String(value === undefined || value === null ? '' : value).trim();
  if (!/^\d+$/.test(text)) {
    throw new ValidationError(`${field} must be a non-negative integer.`, [
      { field, message: 'Enter a valid non-negative integer.' }
    ]);
  }
  const parsed = Number(text);
  if (!Number.isSafeInteger(parsed) || parsed > MAX_INT) {
    throw new ValidationError(`${field} must be a non-negative integer within the supported range.`, [
      { field, message: `Must be between 0 and ${MAX_INT}.` }
    ]);
  }
  return parsed;
};

const validateMedicineText = (value, field, { required = false, nullable = true } = {}) => {
  if (value === undefined) {
    if (required) throw new ValidationError(`${field} is required.`);
    return undefined;
  }
  if (value === null && nullable && !required) return null;
  if (typeof value !== 'string') {
    throw new ValidationError(`${field} must be a string.`);
  }
  const trimmed = value.trim();
  if (required && trimmed === '') throw new ValidationError(`${field} is required.`);
  if (trimmed.length > MEDICINE_TEXT_LIMITS[field]) {
    throw new ValidationError(`${field} cannot exceed ${MEDICINE_TEXT_LIMITS[field]} characters.`);
  }
  return trimmed || (nullable ? null : trimmed);
};

const parseBoolean = (value, field) => {
  if (value === true || value === 'true') return true;
  if (value === false || value === 'false') return false;
  throw new ValidationError(`${field} must be a boolean value.`, [
    { field, message: "Must be true or false." }
  ]);
};

const MEDICINE_STOCK_SELECT = `
      COALESCE(bs.available_stock, 0)::int AS available_stock,
      fefo.earliest_batch_number,
      TO_CHAR(fefo.earliest_expiry_date, 'YYYY-MM-DD') AS earliest_expiry_date,
      COALESCE(bs.is_expired_hold, FALSE) AS is_expired_hold
`;

const MEDICINE_STOCK_JOINS = (businessDateParam) => `
    LEFT JOIN LATERAL (
      SELECT
        COALESCE(SUM(b.current_quantity) FILTER (WHERE b.expiry_date >= $${businessDateParam}), 0)::int AS available_stock,
        (
          COALESCE(BOOL_OR(b.expiry_date < $${businessDateParam}), FALSE)
          AND COALESCE(SUM(b.current_quantity) FILTER (WHERE b.expiry_date >= $${businessDateParam}), 0) = 0
        ) AS is_expired_hold
      FROM batches b
      WHERE b.medicine_id = m.id
        AND b.is_active = TRUE
        AND b.current_quantity > 0
    ) bs ON TRUE
    LEFT JOIN LATERAL (
      SELECT
        b.batch_number AS earliest_batch_number,
        b.expiry_date AS earliest_expiry_date
      FROM batches b
      WHERE b.medicine_id = m.id
        AND b.is_active = TRUE
        AND b.current_quantity > 0
        AND b.expiry_date >= $${businessDateParam}
      ORDER BY b.expiry_date ASC, b.id ASC
      LIMIT 1
    ) fefo ON TRUE
`;

/**
 * List and search medicines with category filtering and pagination.
 * GET /api/medicines
 * Accessible to Admin and Pharmacist.
 */
const listMedicines = async (req, res) => {
  const {
    search,
    category_id,
    is_active,
    sortBy = 'name',
    sortOrder = 'asc'
  } = req.query;

  const { pageNum, limitNum, offset } = listPagination(req.query);
  const businessDate = getBusinessDate();
  const categoryId = category_id !== undefined && category_id !== ''
    ? parsePositiveId(category_id, 'category_id')
    : undefined;
  const activeFilter = is_active === undefined || is_active.trim().toLowerCase() === 'all'
    ? undefined
    : parseBoolean(is_active.trim().toLowerCase(), 'is_active');

  // Allowed sort columns whitelist against SQL injection
  const allowedSortCols = {
    name: 'm.name',
    selling_price: 'm.selling_price',
    reorder_level: 'm.reorder_level',
    created_at: 'm.created_at',
    id: 'm.id'
  };
  const sortCol = Object.prototype.hasOwnProperty.call(allowedSortCols, sortBy)
    ? allowedSortCols[sortBy]
    : 'm.name';
  const sortDir = sortOrder.toLowerCase() === 'desc' ? 'DESC' : 'ASC';

  const conditions = [];
  const params = [];
  let paramIdx = 1;

  // Filter: search text
  if (search && search.trim() !== '') {
    conditions.push(`(m.name ILIKE $${paramIdx} OR m.generic_name ILIKE $${paramIdx} OR m.brand ILIKE $${paramIdx})`);
    params.push(`%${search.trim()}%`);
    paramIdx++;
  }

  // Filter: category
  if (categoryId !== undefined) {
    conditions.push(`m.category_id = $${paramIdx}`);
    params.push(categoryId);
    paramIdx++;
  }

  // Filter: is_active (default to active medicines only unless specified)
  if (is_active !== undefined) {
    if (activeFilter === true) {
      conditions.push(`m.is_active = TRUE`);
    } else if (activeFilter === false) {
      conditions.push(`m.is_active = FALSE`);
    }
  } else {
    // Default view: only show active medicines
    conditions.push(`m.is_active = TRUE`);
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  // Count total matching records
  const countQuery = `
    SELECT COUNT(*) AS total
    FROM medicines m
    ${whereClause}
  `;
  const countResult = await db.query(countQuery, params);
  const totalRecords = parseInt(countResult.rows[0].total, 10);

  // Fetch paginated records with category join
  const dataQuery = `
    SELECT
      m.id,
      m.category_id,
      c.name AS category_name,
      m.name,
      m.generic_name,
      m.brand,
      m.dosage_form,
      m.strength,
      m.selling_price,
      m.cost_price,
      m.reorder_level,
      m.is_active,
      m.created_at,
      m.updated_at,
      ${MEDICINE_STOCK_SELECT}
    FROM (
      SELECT m.* FROM medicines m
      ${whereClause}
      ORDER BY ${sortCol} ${sortDir}, m.id
      LIMIT $${paramIdx + 1} OFFSET $${paramIdx + 2}
    ) m
    LEFT JOIN categories c ON m.category_id = c.id
    ${MEDICINE_STOCK_JOINS(paramIdx)}
    ORDER BY ${sortCol} ${sortDir}, m.id
  `;

  const dataResult = await db.query(dataQuery, [...params, businessDate, limitNum, offset]);

  return paginatedResponse(res, dataResult.rows, {
    page: pageNum,
    limit: limitNum,
    total: totalRecords
  });
};

/**
 * Get single medicine by ID.
 * GET /api/medicines/:id
 * Accessible to Admin and Pharmacist.
 */
const getMedicineById = async (req, res) => {
  const { id } = req.params;
  const parsedId = parsePositiveId(id, 'id');
  const businessDate = getBusinessDate();

  const queryText = `
    SELECT 
      m.id,
      m.category_id,
      c.name AS category_name,
      m.name,
      m.generic_name,
      m.brand,
      m.dosage_form,
      m.strength,
      m.selling_price,
      m.cost_price,
      m.reorder_level,
      m.is_active,
      m.created_at,
      m.updated_at,
      ${MEDICINE_STOCK_SELECT}
    FROM medicines m
    LEFT JOIN categories c ON m.category_id = c.id
    ${MEDICINE_STOCK_JOINS(1)}
    WHERE m.id = $2
  `;

  const result = await db.query(queryText, [businessDate, parsedId]);

  if (result.rows.length === 0) {
    throw new NotFoundError(`Medicine with ID '${id}' was not found.`);
  }

  return successResponse(res, result.rows[0], {}, 200);
};

/**
 * Create a new medicine.
 * POST /api/medicines
 * Restricted to Admin.
 */
const createMedicine = async (req, res) => {
  const {
    category_id,
    name,
    generic_name,
    brand,
    dosage_form = 'Tablet',
    strength,
    selling_price,
    cost_price = 0.00,
    reorder_level = 10
  } = req.body || {};

  const parsedCategoryId = parsePositiveId(category_id, 'category_id');
  const cleanName = validateMedicineText(name, 'name', { required: true, nullable: false });
  const cleanGenericName = validateMedicineText(generic_name, 'generic_name');
  const cleanBrand = validateMedicineText(brand, 'brand');
  const cleanDosageForm = dosage_form === null || (typeof dosage_form === 'string' && !dosage_form.trim())
    ? 'Tablet'
    : validateMedicineText(dosage_form, 'dosage_form', { nullable: false });
  const cleanStrength = validateMedicineText(strength, 'strength');
  const parsedSellingPrice = parseNonNegativeNumber(selling_price, 'selling_price');
  const parsedCostPrice = parseNonNegativeNumber(cost_price, 'cost_price');
  const parsedReorderLevel = parseNonNegativeInteger(reorder_level, 'reorder_level');

  // Verify category exists
  const catCheck = await db.query('SELECT id FROM categories WHERE id = $1', [parsedCategoryId]);
  if (catCheck.rows.length === 0) {
    throw new ValidationError(`Category with ID '${parsedCategoryId}' does not exist.`, [
      { field: 'category_id', message: 'Category not found.' }
    ]);
  }

  const queryText = `
    INSERT INTO medicines (
      category_id, name, generic_name, brand, dosage_form, strength,
      selling_price, cost_price, reorder_level, is_active
    )
    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, TRUE)
    RETURNING *
  `;

  const values = [
    parsedCategoryId,
    cleanName,
    cleanGenericName === undefined ? null : cleanGenericName,
    cleanBrand === undefined ? null : cleanBrand,
    cleanDosageForm,
    cleanStrength === undefined ? null : cleanStrength,
    parsedSellingPrice,
    parsedCostPrice,
    parsedReorderLevel
  ];

  const result = await db.query(queryText, values);

  return successResponse(res, result.rows[0], {}, 201);
};

/**
 * Update medicine details.
 * PUT /api/medicines/:id
 * Restricted to Admin.
 */
const updateMedicine = async (req, res) => {
  const { id } = req.params;
  const parsedId = parsePositiveId(id, 'id');
  const body = req.body || {};
  const {
    category_id,
    name,
    generic_name,
    brand,
    dosage_form,
    strength,
    selling_price,
    cost_price,
    reorder_level,
    is_active
  } = body;

  const parsedCategoryId = category_id !== undefined ? parsePositiveId(category_id, 'category_id') : undefined;
  const cleanName = name !== undefined ? validateMedicineText(name, 'name', { required: true, nullable: false }) : undefined;
  const cleanGenericName = generic_name !== undefined ? validateMedicineText(generic_name, 'generic_name') : undefined;
  const cleanBrand = brand !== undefined ? validateMedicineText(brand, 'brand') : undefined;
  const cleanDosageForm = dosage_form !== undefined && dosage_form !== null && (typeof dosage_form !== 'string' || dosage_form.trim())
    ? validateMedicineText(dosage_form, 'dosage_form', { nullable: false })
    : undefined;
  const cleanStrength = strength !== undefined ? validateMedicineText(strength, 'strength') : undefined;
  const parsedSellingPrice = selling_price !== undefined ? parseNonNegativeNumber(selling_price, 'selling_price') : undefined;
  const parsedCostPrice = cost_price !== undefined ? parseNonNegativeNumber(cost_price, 'cost_price') : undefined;
  const parsedReorderLevel = reorder_level !== undefined ? parseNonNegativeInteger(reorder_level, 'reorder_level') : undefined;
  const parsedIsActive = is_active !== undefined ? parseBoolean(is_active, 'is_active') : undefined;

  // Check medicine exists
  const checkRes = await db.query('SELECT * FROM medicines WHERE id = $1', [parsedId]);
  if (checkRes.rows.length === 0) {
    throw new NotFoundError(`Medicine with ID '${id}' was not found.`);
  }

  const existing = checkRes.rows[0];

  // If category_id changed, verify it exists
  const newCatId = parsedCategoryId !== undefined ? parsedCategoryId : existing.category_id;
  if (category_id !== undefined && newCatId !== existing.category_id) {
    const catCheck = await db.query('SELECT id FROM categories WHERE id = $1', [newCatId]);
    if (catCheck.rows.length === 0) {
      throw new ValidationError(`Category with ID '${newCatId}' does not exist.`);
    }
  }

  const queryText = `
    UPDATE medicines
    SET
      category_id = $1,
      name = $2,
      generic_name = $3,
      brand = $4,
      dosage_form = $5,
      strength = $6,
      selling_price = $7,
      cost_price = $8,
      reorder_level = $9,
      is_active = $10,
      updated_at = CURRENT_TIMESTAMP
    WHERE id = $11
    RETURNING *
  `;

  const values = [
    newCatId,
    cleanName !== undefined ? cleanName : existing.name,
    cleanGenericName !== undefined ? cleanGenericName : existing.generic_name,
    cleanBrand !== undefined ? cleanBrand : existing.brand,
    cleanDosageForm !== undefined ? cleanDosageForm : existing.dosage_form,
    cleanStrength !== undefined ? cleanStrength : existing.strength,
    parsedSellingPrice !== undefined ? parsedSellingPrice : existing.selling_price,
    parsedCostPrice !== undefined ? parsedCostPrice : existing.cost_price,
    parsedReorderLevel !== undefined ? parsedReorderLevel : existing.reorder_level,
    parsedIsActive !== undefined ? parsedIsActive : existing.is_active,
    parsedId
  ];

  const result = await db.query(queryText, values);

  return successResponse(res, result.rows[0], {}, 200);
};

/**
 * Soft-deactivate a medicine (prevents deletion, preserves sales history).
 * PATCH /api/medicines/:id/deactivate
 * Restricted to Admin.
 */
const deactivateMedicine = async (req, res) => {
  const { id } = req.params;
  const parsedId = parsePositiveId(id, 'id');

  const result = await db.query(
    `UPDATE medicines
     SET is_active = FALSE, updated_at = CURRENT_TIMESTAMP
     WHERE id = $1
     RETURNING id, name, is_active, updated_at`,
    [parsedId]
  );

  if (result.rows.length === 0) {
    throw new NotFoundError(`Medicine with ID '${id}' was not found.`);
  }

  return successResponse(
    res,
    {
      medicine: result.rows[0],
      message: `Medicine '${result.rows[0].name}' has been safely deactivated.`
    },
    {},
    200
  );
};

module.exports = {
  listMedicines,
  getMedicineById,
  createMedicine,
  updateMedicine,
  deactivateMedicine
};

