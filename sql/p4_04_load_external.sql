-- =============================================================================
-- EECE 433 - Database Systems | Project Phase IV
-- Script  : p4_04_load_external.sql  -  import the external data set into staging
-- DBMS    : PostgreSQL 18
-- Usage   : run from the project root folder (the folder that contains data/ and sql/):
--           psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control -f sql/p4_04_load_external.sql
--
-- External source: NOAA/SILSO "International Sunspot Number" daily series (CSV, ';' separated)
--   https://www.sidc.be/SILSO/INFO/sndtotcsv.php   (file: data/SN_d_tot_V2.0.csv)
-- The file is loaded AS-IS (all columns as text) with the COPY statement; psql's
-- \copy is the client-side form of COPY, so the file need not be readable by the
-- server process.  Server-side equivalent (absolute path, readable by postgres):
--   COPY stg.ext_sunspot_raw FROM '/path/to/data/SN_d_tot_V2.0.csv' WITH (FORMAT csv, DELIMITER ';');
-- IDEMPOTENT: the staging table is emptied first.
-- =============================================================================

\set ON_ERROR_STOP on
SET client_min_messages = warning;

TRUNCATE stg.ext_sunspot_raw;
\copy stg.ext_sunspot_raw FROM 'data/SN_d_tot_V2.0.csv' WITH (FORMAT csv, DELIMITER ';')

SELECT COUNT(*) AS rows_loaded, MIN(TRIM(year_txt)) AS first_year, MAX(TRIM(year_txt)) AS last_year
  FROM stg.ext_sunspot_raw;
SELECT * FROM stg.ext_sunspot_raw WHERE TRIM(year_txt) = '2026' AND TRIM(month_txt) = '10' ORDER BY day_txt LIMIT 5;
