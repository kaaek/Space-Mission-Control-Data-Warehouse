-- =============================================================================
-- EECE 433 - Project Phase III: sample data for Space Mission Control
-- Run AFTER phase3_schema.sql:
--     psql -v ON_ERROR_STOP=1 -d space_mission_control -f phase3_seed.sql
-- Idempotent: every table is emptied first and identities restart at 1.
-- NOTE: the data is ILLUSTRATIVE (real-world names, approximate values, and
-- fictional people) and is meant only to exercise the schema.
-- =============================================================================
\set ON_ERROR_STOP on
SET client_min_messages = warning;

BEGIN;

TRUNCATE training_enrollment, crew_assignment, mission_assignment, conjunction_warning,
         contact_pass, astronaut_languages_spoken, flightcontroller_certifications,
         groundstation_frequency_bands, instrument_measurement_types, satellite_applications,
         agency_contact_emails, mission_budget, mission, training_program, astronaut,
         ground_station, flight_controller, telemetry_reading, instrument, crew_capsule,
         probe, satellite, spacecraft, debris_object, launch, launch_site, rocket, orbit, agency
RESTART IDENTITY CASCADE;

-- ---- Agencies ---------------------------------------------------------------
INSERT INTO agency (agency_id, name, country, type, founded_year, website) VALUES
    (1, 'NASA',                  'United States', 'Government', 1958, 'https://www.nasa.gov'),
    (2, 'ESA',                   'France',        'Government', 1975, 'https://www.esa.int'),
    (3, 'JAXA',                  'Japan',         'Government', 2003, 'https://www.jaxa.jp'),
    (4, 'ISRO',                  'India',         'Government', 1969, 'https://www.isro.gov.in'),
    (5, 'Roscosmos',             'Russia',        'Government', 1992, 'https://www.roscosmos.ru'),
    (6, 'SpaceX',                'United States', 'Commercial', 2002, 'https://www.spacex.com'),
    (7, 'Blue Origin',           'United States', 'Commercial', 2000, NULL),
    (8, 'Rocket Lab',            'New Zealand',   'Commercial', 2006, 'https://www.rocketlabusa.com');

INSERT INTO agency_contact_emails (agency_id, contact_email) VALUES
    (1, 'press@nasa.example'), (1, 'ops@nasa.example'),
    (2, 'info@esa.example'),   (3, 'contact@jaxa.example'),
    (4, 'media@isro.example'), (5, 'office@roscosmos.example'),
    (6, 'launch@spacex.example'), (6, 'support@spacex.example'),
    (7, 'hello@blueorigin.example'), (8, 'info@rocketlab.example');

-- ---- Orbits -----------------------------------------------------------------
INSERT INTO orbit (orbit_id, orbit_type, perigee, apogee, inclination, eccentricity) VALUES
    (1, 'LEO',  408.00,    410.00,   51.64, 0.0001400),   -- space-station type orbit
    (2, 'SSO',  690.00,    705.00,   98.20, 0.0010000),   -- Earth observation
    (3, 'GEO',  35780.00,  35792.00, 0.05,  0.0001600),   -- weather / telecom
    (4, 'MEO',  20180.00,  20184.00, 55.00, 0.0001000),   -- navigation
    (5, 'HEO',  500.00,    39900.00, 63.40, 0.7400000),   -- highly elliptical
    (6, 'LEO',  540.00,    560.00,   53.00, 0.0013000);   -- broadband constellation

-- ---- Rockets and launch sites ----------------------------------------------
INSERT INTO rocket (rocket_id, model_name, manufacturer, height, payload_capacity, first_flight_year, reusable) VALUES
    (1, 'Falcon 9',       'SpaceX',                  70.0, 22800, 2010, TRUE),
    (2, 'Falcon Heavy',   'SpaceX',                  70.0, 63800, 2018, TRUE),
    (3, 'Atlas V 401',    'United Launch Alliance',  58.3,  9800, 2002, FALSE),
    (4, 'Ariane 5 ECA',   'ArianeGroup',             53.0, 21000, 2002, FALSE),
    (5, 'H-IIA 202',      'Mitsubishi Heavy Ind.',   53.0, 10000, 2001, FALSE),
    (6, 'PSLV-XL',        'ISRO',                    44.0,  3800, 2008, FALSE),
    (7, 'Soyuz-2.1a',     'RSC Progress',            46.3,  7800, 2004, FALSE),
    (8, 'SLS Block 1',    'Boeing / NASA',           98.0, 95000, 2022, FALSE),
    (9, 'Electron',       'Rocket Lab',              18.0,   300, 2017, FALSE);

INSERT INTO launch_site (site_id, name, country, latitude, longitude, opened_year) VALUES
    (1, 'Kennedy Space Center LC-39A',     'United States',  28.60800, -80.60400, 1967),
    (2, 'Cape Canaveral SLC-40',           'United States',  28.56200, -80.57700, 1960),
    (3, 'Vandenberg SLC-4E',               'United States',  34.63200,-120.61100, 1957),
    (4, 'Guiana Space Centre ELA-3',       'France',          5.23900, -52.76800, 1968),
    (5, 'Tanegashima Space Center',        'Japan',          30.40000, 130.97000, 1969),
    (6, 'Satish Dhawan Space Centre',      'India',          13.72000,  80.23000, 1971),
    (7, 'Baikonur Cosmodrome Site 31',     'Kazakhstan',     45.96500,  63.30500, 1955),
    (8, 'Mahia Launch Complex 1',          'New Zealand',   -39.26000, 177.86000, 2017);

-- ---- Launches (spacecraft are attached below) ------------------------------
INSERT INTO launch (launch_id, launch_datetime, outcome, site_id, rocket_id) VALUES
    (1, '2021-09-27 18:12:00+00', 'Success', 3, 3),   -- Landsat 9
    (2, '2023-04-14 12:14:00+00', 'Success', 4, 4),   -- JUICE
    (3, '2014-12-03 04:22:00+00', 'Success', 5, 5),   -- Hayabusa2
    (4, '2013-11-05 09:08:00+00', 'Success', 6, 6),   -- Mars Orbiter Mission
    (5, '2024-10-14 16:06:00+00', 'Success', 1, 2),   -- Europa Clipper
    (6, '2022-11-16 06:47:00+00', 'Success', 1, 8),   -- Artemis I
    (7, '2023-08-26 07:27:00+00', 'Success', 1, 1),   -- Crew-7 capsule
    (8, '2023-09-15 15:44:00+00', 'Success', 7, 7),   -- Soyuz MS-24
    (9, '2023-10-13 14:19:00+00', 'Success', 1, 2),   -- Psyche
    (10,'2021-05-26 14:59:00+00', 'Success', 2, 1),   -- Starlink batch
    (11,'2022-03-01 21:38:00+00', 'Success', 2, 3),   -- GOES-18
    (12,'2013-02-11 18:02:00+00', 'Success', 3, 3),   -- Landsat 8
    (13,'2022-07-13 04:00:00+00', 'Partial', 8, 9),   -- small satellite, partial
    (14,'2016-11-02 06:20:00+00', 'Success', 5, 5),   -- Himawari-9
    (15,'2018-04-12 21:34:00+00', 'Success', 6, 6);   -- IRNSS-1I

-- ---- Spacecraft -------------------------------------------------------------
INSERT INTO spacecraft (spacecraft_id, name, manufacturer, launch_mass, status, decommission_date,
                        agency_id, launch_id, orbit_id, replaces_spacecraft_id) VALUES
    (1,  'Landsat 8',            'Orbital Sciences',      2623.00, 'Active',         NULL,         1, 12, 2, NULL),
    (2,  'Landsat 9',            'Northrop Grumman',      2711.00, 'Active',         NULL,         1,  1, 2, 1),
    (3,  'Himawari-9',           'Mitsubishi Electric',   3500.00, 'Active',         NULL,         3, 14, 3, NULL),
    (4,  'GOES-18',              'Lockheed Martin',       5192.00, 'Active',         NULL,         1, 11, 3, NULL),
    (5,  'Starlink-1007',        'SpaceX',                 260.00, 'Active',         NULL,         6, 10, 6, NULL),
    (6,  'IRNSS-1I',             'ISRO Satellite Centre', 1425.00, 'Standby',        NULL,         4, 15, 4, NULL),
    (7,  'NOAA-Cube Pathfinder', 'Rocket Lab',              12.00, 'Decommissioned', '2023-06-30', 8, 13, 2, NULL),
    (8,  'ClimateSat-2 (planned)','Airbus',               1800.00, 'Planned',        NULL,         2, NULL, NULL, NULL),
    (9,  'JUICE',                'Airbus Defence',        6070.00, 'Active',         NULL,         2,  2, NULL, NULL),
    (10, 'Hayabusa2',            'NEC',                    609.00, 'Active',         NULL,         3,  3, NULL, NULL),
    (11, 'Mars Orbiter Mission', 'ISRO Satellite Centre', 1337.00, 'Decommissioned', '2022-09-27', 4,  4, NULL, NULL),
    (12, 'Europa Clipper',       'JPL',                   6065.00, 'Active',         NULL,         1,  5, NULL, NULL),
    (13, 'Psyche',               'JPL / Maxar',           2608.00, 'Active',         NULL,         1,  9, NULL, NULL),
    (14, 'Orion Artemis I',      'Lockheed Martin',      26520.00, 'Decommissioned', '2022-12-11', 1,  6, NULL, NULL),
    (15, 'Crew Dragon Endeavour','SpaceX',               12055.00, 'Active',         NULL,         6,  7, 1, NULL),
    (16, 'Soyuz MS-24',          'RSC Energia',           7080.00, 'Active',         NULL,         5,  8, 1, NULL);

INSERT INTO satellite (spacecraft_id, purpose, design_life, power_output) VALUES
    (1, 'Earth observation', 5, 4300),   (2, 'Earth observation', 5, 4300),
    (3, 'Weather',           15, 2600),  (4, 'Weather',           15, 4000),
    (5, 'Broadband',          5, 1500),  (6, 'Navigation',        12, 1660),
    (7, 'Technology demo',    1, 25),    (8, 'Climate monitoring', 7, 3000);

INSERT INTO probe (spacecraft_id, target_body, propulsion_type, flyby_count) VALUES
    (9,  'Jupiter system',    'Chemical bipropellant', 5),
    (10, 'Asteroid Ryugu',    'Ion thrusters',         1),
    (11, 'Mars',              'Chemical bipropellant', 0),
    (12, 'Europa (Jupiter)',  'Chemical bipropellant', 0),
    (13, 'Asteroid Psyche',   'Hall-effect thrusters', 1);

INSERT INTO crew_capsule (spacecraft_id, crew_capacity, life_support_days, reusable) VALUES
    (14, 4, 21, FALSE),
    (15, 4, 210, TRUE),
    (16, 3, 200, FALSE);

INSERT INTO satellite_applications (spacecraft_id, application) VALUES
    (1, 'Land use'), (1, 'Agriculture'), (2, 'Land use'), (2, 'Water monitoring'),
    (3, 'Weather'),  (3, 'Typhoon tracking'), (4, 'Weather'), (4, 'Lightning mapping'),
    (5, 'Internet'), (6, 'Navigation'), (6, 'Timing'), (8, 'Climate');

-- ---- Instruments -------------------------------------------------------------
INSERT INTO instrument (spacecraft_id, instrument_number, name, type, mass, installed_date) VALUES
    (1, 1, 'OLI',                   'Multispectral imager', 236.00, '2012-06-01'),
    (1, 2, 'TIRS',                  'Thermal sensor',       236.00, '2012-06-01'),
    (2, 1, 'OLI-2',                 'Multispectral imager', 236.00, '2019-03-15'),
    (2, 2, 'TIRS-2',                'Thermal sensor',       236.00, '2019-03-15'),
    (3, 1, 'AHI',                   'Camera',               150.00, '2015-01-10'),
    (4, 1, 'ABI',                   'Camera',               320.00, '2019-05-20'),
    (4, 2, 'GLM',                   'Lightning mapper',     125.00, '2019-05-20'),
    (9, 1, 'JANUS',                 'Camera',                 8.50, '2020-02-01'),
    (9, 2, 'GALA',                  'Laser altimeter',       15.00, '2020-02-01'),
    (12,1, 'REASON',                'Radar',                 80.00, '2022-01-12'),
    (12,2, 'MISE',                  'Spectrometer',          65.00, '2022-01-12'),
    (13,1, 'Magnetometer',          'Magnetometer',          10.00, '2021-05-03');

INSERT INTO instrument_measurement_types (spacecraft_id, instrument_number, measurement_type) VALUES
    (1,1,'Visible light'), (1,1,'Near infrared'), (1,2,'Surface temperature'),
    (2,1,'Visible light'), (2,2,'Surface temperature'),
    (3,1,'Cloud imagery'), (4,1,'Cloud imagery'), (4,2,'Lightning flashes'),
    (9,1,'Imagery'), (9,2,'Topography'),
    (12,1,'Ice thickness'), (12,2,'Surface composition'),
    (13,1,'Magnetic field');

-- ---- Ground side: flight controllers and stations --------------------------
INSERT INTO flight_controller (controller_id, first_name, last_name, job_role, hire_date, agency_id, supervisor_id) VALUES
    (1,  'Maya',   'Okafor',     'Director of Flight Operations', '2005-03-14', 1, NULL),
    (2,  'Daniel', 'Reyes',      'Flight Director',               '2010-07-01', 1, 1),
    (3,  'Priya',  'Nair',       'Station Manager',               '2014-02-20', 1, 2),
    (4,  'Lucas',  'Meyer',      'Station Manager',               '2012-09-10', 1, 2),
    (5,  'Sophie', 'Laurent',    'Head of Mission Control',       '2008-05-05', 2, NULL),
    (6,  'Jonas',  'Becker',     'Station Manager',               '2015-11-23', 2, 5),
    (7,  'Haruto', 'Tanaka',     'Station Manager',               '2011-04-18', 3, NULL),
    (8,  'Anil',   'Verma',      'Station Manager',               '2013-08-12', 4, NULL),
    (9,  'Elena',  'Sokolova',   'Station Manager',               '2009-01-30', 5, NULL),
    (10, 'Chris',  'Walker',     'Launch Control Lead',           '2016-06-06', 6, NULL),
    (11, 'Rania',  'Haddad',     'Flight Dynamics Officer',       '2018-10-01', 1, 2);

INSERT INTO flightcontroller_certifications (controller_id, certification) VALUES
    (1, 'Flight Director Certification'), (2, 'Flight Director Certification'),
    (2, 'Orbital Mechanics'),             (3, 'Deep Space Network Operations'),
    (4, 'Deep Space Network Operations'), (6, 'ESTRACK Operations'),
    (7, 'Antenna Systems'),               (11, 'Orbital Mechanics');

INSERT INTO ground_station (station_id, name, latitude, longitude, elevation, antenna_count, agency_id, controller_id) VALUES
    (1, 'Goldstone DSN',      35.42600, -116.89000,  1000.00, 4, 1, 3),
    (2, 'Canberra DSN',      -35.40100,  148.98100,   550.00, 4, 1, 4),
    (3, 'Cebreros ESTRACK',   40.45300,   -4.36800,   794.00, 1, 2, 6),
    (4, 'Usuda Deep Space',   36.13300,  138.36300,  1456.00, 1, 3, 7),
    (5, 'Byalalu IDSN',       12.90000,   77.36700,   900.00, 2, 4, 8),
    (6, 'Svetloe Station',    60.53200,   29.78200,    80.00, 1, 5, 9);

INSERT INTO groundstation_frequency_bands (station_id, frequency_band) VALUES
    (1,'S'), (1,'X'), (1,'Ka'), (2,'S'), (2,'X'), (2,'Ka'), (3,'S'), (3,'X'),
    (4,'S'), (4,'X'), (5,'S'), (5,'X'), (6,'UHF'), (6,'S');

-- ---- People: astronauts, training ------------------------------------------
INSERT INTO astronaut (astronaut_id, first_name, last_name, date_of_birth, nationality, retirement_date, agency_id) VALUES
    (1, 'Amelia',  'Hartwell',  '1980-04-12', 'American',   NULL,         1),
    (2, 'Marcus',  'Bell',      '1977-09-03', 'American',   NULL,         1),
    (3, 'Yuki',    'Matsuda',   '1983-11-21', 'Japanese',   NULL,         3),
    (4, 'Lena',    'Fischer',   '1981-02-08', 'German',     NULL,         2),
    (5, 'Andrei',  'Volkov',    '1975-06-30', 'Russian',    NULL,         5),
    (6, 'Oleg',    'Petrenko',  '1979-12-14', 'Russian',    NULL,         5),
    (7, 'Sara',    'Lindqvist', '1985-03-27', 'Swedish',    NULL,         2),
    (8, 'Robert',  'Kane',      '1962-01-19', 'American',   '2019-01-15', 1),
    (9, 'Nadia',   'Karim',     '1984-08-05', 'Canadian',   NULL,         1),
    (10,'Diego',   'Castillo',  '1982-10-10', 'American',   NULL,         6);

INSERT INTO astronaut_languages_spoken (astronaut_id, language_spoken) VALUES
    (1,'English'), (2,'English'), (2,'Russian'), (3,'Japanese'), (3,'English'),
    (4,'German'),  (4,'English'), (4,'French'),  (5,'Russian'),  (6,'Russian'), (6,'English'),
    (7,'Swedish'), (7,'English'), (8,'English'), (9,'English'),  (9,'French'),  (10,'English'), (10,'Spanish');

INSERT INTO training_program (program_id, name, duration_weeks, difficulty_level) VALUES
    (1, 'Basic Astronaut Candidate Training', 104, 'Basic'),
    (2, 'Extravehicular Activity (EVA) Training', 26, 'Advanced'),
    (3, 'Robotics and Manipulator Operations',   12, 'Intermediate'),
    (4, 'Survival and Emergency Procedures',      8, 'Intermediate'),
    (5, 'Long-Duration Mission Preparation',     40, 'Expert');

INSERT INTO training_enrollment (astronaut_id, program_id, enrollment_date, completion_date, score) VALUES
    (1,1,'2008-01-10','2009-12-20', 94.5), (1,2,'2018-03-01','2018-09-01', 91.0),
    (2,1,'2006-02-15','2008-02-01', 89.0), (2,5,'2022-05-01','2023-02-01', 96.0),
    (3,1,'2011-09-01','2013-08-20', 92.5), (3,3,'2019-04-01','2019-07-01', 88.0),
    (4,1,'2010-01-05','2011-12-18', 90.0), (4,2,'2021-02-01','2021-08-01', 87.5),
    (5,1,'2004-03-01','2006-03-01', 93.0), (6,1,'2008-03-01','2010-03-01', 90.5),
    (7,1,'2015-09-01','2017-09-01', 91.5), (7,4,'2023-01-10', NULL, NULL),
    (9,1,'2016-02-01','2018-02-01', 95.0), (10,1,'2015-06-01','2017-06-01', 88.5),
    (10,5,'2023-03-01', NULL, NULL);

-- ---- Missions, budgets, assignments ----------------------------------------
-- Commanders are set after the crew exists (checked at COMMIT by trigger).
INSERT INTO mission (mission_id, name, objective, start_date, end_date, status, agency_id, astronaut_id) VALUES
    (1, 'Landsat Continuity',   'Continuous multispectral imaging of the Earth''s land surface',     '2013-02-11', NULL,         'Active',    1, NULL),
    (2, 'JUICE Jupiter Mission','Study Jupiter and its icy moons Ganymede, Callisto and Europa',        '2023-04-14', NULL,         'Active',    2, NULL),
    (3, 'Hayabusa2 Extended',   'Asteroid sample return and extended deep-space flybys',                '2014-12-03', NULL,         'Active',    3, NULL),
    (4, 'Mars Orbiter Mission', 'Demonstrate interplanetary technology and study Mars',                 '2013-11-05', '2022-09-27', 'Completed', 4, NULL),
    (5, 'Europa Clipper',       'Investigate the habitability of Jupiter''s moon Europa',               '2024-10-14', NULL,         'Active',    1, NULL),
    (6, 'Artemis I',            'Uncrewed test flight of SLS and Orion around the Moon',                '2022-11-16', '2022-12-11', 'Completed', 1, NULL),
    (7, 'Crew-7 ISS Expedition','Six-month crew rotation to the space station',                          '2023-08-26', '2024-03-12', 'Completed', 1, 1),
    (8, 'Soyuz MS-24 Expedition','Long-duration crew rotation to the space station',                    '2023-09-15', '2024-04-06', 'Completed', 5, 5),
    (9, 'Psyche Mission',       'Explore the metal-rich asteroid Psyche',                               '2023-10-13', NULL,         'Active',    1, NULL),
    (10,'Climate Watch 2027',   'Planned climate-monitoring constellation',                              '2027-03-01', NULL,         'Planned',   2, NULL);

INSERT INTO mission_budget (budget_id, approved_amount, currency, spent_to_date, mission_id) VALUES
    (1, 1200000000.00, 'USD', 1150000000.00, 1),
    (2, 1600000000.00, 'EUR', 1100000000.00, 2),
    (3,  300000000.00, 'USD',  280000000.00, 3),
    (4,   73000000.00, 'USD',   73000000.00, 4),
    (5, 5000000000.00, 'USD', 4200000000.00, 5),
    (6, 4100000000.00, 'USD', 4100000000.00, 6),
    (7,  300000000.00, 'USD',  298000000.00, 7),
    (8,  150000000.00, 'USD',  149000000.00, 8),
    (9,  985000000.00, 'USD',  900000000.00, 9),
    (10, 450000000.00, 'EUR',           0.00, 10);

INSERT INTO mission_assignment (spacecraft_id, mission_id, role) VALUES
    (1, 1, 'Support'), (2, 1, 'Primary'),
    (9, 2, 'Primary'), (10, 3, 'Primary'), (11, 4, 'Primary'),
    (12, 5, 'Primary'), (14, 6, 'Primary'), (15, 7, 'Primary'),
    (16, 8, 'Primary'), (13, 9, 'Primary'), (8, 10, 'Primary');

INSERT INTO crew_assignment (astronaut_id, mission_id, role, assigned_date) VALUES
    (1, 7, 'Commander',           '2023-02-01'),
    (3, 7, 'Mission Specialist',  '2023-02-01'),
    (4, 7, 'Pilot',               '2023-02-01'),
    (7, 7, 'Mission Specialist',  '2023-02-01'),
    (5, 8, 'Commander',           '2023-03-01'),
    (6, 8, 'Flight Engineer',     '2023-03-01'),
    (2, 8, 'Mission Specialist',  '2023-03-01');

UPDATE mission SET astronaut_id = 1 WHERE mission_id = 7;
UPDATE mission SET astronaut_id = 5 WHERE mission_id = 8;

-- ---- Debris, conjunctions, contact passes ----------------------------------
INSERT INTO debris_object (debris_id, catalog_number, object_type, size_estimate, origin_event, tracking_status, parent_debris_id) VALUES
    (1, 90001, 'Dead Satellite', 400.00, 'Decommissioned weather satellite',        'Tracked', NULL),
    (2, 90002, 'Fragment',        35.00, 'Breakup of satellite 90001',              'Tracked', 1),
    (3, 90003, 'Fragment',        12.00, 'Breakup of satellite 90001',              'Tracked', 1),
    (4, 90004, 'Fragment',         8.50, 'Breakup of satellite 90001',              'Lost',    1),
    (5, 90005, 'Rocket Body',    900.00, 'Upper stage left in orbit',               'Tracked', NULL),
    (6, 90006, 'Fragment',        20.00, 'Collision debris',                        'Re-entered', NULL),
    (7, 90007, 'Other',            5.00, 'Lost tool bag',                           'Tracked', NULL);

INSERT INTO conjunction_warning (spacecraft_id, debris_id, time_of_closest_approach, miss_distance, collision_probability, severity) VALUES
    (5, 2, '2026-10-20 03:14:00+00',  0.850, 0.0002100000, 'High'),
    (5, 3, '2026-10-22 11:40:00+00',  4.200, 0.0000010000, 'Low'),
    (1, 5, '2026-10-25 07:05:00+00',  1.900, 0.0000500000, 'Medium'),
    (2, 2, '2026-10-28 19:22:00+00',  0.300, 0.0008000000, 'Critical'),
    (15,7, '2026-11-01 22:10:00+00',  0.120, 0.0012000000, 'Critical'),
    (16,3, '2026-11-02 05:55:00+00',  6.500, 0.0000002000, 'Low'),
    (3, 5, '2026-11-03 14:30:00+00',  9.800, 0.0000000500, 'Low'),
    (6, 1, '2026-11-04 02:02:00+00',  2.750, 0.0000300000, 'Medium'),
    (4, 5, '2026-11-05 16:48:00+00',  0.950, 0.0001200000, 'High'),
    (7, 6, '2026-11-06 09:09:00+00',  3.300, 0.0000040000, 'Low');

INSERT INTO contact_pass (spacecraft_id, station_id, start_time, end_time, data_downlinked) VALUES
    (1, 1, '2026-11-05 03:00:00+00', '2026-11-05 03:12:00+00', 1850.50),
    (1, 3, '2026-11-05 05:00:00+00', '2026-11-05 05:09:00+00',  970.25),
    (2, 1, '2026-11-05 04:30:00+00', '2026-11-05 04:41:00+00', 1720.00),
    (2, 2, '2026-11-06 10:00:00+00', '2026-11-06 10:10:00+00', 1605.75),
    (3, 4, '2026-11-06 00:00:00+00', '2026-11-06 00:20:00+00',  420.00),
    (5, 1, '2026-11-06 06:00:00+00', '2026-11-06 06:08:00+00',  300.00),
    (5, 3, '2026-11-06 08:00:00+00', '2026-11-06 08:07:00+00',  285.50),
    (9, 3, '2026-11-06 12:00:00+00', '2026-11-06 14:30:00+00',   55.00),
    (12,1, '2026-11-06 16:00:00+00', '2026-11-06 18:00:00+00',   40.25),
    (12,2, '2026-11-07 01:00:00+00', '2026-11-07 03:00:00+00',   38.00),
    (15,1, '2026-11-06 20:00:00+00', '2026-11-06 20:12:00+00',  120.00),
    (16,6, '2026-11-06 21:00:00+00', '2026-11-06 21:10:00+00',   95.00),
    (6, 5, '2026-11-06 22:00:00+00', '2026-11-06 22:15:00+00',   60.00);

-- ---- Telemetry: 2 days at 1-minute resolution for every active spacecraft ---
-- (about 40k rows; enough to make index choices visible in EXPLAIN plans).
INSERT INTO telemetry_reading (spacecraft_id, reading_time, battery_level, temperature, signal_strength)
SELECT s.spacecraft_id,
       TIMESTAMPTZ '2026-11-05 00:00:00+00' + (g * INTERVAL '1 minute'),
       ROUND((30 + 70 * ABS(SIN((g + s.spacecraft_id * 37) / 180.0)))::NUMERIC, 2),   -- 30..100 %, occasionally dips
       ROUND((-20 + 40 * SIN((g + s.spacecraft_id) / 90.0))::NUMERIC, 2),
       ROUND((-95 + 15 * SIN((g * 3 + s.spacecraft_id) / 50.0))::NUMERIC, 2)
FROM spacecraft s
CROSS JOIN generate_series(0, 2879) AS g
WHERE s.status = 'Active';

-- A few genuine low-battery alarms for the demo.
UPDATE telemetry_reading
   SET battery_level = 8 + (EXTRACT(MINUTE FROM reading_time))::NUMERIC / 10
 WHERE spacecraft_id IN (5, 13)
   AND reading_time BETWEEN '2026-11-06 02:00:00+00' AND '2026-11-06 02:30:00+00';

COMMIT;

-- Reset every identity sequence to MAX(id) so later INSERTs without an id work.
DO $$
DECLARE
    r RECORD;
    v_max BIGINT;
BEGIN
    FOR r IN
        SELECT c.relname AS tbl, a.attname AS col
          FROM pg_class c
          JOIN pg_attribute a ON a.attrelid = c.oid
         WHERE c.relkind = 'r' AND c.relnamespace = 'public'::regnamespace
           AND a.attidentity = 'd'
    LOOP
        EXECUTE format('SELECT COALESCE(MAX(%I), 0) FROM %I', r.col, r.tbl) INTO v_max;
        EXECUTE format('SELECT setval(pg_get_serial_sequence(%L, %L), %s, %L)',
                       r.tbl, r.col, GREATEST(v_max, 1), (v_max > 0));
    END LOOP;
END $$;

ANALYZE;
