#!/usr/bin/env python3
"""Draws the Phase IV star-schema diagrams (ERDPlus star-schema look) as SVG/HTML.

Usage: python3 diagrams.py <output_dir>
Each figure is written as <name>.html; render to PNG with
  brave-browser --headless=new --screenshot=out.png --window-size=W,H --force-device-scale-factor=2 file.html
"""
import sys, os, math

FACT = "#8b0033"      # fact header (AUB maroon)
DIM = "#37474f"       # dimension header
CONF = "#00695c"      # conformed dimension header
ROW = 22
W = 270


def T(name, kind, cols, x, y, w=W):
    return dict(name=name, kind=kind, cols=cols, x=x, y=y, w=w, h=34 + ROW * len(cols))


# column: (name, type-ish label, flag) flag in PK, FK, PKFK, DD (degenerate dim), T2, EXT, '' ...
def dim_date(full=True, ext=True):
    cols = [("date_key", "INT", "PK"), ("full_date", "DATE", ""), ("day_of_week_num", "SMALLINT", ""),
            ("day_name", "VARCHAR", ""), ("day_type", "VARCHAR", ""), ("day_of_month", "SMALLINT", ""),
            ("day_of_year", "SMALLINT", ""), ("week_of_year", "SMALLINT", ""), ("month_num", "SMALLINT", ""),
            ("month_name", "VARCHAR", ""), ("year_month", "CHAR(7)", ""), ("quarter_num", "SMALLINT", ""),
            ("quarter_label", "CHAR(2)", ""), ("year_quarter", "CHAR(7)", ""), ("year_num", "SMALLINT", ""),
            ("is_month_end", "BOOLEAN", ""), ("sunspot_number", "SMALLINT", "EXT"),
            ("solar_activity_level", "VARCHAR", "EXT")]
    return cols


DIM_DATE_SHORT = [("date_key", "INT", "PK"), ("full_date", "DATE", ""), ("day_name / day_type", "VARCHAR", ""),
                  ("month_name, year_month", "VARCHAR", ""), ("quarter_label, year_quarter", "CHAR", ""),
                  ("year_num", "SMALLINT", ""), ("sunspot_number", "SMALLINT", "EXT"),
                  ("solar_activity_level", "VARCHAR", "EXT")]
DIM_TIME = [("time_key", "INT", "PK"), ("time_of_day", "TIME", ""), ("hour_24", "SMALLINT", ""),
            ("minute_num", "SMALLINT", ""), ("hour_label", "CHAR(5)", ""), ("day_part", "VARCHAR", ""),
            ("is_business_hours", "BOOLEAN", "")]
DIM_ORBIT = [("orbit_key", "INT", "PK"), ("orbit_id", "INT", ""), ("orbit_type", "VARCHAR", ""),
             ("perigee_km", "NUMERIC", ""), ("apogee_km", "NUMERIC", ""), ("inclination_deg", "NUMERIC", ""),
             ("eccentricity", "NUMERIC", ""), ("altitude_band", "VARCHAR", ""), ("orbit_shape", "VARCHAR", "")]
DIM_SC = [("spacecraft_key", "INT", "PK"), ("spacecraft_id", "INT", ""), ("spacecraft_name", "VARCHAR", ""),
          ("manufacturer", "VARCHAR", ""), ("launch_mass_kg", "NUMERIC", ""), ("spacecraft_type", "VARCHAR", ""),
          ("purpose_or_target", "VARCHAR", ""), ("status", "VARCHAR", "T2"), ("decommission_date", "DATE", "T2"),
          ("agency_name", "VARCHAR", ""), ("agency_country", "VARCHAR", ""), ("launch_date", "DATE", ""),
          ("launch_year", "SMALLINT", ""), ("launch_outcome", "VARCHAR", ""), ("rocket_model", "VARCHAR", ""),
          ("rocket_reusable", "BOOLEAN", ""), ("launch_site_name", "VARCHAR", ""),
          ("launch_site_country", "VARCHAR", ""), ("effective_from", "TIMESTAMPTZ", "T2"),
          ("effective_to", "TIMESTAMPTZ", "T2"), ("is_current", "BOOLEAN", "T2")]
DIM_SC_SHORT = [("spacecraft_key", "INT", "PK"), ("spacecraft_id", "INT", ""), ("spacecraft_name", "VARCHAR", ""),
                ("spacecraft_type", "VARCHAR", ""), ("status", "VARCHAR", "T2"),
                ("agency_name, agency_country", "VARCHAR", ""), ("rocket_model, launch_site_*", "VARCHAR", ""),
                ("effective_from / _to, is_current", "", "T2")]
DIM_ST = [("station_key", "INT", "PK"), ("station_id", "INT", ""), ("station_name", "VARCHAR", ""),
          ("latitude", "NUMERIC", ""), ("longitude", "NUMERIC", ""), ("elevation_m", "NUMERIC", ""),
          ("antenna_count", "SMALLINT", ""), ("agency_name", "VARCHAR", ""), ("agency_country", "VARCHAR", ""),
          ("hemisphere_ns", "VARCHAR", ""), ("hemisphere_ew", "VARCHAR", ""), ("latitude_band", "VARCHAR", "")]
F_TEL = [("spacecraft_key", "INT", "PKFK"), ("reading_ref", "VARCHAR", "PKDD"), ("date_key", "INT", "FK"),
         ("time_key", "INT", "FK"), ("orbit_key", "INT", "FK"), ("battery_level_pct", "NUMERIC", "M"),
         ("temperature_c", "NUMERIC", "M"), ("signal_strength_dbm", "NUMERIC", "M"),
         ("reading_count", "SMALLINT", "M"), ("low_battery_flag", "SMALLINT", "M")]
F_PASS = [("spacecraft_key", "INT", "PKFK"), ("station_key", "INT", "PKFK"), ("pass_ref", "VARCHAR", "PKDD"),
          ("date_key", "INT", "FK"), ("time_key", "INT", "FK"), ("orbit_key", "INT", "FK"),
          ("duration_minutes", "NUMERIC", "M"), ("data_downlinked_mb", "NUMERIC", "M"),
          ("downlink_rate_mb_per_min", "NUMERIC", "M"), ("pass_count", "SMALLINT", "M")]
F_DAILY = [("spacecraft_key", "INT", "PKFK"), ("date_key", "INT", "PKFK"), ("orbit_key", "INT", "FK"),
           ("reading_count", "INT", "M"), ("avg_battery_pct", "NUMERIC", "M"), ("min_battery_pct", "NUMERIC", "M"),
           ("avg_temperature_c", "NUMERIC", "M"), ("min_temperature_c", "NUMERIC", "M"),
           ("max_temperature_c", "NUMERIC", "M"), ("avg_signal_dbm", "NUMERIC", "M"),
           ("low_battery_readings", "INT", "M")]
F_PASS_MART = [("spacecraft_key", "INT", "PKFK"), ("station_key", "INT", "PKFK"), ("pass_ref", "VARCHAR", "PKDD"),
               ("date_key", "INT", "FK"), ("time_key", "INT", "FK"), ("duration_minutes", "NUMERIC", "M"),
               ("data_downlinked_mb", "NUMERIC", "M"), ("downlink_rate_mb_per_min", "NUMERIC", "M"),
               ("pass_count", "SMALLINT", "M")]

DD_OPS = [("date_key", "INT", "PK"), ("full_date", "DATE", ""), ("day_name", "VARCHAR", ""),
          ("day_type", "VARCHAR", ""), ("month_num, month_name", "", ""), ("year_month", "CHAR(7)", ""),
          ("quarter_label, year_quarter", "", ""), ("year_num", "SMALLINT", ""), ("sunspot_number", "SMALLINT", "EXT"),
          ("solar_activity_level", "VARCHAR", "EXT")]
DSC_OPS = [("spacecraft_key", "INT", "PK"), ("spacecraft_id", "INT", ""), ("spacecraft_name", "VARCHAR", ""),
           ("spacecraft_type", "VARCHAR", ""), ("purpose_or_target", "VARCHAR", ""), ("status", "VARCHAR", "T2"),
           ("agency_name", "VARCHAR", ""), ("agency_country", "VARCHAR", ""), ("rocket_model", "VARCHAR", ""),
           ("launch_year", "SMALLINT", ""), ("effective_from / _to", "TIMESTAMPTZ", "T2"), ("is_current", "BOOLEAN", "T2")]
DOR_OPS = [("orbit_key", "INT", "PK"), ("orbit_type", "VARCHAR", ""), ("altitude_band", "VARCHAR", ""),
           ("orbit_shape", "VARCHAR", ""), ("inclination_deg", "NUMERIC", "")]
DD_COMMS = [("date_key", "INT", "PK"), ("full_date", "DATE", ""), ("day_name", "VARCHAR", ""),
            ("day_type", "VARCHAR", ""), ("month_num, month_name", "", ""), ("year_month", "CHAR(7)", ""),
            ("quarter_label, year_quarter", "", ""), ("year_num", "SMALLINT", "")]
DT_COMMS = [("time_key", "INT", "PK"), ("hour_label", "CHAR(5)", ""), ("hour_24", "SMALLINT", ""),
            ("day_part", "VARCHAR", ""), ("is_business_hours", "BOOLEAN", "")]
DSC_COMMS = [("spacecraft_key", "INT", "PK"), ("spacecraft_id", "INT", ""), ("spacecraft_name", "VARCHAR", ""),
             ("spacecraft_type", "VARCHAR", ""), ("agency_name", "VARCHAR", ""), ("agency_country", "VARCHAR", ""),
             ("status", "VARCHAR", "T2"), ("is_current", "BOOLEAN", "T2")]
DST_COMMS = [("station_key", "INT", "PK"), ("station_id", "INT", ""), ("station_name", "VARCHAR", ""),
             ("latitude", "NUMERIC", ""), ("longitude", "NUMERIC", ""), ("antenna_count", "SMALLINT", ""),
             ("agency_name", "VARCHAR", ""), ("agency_country", "VARCHAR", ""), ("hemisphere_ns", "VARCHAR", ""),
             ("hemisphere_ew", "VARCHAR", ""), ("latitude_band", "VARCHAR", "")]

FLAG_TXT = {"PK": "PK", "FK": "FK", "PKFK": "PK, FK", "PKDD": "PK, DD", "T2": "SCD2", "EXT": "ext", "M": "measure"}


def esc(s):
    return s.replace("&", "&amp;").replace("<", "&lt;")


def box_svg(t):
    color = FACT if t["kind"] == "fact" else (CONF if t["kind"] == "conf" else DIM)
    x, y, w, h = t["x"], t["y"], t["w"], t["h"]
    out = [f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="#fff" stroke="{color}" stroke-width="2"/>',
           f'<path d="M{x},{y+34} L{x},{y+6} Q{x},{y} {x+6},{y} L{x+w-6},{y} Q{x+w},{y} {x+w},{y+6} L{x+w},{y+34} Z" fill="{color}"/>',
           f'<text x="{x+w/2}" y="{y+22}" text-anchor="middle" fill="#fff" font-size="15" font-weight="700">{esc(t["name"])}</text>']
    for i, (cn, ty, fl) in enumerate(t["cols"]):
        cy = y + 34 + ROW * i
        if i % 2 == 1:
            out.append(f'<rect x="{x+1}" y="{cy}" width="{w-2}" height="{ROW}" fill="#f5f5f5"/>')
        bold = ' font-weight="700"' if "PK" in fl else ""
        fill = "#8b0033" if fl == "M" else ("#00695c" if fl in ("EXT", "T2") else "#222")
        out.append(f'<text x="{x+10}" y="{cy+15}" font-size="12.5"{bold} fill="{fill}">{esc(cn)}</text>')
        if fl:
            out.append(f'<text x="{x+w-8}" y="{cy+15}" font-size="10.5" text-anchor="end" fill="#777">{FLAG_TXT.get(fl, fl)}</text>')
    return "\n".join(out)


def clip(t, tx, ty):
    """point on the border of box t on the line from its center towards (tx,ty)"""
    cx, cy = t["x"] + t["w"] / 2, t["y"] + t["h"] / 2
    dx, dy = tx - cx, ty - cy
    if dx == 0 and dy == 0:
        return cx, cy
    sx = (t["w"] / 2) / abs(dx) if dx else 1e9
    sy = (t["h"] / 2) / abs(dy) if dy else 1e9
    s = min(sx, sy)
    return cx + dx * s, cy + dy * s


def edge_svg(a, b, lab_a="N", lab_b="1"):
    ax, ay = a["x"] + a["w"] / 2, a["y"] + a["h"] / 2
    bx, by = b["x"] + b["w"] / 2, b["y"] + b["h"] / 2
    p1 = clip(a, bx, by)
    p2 = clip(b, ax, ay)
    def lab(p, q, txt):
        dx, dy = q[0] - p[0], q[1] - p[1]
        n = math.hypot(dx, dy) or 1
        return p[0] + dx / n * 16 + (-dy / n) * 9, p[1] + dy / n * 16 + (dx / n) * 9 + 4
    l1, l2 = lab(p1, p2, lab_a), lab(p2, p1, lab_b)
    return (f'<line x1="{p1[0]:.1f}" y1="{p1[1]:.1f}" x2="{p2[0]:.1f}" y2="{p2[1]:.1f}" stroke="#555" stroke-width="1.6"/>'
            f'<text x="{l1[0]:.1f}" y="{l1[1]:.1f}" font-size="12" font-weight="700" fill="#333" text-anchor="middle">{lab_a}</text>'
            f'<text x="{l2[0]:.1f}" y="{l2[1]:.1f}" font-size="12" font-weight="700" fill="#333" text-anchor="middle">{lab_b}</text>')


def legend(x, y):
    items = [(FACT, "fact table"), (CONF, "conformed dimension"), (DIM, "dimension")]
    s = [f'<text x="{x}" y="{y}" font-size="12" fill="#444" font-weight="700">Legend</text>']
    for i, (c, n) in enumerate(items):
        s.append(f'<rect x="{x}" y="{y+10+i*20}" width="16" height="12" fill="{c}"/>'
                 f'<text x="{x+24}" y="{y+21+i*20}" font-size="12" fill="#333">{n}</text>')
    s.append(f'<text x="{x}" y="{y+84}" font-size="11" fill="#555">PK primary key · FK foreign key · DD degenerate dimension</text>')
    s.append(f'<text x="{x}" y="{y+100}" font-size="11" fill="#555">SCD2 = Type 2 attribute · ext = from external file · measure = fact measure</text>')
    return "\n".join(s)


def figure(path, title, boxes, edges, width, height, leg=(20, None)):
    parts = [f'<text x="{width/2}" y="30" text-anchor="middle" font-size="20" font-weight="700" fill="#222">{esc(title)}</text>']
    byname = {b["name"]: b for b in boxes}
    for a, b, la, lb in edges:
        parts.append(edge_svg(byname[a], byname[b], la, lb))
    for b in boxes:
        parts.append(box_svg(b))
    parts.append(legend(leg[0], leg[1] if leg[1] else height - 120))
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" viewBox="0 0 {width} {height}" '
           f'font-family="Helvetica, Arial, sans-serif">{"".join(parts)}</svg>')
    with open(path, "w") as f:
        f.write(f'<!doctype html><html><head><meta charset="utf-8"><style>html,body{{margin:0;background:#fff}}</style></head><body>{svg}</body></html>')


def main(out):
    os.makedirs(out, exist_ok=True)
    # --- constellation (abbreviated columns) ---
    ft = T("dw.fact_telemetry", "fact", F_TEL, 40, 330)
    fc = T("dw.fact_contact_pass", "fact", F_PASS, 1300, 330)
    dd = T("dw.dim_date", "conf", DIM_DATE_SHORT, 640, 60)
    dt = T("dw.dim_time_of_day", "conf", DIM_TIME, 640, 300)
    do = T("dw.dim_orbit", "conf", DIM_ORBIT, 640, 520)
    ds = T("dw.dim_spacecraft", "conf", DIM_SC_SHORT, 640, 790)
    dg = T("dw.dim_ground_station", "dim", DIM_ST, 1300, 700)
    boxes = [ft, fc, dd, dt, do, ds, dg]
    edges = []
    for f in ("dw.fact_telemetry", "dw.fact_contact_pass"):
        for d in ("dw.dim_date", "dw.dim_time_of_day", "dw.dim_orbit", "dw.dim_spacecraft"):
            edges.append((f, d, "N", "1"))
    edges.append(("dw.fact_contact_pass", "dw.dim_ground_station", "N", "1"))
    figure(os.path.join(out, "fig_constellation.html"),
           "Data warehouse constellation: two fact tables sharing four conformed dimensions",
           boxes, edges, 1640, 1120, leg=(40, 960))
    # --- star 1: telemetry ---
    ft = T("dw.fact_telemetry", "fact", F_TEL, 470, 300)
    boxes = [ft,
             T("dw.dim_date", "conf", dim_date(), 60, 40),
             T("dw.dim_time_of_day", "conf", DIM_TIME, 470, 40),
             T("dw.dim_orbit", "conf", DIM_ORBIT, 860, 40),
             T("dw.dim_spacecraft", "conf", DIM_SC, 860, 330)]
    edges = [("dw.fact_telemetry", n, "N", "1") for n in ("dw.dim_date", "dw.dim_time_of_day", "dw.dim_orbit", "dw.dim_spacecraft")]
    figure(os.path.join(out, "fig_star_telemetry.html"), "Star 1: telemetry readings (grain: one reading of one spacecraft)",
           boxes, edges, 1180, 900, leg=(60, 560))
    # --- star 2: contact pass ---
    fp = T("dw.fact_contact_pass", "fact", F_PASS, 470, 330)
    boxes = [fp,
             T("dw.dim_date", "conf", dim_date(), 60, 40),
             T("dw.dim_time_of_day", "conf", DIM_TIME, 470, 40),
             T("dw.dim_orbit", "conf", DIM_ORBIT, 860, 40),
             T("dw.dim_spacecraft", "conf", DIM_SC, 860, 340),
             T("dw.dim_ground_station", "dim", DIM_ST, 60, 560)]
    edges = [("dw.fact_contact_pass", n, "N", "1") for n in ("dw.dim_date", "dw.dim_time_of_day", "dw.dim_orbit", "dw.dim_spacecraft", "dw.dim_ground_station")]
    figure(os.path.join(out, "fig_star_contact.html"), "Star 2: contact passes (grain: one pass of one spacecraft over one ground station)",
           boxes, edges, 1180, 960, leg=(60, 860))
    # --- mart A ---
    fa = T("dm_ops.fact_daily_telemetry", "fact", F_DAILY, 400, 310)
    boxes = [fa, T("dm_ops.dim_date", "conf", DD_OPS, 60, 40), T("dm_ops.dim_orbit", "conf", DOR_OPS, 470, 40),
             T("dm_ops.dim_spacecraft", "conf", DSC_OPS, 820, 150)]
    edges = [("dm_ops.fact_daily_telemetry", n, "N", "1") for n in ("dm_ops.dim_date", "dm_ops.dim_orbit", "dm_ops.dim_spacecraft")]
    figure(os.path.join(out, "fig_mart_ops.html"), "Data mart A (dm_ops): daily telemetry per spacecraft (aggregated fact)",
           boxes, edges, 1130, 700, leg=(60, 560))
    # --- mart B ---
    fb = T("dm_comms.fact_contact_pass", "fact", F_PASS_MART, 420, 320)
    boxes = [fb, T("dm_comms.dim_date", "conf", DD_COMMS, 60, 40), T("dm_comms.dim_time_of_day", "conf", DT_COMMS, 420, 40),
             T("dm_comms.dim_spacecraft", "conf", DSC_COMMS, 800, 40), T("dm_comms.dim_ground_station", "dim", DST_COMMS, 800, 330)]
    edges = [("dm_comms.fact_contact_pass", n, "N", "1") for n in ("dm_comms.dim_date", "dm_comms.dim_time_of_day", "dm_comms.dim_spacecraft", "dm_comms.dim_ground_station")]
    figure(os.path.join(out, "fig_mart_comms.html"), "Data mart B (dm_comms): contact passes (detailed fact)",
           boxes, edges, 1130, 760, leg=(60, 620))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else ".")
