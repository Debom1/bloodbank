-- ============================================================
--  BLOOD BANK & DONOR NETWORK MANAGER
--  File: 05_sample_data.sql  –  Realistic Sample Data
-- ============================================================

-- Hospitals
INSERT INTO hospital (name, city, state, contact_phone, contact_email) VALUES
    ('King George''s Medical University', 'Lucknow',    'Uttar Pradesh', '0522-2257450', 'bb@kgmu.org'),
    ('Ram Manohar Lohia Hospital',        'Lucknow',    'Uttar Pradesh', '0522-2237965', 'rml@nhs.in'),
    ('Sanjay Gandhi PGI',                 'Lucknow',    'Uttar Pradesh', '0522-2668700', 'bb@sgpgi.in'),
    ('Sahara Hospital',                   'Lucknow',    'Uttar Pradesh', '0522-6780000', 'bloodbank@sahara.in'),
    ('District Hospital',                 'Kanpur',     'Uttar Pradesh', '0512-2333001', 'dh.kanpur@up.gov.in');

-- Staff
INSERT INTO staff (full_name, role, email, phone, hospital_id, hired_on) VALUES
    ('Dr. Priya Sharma',    'Doctor',      'priya@kgmu.org',    '9876500001', 1, '2020-01-15'),
    ('Rajan Verma',         'Technician',  'rajan@kgmu.org',    '9876500002', 1, '2021-03-10'),
    ('Sunita Mishra',       'Nurse',       'sunita@rml.in',     '9876500003', 2, '2019-07-22'),
    ('Alok Tiwari',         'Admin',       'alok@sgpgi.in',     '9876500004', 3, '2022-05-01'),
    ('Dr. Neha Gupta',      'Doctor',      'neha@sahara.in',    '9876500005', 4, '2018-11-30');

-- Donors (diverse blood types and cities)
CALL sp_register_donor('Amit Kumar',       '1990-05-14', 'M', 'O+',  '9811100001', 'amit@gmail.com',    '12 MG Road',      'Lucknow', 72.0);
CALL sp_register_donor('Pooja Singh',      '1995-08-22', 'F', 'A+',  '9811100002', 'pooja@gmail.com',   '45 Gomti Nagar',  'Lucknow', 55.0);
CALL sp_register_donor('Rahul Srivastava', '1988-03-10', 'M', 'B+',  '9811100003', 'rahul@gmail.com',   '7 Aliganj',       'Lucknow', 68.0);
CALL sp_register_donor('Kavya Dubey',      '2000-11-01', 'F', 'AB+', '9811100004', 'kavya@gmail.com',   '3 Indira Nagar',  'Lucknow', 51.0);
CALL sp_register_donor('Vikram Yadav',     '1985-06-19', 'M', 'O-',  '9811100005', 'vikram@gmail.com',  '88 Hazratganj',   'Lucknow', 80.0);
CALL sp_register_donor('Shreya Pandey',    '1993-12-30', 'F', 'A-',  '9811100006', 'shreya@gmail.com',  '22 Rajajipuram',  'Lucknow', 53.0);
CALL sp_register_donor('Mohit Agarwal',    '1991-04-05', 'M', 'B-',  '9811100007', 'mohit@gmail.com',   '5 Kalyanpur',     'Kanpur',  75.0);
CALL sp_register_donor('Ananya Joshi',     '1998-07-17', 'F', 'AB-', '9811100008', 'ananya@gmail.com',  '19 Civil Lines',  'Kanpur',  52.0);
CALL sp_register_donor('Deepak Tiwari',    '1987-09-25', 'M', 'O+',  '9811100009', 'deepak@gmail.com',  '77 Transport Ngr','Lucknow', 90.0);
CALL sp_register_donor('Ritu Chauhan',     '1996-02-14', 'F', 'A+',  '9811100010', 'ritu@gmail.com',    '33 Vibhuti Khand','Lucknow', 60.0);

-- Donations (various dates)
CALL sp_record_donation(1, 1, 1, 450, 14.2, '118/76', 'Whole Blood');
CALL sp_record_donation(2, 1, 2, 450, 13.1, '112/72', 'Whole Blood');
CALL sp_record_donation(3, 2, 3, 450, 15.0, '122/80', 'RBC');
CALL sp_record_donation(4, 1, 1, 450, 12.8, '110/70', 'Platelets');
CALL sp_record_donation(5, 3, 4, 450, 16.2, '130/84', 'Whole Blood');
CALL sp_record_donation(6, 1, 1, 450, 13.5, '116/74', 'Plasma');
CALL sp_record_donation(7, 4, 5, 450, 14.8, '124/82', 'Whole Blood');
CALL sp_record_donation(9, 1, 2, 450, 15.5, '120/78', 'Whole Blood');
CALL sp_record_donation(10, 1, 1, 450, 13.0, '114/72', 'RBC');

-- Patients
INSERT INTO patient (full_name, dob, gender, blood_type_id, phone, hospital_id, admitted_on, diagnosis)
SELECT 'Ramesh Gupta', '1955-04-10', 'M', bt.blood_type_id, '9822200001', 1, CURRENT_DATE - 3, 'Thalassemia'
FROM blood_type bt WHERE full_label = 'B+';

INSERT INTO patient (full_name, dob, gender, blood_type_id, phone, hospital_id, admitted_on, diagnosis)
SELECT 'Sunita Devi', '1970-09-15', 'F', bt.blood_type_id, '9822200002', 2, CURRENT_DATE - 1, 'Post-operative surgery'
FROM blood_type bt WHERE full_label = 'O+';

INSERT INTO patient (full_name, dob, gender, blood_type_id, phone, hospital_id, admitted_on, diagnosis)
SELECT 'Aakash Sharma', '2002-01-22', 'M', bt.blood_type_id, '9822200003', 3, CURRENT_DATE, 'Road accident - trauma'
FROM blood_type bt WHERE full_label = 'A+';

-- Blood Requests
CALL sp_request_blood(1, 1, 1, 'B+',  'RBC',         2, 'Urgent');
CALL sp_request_blood(2, 2, 3, 'O+',  'Whole Blood',  1, 'Critical');
CALL sp_request_blood(3, 3, 1, 'A+',  'Whole Blood',  1, 'Critical');
