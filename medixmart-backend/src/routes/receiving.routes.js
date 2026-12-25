const router = require('express').Router();
const db = require('../config/db');
const auth = require('../middleware/auth');
const roles = require('../middleware/roles');
const wrap = require('../utils/asyncHandler');
const { successResponse, paginatedResponse } = require('../utils/response');
const { ValidationError, ConflictError } = require('../utils/errors');

router.get('/suppliers', auth, roles('admin', 'pharmacist'), wrap(async (req, res) => {
  const page = Math.max(1, parseInt(req.query.page, 10) || 1);
  const limit = Math.min(100, Math.max(1, parseInt(req.query.limit, 10) || 20));
  const filter = ['true', 'false'].includes(req.query.is_active) ? req.query.is_active : null;
  const params = [filter, '%' + (req.query.search || '') + '%'];
  const where = 'WHERE ($1::boolean IS NULL OR is_active = $1) AND (name ILIKE $2 OR phone ILIKE $2)';
  const count = await db.query('SELECT count(*) FROM suppliers ' + where, params);
  const result = await db.query('SELECT * FROM suppliers ' + where +
    ' ORDER BY name, id LIMIT $3 OFFSET $4', [...params, limit, (page - 1) * limit]);
  return paginatedResponse(res, result.rows, {page, limit, total: Number(count.rows[0].count)});
}));

router.post('/suppliers', auth, roles('admin'), wrap(async (req, res) => {
  const fields = ['name', 'phone', 'contact_person', 'email', 'address'];
  const values = fields.map(key => typeof req.body?.[key] === 'string' ? req.body[key].trim() || null : null);
  if (!values[0] || !values[1] || values.some((v,i) => v && v.length > [100,20,100,100,500][i])) {
    throw new ValidationError('Check supplier name, phone and contact details.');
  }
  const result = await db.query(
    'INSERT INTO suppliers(name,phone,contact_person,email,address) VALUES ($1,$2,$3,$4,$5) RETURNING *', values);
  return successResponse(res, result.rows[0], {}, 201);
}));

function validDate(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return false;
  const date = new Date(value);
  return Number.isFinite(date.getTime()) && date.toISOString().slice(0,10) === value;
}

router.post('/batches', auth, roles('admin'), wrap(async (req, res) => {
  const {medicine_id, supplier_id, batch_number, initial_quantity, purchase_price, selling_price, received_date, expiry_date} = req.body || {};
  if (![medicine_id, supplier_id, initial_quantity].every(n => Number.isInteger(n) && n > 0 && n <= 2147483647)
      || typeof batch_number !== 'string' || !batch_number.trim() || batch_number.trim().length > 50
      || ![purchase_price, selling_price].every(price => ['number','string'].includes(typeof price) && /^\d{1,8}(\.\d{1,2})?$/.test(String(price)))
      || !validDate(received_date) || !validDate(expiry_date)) {
    throw new ValidationError('Check batch number, quantity, cost and dates.');
  }
  // Derive both stock quantities on the server.
  try {
    const result = await db.query(`
      INSERT INTO batches (medicine_id,supplier_id,batch_number,initial_quantity,current_quantity,
                           purchase_price,selling_price,received_date,expiry_date)
      SELECT m.id,s.id,$3,$4,$4,$5,$8,$6::date,$7::date
      FROM medicines m CROSS JOIN suppliers s
      WHERE m.id=$1 AND s.id=$2 AND m.is_active AND s.is_active
        AND $6::date <= (now() AT TIME ZONE 'Asia/Colombo')::date
        AND $7::date > (now() AT TIME ZONE 'Asia/Colombo')::date
      RETURNING *`, [medicine_id,supplier_id,batch_number.trim(),initial_quantity,purchase_price,received_date,expiry_date,selling_price]);
    if (!result.rowCount) throw new ValidationError('Choose an active medicine and supplier, a received date up to today and a future expiry.');
    return successResponse(res, result.rows[0], {}, 201);
  } catch (err) {
    if (err.code === '23505') throw new ConflictError('This medicine already has that batch number. Check existing stock before retrying.');
    throw err;
  }
}));

module.exports = router;
