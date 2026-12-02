-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_06_run_initial_load.sql  -  run the initial load and the first data mart refresh
-- DBMS    : PostgreSQL 18
-- Usage   : psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f sql/p4_06_run_initial_load.sql
--
-- Prerequisite: p4_04_load_external.sql has filled stg.ext_sunspot_raw.
-- 1. runs the initial load, injecting the demonstration data-quality problems;
-- 2. fills the two data marts and prints the log, DQ log and reconciliation.
-- IDEMPOTENT: the warehouse is emptied and rebuilt on every run.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;

CALL etl.initial_load(p_inject_dq => TRUE);
CALL etl.refresh_marts();

\echo '--- ETL run log (latest initial load) ---'
SELECT step_name, ROUND(EXTRACT(EPOCH FROM end_time - start_time) * 1000) AS ms,
       rows_inserted AS ins, rows_updated AS upd, rows_rejected AS rej, status, LEFT(message, 44) AS message
  FROM etl.run_log
 WHERE run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE run_type = 'INITIAL')
 ORDER BY log_id;

\echo '--- Data-quality issues detected and handled ---'
SELECT LEFT(table_name, 20) AS table_name, issue_type, rows_detected AS detected, rows_corrected AS corrected, rows_rejected AS rejected, LEFT(rule_applied, 38) AS rule_applied
  FROM etl.dq_issue_log
 WHERE run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE run_type = 'INITIAL')
 ORDER BY issue_id;

\echo '--- Reconciliation: source vs warehouse ---'
SELECT * FROM etl.v_reconciliation;
