/**
 * Administration Routes.
 * Mounts endpoints on /api/admin.
 * Strictly requires authenticated Admin role.
 */
const express = require('express');
const router = express.Router();
const adminController = require('../controllers/adminController');
const asyncHandler = require('../utils/asyncHandler');
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');

router.use(authenticate);
router.use(requireRole('admin'));

// User management endpoints
router.get('/users', asyncHandler(adminController.listUsers));
router.post('/users', asyncHandler(adminController.createUser));
router.put('/users/:id', asyncHandler(adminController.updateUser));
router.patch('/users/:id/disable', asyncHandler(adminController.disableUser));

// System & pharmacy settings endpoints
router.get('/settings', asyncHandler(adminController.getSettings));
router.put('/settings', asyncHandler(adminController.updateSettings));

// Audit log endpoint
router.get('/audit-logs', asyncHandler(adminController.listAuditLogs));

module.exports = router;

