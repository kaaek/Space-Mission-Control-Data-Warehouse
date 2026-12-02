-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Space Mission Control: Data Warehouse
-- Authors : Rayna Mhanna (202404585), Khalil El Kaaki (202402880)
-- Script  : p4_01_dw_schema.sql  -  staging (stg), warehouse (dw) and ETL control (etl) schemas
-- DBMS    : PostgreSQL 18
-- Usage   : psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f p4_01_dw_schema.sql
--
-- The script is IDEMPOTENT: it drops the three schemas it owns (CASCADE) and
-- recreates them.  The operational tables in schema public are never touched.
--
-- Contents
--   0. Setup and cleanup
--   1. Staging schema  (stg)  - untyped-constraint landing tables, mapping tables
--   2. ETL control schema (etl) - run log, data-quality log, watermarks
--   3. Warehouse dimensions (dw) - date, time of day, orbit, spacecraft (SCD 2), ground station
--   4. Warehouse fact tables (dw) - telemetry, contact pass  (constellation of stars)
--   5. Indexes
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;

BEGIN;

-- ---------------------------------------------------------------------------
-- 0. Setup and cleanup
-- ---------------------------------------------------------------------------
DROP SCHEMA IF EXISTS dw  CASCADE;
DROP SCHEMA IF EXISTS stg CASCADE;
DROP SCHEMA IF EXISTS etl CASCADE;

CREATE SCHEMA stg;
CREATE SCHEMA etl;
CREATE SCHEMA dw;

COMMENT ON SCHEMA stg IS 'Staging area: extracts of the operational database and the raw external file';
COMMENT ON SCHEMA etl IS 'ETL control: run log, data-quality log, watermarks, procedures';
COMMENT ON SCHEMA dw  IS 'Data warehouse: constellation of two fact tables sharing conformed dimensions';

-- ---------------------------------------------------------------------------
-- 1. Staging schema.  Staging tables deliberately have NO keys or constraints
--    so that dirty data (duplicates, NULLs, out-of-range values) can land.
-- ---------------------------------------------------------------------------
CREATE TABLE stg.stg_spacecraft (
    spacecraft_id       INTEGER,
    name                VARCHAR(100),
    manufacturer        VARCHAR(100),
    launch_mass         NUMERIC(10,2),
    status              VARCHAR(30),
    decommission_date   DATE,
    spacecraft_type     VARCHAR(20),
    purpose_or_target   VARCHAR(100),
    agency_name         VARCHAR(100),
    agency_country      VARCHAR(100),
    orbit_id            INTEGER,
    launch_date         DATE,
    launch_outcome      VARCHAR(30),
    rocket_model        VARCHAR(100),
    rocket_reusable     BOOLEAN,
    launch_site_name    VARCHAR(100),
    launch_site_country VARCHAR(100)
);

CREATE TABLE stg.stg_orbit (
    orbit_id      INTEGER,
    orbit_type    VARCHAR(30),
    perigee       NUMERIC(12,2),
    apogee        NUMERIC(12,2),
    inclination   NUMERIC(6,2),
    eccentricity  NUMERIC(8,6)
);

CREATE TABLE stg.stg_ground_station (
    station_id     INTEGER,
    name           VARCHAR(100),
    latitude       NUMERIC(9,6),
    longitude      NUMERIC(9,6),
    elevation      NUMERIC(8,2),
    antenna_count  SMALLINT,
    agency_name    VARCHAR(100),
    agency_country VARCHAR(100)
);

CREATE TABLE stg.stg_telemetry (
    spacecraft_id    INTEGER,
    reading_time     TIMESTAMPTZ,
    battery_level    NUMERIC(8,2),
    temperature      NUMERIC(8,2),
    signal_strength  NUMERIC(8,2)
);

CREATE TABLE stg.stg_contact_pass (
    spacecraft_id    INTEGER,
    station_id       INTEGER,
    start_time       TIMESTAMPTZ,
    end_time         TIMESTAMPTZ,
    data_downlinked  NUMERIC(14,2)
);

-- Raw external file (NOAA/SILSO daily sunspot number): every field is loaded
-- AS-IS as text by COPY; all cleanup happens later in SQL.
CREATE TABLE stg.ext_sunspot_raw (
    year_txt      TEXT,
    month_txt     TEXT,
    day_txt       TEXT,
    frac_year_txt TEXT,
    sn_txt        TEXT,
    sd_txt        TEXT,
    nobs_txt      TEXT,
    prov_txt      TEXT
);

-- Rows that fail validation are parked here instead of being loaded.
CREATE TABLE stg.dq_reject (
    reject_id    BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id       BIGINT       NOT NULL,
    table_name   VARCHAR(40)  NOT NULL,
    natural_key  VARCHAR(100) NOT NULL,
    reason       VARCHAR(120) NOT NULL,
    rejected_at  TIMESTAMPTZ  NOT NULL DEFAULT clock_timestamp()
);

-- Standardisation (spelling) lookup: the key is the raw value in lower case
-- without punctuation or blanks, so ' N.A.S.A. ' and 'nasa' map to 'NASA'.
CREATE TABLE stg.map_standard_value (
    domain_name     VARCHAR(30)  NOT NULL,
    raw_key         VARCHAR(100) NOT NULL,
    standard_value  VARCHAR(100) NOT NULL,
    CONSTRAINT pk_map_standard_value PRIMARY KEY (domain_name, raw_key)
);

INSERT INTO stg.map_standard_value (domain_name, raw_key, standard_value) VALUES
    ('agency',  'nasa',          'NASA'),
    ('agency',  'esa',           'ESA'),
    ('agency',  'jaxa',          'JAXA'),
    ('agency',  'isro',          'ISRO'),
    ('agency',  'roscosmos',     'Roscosmos'),
    ('agency',  'spacex',        'SpaceX'),
    ('agency',  'blueorigin',    'Blue Origin'),
    ('agency',  'rocketlab',     'Rocket Lab'),
    ('country', 'unitedstates',  'United States'),
    ('country', 'usa',           'United States'),
    ('country', 'us',            'United States'),
    ('country', 'france',        'France'),
    ('country', 'japan',         'Japan'),
    ('country', 'india',         'India'),
    ('country', 'russia',        'Russia'),
    ('country', 'newzealand',    'New Zealand'),
    ('status',  'planned',        'Planned'),
    ('status',  'active',         'Active'),
    ('status',  'standby',        'Standby'),
    ('status',  'decommissioned', 'Decommissioned'),
    ('status',  'lost',           'Lost');

-- ---------------------------------------------------------------------------
-- 2. ETL control schema
-- ---------------------------------------------------------------------------
CREATE SEQUENCE etl.seq_run_id START WITH 1;

CREATE TABLE etl.run_log (
    log_id         BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id         BIGINT       NOT NULL,
    run_type       VARCHAR(20)  NOT NULL CHECK (run_type IN ('INITIAL', 'REFRESH', 'MARTS')),
    step_name      VARCHAR(60)  NOT NULL,
    start_time     TIMESTAMPTZ  NOT NULL,
    end_time       TIMESTAMPTZ  NOT NULL,
    rows_inserted  INTEGER      NOT NULL DEFAULT 0 CHECK (rows_inserted >= 0),
    rows_updated   INTEGER      NOT NULL DEFAULT 0 CHECK (rows_updated >= 0),
    rows_rejected  INTEGER      NOT NULL DEFAULT 0 CHECK (rows_rejected >= 0),
    status         VARCHAR(10)  NOT NULL DEFAULT 'SUCCESS' CHECK (status IN ('SUCCESS', 'WARNING', 'FAILED')),
    message        TEXT,
    CONSTRAINT ck_run_log_times CHECK (end_time >= start_time)
);

CREATE TABLE etl.dq_issue_log (
    issue_id        BIGINT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id          BIGINT       NOT NULL,
    table_name      VARCHAR(40)  NOT NULL,
    issue_type      VARCHAR(40)  NOT NULL,
    rows_detected   INTEGER      NOT NULL CHECK (rows_detected >= 0),
    rows_corrected  INTEGER      NOT NULL CHECK (rows_corrected >= 0),
    rows_rejected   INTEGER      NOT NULL CHECK (rows_rejected >= 0),
    rule_applied    VARCHAR(200) NOT NULL,
    logged_at       TIMESTAMPTZ  NOT NULL DEFAULT clock_timestamp()
);

-- High-water mark: latest event time already loaded into each fact table.
CREATE TABLE etl.watermark (
    source_name    VARCHAR(30) PRIMARY KEY,
    last_event_ts  TIMESTAMPTZ NOT NULL,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT clock_timestamp()
);

-- ---------------------------------------------------------------------------
-- 3. Warehouse dimensions.  Every dimension has a system-generated integer
--    surrogate key; the operational key is kept as a regular column.
-- ---------------------------------------------------------------------------

-- 3.1 Calendar (conformed).  sunspot_* attributes come from the external file.
CREATE TABLE dw.dim_date (
    date_key            INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    full_date           DATE         NOT NULL,
    day_of_week_num     SMALLINT     NOT NULL CHECK (day_of_week_num BETWEEN 1 AND 7),
    day_name            VARCHAR(10)  NOT NULL,
    day_type            VARCHAR(7)   NOT NULL CHECK (day_type IN ('Weekday', 'Weekend')),
    day_of_month        SMALLINT     NOT NULL,
    day_of_year         SMALLINT     NOT NULL,
    week_of_year        SMALLINT     NOT NULL,
    month_num           SMALLINT     NOT NULL CHECK (month_num BETWEEN 1 AND 12),
    month_name          VARCHAR(10)  NOT NULL,
    year_month          CHAR(7)      NOT NULL,
    quarter_num         SMALLINT     NOT NULL CHECK (quarter_num BETWEEN 1 AND 4),
    quarter_label       CHAR(2)      NOT NULL,
    year_quarter        CHAR(7)      NOT NULL,
    year_num            SMALLINT     NOT NULL,
    is_month_end        BOOLEAN      NOT NULL,
    sunspot_number      SMALLINT,
    solar_activity_level VARCHAR(12) NOT NULL DEFAULT 'No data'
        CHECK (solar_activity_level IN ('No data', 'Quiet', 'Moderate', 'Active', 'Very active')),
    CONSTRAINT uq_dim_date_full_date UNIQUE (full_date)
);

-- 3.2 Time of day (conformed), one row per minute.
CREATE TABLE dw.dim_time_of_day (
    time_key           INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    time_of_day        TIME        NOT NULL,
    hour_24            SMALLINT    NOT NULL CHECK (hour_24 BETWEEN 0 AND 23),
    minute_num         SMALLINT    NOT NULL CHECK (minute_num BETWEEN 0 AND 59),
    hour_label         CHAR(5)     NOT NULL,
    day_part           VARCHAR(10) NOT NULL CHECK (day_part IN ('Night', 'Morning', 'Afternoon', 'Evening')),
    is_business_hours  BOOLEAN     NOT NULL,
    CONSTRAINT uq_dim_time_of_day UNIQUE (time_of_day)
);

-- 3.3 Orbit (conformed).  Key 0 is the "unknown / no Earth orbit" member used
--     by deep-space probes and crew vehicles that have no orbit row.
CREATE TABLE dw.dim_orbit (
    orbit_key        INTEGER GENERATED BY DEFAULT AS IDENTITY PRIMARY KEY,
    orbit_id         INTEGER,
    orbit_type       VARCHAR(30)  NOT NULL,
    perigee_km       NUMERIC(12,2),
    apogee_km        NUMERIC(12,2),
    inclination_deg  NUMERIC(6,2),
    eccentricity     NUMERIC(8,6),
    altitude_band    VARCHAR(30)  NOT NULL,
    orbit_shape      VARCHAR(12)  NOT NULL CHECK (orbit_shape IN ('Circular', 'Elliptical', 'Unknown')),
    CONSTRAINT uq_dim_orbit_orbit_id UNIQUE (orbit_id)
);

-- 3.4 Spacecraft (conformed, slowly changing dimension TYPE 2 on status and
--     decommission_date).  Launch, rocket, launch site and agency are folded in
--     (denormalised) so the dimension is a flat star dimension, not a snowflake.
CREATE TABLE dw.dim_spacecraft (
    spacecraft_key       INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    spacecraft_id        INTEGER      NOT NULL,
    spacecraft_name      VARCHAR(100) NOT NULL,
    manufacturer         VARCHAR(100) NOT NULL,
    launch_mass_kg       NUMERIC(10,2) NOT NULL,
    spacecraft_type      VARCHAR(20)  NOT NULL CHECK (spacecraft_type IN ('Satellite', 'Probe', 'Crew capsule', 'Unclassified')),
    purpose_or_target    VARCHAR(100),
    status               VARCHAR(15)  NOT NULL,
    decommission_date    DATE,
    agency_name          VARCHAR(100) NOT NULL,
    agency_country       VARCHAR(100) NOT NULL,
    launch_date          DATE,
    launch_year          SMALLINT,
    launch_outcome       VARCHAR(30),
    rocket_model         VARCHAR(100),
    rocket_reusable      BOOLEAN,
    launch_site_name     VARCHAR(100),
    launch_site_country  VARCHAR(100),
    effective_from       TIMESTAMPTZ  NOT NULL,
    effective_to         TIMESTAMPTZ  NOT NULL DEFAULT TIMESTAMPTZ '9999-12-31 00:00:00+00',
    is_current           BOOLEAN      NOT NULL,
    CONSTRAINT uq_dim_spacecraft_version UNIQUE (spacecraft_id, effective_from),
    CONSTRAINT ck_dim_spacecraft_period  CHECK (effective_to > effective_from)
);

-- 3.5 Ground station (used by the contact-pass star only).  TYPE 1 attributes.
CREATE TABLE dw.dim_ground_station (
    station_key     INTEGER GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    station_id      INTEGER      NOT NULL,
    station_name    VARCHAR(100) NOT NULL,
    latitude        NUMERIC(9,6) NOT NULL,
    longitude       NUMERIC(9,6) NOT NULL,
    elevation_m     NUMERIC(8,2),
    antenna_count   SMALLINT     NOT NULL,
    agency_name     VARCHAR(100) NOT NULL,
    agency_country  VARCHAR(100) NOT NULL,
    hemisphere_ns   VARCHAR(5)   NOT NULL CHECK (hemisphere_ns IN ('North', 'South')),
    hemisphere_ew   VARCHAR(4)   NOT NULL CHECK (hemisphere_ew IN ('East', 'West')),
    latitude_band   VARCHAR(15)  NOT NULL,
    CONSTRAINT uq_dim_ground_station_id UNIQUE (station_id)
);

-- ---------------------------------------------------------------------------
-- 4. Fact tables
-- ---------------------------------------------------------------------------

-- 4.1 Telemetry.  GRAIN: one row represents one telemetry reading sent by one
--     spacecraft at one point in time.  reading_ref is the degenerate dimension
--     (transaction identifier built from spacecraft id and UTC timestamp).
CREATE TABLE dw.fact_telemetry (
    spacecraft_key       INTEGER      NOT NULL,
    date_key             INTEGER      NOT NULL,
    time_key             INTEGER      NOT NULL,
    orbit_key            INTEGER      NOT NULL,
    reading_ref          VARCHAR(30)  NOT NULL,
    battery_level_pct    NUMERIC(5,2) NOT NULL CHECK (battery_level_pct BETWEEN 0 AND 100),
    temperature_c        NUMERIC(6,2) NOT NULL,
    signal_strength_dbm  NUMERIC(6,2) NOT NULL,
    reading_count        SMALLINT     NOT NULL DEFAULT 1 CHECK (reading_count = 1),
    low_battery_flag     SMALLINT     NOT NULL CHECK (low_battery_flag IN (0, 1)),
    CONSTRAINT pk_fact_telemetry PRIMARY KEY (spacecraft_key, reading_ref),
    CONSTRAINT fk_ft_spacecraft FOREIGN KEY (spacecraft_key) REFERENCES dw.dim_spacecraft (spacecraft_key),
    CONSTRAINT fk_ft_date       FOREIGN KEY (date_key)       REFERENCES dw.dim_date (date_key),
    CONSTRAINT fk_ft_time       FOREIGN KEY (time_key)       REFERENCES dw.dim_time_of_day (time_key),
    CONSTRAINT fk_ft_orbit      FOREIGN KEY (orbit_key)      REFERENCES dw.dim_orbit (orbit_key)
);

-- 4.2 Contact pass.  GRAIN: one row represents one contact pass between one
--     spacecraft and one ground station (from acquisition to loss of signal).
CREATE TABLE dw.fact_contact_pass (
    spacecraft_key             INTEGER       NOT NULL,
    station_key                INTEGER       NOT NULL,
    date_key                   INTEGER       NOT NULL,
    time_key                   INTEGER       NOT NULL,
    orbit_key                  INTEGER       NOT NULL,
    pass_ref                   VARCHAR(40)   NOT NULL,
    duration_minutes           NUMERIC(8,2)  NOT NULL CHECK (duration_minutes > 0),
    data_downlinked_mb         NUMERIC(14,2) NOT NULL CHECK (data_downlinked_mb >= 0),
    downlink_rate_mb_per_min   NUMERIC(12,2) NOT NULL CHECK (downlink_rate_mb_per_min >= 0),
    pass_count                 SMALLINT      NOT NULL DEFAULT 1 CHECK (pass_count = 1),
    CONSTRAINT pk_fact_contact_pass PRIMARY KEY (spacecraft_key, station_key, pass_ref),
    CONSTRAINT fk_fc_spacecraft FOREIGN KEY (spacecraft_key) REFERENCES dw.dim_spacecraft (spacecraft_key),
    CONSTRAINT fk_fc_station    FOREIGN KEY (station_key)    REFERENCES dw.dim_ground_station (station_key),
    CONSTRAINT fk_fc_date       FOREIGN KEY (date_key)       REFERENCES dw.dim_date (date_key),
    CONSTRAINT fk_fc_time       FOREIGN KEY (time_key)       REFERENCES dw.dim_time_of_day (time_key),
    CONSTRAINT fk_fc_orbit      FOREIGN KEY (orbit_key)      REFERENCES dw.dim_orbit (orbit_key)
);

-- ---------------------------------------------------------------------------
-- 5. Indexes: every fact foreign key, plus dimension columns used in filters.
--    (The leading PK column of each fact table already indexes spacecraft_key.)
-- ---------------------------------------------------------------------------
CREATE INDEX idx_ft_date        ON dw.fact_telemetry (date_key);
CREATE INDEX idx_ft_time        ON dw.fact_telemetry (time_key);
CREATE INDEX idx_ft_orbit       ON dw.fact_telemetry (orbit_key);
CREATE INDEX idx_ft_low_battery ON dw.fact_telemetry (date_key, spacecraft_key) WHERE low_battery_flag = 1;

CREATE INDEX idx_fc_station     ON dw.fact_contact_pass (station_key);
CREATE INDEX idx_fc_date        ON dw.fact_contact_pass (date_key);
CREATE INDEX idx_fc_time        ON dw.fact_contact_pass (time_key);
CREATE INDEX idx_fc_orbit       ON dw.fact_contact_pass (orbit_key);

CREATE INDEX idx_dim_date_year_month  ON dw.dim_date (year_num, month_num);
CREATE INDEX idx_dim_date_quarter     ON dw.dim_date (year_quarter);
CREATE INDEX idx_dim_date_solar       ON dw.dim_date (solar_activity_level);
CREATE INDEX idx_dim_sc_current       ON dw.dim_spacecraft (spacecraft_id) WHERE is_current;
CREATE INDEX idx_dim_sc_type_status   ON dw.dim_spacecraft (spacecraft_type, status);
CREATE INDEX idx_dim_sc_agency        ON dw.dim_spacecraft (agency_country, agency_name);
CREATE INDEX idx_dim_orbit_type       ON dw.dim_orbit (orbit_type);
CREATE INDEX idx_dim_station_agency   ON dw.dim_ground_station (agency_country, agency_name);

COMMIT;

\echo 'Warehouse schemas stg, etl and dw created.'
