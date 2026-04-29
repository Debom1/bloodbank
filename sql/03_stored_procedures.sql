-- ============================================================
--  BLOOD BANK & DONOR NETWORK MANAGER
--  File: 03_stored_procedures.sql  –  Stored Procedures & Functions
-- ============================================================

-- ============================================================
-- PROCEDURE 1: Register a new donor
-- ============================================================
CREATE OR REPLACE PROCEDURE sp_register_donor(
    p_full_name     VARCHAR,
    p_dob           DATE,
    p_gender        CHAR,
    p_blood_label   VARCHAR,   -- e.g. 'A+', 'O-'
    p_phone         VARCHAR,
    p_email         VARCHAR,
    p_address       TEXT,
    p_city          VARCHAR,
    p_weight_kg     NUMERIC
)
LANGUAGE plpgsql AS $$
DECLARE
    v_blood_type_id INT;
    v_abo           CHAR(2);
    v_rh            CHAR(1);
BEGIN
    -- Parse label like 'AB+' into abo='AB', rh='+'
    v_abo := TRIM(SUBSTRING(p_blood_label FROM 1 FOR LENGTH(p_blood_label)-1));
    v_rh  := RIGHT(p_blood_label, 1);

    SELECT blood_type_id INTO v_blood_type_id
    FROM   blood_type
    WHERE  abo_group = v_abo AND rh_factor = v_rh;

    IF v_blood_type_id IS NULL THEN
        RAISE EXCEPTION 'Invalid blood type label: %', p_blood_label;
    END IF;

    IF p_weight_kg < 50 THEN
        RAISE EXCEPTION 'Donor weight (% kg) must be at least 50 kg.', p_weight_kg;
    END IF;

    IF p_dob > CURRENT_DATE - INTERVAL '18 years' THEN
        RAISE EXCEPTION 'Donor must be at least 18 years old.';
    END IF;

    INSERT INTO donor (full_name, dob, gender, blood_type_id,
                       phone, email, address, city, weight_kg)
    VALUES (p_full_name, p_dob, p_gender, v_blood_type_id,
            p_phone, p_email, p_address, p_city, p_weight_kg);

    RAISE NOTICE 'Donor "%" registered successfully.', p_full_name;
END;
$$;


-- ============================================================
-- PROCEDURE 2: Record a blood donation and create blood units
-- ============================================================
CREATE OR REPLACE PROCEDURE sp_record_donation(
    p_donor_id      INT,
    p_hospital_id   INT,
    p_staff_id      INT,
    p_volume_ml     NUMERIC,
    p_hemoglobin    NUMERIC,
    p_blood_pressure VARCHAR,
    p_component     VARCHAR     DEFAULT 'Whole Blood'
)
LANGUAGE plpgsql AS $$
DECLARE
    v_donation_id   INT;
    v_blood_type_id INT;
    v_bag_serial    VARCHAR;
    v_eligible      BOOLEAN;
BEGIN
    -- Check eligibility
    SELECT is_eligible, blood_type_id
    INTO   v_eligible, v_blood_type_id
    FROM   donor WHERE donor_id = p_donor_id;

    IF NOT v_eligible THEN
        RAISE EXCEPTION 'Donor % is not currently eligible to donate.', p_donor_id;
    END IF;

    IF p_hemoglobin < 12.5 THEN
        RAISE EXCEPTION 'Hemoglobin level (% g/dL) is below minimum threshold of 12.5.', p_hemoglobin;
    END IF;

    -- Insert donation record
    INSERT INTO donation (donor_id, staff_id, hospital_id,
                          volume_ml, hemoglobin_g, blood_pressure)
    VALUES (p_donor_id, p_staff_id, p_hospital_id,
            p_volume_ml, p_hemoglobin, p_blood_pressure)
    RETURNING donation_id INTO v_donation_id;

    -- Generate unique bag serial number
    v_bag_serial := 'BAG-' || TO_CHAR(NOW(), 'YYYYMMDD') || '-' || v_donation_id;

    -- Create blood unit (expiry date set by trigger fn_set_unit_expiry)
    INSERT INTO blood_unit (donation_id, blood_type_id, hospital_id,
                             component, volume_ml, collected_on, bag_serial)
    VALUES (v_donation_id, v_blood_type_id, p_hospital_id,
            p_component, p_volume_ml, CURRENT_DATE, v_bag_serial);

    RAISE NOTICE 'Donation recorded. Donation ID: %. Bag Serial: %.',
                 v_donation_id, v_bag_serial;
END;
$$;


-- ============================================================
-- PROCEDURE 3: Create a blood request and auto-match available units
-- ============================================================
CREATE OR REPLACE PROCEDURE sp_request_blood(
    p_patient_id    INT,
    p_hospital_id   INT,
    p_staff_id      INT,
    p_blood_label   VARCHAR,   -- e.g. 'B+'
    p_component     VARCHAR,
    p_units_needed  INT,
    p_urgency       VARCHAR    DEFAULT 'Normal'
)
LANGUAGE plpgsql AS $$
DECLARE
    v_request_id    INT;
    v_blood_type_id INT;
    v_abo           CHAR(2);
    v_rh            CHAR(1);
    v_unit          RECORD;
    v_matched       INT := 0;
BEGIN
    v_abo := TRIM(SUBSTRING(p_blood_label FROM 1 FOR LENGTH(p_blood_label)-1));
    v_rh  := RIGHT(p_blood_label, 1);

    SELECT blood_type_id INTO v_blood_type_id
    FROM   blood_type WHERE abo_group = v_abo AND rh_factor = v_rh;

    -- Insert request
    INSERT INTO blood_request (patient_id, hospital_id, requested_by,
                                blood_type_id, component, units_needed, urgency)
    VALUES (p_patient_id, p_hospital_id, p_staff_id,
            v_blood_type_id, p_component, p_units_needed, p_urgency)
    RETURNING request_id INTO v_request_id;

    RAISE NOTICE 'Request % created (urgency: %). Attempting auto-match...',
                 v_request_id, p_urgency;

    -- Auto-match compatible available units (ordered by earliest expiry first)
    FOR v_unit IN
        SELECT bu.unit_id
        FROM   blood_unit  bu
        JOIN   blood_compatibility bc
               ON bc.donor_type_id     = bu.blood_type_id
              AND bc.recipient_type_id = v_blood_type_id
        WHERE  bu.status     = 'Available'
          AND  bu.component  = p_component
          AND  bu.hospital_id = p_hospital_id
          AND  bu.expiry_date >= CURRENT_DATE
        ORDER  BY bu.expiry_date ASC   -- use soonest-to-expire first
        LIMIT  p_units_needed
    LOOP
        -- Reserve the unit
        UPDATE blood_unit SET status = 'Reserved' WHERE unit_id = v_unit.unit_id;
        v_matched := v_matched + 1;
    END LOOP;

    IF v_matched = 0 THEN
        RAISE NOTICE '⚠ No compatible units available for request %. Manual intervention needed.',
                     v_request_id;
    ELSIF v_matched < p_units_needed THEN
        RAISE NOTICE 'Partial match: % of % units reserved for request %.',
                     v_matched, p_units_needed, v_request_id;
    ELSE
        RAISE NOTICE '✓ All % units reserved for request %.', p_units_needed, v_request_id;
    END IF;
END;
$$;


-- ============================================================
-- PROCEDURE 4: Record a transfusion
-- ============================================================
CREATE OR REPLACE PROCEDURE sp_record_transfusion(
    p_request_id    INT,
    p_unit_id       INT,
    p_staff_id      INT,
    p_reaction      VARCHAR     DEFAULT 'None',
    p_notes         TEXT        DEFAULT NULL
)
LANGUAGE plpgsql AS $$
DECLARE
    v_unit_status   VARCHAR;
BEGIN
    SELECT status INTO v_unit_status FROM blood_unit WHERE unit_id = p_unit_id;

    IF v_unit_status NOT IN ('Available','Reserved') THEN
        RAISE EXCEPTION 'Unit % has status "%" and cannot be transfused.',
                        p_unit_id, v_unit_status;
    END IF;

    INSERT INTO transfusion_record
        (request_id, unit_id, administered_by, reaction, notes)
    VALUES
        (p_request_id, p_unit_id, p_staff_id, p_reaction, p_notes);

    -- Trigger fn_post_transfusion handles marking unit as 'Used'
    -- and updating request status automatically.
    RAISE NOTICE 'Transfusion recorded. Unit % → Request %.', p_unit_id, p_request_id;
END;
$$;


-- ============================================================
-- PROCEDURE 5: Discard expired/damaged units (batch cleanup)
-- ============================================================
CREATE OR REPLACE PROCEDURE sp_discard_expired_units(
    p_hospital_id   INT DEFAULT NULL   -- NULL = all hospitals
)
LANGUAGE plpgsql AS $$
DECLARE
    v_count INT;
BEGIN
    UPDATE blood_unit
    SET    status = 'Discarded'
    WHERE  expiry_date < CURRENT_DATE
      AND  status IN ('Available','Expired')
      AND  (p_hospital_id IS NULL OR hospital_id = p_hospital_id);

    GET DIAGNOSTICS v_count = ROW_COUNT;
    RAISE NOTICE '% expired unit(s) marked as Discarded.', v_count;
END;
$$;


-- ============================================================
-- FUNCTION 1: Get available units summary by blood type
-- ============================================================
CREATE OR REPLACE FUNCTION fn_stock_summary(p_hospital_id INT DEFAULT NULL)
RETURNS TABLE (
    blood_type      VARCHAR,
    component       VARCHAR,
    available_units BIGINT,
    earliest_expiry DATE,
    latest_expiry   DATE
)
LANGUAGE sql AS $$
    SELECT  bt.full_label,
            bu.component,
            COUNT(*)            AS available_units,
            MIN(bu.expiry_date) AS earliest_expiry,
            MAX(bu.expiry_date) AS latest_expiry
    FROM    blood_unit bu
    JOIN    blood_type bt ON bt.blood_type_id = bu.blood_type_id
    WHERE   bu.status = 'Available'
      AND   (p_hospital_id IS NULL OR bu.hospital_id = p_hospital_id)
    GROUP BY bt.full_label, bu.component
    ORDER BY bt.full_label, bu.component;
$$;


-- ============================================================
-- FUNCTION 2: Check if a donor is eligible and when they can next donate
-- ============================================================
CREATE OR REPLACE FUNCTION fn_donor_eligibility(p_donor_id INT)
RETURNS TABLE (
    donor_name          VARCHAR,
    blood_type          VARCHAR,
    is_eligible         BOOLEAN,
    last_donation_date  DATE,
    next_eligible_date  DATE
)
LANGUAGE sql AS $$
    SELECT  d.full_name,
            bt.full_label,
            d.is_eligible,
            d.last_donation,
            CASE
                WHEN d.last_donation IS NULL THEN CURRENT_DATE
                ELSE d.last_donation + INTERVAL '56 days'
            END::DATE AS next_eligible_date
    FROM    donor d
    JOIN    blood_type bt ON bt.blood_type_id = d.blood_type_id
    WHERE   d.donor_id = p_donor_id;
$$;
