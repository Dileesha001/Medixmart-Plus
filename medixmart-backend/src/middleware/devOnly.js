/**
 * Development-Only Endpoint Guard Middleware.
 * Blocks access to /api/test/* diagnostic/messaging endpoints when NODE_ENV === 'production'.
 * Supports runtime check of process.env.NODE_ENV as well as startup config.
 */
const config = require('../config/environment');
const { ForbiddenError } = require('../utils/errors');

const devOnly = (req, res, next) => {
  const isProd = process.env.NODE_ENV === 'production' || config.isProduction;
  if (isProd) {
    return next(
      new ForbiddenError(
        'Development and test endpoints are disabled in production mode.',
        'DEV_ENDPOINT_DISABLED'
      )
    );
  }
  return next();
};

module.exports = devOnly;

