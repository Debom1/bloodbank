const express = require('express');
const router  = express.Router();
const db      = require('../db');

// GET all donations
router.get('/', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT don.donation_id, don.donation_date, don.volume_ml,
             don.hemoglobin_g, don.blood_pressure, don.passed_screening,
             d.full_name AS donor_name, bt.full_label AS blood_type,
             h.name AS hospital, s.full_name AS staff_name,
             bu.bag_serial, bu.status AS unit_status
      FROM   donation don
      JOIN   donor d     ON d.donor_id       = don.donor_id
      JOIN   blood_type bt ON bt.blood_type_id = d.blood_type_id
      JOIN   hospital h  ON h.hospital_id    = don.hospital_id
      LEFT JOIN staff s  ON s.staff_id       = don.staff_id
      LEFT JOIN blood_unit bu ON bu.donation_id = don.donation_id
      ORDER  BY don.donation_date DESC, don.donation_id DESC
      LIMIT 200
    `);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// POST create donation (calls stored procedure)
router.post('/', async (req, res) => {
  const { donor_id, hospital_id, staff_id, volume_ml,
          hemoglobin_g, blood_pressure, component } = req.body;
  try {
    await db.query(
      `CALL sp_record_donation($1,$2,$3,$4,$5,$6,$7)`,
      [donor_id, hospital_id, staff_id || null,
       volume_ml || 450, hemoglobin_g, blood_pressure || null,
       component || 'Whole Blood']
    );
    res.status(201).json({ message: 'Donation recorded successfully.' });
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// DELETE donation (cascade manually)
router.delete('/:id', async (req, res) => {
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    // Get blood units linked to this donation
    const units = await client.query('SELECT unit_id FROM blood_unit WHERE donation_id = $1', [req.params.id]);
    for (const u of units.rows) {
      // Delete transfusion records first
      await client.query('DELETE FROM transfusion_record WHERE unit_id = $1', [u.unit_id]);
    }
    // Delete blood units
    await client.query('DELETE FROM blood_unit WHERE donation_id = $1', [req.params.id]);
    // Delete donation
    await client.query('DELETE FROM donation WHERE donation_id = $1', [req.params.id]);
    await client.query('COMMIT');
    res.json({ message: 'Donation and related blood unit deleted.' });
  } catch (err) {
    await client.query('ROLLBACK');
    res.status(400).json({ error: err.message });
  } finally {
    client.release();
  }
});

module.exports = router;
