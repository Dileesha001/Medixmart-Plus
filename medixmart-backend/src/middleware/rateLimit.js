/**
 * Rate Limiting Middleware.
 * Protects authentication endpoints from brute-force credential stuffing.
 */
const rateLimit = require('express-rate-limit');

const loginMaxAttempts = parseInt(process.env.LOGIN_RATE_LIMIT_MAX, 10) || 5;
const loginWindowMs = parseInt(process.env.LOGIN_RATE_LIMIT_WINDOW_MS, 10) || 60 * 1000;

const loginRateLimiter = rateLimit({
  windowMs: loginWindowMs,
  max: loginMaxAttempts,
  standardHeaders: true,
  legacyHeaders: false,
  skipSuccessfulRequests: true,
  handler: (req, res) => {
    return res.status(429).json({
      success: false,
      error: {
        code: 'RATE_LIMIT_EXCEEDED',
        message: 'Too many failed login attempts. Please wait 1 minute before trying again.'
      }
    });
  }
});

module.exports = {
  loginRateLimiter
};

