"""Dump a workbook with openpyxl in the same text format as examples/dump.v."""
import sys, datetime
import openpyxl
from openpyxl.cell.rich_text import CellRichText

def num(v):
    if isinstance(v, bool):
        return 'True' if v else 'False'
    if isinstance(v, int):
        return str(v)
    if isinstance(v, float):
        if v == int(v) and abs(v) < 1e15:
            return str(int(v))
        return repr(v)
    return str(v)

def render(v):
    if v is None:
        return ''
    if isinstance(v, bool):
        return 'True' if v else 'False'
    if isinstance(v, (int, float)):
        return num(v)
    if isinstance(v, datetime.datetime):
        return 'dt:%04d-%02d-%02dT%02d:%02d:%02d' % (v.year, v.month, v.day, v.hour, v.minute, v.second)
    if isinstance(v, datetime.date):
        return 'dt:%04d-%02d-%02dT00:00:00' % (v.year, v.month, v.day)
    if isinstance(v, datetime.time):
        return 'dt:1899-12-31T%02d:%02d:%02d' % (v.hour, v.minute, v.second)
    if isinstance(v, CellRichText):
        return "'%s'" % str(v)
    s = str(v)
    if s.startswith('#') and s.endswith(('!', '?', 'A')) and s in ('#NULL!', '#DIV/0!', '#VALUE!', '#REF!', '#NAME?', '#NUM!', '#N/A'):
        return s
    return "'%s'" % s

def main(path):
    wf = openpyxl.load_workbook(path)                     # formulas
    wv = openpyxl.load_workbook(path, data_only=True)     # cached values
    print('SHEETS', [s for s in wf.sheetnames])
    for ws in wf.worksheets:
        wsv = wv[ws.title]
        print('SHEET', ws.title)
        for row in ws.iter_rows():
            for c in row:
                v = c.value
                f = ''
                if c.data_type == 'f':
                    f = str(v)
                    if hasattr(v, 'text'):
                        f = '=' + v.text.lstrip('=') if getattr(v, 'text', None) else f
                    v = wsv[c.coordinate].value
                if v is None and not f:
                    continue
                print('CELL %s value=%s formula=%s fmt=%s' % (c.coordinate, render(v), f, c.number_format))
        print('MERGES', sorted(str(r) for r in ws.merged_cells.ranges))

main(sys.argv[1])
