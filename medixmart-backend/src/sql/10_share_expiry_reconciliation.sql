-- Shared reconciliation for receiving and scheduled scans. NULL means full catalog.
CREATE OR REPLACE FUNCTION generate_expiry_alerts_for_batches(
    p_months_ahead INT,
    p_batch_ids INT[]
)
RETURNS TABLE (
    expired_alerts_created INT,
    warning_alerts_created INT,
    alerts_auto_resolved INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_expired_count INT := 0;
    v_warning_count INT := 0;
    v_resolved_count INT := 0;
    v_target_interval INTERVAL;
BEGIN
    IF p_months_ahead IS NULL OR p_months_ahead < 1 OR p_months_ahead > 36 THEN
        RAISE EXCEPTION 'months_ahead must be between 1 and 36.' USING ERRCODE = '22023';
    END IF;

    IF cardinality(p_batch_ids) = 0 THEN
        RETURN QUERY SELECT 0::INT, 0::INT, 0::INT;
        RETURN;
    END IF;

    IF EXISTS (
        SELECT 1
        FROM unnest(p_batch_ids) AS ids(batch_id)
        WHERE ids.batch_id IS NULL OR ids.batch_id <= 0
    ) THEN
        RAISE EXCEPTION 'batch_ids must contain only positive integer IDs.' USING ERRCODE = '22023';
    END IF;

    v_target_interval := (p_months_ahead || ' months')::INTERVAL;

    -- Resolve only existing expiry alerts belonging to the supplied batches.
    WITH resolved_depleted AS (
        UPDATE alerts a
        SET is_resolved = TRUE,
            resolved_at = CURRENT_TIMESTAMP
        FROM batches b
        WHERE a.reference_table = 'batches'
          AND a.reference_id = b.id
          AND (p_batch_ids IS NULL OR b.id = ANY(p_batch_ids))
          AND a.is_resolved = FALSE
          AND a.alert_type IN ('expiry_warning', 'expired')
          AND (b.current_quantity = 0 OR b.is_active = FALSE)
        RETURNING a.id
    )
    SELECT COUNT(*)::INT INTO v_resolved_count FROM resolved_depleted;

    WITH resolved_graduated AS (
        UPDATE alerts a
        SET is_resolved = TRUE,
            resolved_at = CURRENT_TIMESTAMP
        FROM batches b
        WHERE a.reference_table = 'batches'
          AND a.reference_id = b.id
          AND (p_batch_ids IS NULL OR b.id = ANY(p_batch_ids))
          AND a.is_resolved = FALSE
          AND a.alert_type = 'expiry_warning'
          AND b.expiry_date < CURRENT_DATE
        RETURNING a.id
    )
    SELECT v_resolved_count + COUNT(*)::INT INTO v_resolved_count FROM resolved_graduated;

    WITH inserted_expired AS (
        INSERT INTO alerts (
            alert_type,
            severity,
            title,
            message,
            reference_table,
            reference_id,
            is_resolved
        )
        SELECT
            'expired',
            'danger',
            'Batch ' || b.batch_number || ' Expired',
            'Batch ' || b.batch_number || ' of ' || m.name || ' (' || COALESCE(m.strength, '') || ') expired on ' || TO_CHAR(b.expiry_date, 'YYYY-MM-DD') || '. Quantity remaining: ' || b.current_quantity || ' units. Immediate quarantine or disposal required.',
            'batches',
            b.id,
            FALSE
        FROM batches b
        JOIN medicines m ON b.medicine_id = m.id
        WHERE (p_batch_ids IS NULL OR b.id = ANY(p_batch_ids))
          AND b.expiry_date < CURRENT_DATE
          AND b.current_quantity > 0
          AND b.is_active = TRUE
          AND NOT EXISTS (
              SELECT 1
              FROM alerts a
              WHERE a.reference_table = 'batches'
                AND a.reference_id = b.id
                AND a.alert_type = 'expired'
                AND a.is_resolved = FALSE
          )
        RETURNING id
    )
    SELECT COUNT(*)::INT INTO v_expired_count FROM inserted_expired;

    WITH inserted_warnings AS (
        INSERT INTO alerts (
            alert_type,
            severity,
            title,
            message,
            reference_table,
            reference_id,
            is_resolved
        )
        SELECT
            'expiry_warning',
            'warning',
            'Batch ' || b.batch_number || ' Near Expiry (Return Window)',
            'Batch ' || b.batch_number || ' of ' || m.name || ' (' || COALESCE(m.strength, '') || ') expires on ' || TO_CHAR(b.expiry_date, 'YYYY-MM-DD') || ' (' || (b.expiry_date - CURRENT_DATE) || ' days remaining). Quantity: ' || b.current_quantity || ' units. Eligible for vendor return to ' || s.name || '.',
            'batches',
            b.id,
            FALSE
        FROM batches b
        JOIN medicines m ON b.medicine_id = m.id
        JOIN suppliers s ON b.supplier_id = s.id
        WHERE (p_batch_ids IS NULL OR b.id = ANY(p_batch_ids))
          AND b.expiry_date >= CURRENT_DATE
          AND b.expiry_date <= (CURRENT_DATE + v_target_interval)
          AND b.current_quantity > 0
          AND b.is_active = TRUE
          AND NOT EXISTS (
              SELECT 1
              FROM alerts a
              WHERE a.reference_table = 'batches'
                AND a.reference_id = b.id
                AND a.alert_type = 'expiry_warning'
                AND a.is_resolved = FALSE
          )
        RETURNING id
    )
    SELECT COUNT(*)::INT INTO v_warning_count FROM inserted_warnings;

    RETURN QUERY SELECT v_expired_count, v_warning_count, v_resolved_count;
END;
$$;

-- Preserve the existing global signature and scheduled/admin callers.
CREATE OR REPLACE FUNCTION generate_expiry_alerts(p_months_ahead INT DEFAULT 7)
RETURNS TABLE (
    expired_alerts_created INT,
    warning_alerts_created INT,
    alerts_auto_resolved INT
)
LANGUAGE sql
AS $$
    SELECT * FROM generate_expiry_alerts_for_batches(p_months_ahead, NULL::INT[]);
$$;
