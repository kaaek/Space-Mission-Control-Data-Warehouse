# Space Mission Control: Data Warehouse and Data Marts

**EECE 433 Database Systems Course Project**
Authors: Rayna Mhanna, Khalil El Kaaki

DBMS: PostgreSQL 18 (`psql` client). All scripts are plain SQL (stored procedures, functions, views). No ETL tool, import wizard or external preprocessing is used; the only non-SQL parts are the ERDPlus diagrams (design) and the Metabase dashboard (BI front-end).

## Overview

We load two sources into one PostgreSQL database. The first is the operational database of a space agency (29 tables). The second is the public NOAA/SILSO sunspot file. SQL stored procedures clean the data and load it into a warehouse. Two data marts and a Metabase dashboard sit on top.

![Architecture: two sources go through staging and SQL-only ETL into the dw warehouse, which feeds the dm_ops and dm_comms data marts, OLAP queries and the dashboard](docs/images/architecture.png)

*Two sources, SQL-only ETL, one warehouse and two data marts, all in one PostgreSQL database.*

### Star schemas

The warehouse (`dw`) has two fact tables and five dimensions. Telemetry readings and ground-station passes share four conformed dimensions. This lets us combine both facts in one query.

![Constellation schema: fact_telemetry and fact_contact_pass share dim_date, dim_time_of_day, dim_orbit and dim_spacecraft; dim_ground_station belongs to the contact pass fact](docs/images/constellation.png)

*Two fact tables share four conformed dimensions. The spacecraft dimension keeps history with SCD Type 2.*

### Data marts

Each mart is fed from `dw` only. `dm_ops` holds daily telemetry per spacecraft. `dm_comms` holds the detailed ground-station passes.

![Data mart dm_ops (A): fact_daily_telemetry with dim_spacecraft, dim_date and dim_orbit](diagrams/data_mart_a_ops.png)
![Data mart dm_comms: fact_contact_pass with dim_spacecraft, dim_date, dim_time_of_day and dim_ground_station](diagrams/data_mart_b_comms.png)

*The operations mart (`dm_ops`, first) and the communications mart (`dm_comms`, second).*

## 1. Folder content

| Path                     | Content                                                                                                                                                                      |
| ------------------------ | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `sql/phase3/`            | Phase III scripts (operational database), a copy of the Phase III deliverables                                                                                               |
| `sql/p4_*.sql`           | Phase IV scripts (this phase)                                                                                                                                                |
| `data/SN_d_tot_V2.0.csv` | External data set: NOAA/SILSO daily International Sunspot Number ([source](https://www.sidc.be/SILSO/INFO/sndtotcsv.php), CC BY-NC 4.0, SILSO, Royal Observatory of Belgium) |
| `diagrams/`              | Star-schema diagrams of the warehouse and the marts (PNG), including the two data mart diagrams.                                                                             |
| `docs/images/`           | Resized images used in this README.                                                                                                                                          |
| `shots/`                 | Screenshots of pgAdmin and Metabase.                                                                                                                                         |
| `dashboard/`             | Metabase dashboard: export (`metabase_dashboard_export.json`), the script that builds it (`metabase_build.py`), `start_metabase.sh`                                          |
| `tools/`                 | Report and diagram build scripts. See [`tools/SETUP.md`](tools/SETUP.md)                                                                                                     |
| `run_all.sh`             | Optional wrapper that runs steps 3 to 9 below in order                                                                                                                       |

## 2. Prerequisites

- PostgreSQL 18 running on `localhost:5432`, and a `SUPERUSER` account (examples use `postgres`).
- An empty database named `space_mission_control`:
  ```sql
  CREATE DATABASE space_mission_control;
  ```
- Run every `psql` command from **this folder** (the one that contains `sql/` and `data/`), because the external file is referenced with a relative path.
- Set the password once, and define the shorthand used below:
  ```bash
  export PGPASSWORD=<INSERT_YOUR_POSTGRES_PASSWORD>
  PSQL="psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control"
  ```

## 3. Run order (empty DBMS to populated data marts)

### Phase III (operational database, source system 1)

| Step | Command                                 | What it does                                 |
| ---- | --------------------------------------- | -------------------------------------------- |
| 1    | `$PSQL -f sql/phase3/phase3_schema.sql` | Tables, indexes, views, procedures, triggers |
| 2    | `$PSQL -f sql/phase3/phase3_seed.sql`   | Phase III sample data                        |

### Phase IV

| Step | Command                                   | What it does                                                                                                                           |
| ---- | ----------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------- |
| 3    | `$PSQL -f sql/p4_01_dw_schema.sql`        | Schemas `stg`, `etl`, `dw`: staging, ETL control tables, 5 dimensions, 2 fact tables, indexes                                          |
| 4    | `$PSQL -f sql/p4_02_etl_procedures.sql`   | Complete ETL as stored procedures (initial load, refresh load, SCD Type 2, cleansing, logging, reconciliation view)                    |
| 5    | `$PSQL -f sql/p4_03_marts_and_roles.sql`  | Data marts `dm_ops` and `dm_comms`, mart refresh procedure, roles and GRANTs                                                           |
| 6    | `$PSQL -f sql/p4_04_load_external.sql`    | Imports `data/SN_d_tot_V2.0.csv` into `stg` with `COPY`                                                                                |
| 7    | `$PSQL -f sql/p4_05_extend_source.sql`    | Extends the operational data with a 4-month history (telemetry, contact passes) using SQL only                                         |
| 8    | `$PSQL -f sql/p4_06_run_initial_load.sql` | Initial load of the warehouse and first mart refresh; prints ETL log, data-quality log, reconciliation                                 |
| 8b   | `$PSQL -f sql/p4_06b_dq_walkthrough.sql`  | Data-quality demo: shows dirty staged rows, runs the cleansing, shows clean rows; rebuilds the warehouse                               |
| 9    | `$PSQL -f sql/p4_07_demo_refresh.sql`     | Adds new transactions, changes an SCD attribute, runs the refresh load and the mart refresh; before/after (self-contained, repeatable) |

### Demonstrations and queries (read-only, any order, after step 9)

| Step | Command                                      | What it does                                                                                    |
| ---- | -------------------------------------------- | ----------------------------------------------------------------------------------------------- |
| 10   | `$PSQL -f sql/p4_08_olap_queries.sql`        | AQ-01 to AQ-13 (slice/dice, pivot, drill down/up, drill across, ROLLUP, CUBE, window functions) |
| 11   | `$PSQL -f sql/p4_09_oltp_vs_olap.sql`        | Same question on OLTP and OLAP: joins, plans, time                                              |
| 12   | `$PSQL -f sql/p4_10_access_control_demo.sql` | Roles: allowed and denied statements (denied statements are **expected** to raise errors)       |

Steps 3 to 9 are also available as one command:

```bash
./run_all.sh localhost postgres space_mission_control
```

All scripts are idempotent and can be re-run: steps 3 to 5 recreate their schemas and roles, step 6 empties and refills the staging table, step 7 regenerates the history, and steps 8 to 9 rebuild the warehouse.

## 4. Production entry points (what a scheduler would call)

```sql
CALL etl.initial_load(p_inject_dq => FALSE);  -- first load (TRUE injects demo data-quality problems)
CALL etl.refresh_load();                      -- nightly: only new/changed rows (watermark + SCD2)
CALL etl.refresh_marts();                     -- after each refresh: rebuilds dm_ops and dm_comms from dw
SELECT * FROM etl.v_reconciliation;           -- source vs warehouse totals
SELECT * FROM etl.run_log ORDER BY log_id;    -- ETL log
SELECT * FROM etl.dq_issue_log;               -- data-quality issues detected / corrected / rejected
```

### Quality checks

The view `etl.v_reconciliation` compares the source with the warehouse. The rule is source rows = warehouse rows + rejected rows.

![pgAdmin showing the reconciliation query with seven checks, all marked MATCH](shots/pgadmin_02_reconciliation_crop.jpg)

*Seven checks compare the source with the warehouse. All seven match once rejected rows are counted.*

The refresh load keeps history with SCD Type 2. When a spacecraft changes status, the old row closes and a new row opens. Old facts keep pointing to the old version.

![pgAdmin showing two spacecraft with an old closed row and a new current row each](shots/pgadmin_03_scd2_crop.jpg)

*Starlink-1007 becomes Decommissioned and IRNSS-1I becomes Active. Each gets a new current row.*

## 5. Database accounts created by step 5

Training passwords, for the BI tool and the demo.

| Account      | Password     | Role                 | Access                             |
| ------------ | ------------ | -------------------- | ---------------------------------- |
| `ops_user`   | `ops_pass`   | `role_ops_analyst`   | `SELECT` on schema `dm_ops` only   |
| `comms_user` | `comms_pass` | `role_comms_analyst` | `SELECT` on schema `dm_comms` only |

Metabase connects to the `dm_ops` mart with `ops_user`.

## 6. Conventions

Same naming and style as Phase III: snake*case, explicit constraint names (`pk*`/`fk*`/`uq*`/`ck*`), `idx*`prefix for indexes, one transaction per DDL script, keywords in upper case. Surrogate keys are`GENERATED ... AS IDENTITY`. Dates and times in the warehouse are stored in UTC.

## 7. Dashboard (BI front-end, Section 3.8 of the handout)

- **Tool:** Metabase (open source, v0.65), run locally with Java: `java -jar metabase.jar` (<http://localhost:3000>). The jar is not in git, see [`tools/SETUP.md`](tools/SETUP.md).
- **Source:** data mart `dm_ops`, connected with the read-only login `ops_user` / `ops_pass` (host `localhost`, port `5432`, database `space_mission_control`).
- **Content:** "Spacecraft Operations - Executive Dashboard": 3 number cards, 4 charts (battery by spacecraft, monthly low-battery trend with drill-down month > week > day, signal strength by solar activity and orbit, low-battery readings by spacecraft type and agency country) and 3 slicers (date, spacecraft type, agency country). Screenshots and a user guide are in Chapter 5.8 of the report.
- **Rebuild:** start Metabase, complete its first-run setup, connect the database as above and run `python3 dashboard/metabase_build.py` (it reads the admin credentials from a local file; adapt the two lines at the top of the script), or import the cards by hand from `metabase_dashboard_export.json`.

![Metabase dashboard in dark theme with three number cards, four charts and three filters](shots/metabase_01_dashboard.jpg)

*The executive dashboard on `dm_ops`: 133,828 readings, 463 low-battery readings and three filters.*

The sunspot data from the external source shows up in the dashboard and in the OLAP queries. Active solar days cost Earth-orbiting spacecraft about 8 dB of signal. Query AQ-04 shows it with `CUBE`.

![psql output of query AQ-04: average signal strength by orbit type and solar activity level](figures/term/aq_04.png)

*Average signal strength drops from about -85 dBm on quiet days to about -93 dBm on active days.*
