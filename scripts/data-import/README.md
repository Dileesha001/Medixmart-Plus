# Member 4 · Opening stock CSV import

This local Node.js 24 tool imports **opening inventory** from a UTF-8 comma-separated file. It uses the existing Medixmart PostgreSQL configuration and schema, with no API or Flutter changes. Only a trusted operator with database access should run it. Direct SQL does not go through HTTP authentication or API audit middleware.

## Setup and preview

Install the backend dependencies, configure medixmart-backend/.env and apply the project schema first. From the repository root in PowerShell:

```powershell
Set-Location scripts/data-import
npm.cmd ci
node import.js example.csv --dry-run
```

Use **example.csv** as the header template. Export Excel as CSV UTF-8, keeping phone and batch columns as text. Use one row per batch. Do not use the example as pharmacy data. Keep real files and reports outside Git, for example under the ignored private-data folder at the repository root.

| Headers | Meaning |
| --- | --- |
| category, medicine_name, strength, dosage_form | Required text. Medicine identity is name + strength. A different category or dosage form for the same identity blocks the file. |
| supplier_name, supplier_phone | Supplier name must resolve uniquely. Phone digits must match, including leading zeroes. |
| batch_number | Required, up to 50 characters, unique per medicine. |
| initial_quantity | Positive whole number of **units currently on hand at migration**. This is the opening balance, not the original shipment before past sales. |
| purchase_price, selling_price | LKR per unit, 0 to 99999999.99, decimal point and up to two fractional digits. |
| received_date, expiry_date | YYYY-MM-DD. Received no later than today, expiry after today, backend TIMEZONE (default Asia/Colombo). |

Columns may be reordered. Extra or missing headers are rejected. LF, CRLF and mixed line endings are accepted. Embedded line breaks in fields are rejected. Quoted commas, escaped quotes and a UTF-8 BOM are supported. Names and batch numbers are trimmed and matched case-insensitively. Missing masters are created. The first row for a new medicine sets its default cost and price. Individual batches keep their own prices. Existing masters and stock are never overwritten.

## Applying a reviewed file

Check the preview target database, totals and row issues. Back up the target and pause stock activity before applying. Use a fresh report filename per run.

```powershell
node import.js ../../private-data/opening.csv --report ../../private-data/preview.json
node import.js ../../private-data/opening.csv --apply --report ../../private-data/result.json
```

Without --apply the transaction is read-only. Apply repeats validation under table locks and commits the whole file or none. The importer reads the CSV and reference tables into memory. Use a maintenance window for large inventories. A lock wait over five seconds aborts the run.

- JSON output includes the database name, planned/inserted batches and units, skipped count and per-row results. Line numbers refer to the last physical line of each CSV record.
- Exact repeats are skipped. The check compares opening quantity, not remaining quantity, so reruns do not undo later sales. Conflicts, inactive records and ambiguous matches require correction.
- Exit 0 means successful preview or import. Exit 2 means row errors and no writes. Exit 1 means a file, database or reporting error. If report writing fails after commit, check stdout and preview again before retrying.
- Verify the resulting batch quantities, dates and prices against the source and check an authorized test checkout on a staging database.

## Tests

```powershell
npm.cmd test
$env:STOCK_IMPORT_TEST='1'
npm.cmd test
```

The opt-in STOCK_IMPORT_TEST run includes PostgreSQL tests using session-local temporary tables. The configured database needs the Medixmart schema and permission to create temporary tables.

Set STOCK_SCHEMA_TEST=1 only with DB_NAME pointing at an empty, disposable database
named csvtest_ followed by ten lowercase hexadecimal characters. Apply the backend
migrations first. This test writes fixtures and exercises real foreign keys and
low-stock triggers. Dispose of the test database afterwards.

Batches are inserted together so stock triggers see each medicine's opening total.
An unfinished report created by the current run is removed on a best-effort basis.
An existing report is never overwritten. Errors identify the operation and error code.

### Opening-stock reconciliation

The disposable schema test uses the sample CSV and backend services. Search for
Training Tablets should return one medicine. A cash sale of 15 units at 20.00
should reopen with a total of 300.00 and the following batch allocations.

| Batch | Opening | Sold | Remaining | After CSV retry |
| --- | ---: | ---: | ---: | ---: |
| TRAIN-A | 10 | 10 | 0 | 0 |
| TRAIN-B | 20 | 5 | 15 | 15 |

The earlier expiry is used first. Both CSV rows must be skipped on retry.
For the joint staging check, compare these balances before receiving another
batch. Record the new batch number and quantity, then verify that only the new
batch adds stock and the original receipt still shows the same allocations.

### Credit and split checkout verification

The disposable schema test continues from the cash sale above, before any
manual receiving. The fixture customer starts with zero debt and a 100.00
credit limit. Each attempted checkout below uses three TRAIN-B units at 20.00.

| Step | Paid now | New credit | Debt | TRAIN-B left | Customer invoices |
| --- | ---: | ---: | ---: | ---: | ---: |
| Credit with 5.00 discount | 0.00 | 55.00 | 55.00 | 12 | 1 |
| Reject 60.00 over limit | 0.00 | 0.00 | 55.00 | 12 | 1 |
| Split at the exact limit | 15.00 | 45.00 | 100.00 | 9 | 2 |
| Retry original CSV | 0.00 | 0.00 | 100.00 | 9 | 2 |

Reopen the two saved sales through the sale service. The discounted sale should
be unpaid and the split sale partially paid. TRAIN-A stays at zero and both CSV
rows should be skipped on retry. These checks cover stored sale data. Printed
receipts and the installed app still need device testing.
