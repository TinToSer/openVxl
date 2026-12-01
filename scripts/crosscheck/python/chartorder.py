"""Compare child-element ORDER of V-generated chart parts with openpyxl-generated ones."""
import sys, zipfile, re
import xml.etree.ElementTree as ET
import openpyxl
from openpyxl.chart import BarChart, LineChart, PieChart, ScatterChart, Reference, Series

# build the reference file with openpyxl
wb = openpyxl.Workbook()
ws = wb.active
ws.title = 'Sheet1'
for i in range(1, 6):
    ws.append([f'm{i}', i * 2, i * 3])
def mk(cls, **kw):
    ch = cls()
    ch.title = 'T'
    if cls is ScatterChart:
        x = Reference(ws, min_col=2, min_row=1, max_row=5)
        y = Reference(ws, min_col=3, min_row=1, max_row=5)
        s = Series(y, x, title='xy')
        ch.series.append(s)
    else:
        data = Reference(ws, min_col=2, min_row=1, max_row=5)
        ch.add_data(data, titles_from_data=True)
        ch.set_categories(Reference(ws, min_col=1, min_row=2, max_row=5))
    if hasattr(ch, 'x_axis'):
        ch.x_axis.title = 'X'
    if hasattr(ch, 'y_axis'):
        ch.y_axis.title = 'Y'
    return ch
for i, cls in enumerate([BarChart, LineChart, PieChart, ScatterChart]):
    ws.add_chart(mk(cls), f'E{1 + i * 18}')
wb.save('ref_charts.xlsx')

def local(tag):
    return tag.split('}')[1] if '}' in tag else tag

def kids(el):
    return [local(c.tag) for c in el]

def collect(path):
    z = zipfile.ZipFile(path)
    out = {}
    for n in sorted(z.namelist()):
        if n.startswith('xl/charts/chart') and n.endswith('.xml'):
            root = ET.fromstring(z.read(n))
            chart = [e for e in root.iter() if local(e.tag) in ('barChart', 'lineChart', 'pieChart', 'scatterChart', 'bar3DChart', 'doughnutChart', 'areaChart', 'radarChart', 'bubbleChart')]
            kind = local(chart[0].tag)
            info = {'chartSpace': kids(root), 'chart': kids([e for e in root.iter() if local(e.tag) == 'chart' and local(e.tag) != 'chartSpace'][0]),
                    'plotArea': kids([e for e in root.iter() if local(e.tag) == 'plotArea'][0]), kind: kids(chart[0])}
            ser = [e for e in chart[0] if local(e.tag) == 'ser']
            info['ser'] = kids(ser[0]) if ser else []
            for ax in ('catAx', 'valAx'):
                els = [e for e in root.iter() if local(e.tag) == ax]
                if els:
                    info[ax] = kids(els[0])
            leg = [e for e in root.iter() if local(e.tag) == 'legend']
            if leg:
                info['legend'] = kids(leg[0])
            out.setdefault(kind, info)
    return out

ref = collect('ref_charts.xlsx')
mine = collect(sys.argv[1])
SCHEMA_ORDER_NOTE = "openpyxl serialises in schema order, so a different relative order of shared elements is a V bug"
bad = 0
for kind in ('barChart', 'lineChart', 'pieChart', 'scatterChart'):
    if kind not in ref or kind not in mine:
        print('MISSING', kind, kind in ref, kind in mine)
        continue
    for part in ref[kind]:
        r, m = ref[kind][part], mine[kind].get(part)
        if m is None:
            print(f'[{kind}] {part}: missing in V output'); bad += 1; continue
        # compare relative order of the elements present in BOTH
        common = [e for e in r if e in m]
        mc = [e for e in m if e in r]
        # elements may repeat (axId) - compare as sequences of first occurrences
        def uniq(seq):
            seen = []; [seen.append(e) for e in seq if e not in seen]; return seen
        if uniq(common) != uniq(mc):
            print(f'[{kind}] {part}: ORDER MISMATCH\n   openpyxl: {r}\n   V       : {m}'); bad += 1
        else:
            extra = [e for e in m if e not in r]
            missing = [e for e in r if e not in m]
            note = ''
            if extra: note += f' V-only={uniq(extra)}'
            if missing: note += f' openpyxl-only={uniq(missing)}'
            print(f'[{kind}] {part}: order OK{note}')
print('ORDER PROBLEMS:', bad)
