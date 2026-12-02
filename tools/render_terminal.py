#!/usr/bin/env python3
"""Render a text file (psql output) as a terminal-style PNG with headless Brave.
Usage: render_terminal.py <title> <in.txt> <out.png> [max_lines]"""
import sys, html, subprocess, os, tempfile
title, src, out = sys.argv[1:4]
lines = open(src, errors="replace").read().rstrip("\n").split("\n")
if len(sys.argv) > 4: lines = lines[:int(sys.argv[4])]
import re, textwrap
def fix(l):
    l = l.expandtabs(4)
    l = re.sub(r'\(actual time=[\d.]+\.\.([\d.]+) rows=([\d.]+) loops=\d+\)', r'(time=\1ms rows=\2)', l)
    if len(l) > 118:
        if ' | ' in l:
            return l[:115] + '...'
        ind = len(l) - len(l.lstrip())
        return '\n'.join(textwrap.wrap(l, 118, subsequent_indent=' ' * (ind + 4), break_long_words=True)) 
    return l
lines = '\n'.join(fix(l) for l in lines).split('\n')
cols = max(len(l) for l in lines) if lines else 40
cols = max(cols, 60)
cw, lh = 8.0, 17.0
width = int(cols * cw + 44)
height = int(len(lines) * lh + 78)
def color(l):
    s = html.escape(l)
    if l.startswith("ERROR") or "ERROR:" in l: return f'<span style="color:#ff7b72">{s}</span>'
    if l.startswith("====") or l.startswith("#####") or l.startswith("---") and "|" not in l and "+" not in l[:3]: return f'<span style="color:#7ee787">{s}</span>'
    if set(l.strip()) <= set("-+") and l.strip(): return f'<span style="color:#6e7681">{s}</span>'
    return s
body = "\n".join(color(l) for l in lines)
page = f"""<!doctype html><html><head><meta charset="utf-8"><style>
html,body{{margin:0;background:#0d1117}}
.win{{width:{width-2}px;border:1px solid #30363d;border-radius:8px;overflow:hidden;font-family:'DejaVu Sans Mono','Liberation Mono',monospace}}
.bar{{height:30px;background:#161b22;color:#c9d1d9;font:13px sans-serif;line-height:30px;padding-left:14px;border-bottom:1px solid #30363d}}
.dots span{{display:inline-block;width:10px;height:10px;border-radius:5px;margin-right:6px}}
pre{{margin:0;padding:10px 20px 14px;color:#c9d1d9;font-size:13px;line-height:{lh}px;white-space:pre}}
</style></head><body><div class="win"><div class="bar"><span class="dots"><span style="background:#ff5f56"></span><span style="background:#ffbd2e"></span><span style="background:#27c93f"></span></span>{html.escape(title)}</div><pre>{body}</pre></div></body></html>"""
tmp = tempfile.NamedTemporaryFile("w", suffix=".html", delete=False, dir="/tmp/claude-1000")
tmp.write(page); tmp.close()
subprocess.run(["brave-browser", "--headless=new", "--disable-gpu", "--no-sandbox", "--hide-scrollbars", "--force-device-scale-factor=2",
                f"--window-size={width},{height}", f"--screenshot={out}", "file://" + tmp.name],
               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=90)
os.unlink(tmp.name)
