const express = require('express');
const router  = express.Router();
const db      = require('../db');

// GET all donors (with optional search)
router.get('/', async (req, res) => {
  try {
    const { search, blood_type, eligible } = req.query;
    let query = `
      SELECT d.donor_id, d.full_name, d.dob, d.gender,
             bt.full_label AS blood_type,
             d.phone, d.email, d.city, d.weight_kg,
             d.is_eligible, d.last_donation,
             (d.last_donation + INTERVAL '56 days')::DATE AS next_eligible,
             DATE_PART('year', AGE(d.dob))::INT AS age
      FROM   donor d
      JOIN   blood_type bt ON bt.blood_type_id = d.blood_type_id
      WHERE  1=1
    `;
    const params = [];
    if (search) {
      params.push(`%${search}%`);
      query += ` AND (d.full_name ILIKE $${params.length} OR d.phone ILIKE $${params.length})`;
    }
    if (blood_type) {
      params.push(blood_type);
      query += ` AND bt.full_label = $${params.length}`;
    }
    if (eligible === 'true') query += ` AND d.is_eligible = TRUE`;
    query += ` ORDER BY d.donor_id DESC`;
    const { rows } = await db.query(query, params);
    res.json(rows);
  } catch (err) { res.status(500).json({ error: err.message }); }
});

// GET single donor
router.get('/:id', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT d.*, bt.full_label AS blood_type,
             DATE_PART('year', AGE(d.dob))::INT AS age
      FROM   donor d
      JOIN   blood_type bt ON bt.blood_type_id = d.blood_type_id
      WHERE  d.donor_id = $1
    `, [req.params.id]);
    if (!rows.length) return res.status(404).json({ error: 'Donor not found' });
    res.json(rows[0]);
  } catch (err) { res.status(500).json({ error: err.message }); }
});

// POST create donor
router.post('/', async (req, res) => {
  const { full_name, dob, gender, blood_type, phone, email, address, city, weight_kg } = req.body;
  try {
    await db.query(`CALL sp_register_donor($1,$2,$3,$4,$5,$6,$7,$8,$9)`,
      [full_name, dob, gender, blood_type, phone, email||null, address||null, city||null, weight_kg]);
    res.status(201).json({ message: `Donor "${full_name}" registered successfully.` });
  } catch (err) { res.status(400).json({ error: err.message }); }
});

// PUT update donor
router.put('/:id', async (req, res) => {
  const { full_name, phone, email, address, city, weight_kg, is_eligible } = req.body;
  try {
    await db.query(`
      UPDATE donor SET
        full_name  = COALESCE($1, full_name),
        phone      = COALESCE($2, phone),
        email      = COALESCE($3, email),
        address    = COALESCE($4, address),
        city       = COALESCE($5, city),
        weight_kg  = COALESCE($6, weight_kg),
        is_eligible= COALESCE($7, is_eligible)
      WHERE donor_id = $8
    `, [full_name, phone, email, address, city, weight_kg, is_eligible, req.params.id]);
    res.json({ message: 'Donor updated.' });
  } catch (err) { res.status(400).json({ error: err.message }); }
});

// DELETE donor — cascades via ANY() arrays, no audit_log touch
router.delete('/:id', async (req, res) => {
  const client = await db.connect();
  try {
    await client.query('BEGIN');

    // Get donation IDs for this donor
    const donRes = await client.query(
      'SELECT donation_id FROM donation WHERE donor_id = $1', [req.params.id]);
    const donationIds = donRes.rows.map(r => r.donation_id);

    if (donationIds.length > 0) {
      // Get blood unit IDs from those donations
      const unitRes = await client.query(
        'SELECT unit_id FROM blood_unit WHERE donation_id = ANY($1)', [donationIds]);
      const unitIds = unitRes.rows.map(r => r.unit_id);

      if (unitIds.length > 0) {
        // Delete transfusion records referencing those units
        await client.query(
          'DELETE FROM transfusion_record WHERE unit_id = ANY($1)', [unitIds]);
        // Delete blood units
        await client.query(
          'DELETE FROM blood_unit WHERE unit_id = ANY($1)', [unitIds]);
      }
      // Delete donations
      await client.query(
        'DELETE FROM donation WHERE donation_id = ANY($1)', [donationIds]);
    }

    // Delete donor
    await client.query('DELETE FROM donor WHERE donor_id = $1', [req.params.id]);
    await client.query('COMMIT');
    res.json({ message: 'Donor and all related records deleted.' });
  } catch (err) {
    await client.query('ROLLBACK');
    res.status(400).json({ error: err.message });
  } finally { client.release(); }
});

// GET donor donation history
router.get('/:id/donations', async (req, res) => {
  try {
    const { rows } = await db.query(`
      SELECT don.donation_id, don.donation_date, don.volume_ml,
             don.hemoglobin_g, don.blood_pressure, don.passed_screening,
             h.name AS hospital, s.full_name AS staff
      FROM   donation don
      JOIN   hospital h ON h.hospital_id = don.hospital_id
      LEFT JOIN staff s ON s.staff_id    = don.staff_id
      WHERE  don.donor_id = $1
      ORDER  BY don.donation_date DESC
    `, [req.params.id]);
    res.json(rows);
  } catch (err) { res.status(500).json({ error: err.message }); }
});

module.exports = router;
