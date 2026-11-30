/**
 * Job Observability Routes.
 * Mounts endpoints on /api/jobs (Admin only).
 */
const express = require('express');
const router = express.Router();
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');
const asyncHandler = require('../utils/asyncHandler');
const { successResponse } = require('../utils/response');
const jobManager = require('../jobs');

router.use(authenticate);
router.use(requireRole('admin'));

// GET /api/jobs/status - Live scheduler status & recent execution history
router.get('/status', asyncHandler(async (req, res) => {
  const report = await jobManager.getObservabilityReport();
  return successResponse(res, report, {}, 200);
}));

module.exports = router;

