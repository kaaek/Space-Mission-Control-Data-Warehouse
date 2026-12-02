-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_09_oltp_vs_olap.sql  -  the same question on the OLTP database and on the warehouse
-- DBMS    : PostgreSQL 18
-- Usage   : psql -h localhost -U postgres -d space_mission_control -f sql/p4_09_oltp_vs_olap.sql
--
-- Question: for each agency country and spacecraft type, what is the average
-- battery level and the number of low-battery readings in October 2026?
-- Both queries return the same rows; compare joins, readability and plan/time.
-- =============================================================================

\echo '=== Query A: OLTP (Phase III operational tables) ==='
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, SUMMARY ON)
SELECT ag.country AS agency_country,
       CASE WHEN sa.spacecraft_id IS NOT NULL THEN 'Satellite'
            WHEN pr.spacecraft_id IS NOT NULL THEN 'Probe'
            WHEN cc.spacecraft_id IS NOT NULL THEN 'Crew capsule' END AS spacecraft_type,
       ROUND(AVG(t.battery_level), 2) AS avg_battery_pct,
       COUNT(*) FILTER (WHERE t.battery_level < 20) AS low_battery_readings
  FROM public.telemetry_reading t
  JOIN public.spacecraft s    ON s.spacecraft_id = t.spacecraft_id
  JOIN public.agency ag       ON ag.agency_id = s.agency_id
  LEFT JOIN public.satellite sa    ON sa.spacecraft_id = s.spacecraft_id
  LEFT JOIN public.probe pr        ON pr.spacecraft_id = s.spacecraft_id
  LEFT JOIN public.crew_capsule cc ON cc.spacecraft_id = s.spacecraft_id
 WHERE EXTRACT(YEAR FROM t.reading_time AT TIME ZONE 'UTC') = 2026
   AND EXTRACT(MONTH FROM t.reading_time AT TIME ZONE 'UTC') = 10
 GROUP BY ag.country, 2
 ORDER BY 1, 2;

\echo
\echo '=== Query B: OLAP (data warehouse star schema) ==='
EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, SUMMARY ON)
SELECT s.agency_country, s.spacecraft_type,
       ROUND(AVG(f.battery_level_pct), 2) AS avg_battery_pct,
       SUM(f.low_battery_flag) AS low_battery_readings
  FROM dw.fact_telemetry f
  JOIN dw.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
  JOIN dw.dim_date d       ON d.date_key = f.date_key
 WHERE d.year_month = '2026-10'
 GROUP BY s.agency_country, s.spacecraft_type
 ORDER BY 1, 2;

\echo
\echo '=== Result check: both queries return the same figures ==='
SELECT 'OLTP' AS source, ag.country AS agency_country,
       CASE WHEN sa.spacecraft_id IS NOT NULL THEN 'Satellite' WHEN pr.spacecraft_id IS NOT NULL THEN 'Probe'
            WHEN cc.spacecraft_id IS NOT NULL THEN 'Crew capsule' END AS spacecraft_type,
       ROUND(AVG(t.battery_level), 2) AS avg_battery_pct, COUNT(*) FILTER (WHERE t.battery_level < 20) AS low_battery_readings
  FROM public.telemetry_reading t
  JOIN public.spacecraft s ON s.spacecraft_id = t.spacecraft_id JOIN public.agency ag ON ag.agency_id = s.agency_id
  LEFT JOIN public.satellite sa ON sa.spacecraft_id = s.spacecraft_id LEFT JOIN public.probe pr ON pr.spacecraft_id = s.spacecraft_id
  LEFT JOIN public.crew_capsule cc ON cc.spacecraft_id = s.spacecraft_id
 WHERE EXTRACT(YEAR FROM t.reading_time AT TIME ZONE 'UTC') = 2026 AND EXTRACT(MONTH FROM t.reading_time AT TIME ZONE 'UTC') = 10
 GROUP BY ag.country, 3
UNION ALL
SELECT 'DW', s.agency_country, s.spacecraft_type, ROUND(AVG(f.battery_level_pct), 2), SUM(f.low_battery_flag)
  FROM dw.fact_telemetry f JOIN dw.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key JOIN dw.dim_date d ON d.date_key = f.date_key
 WHERE d.year_month = '2026-10'
 GROUP BY s.agency_country, s.spacecraft_type
ORDER BY 2, 3, 1;
