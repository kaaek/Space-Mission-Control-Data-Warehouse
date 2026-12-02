#!/usr/bin/env python3
"""Open the docx in LibreOffice (headless), update all fields and indexes (TOC, lists of tables/figures), export PDF."""
import uno, sys, time, subprocess
from com.sun.star.beans import PropertyValue

src, pdf = sys.argv[1], sys.argv[2]
proc = subprocess.Popen(["soffice", "--headless", "--invisible", "--norestore", "--accept=socket,host=localhost,port=2002;urp;"],
                        stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
local = uno.getComponentContext()
resolver = local.ServiceManager.createInstanceWithContext("com.sun.star.bridge.UnoUrlResolver", local)
ctx = None
for _ in range(90):
    try:
        ctx = resolver.resolve("uno:socket,host=localhost,port=2002;urp;StarOffice.ComponentContext")
        break
    except Exception:
        time.sleep(1)
smgr = ctx.ServiceManager
desktop = smgr.createInstanceWithContext("com.sun.star.frame.Desktop", ctx)


def pv(n, v):
    p = PropertyValue()
    p.Name = n
    p.Value = v
    return p


doc = desktop.loadComponentFromURL("file://" + src, "_blank", 0, (pv("Hidden", True),))
doc.getTextFields().refresh()
for _ in range(2):
    idx = doc.getDocumentIndexes()
    for i in range(idx.getCount()):
        idx.getByIndex(i).update()
    doc.getTextFields().refresh()
print("indexes:", doc.getDocumentIndexes().getCount())
doc.storeToURL("file://" + pdf, (pv("FilterName", "writer_pdf_Export"),))
doc.close(True)
try:
    desktop.terminate()
except Exception:
    pass
try:
    proc.wait(timeout=30)
except Exception:
    proc.kill()
