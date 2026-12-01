import sys, warnings
warnings.simplefilter('default')
import openpyxl
wb = openpyxl.load_workbook(sys.argv[1])
for ws in wb.worksheets:
    print("SHEET", ws.title, "charts:", len(ws._charts), "images:", len(ws._images))
    for ch in ws._charts:
        title = None
        if ch.title and ch.title.tx and ch.title.tx.rich:
            title = ''.join(r.t for p in ch.title.tx.rich.p for r in (p.r or []))
        series = [(s.tx.strRef.f if s.tx and s.tx.strRef else (s.tx.v if s.tx else None),
                   s.val.numRef.f if s.val and s.val.numRef else None) for s in ch.series]
        a = ch.anchor
        print("  ", type(ch).__name__, "title=", title, "n_series=", len(ch.series), "series=", series[:2], "anchor=", a._from.col, a._from.row, "->", a.to.col, a.to.row)
    for im in ws._images:
        print("   IMAGE", im.width, im.height, im.format, "anchor col/row", im.anchor._from.col, im.anchor._from.row)
