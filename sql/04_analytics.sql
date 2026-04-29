-- ============================================================
--  BLOOD BANK & DONOR NETWORK MANAGER
--  File: 04_analytics.sql  –  Analytical & Reporting Queries
-- ============================================================

-- ============================================================
-- QUERY 1: Real-time inventory dashboard
--          Shows current stock levels with expiry urgency
-- ============================================================
SELECT
    bt.full_label                           AS blood_type,
    bu.component,
    COUNT(*)                                AS total_available,
    COUNT(*) FILTER (
        WHERE bu.expiry_date <= CURRENT_DATE + 7
    )                                       AS expiring_in_7_days,
    MIN(bu.expiry_date)                     AS nearest_expiry,
    SUM(bu.volume_ml)                       AS total_volume_ml,
    ROUND(SUM(bu.volume_ml) / 1000.0, 2)   AS total_volume_litres
FROM   blood_unit bu
JOIN   blood_type bt ON bt.blood_type_id = bu.blood_type_id
WHERE  bu.status = 'Available'
GROUP BY bt.full_label, bu.component
ORDER BY total_available ASC;  -- lowest stock first (critical first)


-- ============================================================
-- QUERY 2: Donation trend by month (last 12 months)
--          Window function: running total
-- ============================================================
SELECT
    TO_CHAR(donation_date, 'YYYY-MM')   AS month,
    COUNT(*)                            AS donations_this_month,
    SUM(COUNT(*)) OVER (
        ORDER BY TO_CHAR(donation_date, 'YYYY-MM')
        ROWS BETWEEN UNBOUNDED PRECEDING AND CURRENT ROW
    )                                   AS running_total
FROM   donation
WHERE  donation_date >= CURRENT_DATE - INTERVAL '12 months'
GROUP BY month
ORDER BY month;


-- ============================================================
-- QUERY 3: Top 10 donors by lifetime donation volume
-- ============================================================
SELECT
    d.donor_id,
    d.full_name,
    bt.full_label                   AS blood_type,
    COUNT(don.donation_id)          AS total_donations,
    SUM(don.volume_ml)              AS total_ml_donated,
    MIN(don.donation_date)          AS first_donation,
    MAX(don.donation_date)          AS last_donation,
    RANK() OVER (
        ORDER BY SUM(don.volume_ml) DESC
    )                               AS donor_rank
FROM   donor d
JOIN   donation don  ON don.donor_id     = d.donor_id
JOIN   blood_type bt ON bt.blood_type_id = d.blood_type_id
WHERE  don.passed_screening = TRUE
GROUP BY d.donor_id, d.full_name, bt.full_label
ORDER BY total_ml_donated DESC
LIMIT 10;


-- ============================================================
-- QUERY 4: Blood type demand analysis
--          Compare requests vs. donations per blood type
-- ============================================================
WITH requests AS (
    SELECT blood_type_id, COUNT(*) AS total_requested
    FROM   blood_request
    WHERE  request_date >= CURRENT_DATE - INTERVAL '6 months'
    GROUP BY blood_type_id
),
donations AS (
    SELECT d.blood_type_id, COUNT(*) AS total_donated
    FROM   donation don
    JOIN   donor d ON d.donor_id = don.donor_id
    WHERE  don.donation_date >= CURRENT_DATE - INTERVAL '6 months'
    GROUP BY d.blood_type_id
)
SELECT
    bt.full_label                                       AS blood_type,
    COALESCE(d.total_donated, 0)                        AS donated,
    COALESCE(r.total_requested, 0)                      AS requested,
    COALESCE(r.total_requested, 0) - COALESCE(d.total_donated, 0) AS deficit,
    CASE
        WHEN COALESCE(r.total_requested, 0) > COALESCE(d.total_donated, 0)
        THEN '⚠ SHORTAGE'
        ELSE '✓ Sufficient'
    END                                                 AS status
FROM   blood_type bt
LEFT JOIN requests  r ON r.blood_type_id = bt.blood_type_id
LEFT JOIN donations d ON d.blood_type_id = bt.blood_type_id
ORDER BY deficit DESC;


-- ============================================================
-- QUERY 5: Donor geography – donation heatmap by city
-- ============================================================
SELECT
    d.city,
    d.state,
    COUNT(DISTINCT d.donor_id)          AS registered_donors,
    COUNT(don.donation_id)              AS total_donations,
    ROUND(
        COUNT(don.donation_id)::NUMERIC /
        NULLIF(COUNT(DISTINCT d.donor_id), 0), 2
    )                                   AS avg_donations_per_donor,
    COUNT(DISTINCT d.donor_id) FILTER (
        WHERE d.is_eligible = TRUE
    )                                   AS currently_eligible
FROM   donor d
LEFT JOIN donation don ON don.donor_id = d.donor_id
GROUP BY d.city, d.state
ORDER BY total_donations DESC;


-- ============================================================
-- QUERY 6: Hospital-wise fulfilment rate
-- ============================================================
SELECT
    h.name                              AS hospital,
    COUNT(br.request_id)                AS total_requests,
    COUNT(*) FILTER (
        WHERE br.status = 'Fulfilled'
    )                                   AS fulfilled,
    COUNT(*) FILTER (
        WHERE br.status = 'Partially Fulfilled'
    )                                   AS partial,
    COUNT(*) FILTER (
        WHERE br.status = 'Pending'
    )                                   AS pending,
    ROUND(
        100.0 * COUNT(*) FILTER (WHERE br.status = 'Fulfilled') /
        NULLIF(COUNT(br.request_id), 0), 1
    )                                   AS fulfillment_pct,
    AVG(
        EXTRACT(EPOCH FROM (br.fulfilled_on - br.request_date)) / 3600
    )::NUMERIC(6,1)                     AS avg_fulfil_hours
FROM   hospital h
LEFT JOIN blood_request br ON br.hospital_id = h.hospital_id
GROUP BY h.hospital_id, h.name
ORDER BY fulfillment_pct DESC NULLS LAST;


-- ============================================================
-- QUERY 7: Adverse reaction report
-- ============================================================
SELECT
    tr.reaction,
    COUNT(*)                            AS cases,
    ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2)
                                        AS percentage,
    COUNT(DISTINCT tr.request_id)       AS patients_affected
FROM   transfusion_record tr
GROUP BY tr.reaction
ORDER BY cases DESC;


-- ============================================================
-- QUERY 8: Units about to expire in next 48 hours (urgent)
-- ============================================================
SELECT
    bu.unit_id,
    bu.bag_serial,
    bt.full_label           AS blood_type,
    bu.component,
    bu.volume_ml,
    bu.expiry_date,
    bu.expiry_date - CURRENT_DATE AS days_left,
    h.name                  AS stored_at
FROM   blood_unit bu
JOIN   blood_type bt ON bt.blood_type_id = bu.blood_type_id
JOIN   hospital   h  ON h.hospital_id    = bu.hospital_id
WHERE  bu.status      = 'Available'
  AND  bu.expiry_date <= CURRENT_DATE + 2
ORDER BY bu.expiry_date ASC;


-- ============================================================
-- QUERY 9: Monthly waste analysis (expired/discarded units)
-- ============================================================
SELECT
    TO_CHAR(DATE_TRUNC('month', bu.expiry_date), 'Mon YYYY') AS month,
    bt.full_label                           AS blood_type,
    COUNT(*)                                AS wasted_units,
    SUM(bu.volume_ml)                       AS wasted_volume_ml,
    ROUND(SUM(bu.volume_ml) / 1000.0, 2)   AS wasted_litres
FROM   blood_unit bu
JOIN   blood_type bt ON bt.blood_type_id = bu.blood_type_id
WHERE  bu.status IN ('Expired','Discarded')
GROUP BY DATE_TRUNC('month', bu.expiry_date), bt.full_label
ORDER BY DATE_TRUNC('month', bu.expiry_date) DESC, wasted_units DESC;


-- ============================================================
-- VIEW: Active donor summary (for quick lookup)
-- ============================================================
CREATE OR REPLACE VIEW vw_eligible_donors AS
SELECT
    d.donor_id,
    d.full_name,
    bt.full_label           AS blood_type,
    d.phone,
    d.city,
    d.last_donation,
    (d.last_donation + INTERVAL '56 days')::DATE AS next_eligible
FROM   donor d
JOIN   blood_type bt ON bt.blood_type_id = d.blood_type_id
WHERE  d.is_eligible = TRUE
ORDER BY bt.full_label, d.full_name;


-- ============================================================
-- VIEW: Pending critical requests (dashboard alert)
-- ============================================================
CREATE OR REPLACE VIEW vw_critical_pending_requests AS
SELECT
    br.request_id,
    p.full_name             AS patient,
    bt.full_label           AS blood_type_needed,
    br.component,
    br.units_needed,
    br.urgency,
    br.request_date,
    EXTRACT(EPOCH FROM (NOW() - br.request_date))/3600
                            AS hours_pending,
    h.name                  AS hospital
FROM   blood_request br
JOIN   patient    p  ON p.patient_id    = br.patient_id
JOIN   blood_type bt ON bt.blood_type_id = br.blood_type_id
JOIN   hospital   h  ON h.hospital_id   = br.hospital_id
WHERE  br.status   IN ('Pending','Partially Fulfilled')
  AND  br.urgency  IN ('Critical','Urgent')
ORDER BY br.urgency DESC, br.request_date ASC;
