/**
 * Sales & Checkout Service.
 * Implements atomic transactional sales, pessimistic row locking with FOR UPDATE,
 * Expiry-First (FEFO) batch allocation, customer credit enforcement, and guaranteed rollback.
 * Architectural Lead: Member 1
 */
const db = require('../config/db');
const { ValidationError, NotFoundError } = require('../utils/errors');

/**
 * Execute an atomic POS checkout transaction.
 * @param {object} saleData
 * @param {number} userId - Cashier/User ID
 * @returns {Promise<{ sale: object, items: Array }>}
 */
const createSale = async (saleData, userId) => {
  const {
    customer_id,
    payment_type = 'cash',
    paid_amount = 0,
    discount_amount = 0,
    items
  } = saleData;

  // 1. Basic validation
  if (!Array.isArray(items) || items.length === 0) {
    throw new ValidationError('Sale must contain at least one line item.', [
      { field: 'items', message: 'Items array cannot be empty.' }
    ]);
  }

  const validPaymentTypes = ['cash', 'card', 'credit', 'split'];
  if (!validPaymentTypes.includes(payment_type)) {
    throw new ValidationError(`Invalid payment type. Must be one of: ${validPaymentTypes.join(', ')}.`, [
      { field: 'payment_type', message: 'Unsupported payment type.' }
    ]);
  }

  const isCreditSale = payment_type === 'credit' || payment_type === 'split';
  if (isCreditSale && !customer_id) {
    throw new ValidationError('Customer ID is required for credit transactions.', [
      { field: 'customer_id', message: 'A registered customer must be assigned for credit or split sales.' }
    ]);
  }

  // Sort items by medicine_id to prevent deadlocks across concurrent transactions,
  // and validate item structure upfront before acquiring a DB pool connection or locks.
  const sortedItems = [...items].sort((a, b) => a.medicine_id - b.medicine_id);
  const normalizedItems = [];
  const autoMedicineIdSet = new Set();
  const explicitBatchIdSet = new Set();

  for (const item of sortedItems) {
    const { medicine_id, quantity, batch_id, unit_price } = item;

    if (!medicine_id || isNaN(medicine_id)) {
      throw new ValidationError('Invalid medicine ID.', [{ field: 'medicine_id', message: 'Medicine ID is required.' }]);
    }

    const requestedQty = parseInt(quantity, 10);
    if (isNaN(requestedQty) || requestedQty <= 0) {
      throw new ValidationError(`Invalid quantity for medicine ID ${medicine_id}.`, [
        { field: 'quantity', message: 'Quantity must be a positive integer.' }
      ]);
    }

    const medId = parseInt(medicine_id, 10);
    const parsedBatchId = batch_id ? parseInt(batch_id, 10) : null;
    if (parsedBatchId !== null) {
      explicitBatchIdSet.add(parsedBatchId);
    } else {
      autoMedicineIdSet.add(medId);
    }

    normalizedItems.push({
      medicine_id: medId,
      quantity: requestedQty,
      batch_id: parsedBatchId,
      unit_price
    });
  }

  // Acquire dedicated client from connection pool for atomic transaction
  const client = await db.getClient();

  try {
    await client.query('BEGIN');

    // 2. Lock customer row if customer is assigned or credit is involved
    let customer = null;

    if (customer_id || isCreditSale) {
      const custRes = await client.query(
        `SELECT id, name, credit_limit, current_balance, is_active
         FROM customers
         WHERE id = $1
         FOR UPDATE`,
        [customer_id]
      );

      if (custRes.rows.length === 0) {
        throw new NotFoundError(`Customer with ID ${customer_id} was not found.`);
      }

      customer = custRes.rows[0];

      if (!customer.is_active) {
        throw new ValidationError(`Customer account '${customer.name}' is inactive.`, [
          { field: 'customer_id', message: 'Customer account has been deactivated.' }
        ]);
      }
    }

    // 3. Batch-fetch and lock all candidate batches in deterministic (medicine_id, expiry_date, id) order
    const autoMedicineIds = Array.from(autoMedicineIdSet).sort((a, b) => a - b);
    const explicitBatchIds = Array.from(explicitBatchIdSet).sort((a, b) => a - b);

    let lockedBatchesRes;
    if (explicitBatchIds.length === 0) {
      // Standard FEFO checkout path: hits partial FEFO index directly
      lockedBatchesRes = await client.query(
        `SELECT b.id, b.medicine_id, b.batch_number, b.current_quantity, b.selling_price, b.expiry_date, b.is_active,
                TRUE AS is_fefo_eligible, m.name AS medicine_name
         FROM batches b
         JOIN medicines m ON b.medicine_id = m.id
         WHERE b.medicine_id = ANY($1::int[])
           AND b.current_quantity > 0
           AND b.is_active = TRUE
           AND b.expiry_date >= CURRENT_DATE
         ORDER BY b.medicine_id ASC, b.expiry_date ASC, b.id ASC
         FOR UPDATE`,
        [autoMedicineIds]
      );
    } else if (autoMedicineIds.length === 0) {
      // Explicit-batch-only checkout path: hits primary key directly
      lockedBatchesRes = await client.query(
        `SELECT b.id, b.medicine_id, b.batch_number, b.current_quantity, b.selling_price, b.expiry_date, b.is_active,
                (b.current_quantity > 0 AND b.is_active = TRUE AND b.expiry_date >= CURRENT_DATE) AS is_fefo_eligible,
                m.name AS medicine_name
         FROM batches b
         JOIN medicines m ON b.medicine_id = m.id
         WHERE b.id = ANY($1::int[])
         ORDER BY b.medicine_id ASC, b.expiry_date ASC, b.id ASC
         FOR UPDATE`,
        [explicitBatchIds]
      );
    } else {
      // Mixed explicit + auto-FEFO checkout path in a single deterministic lock query
      lockedBatchesRes = await client.query(
        `SELECT b.id, b.medicine_id, b.batch_number, b.current_quantity, b.selling_price, b.expiry_date, b.is_active,
                (b.current_quantity > 0 AND b.is_active = TRUE AND b.expiry_date >= CURRENT_DATE) AS is_fefo_eligible,
                m.name AS medicine_name
         FROM batches b
         JOIN medicines m ON b.medicine_id = m.id
         WHERE b.id = ANY($2::int[])
            OR (b.medicine_id = ANY($1::int[])
                AND b.current_quantity > 0
                AND b.is_active = TRUE
                AND b.expiry_date >= CURRENT_DATE)
         ORDER BY b.medicine_id ASC, b.expiry_date ASC, b.id ASC
         FOR UPDATE`,
        [autoMedicineIds, explicitBatchIds]
      );
    }

    const batchById = new Map();
    const fefoBatchesByMedId = new Map();
    for (const row of lockedBatchesRes.rows) {
      const state = {
        ...row,
        remainingQty: Number(row.current_quantity)
      };
      batchById.set(row.id, state);
      if (row.is_fefo_eligible) {
        let list = fefoBatchesByMedId.get(row.medicine_id);
        if (!list) {
          list = [];
          fefoBatchesByMedId.set(row.medicine_id, list);
        }
        list.push(state);
      }
    }

    // 4. Allocate stock in memory against locked rows (zero DB writes until all validations pass)
    const allocatedLines = [];
    const deductionsByBatchId = new Map();
    const today = explicitBatchIds.length > 0 ? new Date().toISOString().split('T')[0] : null;

    const recordDeduction = (batchState, deductQty, medicineId, unitPrice) => {
      batchState.remainingQty -= deductQty;
      deductionsByBatchId.set(
        batchState.id,
        (deductionsByBatchId.get(batchState.id) || 0) + deductQty
      );
      const price = unitPrice !== undefined ? parseFloat(unitPrice) : parseFloat(batchState.selling_price);
      allocatedLines.push({
        medicine_id: medicineId,
        batch_id: batchState.id,
        quantity: deductQty,
        unit_price: price,
        subtotal: parseFloat((deductQty * price).toFixed(2))
      });
    };

    for (const item of normalizedItems) {
      const { medicine_id, quantity: requestedQty, batch_id, unit_price } = item;

      // Case A: Specific batch ID specified
      if (batch_id !== null) {
        const batch = batchById.get(batch_id);
        if (!batch || Number(batch.medicine_id) !== medicine_id) {
          throw new NotFoundError(`Batch ID ${batch_id} for medicine ID ${medicine_id} not found.`);
        }

        if (!batch.is_active) {
          throw new ValidationError(`Batch ${batch.batch_number} is inactive.`, [
            { field: 'batch_id', message: 'Specified batch has been deactivated.' }
          ]);
        }

        // Expiry check: Never allocate expired batches
        const batchExpiry = new Date(batch.expiry_date).toISOString().split('T')[0];
        if (batchExpiry < today) {
          throw new ValidationError(`Batch ${batch.batch_number} expired on ${batchExpiry} and cannot be dispensed.`, [
            { field: 'batch_id', message: 'Cannot allocate an expired batch.' }
          ]);
        }

        if (batch.remainingQty < requestedQty) {
          throw new ValidationError(
            `Insufficient stock in batch ${batch.batch_number} for '${batch.medicine_name}'. Available: ${batch.remainingQty}, Requested: ${requestedQty}.`,
            [{ field: 'quantity', message: 'Requested quantity exceeds available batch stock.' }]
          );
        }

        recordDeduction(batch, requestedQty, medicine_id, unit_price);
      } else {
        // Case B: Auto-allocation using Expiry-First (FEFO: already ordered by expiry_date ASC, id ASC)
        const availableBatches = fefoBatchesByMedId.get(medicine_id) || [];
        let totalAvailable = 0;
        for (const b of availableBatches) {
          totalAvailable += b.remainingQty;
        }

        if (totalAvailable < requestedQty) {
          const medName = availableBatches[0] ? availableBatches[0].medicine_name : `ID ${medicine_id}`;
          throw new ValidationError(
            `Insufficient stock for '${medName}'. Available: ${totalAvailable}, Requested: ${requestedQty}.`,
            [{ field: 'quantity', message: `Insufficient total stock available (${totalAvailable} available).` }]
          );
        }

        // Deduct sequentially from earliest expiring batches first
        let remainingToDeduct = requestedQty;
        for (const batch of availableBatches) {
          if (remainingToDeduct <= 0) break;
          if (batch.remainingQty <= 0) continue;

          const deductQty = Math.min(remainingToDeduct, batch.remainingQty);
          recordDeduction(batch, deductQty, medicine_id, unit_price);
          remainingToDeduct -= deductQty;
        }
      }
    }

    // 5. Calculate financial totals
    const subtotal = parseFloat(allocatedLines.reduce((acc, l) => acc + l.subtotal, 0).toFixed(2));
    const discount = parseFloat((parseFloat(discount_amount) || 0).toFixed(2));
    const totalAmount = parseFloat(Math.max(0, subtotal - discount).toFixed(2));

    let finalPaid = 0.00;
    let finalCredit = 0.00;
    let paymentStatus = 'paid';

    if (payment_type === 'cash' || payment_type === 'card') {
      finalPaid = totalAmount;
      finalCredit = 0.00;
      paymentStatus = 'paid';
    } else if (payment_type === 'credit') {
      finalPaid = 0.00;
      finalCredit = totalAmount;
      paymentStatus = 'unpaid';
    } else if (payment_type === 'split') {
      finalPaid = parseFloat(Math.min(totalAmount, Math.max(0, parseFloat(paid_amount) || 0)).toFixed(2));
      finalCredit = parseFloat((totalAmount - finalPaid).toFixed(2));
      paymentStatus = finalCredit === 0 ? 'paid' : (finalPaid > 0 ? 'partial' : 'unpaid');
    }

    // 6. Validate customer credit limit BEFORE executing any DB writes
    if (finalCredit > 0) {
      const currentBalance = parseFloat(customer.current_balance);
      const creditLimit = parseFloat(customer.credit_limit);
      const newBalance = parseFloat((currentBalance + finalCredit).toFixed(2));

      if (newBalance > creditLimit) {
        throw new ValidationError(
          `Credit limit exceeded for customer '${customer.name}'. Limit: Rs. ${creditLimit.toFixed(2)}, Current Debt: Rs. ${currentBalance.toFixed(2)}, Proposed Debt: Rs. ${newBalance.toFixed(2)}.`,
          [{ field: 'credit_limit', message: 'Transaction would exceed customer credit limit.' }]
        );
      }
    }

    // 7. Apply all batch stock deductions in a single batched UPDATE statement
    const sortedDeductions = Array.from(deductionsByBatchId.entries()).sort((a, b) => a[0] - b[0]);
    const batchIdsToUpdate = sortedDeductions.map(([id]) => id);
    const batchQtyDeductions = sortedDeductions.map(([, qty]) => qty);

    await client.query(
      `UPDATE batches AS b
       SET current_quantity = b.current_quantity - d.deduct_qty,
           updated_at = CURRENT_TIMESTAMP
       FROM UNNEST($1::int[], $2::int[]) AS d(batch_id, deduct_qty)
       WHERE b.id = d.batch_id`,
      [batchIdsToUpdate, batchQtyDeductions]
    );

    // 8. Update customer debt balance inside this transaction if credit is used
    if (finalCredit > 0) {
      await client.query(
        `UPDATE customers
         SET current_balance = current_balance + $1,
             updated_at = CURRENT_TIMESTAMP
         WHERE id = $2`,
        [finalCredit, customer.id]
      );
    }

    // 9. Generate Invoice Number (e.g. INV-YYYYMMDD-XXXX)
    const datePrefix = new Date().toISOString().slice(0, 10).replace(/-/g, '');
    const randomSuffix = Math.floor(1000 + Math.random() * 9000);
    const invoiceNumber = `INV-${datePrefix}-${randomSuffix}`;

    // 10. Insert Sale Header
    const saleInsertQuery = `
      INSERT INTO sales (
        invoice_number,
        user_id,
        customer_id,
        subtotal,
        discount_amount,
        total_amount,
        payment_type,
        paid_amount,
        credit_amount,
        payment_status
      )
      VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10)
      RETURNING id, invoice_number, user_id, customer_id, subtotal, discount_amount, total_amount, payment_type, paid_amount, credit_amount, payment_status, created_at
    `;

    const saleRes = await client.query(saleInsertQuery, [
      invoiceNumber,
      userId,
      customer ? customer.id : null,
      subtotal,
      discount,
      totalAmount,
      payment_type,
      finalPaid,
      finalCredit,
      paymentStatus
    ]);

    const createdSale = saleRes.rows[0];

    // 11. Batch-insert all line items in a single round-trip preserving exact allocation order
    const lineMedicineIds = [];
    const lineBatchIds = [];
    const lineQuantities = [];
    const lineUnitPrices = [];
    const lineSubtotals = [];
    for (const line of allocatedLines) {
      lineMedicineIds.push(line.medicine_id);
      lineBatchIds.push(line.batch_id);
      lineQuantities.push(line.quantity);
      lineUnitPrices.push(line.unit_price);
      lineSubtotals.push(line.subtotal);
    }

    const itemInsertRes = await client.query(
      `INSERT INTO sale_items (sale_id, medicine_id, batch_id, quantity, unit_price, subtotal)
       SELECT $1, u.medicine_id, u.batch_id, u.quantity, u.unit_price, u.subtotal
       FROM UNNEST($2::int[], $3::int[], $4::int[], $5::numeric[], $6::numeric[])
         WITH ORDINALITY AS u(medicine_id, batch_id, quantity, unit_price, subtotal, ord)
       ORDER BY u.ord
       RETURNING id, sale_id, medicine_id, batch_id, quantity, unit_price, subtotal`,
      [
        createdSale.id,
        lineMedicineIds,
        lineBatchIds,
        lineQuantities,
        lineUnitPrices,
        lineSubtotals
      ]
    );

    const createdItems = itemInsertRes.rows;

    // 12. Commit atomic transaction
    await client.query('COMMIT');

    return {
      sale: createdSale,
      items: createdItems
    };
  } catch (err) {
    // Guaranteed rollback on any error
    await client.query('ROLLBACK');
    throw err;
  } finally {
    client.release();
  }
};

/**
 * Retrieve sale by ID with items, customer, and cashier details.
 * @param {number} saleId
 */
const getSaleById = async (saleId) => {
  const saleQuery = `
    SELECT 
      s.id,
      s.invoice_number,
      s.user_id,
      u.username AS cashier_name,
      s.customer_id,
      c.name AS customer_name,
      s.subtotal,
      s.discount_amount,
      s.total_amount,
      s.payment_type,
      s.paid_amount,
      s.credit_amount,
      s.payment_status,
      s.created_at
    FROM sales s
    JOIN users u ON s.user_id = u.id
    LEFT JOIN customers c ON s.customer_id = c.id
    WHERE s.id = $1
  `;

  const itemsQuery = `
    SELECT 
      si.id,
      si.medicine_id,
      m.name AS medicine_name,
      m.strength,
      si.batch_id,
      b.batch_number,
      b.expiry_date,
      si.quantity,
      si.unit_price,
      si.subtotal
    FROM sale_items si
    JOIN medicines m ON si.medicine_id = m.id
    JOIN batches b ON si.batch_id = b.id
    WHERE si.sale_id = $1
    ORDER BY si.id ASC
  `;

  const [saleRes, itemsRes] = await Promise.all([
    db.query(saleQuery, [saleId]),
    db.query(itemsQuery, [saleId])
  ]);

  if (saleRes.rows.length === 0) {
    throw new NotFoundError(`Sale with ID ${saleId} was not found.`);
  }

  return {
    sale: saleRes.rows[0],
    items: itemsRes.rows
  };
};

/**
 * List sales with pagination and optional filters.
 */
const listSales = async (filters = {}) => {
  const {
    page = 1,
    limit = 20,
    customer_id,
    payment_type,
    payment_status,
    date_from,
    date_to
  } = filters;

  const pageNum = Math.max(1, parseInt(page, 10) || 1);
  const limitNum = Math.min(100, Math.max(1, parseInt(limit, 10) || 20));
  const offset = (pageNum - 1) * limitNum;

  const conditions = [];
  const params = [];
  let paramIdx = 1;

  if (customer_id) {
    conditions.push(`s.customer_id = $${paramIdx}`);
    params.push(customer_id);
    paramIdx++;
  }

  if (payment_type) {
    conditions.push(`s.payment_type = $${paramIdx}`);
    params.push(payment_type);
    paramIdx++;
  }

  if (payment_status) {
    conditions.push(`s.payment_status = $${paramIdx}`);
    params.push(payment_status);
    paramIdx++;
  }

  if (date_from) {
    conditions.push(`s.created_at >= $${paramIdx}`);
    params.push(date_from);
    paramIdx++;
  }

  if (date_to) {
    conditions.push(`s.created_at <= $${paramIdx}`);
    params.push(date_to);
    paramIdx++;
  }

  const whereClause = conditions.length > 0 ? `WHERE ${conditions.join(' AND ')}` : '';

  const dataQuery = `
    SELECT 
      s.id,
      s.invoice_number,
      s.user_id,
      u.username AS cashier_name,
      s.customer_id,
      c.name AS customer_name,
      s.subtotal,
      s.discount_amount,
      s.total_amount,
      s.payment_type,
      s.paid_amount,
      s.credit_amount,
      s.payment_status,
      s.created_at
    FROM sales s
    JOIN users u ON s.user_id = u.id
    LEFT JOIN customers c ON s.customer_id = c.id
    ${whereClause}
    ORDER BY s.created_at DESC
    LIMIT $${paramIdx} OFFSET $${paramIdx + 1}
  `;

  params.push(limitNum, offset);

  const countQuery = `
    SELECT COUNT(*)::int AS total
    FROM sales s
    ${whereClause}
  `;

  const [dataRes, countRes] = await Promise.all([
    db.query(dataQuery, params),
    db.query(countQuery, params.slice(0, paramIdx - 1))
  ]);

  return {
    sales: dataRes.rows,
    total: countRes.rows[0].total,
    page: pageNum,
    limit: limitNum
  };
};

module.exports = {
  createSale,
  getSaleById,
  listSales
};

