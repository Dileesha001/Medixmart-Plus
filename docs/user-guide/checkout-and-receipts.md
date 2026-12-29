# Checkout and receipts for pharmacy staff

Use the training database. Have the trainer confirm the server and prepare the [sample inventory](../../scripts/data-import/README.md). Never use a live till for practice.

## Take a payment

1. Open Checkout. Search by medicine name and check strength and form. Add the units and review the quantities in Cart.
2. Confirm the total and any authorized discount. For Cash or Card, confirm full payment before submitting.
3. For Credit or Split, verify the registered Customer ID and available credit against the customer record. The optional name, balance and limit fields alone do not confirm the account. Credit puts the whole bill on account. For Split enter only the amount collected now. Confirm the remainder with the customer.
4. Tap **Complete Sale** once. Check the invoice number, customer and amounts. **Added to Credit Balance** shows the debt from this bill alone.
5. Choose **Print Receipt** or **Save / Share PDF**. Verify the recipient before sharing. Use **New Sale** for the next customer.

## Prepare the test customer

Have the trainer open pgAdmin's Query Tool on the same training database used by the backend, after applying the backend migrations. Run this setup once before the Credit and Split exercises.

```sql
SELECT current_database();

INSERT INTO customers (name, phone, credit_limit, current_balance, is_active)
VALUES ('Member 4 Training Customer', '0770000001', 100.00, 0.00, TRUE)
RETURNING id, name, phone, credit_limit, current_balance, is_active;
```

Confirm the database name and record the returned customer ID. The row must show credit_limit 100.00, current_balance 0.00 and is_active true. The phone is a synthetic fixture for the training database. If it already exists, use another unused training phone or a fresh training database. Do not reset an existing customer's debt to repeat the exercise. Repeat the stock setup on a fresh training database too.

In Checkout, open the customer assignment dialog and enter the returned **Customer ID**. You can enter the returned name, balance and limit in the optional fields for display. These fields do not create or update the database customer. Use that same ID for Credit and Split. After Credit, the actual balance should be 55.00. If assigning the customer again, use that updated balance. Keep the 100.00 limit.

## Practice receipts in LKR

These examples show selected receipt fields. Record the actual invoice IDs during training. Start with Training Tablets 500 mg at 20.00 per unit. TRAIN-A has 10 units and expires first. TRAIN-B has 20. Use the customer prepared above, starting with zero debt and a 100.00 limit, for Credit and Split. The receipt displays Added to Credit Balance only when the bill adds a positive credit amount.

| Receipt field | Cash | Credit | Split |
| --- | ---: | ---: | ---: |
| TRAIN-A units | 10 | 0 | 0 |
| TRAIN-B units | 5 | 3 | 3 |
| Subtotal | 300.00 | 60.00 | 60.00 |
| Discount | 0.00 | 5.00 | 0.00 |
| Total Amount | 300.00 | 55.00 | 60.00 |
| Paid Now | 300.00 | 0.00 | 15.00 |
| Added to Credit Balance | Not displayed | 55.00 | 45.00 |
| Status | Paid | Unpaid | Partial |

**Trainer exercise.** After Credit, attempt another three units entirely on credit. The proposed balance of 115.00 exceeds the limit. Confirm no invoice was created and 12 units remain. Now complete the Split example. Ask the trainee why the receipt shows 45.00 added while the customer owes 100.00. Verify nine units remain in TRAIN-B.

## Troubleshooting

| Symptom | Staff action |
| --- | --- |
| No response after submission | Reconnect and check Sales History (History on mobile) for matching time, customer, items and total. Have a supervisor reconcile any uncertainty before submitting again. |
| Print failed or PDF cancelled | Reopen the original invoice in History. Check printer, paper and queue. Retry from that invoice without creating another sale. |
| Stock or price mismatch | Refresh the catalog. Confirm quantity and price with the stock operator before dispensing. |
| Credit refused | Verify customer, limit and outstanding balance. Agree another payment method with the customer. |
| Possible duplicate | Stop and give both invoice IDs to the supervisor. Keep customer details out of shared issue reports. |

See the [release checklist](../testing/member-4-handover.md).
