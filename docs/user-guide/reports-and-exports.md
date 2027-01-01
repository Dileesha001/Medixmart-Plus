# Medixmart Plus — reports and exports user guide

For authorized Admin and Pharmacist accounts. This guide covers the Reports module delivered in PRs #58 and #59.

## Before you begin

1. Connect to the pharmacy's configured server and sign in with your own authorized account.
2. Select Reports in the navigation sidebar (open the menu first on a narrow screen).
3. Use a test account and synthetic records for training, not real customer data.

## Sales report

1. Select Sales.
2. Select the date range. Both start and end dates are included; the default is the current Sri Lankan calendar date. Use a range of at most 367 inclusive days.
3. Review Transactions, Sales (LKR), Paid (LKR) and Credit (LKR). The dates filter uses the backend business timezone; row timestamps are displayed in UTC.
4. Use the next/previous page buttons to browse records. The screen shows 25 records per page. Use Refresh report to reload current data.

The sales totals reconcile to the sales rows returned by the API; the credit column represents amounts on those sale records, not a standalone current customer balance report.

## Stock report

Select Stock. Review Medicines, Physical units, Sellable units and Low-stock items.

- Physical units: remaining quantities in active batches of active medicines.
- Sellable units: active batch quantities whose expiry date is today or later in the configured pharmacy timezone.
- Low stock: sellable stock at or below the medicine's reorder level.

The report is read-only. Stock receiving, supplier editing and checkout are performed in their respective modules. If a medicine has no eligible batch, do not bypass checkout stock validation.

## Download a report

After loading either report, choose Download CSV or Download Excel. Both export all returned records and summary totals, including records outside the visible page. Sales exports include the selected range. Open the file in a spreadsheet application and compare the totals against the screen.

- Browser: the browser manages the download and destination.
- Windows: look in Downloads/Medixmart Reports (or the application's documents directory if Downloads is unavailable).
- Android/iOS: exports are saved to the application's documents directory; the screen displays the saved path. Shared-storage picker is not implemented.

Manual opening on each target platform remains part of acceptance testing. Keep files on authorized devices and avoid sending business records through unapproved channels.

## Troubleshooting

| Message or symptom | What to do |
| --- | --- |
| No records for this report | Select another date range or confirm test records exist. Empty reports can still be exported with zero totals. |
| Report date range or row limit error | Use a shorter sales date range. The backend does not silently truncate data above its 10,000-row limit. |
| Server unavailable or session expired | Verify server connection, sign in again if needed, then Retry or Refresh report. |
| Export failed | Check available space and write permissions, retry and record the error if it persists. |
| Supplier or batch endpoint not found | Report the missing backend integration to the project team. It is not fixed by changing the report filters. |

For a release acceptance checklist, see [UAT worksheet](../testing/uat/member6-acceptance-worksheet.md).
