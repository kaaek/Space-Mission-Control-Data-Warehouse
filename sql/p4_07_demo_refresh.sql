-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_07_demo_refresh.sql  -  demonstration of the refresh load and SCD Type 2
-- DBMS    : PostgreSQL 18
-- Usage   : run from the project root folder:
--           psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f sql/p4_07_demo_refresh.sql
--
-- Self-contained and repeatable: it first restores the operational demo rows to
-- their baseline and rebuilds the warehouse, then
--   1. adds NEW transactions (telemetry + contact passes) to the OLTP database,
--   2. CHANGES an SCD attribute (spacecraft status) in the OLTP database,
--   3. runs etl.refresh_load() and shows the BEFORE / AFTER states,
--   4. refreshes the data marts and shows they now contain the new data.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;

-- 0. Baseline: remove demo rows, restore the two demo spacecraft, rebuild.
DELETE FROM public.telemetry_reading WHERE reading_time >= TIMESTAMPTZ '2026-11-08 00:00:00+00';
DELETE FROM public.contact_pass      WHERE start_time   >= TIMESTAMPTZ '2026-11-08 00:00:00+00';
UPDATE public.spacecraft SET status = 'Active',  decommission_date = NULL WHERE spacecraft_id = 5;
UPDATE public.spacecraft SET status = 'Standby', decommission_date = NULL WHERE spacecraft_id = 6;
CALL etl.initial_load(p_inject_dq => TRUE);
CALL etl.refresh_marts();

\echo
\echo '=================== BEFORE the refresh ==================='
\echo '--- SCD2 dimension rows of spacecraft 5 (Starlink-1007) and 6 (IRNSS-1I) ---'
SELECT spacecraft_key AS sc_key, spacecraft_id AS sc_id, spacecraft_name, status, decommission_date,
       TO_CHAR(effective_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS eff_from,
       CASE WHEN effective_to > TIMESTAMPTZ '9000-01-01' THEN 'open'
            ELSE TO_CHAR(effective_to AT TIME ZONE 'UTC', 'YYYY-MM-DD') END AS eff_to,
       is_current
  FROM dw.dim_spacecraft WHERE spacecraft_id IN (5, 6) ORDER BY spacecraft_id, spacecraft_key;

\echo '--- Row counts and latest loaded day ---'
SELECT 'dw.fact_telemetry' AS object, COUNT(*) AS row_count, (SELECT MAX(full_date) FROM dw.fact_telemetry f JOIN dw.dim_date d USING (date_key)) AS latest_day FROM dw.fact_telemetry
UNION ALL SELECT 'dw.fact_contact_pass', COUNT(*), (SELECT MAX(full_date) FROM dw.fact_contact_pass f JOIN dw.dim_date d USING (date_key)) FROM dw.fact_contact_pass
UNION ALL SELECT 'dm_ops.fact_daily_telemetry', COUNT(*), (SELECT MAX(full_date) FROM dm_ops.fact_daily_telemetry f JOIN dm_ops.dim_date d USING (date_key)) FROM dm_ops.fact_daily_telemetry
UNION ALL SELECT 'dm_comms.fact_contact_pass', COUNT(*), (SELECT MAX(full_date) FROM dm_comms.fact_contact_pass f JOIN dm_comms.dim_date d USING (date_key)) FROM dm_comms.fact_contact_pass;

-- 1. New transactions in the operational database:
--    two days BEFORE today's change (2026-11-08/09) and today (UTC) AFTER it, hourly readings
INSERT INTO public.telemetry_reading (spacecraft_id, reading_time, battery_level, temperature, signal_strength)
SELECT s.spacecraft_id, h.ts,
       LEAST(100, GREATEST(8, ROUND((72 + 20 * SIN(2 * PI() * EXTRACT(EPOCH FROM h.ts) / 5760.0 + s.spacecraft_id)
                + 12 * (public.p4_rand('b' || s.spacecraft_id || h.ts::TEXT) - 0.5))::NUMERIC, 2))),
       LEAST(20, GREATEST(-60, ROUND((-20 + 25 * SIN(2 * PI() * EXTRACT(EPOCH FROM h.ts) / 5760.0 + s.spacecraft_id + 1)
                + 10 * (public.p4_rand('t' || s.spacecraft_id || h.ts::TEXT) - 0.5))::NUMERIC, 2))),
       LEAST(-80, GREATEST(-110, ROUND((CASE WHEN o.orbit_id IS NOT NULL THEN -88 ELSE -101 END
                + 8 * (public.p4_rand('s' || s.spacecraft_id || h.ts::TEXT) - 0.5))::NUMERIC, 2)))
  FROM (SELECT DISTINCT spacecraft_id FROM public.telemetry_reading) d
  JOIN public.spacecraft s ON s.spacecraft_id = d.spacecraft_id
  LEFT JOIN public.orbit o ON o.orbit_id = s.orbit_id
 CROSS JOIN LATERAL (
        SELECT generate_series(TIMESTAMPTZ '2026-11-08 00:00:00+00', TIMESTAMPTZ '2026-11-09 23:00:00+00', INTERVAL '1 hour')
        UNION ALL
        SELECT generate_series(DATE_TRUNC('day', now() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC',
                               DATE_TRUNC('day', now() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC' + INTERVAL '23 hours', INTERVAL '1 hour')
   ) AS h(ts)
ON CONFLICT DO NOTHING;

INSERT INTO public.contact_pass (spacecraft_id, station_id, start_time, end_time, data_downlinked)
SELECT sc.spacecraft_id, 1 + (sc.spacecraft_id + k.slot) % 6,
       dday.d + (k.slot * 8 + 1) * INTERVAL '1 hour',
       dday.d + (k.slot * 8 + 1) * INTERVAL '1 hour' + INTERVAL '12 minutes',
       ROUND((300 + 1500 * public.p4_rand('v' || sc.spacecraft_id || dday.d::TEXT || k.slot))::NUMERIC, 2)
  FROM (SELECT DISTINCT spacecraft_id FROM public.telemetry_reading) sc
 CROSS JOIN (VALUES (TIMESTAMPTZ '2026-11-08 00:00:00+00'), (TIMESTAMPTZ '2026-11-09 00:00:00+00'),
                    (DATE_TRUNC('day', now() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC')) AS dday(d)
 CROSS JOIN generate_series(0, 1) AS k(slot)
ON CONFLICT DO NOTHING;

-- 2. A slowly changing attribute changes in the OLTP database
UPDATE public.spacecraft SET status = 'Decommissioned', decommission_date = (now() AT TIME ZONE 'UTC')::DATE
 WHERE spacecraft_id = 5;
UPDATE public.spacecraft SET status = 'Active' WHERE spacecraft_id = 6;

-- 3. Refresh the warehouse (only new / changed data is processed)
CALL etl.refresh_load();

\echo
\echo '=================== AFTER the refresh (marts NOT yet refreshed) ==================='
\echo '--- SCD2 dimension rows: a new version was opened, the old one closed ---'
SELECT spacecraft_key AS sc_key, spacecraft_id AS sc_id, spacecraft_name, status, decommission_date,
       TO_CHAR(effective_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS eff_from,
       CASE WHEN effective_to > TIMESTAMPTZ '9000-01-01' THEN 'open'
            ELSE TO_CHAR(effective_to AT TIME ZONE 'UTC', 'YYYY-MM-DD') END AS eff_to,
       is_current
  FROM dw.dim_spacecraft WHERE spacecraft_id IN (5, 6) ORDER BY spacecraft_id, spacecraft_key;

\echo '--- History is preserved: facts of spacecraft 5 point to the version valid when they happened ---'
SELECT d.spacecraft_key AS sc_key, d.status, TO_CHAR(d.effective_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS eff_from,
       COUNT(*) AS telemetry_facts, MIN(dd.full_date) AS first_day, MAX(dd.full_date) AS last_day
  FROM dw.fact_telemetry f
  JOIN dw.dim_spacecraft d ON d.spacecraft_key = f.spacecraft_key
  JOIN dw.dim_date dd      ON dd.date_key = f.date_key
 WHERE d.spacecraft_id = 5
 GROUP BY d.spacecraft_key, d.status, d.effective_from ORDER BY d.spacecraft_key;

\echo '--- Row counts: warehouse has the new rows, marts still show the old state ---'
SELECT 'dw.fact_telemetry' AS object, COUNT(*) AS row_count, (SELECT MAX(full_date) FROM dw.fact_telemetry f JOIN dw.dim_date d USING (date_key)) AS latest_day FROM dw.fact_telemetry
UNION ALL SELECT 'dw.fact_contact_pass', COUNT(*), (SELECT MAX(full_date) FROM dw.fact_contact_pass f JOIN dw.dim_date d USING (date_key)) FROM dw.fact_contact_pass
UNION ALL SELECT 'dm_ops.fact_daily_telemetry', COUNT(*), (SELECT MAX(full_date) FROM dm_ops.fact_daily_telemetry f JOIN dm_ops.dim_date d USING (date_key)) FROM dm_ops.fact_daily_telemetry
UNION ALL SELECT 'dm_comms.fact_contact_pass', COUNT(*), (SELECT MAX(full_date) FROM dm_comms.fact_contact_pass f JOIN dm_comms.dim_date d USING (date_key)) FROM dm_comms.fact_contact_pass;

\echo '--- ETL log of the refresh run ---'
SELECT step_name, ROUND(EXTRACT(EPOCH FROM end_time - start_time) * 1000) AS ms,
       rows_inserted AS ins, rows_updated AS upd, rows_rejected AS rej, status, LEFT(message, 44) AS message
  FROM etl.run_log WHERE run_id = (SELECT MAX(run_id) FROM etl.run_log WHERE run_type = 'REFRESH') ORDER BY log_id;

-- 4. Refresh the dependent data marts from the warehouse
CALL etl.refresh_marts();

\echo
\echo '=================== AFTER the mart refresh ==================='
SELECT 'dw.fact_telemetry' AS object, COUNT(*) AS row_count, (SELECT MAX(full_date) FROM dw.fact_telemetry f JOIN dw.dim_date d USING (date_key)) AS latest_day FROM dw.fact_telemetry
UNION ALL SELECT 'dw.fact_contact_pass', COUNT(*), (SELECT MAX(full_date) FROM dw.fact_contact_pass f JOIN dw.dim_date d USING (date_key)) FROM dw.fact_contact_pass
UNION ALL SELECT 'dm_ops.fact_daily_telemetry', COUNT(*), (SELECT MAX(full_date) FROM dm_ops.fact_daily_telemetry f JOIN dm_ops.dim_date d USING (date_key)) FROM dm_ops.fact_daily_telemetry
UNION ALL SELECT 'dm_comms.fact_contact_pass', COUNT(*), (SELECT MAX(full_date) FROM dm_comms.fact_contact_pass f JOIN dm_comms.dim_date d USING (date_key)) FROM dm_comms.fact_contact_pass;

\echo '--- Reconciliation after the refresh ---'
SELECT * FROM etl.v_reconciliation;
