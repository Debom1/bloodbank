const express = require('express');
const router  = express.Router();
const db      = require('../db');

// GET all hospitals
router.get('/', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT h.*,
             COUNT(DISTINCT d.donor_id)       AS total_donors,
             COUNT(DISTINCT don.donation_id)  AS total_donations,
             COUNT(DISTINCT br.request_id)    AS total_requests
      FROM   hospital h
      LEFT JOIN donation don ON don.hospital_id = h.hospital_id
      LEFT JOIN donor d      ON d.donor_id      = don.donor_id
      LEFT JOIN blood_request br ON br.hospital_id = h.hospital_id
      GROUP BY h.hospital_id
      ORDER BY h.hospital_id
    `);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// POST create hospital
router.post('/', async (req, res) => {
  const { name, city, state, contact_phone, contact_email } = req.body;
  try {
    const { rows } = await db.query(`
      INSERT INTO hospital (name, city, state, contact_phone, contact_email)
      VALUES ($1,$2,$3,$4,$5) RETURNING *
    `, [name, city, state || 'Uttar Pradesh', contact_phone, contact_email]);
    res.status(201).json(rows[0]);
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// PUT update hospital
router.put('/:id', async (req, res) => {
  const { name, city, state, contact_phone, contact_email, is_active } = req.body;
  try {
    await db.query(`
      UPDATE hospital SET
        name          = COALESCE($1, name),
        city          = COALESCE($2, city),
        state         = COALESCE($3, state),
        contact_phone = COALESCE($4, contact_phone),
        contact_email = COALESCE($5, contact_email),
        is_active     = COALESCE($6, is_active)
      WHERE hospital_id = $7
    `, [name, city, state, contact_phone, contact_email, is_active, req.params.id]);
    res.json({ message: 'Hospital updated.' });
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// DELETE hospital (cascade manually)
router.delete('/:id', async (req, res) => {
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    // Delete transfusion records → blood requests → blood units → donations → donors linked here
    const units = await client.query('SELECT unit_id FROM blood_unit WHERE hospital_id = $1', [req.params.id]);
    for (const u of units.rows) {
      await client.query('DELETE FROM transfusion_record WHERE unit_id = $1', [u.unit_id]);
    }
    const reqs = await client.query('SELECT request_id FROM blood_request WHERE hospital_id = $1', [req.params.id]);
    for (const r of reqs.rows) {
      await client.query('DELETE FROM transfusion_record WHERE request_id = $1', [r.request_id]);
    }
    await client.query('DELETE FROM blood_request WHERE hospital_id = $1', [req.params.id]);
    await client.query('DELETE FROM blood_unit WHERE hospital_id = $1', [req.params.id]);
    await client.query('DELETE FROM donation WHERE hospital_id = $1', [req.params.id]);
    await client.query('DELETE FROM staff WHERE hospital_id = $1', [req.params.id]);
    await client.query('DELETE FROM patient WHERE hospital_id = $1', [req.params.id]);
    await client.query('DELETE FROM hospital WHERE hospital_id = $1', [req.params.id]);
    await client.query('COMMIT');
    res.json({ message: 'Hospital and all related records deleted.' });
  } catch (err) {
    await client.query('ROLLBACK');
    res.status(400).json({ error: err.message });
  } finally {
    client.release();
  }
});

// GET blood types (utility endpoint used by forms)
router.get('/blood-types/all', async (req, res) => {
  try {
    const { rows } = await db.query('SELECT * FROM blood_type ORDER BY blood_type_id');
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

module.exports = router;
