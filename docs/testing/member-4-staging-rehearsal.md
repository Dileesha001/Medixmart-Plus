# Member 04 opening stock and checkout rehearsal

This run used dev commit 442cee8 and a disposable PostgreSQL 18.6 database on Windows with backend migrations 01–09 applied. It exercised the [opening stock CLI](../../scripts/data-import/README.md) and the authenticated Express API using the [sample CSV](../../scripts/data-import/example.csv). The fixture pharmacist signed in and the customer was created through the customer API with a 100.00 credit limit.

| Check | Observed result |
| --- | --- |
| CSV dry run | Planned two batches and 30 units, with no rejected rows. No categories, medicines, suppliers or batches were written. |
| CSV apply and catalog search | TRAIN-A had 10 units and TRAIN-B had 20. Both had a purchase price of 14.00 and a selling price of 20.00. Received and expiry dates matched the CSV. Searching for Training Tablets returned one medicine. |
| Cash checkout | The saved 300.00 receipt allocated 10 units from TRAIN-A and 5 from TRAIN-B. Paid amount was 300.00 and new credit was 0.00. |
| Discounted credit checkout | Three TRAIN-B units with a 5.00 discount produced an unpaid 55.00 receipt and a customer balance of 55.00. |
| Credit limit | A second 60.00 credit attempt would have raised staff training debt to 115.00 against a 100.00 limit. The API returned HTTP 400. Invoice count, stock and debt stayed the same. |
| Split checkout | Three more TRAIN-B units produced a 60.00 receipt with 15.00 paid and 45.00 added to credit. Debt reached 100.00 and nine TRAIN-B units remained. |
| CSV apply retry | Both rows were skipped. Nine units and 100.00 debt remained. All three receipts retrieved by sale ID still matched their saved totals, payment amounts and batch lines. |

The checks ran locally against synthetic records. Verification on PostgreSQL 17 remains open. The [shared staging checklist](member-4-handover.md#staging-and-installed-releases) asks Member 04 and Member 03 to record the server version and repeat the CSV import, checkout and retry on PostgreSQL 17. Its Receive Stock scenario depends on the batch API in [PR #37](https://github.com/Dileesha001/Medixmart-Plus/pull/37). Installed app, physical printer and staff checks also remain open.
