const express = require('express');
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');
const asyncHandler = require('../utils/asyncHandler');
const { successResponse, errorResponse } = require('../utils/response');
const { runBirthdayCheck } = require('../jobs/birthdayJob');

const router = express.Router();

router.post('/birthday', authenticate, requireRole('admin'), asyncHandler(async (req, res) => {
  const result = await runBirthdayCheck();
  if (!result || Object.hasOwn(result, 'error')) {
    return errorResponse(res, 'BIRTHDAY_CHECK_FAILED', 'Could not check customer birthdays.', 500);
  }
  return successResponse(res, result);
}));

module.exports = router;
