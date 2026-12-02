#!/usr/bin/env bash
# Convenience wrapper: builds the whole Phase IV system in README.md order.
# Prerequisite: the Phase III database (phase3_schema.sql + phase3_seed.sql) is loaded.
# Usage: PGPASSWORD=<INSERT_YOUR_POSTGRES_PASSWORD> ./run_all.sh [host] [user] [database]
set -euo pipefail
cd "$(dirname "$0")"
H="${1:-localhost}"; U="${2:-postgres}"; D="${3:-space_mission_control}"
for f in p4_01_dw_schema p4_02_etl_procedures p4_03_marts_and_roles p4_04_load_external \
         p4_05_extend_source p4_06_run_initial_load p4_06b_dq_walkthrough p4_07_demo_refresh; do
  echo ">>> $f"; psql -v ON_ERROR_STOP=1 -q -h "$H" -U "$U" -d "$D" -f "sql/$f.sql"
done
