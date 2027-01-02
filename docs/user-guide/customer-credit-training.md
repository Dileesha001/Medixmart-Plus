# Customer and credit staff training

Use this guide during a supervised practice session in a training database. Use fictional customer details and follow the pharmacy's rules before entering real information.

## 1. Sign in

1. Open Medixmart Plus and sign in with your staff account.
2. Open **Customers** from the navigation menu.
3. If the page does not load, select **Retry**. Tell the supervisor if the problem continues.

## 2. Add or update a customer

1. Select **Add customer**.
2. Enter the customer's name and phone number. The credit limit defaults to **5000.00**. Replace it with the agreed limit, or enter **0.00** for a cash-only customer. Date of birth is optional.
3. Select **Save** and check that the customer appears in the directory.
4. To edit a record, search by name or phone. Press **Enter** or select the search icon, then select the edit icon on the matching row, make the change and select **Save**.

Check the phone number before saving. If the app reports a duplicate, search for the existing customer first.

## 3. Practise a sale

1. Open **Checkout** to reach **POS Checkout** and add the required items to the cart.
2. Check the items, quantities and total.
3. For a cash sale, choose **Cash**, check the amount tendered and select **Complete Sale** once. Review the receipt.
4. For a credit sale, select **Credit**, then **Assign**. Select **Find registered customer**, search by name or phone and press **Enter** or select the search icon. Select the matching customer, then **Assign Customer**. Check the balance and limit before selecting **Complete Sale**. Use **Split** when part of the total is paid now and the rest goes to credit. See [checkout and receipts](checkout-and-receipts.md).
5. Check the receipt and the customer's updated balance in **Customers** or **Outstanding credit**.

If the checkout result is unclear, check sales history before trying again. Ask the supervisor to help confirm the sale if needed.

## 4. Record a credit payment

1. Open **Customers**, then **Outstanding credit**.
2. Find the customer by name or phone. Press **Enter** or select the search icon to submit the search. The list shows the highest balances first.
3. Select **Record payment** on the matching row.
4. Enter the amount received and select Cash, Card or Bank transfer.
5. Select **Save** once. Check the updated balance and total.

The amount must be greater than zero and no more than the outstanding balance. A customer whose balance reaches zero will no longer appear in this report. If the result is unclear, check the balance before recording another payment.

## 5. Birthday reminders

Open **Customers** and select **Today’s birthdays** to see customers with a birthday today. A customer needs a saved date of birth to appear. For the staff exercise, set a fictional customer's birth month and day to today, save the record and open **Today’s birthdays** to check that the customer appears.

The server creates reminders under **Alerts** → **Birthday** when it starts and at 8:00 a.m. each day in the configured business timezone. The **Dashboard** preview may show a birthday reminder after the job runs, depending on which active alerts are shown.

The pharmacy owner needs to approve how customers receive birthday wishes. Firebase push delivery requires a customer app that registers the phone for notifications. SMS delivery uses the customer's phone number and requires an SMS service. Follow the pharmacy's approved delivery process before contacting customers.

## 6. Hands-on session

Ask each trainee to complete these steps using fictional records.

1. Prepare [sample inventory](../../scripts/data-import/README.md) in the training database. Training Tablets 500 mg at Rs. 20.00 is suitable. See [checkout and receipts](checkout-and-receipts.md) for receipt printing, PDF and reopening invoices from Sales History.
2. Sign in and add a customer with a credit limit of Rs. 100.
3. Search for the customer and edit the name.
4. Complete a cash practice sale, then a credit practice sale within the limit.
5. Find the credit sale's customer in **Outstanding credit** and record a partial payment.
6. Verify the remaining balance. Record the final repayment and check that the customer disappears from **Outstanding credit**.
7. Set the fictional customer's birth day and month to today and check **Today’s birthdays**. With a supervisor, try an over-limit credit sale or an over-balance payment and confirm it is refused.
8. Record questions and feedback using the [training feedback sheet](customer-training-feedback.md).

Use the [quick reference](customer-credit-quick-reference.md) at the counter during practice.

## 7. Local training screenshots

These screenshots show the local training build. The customer named Training Demo and its phone number are fictional. The receipt examples use Training Tablets. Two Rs. 20 credit invoices were recorded during practice, followed by one Rs. 20 cash payment. The remaining balance is Rs. 20.

### Customer directory

![Customer directory with the fictional Training Demo record](images/customer-credit/customers-demo.jpg)

### Add and edit a customer

![Add customer form](images/customer-credit/add-customer.jpg)

![Edit customer form with fictional details](images/customer-credit/edit-customer.jpg)

### Checkout payment modes

![POS checkout with Cash selected and an empty cart](images/customer-credit/checkout-cash-empty.jpg)

![POS checkout with Credit selected and an empty cart](images/customer-credit/checkout-credit-empty.jpg)

![Assign Customer dialog](images/customer-credit/assign-customer.jpg)

### Outstanding credit

![Outstanding credit report with no unpaid balances](images/customer-credit/outstanding-credit-empty.jpg)

### Practice receipts and payment

The cash receipt shows the amount paid immediately. The credit receipt shows the amount added to the customer's balance. After recording a partial payment, check the remaining balance and last payment date in **Outstanding credit**.

![Cash training receipt marked Paid](images/customer-credit/training-cash-receipt.jpg)

![Credit training receipt showing the amount added to credit](images/customer-credit/training-credit-receipt.jpg)

![Outstanding credit showing the remaining balance after payment](images/customer-credit/training-payment-balance.jpg)
