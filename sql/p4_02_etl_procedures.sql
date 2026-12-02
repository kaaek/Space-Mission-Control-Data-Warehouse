-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Space Mission Control: Data Warehouse
-- Authors : Rayna Mhanna (202404585), Khalil El Kaaki (202402880)
-- Script  : p4_02_etl_procedures.sql  -  the complete ETL as stored procedures
-- DBMS    : PostgreSQL 18
-- Usage   : psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f p4_02_etl_procedures.sql
--
-- Entry points
--   CALL etl.initial_load(p_inject_dq => TRUE|FALSE);   -- empties and fills the warehouse
--   CALL etl.refresh_load();                            -- loads only new / changed data
--   SELECT * FROM etl.v_reconciliation;                 -- source vs warehouse totals
--
-- Internal steps (each writes one row to etl.run_log):
--   load_time_of_day, load_calendar (WHILE loop), enrich_calendar_external,
--   extract_sources, inject_dq_problems (demo only), cleanse_staging,
--   load_dim_orbit, load_dim_ground_station, load_dim_spacecraft (SCD Type 2),
--   load_fact_telemetry, load_fact_contact_pass.
--
-- IDEMPOTENT: CREATE OR REPLACE everywhere; the procedures can be re-run at any time.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Helpers
-- ---------------------------------------------------------------------------

-- Key used to match spellings: lower case, letters and digits only.
CREATE OR REPLACE FUNCTION etl.std_key(p_text TEXT)
RETURNS TEXT
LANGUAGE sql IMMUTABLE
AS $$ SELECT LOWER(REGEXP_REPLACE(COALESCE(p_text, ''), '[^a-zA-Z0-9]', '', 'g')) $$;

-- Text form of a timestamp used inside natural keys of rejected rows (UTC).
CREATE OR REPLACE FUNCTION etl.nk_ts(p_ts TIMESTAMPTZ)
RETURNS TEXT
LANGUAGE sql STABLE
AS $$ SELECT TO_CHAR(p_ts AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS') $$;

-- One row in the ETL run log.
CREATE OR REPLACE PROCEDURE etl.log_step(
    p_run_id BIGINT, p_run_type TEXT, p_step TEXT, p_start TIMESTAMPTZ,
    p_ins INTEGER DEFAULT 0, p_upd INTEGER DEFAULT 0, p_rej INTEGER DEFAULT 0,
    p_status TEXT DEFAULT 'SUCCESS', p_msg TEXT DEFAULT NULL)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO etl.run_log (run_id, run_type, step_name, start_time, end_time,
                             rows_inserted, rows_updated, rows_rejected, status, message)
    VALUES (p_run_id, p_run_type, p_step, p_start, clock_timestamp(),
            p_ins, p_upd, p_rej, p_status, p_msg);
END;
$$;

-- One row in the data-quality issue log.
CREATE OR REPLACE PROCEDURE etl.log_dq(
    p_run_id BIGINT, p_table TEXT, p_issue TEXT,
    p_detected INTEGER, p_corrected INTEGER, p_rejected INTEGER, p_rule TEXT)
LANGUAGE plpgsql
AS $$
BEGIN
    INSERT INTO etl.dq_issue_log (run_id, table_name, issue_type, rows_detected, rows_corrected, rows_rejected, rule_applied)
    VALUES (p_run_id, p_table, p_issue, p_detected, p_corrected, p_rejected, p_rule);
END;
$$;

-- ---------------------------------------------------------------------------
-- 1. Calendar dimension.  ACTIVE transformation generated with a WHILE loop:
--    one iteration produces one row (day) of dw.dim_date.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_calendar(p_run_id BIGINT, p_run_type TEXT, p_start DATE, p_end DATE)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0    TIMESTAMPTZ := clock_timestamp();
    v_day   DATE := p_start;
    v_cnt   INTEGER;
    v_ins   INTEGER := 0;
    v_dow   INTEGER;
    v_qtr   INTEGER;
    v_days  TEXT[] := ARRAY['Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'];
    v_mons  TEXT[] := ARRAY['January','February','March','April','May','June','July','August','September','October','November','December'];
BEGIN
    WHILE v_day <= p_end LOOP
        v_dow := EXTRACT(ISODOW FROM v_day);
        v_qtr := EXTRACT(QUARTER FROM v_day);
        INSERT INTO dw.dim_date (full_date, day_of_week_num, day_name, day_type, day_of_month, day_of_year,
                                 week_of_year, month_num, month_name, year_month, quarter_num, quarter_label,
                                 year_quarter, year_num, is_month_end)
        VALUES (v_day, v_dow, v_days[v_dow],
                CASE WHEN v_dow IN (6, 7) THEN 'Weekend' ELSE 'Weekday' END,
                EXTRACT(DAY FROM v_day), EXTRACT(DOY FROM v_day), EXTRACT(WEEK FROM v_day),
                EXTRACT(MONTH FROM v_day), v_mons[EXTRACT(MONTH FROM v_day)::INT],
                TO_CHAR(v_day, 'YYYY-MM'), v_qtr, 'Q' || v_qtr,
                TO_CHAR(v_day, 'YYYY') || '-Q' || v_qtr, EXTRACT(YEAR FROM v_day),
                EXTRACT(DAY FROM v_day + 1) = 1)
        ON CONFLICT (full_date) DO NOTHING;
        GET DIAGNOSTICS v_cnt = ROW_COUNT;
        v_ins := v_ins + v_cnt;
        v_day := v_day + 1;
    END LOOP;
    CALL etl.log_step(p_run_id, p_run_type, 'load_calendar', v_t0, v_ins, 0, 0, 'SUCCESS',
                      'dim_date generated with a WHILE loop from ' || p_start || ' to ' || p_end);
END;
$$;

-- External attributes (NOAA/SILSO sunspot number) joined onto the calendar.
-- The raw file sits in stg.ext_sunspot_raw exactly as COPY loaded it (-1 = missing).
CREATE OR REPLACE PROCEDURE etl.enrich_calendar_external(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_upd INTEGER := 0;
BEGIN
    UPDATE dw.dim_date d
       SET sunspot_number = s.sn,
           solar_activity_level = CASE WHEN s.sn IS NULL THEN 'No data'
                                       WHEN s.sn < 20    THEN 'Quiet'
                                       WHEN s.sn < 80    THEN 'Moderate'
                                       WHEN s.sn < 150   THEN 'Active'
                                       ELSE 'Very active' END
      FROM (SELECT MAKE_DATE(TRIM(year_txt)::INT, TRIM(month_txt)::INT, TRIM(day_txt)::INT) AS dt,
                   NULLIF(TRIM(sn_txt)::INT, -1) AS sn
              FROM stg.ext_sunspot_raw
             WHERE TRIM(year_txt) ~ '^[0-9]{4}$') s
     WHERE s.dt = d.full_date
       AND d.sunspot_number IS DISTINCT FROM s.sn;
    GET DIAGNOSTICS v_upd = ROW_COUNT;
    CALL etl.log_step(p_run_id, p_run_type, 'enrich_calendar_external', v_t0, 0, v_upd, 0, 'SUCCESS',
                      'sunspot_number and solar_activity_level joined on date');
END;
$$;

-- Time-of-day dimension: one row per minute (1,440 rows).
CREATE OR REPLACE PROCEDURE etl.load_time_of_day(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ins INTEGER;
BEGIN
    INSERT INTO dw.dim_time_of_day (time_of_day, hour_24, minute_num, hour_label, day_part, is_business_hours)
    SELECT t.tod,
           EXTRACT(HOUR FROM t.tod),
           EXTRACT(MINUTE FROM t.tod),
           TO_CHAR(t.tod, 'HH24:MI'),
           CASE WHEN EXTRACT(HOUR FROM t.tod) < 6  THEN 'Night'
                WHEN EXTRACT(HOUR FROM t.tod) < 12 THEN 'Morning'
                WHEN EXTRACT(HOUR FROM t.tod) < 18 THEN 'Afternoon'
                ELSE 'Evening' END,
           EXTRACT(HOUR FROM t.tod) BETWEEN 8 AND 16
      FROM (SELECT TIME '00:00' + m * INTERVAL '1 minute' AS tod FROM generate_series(0, 1439) AS m) t
     ORDER BY t.tod
    ON CONFLICT (time_of_day) DO NOTHING;
    GET DIAGNOSTICS v_ins = ROW_COUNT;
    CALL etl.log_step(p_run_id, p_run_type, 'load_time_of_day', v_t0, v_ins);
END;
$$;

-- ---------------------------------------------------------------------------
-- 2. Extraction into staging.  INITIAL = everything; REFRESH = only events
--    newer than the watermark (dimension sources are small and fully re-read).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.extract_sources(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0     TIMESTAMPTZ := clock_timestamp();
    v_wm_tel TIMESTAMPTZ;
    v_wm_con TIMESTAMPTZ;
    v_n      INTEGER;
    v_total  INTEGER := 0;
BEGIN
    TRUNCATE stg.stg_spacecraft, stg.stg_orbit, stg.stg_ground_station, stg.stg_telemetry, stg.stg_contact_pass;

    IF p_run_type = 'REFRESH' THEN
        SELECT COALESCE(MAX(last_event_ts) FILTER (WHERE source_name = 'fact_telemetry'), '-infinity'),
               COALESCE(MAX(last_event_ts) FILTER (WHERE source_name = 'fact_contact_pass'), '-infinity')
          INTO v_wm_tel, v_wm_con
          FROM etl.watermark;
    ELSE
        v_wm_tel := '-infinity';
        v_wm_con := '-infinity';
    END IF;

    INSERT INTO stg.stg_spacecraft
    SELECT s.spacecraft_id, s.name, s.manufacturer, s.launch_mass, s.status, s.decommission_date,
           CASE WHEN sa.spacecraft_id IS NOT NULL THEN 'Satellite'
                WHEN pr.spacecraft_id IS NOT NULL THEN 'Probe'
                WHEN cc.spacecraft_id IS NOT NULL THEN 'Crew capsule'
                ELSE 'Unclassified' END,
           COALESCE(sa.purpose, pr.target_body,
                    CASE WHEN cc.spacecraft_id IS NOT NULL THEN 'Crewed spaceflight' END),
           ag.name, ag.country, s.orbit_id,
           (l.launch_datetime AT TIME ZONE 'UTC')::DATE, l.outcome,
           r.model_name, r.reusable, ls.name, ls.country
      FROM public.spacecraft s
      JOIN public.agency ag          ON ag.agency_id = s.agency_id
      LEFT JOIN public.launch l      ON l.launch_id  = s.launch_id
      LEFT JOIN public.rocket r      ON r.rocket_id  = l.rocket_id
      LEFT JOIN public.launch_site ls ON ls.site_id  = l.site_id
      LEFT JOIN public.satellite sa  ON sa.spacecraft_id = s.spacecraft_id
      LEFT JOIN public.probe pr      ON pr.spacecraft_id = s.spacecraft_id
      LEFT JOIN public.crew_capsule cc ON cc.spacecraft_id = s.spacecraft_id;
    GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

    INSERT INTO stg.stg_orbit
    SELECT orbit_id, orbit_type, perigee, apogee, inclination, eccentricity FROM public.orbit;
    GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

    INSERT INTO stg.stg_ground_station
    SELECT g.station_id, g.name, g.latitude, g.longitude, g.elevation, g.antenna_count, a.name, a.country
      FROM public.ground_station g
      JOIN public.agency a ON a.agency_id = g.agency_id;
    GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

    INSERT INTO stg.stg_telemetry
    SELECT spacecraft_id, reading_time, battery_level, temperature, signal_strength
      FROM public.telemetry_reading
     WHERE reading_time > v_wm_tel;
    GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

    INSERT INTO stg.stg_contact_pass
    SELECT spacecraft_id, station_id, start_time, end_time, data_downlinked
      FROM public.contact_pass
     WHERE start_time > v_wm_con;
    GET DIAGNOSTICS v_n = ROW_COUNT; v_total := v_total + v_n;

    CALL etl.log_step(p_run_id, p_run_type, 'extract_sources', v_t0, v_total, 0, 0, 'SUCCESS',
                      'telemetry/contact watermark: ' || v_wm_tel || ' / ' || v_wm_con);
END;
$$;

-- ---------------------------------------------------------------------------
-- 3. Data-quality demonstration: deliberately damage the STAGED copy (never
--    the operational tables) with the problems a real feed would contain.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.inject_dq_problems(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0    TIMESTAMPTZ := clock_timestamp();
    v_spell INTEGER;
    v_dup_t INTEGER;
    v_null  INTEGER;
    v_range INTEGER;
    v_dup_c INTEGER;
    v_neg   INTEGER;
BEGIN
    -- (1) inconsistent spelling
    UPDATE stg.stg_spacecraft
       SET agency_name    = CASE spacecraft_id WHEN 1 THEN ' nasa ' WHEN 2 THEN 'N.A.S.A.' ELSE agency_name END,
           agency_country = CASE WHEN spacecraft_id IN (1, 2, 12) THEN 'USA' ELSE agency_country END,
           status         = CASE spacecraft_id WHEN 3 THEN 'ACTIVE' WHEN 4 THEN 'active ' ELSE status END
     WHERE spacecraft_id IN (1, 2, 3, 4, 12);
    GET DIAGNOSTICS v_spell = ROW_COUNT;

    -- (2) duplicate telemetry rows (a feed replays its last 40 readings)
    INSERT INTO stg.stg_telemetry
    SELECT * FROM (SELECT * FROM stg.stg_telemetry ORDER BY reading_time DESC, spacecraft_id LIMIT 40) d;
    GET DIAGNOSTICS v_dup_t = ROW_COUNT;

    -- (3) missing values: temperature sensor drop-outs
    UPDATE stg.stg_telemetry SET temperature = NULL
     WHERE (hashtext(spacecraft_id || '|' || reading_time::TEXT) & 2147483647) % 5000 = 7;
    GET DIAGNOSTICS v_null = ROW_COUNT;

    -- (4) out-of-range values: impossible battery percentages
    UPDATE stg.stg_telemetry
       SET battery_level = CASE WHEN spacecraft_id % 2 = 0 THEN 140 ELSE -5 END
     WHERE (hashtext(spacecraft_id || '|' || reading_time::TEXT) & 2147483647) % 5000 = 11;
    GET DIAGNOSTICS v_range = ROW_COUNT;

    -- (5) duplicate and invalid contact passes
    INSERT INTO stg.stg_contact_pass
    SELECT * FROM (SELECT * FROM stg.stg_contact_pass ORDER BY start_time DESC, spacecraft_id LIMIT 10) d;
    GET DIAGNOSTICS v_dup_c = ROW_COUNT;
    UPDATE stg.stg_contact_pass SET data_downlinked = -1
     WHERE (hashtext(spacecraft_id || '|' || station_id || '|' || start_time::TEXT) & 2147483647) % 500 = 3;
    GET DIAGNOSTICS v_neg = ROW_COUNT;

    CALL etl.log_step(p_run_id, p_run_type, 'inject_dq_problems', v_t0,
                      v_spell + v_dup_t + v_null + v_range + v_dup_c + v_neg, 0, 0, 'WARNING',
                      FORMAT('DEMO: spelling=%s dup_telemetry=%s null_temp=%s bad_battery=%s dup_pass=%s negative_pass=%s',
                             v_spell, v_dup_t, v_null, v_range, v_dup_c, v_neg));
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Cleansing: every problem is DETECTED (counted), CORRECTED or REJECTED,
--    and logged in etl.dq_issue_log.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.cleanse_staging(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0   TIMESTAMPTZ := clock_timestamp();
    v_n    INTEGER;
    v_tot  INTEGER := 0;
    v_rej  INTEGER := 0;
    v_cnt  INTEGER;
BEGIN
    -- 4.1 Inconsistent spelling -> standard value from stg.map_standard_value
    v_n := 0;
    UPDATE stg.stg_spacecraft s SET agency_name = m.standard_value
      FROM stg.map_standard_value m
     WHERE m.domain_name = 'agency' AND m.raw_key = etl.std_key(s.agency_name) AND s.agency_name <> m.standard_value;
    GET DIAGNOSTICS v_cnt = ROW_COUNT; v_n := v_n + v_cnt;
    UPDATE stg.stg_spacecraft s SET agency_country = m.standard_value
      FROM stg.map_standard_value m
     WHERE m.domain_name = 'country' AND m.raw_key = etl.std_key(s.agency_country) AND s.agency_country <> m.standard_value;
    GET DIAGNOSTICS v_cnt = ROW_COUNT; v_n := v_n + v_cnt;
    UPDATE stg.stg_spacecraft s SET status = m.standard_value
      FROM stg.map_standard_value m
     WHERE m.domain_name = 'status' AND m.raw_key = etl.std_key(s.status) AND s.status <> m.standard_value;
    GET DIAGNOSTICS v_cnt = ROW_COUNT; v_n := v_n + v_cnt;
    UPDATE stg.stg_ground_station g SET agency_name = m.standard_value
      FROM stg.map_standard_value m
     WHERE m.domain_name = 'agency' AND m.raw_key = etl.std_key(g.agency_name) AND g.agency_name <> m.standard_value;
    GET DIAGNOSTICS v_cnt = ROW_COUNT; v_n := v_n + v_cnt;
    UPDATE stg.stg_ground_station g SET agency_country = m.standard_value
      FROM stg.map_standard_value m
     WHERE m.domain_name = 'country' AND m.raw_key = etl.std_key(g.agency_country) AND g.agency_country <> m.standard_value;
    GET DIAGNOSTICS v_cnt = ROW_COUNT; v_n := v_n + v_cnt;
    CALL etl.log_dq(p_run_id, 'stg_spacecraft / stg_ground_station', 'inconsistent spelling', v_n, v_n, 0,
                    'trim, lower-case, strip punctuation, look up in stg.map_standard_value');
    v_tot := v_tot + v_n;

    -- 4.2 Duplicate telemetry rows -> keep the first copy
    DELETE FROM stg.stg_telemetry t
     USING (SELECT ctid AS c, ROW_NUMBER() OVER (PARTITION BY spacecraft_id, reading_time ORDER BY ctid) AS rn
              FROM stg.stg_telemetry) d
     WHERE t.ctid = d.c AND d.rn > 1;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    CALL etl.log_dq(p_run_id, 'stg_telemetry', 'duplicate rows', v_n, v_n, 0,
                    'keep one row per (spacecraft_id, reading_time)');
    v_tot := v_tot + v_n;

    -- 4.3 Missing temperature -> impute the spacecraft's average staged temperature
    SELECT COUNT(*) INTO v_n FROM stg.stg_telemetry WHERE temperature IS NULL;
    UPDATE stg.stg_telemetry t SET temperature = a.avg_t
      FROM (SELECT spacecraft_id, ROUND(AVG(temperature), 2) AS avg_t
              FROM stg.stg_telemetry WHERE temperature IS NOT NULL GROUP BY spacecraft_id) a
     WHERE t.temperature IS NULL AND a.spacecraft_id = t.spacecraft_id;
    GET DIAGNOSTICS v_cnt = ROW_COUNT;
    CALL etl.log_dq(p_run_id, 'stg_telemetry', 'missing temperature', v_n, v_cnt, v_n - v_cnt,
                    'impute with the average temperature of the same spacecraft');
    v_tot := v_tot + v_n;

    -- 4.4 Out-of-range values -> rejected (cannot be corrected without the source system)
    WITH bad AS (
        DELETE FROM stg.stg_telemetry
         WHERE battery_level IS NULL OR battery_level NOT BETWEEN 0 AND 100
            OR signal_strength IS NULL OR signal_strength > 0 OR temperature IS NULL
        RETURNING spacecraft_id, reading_time)
    INSERT INTO stg.dq_reject (run_id, table_name, natural_key, reason)
    SELECT p_run_id, 'telemetry_reading', spacecraft_id || '|' || etl.nk_ts(reading_time),
           'battery_level outside 0-100, signal > 0 or unrecoverable NULL'
      FROM bad;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    CALL etl.log_dq(p_run_id, 'stg_telemetry', 'out-of-range value', v_n, 0, v_n,
                    'reject row: battery 0-100 %, signal <= 0 dBm');
    v_tot := v_tot + v_n; v_rej := v_rej + v_n;

    -- 4.5 Duplicate contact passes
    DELETE FROM stg.stg_contact_pass t
     USING (SELECT ctid AS c, ROW_NUMBER() OVER (PARTITION BY spacecraft_id, station_id, start_time ORDER BY ctid) AS rn
              FROM stg.stg_contact_pass) d
     WHERE t.ctid = d.c AND d.rn > 1;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    CALL etl.log_dq(p_run_id, 'stg_contact_pass', 'duplicate rows', v_n, v_n, 0,
                    'keep one row per (spacecraft_id, station_id, start_time)');
    v_tot := v_tot + v_n;

    -- 4.6 Invalid contact passes -> rejected
    WITH bad AS (
        DELETE FROM stg.stg_contact_pass
         WHERE data_downlinked IS NULL OR data_downlinked < 0 OR end_time <= start_time
        RETURNING spacecraft_id, station_id, start_time)
    INSERT INTO stg.dq_reject (run_id, table_name, natural_key, reason)
    SELECT p_run_id, 'contact_pass', spacecraft_id || '|' || station_id || '|' || etl.nk_ts(start_time),
           'negative or missing data_downlinked, or end_time <= start_time'
      FROM bad;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    CALL etl.log_dq(p_run_id, 'stg_contact_pass', 'negative / invalid value', v_n, 0, v_n,
                    'reject row: data_downlinked >= 0 and end_time > start_time');
    v_tot := v_tot + v_n; v_rej := v_rej + v_n;

    CALL etl.log_step(p_run_id, p_run_type, 'cleanse_staging', v_t0, 0, v_tot, v_rej,
                      CASE WHEN v_tot > 0 THEN 'WARNING' ELSE 'SUCCESS' END,
                      v_tot || ' data-quality problems detected, ' || v_rej || ' rows rejected');
END;
$$;

-- ---------------------------------------------------------------------------
-- 5. Dimension loads
-- ---------------------------------------------------------------------------

-- Orbit: TYPE 1 (overwrite).  Member 0 = "no Earth orbit".
CREATE OR REPLACE PROCEDURE etl.load_dim_orbit(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ins INTEGER;
    v_upd INTEGER;
BEGIN
    INSERT INTO dw.dim_orbit (orbit_key, orbit_id, orbit_type, altitude_band, orbit_shape)
    VALUES (0, NULL, 'None / deep space', 'Not applicable', 'Unknown')
    ON CONFLICT (orbit_key) DO NOTHING;

    WITH up AS (
        INSERT INTO dw.dim_orbit (orbit_id, orbit_type, perigee_km, apogee_km, inclination_deg, eccentricity,
                                  altitude_band, orbit_shape)
        SELECT o.orbit_id, o.orbit_type, o.perigee, o.apogee, o.inclination, o.eccentricity,
               CASE WHEN o.apogee < 2000  THEN 'Low (< 2,000 km)'
                    WHEN o.apogee < 35000 THEN 'Medium (2,000-35,000 km)'
                    ELSE 'High (>= 35,000 km)' END,
               CASE WHEN o.eccentricity IS NULL THEN 'Unknown'
                    WHEN o.eccentricity < 0.01 THEN 'Circular'
                    ELSE 'Elliptical' END
          FROM stg.stg_orbit o
        ON CONFLICT (orbit_id) DO UPDATE
           SET orbit_type = EXCLUDED.orbit_type, perigee_km = EXCLUDED.perigee_km,
               apogee_km = EXCLUDED.apogee_km, inclination_deg = EXCLUDED.inclination_deg,
               eccentricity = EXCLUDED.eccentricity, altitude_band = EXCLUDED.altitude_band,
               orbit_shape = EXCLUDED.orbit_shape
         WHERE (dw.dim_orbit.orbit_type, dw.dim_orbit.perigee_km, dw.dim_orbit.apogee_km,
                dw.dim_orbit.inclination_deg, dw.dim_orbit.eccentricity)
               IS DISTINCT FROM (EXCLUDED.orbit_type, EXCLUDED.perigee_km, EXCLUDED.apogee_km,
                                 EXCLUDED.inclination_deg, EXCLUDED.eccentricity)
        RETURNING (xmax = 0) AS inserted)
    SELECT COUNT(*) FILTER (WHERE inserted), COUNT(*) FILTER (WHERE NOT inserted) INTO v_ins, v_upd FROM up;
    CALL etl.log_step(p_run_id, p_run_type, 'load_dim_orbit', v_t0, v_ins, v_upd);
END;
$$;

-- Ground station: TYPE 1 (overwrite).
CREATE OR REPLACE PROCEDURE etl.load_dim_ground_station(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ins INTEGER;
    v_upd INTEGER;
BEGIN
    WITH up AS (
        INSERT INTO dw.dim_ground_station (station_id, station_name, latitude, longitude, elevation_m, antenna_count,
                                           agency_name, agency_country, hemisphere_ns, hemisphere_ew, latitude_band)
        SELECT g.station_id, g.name, g.latitude, g.longitude, g.elevation, g.antenna_count,
               g.agency_name, g.agency_country,
               CASE WHEN g.latitude >= 0 THEN 'North' ELSE 'South' END,
               CASE WHEN g.longitude >= 0 THEN 'East' ELSE 'West' END,
               CASE WHEN ABS(g.latitude) < 23.5 THEN 'Tropical'
                    WHEN ABS(g.latitude) < 66.5 THEN 'Temperate'
                    ELSE 'Polar' END
          FROM stg.stg_ground_station g
        ON CONFLICT (station_id) DO UPDATE
           SET station_name = EXCLUDED.station_name, latitude = EXCLUDED.latitude, longitude = EXCLUDED.longitude,
               elevation_m = EXCLUDED.elevation_m, antenna_count = EXCLUDED.antenna_count,
               agency_name = EXCLUDED.agency_name, agency_country = EXCLUDED.agency_country,
               hemisphere_ns = EXCLUDED.hemisphere_ns, hemisphere_ew = EXCLUDED.hemisphere_ew,
               latitude_band = EXCLUDED.latitude_band
         WHERE (dw.dim_ground_station.station_name, dw.dim_ground_station.latitude, dw.dim_ground_station.longitude,
                dw.dim_ground_station.elevation_m, dw.dim_ground_station.antenna_count,
                dw.dim_ground_station.agency_name, dw.dim_ground_station.agency_country)
               IS DISTINCT FROM (EXCLUDED.station_name, EXCLUDED.latitude, EXCLUDED.longitude,
                                 EXCLUDED.elevation_m, EXCLUDED.antenna_count,
                                 EXCLUDED.agency_name, EXCLUDED.agency_country)
        RETURNING (xmax = 0) AS inserted)
    SELECT COUNT(*) FILTER (WHERE inserted), COUNT(*) FILTER (WHERE NOT inserted) INTO v_ins, v_upd FROM up;
    CALL etl.log_step(p_run_id, p_run_type, 'load_dim_ground_station', v_t0, v_ins, v_upd);
END;
$$;

-- Spacecraft: SCD TYPE 2 on (status, decommission_date); TYPE 1 on name,
-- manufacturer, mass, purpose/target, agency (corrections, no history needed);
-- launch, rocket and launch-site attributes never change after launch (TYPE 0).
CREATE OR REPLACE PROCEDURE etl.load_dim_spacecraft(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0   TIMESTAMPTZ := clock_timestamp();
    -- A change detected today is effective from 00:00 UTC of today: facts of today
    -- and later see the new version, earlier facts keep the old one.
    v_eff  TIMESTAMPTZ := DATE_TRUNC('day', clock_timestamp() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC';
    v_new  INTEGER;
    v_exp  INTEGER;
    v_t1   INTEGER;
BEGIN
    -- TYPE 1: overwrite in every version
    UPDATE dw.dim_spacecraft d
       SET spacecraft_name = s.name, manufacturer = s.manufacturer, launch_mass_kg = s.launch_mass,
           purpose_or_target = s.purpose_or_target, agency_name = s.agency_name, agency_country = s.agency_country
      FROM stg.stg_spacecraft s
     WHERE d.spacecraft_id = s.spacecraft_id
       AND (d.spacecraft_name, d.manufacturer, d.launch_mass_kg, d.purpose_or_target, d.agency_name, d.agency_country)
           IS DISTINCT FROM (s.name, s.manufacturer, s.launch_mass, s.purpose_or_target, s.agency_name, s.agency_country);
    GET DIAGNOSTICS v_t1 = ROW_COUNT;

    -- A second change on the same day corrects the version opened today in place
    UPDATE dw.dim_spacecraft d
       SET status = s.status, decommission_date = s.decommission_date
      FROM stg.stg_spacecraft s
     WHERE d.spacecraft_id = s.spacecraft_id AND d.is_current AND d.effective_from >= v_eff
       AND (d.status, d.decommission_date) IS DISTINCT FROM (s.status, s.decommission_date);

    -- TYPE 2: close the current version and open a new one when status / decommission date changed
    WITH closed AS (
        UPDATE dw.dim_spacecraft d
           SET effective_to = v_eff, is_current = FALSE
          FROM stg.stg_spacecraft s
         WHERE d.spacecraft_id = s.spacecraft_id AND d.is_current AND d.effective_from < v_eff
           AND (d.status, d.decommission_date) IS DISTINCT FROM (s.status, s.decommission_date)
        RETURNING d.spacecraft_id)
    INSERT INTO dw.dim_spacecraft (spacecraft_id, spacecraft_name, manufacturer, launch_mass_kg, spacecraft_type,
                                   purpose_or_target, status, decommission_date, agency_name, agency_country,
                                   launch_date, launch_year, launch_outcome, rocket_model, rocket_reusable,
                                   launch_site_name, launch_site_country, effective_from, effective_to, is_current)
    SELECT s.spacecraft_id, s.name, s.manufacturer, s.launch_mass, s.spacecraft_type,
           s.purpose_or_target, s.status, s.decommission_date, s.agency_name, s.agency_country,
           s.launch_date, EXTRACT(YEAR FROM s.launch_date), s.launch_outcome, s.rocket_model, s.rocket_reusable,
           s.launch_site_name, s.launch_site_country, v_eff, TIMESTAMPTZ '9999-12-31 00:00:00+00', TRUE
      FROM stg.stg_spacecraft s
      JOIN closed c ON c.spacecraft_id = s.spacecraft_id;
    GET DIAGNOSTICS v_exp = ROW_COUNT;

    -- New spacecraft: first version is valid since the beginning of time
    INSERT INTO dw.dim_spacecraft (spacecraft_id, spacecraft_name, manufacturer, launch_mass_kg, spacecraft_type,
                                   purpose_or_target, status, decommission_date, agency_name, agency_country,
                                   launch_date, launch_year, launch_outcome, rocket_model, rocket_reusable,
                                   launch_site_name, launch_site_country, effective_from, effective_to, is_current)
    SELECT s.spacecraft_id, s.name, s.manufacturer, s.launch_mass, s.spacecraft_type,
           s.purpose_or_target, s.status, s.decommission_date, s.agency_name, s.agency_country,
           s.launch_date, EXTRACT(YEAR FROM s.launch_date), s.launch_outcome, s.rocket_model, s.rocket_reusable,
           s.launch_site_name, s.launch_site_country, TIMESTAMPTZ '1900-01-01 00:00:00+00',
           TIMESTAMPTZ '9999-12-31 00:00:00+00', TRUE
      FROM stg.stg_spacecraft s
     WHERE NOT EXISTS (SELECT 1 FROM dw.dim_spacecraft d WHERE d.spacecraft_id = s.spacecraft_id);
    GET DIAGNOSTICS v_new = ROW_COUNT;

    CALL etl.log_step(p_run_id, p_run_type, 'load_dim_spacecraft', v_t0, v_new + v_exp, v_t1 + v_exp, 0, 'SUCCESS',
                      FORMAT('new members=%s, SCD2 new versions=%s, type-1 overwrites=%s', v_new, v_exp, v_t1));
END;
$$;

-- ---------------------------------------------------------------------------
-- 6. Fact loads.  Surrogate keys are looked up here; the spacecraft key is the
--    dimension VERSION that was valid when the event happened (SCD2 lookup).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.load_fact_telemetry(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ins INTEGER;
    v_src INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_src FROM stg.stg_telemetry;

    WITH ins AS (
        INSERT INTO dw.fact_telemetry (spacecraft_key, date_key, time_key, orbit_key, reading_ref,
                                       battery_level_pct, temperature_c, signal_strength_dbm, reading_count, low_battery_flag)
        SELECT d.spacecraft_key, dd.date_key, tt.time_key, COALESCE(o.orbit_key, 0),
               'T' || t.spacecraft_id || '-' || TO_CHAR(t.reading_time AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS'),
               t.battery_level, t.temperature, t.signal_strength, 1,
               CASE WHEN t.battery_level < 20 THEN 1 ELSE 0 END
          FROM stg.stg_telemetry t
          JOIN dw.dim_spacecraft d     ON d.spacecraft_id = t.spacecraft_id
                                      AND t.reading_time >= d.effective_from AND t.reading_time < d.effective_to
          JOIN dw.dim_date dd          ON dd.full_date = (t.reading_time AT TIME ZONE 'UTC')::DATE
          JOIN dw.dim_time_of_day tt   ON tt.time_of_day = DATE_TRUNC('minute', t.reading_time AT TIME ZONE 'UTC')::TIME
          LEFT JOIN stg.stg_spacecraft ss ON ss.spacecraft_id = t.spacecraft_id
          LEFT JOIN dw.dim_orbit o     ON o.orbit_id = ss.orbit_id
        ON CONFLICT DO NOTHING
        RETURNING 1)
    SELECT COUNT(*) INTO v_ins FROM ins;

    INSERT INTO etl.watermark (source_name, last_event_ts)
    SELECT 'fact_telemetry', MAX(reading_time) FROM stg.stg_telemetry HAVING COUNT(*) > 0
    ON CONFLICT (source_name) DO UPDATE
       SET last_event_ts = GREATEST(etl.watermark.last_event_ts, EXCLUDED.last_event_ts),
           updated_at = clock_timestamp();

    CALL etl.log_step(p_run_id, p_run_type, 'load_fact_telemetry', v_t0, v_ins, 0, v_src - v_ins,
                      CASE WHEN v_src = v_ins THEN 'SUCCESS' ELSE 'WARNING' END,
                      v_src || ' staged rows, ' || v_ins || ' inserted');
END;
$$;

CREATE OR REPLACE PROCEDURE etl.load_fact_contact_pass(p_run_id BIGINT, p_run_type TEXT)
LANGUAGE plpgsql
AS $$
DECLARE
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ins INTEGER;
    v_src INTEGER;
BEGIN
    SELECT COUNT(*) INTO v_src FROM stg.stg_contact_pass;

    WITH ins AS (
        INSERT INTO dw.fact_contact_pass (spacecraft_key, station_key, date_key, time_key, orbit_key, pass_ref,
                                          duration_minutes, data_downlinked_mb, downlink_rate_mb_per_min, pass_count)
        SELECT d.spacecraft_key, g.station_key, dd.date_key, tt.time_key, COALESCE(o.orbit_key, 0),
               'P' || p.spacecraft_id || '-' || p.station_id || '-' || TO_CHAR(p.start_time AT TIME ZONE 'UTC', 'YYYYMMDDHH24MISS'),
               ROUND(EXTRACT(EPOCH FROM (p.end_time - p.start_time))::NUMERIC / 60, 2),
               p.data_downlinked,
               ROUND(p.data_downlinked / (EXTRACT(EPOCH FROM (p.end_time - p.start_time))::NUMERIC / 60), 2),
               1
          FROM stg.stg_contact_pass p
          JOIN dw.dim_spacecraft d       ON d.spacecraft_id = p.spacecraft_id
                                        AND p.start_time >= d.effective_from AND p.start_time < d.effective_to
          JOIN dw.dim_ground_station g   ON g.station_id = p.station_id
          JOIN dw.dim_date dd            ON dd.full_date = (p.start_time AT TIME ZONE 'UTC')::DATE
          JOIN dw.dim_time_of_day tt     ON tt.time_of_day = DATE_TRUNC('minute', p.start_time AT TIME ZONE 'UTC')::TIME
          LEFT JOIN stg.stg_spacecraft ss ON ss.spacecraft_id = p.spacecraft_id
          LEFT JOIN dw.dim_orbit o       ON o.orbit_id = ss.orbit_id
        ON CONFLICT DO NOTHING
        RETURNING 1)
    SELECT COUNT(*) INTO v_ins FROM ins;

    INSERT INTO etl.watermark (source_name, last_event_ts)
    SELECT 'fact_contact_pass', MAX(start_time) FROM stg.stg_contact_pass HAVING COUNT(*) > 0
    ON CONFLICT (source_name) DO UPDATE
       SET last_event_ts = GREATEST(etl.watermark.last_event_ts, EXCLUDED.last_event_ts),
           updated_at = clock_timestamp();

    CALL etl.log_step(p_run_id, p_run_type, 'load_fact_contact_pass', v_t0, v_ins, 0, v_src - v_ins,
                      CASE WHEN v_src = v_ins THEN 'SUCCESS' ELSE 'WARNING' END,
                      v_src || ' staged rows, ' || v_ins || ' inserted');
END;
$$;

-- ---------------------------------------------------------------------------
-- 7. Initial load: empties the warehouse and loads everything from scratch.
--    Run  \copy  of the external file into stg.ext_sunspot_raw BEFORE calling it.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.initial_load(p_inject_dq BOOLEAN DEFAULT FALSE)
LANGUAGE plpgsql
AS $$
DECLARE
    v_run BIGINT := nextval('etl.seq_run_id');
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ts  TIMESTAMPTZ;
BEGIN
    v_ts := clock_timestamp();
    TRUNCATE dw.fact_telemetry, dw.fact_contact_pass,
             dw.dim_date, dw.dim_time_of_day, dw.dim_orbit, dw.dim_spacecraft, dw.dim_ground_station
             RESTART IDENTITY;
    TRUNCATE etl.watermark;
    TRUNCATE stg.dq_reject RESTART IDENTITY;
    CALL etl.log_step(v_run, 'INITIAL', 'empty_warehouse', v_ts);

    CALL etl.load_time_of_day(v_run, 'INITIAL');
    CALL etl.load_calendar(v_run, 'INITIAL', DATE '2013-01-01', DATE '2027-12-31');
    CALL etl.extract_sources(v_run, 'INITIAL');
    IF p_inject_dq THEN
        CALL etl.inject_dq_problems(v_run, 'INITIAL');
    END IF;
    CALL etl.cleanse_staging(v_run, 'INITIAL');
    CALL etl.enrich_calendar_external(v_run, 'INITIAL');
    CALL etl.load_dim_orbit(v_run, 'INITIAL');
    CALL etl.load_dim_ground_station(v_run, 'INITIAL');
    CALL etl.load_dim_spacecraft(v_run, 'INITIAL');
    CALL etl.load_fact_telemetry(v_run, 'INITIAL');
    CALL etl.load_fact_contact_pass(v_run, 'INITIAL');

    CALL etl.log_step(v_run, 'INITIAL', 'INITIAL LOAD COMPLETE', v_t0);
END;
$$;

-- ---------------------------------------------------------------------------
-- 8. Refresh load: only new events (watermark) and changed dimension rows.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.refresh_load()
LANGUAGE plpgsql
AS $$
DECLARE
    v_run BIGINT := nextval('etl.seq_run_id');
    v_t0  TIMESTAMPTZ := clock_timestamp();
BEGIN
    CALL etl.extract_sources(v_run, 'REFRESH');
    CALL etl.cleanse_staging(v_run, 'REFRESH');
    CALL etl.enrich_calendar_external(v_run, 'REFRESH');
    CALL etl.load_dim_orbit(v_run, 'REFRESH');
    CALL etl.load_dim_ground_station(v_run, 'REFRESH');
    CALL etl.load_dim_spacecraft(v_run, 'REFRESH');
    CALL etl.load_fact_telemetry(v_run, 'REFRESH');
    CALL etl.load_fact_contact_pass(v_run, 'REFRESH');
    CALL etl.log_step(v_run, 'REFRESH', 'REFRESH LOAD COMPLETE', v_t0);
END;
$$;

-- ---------------------------------------------------------------------------
-- 9. Reconciliation: source totals = warehouse totals + rows rejected by the ETL.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE VIEW etl.v_reconciliation AS
WITH rej_tel AS (
    SELECT COUNT(*) AS n, COALESCE(SUM(t.battery_level), 0) AS battery
      FROM public.telemetry_reading t
      JOIN stg.dq_reject r ON r.table_name = 'telemetry_reading'
                          AND r.natural_key = t.spacecraft_id || '|' || etl.nk_ts(t.reading_time)),
rej_con AS (
    SELECT COUNT(*) AS n, COALESCE(SUM(c.data_downlinked), 0) AS mb
      FROM public.contact_pass c
      JOIN stg.dq_reject r ON r.table_name = 'contact_pass'
                          AND r.natural_key = c.spacecraft_id || '|' || c.station_id || '|' || etl.nk_ts(c.start_time))
SELECT chk.check_name, chk.source_value, chk.rejected_value, chk.dw_value,
       chk.source_value - chk.rejected_value - chk.dw_value AS difference,
       CASE WHEN chk.source_value - chk.rejected_value - chk.dw_value = 0 THEN 'MATCH' ELSE 'MISMATCH' END AS result
  FROM (
    SELECT 1 AS ord, 'telemetry: row count' AS check_name,
           (SELECT COUNT(*) FROM public.telemetry_reading)::NUMERIC AS source_value,
           (SELECT n FROM rej_tel)::NUMERIC AS rejected_value,
           (SELECT COUNT(*) FROM dw.fact_telemetry)::NUMERIC AS dw_value
    UNION ALL
    SELECT 2, 'telemetry: SUM(battery_level)',
           (SELECT COALESCE(SUM(battery_level), 0) FROM public.telemetry_reading),
           (SELECT battery FROM rej_tel),
           (SELECT COALESCE(SUM(battery_level_pct), 0) FROM dw.fact_telemetry)
    UNION ALL
    SELECT 3, 'contact pass: row count',
           (SELECT COUNT(*) FROM public.contact_pass)::NUMERIC,
           (SELECT n FROM rej_con)::NUMERIC,
           (SELECT COUNT(*) FROM dw.fact_contact_pass)::NUMERIC
    UNION ALL
    SELECT 4, 'contact pass: SUM(data_downlinked) MB',
           (SELECT COALESCE(SUM(data_downlinked), 0) FROM public.contact_pass),
           (SELECT mb FROM rej_con),
           (SELECT COALESCE(SUM(data_downlinked_mb), 0) FROM dw.fact_contact_pass)
    UNION ALL
    SELECT 5, 'spacecraft: members vs current rows',
           (SELECT COUNT(*) FROM public.spacecraft)::NUMERIC, 0::NUMERIC,
           (SELECT COUNT(*) FROM dw.dim_spacecraft WHERE is_current)::NUMERIC
    UNION ALL
    SELECT 6, 'ground stations',
           (SELECT COUNT(*) FROM public.ground_station)::NUMERIC, 0::NUMERIC,
           (SELECT COUNT(*) FROM dw.dim_ground_station)::NUMERIC
    UNION ALL
    SELECT 7, 'orbits (excluding unknown member 0)',
           (SELECT COUNT(*) FROM public.orbit)::NUMERIC, 0::NUMERIC,
           (SELECT COUNT(*) FROM dw.dim_orbit WHERE orbit_key <> 0)::NUMERIC
  ) chk
 ORDER BY chk.ord;

COMMIT;

\echo 'ETL procedures created: etl.initial_load(), etl.refresh_load(), etl.v_reconciliation.'
