# Birthday reminder verification

Use a development server connected to the training database. Set a fictional customer's birth month and day to today in the pharmacy's configured time zone.

1. Sign in as an administrator and call `POST /api/test/birthday` with the bearer token. The request has no body.
2. Check **Customers** → **Today’s birthdays** for the customer and **Alerts** → **Birthday** for the reminder. The response reports how many reminders were created. The scheduler may already have created today's reminder.
3. Call the endpoint again on the same day. Confirm that it creates zero new reminders and that the customer has one birthday alert for the day. If the response reports `skipped: true`, the job is already running. Check the alerts once that run finishes.

The endpoint runs the existing staff reminder job. Production blocks this route.

## Customer delivery

The project blueprint proposes Firebase Cloud Messaging first and SMS if the pharmacy approves it. Customer push delivery needs a team-owned Firebase project and a registered test device running the receiving app. Keep service credentials outside the repository. Verify the first push on a team-owned test device using fictional customer details. Repeating the daily job should then leave one delivery record for that customer and day. Delivery remains pending until the receiving app and sender are connected and tested.

Migration `10_allow_fcm_message_channel.sql` allows the sender to record `fcm` in `customer_message_logs`. The existing unique key still permits only one birthday message record per customer per day across channels. Use the pharmacy's local date for the delivery record.
