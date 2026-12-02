#!/usr/bin/env bash
# Starts a local Metabase (needs Java 21+ and metabase.jar from https://www.metabase.com/start/oss/).
# The dashboard "Spacecraft Operations - Executive Dashboard" is rebuilt on the dm_ops mart with metabase_build.py
# (connection: host localhost, database space_mission_control, user ops_user / ops_pass, read-only role_ops_analyst).
MB_DB_FILE="$PWD/metabase.db" MB_JETTY_PORT=3000 java -jar metabase.jar
