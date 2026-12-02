-- Medixmart Plus - Database Performance Tuning & Composite Indexes
-- Coordinates FEFO, Medicine Search, Sales Reporting, and Alert Feed indexes.
-- System Architect: Member 1 (M1-W7-02)

-- 1. Medicine catalog active filtering and name sorting
CREATE INDEX IF NOT EXISTS idx_medicines_active_name
    ON medicines (is_active, name);

-- 2. Pattern-matching index for fast prefix / ILIKE medicine lookups
CREATE INDEX IF NOT EXISTS idx_medicines_lower_name_pattern
    ON medicines (LOWER(name) varchar_pattern_ops);

-- 3. Composite FEFO batch allocation index (medicine_id, expiry_date, current_quantity)
CREATE INDEX IF NOT EXISTS idx_batches_fefo_composite
    ON batches (medicine_id, expiry_date ASC, current_quantity)
    WHERE is_active = TRUE;

-- 4. Sales reporting & daily reconciliation index
CREATE INDEX IF NOT EXISTS idx_sales_created_payment_status
    ON sales (created_at DESC, payment_status);

-- 5. Active alert feed & dashboard severity sorting index
CREATE INDEX IF NOT EXISTS idx_alerts_unresolved_severity_created
    ON alerts (is_resolved, severity, created_at DESC);

-- Refresh planner statistics
ANALYZE medicines;
ANALYZE batches;
ANALYZE sales;
ANALYZE alerts;

