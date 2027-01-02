const express = require('express');
const db = require('../config/db');
const config = require('../config/environment');
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');
const asyncHandler = require('../utils/asyncHandler');
const { successResponse } = require('../utils/response');
const { ValidationError } = require('../utils/errors');

const router = express.Router();
router.use(authenticate);
router.use(requireRole('admin', 'pharmacist'));

function validDate(value) {
  if (typeof value !== 'string' || !/^\d{4}-\d{2}-\d{2}$/.test(value) || value.startsWith('0000')) return false;
  const date = new Date(value + 'T00:00:00Z');
  return !Number.isNaN(date.getTime()) && date.toISOString().slice(0, 10) === value;
}

router.get('/sales', asyncHandler(async (req, res) => {
  const { from, to } = req.query;
  if (!validDate(from) || !validDate(to) || from > to) {
    throw new ValidationError('Provide valid from and to dates (YYYY-MM-DD) in ascending order.');
  }
  if ((Date.parse(to) - Date.parse(from)) / 86400000 > 366) {
    throw new ValidationError('Report date range must not exceed 367 inclusive days.');
  }
  const result = await db.query(`
    SELECT id, invoice_number, created_at, payment_type, payment_status,
           total_amount, paid_amount, credit_amount
    FROM sales
    WHERE created_at >= ($1::date::timestamp AT TIME ZONE $3)
      AND created_at < (($2::date + 1)::timestamp AT TIME ZONE $3)
    ORDER BY created_at DESC, id DESC
    LIMIT 10001
  `, [from, to, config.business.timezone]);
  if (result.rows.length > 10000) throw new ValidationError('Too many sales; choose a shorter date range.');
  const cents = (value) => Math.round(Number(value) * 100);
  const totals = result.rows.reduce((acc, row) => {
    acc.total += cents(row.total_amount);
    acc.paid += cents(row.paid_amount);
    acc.credit += cents(row.credit_amount);
    return acc;
  }, { total: 0, paid: 0, credit: 0 });
  return successResponse(res, {
    from, to, rows: result.rows,
    totals: { transactions: result.rows.length, total_amount: (totals.total / 100).toFixed(2),
      paid_amount: (totals.paid / 100).toFixed(2), credit_amount: (totals.credit / 100).toFixed(2) }
  });
}));

router.get('/stock', asyncHandler(async (req, res) => {
  const result = await db.query(`
    SELECT m.id, m.name, c.name AS category, m.reorder_level,
      COALESCE(SUM(b.current_quantity), 0)::bigint AS total_stock,
      COALESCE(SUM(b.current_quantity) FILTER (WHERE b.expiry_date >= (CURRENT_TIMESTAMP AT TIME ZONE $1)::date), 0)::bigint AS sellable_stock
    FROM medicines m JOIN categories c ON c.id = m.category_id
    LEFT JOIN batches b ON b.medicine_id = m.id AND b.is_active = TRUE
    WHERE m.is_active = TRUE
    GROUP BY m.id, m.name, c.name, m.reorder_level
    ORDER BY m.name, m.id
    LIMIT 10001
  `, [config.business.timezone]);
  if (result.rows.length > 10000) throw new ValidationError('Stock report exceeds the supported row limit.');
  let totalStockSum = 0;
  let sellableStockSum = 0;
  let lowStockCount = 0;
  const rows = new Array(result.rows.length);
  for (let i = 0; i < result.rows.length; i++) {
    const row = result.rows[i];
    const totalStock = Number(row.total_stock);
    const sellableStock = Number(row.sellable_stock);
    const lowStock = sellableStock <= row.reorder_level;
    totalStockSum += totalStock;
    sellableStockSum += sellableStock;
    if (lowStock) lowStockCount++;
    rows[i] = { ...row, total_stock: totalStock, sellable_stock: sellableStock, low_stock: lowStock };
  }
  return successResponse(res, {
    rows,
    totals: {
      medicines: rows.length,
      total_stock: totalStockSum,
      sellable_stock: sellableStockSum,
      low_stock: lowStockCount
    }
  });
}));

module.exports = router;
