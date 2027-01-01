# Medixmart Plus — Member 6 system QA report

**Baseline:** upstream dev `156f679294436d0ba98a0cdb01a9575fef5c5115` (2027-01-01).
**Scope:** reports, export, authentication and inventory-to-sale integration readiness.
**Release status:** conditional; full-system regression and stakeholder acceptance are not signed off.

## Evidence from merged changes

| Area | Recorded result | Evidence |
| --- | --- | --- |
| Reports API, validation, roles, totals | 6 route tests passed, as reported by reviewer | [PR #58 approval](https://github.com/Dileesha001/Medixmart-Plus/pull/58#pullrequestreview-6581388882) |
| HTTP and PostgreSQL integration | Reviewer passed on isolated migrated DB | Same approval |
| Expiry at pharmacy date boundary | Reviewer observed physical 9, sellable 5, low stock true at reorder 5, with different session and pharmacy dates | Same approval |
| Reports and export tests | Reviewer reported 6 report tests passed | [PR #59 reviews](https://github.com/Dileesha001/Medixmart-Plus/pull/59) |
| Dashboard regression | Reviewer reported 15 tests passed | PR #59 reviews |
| Pagination and export reconciliation | Reviewer verified 26 sales across two pages with correct CSV/XLSX totals | PR #59 reviews |
| Flutter web release build | Reviewer reported passed; analyzer informational only | PR #59 reviews |
| Browser download and native opening | Pending manual verification | PR #59 review and [export checklist](member6-report-exports.md) |

These are attributed reviewer results at the reviewed commits, not newly executed tests at the QA baseline. Both PRs #58 and #59 are merged.

## Regression test matrix

Use a disposable, migrated and seeded database. Record the build SHA, platform, fixture, actual result and evidence for every executed test. No production data or credentials should enter the evidence repository.

| ID | Scenario | Expected result | Status at baseline |
| --- | --- | --- | --- |
| QA-01 | Health and valid/invalid login | Healthy DB; valid credentials issue token; invalid credentials denied | Pending rerun |
| QA-02 | Protected endpoint without JWT; pharmacist accessing admin-only endpoint | 401 / 403 respectively | Pending rerun |
| QA-03 | Medicine and category search / validation / deactivation | Valid data, correct filtering, invalid input rejected | Pending rerun |
| QA-04 | Create supplier; receive two different expiry batches for one medicine | Supplier and batch IDs returned, quantities tracked separately | Blocked by missing integrated routes (see below) |
| QA-05 | Cash sale from eligible stock | One invoice, FEFO deduction, correct server totals | Pending fixture |
| QA-06 | Insufficient or expired stock; simultaneous competing sales | Invalid transaction rejected; no negative stock or partial invoice | Pending regression |
| QA-07 | Credit sale and repayment | Balance changes exactly once; receipt and outstanding balance reconcile | Pending regression |
| QA-08 | Expiry/low-stock alerts and duplicate prevention | Correct threshold and nonduplicated alerts | Pending regression |
| QA-09 | Sales report valid/invalid/reversed dates; empty results | Inclusive dates, exact cents and standardized error responses | Reviewer passed; baseline rerun pending |
| QA-10 | Stock report with expired and valid batches | Correct physical/sellable counts; inclusive business-day boundary | Reviewer passed; baseline rerun pending |
| QA-11 | Export 26+ records, zero records and Unicode/formula-like text | All rows and totals, safe text, valid CSV/XLSX | Automated review evidence; manual opening pending |
| QA-12 | Browser/Windows/Android usage, reconnect and download | Responsive UI, no stale report on error, correct file location | Manual verification pending |
| QA-13 | Backup and restore rehearsal | Restored disposable DB matches expected test records | Pending owner evidence |

## Open integration defects

| ID | Finding | Severity proposed | Owner / action |
| --- | --- | --- | --- |
| QA-B01 | User observed `POST /api/suppliers` route not found. Baseline upstream tree lacks supplier and batch backend route files. Flutter already calls these APIs. | P2 (receiving workflow blocked) | Member 3 / Member 1: integrate and verify [PR #37](https://github.com/Dileesha001/Medixmart-Plus/pull/37), then repeat QA-04 and QA-05. PR #37 remained open at inspection. |
| QA-B02 | User saw insufficient stock (0 available, 1 requested) when checking out. This is a valid rejection if no eligible batch exists, not by itself a POS bug. | Test-data blocker, not confirmed defect | Replenish eligible synthetic stock after QA-B01; repeat successful and insufficient-stock paths. |
| QA-B03 | Manual platform export/download checks outstanding | Acceptance gate | Member 6 with test users; open both exported formats and record actual paths. |

Do not bypass stock validation, merge other members' work without approval, or seed real customer data to manufacture passing evidence.

## Reproduction and execution

1. Import [Postman collection](postman/member6-smoke.postman_collection.json), set local test credentials and dates; run against the local test backend. Missing supplier/batch routes must fail the readiness gate. Clear local token/password after use.
2. From the backend directory, run `npm test`, `npm run test:pos-credit`, `node --test tests/unit/report_routes.test.js` and `node tests/integration/run_reports_test.js` against the disposable DB.
3. From the Flutter directory, run `flutter pub get`, `flutter analyze`, `flutter test`, and `flutter build web --release`; complete native smoke checks on the target platforms.
4. Complete the [UAT worksheet](uat/member6-acceptance-worksheet.md) with the actual participants. Re-run relevant tests after fixes and record evidence.

No full-suite or UAT pass is claimed by this report. Release sign-off requires resolution of integration gates, actual execution evidence and stakeholder acceptance.
