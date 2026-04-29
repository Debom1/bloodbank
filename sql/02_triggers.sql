-- ============================================================
--  BLOOD BANK & DONOR NETWORK MANAGER
--  File: 02_triggers.sql  –  All Triggers
-- ============================================================

-- ============================================================
-- TRIGGER 1: Auto-set blood unit expiry date based on component
-- ============================================================
CREATE OR REPLACE FUNCTION fn_set_unit_expiry()
RETURNS TRIGGER AS $$
BEGIN
    NEW.expiry_date := CASE NEW.component
        WHEN 'Whole Blood'      THEN NEW.collected_on + INTERVAL '35 days'
        WHEN 'RBC'              THEN NEW.collected_on + INTERVAL '42 days'
        WHEN 'Plasma'           THEN NEW.collected_on + INTERVAL '365 days'
        WHEN 'Platelets'        THEN NEW.collected_on + INTERVAL '5 days'
        WHEN 'Cryoprecipitate'  THEN NEW.collected_on + INTERVAL '365 days'
        ELSE                         NEW.collected_on + INTERVAL '35 days'
    END;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_set_unit_expiry
BEFORE INSERT ON blood_unit
FOR EACH ROW EXECUTE FUNCTION fn_set_unit_expiry();


-- ============================================================
-- TRIGGER 2: Auto-expire blood units whose date has passed
--            (runs on every SELECT via a scheduled approach;
--             here we fire it on any INSERT/UPDATE to blood_unit)
-- ============================================================
CREATE OR REPLACE FUNCTION fn_expire_old_units()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE blood_unit
    SET    status = 'Expired'
    WHERE  expiry_date < CURRENT_DATE
      AND  status = 'Available';
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_expire_old_units
AFTER INSERT OR UPDATE ON blood_unit
FOR EACH STATEMENT EXECUTE FUNCTION fn_expire_old_units();


-- ============================================================
-- TRIGGER 3: Update donor's last_donation date and enforce
--            56-day gap between donations
-- ============================================================
CREATE OR REPLACE FUNCTION fn_update_donor_after_donation()
RETURNS TRIGGER AS $$
DECLARE
    v_last_donation DATE;
BEGIN
    SELECT last_donation INTO v_last_donation
    FROM   donor
    WHERE  donor_id = NEW.donor_id;

    IF v_last_donation IS NOT NULL
       AND NEW.donation_date < v_last_donation + INTERVAL '56 days' THEN
        RAISE EXCEPTION
            'Donor % donated on %. Next eligible date: %',
            NEW.donor_id,
            v_last_donation,
            (v_last_donation + INTERVAL '56 days')::DATE;
    END IF;

    UPDATE donor
    SET    last_donation = NEW.donation_date,
           is_eligible   = FALSE          -- re-enabled by scheduler after 56 days
    WHERE  donor_id = NEW.donor_id;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_update_donor_after_donation
AFTER INSERT ON donation
FOR EACH ROW EXECUTE FUNCTION fn_update_donor_after_donation();


-- ============================================================
-- TRIGGER 4: Re-enable donor eligibility after 56 days
--            (called via pg_cron or a periodic job; simulated
--             here as an AFTER UPDATE trigger on donor)
-- ============================================================
CREATE OR REPLACE FUNCTION fn_reenable_donor_eligibility()
RETURNS TRIGGER AS $$
BEGIN
    UPDATE donor
    SET    is_eligible = TRUE
    WHERE  last_donation IS NOT NULL
      AND  last_donation + INTERVAL '56 days' <= CURRENT_DATE
      AND  is_eligible = FALSE;
    RETURN NULL;
END;
$$ LANGUAGE plpgsql;

-- Fire on any update to donor table (simulates daily cron check)
CREATE TRIGGER trg_reenable_eligibility
AFTER UPDATE ON donor
FOR EACH STATEMENT EXECUTE FUNCTION fn_reenable_donor_eligibility();


-- ============================================================
-- TRIGGER 5: Mark blood_unit as 'Used' when transfused,
--            and update request status automatically
-- ============================================================
CREATE OR REPLACE FUNCTION fn_post_transfusion()
RETURNS TRIGGER AS $$
DECLARE
    v_units_needed  INT;
    v_units_given   INT;
BEGIN
    -- Mark the unit as used
    UPDATE blood_unit
    SET    status = 'Used'
    WHERE  unit_id = NEW.unit_id;

    -- Check how many units have been fulfilled for this request
    SELECT r.units_needed,
           COUNT(t.transfusion_id)
    INTO   v_units_needed, v_units_given
    FROM   blood_request r
    LEFT JOIN transfusion_record t ON t.request_id = r.request_id
    WHERE  r.request_id = NEW.request_id
    GROUP BY r.units_needed;

    -- Update request status
    IF v_units_given >= v_units_needed THEN
        UPDATE blood_request
        SET    status       = 'Fulfilled',
               fulfilled_on = NOW()
        WHERE  request_id  = NEW.request_id;
    ELSE
        UPDATE blood_request
        SET    status = 'Partially Fulfilled'
        WHERE  request_id = NEW.request_id;
    END IF;

    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_post_transfusion
AFTER INSERT ON transfusion_record
FOR EACH ROW EXECUTE FUNCTION fn_post_transfusion();


-- ============================================================
-- TRIGGER 6: Audit log – track all INSERT/UPDATE/DELETE on
--            critical tables (blood_unit, blood_request, donation)
-- ============================================================
CREATE OR REPLACE FUNCTION fn_audit_log()
RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        INSERT INTO audit_log (table_name, operation, record_id, old_values)
        VALUES (TG_TABLE_NAME, 'DELETE', ROW(OLD)::TEXT);
        RETURN OLD;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO audit_log (table_name, operation, old_values, new_values)
        VALUES (TG_TABLE_NAME, 'UPDATE', ROW(OLD)::TEXT, ROW(NEW)::TEXT);
        RETURN NEW;
    ELSE
        INSERT INTO audit_log (table_name, operation, new_values)
        VALUES (TG_TABLE_NAME, 'INSERT', ROW(NEW)::TEXT);
        RETURN NEW;
    END IF;
END;
$$ LANGUAGE plpgsql;

-- Apply audit trigger to critical tables
CREATE TRIGGER trg_audit_blood_unit
AFTER INSERT OR UPDATE OR DELETE ON blood_unit
FOR EACH ROW EXECUTE FUNCTION fn_audit_log();

CREATE TRIGGER trg_audit_donation
AFTER INSERT OR UPDATE OR DELETE ON donation
FOR EACH ROW EXECUTE FUNCTION fn_audit_log();

CREATE TRIGGER trg_audit_blood_request
AFTER INSERT OR UPDATE OR DELETE ON blood_request
FOR EACH ROW EXECUTE FUNCTION fn_audit_log();


-- ============================================================
-- TRIGGER 7: Alert when stock of any blood type drops below 5 units
--            (raises a NOTICE – in production, integrate with pg_notify)
-- ============================================================
CREATE OR REPLACE FUNCTION fn_low_stock_alert()
RETURNS TRIGGER AS $$
DECLARE
    v_count     INT;
    v_label     VARCHAR;
BEGIN
    SELECT COUNT(*), bt.full_label
    INTO   v_count, v_label
    FROM   blood_unit bu
    JOIN   blood_type bt ON bt.blood_type_id = bu.blood_type_id
    WHERE  bu.blood_type_id = NEW.blood_type_id
      AND  bu.status        = 'Available'
    GROUP BY bt.full_label;

    IF v_count < 5 THEN
        RAISE NOTICE '⚠ LOW STOCK ALERT: Blood type % has only % unit(s) available!',
                     v_label, COALESCE(v_count, 0);
        -- In production: PERFORM pg_notify('low_stock', json_build_object(
        --     'blood_type', v_label, 'count', v_count)::text);
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_low_stock_alert
AFTER UPDATE ON blood_unit
FOR EACH ROW
WHEN (OLD.status = 'Available' AND NEW.status <> 'Available')
EXECUTE FUNCTION fn_low_stock_alert();
