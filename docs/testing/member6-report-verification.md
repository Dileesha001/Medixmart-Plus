# Member 6: Reporting backend verification

## API contract

Both read-only endpoints use the existing authentication and admin/pharmacist role middleware.

- `GET /api/reports/sales?from=YYYY-MM-DD&to=YYYY-MM-DD`: inclusive business-timezone dates, at most 367 inclusive days and 10,000 rows. Returns rows plus transaction count and sales, paid and credit totals (decimal strings).
- `GET /api/reports/stock`: active medicines and active batches, including medicines with no batches. Returns physical and sellable quantities plus low-stock status and aggregate totals. Sellable quantities use the inclusive expiry rule (expiry date >= pharmacy business date), computed in the configured business timezone rather than the PostgreSQL session timezone. Low stock means sellable quantity <= reorder level.
- Invalid dates or excess row counts return 400 rather than partial totals. Requests without authentication return 401.

## Verification

From `medixmart-backend`:

```sh
node --test tests/unit/report_routes.test.js
node tests/integration/run_reports_test.js
```

The revised isolated route-handler suite passed all six tests in a Node.js 22.16.0 environment on 2027-01-01; local copies were verified against the committed Git blob hashes. The suite mocks the database and middleware; it checks route registration and roles, date validation, exact cents, empty results, stock totals and limits.

The reviewer of upstream PR #58 reported that the earlier HTTP/PostgreSQL integration suite passed, but reproduced an expiry bug when session and pharmacy dates differed. The revised suite adds a regression fixture using one pooled connection, a deliberately different session timezone, and transaction-scoped temporary inventory tables. It checks physical stock 9, sellable stock 5 (yesterday 4 excluded; today 2 and tomorrow 3 included), and low_stock=true at reorder level 5. The fixture is rolled back and the connection released. The revised HTTP/PostgreSQL suite has not yet been executed in this environment because PostgreSQL and network access to retrieve dependencies are unavailable. It requires installed npm dependencies, an initialized local test database and an active seeded admin. Use test data, never a production database. No passwords or JWT secrets are included in this documentation. The full team regression suite, Flutter reports screen, CSV/Excel exports and UAT remain pending. Do not merge PR #58 until team review, feature-freeze approval and integration checks are complete.
