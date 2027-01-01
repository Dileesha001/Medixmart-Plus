const express = require('express');
const customer = require('../controllers/customer.controller');
const asyncHandler = require('../utils/asyncHandler');
const authenticate = require('../middleware/auth');
const requireRole = require('../middleware/roles');

const router = express.Router();
router.use(authenticate, requireRole('admin', 'pharmacist'));
router.get('/', asyncHandler(customer.listCustomers));
router.get('/outstanding-credit', asyncHandler(customer.outstandingCredit));
router.get('/birthdays-today', asyncHandler(customer.birthdaysToday));
router.get('/:id', asyncHandler(customer.getCustomer));
router.post('/', asyncHandler(customer.createCustomer));
router.post('/:id/payments', asyncHandler(customer.recordPayment));
router.put('/:id', asyncHandler(customer.updateCustomer));

module.exports = router;
