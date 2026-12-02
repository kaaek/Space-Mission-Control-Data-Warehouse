-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Space Mission Control: Data Warehouse
-- Authors : Rayna Mhanna (202404585), Khalil El Kaaki (202402880)
-- Script  : p4_03_marts_and_roles.sql  -  dependent data marts, refresh procedure, access control
-- DBMS    : PostgreSQL 18
-- Usage   : psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f p4_03_marts_and_roles.sql
--
-- Two DEPENDENT data marts, populated ONLY from schema dw (never from public):
--   dm_ops   - Spacecraft Operations      (AGGREGATED fact: one row per spacecraft per day)
--   dm_comms - Ground Network Operations  (DETAILED fact: one row per contact pass)
-- Both reuse the conformed dimensions of the warehouse (same surrogate keys),
-- with fewer columns.  Access control (Chapter 11): one role per user group,
-- read-only access to its own mart only.
--
-- IDEMPOTENT: marts are dropped and rebuilt; roles are dropped and recreated.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Cleanup (roles first, so the schemas can be dropped)
-- ---------------------------------------------------------------------------
DO $$
DECLARE
    v_role TEXT;
BEGIN
    FOREACH v_role IN ARRAY ARRAY['ops_user', 'comms_user', 'role_ops_analyst', 'role_comms_analyst'] LOOP
        IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = v_role) THEN
            EXECUTE FORMAT('DROP OWNED BY %I', v_role);
            BEGIN
                EXECUTE FORMAT('DROP ROLE %I', v_role);
            EXCEPTION WHEN dependent_objects_still_exist THEN
                NULL;   -- role is also used in another database of the cluster: keep it, privileges are re-granted below
            END;
        END IF;
    END LOOP;
END;
$$;

DROP SCHEMA IF EXISTS dm_ops   CASCADE;
DROP SCHEMA IF EXISTS dm_comms CASCADE;
CREATE SCHEMA dm_ops;
CREATE SCHEMA dm_comms;
COMMENT ON SCHEMA dm_ops   IS 'Data mart A - Spacecraft Operations (aggregated daily telemetry star)';
COMMENT ON SCHEMA dm_comms IS 'Data mart B - Ground Network Operations (detailed contact-pass star)';

-- ---------------------------------------------------------------------------
-- 1. Mart A: dm_ops  (user group: spacecraft operations managers)
-- ---------------------------------------------------------------------------
CREATE TABLE dm_ops.dim_date (
    date_key              INTEGER PRIMARY KEY,
    full_date             DATE        NOT NULL,
    day_name              VARCHAR(10) NOT NULL,
    day_type              VARCHAR(7)  NOT NULL,
    month_num             SMALLINT    NOT NULL,
    month_name            VARCHAR(10) NOT NULL,
    year_month            CHAR(7)     NOT NULL,
    quarter_label         CHAR(2)     NOT NULL,
    year_quarter          CHAR(7)     NOT NULL,
    year_num              SMALLINT    NOT NULL,
    sunspot_number        SMALLINT,
    solar_activity_level  VARCHAR(12) NOT NULL,
    CONSTRAINT uq_dm_ops_dim_date UNIQUE (full_date)
);

CREATE TABLE dm_ops.dim_spacecraft (
    spacecraft_key     INTEGER PRIMARY KEY,
    spacecraft_id      INTEGER      NOT NULL,
    spacecraft_name    VARCHAR(100) NOT NULL,
    spacecraft_type    VARCHAR(20)  NOT NULL,
    purpose_or_target  VARCHAR(100),
    status             VARCHAR(15)  NOT NULL,
    agency_name        VARCHAR(100) NOT NULL,
    agency_country     VARCHAR(100) NOT NULL,
    rocket_model       VARCHAR(100),
    launch_year        SMALLINT,
    effective_from     TIMESTAMPTZ  NOT NULL,
    effective_to       TIMESTAMPTZ  NOT NULL,
    is_current         BOOLEAN      NOT NULL
);

CREATE TABLE dm_ops.dim_orbit (
    orbit_key        INTEGER PRIMARY KEY,
    orbit_type       VARCHAR(30) NOT NULL,
    altitude_band    VARCHAR(30) NOT NULL,
    orbit_shape      VARCHAR(12) NOT NULL,
    inclination_deg  NUMERIC(6,2)
);

-- GRAIN: one row represents one spacecraft on one calendar day (UTC).
CREATE TABLE dm_ops.fact_daily_telemetry (
    spacecraft_key         INTEGER       NOT NULL,
    date_key               INTEGER       NOT NULL,
    orbit_key              INTEGER       NOT NULL,
    reading_count          INTEGER       NOT NULL CHECK (reading_count > 0),
    avg_battery_pct        NUMERIC(6,2)  NOT NULL,
    min_battery_pct        NUMERIC(5,2)  NOT NULL,
    avg_temperature_c      NUMERIC(7,2)  NOT NULL,
    min_temperature_c      NUMERIC(6,2)  NOT NULL,
    max_temperature_c      NUMERIC(6,2)  NOT NULL,
    avg_signal_dbm         NUMERIC(7,2)  NOT NULL,
    low_battery_readings   INTEGER       NOT NULL CHECK (low_battery_readings >= 0),
    CONSTRAINT pk_fact_daily_telemetry PRIMARY KEY (spacecraft_key, date_key),
    CONSTRAINT fk_fdt_spacecraft FOREIGN KEY (spacecraft_key) REFERENCES dm_ops.dim_spacecraft (spacecraft_key),
    CONSTRAINT fk_fdt_date       FOREIGN KEY (date_key)       REFERENCES dm_ops.dim_date (date_key),
    CONSTRAINT fk_fdt_orbit      FOREIGN KEY (orbit_key)      REFERENCES dm_ops.dim_orbit (orbit_key)
);
CREATE INDEX idx_dm_ops_fdt_date  ON dm_ops.fact_daily_telemetry (date_key);
CREATE INDEX idx_dm_ops_fdt_orbit ON dm_ops.fact_daily_telemetry (orbit_key);
CREATE INDEX idx_dm_ops_sc_type   ON dm_ops.dim_spacecraft (spacecraft_type, agency_name);

-- ---------------------------------------------------------------------------
-- 2. Mart B: dm_comms  (user group: ground network / communications managers)
-- ---------------------------------------------------------------------------
CREATE TABLE dm_comms.dim_date (
    date_key       INTEGER PRIMARY KEY,
    full_date      DATE        NOT NULL,
    day_name       VARCHAR(10) NOT NULL,
    day_type       VARCHAR(7)  NOT NULL,
    month_num      SMALLINT    NOT NULL,
    month_name     VARCHAR(10) NOT NULL,
    year_month     CHAR(7)     NOT NULL,
    quarter_label  CHAR(2)     NOT NULL,
    year_quarter   CHAR(7)     NOT NULL,
    year_num       SMALLINT    NOT NULL,
    CONSTRAINT uq_dm_comms_dim_date UNIQUE (full_date)
);

CREATE TABLE dm_comms.dim_time_of_day (
    time_key           INTEGER PRIMARY KEY,
    hour_label         CHAR(5)     NOT NULL,
    hour_24            SMALLINT    NOT NULL,
    day_part           VARCHAR(10) NOT NULL,
    is_business_hours  BOOLEAN     NOT NULL
);

CREATE TABLE dm_comms.dim_spacecraft (
    spacecraft_key   INTEGER PRIMARY KEY,
    spacecraft_id    INTEGER      NOT NULL,
    spacecraft_name  VARCHAR(100) NOT NULL,
    spacecraft_type  VARCHAR(20)  NOT NULL,
    agency_name      VARCHAR(100) NOT NULL,
    agency_country   VARCHAR(100) NOT NULL,
    status           VARCHAR(15)  NOT NULL,
    is_current       BOOLEAN      NOT NULL
);

CREATE TABLE dm_comms.dim_ground_station (
    station_key     INTEGER PRIMARY KEY,
    station_id      INTEGER      NOT NULL,
    station_name    VARCHAR(100) NOT NULL,
    latitude        NUMERIC(9,6) NOT NULL,
    longitude       NUMERIC(9,6) NOT NULL,
    antenna_count   SMALLINT     NOT NULL,
    agency_name     VARCHAR(100) NOT NULL,
    agency_country  VARCHAR(100) NOT NULL,
    hemisphere_ns   VARCHAR(5)   NOT NULL,
    hemisphere_ew   VARCHAR(4)   NOT NULL,
    latitude_band   VARCHAR(15)  NOT NULL
);

-- GRAIN: one row represents one contact pass between one spacecraft and one ground station.
CREATE TABLE dm_comms.fact_contact_pass (
    spacecraft_key            INTEGER       NOT NULL,
    station_key               INTEGER       NOT NULL,
    date_key                  INTEGER       NOT NULL,
    time_key                  INTEGER       NOT NULL,
    pass_ref                  VARCHAR(40)   NOT NULL,
    duration_minutes          NUMERIC(8,2)  NOT NULL,
    data_downlinked_mb        NUMERIC(14,2) NOT NULL,
    downlink_rate_mb_per_min  NUMERIC(12,2) NOT NULL,
    pass_count                SMALLINT      NOT NULL,
    CONSTRAINT pk_dm_comms_fact_contact_pass PRIMARY KEY (spacecraft_key, station_key, pass_ref),
    CONSTRAINT fk_dmc_spacecraft FOREIGN KEY (spacecraft_key) REFERENCES dm_comms.dim_spacecraft (spacecraft_key),
    CONSTRAINT fk_dmc_station    FOREIGN KEY (station_key)    REFERENCES dm_comms.dim_ground_station (station_key),
    CONSTRAINT fk_dmc_date       FOREIGN KEY (date_key)       REFERENCES dm_comms.dim_date (date_key),
    CONSTRAINT fk_dmc_time       FOREIGN KEY (time_key)       REFERENCES dm_comms.dim_time_of_day (time_key)
);
CREATE INDEX idx_dm_comms_fcp_station ON dm_comms.fact_contact_pass (station_key);
CREATE INDEX idx_dm_comms_fcp_date    ON dm_comms.fact_contact_pass (date_key);
CREATE INDEX idx_dm_comms_fcp_time    ON dm_comms.fact_contact_pass (time_key);

-- ---------------------------------------------------------------------------
-- 3. Mart refresh: rebuilt from schema dw ONLY (full refresh; the marts are small).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE PROCEDURE etl.refresh_marts()
LANGUAGE plpgsql
AS $$
DECLARE
    v_run BIGINT := nextval('etl.seq_run_id');
    v_t0  TIMESTAMPTZ := clock_timestamp();
    v_ts  TIMESTAMPTZ;
    v_n   INTEGER;
BEGIN
    TRUNCATE dm_ops.fact_daily_telemetry, dm_ops.dim_date, dm_ops.dim_spacecraft, dm_ops.dim_orbit,
             dm_comms.fact_contact_pass, dm_comms.dim_date, dm_comms.dim_time_of_day,
             dm_comms.dim_spacecraft, dm_comms.dim_ground_station;

    -- dm_ops dimensions (conformed, fewer columns)
    v_ts := clock_timestamp();
    INSERT INTO dm_ops.dim_date
    SELECT date_key, full_date, day_name, day_type, month_num, month_name, year_month, quarter_label,
           year_quarter, year_num, sunspot_number, solar_activity_level
      FROM dw.dim_date;
    INSERT INTO dm_ops.dim_spacecraft
    SELECT spacecraft_key, spacecraft_id, spacecraft_name, spacecraft_type, purpose_or_target, status,
           agency_name, agency_country, rocket_model, launch_year, effective_from, effective_to, is_current
      FROM dw.dim_spacecraft;
    INSERT INTO dm_ops.dim_orbit
    SELECT orbit_key, orbit_type, altitude_band, orbit_shape, inclination_deg FROM dw.dim_orbit;

    -- dm_ops aggregated fact: detailed readings rolled up to spacecraft x day
    INSERT INTO dm_ops.fact_daily_telemetry
    SELECT f.spacecraft_key, f.date_key, f.orbit_key,
           COUNT(*), ROUND(AVG(f.battery_level_pct), 2), MIN(f.battery_level_pct),
           ROUND(AVG(f.temperature_c), 2), MIN(f.temperature_c), MAX(f.temperature_c),
           ROUND(AVG(f.signal_strength_dbm), 2), SUM(f.low_battery_flag)
      FROM dw.fact_telemetry f
     GROUP BY f.spacecraft_key, f.date_key, f.orbit_key;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    CALL etl.log_step(v_run, 'MARTS', 'refresh dm_ops', v_ts, v_n);

    -- dm_comms
    v_ts := clock_timestamp();
    INSERT INTO dm_comms.dim_date
    SELECT date_key, full_date, day_name, day_type, month_num, month_name, year_month, quarter_label,
           year_quarter, year_num
      FROM dw.dim_date;
    INSERT INTO dm_comms.dim_time_of_day
    SELECT time_key, hour_label, hour_24, day_part, is_business_hours FROM dw.dim_time_of_day;
    INSERT INTO dm_comms.dim_spacecraft
    SELECT spacecraft_key, spacecraft_id, spacecraft_name, spacecraft_type, agency_name, agency_country,
           status, is_current
      FROM dw.dim_spacecraft;
    INSERT INTO dm_comms.dim_ground_station
    SELECT station_key, station_id, station_name, latitude, longitude, antenna_count, agency_name,
           agency_country, hemisphere_ns, hemisphere_ew, latitude_band
      FROM dw.dim_ground_station;
    INSERT INTO dm_comms.fact_contact_pass
    SELECT spacecraft_key, station_key, date_key, time_key, pass_ref, duration_minutes,
           data_downlinked_mb, downlink_rate_mb_per_min, pass_count
      FROM dw.fact_contact_pass;
    GET DIAGNOSTICS v_n = ROW_COUNT;
    CALL etl.log_step(v_run, 'MARTS', 'refresh dm_comms', v_ts, v_n);

    CALL etl.log_step(v_run, 'MARTS', 'MART REFRESH COMPLETE', v_t0);
END;
$$;

-- ---------------------------------------------------------------------------
-- 4. Access control (Chapter 11): one role per user group, read-only, own mart only.
--    The *_user login roles are the accounts the BI tool connects with.
-- ---------------------------------------------------------------------------
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_ops_analyst')   THEN CREATE ROLE role_ops_analyst   NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'role_comms_analyst') THEN CREATE ROLE role_comms_analyst NOLOGIN; END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ops_user')   THEN CREATE ROLE ops_user   LOGIN PASSWORD 'ops_pass'   IN ROLE role_ops_analyst;   END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'comms_user') THEN CREATE ROLE comms_user LOGIN PASSWORD 'comms_pass' IN ROLE role_comms_analyst; END IF;
END;
$$;

GRANT USAGE ON SCHEMA dm_ops   TO role_ops_analyst;
GRANT SELECT ON ALL TABLES IN SCHEMA dm_ops   TO role_ops_analyst;
GRANT USAGE ON SCHEMA dm_comms TO role_comms_analyst;
GRANT SELECT ON ALL TABLES IN SCHEMA dm_comms TO role_comms_analyst;

COMMIT;

\echo 'Data marts dm_ops and dm_comms, etl.refresh_marts() and roles created.'
