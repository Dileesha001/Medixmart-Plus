/**
 * Suppliers Resource Routes.
 * Mounts endpoints on /api/suppliers.
 */
const express = require('express');
const router = express.Router();
const supplierController = require('../controllers/supplier.controller');
const asyncHandler = require('../utils/asyncHandler');
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');

// Read access: Admin & Pharmacist
router.get(
  '/',
  authenticate,
  requireRole('admin', 'pharmacist'),
  asyncHandler(supplierController.listSuppliers)
);

router.get(
  '/:id',
  authenticate,
  requireRole('admin', 'pharmacist'),
  asyncHandler(supplierController.getSupplierById)
);

// Write/Mutate access: Admin only
router.post(
  '/',
  authenticate,
  requireRole('admin'),
  asyncHandler(supplierController.createSupplier)
);

router.put(
  '/:id',
  authenticate,
  requireRole('admin'),
  asyncHandler(supplierController.updateSupplier)
);

router.patch(
  '/:id/deactivate',
  authenticate,
  requireRole('admin'),
  asyncHandler(supplierController.deactivateSupplier)
);

module.exports = router;
