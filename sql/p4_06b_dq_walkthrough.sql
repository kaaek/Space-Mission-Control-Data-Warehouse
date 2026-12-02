-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_06b_dq_walkthrough.sql  -  detect and correct data-quality problems step by step
-- DBMS    : PostgreSQL 18
-- Usage   : psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f sql/p4_06b_dq_walkthrough.sql
--
-- Runs the extraction and the (demonstration) damage of the STAGED data by hand, shows the
-- problems, runs the cleansing procedure and shows the staged data again.  The warehouse is
-- rebuilt at the end (initial load + mart refresh) so the system is left in a consistent state.
-- IDEMPOTENT.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;
\pset null '-'

SELECT nextval('etl.seq_run_id') AS run_id \gset
CALL etl.extract_sources(:run_id, 'INITIAL');
CALL etl.inject_dq_problems(:run_id, 'INITIAL');

\echo
\echo '######## BEFORE CLEANSING ########'
\echo '--- Problem 1: inconsistent spelling (agency, country, status) ---'
SELECT spacecraft_id, '[' || agency_name || ']' AS agency_name, agency_country, '[' || status || ']' AS status
  FROM stg.stg_spacecraft WHERE spacecraft_id IN (1, 2, 3, 4, 12) ORDER BY spacecraft_id;
\echo '--- Problem 2: duplicate telemetry rows ---'
SELECT spacecraft_id, reading_time, COUNT(*) AS copies FROM stg.stg_telemetry
 GROUP BY spacecraft_id, reading_time HAVING COUNT(*) > 1 ORDER BY reading_time DESC, spacecraft_id LIMIT 5;
SELECT COUNT(*) AS duplicated_keys FROM (SELECT 1 FROM stg.stg_telemetry GROUP BY spacecraft_id, reading_time HAVING COUNT(*) > 1) d;
\echo '--- Problem 3: missing temperature ---'
SELECT spacecraft_id, reading_time, battery_level, temperature, signal_strength
  FROM stg.stg_telemetry WHERE temperature IS NULL ORDER BY spacecraft_id, reading_time LIMIT 5;
SELECT COUNT(*) AS rows_with_null_temperature FROM stg.stg_telemetry WHERE temperature IS NULL;
\echo '--- Problem 4: out-of-range battery level (valid range 0-100 %) ---'
SELECT spacecraft_id, reading_time, battery_level FROM stg.stg_telemetry
 WHERE battery_level NOT BETWEEN 0 AND 100 ORDER BY spacecraft_id, reading_time LIMIT 5;
SELECT COUNT(*) AS rows_out_of_range FROM stg.stg_telemetry WHERE battery_level NOT BETWEEN 0 AND 100;
\echo '--- Problem 5: duplicate and negative contact passes ---'
SELECT (SELECT COUNT(*) FROM (SELECT 1 FROM stg.stg_contact_pass GROUP BY spacecraft_id, station_id, start_time HAVING COUNT(*) > 1) d) AS duplicated_passes,
       (SELECT COUNT(*) FROM stg.stg_contact_pass WHERE data_downlinked < 0) AS negative_data_downlinked;

CALL etl.cleanse_staging(:run_id, 'INITIAL');

\echo
\echo '######## AFTER CLEANSING ########'
SELECT spacecraft_id, '[' || agency_name || ']' AS agency_name, agency_country, '[' || status || ']' AS status
  FROM stg.stg_spacecraft WHERE spacecraft_id IN (1, 2, 3, 4, 12) ORDER BY spacecraft_id;
SELECT (SELECT COUNT(*) FROM (SELECT 1 FROM stg.stg_telemetry GROUP BY spacecraft_id, reading_time HAVING COUNT(*) > 1) d) AS duplicated_keys,
       (SELECT COUNT(*) FROM stg.stg_telemetry WHERE temperature IS NULL) AS null_temperature,
       (SELECT COUNT(*) FROM stg.stg_telemetry WHERE battery_level NOT BETWEEN 0 AND 100) AS out_of_range,
       (SELECT COUNT(*) FROM (SELECT 1 FROM stg.stg_contact_pass GROUP BY spacecraft_id, station_id, start_time HAVING COUNT(*) > 1) d) AS duplicated_passes,
       (SELECT COUNT(*) FROM stg.stg_contact_pass WHERE data_downlinked < 0) AS negative_data;
\echo '--- Rejected rows are kept for inspection ---'
SELECT table_name, natural_key, reason FROM stg.dq_reject ORDER BY reject_id LIMIT 6;
\echo '--- Data-quality log of this run ---'
SELECT table_name, issue_type, rows_detected AS detected, rows_corrected AS corrected, rows_rejected AS rejected
  FROM etl.dq_issue_log WHERE run_id = :run_id ORDER BY issue_id;

-- Leave the system consistent: rebuild the warehouse and the marts.
CALL etl.initial_load(p_inject_dq => TRUE);
CALL etl.refresh_marts();
