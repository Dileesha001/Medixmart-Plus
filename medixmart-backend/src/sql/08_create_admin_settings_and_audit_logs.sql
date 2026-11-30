-- Medixmart Plus - Administration Settings & Audit Logs Schema
-- System Architect: Member 1 (M1-W6-03)

-- 1. Pharmacy System Settings (Single-row configuration table)
CREATE TABLE IF NOT EXISTS pharmacy_settings (
    id INT PRIMARY KEY DEFAULT 1 CHECK (id = 1),
    pharmacy_name VARCHAR(150) NOT NULL DEFAULT 'Medixmart Plus Pharmacy',
    pharmacy_address TEXT DEFAULT 'Colombo, Sri Lanka',
    pharmacy_phone VARCHAR(30) DEFAULT '+94 11 234 5678',
    pharmacy_email VARCHAR(120) DEFAULT 'admin@medixmart.lk',
    license_number VARCHAR(80) DEFAULT 'NMRA-PH-2026-001',
    default_reorder_level INT NOT NULL DEFAULT 10 CHECK (default_reorder_level >= 0),
    expiry_alert_months INT NOT NULL DEFAULT 7 CHECK (expiry_alert_months >= 1 AND expiry_alert_months <= 36),
    currency_code VARCHAR(10) NOT NULL DEFAULT 'LKR',
    updated_by INT REFERENCES users(id) ON DELETE SET NULL,
    updated_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Seed default settings row idempotently
INSERT INTO pharmacy_settings (id) VALUES (1) ON CONFLICT (id) DO NOTHING;

-- 2. Administrative Audit Logs (Sensitive secrets/passwords are NEVER stored)
CREATE TABLE IF NOT EXISTS admin_audit_logs (
    id SERIAL PRIMARY KEY,
    actor_user_id INT REFERENCES users(id) ON DELETE SET NULL,
    action VARCHAR(80) NOT NULL,
    target_type VARCHAR(40) NOT NULL,
    target_id INT,
    details JSONB,
    ip_address VARCHAR(45),
    created_at TIMESTAMP WITH TIME ZONE NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_created_at
    ON admin_audit_logs (created_at DESC);
CREATE INDEX IF NOT EXISTS idx_admin_audit_logs_actor
    ON admin_audit_logs (actor_user_id);

