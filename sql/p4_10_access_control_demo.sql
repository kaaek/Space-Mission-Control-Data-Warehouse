-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_10_access_control_demo.sql  -  role-based access control on the data marts
-- DBMS    : PostgreSQL 18
-- Usage   : psql -h localhost -U postgres -d space_mission_control -f sql/p4_10_access_control_demo.sql
--
-- role_ops_analyst   (login: ops_user)   -> SELECT on dm_ops only
-- role_comms_analyst (login: comms_user) -> SELECT on dm_comms only
-- Statements marked "DENIED" are EXPECTED to fail; errors are therefore not fatal here.
-- =============================================================================

\set ON_ERROR_STOP off

\echo '--- Privileges granted ---'
SELECT grantee, table_schema, privilege_type, COUNT(*) AS tables
  FROM information_schema.role_table_grants
 WHERE grantee IN ('role_ops_analyst', 'role_comms_analyst')
 GROUP BY grantee, table_schema, privilege_type
 ORDER BY grantee;

\echo
\echo '=== Role role_ops_analyst ==='
SET ROLE role_ops_analyst;
SELECT current_user AS acting_as;
\echo '1. ALLOWED: read its own mart'
SELECT COUNT(*) AS rows_in_dm_ops_fact FROM dm_ops.fact_daily_telemetry;
\echo '2. DENIED: read the other mart'
SELECT COUNT(*) FROM dm_comms.fact_contact_pass;
\echo '3. DENIED: read the operational database'
SELECT COUNT(*) FROM public.telemetry_reading;
\echo '4. DENIED: write to its own mart (read-only)'
DELETE FROM dm_ops.fact_daily_telemetry;
RESET ROLE;

\echo
\echo '=== Role role_comms_analyst ==='
SET ROLE role_comms_analyst;
SELECT current_user AS acting_as;
\echo '1. ALLOWED: read its own mart'
SELECT COUNT(*) AS rows_in_dm_comms_fact FROM dm_comms.fact_contact_pass;
\echo '2. DENIED: read the other mart'
SELECT COUNT(*) FROM dm_ops.fact_daily_telemetry;
\echo '3. DENIED: read the data warehouse'
SELECT COUNT(*) FROM dw.fact_telemetry;
RESET ROLE;
