BEGIN;

ALTER TABLE customer_message_logs
    DROP CONSTRAINT IF EXISTS customer_message_logs_channel_check;

ALTER TABLE customer_message_logs
    ADD CONSTRAINT customer_message_logs_channel_check
    CHECK (channel IN ('sms', 'email', 'whatsapp', 'fcm'));

COMMIT;
