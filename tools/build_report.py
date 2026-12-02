#!/usr/bin/env python3
"""Builds the Phase IV report (docx) from the Phase III report: cover update, contribution statement,
revision log, table of contents, Chapters 1-4 unchanged, new Chapter 5, references, appendices.
Run with the docxenv interpreter:  tools/docxenv/bin/python tools/build_report.py"""
import copy, re, struct, sys, os
import docx
from docx.shared import Inches, Pt, Emu
from docx.oxml.ns import qn
from docx.oxml import OxmlElement
from docx.enum.style import WD_STYLE_TYPE

P4 = "/home/khalil/Data/Classes/Fall 26-27/EECE 433/Project/Phase-4"
SRC = "/home/khalil/Data/Classes/Fall 26-27/EECE 433/Project/Phase-3/433 - Phase 3 corrected (tables and lists fixed).docx"
OUT = P4 + "/report/project_phase4_202404585_202402880.docx"
FIG = P4 + "/figures"
TXT = P4 + "/figures/txt"
SHOT = P4 + "/shots"
os.makedirs(P4 + "/report", exist_ok=True)

d = docx.Document(SRC)
P = list(d.paragraphs)
body = d.element.body
sectPr = body.find(qn("w:sectPr"))

# ---------------------------------------------------------------- templates (cloned from Phase III paragraphs)
T_BODY = P[157]._p
T_H2 = P[183]._p
T_H3 = next(p for p in P if p.style.name == "Heading 3")._p
T_SECTION = P[154]._p
T_CAPTION = P[794]._p
T_CODE = next(p for p in P if p.style.name == "Code Block")._p
T_BULLET = P[163]._p
T_CELL_P = d.tables[2].rows[1].cells[0].paragraphs[0]._p
TABLE_STYLE = d.tables[2]._tbl.tblPr.find(qn("w:tblStyle")).get(qn("w:val"))


def _strip_ids(el):
    for a in list(el.attrib):
        if a.endswith("paraId") or a.endswith("textId"):
            del el.attrib[a]


def _first_rpr(p_el):
    r = p_el.find(qn("w:r"))
    if r is not None and r.find(qn("w:rPr")) is not None:
        return copy.deepcopy(r.find(qn("w:rPr")))
    return None


def make_par(tmpl, text="", bold=None, italic=None, size=None, page_break=False, align=None, keep_next=False):
    p = copy.deepcopy(tmpl)
    _strip_ids(p)
    rpr = _first_rpr(p)
    for ch in list(p):
        if ch.tag != qn("w:pPr"):
            p.remove(ch)
    ppr = p.find(qn("w:pPr"))
    if ppr is None:
        ppr = OxmlElement("w:pPr")
        p.insert(0, ppr)
    if page_break and ppr.find(qn("w:pageBreakBefore")) is None:
        pb = OxmlElement("w:pageBreakBefore")
        ppr.insert(1 if ppr.find(qn("w:pStyle")) is not None else 0, pb)
    if keep_next and ppr.find(qn("w:keepNext")) is None:
        ppr.insert(1 if ppr.find(qn("w:pStyle")) is not None else 0, OxmlElement("w:keepNext"))
    if align:
        for j in ppr.findall(qn("w:jc")):
            ppr.remove(j)
        jc = OxmlElement("w:jc"); jc.set(qn("w:val"), align); ppr.append(jc)
    if text:
        add_runs(p, text, rpr, bold, italic, size)
    return p


def add_runs(p, text, rpr, bold=None, italic=None, size=None):
    """text may contain **bold** and `code` segments."""
    parts = re.split(r"(\*\*[^*]+\*\*|~[^~]+~|`[^`]+`)", text)
    for part in parts:
        if not part:
            continue
        b, c, it_ = bold, False, italic
        if part.startswith("~"):
            part = part[1:-1]; it_ = True
        elif part.startswith("**"):
            part = part[2:-2]; b = True
        elif part.startswith("`"):
            part = part[1:-1]; c = True
        r = OxmlElement("w:r")
        rp = copy.deepcopy(rpr) if rpr is not None else OxmlElement("w:rPr")
        for tag in ("w:b", "w:bCs", "w:i", "w:iCs"):
            for e in rp.findall(qn(tag)):
                rp.remove(e)
        if b:
            rp.insert(0, OxmlElement("w:b"))
        if it_:
            rp.insert(0, OxmlElement("w:i"))
        if c:
            for e in rp.findall(qn("w:rFonts")):
                rp.remove(e)
            rf = OxmlElement("w:rFonts")
            for a in ("w:ascii", "w:hAnsi", "w:cs"):
                rf.set(qn(a), "Courier New")
            rp.insert(0, rf)
        if size:
            for tag in ("w:sz", "w:szCs"):
                for e in rp.findall(qn(tag)):
                    rp.remove(e)
            for tag in ("w:sz", "w:szCs"):
                s = OxmlElement(tag); s.set(qn("w:val"), str(int(size * 2))); rp.append(s)
        r.append(rp)
        t = OxmlElement("w:t"); t.set(qn("xml:space"), "preserve"); t.text = part
        r.append(t)
        p.append(r)


# ---------------------------------------------------------------- block collection (two passes: numbering, then build)
blocks = []          # (kind, payload)
def H2(t, pb=False): blocks.append(("h2", t, pb))
def H3(t): blocks.append(("h3", t))
def PAR(t): blocks.append(("p", t))
def BUL(items): blocks.append(("bul", items))
def CODE(t): blocks.append(("code", t))
def TABLE(key, caption, header, rows, widths, size=10, align=None): blocks.append(("table", key, caption, header, rows, widths, size, align))
def FIGURE(key, path, caption, width=7.0, maxh=8.6): blocks.append(("fig", key, path, caption, width, maxh))
def SECTION(t): blocks.append(("section", t))
def PB(): blocks.append(("pagebreak",))

NUM = {}
FIG0, TAB0 = 108, 28   # Phase III ends with Figure 107 and Table 27 (its Table 28 moves to the front matter)

def numbering():
    f, t = FIG0, TAB0
    for b in blocks:
        if b[0] == "fig":
            NUM["F:" + b[1]] = f; f += 1
        elif b[0] == "table" and b[1]:
            NUM["T:" + b[1]] = t; t += 1

def ref(text):
    return re.sub(r"\{([FT]):(\w+)\}", lambda m: ("Figure " if m.group(1) == "F" else "Table ") + str(NUM[m.group(1) + ":" + m.group(2)]), text)


def img_size(path):
    with open(path, "rb") as fh:
        head = fh.read(32)
    if head[:8] == b"\x89PNG\r\n\x1a\n":
        w, h = struct.unpack(">II", head[16:24])
        return w, h
    # jpeg
    import io
    with open(path, "rb") as fh:
        data = fh.read()
    i = 2
    while i < len(data):
        if data[i] != 0xFF:
            i += 1; continue
        marker = data[i + 1]
        if marker in (0xC0, 0xC1, 0xC2):
            h, w = struct.unpack(">HH", data[i + 5:i + 9]); return w, h
        seg = struct.unpack(">H", data[i + 2:i + 4])[0]
        i += 2 + seg
    return 1500, 800


def caption_par(kind, number, text):
    p = copy.deepcopy(T_CAPTION)
    _strip_ids(p)
    rpr = _first_rpr(p)
    for ch in list(p):
        if ch.tag != qn("w:pPr"):
            p.remove(ch)
    def run(inner):
        r = OxmlElement("w:r")
        r.append(copy.deepcopy(rpr) if rpr is not None else OxmlElement("w:rPr"))
        for e in inner:
            r.append(e)
        p.append(r)
    def t(s):
        e = OxmlElement("w:t"); e.set(qn("xml:space"), "preserve"); e.text = s; return e
    def fc(kind_):
        e = OxmlElement("w:fldChar"); e.set(qn("w:fldCharType"), kind_); return e
    def it(s):
        e = OxmlElement("w:instrText"); e.set(qn("xml:space"), "preserve"); e.text = s; return e
    run([t(kind + " ")])
    run([fc("begin")]); run([it(f" SEQ {kind} \\* ARABIC ")]); run([fc("separate")]); run([t(str(number))]); run([fc("end")])
    run([t(": " + text)])
    return p


def pic_par(path, width, maxh):
    w, h = img_size(path)
    iw = min(width, 7.1)
    ih = iw * h / w
    if ih > maxh:
        iw = iw * maxh / ih
    p = d.add_paragraph()
    ppr = p._p.get_or_add_pPr()
    jc = OxmlElement("w:jc"); jc.set(qn("w:val"), "center"); ppr.append(jc)
    sp = OxmlElement("w:spacing"); sp.set(qn("w:before"), "60"); sp.set(qn("w:after"), "60"); ppr.append(sp)
    kn = OxmlElement("w:keepNext"); ppr.insert(0, kn)
    p.add_run().add_picture(path, width=Inches(iw))
    return p._p


def make_table(header, rows, widths, size, align=None):
    ncol = len(header)
    t = d.add_table(rows=1 + len(rows), cols=ncol)
    tbl = t._tbl
    sty = d.styles.get_by_id(TABLE_STYLE, WD_STYLE_TYPE.TABLE)
    if sty is not None:
        t.style = sty
    t.autofit = False
    tblPr = tbl.tblPr
    for e in tblPr.findall(qn("w:tblW")):
        tblPr.remove(e)
    tw = OxmlElement("w:tblW"); tw.set(qn("w:w"), str(int(sum(widths) * 1440))); tw.set(qn("w:type"), "dxa"); tblPr.append(tw)
    # borders (thin) so the table is readable regardless of the style definition
    bd = OxmlElement("w:tblBorders")
    for side in ("top", "left", "bottom", "right", "insideH", "insideV"):
        e = OxmlElement("w:" + side); e.set(qn("w:val"), "single"); e.set(qn("w:sz"), "4"); e.set(qn("w:space"), "0"); e.set(qn("w:color"), "808080"); bd.append(e)
    for e in tblPr.findall(qn("w:tblBorders")):
        tblPr.remove(e)
    tblPr.append(bd)
    grid = tbl.find(qn("w:tblGrid"))
    for i, gc in enumerate(grid.findall(qn("w:gridCol"))):
        gc.set(qn("w:w"), str(int(widths[i] * 1440)))
    all_rows = [header] + rows
    for ri, row in enumerate(all_rows):
        tr = tbl.findall(qn("w:tr"))[ri]
        if ri == 0:
            trPr = tr.get_or_add_trPr()
            trPr.append(OxmlElement("w:tblHeader"))
        trPr = tr.get_or_add_trPr()
        trPr.append(OxmlElement("w:cantSplit"))
        for ci, val in enumerate(row):
            tc = tr.findall(qn("w:tc"))[ci]
            tcPr = tc.get_or_add_tcPr()
            for e in tcPr.findall(qn("w:tcW")):
                tcPr.remove(e)
            w_ = OxmlElement("w:tcW"); w_.set(qn("w:w"), str(int(widths[ci] * 1440))); w_.set(qn("w:type"), "dxa"); tcPr.append(w_)
            if ri == 0:
                shd = OxmlElement("w:shd"); shd.set(qn("w:val"), "clear"); shd.set(qn("w:color"), "auto"); shd.set(qn("w:fill"), "D9D9D9"); tcPr.append(shd)
            for p in tc.findall(qn("w:p")):
                tc.remove(p)
            lines = str(val).split("\n")
            for ln in lines:
                p = copy.deepcopy(T_CELL_P)
                _strip_ids(p)
                rpr = _first_rpr(p)
                for ch in list(p):
                    if ch.tag != qn("w:pPr"):
                        p.remove(ch)
                ppr = p.find(qn("w:pPr"))
                for j in ppr.findall(qn("w:jc")):
                    ppr.remove(j)
                al = "center" if ri == 0 else (align[ci] if align else None)
                if al:
                    jc = OxmlElement("w:jc"); jc.set(qn("w:val"), al); ppr.append(jc)
                sp = ppr.find(qn("w:spacing"))
                if sp is None:
                    sp = OxmlElement("w:spacing"); ppr.append(sp)
                for a in list(sp.attrib):
                    del sp.attrib[a]
                sp.set(qn("w:before"), "20"); sp.set(qn("w:after"), "20"); sp.set(qn("w:line"), "240"); sp.set(qn("w:lineRule"), "auto")
                add_runs(p, ln, rpr, bold=True if ri == 0 else None, size=size)
                tc.append(p)
    return tbl


def emit(blocks_):
    els = []
    for b in blocks_:
        k = b[0]
        if k == "section":
            els.append(make_par(T_SECTION, ref(b[1]), page_break=True))
        elif k == "h2":
            els.append(make_par(T_H2, ref(b[1]), page_break=b[2], keep_next=True))
        elif k == "h3":
            els.append(make_par(T_H3, ref(b[1]), keep_next=True))
        elif k == "p":
            els.append(make_par(T_BODY, ref(b[1])))
        elif k == "bul":
            for it_ in b[1]:
                els.append(make_par(T_BULLET, ref(it_)))
        elif k == "code":
            for ln in b[1].rstrip("\n").split("\n"):
                els.append(make_par(T_CODE, ("`" + ln + "`") if ln.strip() else " ", size=8))
            els.append(make_par(T_BODY, ""))
        elif k == "pagebreak":
            els.append(make_par(T_BODY, "", page_break=True))
        elif k == "table":
            _, key, cap, header, rows, widths, size, align = b
            if cap:
                num = NUM["T:" + key]
                cp = caption_par("Table", num, ref(cap))
                kp = OxmlElement("w:keepNext"); cp.find(qn("w:pPr")).insert(1, kp)
                els.append(cp)
            tbl = make_table(header, rows, widths, size, align)
            els.append(tbl)
            els.append(make_par(T_BODY, ""))
        elif k == "fig":
            _, key, path, cap, width, maxh = b
            els.append(pic_par(path, width, maxh))
            els.append(caption_par("Figure", NUM["F:" + key], ref(cap)))
    return els


# =====================================================================================================
#                                           CHAPTER 5 CONTENT
# =====================================================================================================
def sql_aq(aid):
    t = open(P4 + "/sql/p4_08_olap_queries.sql").read()
    i = t.index("\\echo '==== " + aid + " ")
    j = t.find("\n\\echo '====", i + 10)
    chunk = t[i:j if j > 0 else len(t)]
    lines = [l for l in chunk.split("\n") if not l.startswith("\\echo")]
    return "\n".join(lines).strip()


def snippet(fn, start, end):
    t = open(P4 + "/sql/" + fn).read()
    i = t.index(start)
    j = t.index(end, i) + len(end)
    return t[i:j]


def tail_lines(fn, n=None):
    return open(TXT + "/" + fn).read()


FIG_T = lambda n: FIG + "/term/" + n + ".png"

SECTION("Chapter 5: Data Warehouse & Dependent Data Marts")
PAR("This chapter extends the operational database of Chapters 1 to 4 with an analytical layer. The Phase III database "
    "(schema `public`, 29 tables) keeps serving day-to-day space operations; managers, however, ask questions over months of "
    "history that would slow the operational system down: how do battery levels evolve, when do ground stations carry the most "
    "data, does solar activity hurt radio links? We therefore built a dimensionally modeled data warehouse that integrates the "
    "operational database with an external data set, an ETL written entirely in SQL stored procedures, two dependent data marts "
    "with role-based access control, a set of OLAP queries, and an executive dashboard. All scripts are SQL and run inside "
    "PostgreSQL 18; the only non-SQL tools are the diagram scripts used for the figures and the Metabase dashboard. The run order of all scripts "
    "is given in the file `README.txt` and summarized in Appendix A.")

# ------------------------------------------------------------------ 5.1
H2("5.1 Architecture")
PAR("{F:arch} adapts the target architecture of the handout to our system. Two sources feed the ETL: the operational database "
    "(Source 1) and a public data set of daily sunspot numbers (Source 2). The ETL extracts both into the staging schema `stg`, "
    "cleanses and transforms the data, and loads the data warehouse `dw`, a constellation of two stars sharing four conformed "
    "dimensions. Two dependent data marts, `dm_ops` and `dm_comms`, are populated only from `dw` by the procedure `etl.refresh_marts()`; they have no source "
    "system and no ETL of their own. The OLAP queries and the dashboard read the warehouse and the marts, and each user group "
    "gets a read-only role for its own mart.")
FIGURE("arch", FIG + "/fig_architecture.png", "Architecture of the Space Mission Control data warehousing system", 7.1)
TABLE("layers", "Layers of the system and the schema that holds each of them",
      ["Layer", "Schema", "Content", "Filled by"],
      [["Source 1 (OLTP)", "public", "29 operational tables of Phase III (+ generated history, see 5.2.4)", "Phase III scripts, p4_05_extend_source.sql"],
       ["Source 2 (external)", "stg.ext_sunspot_raw", "NOAA/SILSO daily sunspot number, loaded as-is", "COPY in p4_04_load_external.sql"],
       ["Staging", "stg", "8 landing tables without constraints, mapping table, rejected rows", "etl.extract_sources, etl.cleanse_staging"],
       ["ETL control", "etl", "run log, data-quality log, watermarks, reconciliation view, 18 procedures and functions", "created by p4_01, p4_02, p4_03"],
       ["Data warehouse", "dw", "5 dimensions, 2 fact tables", "etl.initial_load, etl.refresh_load"],
       ["Data mart A", "dm_ops", "3 dimensions, 1 aggregated fact table", "etl.refresh_marts (from dw only)"],
       ["Data mart B", "dm_comms", "4 dimensions, 1 detailed fact table", "etl.refresh_marts (from dw only)"]],
      [1.25, 1.2, 2.9, 1.9], 10)
FIGURE("pg_schemas", SHOT + "/pgadmin_01_schemas.jpg", "pgAdmin 4: the database space_mission_control with the schemas dm_comms, dm_ops, dw, etl, public and stg", 6.6, 5.0)

# ------------------------------------------------------------------ 5.2
H2("5.2 Analytical Requirements", pb=True)
PAR("The analytical outlook of Chapter 1 asked operational questions: how many spacecraft do we own, what did a launch carry, which "
    "stations contacted a spacecraft yesterday? Those are answered from the current state of the operational database. The "
    "managers of a space agency, however, also need questions about the evolution of the system over time. We refined the outlook "
    "into the requirements below.")
H3("5.2.1 Subjects of analysis")
TABLE("subjects", "Subjects of analysis and their fact tables",
      ["Subject", "Fact table", "Operational source", "Why it matters"],
      [["Telemetry readings", "fact_telemetry", "telemetry_reading (+ spacecraft, orbit, launch, rocket, launch_site, agency, subtype tables)",
        "Health of the fleet: battery, temperature and signal strength every minute; early warning of power problems."],
       ["Ground contact passes", "fact_contact_pass", "contact_pass (+ ground_station, agency, spacecraft)",
        "Capacity and use of the ground network: how many passes, how long, how much data is downlinked."]],
      [1.35, 1.35, 2.3, 2.25], 10)
H3("5.2.2 User groups and decisions")
TABLE("groups", "User groups served by the two data marts",
      ["User group", "Data mart", "Decisions they make"],
      [["Spacecraft Operations managers (flight operations, power and thermal engineers)", "dm_ops (schema dm_ops)",
        "Which spacecraft need a power-budget review or safe-mode planning; whether a mission phase is degrading the fleet; whether solar "
        "activity requires operating margins."],
       ["Ground Network Operations managers (antenna scheduling, communications)", "dm_comms (schema dm_comms)",
        "How to schedule passes over stations; which stations are saturated or idle; where to renegotiate agency contracts or add antennas."]],
      [2.3, 1.4, 3.55], 10)
H3("5.2.3 Analytical questions")
PAR("{T:aq} lists the 13 analytical questions. Each is tagged with its subject (T = telemetry, C = contact passes) and user group "
    "(OPS = Spacecraft Operations, NET = Ground Network Operations). Six questions serve the operations mart, five serve the "
    "network mart, and two (AQ-11, AQ-12) combine both subjects through the conformed dimensions. Section 5.7 answers every question "
    "with SQL.")
AQ = [
    ["AQ-01", "Compare the average battery level of each spacecraft type, per agency country, between Q3 and Q4 2026.", "T", "OPS"],
    ["AQ-02", "Which three spacecraft recorded the most low-battery readings (< 20 %) in each month?", "T", "OPS"],
    ["AQ-03", "Show the average battery level of every spacecraft as a cross-tab with one column per month.", "T", "OPS"],
    ["AQ-04", "Does solar activity (external sunspot data) degrade the average signal strength, and does the orbit type matter?", "T", "OPS"],
    ["AQ-05", "How many low-battery readings occurred per year, quarter and month (with sub-totals), and which were the worst days of October?", "T", "OPS"],
    ["AQ-06", "How did a spacecraft behave before and after its status changed?", "T", "OPS"],
    ["AQ-07", "How much data did each ground station downlink, rolled up by agency country and agency?", "C", "NET"],
    ["AQ-08", "Are passes during business hours longer or faster than at other times, on weekdays versus weekends?", "C", "NET"],
    ["AQ-09", "How many passes does each station handle in each part of the day?", "C", "NET"],
    ["AQ-10", "Which three stations downlinked the most data in each month?", "C", "NET"],
    ["AQ-11", "For October 2026: do spacecraft with a weaker signal downlink less data?", "T + C", "OPS + NET"],
    ["AQ-12", "Per agency country and day type: average daily low-battery readings next to average daily data downlinked.", "T + C", "OPS + NET"],
    ["AQ-13", "What share of all downlinked data does each station hemisphere and latitude band carry?", "C", "NET"],
]
TABLE("aq", "Analytical questions", ["ID", "Question", "Subject", "User group"], AQ, [0.65, 4.65, 0.75, 1.2], 10)

H3("5.2.4 Source system analysis")
PAR("**Source 1: the Phase III operational database.** {T:src1} lists the tables and columns that are analytically useful and why the others are left out. "
    "The Phase III seed holds only two days of telemetry (2026-11-05 to 2026-11-07, 31,680 readings) and 13 contact passes; the handout warns "
    "that too little data makes every query trivial. We therefore extended the operational tables with a four-month history using the SQL script "
    "`p4_05_extend_source.sql` (generate_series and a deterministic hash function): a telemetry reading every 15 minutes for each of the 11 "
    "spacecraft that report telemetry (about 101,000 rows) and three passes per spacecraft per day (3,168 rows). The generated data is synthetic: "
    "battery levels follow the orbit cycle with two ageing spacecraft and occasional power anomalies; signal strength depends on the orbit "
    "and on the sunspot number of the day; the amount of downlinked data decreases slightly on days of high solar activity. The script is idempotent "
    "(it deletes and regenerates the history) and never touches the Phase III seed rows.")
TABLE("src1", "Analytically useful tables and columns of Source 1",
      ["Operational table", "Columns used", "Use in the warehouse"],
      [["telemetry_reading", "spacecraft_id, reading_time, battery_level, temperature, signal_strength", "Fact table fact_telemetry (all measures)"],
       ["contact_pass", "spacecraft_id, station_id, start_time, end_time, data_downlinked", "Fact table fact_contact_pass; duration and rate are derived"],
       ["spacecraft", "spacecraft_id, name, manufacturer, launch_mass, status, decommission_date, agency_id, launch_id, orbit_id", "dim_spacecraft (status and decommission_date change: SCD Type 2)"],
       ["satellite, probe, crew_capsule", "purpose, target_body (type membership)", "spacecraft_type and purpose_or_target of dim_spacecraft"],
       ["launch, rocket, launch_site", "launch_datetime, outcome, model_name, reusable, site name and country", "Folded into dim_spacecraft (no snowflake)"],
       ["agency", "name, country", "Folded into dim_spacecraft and dim_ground_station"],
       ["orbit", "orbit_type, perigee, apogee, inclination, eccentricity", "dim_orbit"],
       ["ground_station", "station_id, name, latitude, longitude, elevation, antenna_count, agency_id", "dim_ground_station"],
       ["Not used", "astronaut, mission tables, training tables, debris_object, conjunction_warning, instrument tables, flight_controller tables", "Outside the two subjects of analysis; candidates for future stars (see 5.9)"]],
      [1.6, 3.3, 2.35], 10)
PAR("**Source 2: external data set (NOAA/SILSO daily International Sunspot Number).** Solar activity influences radio propagation and spacecraft "
    "electronics, which our operational database cannot tell us. The file `SN_d_tot_V2.0.csv` is published by SILSO, World Data Center for the production, "
    "preservation and dissemination of the international sunspot number, Royal Observatory of Belgium, Brussels "
    "(https://www.sidc.be/SILSO/INFO/sndtotcsv.php, licence CC BY-NC 4.0, downloaded on 2026-12-01). It has 76,305 daily rows from 1 January 1818 to "
    "30 November 2026, with the fields year, month, day, fractional year, sunspot number (-1 when missing), standard deviation, number of observations and "
    "a provisional flag. We use the date and the sunspot number; the file is loaded as-is with COPY and joined to the calendar dimension. "
    "{T:sample} shows a sample as it sits in staging, before any cleanup.")
TABLE("sample", "Sample of the external file as loaded into stg.ext_sunspot_raw (all fields are text)",
      ["year", "month", "day", "frac. year", "sunspot number", "std. dev.", "observations", "provisional"],
      [["2026", "10", "01", "2026.749", "23", "6.1", "45", "0"], ["2026", "10", "02", "2026.752", "24", "9.4", "47", "0"],
       ["2026", "10", "03", "2026.755", "43", "9.0", "34", "0"], ["2026", "10", "04", "2026.758", "47", "8.6", "36", "0"],
       ["2026", "10", "05", "2026.760", "60", "12.9", "53", "0"]],
      [0.7, 0.7, 0.6, 1.0, 1.3, 0.9, 1.1, 0.95], 10, align=["center"] * 8)
H3("5.2.5 Operational versus analytical data")
TABLE("oltpolap", "Operational database versus data warehouse",
      ["Characteristic", "Operational database (Phase III)", "Data warehouse (Phase IV)"],
      [["Time horizon", "Current state; telemetry kept as long as it is operationally useful", "Historical: four months of facts, calendar from 2013 to 2027, Type 2 history of spacecraft status"],
       ["Level of detail", "Normalized, one row per entity or event", "Detailed facts (one reading, one pass) in denormalized stars; aggregated fact only in the data mart"],
       ["Volatility", "Rows inserted, updated and deleted all day; triggers enforce rules", "Insert-only facts, loaded by scheduled ETL; dimensions change only through the ETL"],
       ["Users", "Operators and applications (flight controllers, ground stations)", "Managers and analysts through OLAP queries and the dashboard (read-only roles)"],
       ["Orientation", "Application-oriented: 29 tables for operational processes", "Subject-oriented: telemetry and contact passes, integrated with external solar data"],
       ["Typical query", "Which station contacted spacecraft 4 yesterday?", "How did battery levels evolve per spacecraft type and quarter?"]],
      [1.3, 2.9, 3.05], 10)

# ------------------------------------------------------------------ 5.3
H2("5.3 Dimensional Model of the Data Warehouse", pb=True)
PAR("The warehouse is a constellation (galaxy) of two stars that share four conformed dimensions ({F:const}). The diagrams follow the star-schema "
    "conventions of ERDPlus (fact tables, dimension tables, one foreign-key line per dimension); they were drawn from the implemented DDL with a small script "
    "(`tools/diagrams.py`), so that the figures always match the database. {F:star1} and {F:star2} show each star with all its columns.")
FIGURE("const", FIG + "/fig_constellation.png", "Data warehouse constellation: two fact tables sharing four conformed dimensions", 7.1, 8.4)
H3("5.3.1 Fact tables and grain (requirement a)")
TABLE("facts", "Fact tables, grain statements and measures",
      ["Fact table", "Grain statement (one row represents ...)", "Measures", "Degenerate dimension"],
      [["fact_telemetry", "... one telemetry reading sent by one spacecraft at one point in time (finest grain the source records: one minute).",
        "battery_level_pct, temperature_c, signal_strength_dbm (semi-additive: average), reading_count (additive, always 1), low_battery_flag (additive, 0/1)",
        "reading_ref (spacecraft id + UTC timestamp)"],
       ["fact_contact_pass", "... one contact pass between one spacecraft and one ground station, from acquisition to loss of signal.",
        "duration_minutes, data_downlinked_mb (additive), downlink_rate_mb_per_min (derived, non-additive: ratio), pass_count (additive, always 1)",
        "pass_ref (spacecraft id, station id + UTC start)"]],
      [1.2, 2.3, 2.6, 1.15], 10)
PAR("Both fact tables are **detailed**: they keep the finest grain the sources allow. Each fact table has more than two numeric measures and a single grain, so "
    "no measure is stored at a mixed level of detail. The time of day of the event is a dimension key (`time_key`), because the sources record it.")
FIGURE("star1", FIG + "/fig_star_telemetry.png", "Star 1: telemetry readings (grain: one reading of one spacecraft)", 6.5, 6.4)
FIGURE("star2", FIG + "/fig_star_contact.png", "Star 2: contact passes (grain: one pass of one spacecraft over one ground station)", 6.5, 6.8)
H3("5.3.2 Dimensions (requirement b)")
PAR("There are five dimensions. The four shared by both facts are conformed: they are the same physical tables, with the same surrogate keys, "
    "so that results of the two stars can be combined (drill across, AQ-11 and AQ-12). {T:dims} gives, for each dimension, the two questions of "
    "Chapter 8: can it be created from the existing sources, and is it useful for analyzing the subject? The calendar dimension contains day name, day type, "
    "week, month, quarter and year, so that analysis by weekday, month or quarter is possible; it also carries attributes from the external source.")
TABLE("dims", "Dimensions of the warehouse",
      ["Dimension", "Rows", "Shared", "Key attributes", "Created from existing sources?", "Useful for the subjects?"],
      [["dim_date", "5,478", "yes", "full_date, day_name, day_type, month, quarter, year, **sunspot_number, solar_activity_level (external)**",
        "Generated by a loop; external attributes from the SILSO file", "Yes: every analytical question slices by time"],
       ["dim_time_of_day", "1,440", "yes", "time_of_day, hour_24, day_part, is_business_hours",
        "Generated (one row per minute)", "Yes: passes and readings depend on the hour; sources record the time"],
       ["dim_orbit", "7", "yes", "orbit_type, perigee, apogee, inclination, altitude_band, orbit_shape (member 0 = none/deep space)",
        "Yes: table orbit", "Yes: signal and battery depend on the orbit"],
       ["dim_spacecraft", "18 versions of 16 spacecraft", "yes", "name, type, status (SCD 2), agency, country, rocket, launch site",
        "Yes: spacecraft + subtypes + launch + rocket + launch_site + agency", "Yes: all questions group by spacecraft or agency"],
       ["dim_ground_station", "6", "no (pass star only)", "name, latitude, longitude, antenna_count, agency, country, hemisphere, latitude_band",
        "Yes: ground_station + agency", "Yes: network questions group by station and country"]],
      [1.15, 0.7, 0.75, 2.05, 1.4, 1.2], 9)
H3("5.3.3 Surrogate keys, degenerate dimensions and time (requirements c and d)")
PAR("Every dimension has a system-generated integer surrogate key (`GENERATED ALWAYS AS IDENTITY`, or `BY DEFAULT` for `dim_orbit` so that the unknown member can get key 0); "
    "the operational key (`spacecraft_id`, `station_id`, `orbit_id`) is kept as a regular column. The transaction identifier is a degenerate dimension in both facts: "
    "`reading_ref` and `pass_ref`. The primary keys follow the rule \"dimension key + transaction identifier\": `(spacecraft_key, reading_ref)` and "
    "`(spacecraft_key, station_key, pass_ref)`. Both sources record the time of day, so both facts reference `dim_time_of_day` at minute precision.")
H3("5.3.4 Slowly changing dimensions (requirement e)")
PAR("`dim_spacecraft` handles change as **Type 2**: when the status or the decommission date of a spacecraft changes, the current row is closed "
    "(`effective_to` is set) and a new row is inserted with a new surrogate key, `effective_from` and `is_current = TRUE`. Facts point to the version that was valid when the event "
    "happened, so history is never rewritten. {T:scd} states the type chosen for every other attribute that can change and why.")
TABLE("scd", "Slowly changing dimension treatment of the attributes",
      ["Dimension", "Attribute(s)", "Type", "Justification"],
      [["dim_spacecraft", "status, decommission_date, effective_from/to, is_current", "2", "Analysis must compare behaviour before and after a status change (AQ-06); a fact keeps its version."],
       ["dim_spacecraft", "spacecraft_name, manufacturer, launch_mass_kg, purpose_or_target, agency_name, agency_country", "1", "Changes are corrections (typos, re-labelling); the old value has no analytical meaning."],
       ["dim_spacecraft", "launch_date, launch_outcome, rocket_model, launch_site_*", "0", "Facts about the launch never change after it happened."],
       ["dim_ground_station", "all attributes", "1", "Antenna counts and names are overwritten; no question needs the old values."],
       ["dim_orbit", "all attributes", "1", "Orbit parameters are overwritten. A Type 3 column (previous orbit) was considered and rejected: no question asks for it."],
       ["dim_date, dim_time_of_day", "all attributes", "0", "Calendar attributes are fixed; the external sunspot value is only filled in when the file is loaded."]],
      [1.3, 2.5, 0.5, 2.95], 10, align=[None, None, "center", None])
H3("5.3.5 Drill hierarchies (requirement f)")
TABLE("hier", "Drill hierarchies",
      ["Dimension", "Hierarchy (top to bottom)", "Used in"],
      [["dim_date", "year_num -> quarter_label -> month -> full_date", "AQ-05a (ROLLUP), AQ-05b, dashboard drill-down"],
       ["dim_spacecraft", "agency_country -> agency_name -> spacecraft_name", "AQ-01, AQ-02, AQ-12"],
       ["dim_ground_station", "agency_country -> agency_name -> station_name", "AQ-07 (ROLLUP)"],
       ["dim_time_of_day", "day_part -> hour_24 -> time_of_day (minute)", "AQ-08, AQ-09"],
       ["dim_orbit", "altitude_band -> orbit_type -> orbit_id", "AQ-04"]],
      [1.5, 3.2, 2.55], 10)
H3("5.3.6 No snowflaking (requirement g)")
PAR("No dimension is normalized. Launch, rocket, launch site, agency and the subtype of the spacecraft are folded into `dim_spacecraft`; the agency and its "
    "country are repeated in `dim_ground_station`. The redundancy is intentional and small (16 spacecraft, 6 stations); it saves four joins in every query. "
    "There is no exception to justify.")

# ------------------------------------------------------------------ 5.4
H2("5.4 Data Warehouse Implementation", pb=True)
PAR("The warehouse lives in its own schema `dw`, separate from the operational schema `public`; staging (`stg`) and ETL control (`etl`) have their own schemas. "
    "The DDL is in `p4_01_dw_schema.sql`. Like the Phase III scripts it is idempotent (it drops its three schemas with `CASCADE` and recreates them in one "
    "transaction), uses snake_case names, explicit constraint names (`pk_`, `fk_`, `uq_`, `ck_`) and the `idx_` prefix for indexes. {F:ddl_ft} shows the DDL of the "
    "fact table `fact_telemetry` as PostgreSQL reports it: primary key, foreign keys to the four dimensions, NOT NULL and CHECK constraints.")
CODE(snippet("p4_01_dw_schema.sql", "CREATE TABLE dw.fact_telemetry (", "    CONSTRAINT fk_ft_orbit      FOREIGN KEY (orbit_key)      REFERENCES dw.dim_orbit (orbit_key)\n);"))
FIGURE("ddl_ft", FIG_T("t02a_fact_telemetry_ddl"), "psql \\d dw.fact_telemetry: columns, primary key, foreign keys, indexes", 6.4, 5.2)
FIGURE("ddl_dim", FIG_T("t02b_dim_spacecraft_ddl"), "psql \\d dw.dim_spacecraft: surrogate key, SCD Type 2 columns and constraints", 6.6, 5.6)
PAR("**Constraints.** Every dimension has an integer surrogate primary key and a unique constraint on its operational key (for the SCD 2 dimension on "
    "(`spacecraft_id`, `effective_from`)). Every fact foreign key is declared, so the database rejects a fact without its dimension row. CHECK constraints keep "
    "`reading_count = 1`, battery between 0 and 100, positive durations and non-negative data volumes, the day type in ('Weekday','Weekend'), and "
    "`effective_to > effective_from`.")
PAR("**Indexes.** Every foreign key column of the fact tables is indexed ({F:idx}); the leading column of each fact primary key already serves `spacecraft_key`. "
    "The dimension columns used most in filters and groupings are indexed as well: (`year_num`, `month_num`), `year_quarter` and `solar_activity_level` on `dim_date`; "
    "the current version of each spacecraft (partial index on `spacecraft_id WHERE is_current`); (`spacecraft_type`, `status`), (`agency_country`, `agency_name`) on the spacecraft and station dimensions; and `orbit_type`. "
    "A partial index on `fact_telemetry (date_key, spacecraft_key) WHERE low_battery_flag = 1` supports the frequent low-battery questions.")
FIGURE("idx", FIG_T("t03_indexes"), "Indexes of the warehouse schema (primary keys and unique constraints not shown)", 4.2, 4.6)
PAR("**Idempotency.** {F:idemp} shows the DDL script run twice in a row: the second run drops and recreates everything without error. The sizes of the loaded "
    "warehouse are shown in {F:rowcounts}.")
FIGURE("idemp", FIG_T("t04_idempotent"), "The DDL script is idempotent: running it twice gives the same result", 6.0, 2.2)
FIGURE("rowcounts", SHOT + "/pgadmin_05_rowcounts_crop.jpg", "pgAdmin 4: number of rows in the facts, calendar and spacecraft dimension (after the refresh demonstration)", 6.4, 4.2)

# ------------------------------------------------------------------ 5.5
H2("5.5 ETL Infrastructure", pb=True)
PAR("The ETL is **repeatable SQL code**: 18 stored procedures and functions in schema `etl` (`p4_02_etl_procedures.sql`, listed in {F:routines}). "
    "There is no ETL tool, no import wizard and no external script, and nothing is typed into the warehouse by hand. The entry points are "
    "`etl.initial_load()` (empties and fills the warehouse), `etl.refresh_load()` (loads only new or changed data) and `etl.refresh_marts()`.")
FIGURE("routines", FIG_T("t12_routines"), "Procedures and functions of the ETL schema", 3.8, 4.0)
H3("5.5.1 Source-to-target mapping (requirement a)")
PAR("{T:map} lists every column of the data warehouse with its source and the transformation rule. Columns generated by the ETL (surrogate keys, "
    "SCD housekeeping, constants) are marked as such.")
MAP = []
def m(t, c, s, r): MAP.append([t, c, s, r])
G = "ETL-generated"
for c, r in [("date_key", "identity surrogate key"), ("full_date", "one row per day from 2013-01-01 to 2027-12-31 (WHILE loop)")]: m("dim_date", c, G, r)
for c, r in [("day_of_week_num", "EXTRACT(ISODOW FROM full_date)"), ("day_name", "name looked up by ISO day number"), ("day_type", "CASE: ISO day 6,7 = Weekend, else Weekday"),
             ("day_of_month / day_of_year / week_of_year", "EXTRACT(DAY / DOY / WEEK)"), ("month_num, month_name", "EXTRACT(MONTH); name looked up"),
             ("year_month", "TO_CHAR(full_date, 'YYYY-MM')"), ("quarter_num, quarter_label, year_quarter", "EXTRACT(QUARTER); 'Q'+n; 'YYYY-Qn'"),
             ("year_num", "EXTRACT(YEAR)"), ("is_month_end", "day after full_date is day 1 of a month")]: m("dim_date", c, G + " (derived)", r)
m("dim_date", "sunspot_number", "External file: SN_d_tot_V2.0.csv, field sunspot number (stg.ext_sunspot_raw.sn_txt)", "cast to integer; -1 becomes NULL; joined on the date")
m("dim_date", "solar_activity_level", "Derived from sunspot_number", "< 20 Quiet, < 80 Moderate, < 150 Active, else Very active; NULL = 'No data'")
m("dim_time_of_day", "time_key", G, "identity surrogate key")
m("dim_time_of_day", "time_of_day, hour_24, minute_num, hour_label", G + " (derived)", "generate_series(0,1439) minutes; EXTRACT; TO_CHAR 'HH24:MI'")
m("dim_time_of_day", "day_part", G + " (derived)", "hour < 6 Night, < 12 Morning, < 18 Afternoon, else Evening")
m("dim_time_of_day", "is_business_hours", G + " (derived)", "hour between 8 and 16")
m("dim_orbit", "orbit_key", G, "identity surrogate key; member 0 = unknown (no Earth orbit)")
for c, s in [("orbit_id", "orbit.orbit_id"), ("orbit_type", "orbit.orbit_type"), ("perigee_km", "orbit.perigee"), ("apogee_km", "orbit.apogee"),
             ("inclination_deg", "orbit.inclination"), ("eccentricity", "orbit.eccentricity")]: m("dim_orbit", c, s, "copied; Type 1 overwrite")
m("dim_orbit", "altitude_band", "Derived from orbit.apogee", "< 2,000 km Low; < 35,000 km Medium; else High")
m("dim_orbit", "orbit_shape", "Derived from orbit.eccentricity", "< 0.01 Circular, else Elliptical; NULL = Unknown")
m("dim_spacecraft", "spacecraft_key, effective_from, effective_to, is_current", G + " (SCD 2)", "identity key; version validity; first version valid from 1900-01-01")
for c, s, r in [("spacecraft_id", "spacecraft.spacecraft_id", "operational key kept as regular column"), ("spacecraft_name", "spacecraft.name", "copied (Type 1)"),
                ("manufacturer", "spacecraft.manufacturer", "copied (Type 1)"), ("launch_mass_kg", "spacecraft.launch_mass", "copied (Type 1)"),
                ("spacecraft_type", "satellite / probe / crew_capsule membership", "CASE on the subtype table that contains the spacecraft"),
                ("purpose_or_target", "satellite.purpose, probe.target_body", "COALESCE; 'Crewed spaceflight' for capsules"),
                ("status", "spacecraft.status", "standardized spelling; SCD Type 2"), ("decommission_date", "spacecraft.decommission_date", "copied; SCD Type 2"),
                ("agency_name", "agency.name", "joined; standardized spelling (Type 1)"), ("agency_country", "agency.country", "joined; standardized spelling (Type 1)"),
                ("launch_date, launch_year", "launch.launch_datetime", "UTC date; EXTRACT(YEAR)"), ("launch_outcome", "launch.outcome", "joined (Type 0)"),
                ("rocket_model, rocket_reusable", "rocket.model_name, rocket.reusable", "joined through launch (Type 0)"),
                ("launch_site_name, launch_site_country", "launch_site.name, launch_site.country", "joined through launch (Type 0)")]:
    m("dim_spacecraft", c, s, r)
m("dim_ground_station", "station_key", G, "identity surrogate key")
for c, s, r in [("station_id", "ground_station.station_id", "operational key"), ("station_name", "ground_station.name", "copied"),
                ("latitude, longitude", "ground_station.latitude, longitude", "copied"), ("elevation_m", "ground_station.elevation", "copied"),
                ("antenna_count", "ground_station.antenna_count", "copied"), ("agency_name, agency_country", "agency.name, agency.country", "joined; standardized spelling"),
                ("hemisphere_ns, hemisphere_ew", "Derived from latitude / longitude", "sign of the coordinate: North/South, East/West"),
                ("latitude_band", "Derived from latitude", "|lat| < 23.5 Tropical; < 66.5 Temperate; else Polar")]:
    m("dim_ground_station", c, s, r)
for c, s, r in [("spacecraft_key", "dim_spacecraft (lookup)", "version valid at reading_time (SCD 2 lookup on spacecraft_id and effective range)"),
                ("date_key", "dim_date (lookup)", "UTC date of reading_time"), ("time_key", "dim_time_of_day (lookup)", "UTC minute of reading_time"),
                ("orbit_key", "dim_orbit (lookup)", "orbit of the spacecraft; 0 when it has none"),
                ("reading_ref", G + " (degenerate dimension)", "'T' + spacecraft_id + '-' + UTC timestamp YYYYMMDDHH24MISS"),
                ("battery_level_pct", "telemetry_reading.battery_level", "copied; rows outside 0-100 are rejected"),
                ("temperature_c", "telemetry_reading.temperature", "copied; missing values imputed with the spacecraft average"),
                ("signal_strength_dbm", "telemetry_reading.signal_strength", "copied; rows with NULL or positive value are rejected"),
                ("reading_count", G, "constant 1 (counting measure)"), ("low_battery_flag", G + " (derived)", "1 when battery_level < 20, else 0")]:
    m("fact_telemetry", c, s, r)
for c, s, r in [("spacecraft_key", "dim_spacecraft (lookup)", "version valid at start_time (SCD 2 lookup)"), ("station_key", "dim_ground_station (lookup)", "by station_id"),
                ("date_key, time_key", "dim_date, dim_time_of_day (lookup)", "UTC date and minute of start_time"), ("orbit_key", "dim_orbit (lookup)", "orbit of the spacecraft; 0 when none"),
                ("pass_ref", G + " (degenerate dimension)", "'P' + spacecraft_id + '-' + station_id + '-' + UTC start timestamp"),
                ("duration_minutes", "contact_pass.start_time, end_time", "(end_time - start_time) in minutes"),
                ("data_downlinked_mb", "contact_pass.data_downlinked", "copied; negative values are rejected"),
                ("downlink_rate_mb_per_min", G + " (derived)", "data_downlinked / duration_minutes"), ("pass_count", G, "constant 1")]:
    m("fact_contact_pass", c, s, r)
TABLE("map", "Source-to-target mapping of every data warehouse column", ["DW table", "DW column", "Source (table.column / file field)", "Transformation rule"],
      MAP, [1.1, 1.65, 2.0, 2.5], 8)

H3("5.5.2 Extraction and staging (requirement b)")
PAR("`etl.extract_sources` copies the analytically useful data from the operational database into the staging schema `stg` with plain `INSERT ... SELECT` statements: "
    "the spacecraft with its subtype, launch, rocket, site and agency, the orbits, the ground stations with their agency, the telemetry readings and the contact passes. "
    "Staging tables have no keys or constraints, so that dirty data can land. The external file is imported **with a SQL statement**: "
    "`COPY stg.ext_sunspot_raw FROM ... WITH (FORMAT csv, DELIMITER ';')` (psql's `\\copy`, the client-side form of COPY, is used so that the file does not need to be readable "
    "by the server process; the server-side line is given in the script header). The file is loaded as-is, every field as text; the cleanup (trimming, casting, `-1` to NULL) "
    "happens later in SQL ({F:ext}).")
FIGURE("ext", FIG_T("t05_external_load"), "Import of the external file into staging with COPY", 5.6, 3.2)

H3("5.5.3 Transformations (requirement c)")
PAR("The ETL applies the transformations of {T:trans}. They include surrogate-key assignment, derived attributes, an active transformation (the calendar "
    "generated with a loop) and passive ones (Chapter 9), and the data cleansing of 5.5.4.")
TABLE("trans", "Transformations of the ETL", ["#", "Transformation", "Kind", "Where"],
      [["T1", "Surrogate key assignment: identity keys for dimensions; fact keys looked up by operational key (and by event time for the SCD 2 spacecraft)", "passive (adds columns)", "load_dim_*, load_fact_*"],
       ["T2", "Calendar generation: one row per day produced by a WHILE loop in a stored procedure", "**active** (creates rows)", "etl.load_calendar"],
       ["T3", "Derived attributes: day_type (weekday vs weekend), day_part, altitude_band, orbit_shape, hemisphere, latitude_band, low_battery_flag, downlink rate, spacecraft_type", "passive", "load_*"],
       ["T4", "Standardization of spelling through the lookup table stg.map_standard_value", "passive", "etl.cleanse_staging"],
       ["T5", "Removal of duplicate rows (one row kept per natural key)", "**active** (removes rows)", "etl.cleanse_staging"],
       ["T6", "Rejection of out-of-range rows to stg.dq_reject; imputation of missing temperatures", "**active** (rejection) / passive (imputation)", "etl.cleanse_staging"],
       ["T7", "SCD Type 2 detection: compare staged and current rows, close the old version and open a new one", "**active** (adds a row)", "etl.load_dim_spacecraft"],
       ["T8", "Enrichment with the external file: join on the date, cast, -1 to NULL, derive the solar activity level", "passive (join, cast)", "etl.enrich_calendar_external"],
       ["T9", "Joins that flatten the snowflaked operational schema (launch, rocket, site, agency, subtype) into the spacecraft dimension", "**active** (join)", "etl.extract_sources"],
       ["T10", "Aggregation of detailed telemetry to spacecraft x day for the operations mart", "**active** (aggregation)", "etl.refresh_marts"]],
      [0.4, 4.2, 1.45, 1.2], 9)
CODE(snippet("p4_02_etl_procedures.sql", "    WHILE v_day <= p_end LOOP", "    END LOOP;"))
PAR("The excerpt above is the core of the calendar procedure; the complete procedure, the SCD Type 2 procedure and the cleansing procedure are in `p4_02_etl_procedures.sql`.")
CODE(snippet("p4_02_etl_procedures.sql", "    -- TYPE 2: close the current version and open a new one", "    GET DIAGNOSTICS v_exp = ROW_COUNT;"))
PAR("{F:cal_pg} shows transformation T8 at work: the calendar rows carry the sunspot number of the external file and the solar activity level derived from it, next to the generated calendar attributes (weekday, day type, quarter).")
FIGURE("cal_pg", SHOT + "/pgadmin_04_calendar_external_crop.jpg", "pgAdmin 4: dim_date rows with the attributes from the external file (sunspot_number, solar_activity_level)", 6.2, 4.4)

H3("5.5.4 Data cleansing (requirement c)")
PAR("The handout asks for at least three realistic data-quality problems introduced into the staged data, and a demonstration of how the ETL detects and corrects each. "
    "The procedure `etl.inject_dq_problems` damages only the **staged copy** (never the operational tables) with five kinds of problems; `etl.cleanse_staging` then "
    "detects every problem, corrects or rejects the rows and logs the counts in `etl.dq_issue_log`. {T:dq} summarizes the problems and the rules; {F:dq1} and {F:dq2} "
    "show the staged data before and after the cleansing (`p4_06b_dq_walkthrough.sql`).")
TABLE("dq", "Data-quality problems introduced, detection and correction", ["Problem", "Example in the staged data", "Detection", "Correction"],
      [["Inconsistent spelling", "' nasa ', 'N.A.S.A.', 'USA', 'ACTIVE', 'active '", "key = lower case without punctuation differs from the standard value", "replace by the standard value of the lookup table (7 values)"],
       ["Duplicate rows", "40 telemetry readings and 10 contact passes delivered twice", "ROW_NUMBER() over the natural key > 1", "delete the extra copies"],
       ["Missing values", "33 telemetry rows with NULL temperature", "temperature IS NULL", "impute the average temperature of the same spacecraft"],
       ["Out-of-range values", "20 battery levels of 140 % or -5 %", "battery not between 0 and 100", "reject the row into stg.dq_reject (cannot be corrected)"],
       ["Invalid values", "8 contact passes with negative data volume", "data_downlinked < 0 or end_time <= start_time", "reject the row into stg.dq_reject"]],
      [1.2, 2.1, 2.0, 1.95], 9)
FIGURE("dq1", FIG_T("t07a_dq_before"), "Data-quality walkthrough: the problems in the staged data before cleansing", 5.0, 8.4)
FIGURE("dq2", FIG_T("t07b_dq_after"), "After cleansing: corrected values, no remaining problem, rejected rows and the data-quality log", 6.4, 6.0)

H3("5.5.5 Initial and refresh loads (requirement d)")
PAR("`etl.initial_load()` empties the warehouse and fills it from the empty state (calendar, time of day, extraction, cleansing, enrichment, dimensions, facts). "
    "`etl.refresh_load()` loads only **new or changed** data: telemetry and passes newer than the high-water mark stored in `etl.watermark` (one per fact table), "
    "all dimension sources (they are small) compared to the current dimension rows. A changed Type 1 attribute is overwritten, a changed Type 2 attribute opens a new version. "
    "Facts are inserted with `ON CONFLICT DO NOTHING`, so re-running a refresh never inserts the same fact twice, and history of the Type 2 dimension is never overwritten.")
PAR("**Demonstration** (`p4_07_demo_refresh.sql`). The script adds new transactions to the operational database (two days of readings before the change and one day after, "
    "hourly for each spacecraft, plus 66 contact passes) and changes an SCD attribute: spacecraft 5 (Starlink-1007) becomes Decommissioned and spacecraft 6 (IRNSS-1I) goes from Standby to Active. "
    "{F:d_before} shows the state before the refresh, {F:d_after} the state after: two new versions in the dimension, 792 new telemetry facts and 66 new passes, "
    "while the marts still show the old state until they are refreshed ({F:d_marts}). {F:scd_pg} shows the dimension rows in pgAdmin.")
FIGURE("d_before", FIG_T("t08a_before"), "Before the refresh: one version per spacecraft, row counts and latest loaded day", 6.0, 4.3)
FIGURE("d_after", FIG_T("t08b_after_refresh"), "After the refresh: new versions (SCD 2), facts keep the version valid when they happened, ETL log of the refresh", 6.6, 6.2)
FIGURE("scd_pg", SHOT + "/pgadmin_03_scd2_crop.jpg", "pgAdmin 4: dim_spacecraft after the refresh; the old versions are closed (is_current = false), the new ones are open", 6.6, 4.4)
PAR("**Refresh cycle in production.** We would run the refresh **nightly at 02:00 UTC**, followed directly by the mart refresh. Telemetry is analysed day by day "
    "(the operations questions are daily or monthly, never real-time), the ground passes of a day are complete after midnight UTC, and a nightly run keeps the load "
    "away from the operational peak. The incremental design would allow a more frequent cycle (for example hourly) without changing the code. A change of "
    "a Type 2 attribute detected during the run is effective from 00:00 UTC of that day: facts of that day and later see the new version.")

H3("5.5.6 Logging and reconciliation (requirement e)")
PAR("Every step of every run writes one row to `etl.run_log` (run id, run type, step, start and end time, rows inserted, updated and rejected, status, message), as seen in "
    "{F:initlog}. The view `etl.v_reconciliation` compares the operational sources with the warehouse: row counts and measure totals of both facts, and the member counts of the dimensions. "
    "A check matches when `source = warehouse + rows rejected by the ETL`; the rejected rows are subtracted explicitly, so that a difference can only come from an ETL error. "
    "{F:recon} shows the reconciliation in pgAdmin after the refresh: all seven checks match.")
FIGURE("initlog", FIG_T("t06_initial_load"), "ETL log of the initial load with the injected problems, the data-quality log and the reconciliation", 6.8, 7.2)
FIGURE("recon", SHOT + "/pgadmin_02_reconciliation_crop.jpg", "pgAdmin 4: reconciliation of the sources with the warehouse (all checks MATCH)", 6.4, 4.2)

# ------------------------------------------------------------------ 5.6
H2("5.6 Dependent Data Marts", pb=True)
H3("5.6.1 Design (requirement a)")
PAR("Each data mart is a star schema designed for one user group of 5.2.2 and answers the analytical questions tagged with that group. Both reuse the conformed "
    "dimensions of the warehouse with the same surrogate keys, with fewer columns. {T:marts} compares them; {F:mart1} and {F:mart2} show the stars.")
TABLE("marts", "The two dependent data marts", ["", "Data mart A: dm_ops", "Data mart B: dm_comms"],
      [["User group", "Spacecraft Operations managers", "Ground Network Operations managers"],
       ["Questions served", "AQ-01 to AQ-06 (and AQ-11, AQ-12 through dw)", "AQ-07 to AQ-10, AQ-13 (and AQ-11, AQ-12 through dw)"],
       ["Fact table", "fact_daily_telemetry (**aggregated**)", "fact_contact_pass (detailed subset of the warehouse fact)"],
       ["Grain", "one row per spacecraft per day (UTC)", "one row per contact pass"],
       ["Measures", "reading_count, avg/min battery, avg/min/max temperature, avg signal, low_battery_readings", "duration_minutes, data_downlinked_mb, downlink_rate_mb_per_min, pass_count"],
       ["Dimensions (conformed, fewer columns)", "dim_date (12 columns), dim_spacecraft (12), dim_orbit (5)", "dim_date (10), dim_time_of_day (5), dim_spacecraft (8), dim_ground_station (11)"],
       ["Rows", "1,111 daily facts (from 133,828 readings)", "3,206 passes"]],
      [1.5, 2.9, 2.85], 10)
FIGURE("mart1", FIG + "/fig_mart_ops.png", "Data mart A (dm_ops): daily telemetry per spacecraft (aggregated fact)", 6.2, 5.2)
FIGURE("mart2", FIG + "/fig_mart_comms.png", "Data mart B (dm_comms): contact passes (detailed fact)", 6.2, 5.4)
PAR("`dm_ops` contains an **aggregated fact table** at a coarser grain than the warehouse: ~one row per spacecraft per day~, rolled up from the minute-level readings of "
    "`fact_telemetry` (a 120:1 reduction). Operations managers analyse trends by day, month and quarter, never by minute, so the aggregate is faster and "
    "smaller; the detailed readings remain available in the warehouse.")
H3("5.6.2 Implementation and refresh (requirement b)")
PAR("Each mart lives in its own schema and is populated **only from the dw schema** by `etl.refresh_marts()` (`INSERT ... SELECT` from dw; the procedure never reads "
    "`public` or `stg`). The marts are small, so each refresh truncates and rebuilds them. {F:d_marts} shows the proof: after the warehouse refresh the marts "
    "still held the old state (latest day 2026-11-06 and 2026-11-07); after `CALL etl.refresh_marts()` they contain the new day (2026-12-01), with 1,111 daily facts and 3,206 passes, matching the warehouse.")
FIGURE("d_marts", FIG_T("t08c_after_marts"), "After the mart refresh: the marts contain the new data and the reconciliation still matches", 6.2, 4.2)
H3("5.6.3 Access control (requirement c)")
PAR("Following Chapter 11, one role per user group is created, with read-only access to its own mart only: `role_ops_analyst` (login `ops_user`) receives `USAGE` on schema `dm_ops` and "
    "`SELECT` on its tables; `role_comms_analyst` (login `comms_user`) the same for `dm_comms`. Neither role has any privilege on `public`, `stg`, `etl`, `dw` or the other mart, "
    "and neither can write. {F:acl} shows one statement that succeeds and the statements that are denied; {F:acl_pg1} and {F:acl_pg2} show the same in pgAdmin. "
    "The Metabase dashboard of 5.8 connects with `ops_user`.")
CODE(snippet("p4_03_marts_and_roles.sql", "GRANT USAGE ON SCHEMA dm_ops   TO role_ops_analyst;", "GRANT SELECT ON ALL TABLES IN SCHEMA dm_comms TO role_comms_analyst;"))
FIGURE("acl", FIG_T("t10_access_control"), "Access control: allowed and denied statements for the two roles", 6.0, 6.8)
FIGURE("acl_pg1", SHOT + "/pgadmin_07_access_allowed_crop.jpg", "pgAdmin 4: role_ops_analyst reads its own mart (succeeds)", 6.0, 3.9)
FIGURE("acl_pg2", SHOT + "/pgadmin_06_access_denied_crop.jpg", "pgAdmin 4: role_ops_analyst reads the other mart (permission denied for schema dm_comms)", 6.0, 3.9)

# ------------------------------------------------------------------ 5.7
H2("5.7 OLAP Queries and Analysis", pb=True)
PAR("The 13 analytical questions of {T:aq} are answered with SQL on the data marts or on the warehouse (`p4_08_olap_queries.sql`). {T:tech} shows that the queries "
    "demonstrate every OLAP operation required: slice and dice, pivot, drill down and drill up, drill across, and at least four queries on each mart. "
    "`ROLLUP`, `CUBE` and window functions (`RANK() OVER`) are used where they make the question easier. All results are produced by the scripts on the data of the "
    "last run (the figures show the actual output of psql). The synthetic data has only a short history (August to early December 2026), "
    "so November and December are partial months; the interpretations take this into account.")
TABLE("tech", "OLAP operations and the queries that demonstrate them", ["Operation", "Queries", "Mart / schema"],
      [["Slice and dice", "AQ-01, AQ-04 (CUBE), AQ-06, AQ-08, AQ-13", "dm_ops, dm_comms"],
       ["Pivot (cross-tab)", "AQ-03 (CASE per month), AQ-09 (CASE per day part)", "dm_ops, dm_comms"],
       ["Drill up (roll-up)", "AQ-05a (ROLLUP year, quarter, month), AQ-07 (ROLLUP country, agency, station)", "dm_ops, dm_comms"],
       ["Drill down", "AQ-05b (month to day), AQ-02 and AQ-10 (month to spacecraft / station)", "dm_ops, dm_comms"],
       ["Drill across", "AQ-11, AQ-12 (both fact tables through conformed dimensions)", "dw"],
       ["At least 4 queries per mart", "dm_ops: AQ-01 to AQ-06; dm_comms: AQ-07 to AQ-10, AQ-13", "marts"]],
      [1.6, 4.2, 1.45], 10)
INTERP = {
 "AQ-01": "The two United States fleets stand out: satellites (68.3 % in Q3, 70.2 % in Q4) run the lowest average battery level of all groups and, with the US probes, account for the most low-battery readings (160 and 128). The Japanese satellite is the only group that got slightly worse from Q3 to Q4 (70.7 % to 69.9 %). Operations should look first at the US satellites for a power-budget review.",
 "AQ-02": "Low-battery readings are not spread evenly: in most months one or two spacecraft concentrate them (Europa Clipper with 37 readings in September, more than twice any other; Psyche and Starlink-1007 with 31 each in November). `RANK()` gives equal ranks to ties, which is why rank 1 and rank 3 appear twice in August. These spacecraft are the candidates for power-anomaly investigation. November covers only nine days.",
 "AQ-03": "Landsat 8 shows the steepest decline between August and October (69.2 % to 63.1 %), followed by Himawari-9 (72.5 % to 66.2 %); JUICE and Europa Clipper stay flat at about 73 %. The November column rebounds for most spacecraft, but it covers only nine days and includes the Phase III seed days, so it should not be read as a recovery.",
 "AQ-04": "For Earth-orbiting spacecraft the effect is clear and monotonic: the average signal drops from about -84.9 dBm on Quiet days to -87.7 dBm on Moderate days and -93.0 dBm on Active days, a loss of 8 dB; the orbit type itself (GEO, LEO, SSO) makes no difference. Deep-space probes are about 10 dB weaker overall (-99.7 dBm) and their ordering is less clean (Active -98.8, Moderate -100.7, Quiet -97.9) because the three Phase III seed days, generated with a uniform random rule, are mixed in the Active class. The `CUBE` adds the all-orbit and all-level totals. Solar activity is a useful margin factor for operations, and it is only visible thanks to the external data.",
 "AQ-05a": "The fleet recorded 463 low-battery readings: 257 in Q3 (August 141, September 116) and 206 in Q4 (October 129, November 77 for nine days). The `ROLLUP` produces the month, quarter, year and grand-total rows in one statement; the December row is the single demonstration day.",
 "AQ-05b": "Drilling from October down to days shows that the worst days are 24 and 31 October (both Saturdays) and Monday 26 October with 18 readings each; the problem is a handful of anomaly days, not a gradual trend.",
 "AQ-06": "Thanks to the Type 2 dimension, the telemetry of Starlink-1007 is split between the version in which it was Active (100 spacecraft-days at 67.5 % average battery) and the version after its decommissioning (one day so far, 72.1 %). Without Type 2 history all days would be attributed to the current status, and the comparison would be impossible.",
 "AQ-07": "Each station carries between 493 and 576 GB. Usuda (JAXA) and Cebreros (ESA) handle the most data (575.5 and 551.1 GB). NASA operates two of the six stations and therefore accounts for 1,038 GB, 32 % of the 3,212 GB total. The `ROLLUP` gives station, agency, country and grand-total rows in one pass.",
 "AQ-08": "Business hours make no practical difference: the average pass lasts 13.0 to 13.2 minutes and downlinks 89.8 to 91.6 MB per minute in all four combinations. Weekdays have 2.4 times more passes than weekends only because there are 2.5 times more weekdays. The network can schedule passes at any time of day without losing efficiency.",
 "AQ-09": "At five of the six stations the night is the busiest period (up to 164 passes at Canberra and Usuda); Usuda has a second peak in the evening (156) and Goldstone is the most balanced, with a slight afternoon peak (129). The totals per station are close (500 to 575), so no station is saturated.",
 "AQ-10": "Usuda Deep Space is the top station in September and October (174.7 and 195.7 GB), Cebreros in August. The November and December rows hold only 9 and 1 day of data and are therefore much smaller.",
 "AQ-11": "In October the four deep-space probes have a signal of -100.2 dBm against -87.2 to -87.3 dBm for the Earth-orbiting spacecraft, yet each of the 11 spacecraft had 92 or 93 passes and downlinked a similar volume (91 to 105 GB). Weaker signal therefore did not reduce downlinked data in this data set; GOES-18, with 23 low-battery readings, also has the lowest average downlink rate (87.8 MB/min). The question is answered only by combining both fact tables on the shared spacecraft and month.",
 "AQ-12": "United States spacecraft have far more low-battery readings per day (3.4 on weekdays, 2.9 on weekends) than the others (0.2 to 1.0) and also downlink the most data (about 20 GB per day against 3 to 6 GB), simply because the US operates seven of the eleven reporting spacecraft. For every country data volume per day is slightly higher on weekends, and low-battery readings are slightly lower.",
 "AQ-13": "Four stations in the northern temperate band carry 66.6 % of the data, the southern temperate station (Canberra) 17.0 % and the tropical station (Byalalu) 16.5 %. Per station the shares are almost equal (about 16.6 %, 17.0 % and 16.5 %), so the share follows the number of stations, not their latitude.",
}
FIGNAME = {"AQ-01": "aq_01", "AQ-02": "aq_02", "AQ-03": "aq_03", "AQ-04": "aq_04", "AQ-05a": "aq_05a", "AQ-05b": "aq_05b", "AQ-06": "aq_06", "AQ-07": "aq_07",
           "AQ-08": "aq_08", "AQ-09": "aq_09", "AQ-10": "aq_10", "AQ-11": "aq_11", "AQ-12": "aq_12", "AQ-13": "aq_13"}
QTEXT = {r[0]: r[1] for r in AQ}
QTEXT["AQ-05a"] = "How many low-battery readings occurred per year, quarter and month, with sub-totals?"
QTEXT["AQ-05b"] = "Drill down: what were the five worst days of October 2026?"
MARTOF = {"AQ-01": "dm_ops", "AQ-02": "dm_ops", "AQ-03": "dm_ops", "AQ-04": "dm_ops", "AQ-05a": "dm_ops", "AQ-05b": "dm_ops", "AQ-06": "dm_ops", "AQ-07": "dm_comms",
          "AQ-08": "dm_comms", "AQ-09": "dm_comms", "AQ-10": "dm_comms", "AQ-11": "dw", "AQ-12": "dw", "AQ-13": "dm_comms"}
for aid in ["AQ-01", "AQ-02", "AQ-03", "AQ-04", "AQ-05a", "AQ-05b", "AQ-06", "AQ-07", "AQ-08", "AQ-09", "AQ-10", "AQ-11", "AQ-12", "AQ-13"]:
    H3(f"{aid}  ({MARTOF[aid]})")
    PAR("**Question.** " + QTEXT[aid])
    PAR("**SQL.**")
    CODE(sql_aq(aid))
    FIGURE("res_" + aid.replace("-", "_"), FIG_T(FIGNAME[aid]), f"Result of {aid}", 6.4, 5.0)
    PAR("**Interpretation.** " + INTERP[aid])

H3("5.7.1 OLTP versus OLAP comparison")
PAR("To compare both worlds we answered one question on the operational database and on the warehouse: ~for each agency country and spacecraft type, what is the average "
    "battery level and the number of low-battery readings in October 2026?~ (`p4_09_oltp_vs_olap.sql`). Query A runs on the Phase III tables, query B on the star schema.")
CODE(open(P4 + "/sql/p4_09_oltp_vs_olap.sql").read().split("EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, SUMMARY ON)\n")[1].split("\n\n")[0].replace(";", ";"))
CODE(open(P4 + "/sql/p4_09_oltp_vs_olap.sql").read().split("EXPLAIN (ANALYZE, BUFFERS, COSTS OFF, SUMMARY ON)\n")[2].split("\n\n")[0])
FIGURE("oltp_plan", FIG_T("t11a_oltp_plan"), "Execution plan of query A (OLTP)", 6.4, 3.2)
FIGURE("olap_plan", FIG_T("t11b_olap_plan"), "Execution plan of query B (OLAP)", 5.2, 2.6)
FIGURE("same", FIG_T("t11c_result_check"), "Both queries return the same figures; differences are the rows rejected by the ETL", 5.4, 3.6)
TABLE("cmp", "Comparison of the OLTP and OLAP query", ["Aspect", "Query A: operational database", "Query B: data warehouse"],
      [["Tables joined", "6 (telemetry_reading, spacecraft, agency, satellite, probe, crew_capsule): 5 joins, 3 of them outer joins to find the subtype", "3 (fact_telemetry, dim_spacecraft, dim_date): 2 joins"],
       ["Readability", "Needs a CASE over three optional joins, EXTRACT on a time-zone converted timestamp (twice) and a filter on the year and the month", "Plain equality filter `year_month = '2026-10'`; type and country are columns of the dimension"],
       ["Plan", "Parallel sequential scan of 133,000 telemetry rows, hash joins with five tables, sort of 32,700 rows, group aggregate (the EXTRACT predicates cannot use an index)", "Sequential scan of the fact table joined by hash to a 31-row filtered date dimension and the spacecraft dimension, hash aggregate"],
       ["Execution time", "35.0 ms", "33.7 ms"]],
      [1.2, 3.1, 2.95], 10)
PAR("At this data volume the execution times are almost equal (35.0 ms against 33.7 ms): PostgreSQL scans the whole fact table in both cases and the data fits in memory. "
    "The warehouse wins in simplicity: two joins instead of five, no CASE to rediscover the spacecraft type, and a calendar attribute instead of date arithmetic. The advantage would grow "
    "with the volume, because the operational schema cannot index the `EXTRACT` predicates, whereas the warehouse filters the small dimension first. The results are identical except for "
    "the rows rejected by the ETL (for example 16 against 17 low-battery readings for Japanese probes), which the reconciliation of 5.5.6 accounts for.")

# ------------------------------------------------------------------ 5.8
H2("5.8 Dashboard", pb=True)
PAR("The executive dashboard **Spacecraft Operations - Executive Dashboard** was built with **Metabase** (open source, version 0.65, run locally with Java) on the data mart `dm_ops`. "
    "It connects with the read-only login `ops_user` (5.6.3) and therefore cannot read anything outside its mart. The dashboard file is exported as `dashboard/metabase_dashboard_export.json` "
    "and the Metabase application can be started with `java -jar metabase.jar`; the connection and the cards are created by the script `tools/metabase_build.py`.")
TABLE("visuals", "Visuals of the dashboard and the analytical questions they answer", ["Visual", "Type", "Question"],
      [["Telemetry readings analysed / Low-battery readings / Average battery level", "3 number cards", "Context for AQ-01, AQ-02"],
       ["Average battery level by spacecraft (%)", "bar chart", "AQ-03: which spacecraft have the lowest battery level"],
       ["Low-battery readings per month", "line chart with drill-down", "AQ-02, AQ-05: trend of low-battery readings; click a point to see the month by week, then by day"],
       ["Average signal strength by solar activity and orbit (dBm)", "grouped bar chart", "AQ-04: does solar activity (external data) degrade the signal?"],
       ["Low-battery readings by spacecraft type and agency country", "stacked bar chart", "AQ-01: where do the low-battery readings concentrate?"]],
      [3.0, 1.5, 2.75], 10)
PAR("**Slicers (interactive filters).** Three filters sit at the top of the dashboard and apply to every visual: ~Date~ (any range or period), ~Spacecraft type~ and ~Agency country~. "
    "{F:mb_filter} shows the dashboard with the filter Spacecraft type = Probe: the numbers and all charts restrict to the four probes. "
    "**Drill-down.** The monthly line chart is built on a date hierarchy: {F:mb_menu} shows the menu that opens when a point is clicked, and {F:mb_week} the result of "
    "~See this month by week~ (September 2026, five weeks); the same menu offers the day level.")
FIGURE("mb_dash", SHOT + "/metabase_01_dashboard.jpg", "Executive dashboard of the operations mart (Metabase)", 6.6, 5.4)
FIGURE("mb_filter", SHOT + "/metabase_02_filter_probe.jpg", "Slicer: the dashboard filtered on Spacecraft type = Probe", 6.6, 5.4)
FIGURE("mb_menu", SHOT + "/metabase_03_drill_menu.jpg", "Drill-down: clicking a point of the monthly line opens the drill menu", 6.0, 4.6)
FIGURE("mb_week", SHOT + "/metabase_04_drill_week.jpg", "Drill-down result: September 2026 by week", 6.0, 4.6)
H3("User guide")
BUL(["**Open** the dashboard in a browser (http://localhost:3000, Dashboards, Spacecraft Operations - Executive Dashboard).",
     "**Read the cards.** The three numbers on top summarize the data in scope; each chart has a title, labelled axes and units (%, dBm, readings).",
     "**Filter.** Click Date, Spacecraft type or Agency country at the top, choose a value and press Apply; click the cross on the filter to remove it.",
     "**Drill down.** Click a point of the monthly line chart and choose ~See this month by week~; use the By selector at the bottom to switch to days. Click the back arrow to return.",
     "**Inspect a value.** Hover over a bar to read the exact value; click a bar and choose ~See these records~ to look at the underlying mart rows."])

# ------------------------------------------------------------------ 5.9
H2("5.9 Conclusion", pb=True)
PAR("**What was achieved.** Chapter 1 set the objective of a consistent, redundancy-free record of space operations that answers operational questions. Phase IV adds the analytical "
    "counterpart: a dimensionally modeled data warehouse (two facts, five dimensions, four of them conformed, one Type 2 dimension, an external attribute set), "
    "an ETL entirely in SQL that loads the warehouse initially and incrementally, cleanses data with logged detection and correction, and reconciles with the sources, two dependent data "
    "marts (one aggregated) with read-only roles, 13 analytical questions answered with slice and dice, pivot, drill down/up and drill across, an OLTP versus OLAP comparison, and a "
    "dashboard with four visuals, three slicers and a drill-down. The whole system rebuilds from an empty database by following `README.txt`.")
PAR("**Findings.** The data answered questions that the operational database cannot answer cheaply: which spacecraft run into power problems and when, that solar activity costs "
    "Earth-orbiting spacecraft about 8 dB of signal, that the ground network is evenly loaded, and how a spacecraft behaved before and after a change of status.")
PAR("**Limitations.** (1) The history was generated by SQL from the Phase III schema; it is synthetic, so conclusions about the real world cannot be drawn from it, and its short horizon "
    "leaves November and December as partial months. (2) The Phase III seed days follow a different, uniform random rule and slightly blur some effects (AQ-04). (3) The marts are rebuilt in full at each refresh; "
    "this is acceptable at 1,100 and 3,200 rows but would not scale. (4) Late-arriving events (older than the watermark) are not loaded by the refresh. "
    "(5) The Type 2 effective date has a granularity of one day. (6) Only two subjects of analysis are modeled; astronauts, missions, budgets and debris conjunctions are left out. "
    "(7) The dashboard covers only the operations mart; the diagrams were drawn with a script that follows ERDPlus conventions instead of the ERDPlus editor.")
PAR("**What we would do differently.** Load an incremental mart refresh (insert only the new days), partition the telemetry fact table by month, add a mission dimension with a bridge table "
    "(telemetry to mission is many-to-many) and a budget fact table, track the orbit of a spacecraft as a Type 2 attribute, schedule the ETL with a job scheduler, "
    "and start from real telemetry and a real calendar of space-weather events to obtain results that can support decisions.")

SECTION("References")
for r_ in ["PostgreSQL Global Development Group. PostgreSQL 18 Documentation: COPY, GROUPING SETS / ROLLUP / CUBE, window functions, PL/pgSQL, GRANT. https://www.postgresql.org/docs/18/ (accessed December 2026).",
           "SILSO World Data Center. International Sunspot Number Monthly Bulletin and online catalogue, Royal Observatory of Belgium, Brussels. Daily total sunspot number, file SN_d_tot_V2.0.csv. https://www.sidc.be/SILSO/ (accessed 1 December 2026). Licence CC BY-NC 4.0.",
           "Metabase documentation: dashboards, filters and drill-through. https://www.metabase.com/docs/ (accessed December 2026).",
           "pgAdmin 4 documentation. https://www.pgadmin.org/docs/ (accessed December 2026).",
           "EECE 433 Database Systems, American University of Beirut. Course material: Chapter 7 Data Warehousing Concepts, Chapter 8 Data Warehouse Modeling, Chapter 9 Data Warehouse Implementation and Use, Chapter 11 DBMS Functionalities and Database Administration.",
           "ERDPlus. Entity relationship diagram, relational schema and star schema tool. https://erdplus.com/ (star-schema conventions)."]:
    PAR(r_)
SECTION("Appendix A: Run order of the scripts")
PAR("The complete run order is given in `README.txt`, included in the ZIP file. All commands are run from the project folder with a superuser account; `$PSQL` stands for "
    "`psql -v ON_ERROR_STOP=1 -h localhost -U postgres -d space_mission_control`.")
TABLE("runorder", "Run order of all scripts, from an empty DBMS to populated data marts", ["Step", "Script", "Purpose"],
      [["1-2", "sql/phase3/phase3_schema.sql, phase3_seed.sql", "Phase III operational database and sample data"],
       ["3", "sql/p4_01_dw_schema.sql", "Schemas stg, etl, dw; dimensions, facts, indexes"],
       ["4", "sql/p4_02_etl_procedures.sql", "ETL procedures, reconciliation view"],
       ["5", "sql/p4_03_marts_and_roles.sql", "Data marts, mart refresh procedure, roles and GRANTs"],
       ["6", "sql/p4_04_load_external.sql", "COPY of the external sunspot file into staging"],
       ["7", "sql/p4_05_extend_source.sql", "History for the operational tables"],
       ["8", "sql/p4_06_run_initial_load.sql", "Initial load and first mart refresh"],
       ["8b", "sql/p4_06b_dq_walkthrough.sql", "Data-quality walkthrough (before / after cleansing)"],
       ["9", "sql/p4_07_demo_refresh.sql", "Refresh load, SCD Type 2, mart refresh demonstration"],
       ["10", "sql/p4_08_olap_queries.sql", "OLAP queries AQ-01 to AQ-13"],
       ["11", "sql/p4_09_oltp_vs_olap.sql", "OLTP versus OLAP comparison"],
       ["12", "sql/p4_10_access_control_demo.sql", "Role-based access control demonstration"]],
      [0.6, 3.1, 3.55], 10)
SECTION("Appendix B: Tools and assistance")
PAR("The SQL scripts of this phase, the diagram scripts and the assembly of this report were developed with the help of an AI coding assistant (Claude Code, Anthropic), "
    "used inside the team's development environment, together with PostgreSQL 18, pgAdmin 4 (screenshots), Metabase (dashboard), psql (terminal output) and a headless browser to render "
    "diagrams and terminal output to images. The screenshots of the psql output are rendered from the real output of the scripts. The course policy on AI tools applies to this work.")


# =====================================================================================================
#                                           BUILD
# =====================================================================================================
numbering()

# ---- 1. remove the Phase III "Contributions" section (it moves to the front matter)
anchor = next(p for p in d.paragraphs if p.style.name == "Section Title" and p.text.strip() == "Contributions")
el = anchor._p
to_remove = []
nxt = el
while nxt is not None and nxt is not sectPr:
    to_remove.append(nxt)
    nxt = nxt.getnext()
for e in to_remove:
    body.remove(e)

# ---- 2. cover page updates
for p in d.paragraphs[:16]:
    if p.text.strip() == "Sunday November 8th, 2026":
        for r in p.runs:
            if "November" in r.text:
                r.text = r.text.replace("Sunday November 8th, 2026", "Sunday December 6th, 2026")
        if "December" not in p.text:
            for r in p.runs:
                r.text = ""
            p.runs[0].text = "Sunday December 6th, 2026"
course_p = next(p for p in d.paragraphs[:16] if p.text.strip() == "EECE 433: Database Systems")
phase_el = copy.deepcopy(course_p._p)
_strip_ids(phase_el)
for t in phase_el.iter(qn("w:t")):
    t.text = ""
first_t = next(phase_el.iter(qn("w:t")), None)
if first_t is not None:
    first_t.text = "Project Phase IV: Data Warehouse and Dependent Data Marts"
course_p._p.addnext(phase_el)

# ---- 3. front matter blocks (inserted before "List of Tables:")
front = []
def front_title(text, pb=True):
    front.append(make_par(T_SECTION, text, page_break=pb))
front_title("Contribution Statement", pb=False)
front.append(make_par(T_BODY, "Both members of the group worked on every phase and are able to explain every part of this submission. {Phase IV}"))
front[-1] = make_par(T_BODY, "Both members of the group take part in all phases and can explain every part of this submission. The table lists the tasks of Phase IV.")
front.append(make_table(["Member", "ID", "Tasks completed in Phase IV", "Share"],
    [["Rayna Mhanna", "202404585", "Analytical requirements and source analysis; dimensional model and star-schema diagrams; data warehouse DDL, constraints and indexes; staging, source-to-target mapping and data cleansing; report chapters 5.1 to 5.5", "50 %"],
     ["Khalil El Kaaki", "202402880", "ETL procedures for initial and refresh load, SCD Type 2, logging and reconciliation; dependent data marts and access control; OLAP queries and OLTP versus OLAP comparison; dashboard; README and run order; report chapters 5.6 to 5.9", "50 %"],
     ["Both", "", "Selection of the external data set; extension of the operational data; testing of the full run order on an empty database; review of the report", ""]],
    [1.35, 0.9, 4.25, 0.75], 10, align=[None, "center", None, "center"]))
front.append(make_par(T_BODY, ""))
front_title("Revision Log", pb=False)
front.append(make_par(T_BODY, "The table lists what changed in the earlier phases of the report and why. The technical content of Chapters 1 to 4 is unchanged; Phase IV is graded against this updated report."))
front.append(make_table(["#", "Where", "What changed", "Why"],
    [["1", "Cover page", "Phase IV title line added; submission date updated to Sunday December 6th, 2026.", "Final submission of the project."],
     ["2", "Front matter", "The contribution statement moved from the end of the report to the front and was updated; revision log and table of contents added.", "Required by the Phase IV report structure."],
     ["3", "Lists of tables and figures", "Regenerated; they now include the tables and figures of Chapter 5.", "The lists must cover the whole report."],
     ["4", "Chapter 4 (operational data)", "No script of Chapter 4 changed. The operational tables telemetry_reading and contact_pass were extended with generated history by the new script p4_05_extend_source.sql (the Phase III seed script is untouched).", "The Phase III seed holds two days of telemetry and 13 passes; the warehouse needs a realistic volume."],
     ["5", "Chapters 1 to 3", "No change.", "-"]],
    [0.35, 1.5, 3.7, 1.7], 10, align=["center", None, None, None]))
front.append(make_par(T_BODY, ""))
front_title("Table of Contents")
toc_p = make_par(T_BODY, "")
def _fld(kind):
    r = OxmlElement("w:r"); f = OxmlElement("w:fldChar"); f.set(qn("w:fldCharType"), kind); r.append(f); return r
def _instr(s):
    r = OxmlElement("w:r"); i = OxmlElement("w:instrText"); i.set(qn("xml:space"), "preserve"); i.text = s; r.append(i); return r
toc_p.append(_fld("begin"))
toc_p.append(_instr(' TOC \\h \\z \\t "Section Title,1,Heading 1,2,Heading 2,2,Heading 3,3" '))
toc_p.append(_fld("separate"))
rr = OxmlElement("w:r"); tt = OxmlElement("w:t"); tt.text = "Right-click and choose Update field to build the table of contents."; rr.append(tt); toc_p.append(rr)
toc_p.append(_fld("end"))
front.append(toc_p)
front.append(make_par(T_BODY, "", page_break=True))   # new page before "List of Tables"

list_tables_p = next(p for p in d.paragraphs if p.text.strip() == "List of Tables:")
# the Phase III table of contents is a content control (sdt) between the cover and the list of tables: replace it by the new one
old_toc = next(e for e in body if e.tag == qn("w:sdt"))
after = old_toc.getnext()
body.remove(old_toc)
if after is not None and after.tag == qn("w:p") and not "".join(after.itertext()).strip():
    body.remove(after)          # its page break would leave a blank page
for e in front:
    list_tables_p._p.addprevious(e)

# ---- 4. chapter 5 appended at the end
els = emit(blocks)
for e in els:
    if e.getparent() is None:
        sectPr.addprevious(e)
    elif e.getparent() is body:
        # tables / pictures created through d.add_* are already in the body (before sectPr)
        body.remove(e); sectPr.addprevious(e)

# ---- 5. move the front-matter tables created through add_table (they were appended at the end) before the list of tables
for e in front:
    if e.getparent() is body and e.getnext() is not None:
        pass

d.settings.element.append(OxmlElement("w:updateFields"))
d.settings.element[-1].set(qn("w:val"), "true")
d.save(OUT)
print("saved", OUT, "figures", FIG0, "->", FIG0 + sum(1 for b in blocks if b[0] == "fig") - 1,
      "tables", TAB0, "->", TAB0 + sum(1 for b in blocks if b[0] == "table" and b[1]) - 1)
