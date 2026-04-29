const express = require('express');
const router  = express.Router();
const db      = require('../db');

// GET all patients
router.get('/', async (req, res) => {
  try {
    const { search, hospital_id } = req.query;
    let query = `
      SELECT p.patient_id, p.full_name, p.dob, p.gender,
             bt.full_label AS blood_type,
             p.phone, p.diagnosis, p.admitted_on,
             h.name AS hospital,
             DATE_PART('year', AGE(p.dob))::INT AS age
      FROM   patient p
      LEFT JOIN blood_type bt ON bt.blood_type_id = p.blood_type_id
      LEFT JOIN hospital h    ON h.hospital_id    = p.hospital_id
      WHERE 1=1
    `;
    const params = [];
    if (search) {
      params.push(`%${search}%`);
      query += ` AND (p.full_name ILIKE $${params.length} OR p.phone ILIKE $${params.length})`;
    }
    if (hospital_id) {
      params.push(hospital_id);
      query += ` AND p.hospital_id = $${params.length}`;
    }
    query += ` ORDER BY p.patient_id DESC`;
    const { rows } = await db.query(query, params);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// GET single patient
router.get('/:id', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT p.*, bt.full_label AS blood_type, h.name AS hospital
      FROM   patient p
      LEFT JOIN blood_type bt ON bt.blood_type_id = p.blood_type_id
      LEFT JOIN hospital h    ON h.hospital_id    = p.hospital_id
      WHERE  p.patient_id = $1
    `, [req.params.id]);
    if (!rows.length) return res.status(404).json({ error: 'Patient not found' });
    res.json(rows[0]);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// POST create patient
router.post('/', async (req, res) => {
  const { full_name, dob, gender, blood_type, phone, hospital_id, admitted_on, diagnosis } = req.body;
  try {
    // Resolve blood type label to ID
    let blood_type_id = null;
    if (blood_type) {
      const abo = blood_type.slice(0, -1);
      const rh  = blood_type.slice(-1);
      const bt  = await db.query(
        `SELECT blood_type_id FROM blood_type WHERE abo_group=$1 AND rh_factor=$2`,
        [abo, rh]
      );
      blood_type_id = bt.rows[0]?.blood_type_id || null;
    }
    const { rows } = await db.query(`
      INSERT INTO patient (full_name, dob, gender, blood_type_id, phone, hospital_id, admitted_on, diagnosis)
      VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
      RETURNING *
    `, [full_name, dob || null, gender || null, blood_type_id, phone || null,
        hospital_id || null, admitted_on || null, diagnosis || null]);
    res.status(201).json({ message: `Patient "${full_name}" registered.`, patient: rows[0] });
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// PUT update patient
router.put('/:id', async (req, res) => {
  const { full_name, phone, diagnosis, admitted_on, hospital_id } = req.body;
  try {
    await db.query(`
      UPDATE patient SET
        full_name   = COALESCE($1, full_name),
        phone       = COALESCE($2, phone),
        diagnosis   = COALESCE($3, diagnosis),
        admitted_on = COALESCE($4, admitted_on),
        hospital_id = COALESCE($5, hospital_id)
      WHERE patient_id = $6
    `, [full_name, phone, diagnosis, admitted_on || null, hospital_id || null, req.params.id]);
    res.json({ message: 'Patient updated.' });
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// DELETE patient (cascade manually)
router.delete('/:id', async (req, res) => {
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    // Delete transfusion records linked to requests for this patient
    const reqs = await client.query('SELECT request_id FROM blood_request WHERE patient_id = $1', [req.params.id]);
    for (const r of reqs.rows) {
      await client.query('DELETE FROM transfusion_record WHERE request_id = $1', [r.request_id]);
    }
    await client.query('DELETE FROM blood_request WHERE patient_id = $1', [req.params.id]);
    await client.query('DELETE FROM patient WHERE patient_id = $1', [req.params.id]);
    await client.query('COMMIT');
    res.json({ message: 'Patient deleted.' });
  } catch (err) {
    await client.query('ROLLBACK');
    res.status(400).json({ error: err.message });
  } finally {
    client.release();
  }
});

module.exports = router;
