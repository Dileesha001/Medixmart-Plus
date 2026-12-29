# Sales API and receipt generation

Use a disposable training database with the backend migrations applied. Sign in as an admin or pharmacist and supply the session token as a Bearer token. The examples use JSON, illustrative IDs and the [training stock](../../scripts/data-import/README.md). Replace IDs with actual fixture IDs. Each successful POST changes stock.

## Checkout

POST /api/sales returns HTTP 201. For a cash sale spanning two batches, send

```json
{"payment_type":"cash","items":[{"medicine_id":101,"quantity":15}]}
```

The server derives the cashier from the authenticated user. Without a batch ID, it locks eligible batch rows for update, selects active stock with positive quantity and expiry on or after the database date, and orders by expiry then batch ID. With 10 units in the earliest batch and 20 in the next, the saved lines contain 10 and 5 units respectively. At 20.00 each, the subtotal is 300.00. These examples omit unit_price, so each line uses the selling price of its allocated batch. The Flutter cart supplies unit_price. The current service uses that supplied value for each allocation of the item. When batch prices differ, compare the saved line prices with the cart before reconciling totals. The server applies the bill discount and records the payment and any customer debt in the sale transaction. A rejected checkout rolls back the transaction.

For the next two practice sales, follow the [test customer setup](../user-guide/checkout-and-receipts.md#prepare-the-test-customer). Use its returned ID in place of customer_id 7 below. Start with zero opening debt and a 100.00 limit.

```json
{"customer_id":7,"payment_type":"credit","discount_amount":5,"items":[{"medicine_id":101,"quantity":3}]}
```

```json
{"customer_id":7,"payment_type":"split","paid_amount":15,"items":[{"medicine_id":101,"quantity":3}]}
```

For the last request, compare these selected response fields. Identifiers are illustrative.

```json
{"success":true,"data":{"sale":{"id":73,"payment_status":"partial","total_amount":"60.00","paid_amount":"15.00","credit_amount":"45.00"}}}
```

## Retrieve and print

- POST also returns data.invoice_number and data.items. For example, if data.sale.id is 73, use GET /api/sales/73. The detail response contains data.sale and data.items. Check stored batch numbers, quantities and sold prices against the receipt. Avoid recalculating from the current catalog.
- GET /api/sales?page=1&limit=20 lists recent sales. If a POST times out, reconcile history before retrying to prevent duplicate charges.
- For a missing medicine or unavailable batch, refresh the catalog and confirm active, unexpired stock. Correct nonpositive quantities. For credit errors, check the customer and remaining limit. If a stock conflict occurs, review the cart again before submitting.
- Run flutter pub get in medixmart_app. Configure the test server and pharmacy identity. Open a saved invoice, match A4, 80 mm or 58 mm to the printer driver and paper, then save a PDF before trying physical printing. Check the [device checklist](../testing/member-4-handover.md).

## Implementation references

[Routes](../../medixmart-backend/src/routes/sale.routes.js) · [Transaction](../../medixmart-backend/src/services/sale.service.js) · [Receipt dialog](../../medixmart_app/lib/screens/pos/invoice_receipt_dialog.dart) · [PDF layout](../../medixmart_app/lib/services/receipt_pdf.dart)
