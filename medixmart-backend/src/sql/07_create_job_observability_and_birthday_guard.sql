-- Medixmart Plus - Job Observability & Duplicate Birthday Messaging Guard
-- System Architect: Member 1 (M1-W6-02)

-- 1. Job Execution Audit Logs (Observability for expiryJob, birthdayJob, etc.)
CREATE TABLE IF NOT EXISTS job_execution_logs (
    id SERIAL PRIMARY KEY,
    job_name VARCHAR(60) NOT NULL,
    trigger_source VARCHAR(30) NOT NULL DEFAULT 'cron',
    status VARCHAR(20) NOT NULL CHECK (status IN ('running', 'success', 'failed', 'skipped')),
    summary JSONB,
    error_message TEXT,
    duration_ms INT,
    started_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    completed_at TIMESTAMP WITH TIME ZONE
);

CREATE INDEX IF NOT EXISTS idx_job_execution_logs_name_started
    ON job_execution_logs (job_name, started_at DESC);

-- 2. Customer Message Logs with Same-Day Duplicate Prevention
-- Enforces at the DB level that a customer never receives two birthday greetings on the same date.
CREATE TABLE IF NOT EXISTS customer_message_logs (
    id SERIAL PRIMARY KEY,
    customer_id INT NOT NULL REFERENCES customers(id) ON DELETE CASCADE,
    message_type VARCHAR(30) NOT NULL CHECK (message_type IN ('birthday', 'credit_reminder', 'promotional')),
    channel VARCHAR(20) NOT NULL DEFAULT 'sms' CHECK (channel IN ('sms', 'email', 'whatsapp')),
    sent_date DATE NOT NULL DEFAULT CURRENT_DATE,
    status VARCHAR(20) NOT NULL DEFAULT 'sent' CHECK (status IN ('sent', 'failed')),
    message_preview TEXT,
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_customer_message_per_day UNIQUE (customer_id, message_type, sent_date)
);

CREATE INDEX IF NOT EXISTS idx_customer_message_logs_date
    ON customer_message_logs (sent_date DESC, message_type);

