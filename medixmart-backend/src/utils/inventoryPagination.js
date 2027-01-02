const { ValidationError } = require('./errors');

const listPagination = (query) => {
  for (const [field, value] of Object.entries(query)) {
    if (typeof value !== 'string' && !(['page', 'limit'].includes(field) && Number.isInteger(value))) throw new ValidationError(field + ' must be a single string.');
  }
  const { page = '1', limit = '20' } = query;
  if (!/^\d+$/.test(page) || !/^\d+$/.test(limit) || Number(page) < 1 || Number(limit) < 1 ||
      Number(page) > 2147483647 || Number(limit) > 2147483647) {
    throw new ValidationError('Page and limit must be positive 32-bit integers.');
  }
  const pageNum = Number(page);
  const limitNum = Math.min(100, Number(limit));
  const offset = (pageNum - 1) * limitNum;
  if (!Number.isSafeInteger(offset) || offset > 2147483647) {
    throw new ValidationError('Pagination offset exceeds the supported range.');
  }
  return { pageNum, limitNum, offset };
};

module.exports = listPagination;
