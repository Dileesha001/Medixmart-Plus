/**
 * Batches Resource Routes.
 * Mounts endpoints on /api/batches.
 */
const express = require('express');
const router = express.Router();
const batchController = require('../controllers/batch.controller');
const asyncHandler = require('../utils/asyncHandler');
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');

// All batch endpoints require authenticated Admin or Pharmacist
router.use(authenticate);
router.use(requireRole('admin', 'pharmacist'));

// GET /api/batches - FEFO-ordered paginated batch listing
router.get('/', asyncHandler(batchController.listBatches));

// IMPORTANT: Register /expiring BEFORE /:id to prevent route conflicts
router.get('/expiring', asyncHandler(batchController.listExpiringBatches));

// GET /api/batches/:id - Single batch detail
router.get('/:id', asyncHandler(batchController.getBatchById));

// POST /api/batches - Receive new stock batch
router.post('/', asyncHandler(batchController.createBatch));

module.exports = router;
