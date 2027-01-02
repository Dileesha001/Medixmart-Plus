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
            -- Update existing active alert in place only when content actually changed (avoids dead tuples & WAL bloat)
            UPDATE alerts
            SET severity = v_severity,
                title = v_title,
                message = v_message
            WHERE id = v_existing_alert_id
              AND (
                  severity IS DISTINCT FROM v_severity
                  OR title IS DISTINCT FROM v_title
                  OR message IS DISTINCT FROM v_message
              );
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

-- Set-based low-stock reconciliation for a batch of medicine IDs (used by statement-level triggers)
CREATE OR REPLACE FUNCTION check_low_stock_for_medicines(p_medicine_ids INT[])
RETURNS TABLE (
    medicines_checked INT,
    low_stock_alerts_created INT,
    low_stock_alerts_resolved INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    IF p_medicine_ids IS NULL OR cardinality(p_medicine_ids) = 0 THEN
        RETURN QUERY SELECT 0, 0, 0;
        RETURN;
    END IF;

    RETURN QUERY
    WITH target_meds AS (
        SELECT DISTINCT unnest(p_medicine_ids) AS id
    ),
    med_stock AS (
        SELECT
            m.id AS medicine_id,
            m.name AS med_name,
            m.strength AS med_strength,
            m.reorder_level,
            m.is_active,
            COALESCE(bs.available_stock, 0)::INT AS available_stock
        FROM target_meds tm
        JOIN medicines m ON m.id = tm.id
        LEFT JOIN (
            SELECT b.medicine_id, SUM(b.current_quantity)::INT AS available_stock
            FROM batches b
            WHERE b.medicine_id = ANY(p_medicine_ids)
              AND b.is_active = TRUE
              AND b.current_quantity > 0
              AND b.expiry_date >= CURRENT_DATE
            GROUP BY b.medicine_id
        ) bs ON bs.medicine_id = m.id
    ),
    existing_alerts AS (
        SELECT DISTINCT ON (a.reference_id)
            a.id,
            a.reference_id AS medicine_id,
            a.severity,
            a.title,
            a.message
        FROM alerts a
        WHERE a.reference_table = 'medicines'
          AND a.reference_id = ANY(p_medicine_ids)
          AND a.alert_type = 'low_stock'
          AND a.is_resolved = FALSE
        ORDER BY a.reference_id, a.created_at DESC, a.id DESC
    ),
    evaluated AS (
        SELECT
            ms.medicine_id,
            (ms.is_active = TRUE AND ms.available_stock <= ms.reorder_level) AS needs_alert,
            CASE WHEN ms.available_stock = 0 THEN 'danger' ELSE 'warning' END AS next_severity,
            CASE WHEN ms.available_stock = 0
                THEN LEFT('Out of Stock: ' || ms.med_name, 150)
                ELSE LEFT('Low Stock: ' || ms.med_name, 150)
            END AS next_title,
            ms.med_name ||
                CASE WHEN ms.med_strength IS NOT NULL AND ms.med_strength <> ''
                    THEN ' (' || ms.med_strength || ')'
                    ELSE ''
                END ||
                ' has ' || ms.available_stock || ' sellable unit(s) remaining (Reorder level: ' || ms.reorder_level || '). Replenishment required.' AS next_message,
            ea.id AS existing_alert_id,
            ea.severity AS existing_severity,
            ea.title AS existing_title,
            ea.message AS existing_message
        FROM med_stock ms
        LEFT JOIN existing_alerts ea ON ea.medicine_id = ms.medicine_id
    ),
    inserted AS (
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
            'low_stock',
            e.next_severity,
            e.next_title,
            e.next_message,
            'medicines',
            e.medicine_id,
            FALSE
        FROM evaluated e
        WHERE e.needs_alert = TRUE
          AND e.existing_alert_id IS NULL
        RETURNING reference_id
    ),
    updated AS (
        UPDATE alerts a
        SET severity = e.next_severity,
            title = e.next_title,
            message = e.next_message
        FROM evaluated e
        WHERE a.id = e.existing_alert_id
          AND e.needs_alert = TRUE
          AND (
              a.severity IS DISTINCT FROM e.next_severity
              OR a.title IS DISTINCT FROM e.next_title
              OR a.message IS DISTINCT FROM e.next_message
          )
        RETURNING a.id
    ),
    resolved AS (
        UPDATE alerts a
        SET is_resolved = TRUE,
            resolved_at = CURRENT_TIMESTAMP
        FROM evaluated e
        WHERE a.reference_table = 'medicines'
          AND a.reference_id = e.medicine_id
          AND a.alert_type = 'low_stock'
          AND a.is_resolved = FALSE
          AND e.needs_alert = FALSE
          AND e.existing_alert_id IS NOT NULL
        RETURNING a.reference_id
    )
    SELECT
        (SELECT COUNT(*)::INT FROM evaluated),
        (SELECT COUNT(*)::INT FROM inserted),
        (SELECT COUNT(DISTINCT reference_id)::INT FROM resolved);
END;
$$;

-- Full-catalog low-stock scan (set-based single pass across all medicines, batches, and active alerts)
CREATE OR REPLACE FUNCTION generate_low_stock_alerts()
RETURNS TABLE (
    medicines_checked INT,
    low_stock_alerts_created INT,
    low_stock_alerts_resolved INT
)
LANGUAGE plpgsql
AS $$
BEGIN
    RETURN QUERY
    WITH med_stock AS (
        SELECT
            m.id AS medicine_id,
            m.name AS med_name,
            m.strength AS med_strength,
            m.reorder_level,
            m.is_active,
            COALESCE(bs.available_stock, 0)::INT AS available_stock
        FROM medicines m
        LEFT JOIN (
            SELECT b.medicine_id, SUM(b.current_quantity)::INT AS available_stock
            FROM batches b
            WHERE b.is_active = TRUE
              AND b.current_quantity > 0
              AND b.expiry_date >= CURRENT_DATE
            GROUP BY b.medicine_id
        ) bs ON bs.medicine_id = m.id
    ),
    existing_alerts AS (
        SELECT DISTINCT ON (a.reference_id)
            a.id,
            a.reference_id AS medicine_id,
            a.severity,
            a.title,
            a.message
        FROM alerts a
        WHERE a.reference_table = 'medicines'
          AND a.alert_type = 'low_stock'
          AND a.is_resolved = FALSE
        ORDER BY a.reference_id, a.created_at DESC, a.id DESC
    ),
    evaluated AS (
        SELECT
            ms.medicine_id,
            (ms.is_active = TRUE AND ms.available_stock <= ms.reorder_level) AS needs_alert,
            CASE WHEN ms.available_stock = 0 THEN 'danger' ELSE 'warning' END AS next_severity,
            CASE WHEN ms.available_stock = 0
                THEN LEFT('Out of Stock: ' || ms.med_name, 150)
                ELSE LEFT('Low Stock: ' || ms.med_name, 150)
            END AS next_title,
            ms.med_name ||
                CASE WHEN ms.med_strength IS NOT NULL AND ms.med_strength <> ''
                    THEN ' (' || ms.med_strength || ')'
                    ELSE ''
                END ||
                ' has ' || ms.available_stock || ' sellable unit(s) remaining (Reorder level: ' || ms.reorder_level || '). Replenishment required.' AS next_message,
            ea.id AS existing_alert_id,
            ea.severity AS existing_severity,
            ea.title AS existing_title,
            ea.message AS existing_message
        FROM med_stock ms
        LEFT JOIN existing_alerts ea ON ea.medicine_id = ms.medicine_id
    ),
    inserted AS (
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
            'low_stock',
            e.next_severity,
            e.next_title,
            e.next_message,
            'medicines',
            e.medicine_id,
            FALSE
        FROM evaluated e
        WHERE e.needs_alert = TRUE
          AND e.existing_alert_id IS NULL
        RETURNING reference_id
    ),
    updated AS (
        UPDATE alerts a
        SET severity = e.next_severity,
            title = e.next_title,
            message = e.next_message
        FROM evaluated e
        WHERE a.id = e.existing_alert_id
          AND e.needs_alert = TRUE
          AND (
              a.severity IS DISTINCT FROM e.next_severity
              OR a.title IS DISTINCT FROM e.next_title
              OR a.message IS DISTINCT FROM e.next_message
          )
        RETURNING a.id
    ),
    resolved AS (
        UPDATE alerts a
        SET is_resolved = TRUE,
            resolved_at = CURRENT_TIMESTAMP
        FROM evaluated e
        WHERE a.reference_table = 'medicines'
          AND a.reference_id = e.medicine_id
          AND a.alert_type = 'low_stock'
          AND a.is_resolved = FALSE
          AND e.needs_alert = FALSE
          AND e.existing_alert_id IS NOT NULL
        RETURNING a.reference_id
    )
    SELECT
        (SELECT COUNT(*)::INT FROM evaluated),
        (SELECT COUNT(*)::INT FROM inserted),
        (SELECT COUNT(DISTINCT reference_id)::INT FROM resolved);
END;
$$;

-- Statement-level trigger functions for automatic post-sale / post-receipt low-stock evaluation.
-- Evaluates each distinct affected medicine_id once per SQL statement using set-based reconciliation.
CREATE OR REPLACE FUNCTION trg_fn_check_low_stock_on_batch_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_med_ids INT[];
BEGIN
    SELECT ARRAY(SELECT DISTINCT medicine_id FROM new_rows) INTO v_med_ids;
    IF cardinality(v_med_ids) > 0 THEN
        PERFORM check_low_stock_for_medicines(v_med_ids);
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION trg_fn_check_low_stock_on_batch_update()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_med_ids INT[];
BEGIN
    SELECT ARRAY(
        SELECT DISTINCT med_id
        FROM (
            SELECT n.medicine_id AS med_id
            FROM new_rows n
            JOIN old_rows o ON o.id = n.id
            WHERE o.current_quantity IS DISTINCT FROM n.current_quantity
               OR o.is_active IS DISTINCT FROM n.is_active
               OR o.expiry_date IS DISTINCT FROM n.expiry_date
               OR o.medicine_id IS DISTINCT FROM n.medicine_id
            UNION
            SELECT o.medicine_id AS med_id
            FROM old_rows o
            JOIN new_rows n ON n.id = o.id
            WHERE o.medicine_id IS DISTINCT FROM n.medicine_id
        ) affected
    ) INTO v_med_ids;

    IF cardinality(v_med_ids) > 0 THEN
        PERFORM check_low_stock_for_medicines(v_med_ids);
    END IF;
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION trg_fn_check_low_stock_on_batch_delete()
RETURNS TRIGGER
LANGUAGE plpgsql
AS $$
DECLARE
    v_med_ids INT[];
BEGIN
    SELECT ARRAY(SELECT DISTINCT medicine_id FROM old_rows) INTO v_med_ids;
    IF cardinality(v_med_ids) > 0 THEN
        PERFORM check_low_stock_for_medicines(v_med_ids);
    END IF;
    RETURN NULL;
END;
$$;

-- Drop legacy row-level trigger and install statement-level transition-table triggers
DROP TRIGGER IF EXISTS trg_check_low_stock_after_batch_change ON batches;
DROP TRIGGER IF EXISTS trg_check_low_stock_after_batch_insert ON batches;
DROP TRIGGER IF EXISTS trg_check_low_stock_after_batch_update ON batches;
DROP TRIGGER IF EXISTS trg_check_low_stock_after_batch_delete ON batches;

CREATE TRIGGER trg_check_low_stock_after_batch_insert
AFTER INSERT ON batches
REFERENCING NEW TABLE AS new_rows
FOR EACH STATEMENT
EXECUTE FUNCTION trg_fn_check_low_stock_on_batch_insert();

CREATE TRIGGER trg_check_low_stock_after_batch_update
AFTER UPDATE ON batches
REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows
FOR EACH STATEMENT
EXECUTE FUNCTION trg_fn_check_low_stock_on_batch_update();

CREATE TRIGGER trg_check_low_stock_after_batch_delete
AFTER DELETE ON batches
REFERENCING OLD TABLE AS old_rows
FOR EACH STATEMENT
EXECUTE FUNCTION trg_fn_check_low_stock_on_batch_delete();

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
WHEN (OLD.reorder_level IS DISTINCT FROM NEW.reorder_level OR OLD.is_active IS DISTINCT FROM NEW.is_active)
EXECUTE FUNCTION trg_fn_check_low_stock_on_medicine();

