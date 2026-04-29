const express = require('express');
const router  = express.Router();
const db      = require('../db');

// GET all requests
router.get('/', async (req, res) => {
  try {
    const { status, urgency } = req.query;
    let query = `
      SELECT br.request_id, br.request_date, br.urgency, br.status,
             br.units_needed, br.component, br.fulfilled_on,
             p.full_name AS patient_name,
             bt.full_label AS blood_type,
             h.name AS hospital,
             s.full_name AS requested_by
      FROM   blood_request br
      JOIN   patient p     ON p.patient_id    = br.patient_id
      JOIN   blood_type bt ON bt.blood_type_id = br.blood_type_id
      JOIN   hospital h    ON h.hospital_id   = br.hospital_id
      LEFT JOIN staff s    ON s.staff_id      = br.requested_by
      WHERE  1=1
    `;
    const params = [];
    if (status)  { params.push(status);  query += ` AND br.status = $${params.length}`; }
    if (urgency) { params.push(urgency); query += ` AND br.urgency = $${params.length}`; }
    query += ` ORDER BY br.request_date DESC LIMIT 200`;

    const { rows } = await db.query(query, params);
    res.json(rows);
  } catch (err) {
    res.status(500).json({ error: err.message });
  }
});

// POST create request (calls stored procedure)
router.post('/', async (req, res) => {
  const { patient_id, hospital_id, staff_id,
          blood_type, component, units_needed, urgency } = req.body;
  try {
    await db.query(
      `CALL sp_request_blood($1,$2,$3,$4,$5,$6,$7)`,
      [patient_id, hospital_id, staff_id || null,
       blood_type, component || 'Whole Blood',
       units_needed || 1, urgency || 'Normal']
    );
    res.status(201).json({ message: 'Blood request created and auto-matching attempted.' });
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// PUT update request status
router.put('/:id', async (req, res) => {
  const { status } = req.body;
  try {
    await db.query(
      `UPDATE blood_request SET status = $1 WHERE request_id = $2`,
      [status, req.params.id]
    );
    res.json({ message: 'Request updated.' });
  } catch (err) {
    res.status(400).json({ error: err.message });
  }
});

// DELETE request (cascade manually)
router.delete('/:id', async (req, res) => {
  const client = await db.connect();
  try {
    await client.query('BEGIN');
    // Delete transfusion records linked to this request first
    await client.query('DELETE FROM transfusion_record WHERE request_id = $1', [req.params.id]);
    // Delete the request itself
    await client.query('DELETE FROM blood_request WHERE request_id = $1', [req.params.id]);
    await client.query('COMMIT');
    res.json({ message: 'Request deleted.' });
  } catch (err) {
    await client.query('ROLLBACK');
    res.status(400).json({ error: err.message });
  } finally {
    client.release();
  }
});

module.exports = router;
