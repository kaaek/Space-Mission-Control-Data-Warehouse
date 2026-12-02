-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_08_olap_queries.sql  -  OLAP queries answering AQ-01 .. AQ-13
-- DBMS    : PostgreSQL 18
-- Usage   : psql -h localhost -U postgres -d space_mission_control -f sql/p4_08_olap_queries.sql
--
-- AQ-01..AQ-06 run on mart dm_ops (Spacecraft Operations),
-- AQ-07..AQ-10 and AQ-13 run on mart dm_comms (Ground Network Operations),
-- AQ-11..AQ-12 are DRILL-ACROSS queries on the warehouse (both fact tables).
-- Technique legend: [SLICE-DICE] [PIVOT] [DRILL-UP] [DRILL-DOWN] [DRILL-ACROSS]
-- Run AFTER p4_06 and p4_07 (the demo leaves two SCD2 versions in the warehouse).
-- =============================================================================

\pset null '-'

\echo
\echo '==== AQ-01 [SLICE-DICE] Subject: telemetry | Group: operations | Mart: dm_ops'
\echo 'Compare the average battery level of each spacecraft type, per agency country, between Q3 and Q4 2026.'
SELECT s.spacecraft_type, s.agency_country,
       ROUND(SUM(CASE WHEN d.year_quarter = '2026-Q3' THEN f.avg_battery_pct * f.reading_count END)
             / NULLIF(SUM(CASE WHEN d.year_quarter = '2026-Q3' THEN f.reading_count END), 0), 2) AS q3_avg_battery_pct,
       ROUND(SUM(CASE WHEN d.year_quarter = '2026-Q4' THEN f.avg_battery_pct * f.reading_count END)
             / NULLIF(SUM(CASE WHEN d.year_quarter = '2026-Q4' THEN f.reading_count END), 0), 2) AS q4_avg_battery_pct,
       SUM(f.low_battery_readings) AS low_battery_readings
  FROM dm_ops.fact_daily_telemetry f
  JOIN dm_ops.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
  JOIN dm_ops.dim_date d       ON d.date_key = f.date_key
 WHERE d.year_quarter IN ('2026-Q3', '2026-Q4')
 GROUP BY s.spacecraft_type, s.agency_country
 ORDER BY s.spacecraft_type, s.agency_country;

\echo
\echo '==== AQ-02 [DRILL-DOWN to spacecraft within month] Subject: telemetry | Group: operations | Mart: dm_ops'
\echo 'Which three spacecraft recorded the most low-battery readings (< 20 %) in each month?'
SELECT year_month, spacecraft_name, low_battery_readings, rnk
  FROM (SELECT d.year_month, s.spacecraft_name, SUM(f.low_battery_readings) AS low_battery_readings,
               RANK() OVER (PARTITION BY d.year_month ORDER BY SUM(f.low_battery_readings) DESC) AS rnk
          FROM dm_ops.fact_daily_telemetry f
          JOIN dm_ops.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
          JOIN dm_ops.dim_date d       ON d.date_key = f.date_key
         GROUP BY d.year_month, s.spacecraft_name
        HAVING SUM(f.low_battery_readings) > 0) ranked
 WHERE rnk <= 3
 ORDER BY year_month, rnk, spacecraft_name;

\echo
\echo '==== AQ-03 [PIVOT] Subject: telemetry | Group: operations | Mart: dm_ops'
\echo 'Show the average battery level of every spacecraft as a cross-tab: one row per spacecraft, one column per month.'
SELECT s.spacecraft_name,
       ROUND(AVG(CASE WHEN d.month_num = 8  THEN f.avg_battery_pct END), 1) AS aug,
       ROUND(AVG(CASE WHEN d.month_num = 9  THEN f.avg_battery_pct END), 1) AS sep,
       ROUND(AVG(CASE WHEN d.month_num = 10 THEN f.avg_battery_pct END), 1) AS oct,
       ROUND(AVG(CASE WHEN d.month_num = 11 THEN f.avg_battery_pct END), 1) AS nov
  FROM dm_ops.fact_daily_telemetry f
  JOIN dm_ops.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
  JOIN dm_ops.dim_date d       ON d.date_key = f.date_key
 WHERE d.year_num = 2026
 GROUP BY s.spacecraft_name
 ORDER BY s.spacecraft_name;

\echo
\echo '==== AQ-04 [SLICE-DICE with CUBE] Subject: telemetry | Group: operations | Mart: dm_ops'
\echo 'Does solar activity (external sunspot data) degrade the average signal strength, and does the orbit type matter?'
SELECT COALESCE(o.orbit_type, '(all orbits)') AS orbit_type,
       COALESCE(d.solar_activity_level, '(all levels)') AS solar_activity_level,
       ROUND(SUM(f.avg_signal_dbm * f.reading_count) / SUM(f.reading_count), 2) AS avg_signal_dbm,
       SUM(f.reading_count) AS readings
  FROM dm_ops.fact_daily_telemetry f
  JOIN dm_ops.dim_orbit o ON o.orbit_key = f.orbit_key
  JOIN dm_ops.dim_date d  ON d.date_key = f.date_key
 GROUP BY CUBE (o.orbit_type, d.solar_activity_level)
 ORDER BY GROUPING(o.orbit_type), o.orbit_type, GROUPING(d.solar_activity_level), d.solar_activity_level;

\echo
\echo '==== AQ-05a [DRILL-UP with ROLLUP] Subject: telemetry | Group: operations | Mart: dm_ops'
\echo 'How many low-battery readings occurred per year, quarter and month, with sub-totals?'
SELECT COALESCE(d.year_num::TEXT, 'ALL YEARS')       AS year,
       COALESCE(d.quarter_label, 'all quarters')     AS quarter,
       COALESCE(d.month_name, 'all months')          AS month,
       SUM(f.low_battery_readings)                   AS low_battery_readings,
       SUM(f.reading_count)                          AS readings
  FROM dm_ops.fact_daily_telemetry f
  JOIN dm_ops.dim_date d ON d.date_key = f.date_key
 GROUP BY ROLLUP (d.year_num, d.quarter_label, (d.month_num, d.month_name))
 ORDER BY d.year_num, d.quarter_label, d.month_num;

\echo
\echo '==== AQ-05b [DRILL-DOWN] Same question one level lower: the five worst days of October 2026'
SELECT d.full_date, d.day_name, SUM(f.low_battery_readings) AS low_battery_readings
  FROM dm_ops.fact_daily_telemetry f
  JOIN dm_ops.dim_date d ON d.date_key = f.date_key
 WHERE d.year_month = '2026-10'
 GROUP BY d.full_date, d.day_name
 ORDER BY low_battery_readings DESC, d.full_date
 LIMIT 5;

\echo
\echo '==== AQ-06 [SLICE-DICE on an SCD Type 2 dimension] Subject: telemetry | Group: operations | Mart: dm_ops'
\echo 'How did a spacecraft behave before and after its status changed (history kept by the Type 2 dimension)?'
SELECT s.spacecraft_name, s.status, s.is_current,
       TO_CHAR(s.effective_from AT TIME ZONE 'UTC', 'YYYY-MM-DD') AS valid_from,
       COUNT(*) AS spacecraft_days, ROUND(AVG(f.avg_battery_pct), 2) AS avg_battery_pct,
       ROUND(AVG(f.avg_temperature_c), 2) AS avg_temperature_c
  FROM dm_ops.fact_daily_telemetry f
  JOIN dm_ops.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
 WHERE s.spacecraft_id IN (5, 6)
 GROUP BY s.spacecraft_name, s.status, s.is_current, s.effective_from
 ORDER BY s.spacecraft_name, s.effective_from;

\echo
\echo '==== AQ-07 [DRILL-UP with ROLLUP] Subject: contact passes | Group: ground network | Mart: dm_comms'
\echo 'How much data did each ground station downlink, rolled up by agency country and agency?'
SELECT COALESCE(g.agency_country, 'ALL COUNTRIES') AS agency_country,
       COALESCE(g.agency_name, 'all agencies')     AS agency,
       COALESCE(g.station_name, 'all stations')    AS station,
       COUNT(*)                                    AS passes,
       ROUND(SUM(f.data_downlinked_mb) / 1024, 1)  AS data_gb
  FROM dm_comms.fact_contact_pass f
  JOIN dm_comms.dim_ground_station g ON g.station_key = f.station_key
 GROUP BY ROLLUP (g.agency_country, g.agency_name, g.station_name)
 ORDER BY g.agency_country, g.agency_name, g.station_name;

\echo
\echo '==== AQ-08 [SLICE-DICE] Subject: contact passes | Group: ground network | Mart: dm_comms'
\echo 'Are passes during business hours longer or faster than passes at other times, on weekdays versus weekends?'
SELECT d.day_type, CASE WHEN t.is_business_hours THEN 'Business hours' ELSE 'Outside business hours' END AS period,
       COUNT(*) AS passes,
       ROUND(AVG(f.duration_minutes), 2) AS avg_duration_min,
       ROUND(AVG(f.downlink_rate_mb_per_min), 2) AS avg_rate_mb_per_min
  FROM dm_comms.fact_contact_pass f
  JOIN dm_comms.dim_date d        ON d.date_key = f.date_key
  JOIN dm_comms.dim_time_of_day t ON t.time_key = f.time_key
 GROUP BY d.day_type, t.is_business_hours
 ORDER BY d.day_type, period;

\echo
\echo '==== AQ-09 [PIVOT] Subject: contact passes | Group: ground network | Mart: dm_comms'
\echo 'How many passes does each station handle in each part of the day?'
SELECT g.station_name,
       COUNT(CASE WHEN t.day_part = 'Night'     THEN 1 END) AS night,
       COUNT(CASE WHEN t.day_part = 'Morning'   THEN 1 END) AS morning,
       COUNT(CASE WHEN t.day_part = 'Afternoon' THEN 1 END) AS afternoon,
       COUNT(CASE WHEN t.day_part = 'Evening'   THEN 1 END) AS evening,
       COUNT(*) AS total
  FROM dm_comms.fact_contact_pass f
  JOIN dm_comms.dim_ground_station g ON g.station_key = f.station_key
  JOIN dm_comms.dim_time_of_day t    ON t.time_key = f.time_key
 GROUP BY g.station_name
 ORDER BY g.station_name;

\echo
\echo '==== AQ-10 [DRILL-DOWN to station within month] Subject: contact passes | Group: ground network | Mart: dm_comms'
\echo 'Which three stations downlinked the most data in each month?'
SELECT year_month, station_name, data_gb, rnk
  FROM (SELECT d.year_month, g.station_name, ROUND(SUM(f.data_downlinked_mb) / 1024, 1) AS data_gb,
               RANK() OVER (PARTITION BY d.year_month ORDER BY SUM(f.data_downlinked_mb) DESC) AS rnk
          FROM dm_comms.fact_contact_pass f
          JOIN dm_comms.dim_ground_station g ON g.station_key = f.station_key
          JOIN dm_comms.dim_date d           ON d.date_key = f.date_key
         GROUP BY d.year_month, g.station_name) ranked
 WHERE rnk <= 3
 ORDER BY year_month, rnk;

\echo
\echo '==== AQ-13 [SLICE-DICE] Subject: contact passes | Group: ground network | Mart: dm_comms'
\echo 'What share of all downlinked data does each station hemisphere and latitude band carry?'
SELECT g.hemisphere_ns, g.latitude_band, COUNT(DISTINCT g.station_key) AS stations,
       ROUND(SUM(f.data_downlinked_mb) / 1024, 1) AS data_gb,
       ROUND(100.0 * SUM(f.data_downlinked_mb) / SUM(SUM(f.data_downlinked_mb)) OVER (), 1) AS pct_of_total
  FROM dm_comms.fact_contact_pass f
  JOIN dm_comms.dim_ground_station g ON g.station_key = f.station_key
 GROUP BY g.hemisphere_ns, g.latitude_band
 ORDER BY pct_of_total DESC;

\echo
\echo '==== AQ-11 [DRILL-ACROSS] Subjects: telemetry + contact passes | Warehouse: dw (conformed spacecraft and date dimensions)'
\echo 'For October 2026: do spacecraft with weaker signal downlink less data? (both fact tables, same spacecraft and month)'
WITH tel AS (
    SELECT s.spacecraft_id, s.spacecraft_name, d.year_month,
           ROUND(AVG(f.signal_strength_dbm), 1) AS avg_signal_dbm, SUM(f.low_battery_flag) AS low_battery_readings
      FROM dw.fact_telemetry f
      JOIN dw.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
      JOIN dw.dim_date d       ON d.date_key = f.date_key
     WHERE d.year_month = '2026-10'
     GROUP BY s.spacecraft_id, s.spacecraft_name, d.year_month),
con AS (
    SELECT s.spacecraft_id, d.year_month,
           COUNT(*) AS passes, ROUND(SUM(f.data_downlinked_mb) / 1024, 1) AS data_gb,
           ROUND(AVG(f.downlink_rate_mb_per_min), 1) AS avg_rate_mb_per_min
      FROM dw.fact_contact_pass f
      JOIN dw.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
      JOIN dw.dim_date d       ON d.date_key = f.date_key
     WHERE d.year_month = '2026-10'
     GROUP BY s.spacecraft_id, d.year_month)
SELECT tel.spacecraft_name, tel.avg_signal_dbm, tel.low_battery_readings, con.passes, con.data_gb, con.avg_rate_mb_per_min
  FROM tel JOIN con ON con.spacecraft_id = tel.spacecraft_id AND con.year_month = tel.year_month
 ORDER BY tel.avg_signal_dbm;

\echo
\echo '==== AQ-12 [DRILL-ACROSS] Subjects: telemetry + contact passes | Warehouse: dw'
\echo 'Per agency country and day type: average daily low-battery readings next to average daily data downlinked.'
WITH tel AS (
    SELECT s.agency_country, d.day_type, COUNT(DISTINCT d.date_key) AS days, SUM(f.low_battery_flag) AS low_battery_readings
      FROM dw.fact_telemetry f
      JOIN dw.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
      JOIN dw.dim_date d       ON d.date_key = f.date_key
     GROUP BY s.agency_country, d.day_type),
con AS (
    SELECT s.agency_country, d.day_type, SUM(f.data_downlinked_mb) AS data_mb
      FROM dw.fact_contact_pass f
      JOIN dw.dim_spacecraft s ON s.spacecraft_key = f.spacecraft_key
      JOIN dw.dim_date d       ON d.date_key = f.date_key
     GROUP BY s.agency_country, d.day_type)
SELECT tel.agency_country, tel.day_type, tel.days,
       ROUND(tel.low_battery_readings::NUMERIC / tel.days, 1) AS low_battery_per_day,
       ROUND(con.data_mb / tel.days / 1024, 2) AS data_gb_per_day
  FROM tel JOIN con USING (agency_country, day_type)
 ORDER BY tel.agency_country, tel.day_type;
