const db = require('../config/db');
const { successResponse, paginatedResponse } = require('../utils/response');
const { ValidationError, NotFoundError, ConflictError } = require('../utils/errors');

const fields = "id, name, phone, TO_CHAR(date_of_birth, 'YYYY-MM-DD') AS date_of_birth, credit_limit, current_balance, is_active, created_at, updated_at";

function customerId(value) {
  if (!/^[1-9]\d*$/.test(String(value)) || Number(value) > 2147483647) {
    throw new ValidationError('Invalid customer ID.');
  }
  return Number(value);
}

function customerInput(body) {
  const name = typeof body.name === 'string' ? body.name.trim() : '';
  const phone = typeof body.phone === 'string' ? body.phone.trim() : '';
  if (!name || name.length > 100) throw new ValidationError('Name must contain 1 to 100 characters.');
  if (!/^\+?[0-9][0-9 ()-]{5,18}[0-9]$/.test(phone) || phone.length > 20) {
    throw new ValidationError('Enter a valid phone number.');
  }
  const dob = body.date_of_birth || null;
  if (dob) {
    if (typeof dob !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(dob) ||
      !Number.isFinite(Date.parse(dob)) || new Date(dob).toISOString().slice(0, 10) !== dob ||
      dob > new Date().toISOString().slice(0, 10)) {
      throw new ValidationError('Date of birth must be a valid past or current date.');
    }
  }
  const limit = body.credit_limit === undefined ? 5000 : Number(body.credit_limit);
  if (!Number.isFinite(limit) || limit < 0 || limit > 99999999.99) {
    throw new ValidationError('Credit limit must be a valid non-negative amount.');
  }
  return [name, phone, dob, limit];
}

async function writeCustomer(sql, values) {
  try {
    return await db.query(sql, values);
  } catch (error) {
    if (error.code === '23505') throw new ConflictError('A customer with this phone number already exists.');
    throw error;
  }
}

exports.listCustomers = async (req, res) => {
  const page = Number(req.query.page || 1);
  const limit = Number(req.query.limit || 20);
  if (!Number.isInteger(page) || page < 1 || !Number.isInteger(limit) || limit < 1 || limit > 100) {
    throw new ValidationError('Invalid pagination.');
  }
  const search = typeof req.query.search === 'string' ? req.query.search.trim() : '';
  const hasSearch = search.length > 0;
  const where = hasSearch
    ? 'WHERE is_active = TRUE AND (name ILIKE $1 OR phone ILIKE $1)'
    : 'WHERE is_active = TRUE';
  const values = hasSearch ? ['%' + search + '%'] : [];
  const limitParam = hasSearch ? '$2' : '$1';
  const offsetParam = hasSearch ? '$3' : '$2';
  const [count, result] = await Promise.all([
    db.query('SELECT COUNT(*) AS total FROM customers ' + where, values),
    db.query(
      'SELECT ' + fields + ' FROM customers ' + where +
      ` ORDER BY name, id LIMIT ${limitParam} OFFSET ${offsetParam}`,
      [...values, limit, (page - 1) * limit]
    )
  ]);
  return paginatedResponse(res, result.rows, { page, limit, total: Number(count.rows[0].total) });
};

exports.getCustomer = async (req, res) => {
  const result = await db.query('SELECT ' + fields + ' FROM customers WHERE id = $1', [customerId(req.params.id)]);
  if (!result.rows.length) throw new NotFoundError('Customer not found.');
  return successResponse(res, result.rows[0]);
};

exports.createCustomer = async (req, res) => {
  const values = customerInput(req.body || {});
  const result = await writeCustomer(
    'INSERT INTO customers (name, phone, date_of_birth, credit_limit) VALUES ($1,$2,$3,$4) RETURNING ' + fields, values);
  return successResponse(res, result.rows[0], {}, 201);
};

exports.updateCustomer = async (req, res) => {
  const id = customerId(req.params.id);
  const values = customerInput(req.body || {});
  const result = await writeCustomer(
    'UPDATE customers SET name=$1, phone=$2, date_of_birth=$3, credit_limit=$4, updated_at=CURRENT_TIMESTAMP WHERE id=$5 RETURNING ' + fields,
    [...values, id]);
  if (!result.rows.length) throw new NotFoundError('Customer not found.');
  return successResponse(res, result.rows[0]);
};

exports.outstandingCredit = async (req, res) => {
  const search = typeof req.query.search === 'string' ? req.query.search.trim() : '';
  const hasSearch = search.length > 0;
  const searchFilter = hasSearch ? ' AND (c.name ILIKE $1 OR c.phone ILIKE $1)' : '';
  const result = await db.query(
    `SELECT c.id, c.name, c.phone, c.current_balance,
       (SELECT MAX(p.payment_date) FROM credit_payments p WHERE p.customer_id = c.id) AS last_payment_date
     FROM customers c
     WHERE c.current_balance > 0${searchFilter}
     ORDER BY c.current_balance DESC, c.name, c.id`,
    hasSearch ? ['%' + search + '%'] : []);
  const total = result.rows.reduce((sum, row) => sum + Math.round(Number(row.current_balance) * 100), 0) / 100;
  return successResponse(res, result.rows, { total });
};

exports.recordPayment = async (req, res) => {
  const id = customerId(req.params.id);
  const { amount, payment_method, reference_note } = req.body || {};
  const amountText = String(amount ?? '');
  if (!/^\d{1,8}(\.\d{1,2})?$/.test(amountText) || Number(amountText) <= 0) {
    throw new ValidationError('Enter a positive amount with up to two decimal places.');
  }
  if (!['cash', 'card', 'bank_transfer'].includes(payment_method)) {
    throw new ValidationError('Choose cash, card or bank transfer.');
  }
  if (reference_note != null && (typeof reference_note !== 'string' || reference_note.length > 1000)) {
    throw new ValidationError('Reference note must be text up to 1000 characters.');
  }
  const client = await db.getClient();
  try {
    await client.query('BEGIN');
    const customer = await client.query(
      'SELECT id, current_balance >= $2::numeric AS sufficient FROM customers WHERE id = $1 FOR UPDATE',
      [id, amountText]);
    if (!customer.rows.length) throw new NotFoundError('Customer not found.');
    if (!customer.rows[0].sufficient) throw new ValidationError('Payment exceeds the outstanding balance.');
    const payment = await client.query(
      `INSERT INTO credit_payments (customer_id, amount, payment_method, reference_note, recorded_by)
       VALUES ($1, $2, $3, $4, $5) RETURNING *`,
      [id, amountText, payment_method, reference_note?.trim() || null, req.user.id]);
    const balance = await client.query(
      'UPDATE customers SET current_balance = current_balance - $2::numeric, updated_at = CURRENT_TIMESTAMP WHERE id = $1 RETURNING current_balance',
      [id, amountText]);
    await client.query('COMMIT');
    return successResponse(res, { payment: payment.rows[0], current_balance: balance.rows[0].current_balance }, {}, 201);
  } catch (error) {
    await client.query('ROLLBACK');
    throw error;
  } finally {
    client.release();
  }
};

exports.birthdaysToday = async (req, res) => {
  const result = await db.query(
    `SELECT id, name, phone FROM customers
     WHERE is_active = TRUE AND date_of_birth IS NOT NULL
       AND EXTRACT(MONTH FROM date_of_birth) = EXTRACT(MONTH FROM CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Colombo')
       AND EXTRACT(DAY FROM date_of_birth) = EXTRACT(DAY FROM CURRENT_TIMESTAMP AT TIME ZONE 'Asia/Colombo')
     ORDER BY name, id`);
  return successResponse(res, result.rows, { total: result.rows.length });
};
