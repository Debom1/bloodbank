const express = require('express');
const router  = express.Router();
const db      = require('../db');

// GET dashboard summary stats
router.get('/stats', async (req, res) => {
  try {
    const [donors, units, requests, donations] = await Promise.all([
      db.query(`SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE is_eligible) AS eligible FROM donor`),
      db.query(`SELECT COUNT(*) AS total, COUNT(*) FILTER (WHERE status='Available') AS available,
                       COUNT(*) FILTER (WHERE status='Expired' OR status='Discarded') AS wasted
                FROM blood_unit`),
      db.query(`SELECT COUNT(*) AS total,
                       COUNT(*) FILTER (WHERE status='Pending') AS pending,
                       COUNT(*) FILTER (WHERE urgency='Critical' AND status IN ('Pending','Partially Fulfilled')) AS critical
                FROM blood_request`),
      db.query(`SELECT COUNT(*) AS total FROM donation WHERE donation_date >= CURRENT_DATE - INTERVAL '30 days'`),
    ]);

    res.json({
      donors:    donors.rows[0],
      units:     units.rows[0],
      requests:  requests.rows[0],
      donations: donations.rows[0],
    });
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// GET inventory by blood type
router.get('/inventory', async (req, res) => {
  try {
    const { rows } = await db.query(`SELECT * FROM fn_stock_summary()`);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// GET donation trend (last 6 months)
router.get('/trend', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT TO_CHAR(donation_date, 'Mon YY') AS month,
             TO_CHAR(DATE_TRUNC('month', donation_date), 'YYYY-MM') AS sort_key,
             COUNT(*) AS count
      FROM   donation
      WHERE  donation_date >= CURRENT_DATE - INTERVAL '6 months'
      GROUP  BY month, sort_key
      ORDER  BY sort_key
    `);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// GET critical pending requests
router.get('/critical', async (req, res) => {
  try {
    const { rows } = await db.query(`SELECT * FROM vw_critical_pending_requests LIMIT 10`);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// GET expiring units (next 7 days)
router.get('/expiring', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT bu.unit_id, bu.bag_serial, bt.full_label AS blood_type,
             bu.component, bu.expiry_date,
             bu.expiry_date - CURRENT_DATE AS days_left,
             h.name AS hospital
      FROM   blood_unit bu
      JOIN   blood_type bt ON bt.blood_type_id = bu.blood_type_id
      JOIN   hospital h    ON h.hospital_id    = bu.hospital_id
      WHERE  bu.status = 'Available'
        AND  bu.expiry_date <= CURRENT_DATE + 7
      ORDER  BY bu.expiry_date ASC
      LIMIT 20
    `);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
