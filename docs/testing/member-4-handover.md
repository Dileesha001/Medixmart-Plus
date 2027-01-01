# Member 4 release and handover checks

Use [sales API examples](../api/member-4-sales.md), [staff exercises](../user-guide/checkout-and-receipts.md) and the [import runbook](../../scripts/data-import/README.md). Leave a check open until its evidence is recorded.

## Automated checks

From medixmart_app run

```powershell
flutter test test/unit/receipt_pdf_test.dart test/unit/pos_provider_test.dart test/unit/sale_models_and_service_test.dart test/widget/pos_screen_test.dart test/widget/receive_stock_test.dart
```

Follow the import runbook for the isolated PostgreSQL tests. A default run skips the database checks. Keep the disposable schema test away from live stock.

For the authenticated customer, checkout and repayment API test, follow the [repayment verification guide](member-4-credit-repayment.md). Its local results cover backend behavior. Keep the manual device checks below open until completed.

## Staging and installed releases

The [local opening stock and checkout rehearsal](member-4-staging-rehearsal.md) records the CLI and API results on PostgreSQL 18.6. The deployment target is [PostgreSQL 17](../../README.md).

- [ ] With Member 3, repeat the sample CSV rehearsal on a clean, migrated PostgreSQL 17 staging database. Run `SHOW server_version;` against the database used by the importer and backend before the run. Verify the server reports 17.x and record the full version and observed results in the evidence log. Preview and apply example.csv on that database. Verify two batches and 30 units. Prepare the [test customer](../user-guide/checkout-and-receipts.md#prepare-the-test-customer) and record its returned ID. Run the three staff exercises. Confirm 9 units, 100.00 customer debt and no invoice from the refused sale. Re-import and verify two skips and unchanged balances.
- [ ] Once the receiving API is available, receive a fresh TRAIN-C batch of 6 at 20.00 for the same medicine, expiring after 2099-01-01 (TRAIN-B). Search again for 15 units. Sell 10 for cash. Verify 9 from B, 1 from C, 5 left and a 200.00 receipt. Reopen the first invoice and verify its original A/B lines.
- [ ] With Member 6, repeat on installed Windows and Android releases using separate fresh fixtures. Check small screens, large text, connection loss and history after relaunch. Record failures and retest each fix.
- [ ] With authorized staff, print on the pharmacy printer. Record model, driver and paper width. Check long names, multi-page totals, invoice ID, pharmacy identity, paid amount and credit. Cancel once and reprint from History. Confirm no extra sale.
- [ ] With Member 5, have a trainee complete the staff exercises and independently reopen an invoice. Provide the staff guide and record unresolved questions.

## Controlled migration

- [ ] After Member 1 confirms server readiness, obtain approval and pause stock activity. With Member 3, preserve the original input privately, take a backup and confirm it restores in isolation. Record the target and recovery owner.
- [ ] Review the real preview totals and rejected rows before applying. Follow the runbook with a fresh private report path. On any discrepancy stop writes, preserve reports and reconcile with the recovery owner before retrying or restoring.
- [ ] Reconcile batch counts, quantities, prices and dates against source records. Confirm the released build includes the reviewed sales and migration commits. Hand over private report locations and outstanding defects to the authorized team.

## Evidence record

Copy one row per check into the private release log. Use test IDs and redact personal information.

| Date | Tester | Build / device | Check | Expected | Actual | Evidence or issue | Retest / sign-off |
| --- | --- | --- | --- | --- | --- | --- | --- |
| | | | | | | | |
