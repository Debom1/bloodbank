# Blood Bank & Donor Network Manager
## DBMS Project Report

**Course:** Database Management Systems
**Technology:** PostgreSQL 15 + Node.js (Express)
**Submitted by:** Akan Deka[IIT2024195] | Akshay Kumar Bandhu[IIT2024204] | Debom Das[IIT2024191]  | IT
**Institution:** IIIT Allahabad, Prayagraj

---

## 1. Introduction

Blood is a critical, perishable resource. Effective management of blood donations, storage, and distribution can directly save lives. Despite being one of India's most populated states, Uttar Pradesh faces significant challenges in blood availability — especially for rare blood groups like AB- and O-.

The **Blood Bank & Donor Network Manager** is a full-stack web application backed by a relational PostgreSQL database, designed to digitize and optimize the entire blood supply chain: from donor registration to final transfusion. It replaces error-prone manual registers with a robust, trigger-driven, analytically capable system accessible through a browser-based dashboard.

### 1.1 Objectives

- Maintain a central registry of donors, blood units, hospitals, patients, and staff
- Automate routine tasks using triggers (expiry tracking, eligibility enforcement, stock alerts, audit trail)
- Enable instant compatible unit matching via stored procedures
- Provide a full-featured web interface for CRUD operations on all entities
- Provide data-driven analytical reports for hospital administrators and health authorities

---

## 2. System Overview

### 2.1 Scope

The system manages:

- Donor registration with eligibility validation (age ≥ 18, weight ≥ 50 kg, hemoglobin ≥ 12.5 g/dL, 56-day gap between donations)
- Blood unit lifecycle: collection → storage → reservation → transfusion or expiry
- Patient registration and blood requests with urgency levels (Critical, Urgent, Normal)
- Auto-matching of requests to compatible blood units using ABO/Rh compatibility rules
- Full audit trail of all changes to critical tables
- Real-time web dashboard showing inventory, expiring units, and critical pending requests

### 2.2 Technologies Used

| Layer | Technology |
|-------|-----------|
| Database | PostgreSQL 15 |
| Query Language | SQL / PL/pgSQL |
| Backend | Node.js with Express.js |
| Frontend | HTML5, CSS3, Vanilla JavaScript (Single Page Application) |
| DB Driver | node-postgres (`pg`) |
| Environment | dotenv |
| Advanced DB Features | Triggers, Stored Procedures, Views, Window Functions, CTEs |
| Compatibility Logic | Blood Compatibility Matrix (relational junction table) |

### 2.3 Architecture

```
Browser (index.html — SPA)
        │  fetch() API calls
        ▼
Express.js Server (server.js — port 3000)
        │  routes: /api/donors  /api/donations  /api/requests
        │          /api/hospitals  /api/patients  /api/dashboard
        ▼
node-postgres (db.js — connection pool)
        │
        ▼
PostgreSQL 15 Database (bloodbank)
  ├── 11 Tables
  ├── 7 Triggers
  ├── 5 Stored Procedures + 2 Functions
  ├── 2 Views
  └── 9 Analytical Queries
```

---

## 3. ER Diagram (Entity-Relationship)

```
BLOOD_TYPE ─────────────────────────────────────────────┐
    │                                                    │
    │(has)                                         (compatibility)
    │                                                    │
  DONOR ────── DONATION ────── BLOOD_UNIT ──── TRANSFUSION_RECORD
    │               │               │                   │
    │            STAFF           HOSPITAL            BLOOD_REQUEST
    │                               │                   │
  PATIENT ────────────────────────────────────────────────
```

### 3.1 Entities and Attributes

**DONOR** — donor_id (PK), full_name, dob, gender, blood_type_id (FK), phone, email, address, city, weight_kg, is_eligible, last_donation

**BLOOD_TYPE** — blood_type_id (PK), abo_group, rh_factor, full_label (computed column)

**BLOOD_COMPATIBILITY** — donor_type_id (FK), recipient_type_id (FK) — junction table encoding all ABO/Rh transfusion compatibility rules

**DONATION** — donation_id (PK), donor_id (FK), staff_id (FK), hospital_id (FK), donation_date, volume_ml, hemoglobin_g, blood_pressure, passed_screening

**BLOOD_UNIT** — unit_id (PK), donation_id (FK), blood_type_id (FK), hospital_id (FK), component, volume_ml, collected_on, expiry_date (auto-set by trigger), status, bag_serial

**HOSPITAL** — hospital_id (PK), name, city, state, contact_phone, contact_email, is_active

**STAFF** — staff_id (PK), full_name, role, email, phone, hospital_id (FK), hired_on

**PATIENT** — patient_id (PK), full_name, dob, gender, blood_type_id (FK), phone, hospital_id (FK), admitted_on, diagnosis

**BLOOD_REQUEST** — request_id (PK), patient_id (FK), hospital_id (FK), requested_by (FK→staff), blood_type_id (FK), component, units_needed, urgency, status, request_date, fulfilled_on

**TRANSFUSION_RECORD** — transfusion_id (PK), request_id (FK), unit_id (FK), administered_by (FK→staff), transfused_on, reaction

**AUDIT_LOG** — log_id (PK), table_name, operation, changed_at, old_values, new_values

---

## 4. Schema Design

### 4.1 Normalization

The database is in **Third Normal Form (3NF)**:

- **1NF:** All attributes are atomic; no repeating groups
- **2NF:** All non-key attributes depend on the full primary key (composite keys in junction tables fully determine all columns)
- **3NF:** No transitive dependencies — blood type label derived via `GENERATED ALWAYS AS` computed column, not stored redundantly; hospital name not duplicated in donation records

### 4.2 Key Design Decisions

**Blood Compatibility Table:** Rather than hard-coding compatibility in procedural logic, a `blood_compatibility` junction table stores all valid donor→recipient pairs. This makes matching queries simple JOINs and allows rules to be updated without changing code.

**Computed `full_label`:** PostgreSQL's `GENERATED ALWAYS AS` column computes `abo_group || rh_factor` (e.g., `AB+`) automatically — no risk of data inconsistency between the two source columns.

**Status Enum Pattern:** `blood_unit.status` and `blood_request.status` use `CHECK` constraints instead of separate lookup tables, keeping the schema lean while still enforcing valid values at the database level.

**Bag Serial Number:** Auto-generated as `BAG-YYYYMMDD-{donation_id}` by the stored procedure, ensuring uniqueness and human-readable traceability without a separate sequence.

**Cascade Deletes (Application Layer):** Foreign key cascade deletes are handled explicitly in the Node.js routes using transactions — this gives precise control and clear error messages rather than silent database cascades.

---

## 5. Triggers

Seven triggers implement business rules automatically at the database level, without requiring application-layer enforcement.

### Trigger 1: `trg_set_unit_expiry`
**Event:** BEFORE INSERT on `blood_unit`
**Purpose:** Automatically computes the `expiry_date` based on blood component type using real medical shelf-life standards.

| Component | Shelf Life | Basis |
|-----------|-----------|-------|
| Whole Blood | 35 days | CPDA-1 preservative standard |
| RBC | 42 days | Additive solution storage |
| Plasma | 365 days | Frozen at −18°C |
| Platelets | 5 days | Room temp agitation required |
| Cryoprecipitate | 365 days | Frozen storage |

### Trigger 2: `trg_expire_old_units`
**Event:** AFTER INSERT OR UPDATE on `blood_unit` (statement level)
**Purpose:** Batch-marks all units whose `expiry_date < CURRENT_DATE` as `'Expired'`. Simulates a daily cron job within the database — fires whenever any unit is touched.

### Trigger 3: `trg_update_donor_after_donation`
**Event:** AFTER INSERT on `donation`
**Purpose:** Enforces the mandatory 56-day recovery gap between donations. Raises an exception if the gap is violated; on success, sets `donor.last_donation = today` and `is_eligible = FALSE`.

### Trigger 4: `trg_reenable_eligibility`
**Event:** BEFORE UPDATE OF last_donation on `donor`
**Purpose:** Re-enables `is_eligible = TRUE` for donors whose 56-day wait has elapsed. Uses a BEFORE trigger so the change is applied in the same transaction without causing recursive loops.

### Trigger 5: `trg_post_transfusion`
**Event:** AFTER INSERT on `transfusion_record`
**Purpose:** Marks the transfused unit as `'Used'`, then checks if the parent request has been fully satisfied and updates its status to `'Fulfilled'` or `'Partially Fulfilled'` automatically.

### Trigger 6: `trg_audit_*` (applied to 3 tables)
**Event:** AFTER INSERT/UPDATE/DELETE on `blood_unit`, `donation`, `blood_request`
**Purpose:** Appends a row to `audit_log` with the full old and new row values for every change — providing a tamper-evident history for compliance and debugging.

### Trigger 7: `trg_low_stock_alert`
**Event:** AFTER UPDATE on `blood_unit` (row level, when status changes away from `'Available'`)
**Purpose:** Raises a PostgreSQL NOTICE when available stock of any blood type falls below 5 units at a hospital. In a production system this would use `pg_notify` to push a real-time alert.

---

## 6. Stored Procedures & Functions

### `sp_register_donor` (Procedure)
Validates donor eligibility criteria (age ≥ 18, weight ≥ 50 kg) and inserts a new donor record. Accepts blood type as a human-readable label (e.g., `'O+'`) and resolves it to the correct foreign key by parsing ABO group and Rh factor.

### `sp_record_donation` (Procedure)
Records a donation event after verifying donor eligibility and hemoglobin levels (≥ 12.5 g/dL). Automatically creates a corresponding `blood_unit` record with a generated bag serial number. Expiry date is set by Trigger 1 immediately after insert.

### `sp_request_blood` (Procedure)
Creates a `blood_request` record and immediately attempts auto-matching: queries `blood_compatibility` to find all compatible available units at the same hospital, ordered by earliest expiry (to minimize waste), and marks them `'Reserved'`. Reports partial or full match via NOTICE.

### `sp_record_transfusion` (Procedure)
Records the actual administration of a blood unit to a patient. Validates that the unit is in `'Available'` or `'Reserved'` status and delegates all status updates to Trigger 5.

### `sp_discard_expired_units` (Procedure)
Batch maintenance procedure. Marks all expired/available units as `'Discarded'` — optionally scoped to a single hospital. Returns the count of discarded units.

### `fn_stock_summary` (Function)
Returns a summary table of available units grouped by blood type and component, with earliest and latest expiry dates. Used directly by the dashboard API.

### `fn_donor_eligibility` (Function)
Returns a donor's current eligibility status and calculated next eligible donation date. Used for walk-in donor screening at the front desk.

---

## 7. Web Application (Node.js / Express)

### 7.1 Backend API Routes

| Method | Endpoint | Action |
|--------|----------|--------|
| GET | `/api/donors` | List all donors (search, filter by blood type / eligibility) |
| POST | `/api/donors` | Register new donor via `sp_register_donor` |
| PUT | `/api/donors/:id` | Update donor details |
| DELETE | `/api/donors/:id` | Cascade delete donor + donations + units + transfusions |
| GET | `/api/donations` | List all donations with donor and unit info |
| POST | `/api/donations` | Record donation via `sp_record_donation` |
| DELETE | `/api/donations/:id` | Cascade delete donation + unit + transfusions |
| GET | `/api/patients` | List patients (with search) |
| POST | `/api/patients` | Register new patient |
| PUT/DELETE | `/api/patients/:id` | Update / cascade delete patient |
| GET | `/api/requests` | List requests (filter by status / urgency) |
| POST | `/api/requests` | Create request + auto-match via `sp_request_blood` |
| PUT | `/api/requests/:id` | Update request status |
| DELETE | `/api/requests/:id` | Delete request + transfusion records |
| GET | `/api/hospitals` | List hospitals with donation/request counts |
| POST/PUT/DELETE | `/api/hospitals/:id` | Full CRUD with cascade |
| GET | `/api/dashboard/stats` | Summary counts for dashboard cards |
| GET | `/api/dashboard/inventory` | Blood unit stock via `fn_stock_summary` |
| GET | `/api/dashboard/critical` | Pending critical requests via view |
| GET | `/api/dashboard/expiring` | Units expiring within 7 days |

### 7.2 Frontend Features

The frontend is a Single Page Application (SPA) — one HTML file that dynamically renders different pages without reloading:

- **Dashboard:** 4 stat cards (donors, units, pending requests, donations this month), live inventory bar chart by blood type, critical requests table, and expiring units alert table
- **Donors:** Searchable/filterable table with consecutive row numbering, eligibility badge, last donation date, next eligible date. Full add/edit/delete
- **Donations:** Full donation history with component, hemoglobin, unit status. Record new donations with auto-trigger enforcement
- **Patients:** Register and manage patients; patient search used in blood request form
- **Blood Requests:** Filter by status and urgency; status change modal; auto-matching runs on submission
- **Hospitals:** Full CRUD with donation and request counts per hospital

---

## 8. Analytical Queries

### Query 1 — Real-time Inventory Dashboard
Groups all available units by blood type and component, highlighting units expiring within 7 days. Used directly by the dashboard.

### Query 2 — Donation Trend (12 Months)
Uses a **window function** (`SUM(...) OVER (ORDER BY month ROWS UNBOUNDED PRECEDING)`) to compute a running cumulative donation total alongside monthly counts.

### Query 3 — Top Donor Leaderboard
Uses `RANK() OVER (ORDER BY total_ml_donated DESC)` to rank donors by lifetime volume contributed.

### Query 4 — Blood Type Demand vs. Supply
A **CTE-based query** (`WITH requests AS ..., donations AS ...`) compares units requested versus donated per blood type in the last 6 months, flagging types with a deficit.

### Query 5 — Donor Geography Heatmap
Aggregates donor count, total donations, and currently eligible donors by city and state — useful for planning targeted blood donation camps.

### Query 6 — Hospital Fulfilment Rate
Calculates the percentage of requests fully fulfilled per hospital and the average fulfilment time in hours using `EXTRACT(EPOCH FROM ...)`.

### Query 7 — Adverse Reaction Report
Summarises transfusion reactions (None / Mild / Moderate / Severe) with a percentage breakdown using `COUNT(*) / SUM(COUNT(*)) OVER ()`.

### Query 8 — Urgent Expiry Alert
Lists all available units expiring within 48 hours for immediate action. Used on the dashboard.

### Query 9 — Monthly Waste Analysis
Tracks expired and discarded unit volumes by blood type and month, supporting waste-reduction policy decisions.

---

## 9. Views

### `vw_eligible_donors`
A pre-computed view listing all currently eligible donors with their blood type, city, and next eligible date. Used by reception staff for rapid lookup during walk-ins.

### `vw_critical_pending_requests`
Filters all pending/partially-fulfilled Critical and Urgent requests, calculates hours pending, and sorts by urgency then request time. Serves as the live alert panel on the dashboard.

---

## 10. Sample Workflow

```
1. Walk-in donor Amit Kumar (O+) arrives at KGMU Blood Bank.

2. Receptionist opens Donors page → checks eligibility badge: ✅ Eligible
   (fn_donor_eligibility confirms last_donation = NULL)

3. Receptionist clicks "Record Donation":
   → Enters donor ID, selects hospital, enters Hb = 14.2, BP = 118/76
   → sp_record_donation fires:
      · Trigger 3 enforces 56-day rule (passes — first donation)
      · Trigger 1 sets expiry_date = today + 35 days (Whole Blood)
      · Trigger 6 logs INSERT to audit_log
      · Donor marked is_eligible = FALSE
   → Bag Serial generated: BAG-20250429-1

4. Patient Sunita Devi (O+) admitted post-surgery, needs 1 unit.
   → Receptionist registers patient in Patients page
   → Creates blood request: O+, Whole Blood, 1 unit, Critical

5. sp_request_blood fires:
   → Queries blood_compatibility JOIN blood_unit
   → Finds Amit's O+ unit (earliest expiry)
   → Sets unit status → 'Reserved'
   → Dashboard updates: O+ inventory bar drops

6. Nurse records transfusion:
   → sp_record_transfusion inserts transfusion_record
   → Trigger 5: unit → 'Used', request → 'Fulfilled'
   → Trigger 7: if O+ stock < 5 → NOTICE raised
```

---

## 11. Conclusion

The Blood Bank & Donor Network Manager demonstrates advanced DBMS concepts in a real-world, socially impactful domain:

- **Triggers** enforce data integrity and automate business rules (expiry, eligibility, stock alerts, audit trail) without relying on application code
- **Stored procedures** encapsulate complex multi-step workflows (donation recording, auto-matching) as atomic, reusable units
- **Analytical queries** with window functions, CTEs, and aggregations provide actionable insights for administrators
- **Normalization to 3NF** and a relational compatibility matrix ensure data consistency and query efficiency
- **Full-stack web application** with a Node.js/Express backend and a responsive SPA frontend makes the system accessible to non-technical staff

This system is directly applicable to real blood banks across Uttar Pradesh, where digital infrastructure would significantly reduce blood wastage and improve emergency response times.

---

## 12. File Structure

```
bloodbank/
├── public/
│   └── index.html              — SPA frontend (dashboard, all CRUD pages)
├── routes/
│   ├── donors.js               — Donor CRUD API
│   ├── donations.js            — Donation CRUD API
│   ├── requests.js             — Blood request CRUD API
│   ├── hospitals.js            — Hospital CRUD API
│   ├── patients.js             — Patient CRUD API
│   └── dashboard.js            — Dashboard stats & analytics API
├── sql/
│   ├── 01_schema.sql           — All table definitions (DDL)
│   ├── 02_triggers.sql         — 7 trigger functions
│   ├── 03_stored_procedures.sql— 5 procedures + 2 functions
│   ├── 04_analytics.sql        — 9 analytical queries + 2 views
│   └── 05_sample_data.sql      — Realistic seed data (UP hospitals)
├── server.js                   — Express server entry point
├── db.js                       — PostgreSQL connection pool
├── package.json                — Node.js dependencies
└── .env                        — DB credentials (not committed to git)
```

### How to Run

```bash
# 1. Start PostgreSQL
sudo service postgresql start

# 2. Load database (first time only)
sudo -u postgres psql -d bloodbank -f sql/01_schema.sql
sudo -u postgres psql -d bloodbank -f sql/02_triggers.sql
sudo -u postgres psql -d bloodbank -f sql/03_stored_procedures.sql
sudo -u postgres psql -d bloodbank -f sql/04_analytics.sql
sudo -u postgres psql -d bloodbank -f sql/05_sample_data.sql

# 3. Start the web server
npm install   # first time only
node server.js

# 4. Open browser
# http://localhost:3000
```

---

*Project developed for DBMS course. Hospital names and data used for educational purposes only.*
