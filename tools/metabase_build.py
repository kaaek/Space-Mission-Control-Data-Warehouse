#!/usr/bin/env python3
"""Builds the Metabase executive dashboard on the dm_ops mart through Metabase's local REST API.
Requires: Metabase on localhost:3000 with the database 'Space Mission Control - dm_ops (read-only)' connected
(ops_user / ops_pass) and tools/metabase/admin_credentials.txt."""
import json, urllib.request, sys
exec(open("/tmp/claude-1000/mb.py").read())
DB = [d["id"] for d in call("GET", "/api/database", sid=sid)["data"] if "dm_ops" in d["name"]][0]
md = call("GET", f"/api/database/{DB}/metadata?include_hidden=true", sid=sid)
T = {t["name"]: t for t in md["tables"]}
F = {(t["name"], f["name"]): f["id"] for t in md["tables"] for f in t["fields"]}
fact = T["fact_daily_telemetry"]["id"]
fk = {k: F[("fact_daily_telemetry", k)] for k in ("spacecraft_key", "date_key", "orbit_key")}
def dim(table, col, via, unit=None):
    opts = {"source-field": fk[via]}
    if unit: opts["temporal-unit"] = unit
    return ["field", F[(table, col)], opts]
def meas(col): return ["field", F[("fact_daily_telemetry", col)], None]

def card(name, display, agg, breakout, settings, desc):
    q = {"source-table": fact, "aggregation": [agg]}
    if breakout: q["breakout"] = breakout
    body = {"name": name, "description": desc, "display": display, "collection_id": None,
            "dataset_query": {"database": DB, "type": "query", "query": q},
            "visualization_settings": settings}
    r = call("POST", "/api/card", body, sid=sid)
    print(name, r.get("id"), r.get("error"), r.get("body", ""))
    return r["id"]

c_kpi1 = card("Telemetry readings analysed", "scalar", ["sum", meas("reading_count")], None, {"scalar.field": "sum"},
              "AQ-01..04: volume of telemetry readings behind the dashboard.")
c_kpi2 = card("Low-battery readings (< 20 %)", "scalar", ["sum", meas("low_battery_readings")], None, {"scalar.field": "sum"},
              "AQ-02: readings with battery below 20 %.")
c_kpi3 = card("Average battery level (%)", "scalar", ["avg", meas("avg_battery_pct")], None, {"scalar.field": "avg", "scalar.decimals": 1},
              "Average of the daily average battery level.")
c_bat = card("Average battery level by spacecraft (%)", "bar", ["avg", meas("avg_battery_pct")],
             [dim("dim_spacecraft", "spacecraft_name", "spacecraft_key")],
             {"graph.dimensions": ["spacecraft_name"], "graph.metrics": ["avg"], "graph.x_axis.title_text": "Spacecraft",
              "graph.y_axis.title_text": "Average battery level (%)", "graph.y_axis.min": 50, "graph.show_values": True,
              "graph.label_value_formatting": "compact"}, "AQ-03: which spacecraft run the lowest battery levels.")
c_low = card("Low-battery readings per month", "line", ["sum", meas("low_battery_readings")],
             [dim("dim_date", "full_date", "date_key", "month")],
             {"graph.dimensions": ["full_date"], "graph.metrics": ["sum"], "graph.x_axis.title_text": "Month (click a point to drill down to weeks and days)",
              "graph.y_axis.title_text": "Readings with battery < 20 %"}, "AQ-02/AQ-05: trend of low-battery readings; drill down year > quarter > month > day.")
c_sig = card("Average signal strength by solar activity and orbit (dBm)", "bar", ["avg", meas("avg_signal_dbm")],
             [dim("dim_date", "solar_activity_level", "date_key"), dim("dim_orbit", "orbit_type", "orbit_key")],
             {"graph.dimensions": ["solar_activity_level", "orbit_type"], "graph.metrics": ["avg"],
              "graph.x_axis.title_text": "Solar activity level (NOAA/SILSO sunspot number)",
              "graph.y_axis.title_text": "Average signal strength (dBm, closer to 0 is better)", "stackable.stack_type": None},
             "AQ-04: does solar activity (external data) degrade signal strength, and does the orbit matter?")
c_type = card("Low-battery readings by spacecraft type and agency country", "bar", ["sum", meas("low_battery_readings")],
              [dim("dim_spacecraft", "spacecraft_type", "spacecraft_key"), dim("dim_spacecraft", "agency_country", "spacecraft_key")],
              {"graph.dimensions": ["spacecraft_type", "agency_country"], "graph.metrics": ["sum"],
               "graph.x_axis.title_text": "Spacecraft type", "graph.y_axis.title_text": "Readings with battery < 20 %",
               "stackable.stack_type": "stacked"}, "AQ-01: where do the low-battery readings concentrate?")

params = [
    {"id": "date", "name": "Date", "slug": "date", "type": "date/all-options"},
    {"id": "sctype", "name": "Spacecraft type", "slug": "spacecraft_type", "type": "string/="},
    {"id": "country", "name": "Agency country", "slug": "agency_country", "type": "string/="},
]
d = call("POST", "/api/dashboard", {"name": "Spacecraft Operations - Executive Dashboard",
        "description": "Data mart dm_ops (spacecraft operations). Filters: date, spacecraft type, agency country.",
        "parameters": params}, sid=sid)
print("dashboard", d.get("id"), d.get("error"), d.get("body", ""))
def maps(cid):
    return [
        {"parameter_id": "date", "card_id": cid, "target": ["dimension", dim("dim_date", "full_date", "date_key")]},
        {"parameter_id": "sctype", "card_id": cid, "target": ["dimension", dim("dim_spacecraft", "spacecraft_type", "spacecraft_key")]},
        {"parameter_id": "country", "card_id": cid, "target": ["dimension", dim("dim_spacecraft", "agency_country", "spacecraft_key")]},
    ]
layout = [(c_kpi1, 0, 0, 8, 3), (c_kpi2, 0, 8, 8, 3), (c_kpi3, 0, 16, 8, 3),
          (c_bat, 3, 0, 12, 7), (c_low, 3, 12, 12, 7), (c_sig, 10, 0, 12, 7), (c_type, 10, 12, 12, 7)]
dashcards = [{"id": -(i + 1), "card_id": cid, "row": r, "col": c, "size_x": sx, "size_y": sy,
              "parameter_mappings": maps(cid), "visualization_settings": {}, "series": []}
             for i, (cid, r, c, sx, sy) in enumerate(layout)]
r = call("PUT", f"/api/dashboard/{d['id']}", {"dashcards": dashcards}, sid=sid)
print("layout", r.get("error"), r.get("body", ""))
print("URL: http://localhost:3000/dashboard/%s" % d["id"])
json.dump(call("GET", f"/api/dashboard/{d['id']}", sid=sid), open(P4 + "/dashboard/metabase_dashboard_export.json", "w"), indent=1)
