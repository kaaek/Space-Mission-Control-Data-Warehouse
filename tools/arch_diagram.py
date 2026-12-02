#!/usr/bin/env python3
"""Figure 5.1: architecture of the Phase IV data warehousing system (Figure 1 of the handout adapted)."""
import sys
out = sys.argv[1]
W, H = 1500, 640
def box(x, y, w, h, title, lines, stroke, fill):
    s = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="12" fill="{fill}" stroke="{stroke}" stroke-width="2.2"/>'
    s += f'<text x="{x+w/2}" y="{y+30}" text-anchor="middle" font-size="19" font-weight="700" fill="{stroke}">{title}</text>'
    for i, l in enumerate(lines):
        s += f'<text x="{x+w/2}" y="{y+58+i*22}" text-anchor="middle" font-size="14.5" fill="#333">{l}</text>'
    return s
def arrow(x1, y1, x2, y2, dash=False):
    d = ' stroke-dasharray="6 5"' if dash else ''
    return (f'<line x1="{x1}" y1="{y1}" x2="{x2}" y2="{y2}" stroke="#555" stroke-width="2.2"{d} marker-end="url(#a)"/>')
b = '#1f3b73'; m = '#8b0033'; g = '#00695c'
parts = [
 '<defs><marker id="a" markerWidth="10" markerHeight="8" refX="9" refY="4" orient="auto"><path d="M0,0 L10,4 L0,8 Z" fill="#555"/></marker></defs>',
 f'<text x="{W/2}" y="32" text-anchor="middle" font-size="21" font-weight="700" fill="#222">Architecture of the Space Mission Control data warehousing system</text>',
 f'<text x="1000" y="75" font-size="14" font-style="italic" fill="{m}">dependent data marts: fed only by the data warehouse</text>',
 box(20, 110, 250, 150, "Source 1", ["Operational database", "Phase III (OLTP)", "schema public, 29 tables", "PostgreSQL 18"], b, "#eef3fb"),
 box(20, 330, 250, 150, "Source 2", ["External data set (CSV)", "NOAA/SILSO daily", "sunspot number", "76,305 rows, 1818-2026"], b, "#eef3fb"),
 box(335, 110, 270, 370, "ETL (stored procedures)", ["schema stg: extract, as-is", "COPY of the external file", "", "Transform: cleanse, derive,", "surrogate keys, SCD Type 2,", "calendar loop, lookups", "", "Load: initial + refresh", "schema etl: log, DQ log,", "watermarks, reconciliation"], m, "#fbeef2"),
 box(670, 110, 270, 370, "Data warehouse", ["schema dw", "", "constellation of 2 stars", "fact_telemetry", "fact_contact_pass", "", "5 dimensions, 4 conformed:", "date, time of day, orbit,", "spacecraft (SCD 2)", "+ ground station"], m, "#fbeef2"),
 box(1005, 110, 230, 170, "Data Mart A", ["schema dm_ops", "star schema", "Spacecraft Operations", "aggregated daily fact"], g, "#eaf5f2"),
 box(1005, 310, 230, 170, "Data Mart B", ["schema dm_comms", "star schema", "Ground Network Ops", "detailed pass fact"], g, "#eaf5f2"),
 box(1290, 110, 195, 370, "BI / OLAP", ["OLAP queries", "(AQ-01 .. AQ-13)", "", "Metabase", "dashboard", "", "read-only roles:", "role_ops_analyst", "role_comms_analyst"], b, "#eef3fb"),
 arrow(270, 185, 335, 230), arrow(270, 405, 335, 360), arrow(605, 295, 670, 295),
 arrow(940, 230, 1005, 195), arrow(940, 360, 1005, 395), arrow(1235, 195, 1290, 230), arrow(1235, 395, 1290, 360),
 f'<text x="{W/2}" y="545" text-anchor="middle" font-size="14" fill="#444">Each layer lives in its own schema of the database space_mission_control: public (source), stg, etl, dw, dm_ops, dm_comms.</text>',
 f'<text x="{W/2}" y="568" text-anchor="middle" font-size="14" fill="#444">Marts are loaded by etl.refresh_marts() from schema dw only; they have no source system or ETL of their own.</text>',
]
svg = f'<svg xmlns="http://www.w3.org/2000/svg" width="{W}" height="{H}" viewBox="0 0 {W} {H}" font-family="Helvetica, Arial, sans-serif">{"".join(parts)}</svg>'
open(out, "w").write(f'<!doctype html><html><head><meta charset="utf-8"><style>html,body{{margin:0;background:#fff}}</style></head><body>{svg}</body></html>')
