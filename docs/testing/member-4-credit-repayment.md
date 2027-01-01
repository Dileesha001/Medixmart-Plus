# Member 4 customer checkout and repayment verification

The integration test uses authenticated Express routes with a real PostgreSQL database. It creates a pharmacist with a random test password, signs in, creates customers, records sales and repayments, and reopens the saved invoices.

## Run on a disposable database

Prepare an empty database with the backend migrations applied. Its name must be postest_ followed by ten lowercase hexadecimal characters, for example postest_0123456789. Point DB_HOST, DB_PORT, DB_USER, DB_PASSWORD and DB_NAME at that database. Use at least three pool connections (DB_MAX_CONNECTIONS defaults to 20). Supply the backend's other required configuration using environment variables or medixmart-backend/.env.

The test checks the connected database name and requires empty customers, medicines and sales tables before writing fixtures. It leaves fixtures behind. Use a fresh database per run and dispose of that database afterwards. Never point this command at pharmacy or shared staging records.

From medixmart-backend run

```powershell
$env:DB_NAME = 'postest_0123456789'
$env:POS_CREDIT_TEST = '1'
npm.cmd run test:pos-credit
```

Without POS_CREDIT_TEST=1, the test is skipped. Check for zero skipped tests when recording evidence. Restore your previous environment settings after the run.

## Expected reconciliation

Each unit sells for 20.00. The earlier batch starts at 10 units and the later batch at 20.

| Step for first customer | Paid now | New debt | Account balance | Stock left |
| --- | ---: | ---: | ---: | ---: |
| Cash sale of 15 units, no customer | 300.00 | 0.00 | 0.00 | 15 |
| Credit sale of 3 units with 5.00 discount | 0.00 | 55.00 | 55.00 | 12 |
| Split sale of 3 units | 15.00 | 45.00 | 100.00 | 9 |
| Cash repayment | 25.00 | 0.00 | 75.00 | 9 |
| Reject repayment of 76.00 | 0.00 | 0.00 | 75.00 | 9 |
| Bank transfer settlement | 75.00 | 0.00 | 0.00 | 9 |

The outstanding-credit report must omit the settled customer. The test also rejects zero, negative and overly precise amounts, verifies payment methods and cashier IDs, and directly checks the cash paid/credit amounts of 300.00/0.00 and full-credit amounts of 0.00/55.00 before repayment. It then confirms that the original invoice data is unchanged after repayment. Sale receipt payment fields describe the original checkout. Subsequent repayments are separate customer account records.

For a second customer, a two-unit credit sale creates 40.00 debt. The test holds the customer row on a third connection, starts two repayments of 30.00, and observes two blocked SELECT statements in pg_stat_activity before releasing the row. Neither request may have completed and no payment may have been committed at that point. After release, both request promises are drained with Promise.allSettled before reporting any transport error or checking HTTP statuses. Neither an early rejection nor a coordination error may skip draining the other request. For the successful overlap check, one request must succeed and the other must return a validation error, leaving 10.00 debt. A final card payment of 10.00 settles the account. Repayment never changes stock.

## Local evidence

Verified on the branch based on dev commit 43082c3 using an isolated PostgreSQL instance and the backend migrations. All four scenarios and their containing test passed, reported as 5 passed, 0 failed and 0 skipped. The test was also verified with a three-connection pool after adding direct receipt amount assertions and coordinated lock contention. A separate temporary copy with the repayment row lock removed failed the overlap assertion as expected. After the cleanup fix, all 5 tests passed again. In a separate copy with one request forced to reject and the other delayed, the second request settled before pool shutdown and the injected error was then reported. The temporary PostgreSQL instance and copied code were stopped and removed afterwards.

This verifies API behavior and saved receipt data. Installed Windows/Android screens, PDF appearance, physical printing and staff acceptance remain on the [handover checklist](member-4-handover.md).
