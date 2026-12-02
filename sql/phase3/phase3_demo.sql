-- Statements used for the screenshots of Chapter 4 (run after the schema and seed scripts).
-- Some statements fail ON PURPOSE to demonstrate constraints and triggers.

-- 03_tables: All 29 tables created by the script
\dt

-- 04_d_spacecraft: Structure of the spacecraft table: types, defaults, CHECK, UNIQUE, foreign keys and the actions on delete
\d spacecraft

-- 05_d_contact_pass: contact_pass: composite key, CHECK and the EXCLUDE constraint that forbids overlapping passes
\d contact_pass

-- 06_d_mission_budget: mission_budget: 1:1 with mission (UNIQUE), DEFAULT values and CHECK constraints
\d mission_budget

-- 07_constraint_summary: Number of constraints of each kind, taken from the system catalog
SELECT CASE contype WHEN 'p' THEN 'PRIMARY KEY' WHEN 'f' THEN 'FOREIGN KEY'
                    WHEN 'u' THEN 'UNIQUE' WHEN 'c' THEN 'CHECK'
                    WHEN 'n' THEN 'NOT NULL' WHEN 'x' THEN 'EXCLUDE' END AS constraint_type,
       COUNT(*) AS total
FROM pg_constraint
WHERE connamespace = 'public'::regnamespace AND contype IN ('p','f','u','c','n','x')
GROUP BY contype
ORDER BY total DESC;

-- 08_fk_actions: Referential actions chosen for the foreign keys (a = RESTRICT/NO ACTION, c = CASCADE, n = SET NULL)
SELECT CASE confdeltype WHEN 'a' THEN 'NO ACTION' WHEN 'r' THEN 'RESTRICT'
                        WHEN 'c' THEN 'CASCADE' WHEN 'n' THEN 'SET NULL' END AS on_delete,
       COUNT(*) AS foreign_keys
FROM pg_constraint
WHERE contype = 'f' AND connamespace = 'public'::regnamespace
GROUP BY confdeltype
ORDER BY foreign_keys DESC;

-- 09_indexes: The indexes created by the script (foreign-key indexes and performance indexes)
SELECT tablename, indexname FROM pg_indexes
WHERE schemaname = 'public' AND indexname LIKE 'idx\_%'
ORDER BY tablename, indexname;

-- 09b_fk_index_check: Verification query: foreign keys whose columns are NOT the leading columns of some index (empty result = every foreign key is indexed)
SELECT c.conrelid::regclass AS table_name, c.conname AS foreign_key_without_leading_index
FROM pg_constraint c
WHERE c.contype = 'f' AND c.connamespace = 'public'::regnamespace
  AND NOT EXISTS (SELECT 1 FROM pg_index i
                  WHERE i.indrelid = c.conrelid
                    AND (i.indkey::int2[])[0:cardinality(c.conkey)-1] = c.conkey);

-- 10_explain_before: Low-battery query WITHOUT the partial index: the planner must scan the whole table
DROP INDEX IF EXISTS idx_telemetry_low_battery;
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF)
SELECT spacecraft_id, reading_time, battery_level
FROM telemetry_reading
WHERE battery_level < 20;

-- 11_explain_after: The same query WITH the partial index: only the matching rows are read
CREATE INDEX idx_telemetry_low_battery ON telemetry_reading (battery_level)
    WHERE battery_level < 20;
ANALYZE telemetry_reading;
EXPLAIN (ANALYZE, COSTS OFF, TIMING OFF, BUFFERS OFF)
SELECT spacecraft_id, reading_time, battery_level
FROM telemetry_reading
WHERE battery_level < 20;

-- 12_view_spacecraft: View v_spacecraft_overview
SELECT spacecraft, spacecraft_type AS type, agency, status, orbit_type AS orbit,
       days_since_launch AS days
FROM v_spacecraft_overview
ORDER BY spacecraft_id;

-- 13_view_budget: View v_mission_budget_status
SELECT mission, status, remaining_amount, percent_spent AS pct_spent,
       mission_duration_days AS days
FROM v_mission_budget_status
ORDER BY percent_spent DESC;

-- 14_view_conjunction: View v_high_risk_conjunctions
SELECT time_of_closest_approach::DATE AS date, spacecraft, catalog_number AS debris,
       miss_distance AS miss_km, collision_probability AS probability, severity
FROM v_high_risk_conjunctions;

-- 15_view_roster: View v_astronaut_roster
SELECT astronaut, agency, age, is_active AS active, missions_flown AS missions,
       programs_completed AS programs
FROM v_astronaut_roster ORDER BY astronaut_id;

-- 16_view_launch: View v_launch_summary
SELECT launch_id AS id, launch_datetime::DATE AS launch_date, rocket, outcome,
       spacecraft_carried AS n, total_payload_mass AS payload, payload_capacity AS capacity
FROM v_launch_summary
ORDER BY launch_id;

-- 17_proc_launch_ok: sp_register_launch (uses a FOREACH loop): success, then the launch appears in the view
CALL sp_register_launch(2, 1, '2026-12-01 10:00:00+00', 'Success', ARRAY[8]);
SELECT launch_id AS id, rocket, spacecraft_carried AS n, total_payload_mass AS payload,
       payload_capacity AS capacity
FROM v_launch_summary WHERE launch_id = (SELECT MAX(launch_id) FROM launch);
SELECT spacecraft_id, name, status, launch_id FROM spacecraft WHERE spacecraft_id = 8;

-- 18_proc_launch_fail: sp_register_launch rejects invalid input; each failed call leaves no trace
CALL sp_register_launch(8, 9, '2026-12-05 10:00:00+00', 'Success', ARRAY[2]);
CALL sp_register_launch(8, 9, '2026-12-05 10:00:00+00', 'Success', ARRAY[]::INTEGER[]);
SELECT COUNT(*) AS launches_in_database FROM launch;

-- 19_proc_close_mission: sp_close_mission: closes a mission, then refuses to close it twice or with a bad date
CALL sp_close_mission(9, DATE '2026-11-07');
SELECT mission_id, name, status, end_date FROM mission WHERE mission_id = 9;
CALL sp_close_mission(9);
CALL sp_close_mission(10, DATE '2020-01-01');

-- 20_proc_expense: sp_record_expense: records spending and blocks overspending
SELECT approved_amount, spent_to_date FROM mission_budget WHERE mission_id = 3;
CALL sp_record_expense(3, 15000000);
SELECT approved_amount, spent_to_date FROM mission_budget WHERE mission_id = 3;
CALL sp_record_expense(3, 999000000);

-- 20b_functions: Scalar functions that compute derived attributes
SELECT launch_id, fn_total_payload_mass(launch_id) AS total_payload_mass_kg
FROM launch WHERE launch_id IN (1, 4, 10) ORDER BY launch_id;
SELECT mission_id, name, fn_mission_crew_count(mission_id) AS crew_size
FROM mission WHERE mission_id IN (1, 7, 8) ORDER BY mission_id;

-- 21_trg_commander: Trigger: a mission commander must be in the mission crew (checked at commit)
INSERT INTO mission (name, objective, start_date, status, agency_id, astronaut_id)
VALUES ('Test Mission A', 'Trigger demo', '2027-01-01', 'Planned', 1, 9);
SELECT COUNT(*) AS test_missions_stored FROM mission WHERE name = 'Test Mission A';

-- 22_trg_retired: Trigger: an astronaut cannot be assigned after retiring (passing case first, then the failing one)
BEGIN;
INSERT INTO crew_assignment (astronaut_id, mission_id, role, assigned_date)
VALUES (9, 7, 'Flight Engineer', '2023-03-01');
INSERT INTO crew_assignment (astronaut_id, mission_id, role, assigned_date)
VALUES (8, 7, 'Pilot', '2023-03-01');
ROLLBACK;

-- 23_trg_manager: Trigger: a station manager must work for the operating agency
INSERT INTO ground_station (name, latitude, longitude, elevation, antenna_count, agency_id, controller_id)
VALUES ('Demo Station', 10, 10, 100, 1, 1, 6);

-- 24_trg_subtype: Trigger: a spacecraft belongs to exactly one subtype (disjoint and total)
INSERT INTO probe (spacecraft_id, target_body, propulsion_type) VALUES (1, 'Moon', 'Chemical');
BEGIN;
INSERT INTO spacecraft (name, manufacturer, launch_mass, agency_id)
VALUES ('Orphan Craft', 'Demo', 100, 1);
COMMIT;

-- 21b_trg_commander_ok: The same rule satisfied: mission, primary spacecraft, crew and commander inserted in one transaction (order does not matter because the check is deferred to COMMIT)
BEGIN;
INSERT INTO mission (name, objective, start_date, status, agency_id, astronaut_id)
VALUES ('Demo Crewed Mission', 'Deferred-trigger demo', '2027-02-01', 'Planned', 1, 9);
INSERT INTO mission_assignment (spacecraft_id, mission_id, role)
VALUES (15, currval(pg_get_serial_sequence('mission', 'mission_id')), 'Primary');
INSERT INTO crew_assignment (astronaut_id, mission_id, role)
VALUES (9, currval(pg_get_serial_sequence('mission', 'mission_id')), 'Commander');
COMMIT;
SELECT m.name, a.last_name AS commander, m.status
FROM mission m JOIN astronaut a USING (astronaut_id)
WHERE m.name = 'Demo Crewed Mission';

-- 24b_trg_language: Trigger: every astronaut must speak at least one language (BR-09)
INSERT INTO astronaut (first_name, last_name, date_of_birth, nationality, agency_id)
VALUES ('No', 'Language', '1990-01-01', 'Demo', 1);
DELETE FROM astronaut_languages_spoken WHERE astronaut_id = 1;

-- 24c_trg_launch: Trigger: every launch must carry at least one spacecraft (BR-01)
INSERT INTO launch (launch_datetime, outcome, site_id, rocket_id)
VALUES ('2027-01-15 12:00:00+00', 'Success', 1, 1);
UPDATE spacecraft SET launch_id = NULL, orbit_id = NULL WHERE spacecraft_id = 4;

-- 24d_trg_primary: Trigger: every mission must have a primary spacecraft (BR-08)
INSERT INTO mission (name, objective, start_date, agency_id)
VALUES ('Mission Without Primary', 'Trigger demo', '2027-03-01', 1);
DELETE FROM mission_assignment WHERE mission_id = 1 AND role = 'Primary';

-- 25_constraints_fail: Declarative constraints rejecting bad data (CHECK, FOREIGN KEY, EXCLUDE, UNIQUE)
INSERT INTO agency (name, country, type, founded_year) VALUES ('Demo Agency', 'X', 'Private', 2000);
DELETE FROM agency WHERE agency_id = 1;
INSERT INTO contact_pass (spacecraft_id, station_id, start_time, end_time)
VALUES (1, 1, '2026-11-05 03:05:00+00', '2026-11-05 03:20:00+00');
INSERT INTO agency (name, country, type, founded_year) VALUES ('NASA', 'US', 'Government', 1958);

-- 26_cascade: ON DELETE CASCADE in action (rolled back afterwards)
BEGIN;
SELECT (SELECT COUNT(*) FROM instrument WHERE spacecraft_id = 4) AS instruments_before,
       (SELECT COUNT(*) FROM telemetry_reading WHERE spacecraft_id = 4) AS telemetry_before;
DELETE FROM spacecraft WHERE spacecraft_id = 4;
SELECT (SELECT COUNT(*) FROM instrument WHERE spacecraft_id = 4) AS instruments_after,
       (SELECT COUNT(*) FROM telemetry_reading WHERE spacecraft_id = 4) AS telemetry_after;
ROLLBACK;
