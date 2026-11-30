-- Medixmart Plus - Low-Stock Alert Stored Procedure & Triggers
-- Calculates available non-expired sellable stock per medicine and manages
-- idempotent 'low_stock' alerts on sales deduction or stock replenishment.
-- System Architect: Member 1 (M1-W6-01)

CREATE OR REPLACE FUNCTION check_low_stock(p_medicine_id INT)
RETURNS TABLE (
    medicine_id INT,
    available_stock INT,
    reorder_level INT,
    alert_created BOOLEAN,
    alert_resolved BOOLEAN
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_med_name VARCHAR(150);
    v_med_strength VARCHAR(50);
    v_reorder_level INT;
    v_is_active BOOLEAN;
    v_available_stock INT := 0;
    v_existing_alert_id INT;
    v_severity VARCHAR(20);
    v_title VARCHAR(150);
    v_message TEXT;
    v_alert_created BOOLEAN := FALSE;
    v_alert_resolved BOOLEAN := FALSE;
BEGIN
    -- 1. Lock/read medicine metadata
    SELECT m.name, m.strength, m.reorder_level, m.is_active
    INTO v_med_name, v_med_strength, v_reorder_level, v_is_active
    FROM medicines m
    WHERE m.id = p_medicine_id;

    -- If medicine does not exist, exit cleanly
    IF NOT FOUND THEN
        RETURN;
    END IF;

    -- 2. Calculate available stock across all non-expired, active batches
    SELECT COALESCE(SUM(b.current_quantity), 0)::INT
    INTO v_available_stock
    FROM batches b
    WHERE b.medicine_id = p_medicine_id
      AND b.is_active = TRUE
      AND b.current_quantity > 0
      AND b.expiry_date >= CURRENT_DATE;

    -- 3. Find any existing unresolved low_stock alert for this medicine
    SELECT a.id
    INTO v_existing_alert_id
    FROM alerts a
    WHERE a.reference_table = 'medicines'
      AND a.reference_id = p_medicine_id
      AND a.alert_type = 'low_stock'
      AND a.is_resolved = FALSE
    ORDER BY a.created_at DESC
    LIMIT 1;

    -- 4. Evaluate threshold: if active medicine has stock <= reorder_level, create/update alert
    IF v_is_active = TRUE AND v_available_stock <= v_reorder_level THEN
        IF v_available_stock = 0 THEN
            v_severity := 'danger';
            v_title := LEFT('Out of Stock: ' || v_med_name, 150);
        ELSE
            v_severity := 'warning';
            v_title := LEFT('Low Stock: ' || v_med_name, 150);
        END IF;

        v_message := v_med_name ||
            CASE WHEN v_med_strength IS NOT NULL AND v_med_strength <> '' THEN ' (' || v_med_strength || ')' ELSE '' END ||
            ' has ' || v_available_stock || ' sellable unit(s) remaining (Reorder level: ' || v_reorder_level || '). Replenishment required.';

        IF v_existing_alert_id IS NOT NULL THEN
            -- Update existing active alert in place (idempotent, keeps severity/quantity current)
            UPDATE alerts
            SET severity = v_severity,
                title = v_title,
                message = v_message
            WHERE id = v_existing_alert_id;
        ELSE
            INSERT INTO alerts (
                alert_type,
                severity,
                title,
                message,
                reference_table,
                reference_id,
                is_resolved
            ) VALUES (
                'low_stock',
                v_severity,
                v_title,
                v_message,
                'medicines',
                p_medicine_id,
                FALSE
            );
            v_alert_created := TRUE;
        END IF;
    ELSE
        -- 5. Stock replenished above reorder level (or medicine deactivated): auto-resolve active low_stock alerts
        IF v_existing_alert_id IS NOT NULL THEN
            UPDATE alerts
            SET is_resolved = TRUE,
                resolved_at = CURRENT_TIMESTAMP
            WHERE reference_table = 'medicines'
              AND reference_id = p_medicine_id
              AND alert_type = 'low_stock'
              AND is_resolved = FALSE;
            v_alert_resolved := TRUE;
        END IF;
    END IF;

    RETURN QUERY SELECT p_medicine_id, v_available_stock, v_reorder_level, v_alert_created, v_alert_resolved;
END;
$$;

-- Full-catalog low-stock scan (for admin on-demand or scheduled reconciliation)
CREATE OR REPLACE FUNCTION generate_low_stock_alerts()
RETURNS TABLE (
    medicines_checked INT,
    low_stock_alerts_created INT,
    low_stock_alerts_resolved INT
)
LANGUAGE plpgsql
AS $$
DECLARE
    v_med RECORD;
    v_res RECORD;
    v_checked INT := 0;
    v_created INT := 0;
    v_resolved INT := 0;
BEGIN
    FOR v_med IN SELECT id FROM medicines LOOP
        v_checked := v_checked + 1;
        SELECT * INTO v_res FROM check_low_stock(v_med.id);
        IF v_res.alert_created THEN
            v_created := v_created + 1;
        END IF;
        IF v_res.alert_resolved THEN
            v_resolved := v_resolved + 1;
        END IF;
    END LOOP;

    RETURN QUERY SELECT v_checked, v_created, v_resolved;
END;
$$;

-- Trigger function for automatic post-sale / post-receipt low-stock evaluation
CREATE OR REPLACE FUNCTION trg_fn_check_low_stock_on_batch()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        PERFORM check_low_stock(OLD.medicine_id);
        RETURN OLD;
    ELSE
        PERFORM check_low_stock(NEW.medicine_id);
        IF TG_OP = 'UPDATE' AND OLD.medicine_id IS DISTINCT FROM NEW.medicine_id THEN
            PERFORM check_low_stock(OLD.medicine_id);
        END IF;
        RETURN NEW;
    END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_low_stock_after_batch_change ON batches;
CREATE TRIGGER trg_check_low_stock_after_batch_change
AFTER INSERT OR UPDATE OF current_quantity, is_active, expiry_date, medicine_id OR DELETE
ON batches
FOR EACH ROW
EXECUTE FUNCTION trg_fn_check_low_stock_on_batch();

-- Trigger function when medicine reorder_level or is_active changes
CREATE OR REPLACE FUNCTION trg_fn_check_low_stock_on_medicine()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
BEGIN
    PERFORM check_low_stock(NEW.id);
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_check_low_stock_after_medicine_change ON medicines;
CREATE TRIGGER trg_check_low_stock_after_medicine_change
AFTER UPDATE OF reorder_level, is_active
ON medicines
FOR EACH ROW
EXECUTE FUNCTION trg_fn_check_low_stock_on_medicine();

