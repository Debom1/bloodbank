-- ============================================================
--  BLOOD BANK & DONOR NETWORK MANAGER
--  Database: PostgreSQL 15+ / MySQL 8+
--  File: 01_schema.sql  –  Table Definitions
-- ============================================================

-- Drop in reverse dependency order (safe re-run)
DROP TABLE IF EXISTS audit_log          CASCADE;
DROP TABLE IF EXISTS transfusion_record CASCADE;
DROP TABLE IF EXISTS blood_request      CASCADE;
DROP TABLE IF EXISTS blood_unit         CASCADE;
DROP TABLE IF EXISTS donation           CASCADE;
DROP TABLE IF EXISTS donor              CASCADE;
DROP TABLE IF EXISTS patient            CASCADE;
DROP TABLE IF EXISTS hospital           CASCADE;
DROP TABLE IF EXISTS blood_type         CASCADE;
DROP TABLE IF EXISTS staff              CASCADE;

-- ------------------------------------------------------------
-- BLOOD_TYPE  (lookup table)
-- ------------------------------------------------------------
CREATE TABLE blood_type (
    blood_type_id   SERIAL          PRIMARY KEY,
    abo_group       CHAR(2)         NOT NULL,   -- A, B, AB, O
    rh_factor       CHAR(1)         NOT NULL,   -- + or -
    full_label      VARCHAR(5)      GENERATED ALWAYS AS (abo_group || rh_factor) STORED,
    UNIQUE (abo_group, rh_factor)
);

INSERT INTO blood_type (abo_group, rh_factor) VALUES
    ('A','+'),(  'A','-'),('B','+'),(  'B','-'),
    ('AB','+'),(  'AB','-'),('O','+'),(  'O','-');

-- Compatibility matrix (which donor type can give to which recipient)
CREATE TABLE blood_compatibility (
    donor_type_id       INT  REFERENCES blood_type(blood_type_id),
    recipient_type_id   INT  REFERENCES blood_type(blood_type_id),
    PRIMARY KEY (donor_type_id, recipient_type_id)
);

-- Standard ABO/Rh compatibility rules
-- (O- is universal donor; AB+ is universal recipient)
INSERT INTO blood_compatibility (donor_type_id, recipient_type_id)
SELECT d.blood_type_id, r.blood_type_id
FROM   blood_type d, blood_type r
WHERE
  -- O- can donate to everyone
  (d.abo_group = 'O'  AND d.rh_factor = '-')
  OR
  -- O+ can donate to all Rh+ recipients
  (d.abo_group = 'O'  AND d.rh_factor = '+' AND r.rh_factor = '+')
  OR
  -- Same ABO group, Rh- donor → Rh+ or Rh- recipient
  (d.abo_group = r.abo_group AND d.rh_factor = '-')
  OR
  -- Same ABO group, same Rh
  (d.abo_group = r.abo_group AND d.rh_factor = r.rh_factor)
  OR
  -- AB+ receives from all Rh+ same or compatible
  (r.abo_group = 'AB' AND r.rh_factor = '+');

-- ------------------------------------------------------------
-- HOSPITAL
-- ------------------------------------------------------------
CREATE TABLE hospital (
    hospital_id     SERIAL          PRIMARY KEY,
    name            VARCHAR(150)    NOT NULL,
    city            VARCHAR(100)    NOT NULL,
    state           VARCHAR(100)    NOT NULL DEFAULT 'Uttar Pradesh',
    contact_phone   VARCHAR(20),
    contact_email   VARCHAR(120),
    is_active       BOOLEAN         NOT NULL DEFAULT TRUE,
    created_at      TIMESTAMP       NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- STAFF  (blood bank employees)
-- ------------------------------------------------------------
CREATE TABLE staff (
    staff_id        SERIAL          PRIMARY KEY,
    full_name       VARCHAR(150)    NOT NULL,
    role            VARCHAR(50)     NOT NULL
                        CHECK (role IN ('Admin','Technician','Doctor','Nurse','Receptionist')),
    email           VARCHAR(120)    UNIQUE NOT NULL,
    phone           VARCHAR(20),
    hospital_id     INT             REFERENCES hospital(hospital_id),
    hired_on        DATE            NOT NULL DEFAULT CURRENT_DATE,
    is_active       BOOLEAN         NOT NULL DEFAULT TRUE
);

-- ------------------------------------------------------------
-- DONOR
-- ------------------------------------------------------------
CREATE TABLE donor (
    donor_id        SERIAL          PRIMARY KEY,
    full_name       VARCHAR(150)    NOT NULL,
    dob             DATE            NOT NULL,
    gender          CHAR(1)         CHECK (gender IN ('M','F','O')),
    blood_type_id   INT             NOT NULL REFERENCES blood_type(blood_type_id),
    phone           VARCHAR(20)     UNIQUE NOT NULL,
    email           VARCHAR(120),
    address         TEXT,
    city            VARCHAR(100),
    state           VARCHAR(100)    DEFAULT 'Uttar Pradesh',
    weight_kg       NUMERIC(5,2),               -- must be ≥ 50 kg to donate
    is_eligible     BOOLEAN         NOT NULL DEFAULT TRUE,
    last_donation   DATE,                       -- updated by trigger
    registered_at   TIMESTAMP       NOT NULL DEFAULT NOW(),
    CONSTRAINT chk_donor_age CHECK (dob <= CURRENT_DATE - INTERVAL '18 years')
);

-- ------------------------------------------------------------
-- DONATION  (each blood donation event)
-- ------------------------------------------------------------
CREATE TABLE donation (
    donation_id     SERIAL          PRIMARY KEY,
    donor_id        INT             NOT NULL REFERENCES donor(donor_id),
    staff_id        INT             REFERENCES staff(staff_id),
    hospital_id     INT             NOT NULL REFERENCES hospital(hospital_id),
    donation_date   DATE            NOT NULL DEFAULT CURRENT_DATE,
    volume_ml       NUMERIC(6,2)    NOT NULL DEFAULT 450
                        CHECK (volume_ml BETWEEN 350 AND 550),
    hemoglobin_g    NUMERIC(4,2),               -- Hb level at time of donation
    blood_pressure  VARCHAR(20),                -- e.g. '120/80'
    passed_screening BOOLEAN        NOT NULL DEFAULT TRUE,
    notes           TEXT,
    created_at      TIMESTAMP       NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- BLOOD_UNIT  (individual stored bags)
-- ------------------------------------------------------------
CREATE TABLE blood_unit (
    unit_id         SERIAL          PRIMARY KEY,
    donation_id     INT             NOT NULL REFERENCES donation(donation_id),
    blood_type_id   INT             NOT NULL REFERENCES blood_type(blood_type_id),
    hospital_id     INT             NOT NULL REFERENCES hospital(hospital_id),
    component       VARCHAR(30)     NOT NULL DEFAULT 'Whole Blood'
                        CHECK (component IN ('Whole Blood','RBC','Plasma','Platelets','Cryoprecipitate')),
    volume_ml       NUMERIC(6,2)    NOT NULL,
    collected_on    DATE            NOT NULL DEFAULT CURRENT_DATE,
    expiry_date     DATE            NOT NULL,   -- set by trigger based on component
    status          VARCHAR(20)     NOT NULL DEFAULT 'Available'
                        CHECK (status IN ('Available','Reserved','Used','Expired','Discarded')),
    storage_temp_c  NUMERIC(4,1),               -- temperature in Celsius
    bag_serial      VARCHAR(50)     UNIQUE NOT NULL,
    created_at      TIMESTAMP       NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- PATIENT
-- ------------------------------------------------------------
CREATE TABLE patient (
    patient_id      SERIAL          PRIMARY KEY,
    full_name       VARCHAR(150)    NOT NULL,
    dob             DATE,
    gender          CHAR(1)         CHECK (gender IN ('M','F','O')),
    blood_type_id   INT             REFERENCES blood_type(blood_type_id),
    phone           VARCHAR(20),
    hospital_id     INT             REFERENCES hospital(hospital_id),
    admitted_on     DATE,
    diagnosis       TEXT,
    created_at      TIMESTAMP       NOT NULL DEFAULT NOW()
);

-- ------------------------------------------------------------
-- BLOOD_REQUEST  (hospital requests a unit)
-- ------------------------------------------------------------
CREATE TABLE blood_request (
    request_id      SERIAL          PRIMARY KEY,
    patient_id      INT             NOT NULL REFERENCES patient(patient_id),
    hospital_id     INT             NOT NULL REFERENCES hospital(hospital_id),
    requested_by    INT             REFERENCES staff(staff_id),
    blood_type_id   INT             NOT NULL REFERENCES blood_type(blood_type_id),
    component       VARCHAR(30)     NOT NULL DEFAULT 'Whole Blood',
    units_needed    INT             NOT NULL DEFAULT 1 CHECK (units_needed > 0),
    urgency         VARCHAR(10)     NOT NULL DEFAULT 'Normal'
                        CHECK (urgency IN ('Critical','Urgent','Normal')),
    request_date    TIMESTAMP       NOT NULL DEFAULT NOW(),
    status          VARCHAR(20)     NOT NULL DEFAULT 'Pending'
                        CHECK (status IN ('Pending','Fulfilled','Partially Fulfilled','Cancelled')),
    fulfilled_on    TIMESTAMP,
    notes           TEXT
);

-- ------------------------------------------------------------
-- TRANSFUSION_RECORD  (blood unit assigned to a request)
-- ------------------------------------------------------------
CREATE TABLE transfusion_record (
    transfusion_id  SERIAL          PRIMARY KEY,
    request_id      INT             NOT NULL REFERENCES blood_request(request_id),
    unit_id         INT             NOT NULL REFERENCES blood_unit(unit_id),
    administered_by INT             REFERENCES staff(staff_id),
    transfused_on   TIMESTAMP       NOT NULL DEFAULT NOW(),
    reaction        VARCHAR(20)     DEFAULT 'None'
                        CHECK (reaction IN ('None','Mild','Moderate','Severe')),
    notes           TEXT,
    UNIQUE (unit_id)    -- one unit can only be transfused once
);

-- ------------------------------------------------------------
-- AUDIT_LOG  (immutable change log, populated by triggers)
-- ------------------------------------------------------------
CREATE TABLE audit_log (
    log_id          SERIAL          PRIMARY KEY,
    table_name      VARCHAR(60)     NOT NULL,
    operation       VARCHAR(10)     NOT NULL,   -- INSERT / UPDATE / DELETE
    record_id       INT,
    changed_by      VARCHAR(100),
    changed_at      TIMESTAMP       NOT NULL DEFAULT NOW(),
    old_values      TEXT,
    new_values      TEXT
);
