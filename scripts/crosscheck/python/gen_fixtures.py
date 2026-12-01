"""Generate reader fixtures: one with openpyxl and one hand-built package."""
import datetime, zipfile, sys
import openpyxl
from openpyxl.styles import Font, PatternFill, Border, Side, Alignment
from openpyxl.cell.rich_text import CellRichText, TextBlock
from openpyxl.cell.text import InlineFont

out = sys.argv[1]

# ---------------------------------------------------------------- openpyxl fixture
wb = openpyxl.Workbook()
ws = wb.active
ws.title = 'Numbers'
vals = [0, 1, -1, 42, 3.14159, -2.5, 1e-9, 1.5e12, 123456789012345, 0.1 + 0.2, 1 / 3, 255, 1e21, -0.0001, 7.0]
for i, v in enumerate(vals, start=1):
    ws.cell(i, 1, v)
    ws.cell(i, 2, f'=A{i}*2')
ws['D1'] = True
ws['D2'] = False
ws['D3'] = '#N/A'
ws['D3'].data_type = 'e'
ws['D4'] = '#DIV/0!'
ws['D4'].data_type = 'e'

s2 = wb.create_sheet('Text & Unicode')
texts = ['plain', 'with  double  spaces', ' leading', 'trailing ', 'line1\nline2', 'tab\there', 'a & b < c > d "q" \'s\'',
         'é ü ñ 中文 日本語 한국어 😀', '_x0041_ literal escape', '', 'x' * 300, '=NOT_A_FORMULA_BUT_TEXT']
for i, t in enumerate(texts, start=1):
    c = s2.cell(i, 1)
    if t.startswith('='):
        c.value = t
        c.data_type = 's'
    else:
        c.value = t
rt = CellRichText('Hello ', TextBlock(InlineFont(b=True, color='FF0000'), 'bold red'), ' world')
s2['C1'] = rt

s3 = wb.create_sheet('Dates')
s3['A1'] = datetime.datetime(2024, 2, 29, 13, 45, 30)
s3['A2'] = datetime.date(1999, 12, 31)
s3['A3'] = datetime.datetime(1900, 3, 1)
s3['A4'] = datetime.time(8, 15, 0)
s3['A5'] = datetime.datetime(2000, 1, 1, 0, 0, 0)
s3['A6'] = 45000
s3['A6'].number_format = 'dd/mm/yyyy'
s3['A7'] = 0.5
s3['A7'].number_format = 'h:mm AM/PM'
s3['A8'] = 1.75
s3['A8'].number_format = '[h]:mm:ss'

s4 = wb.create_sheet('Styles')
s4['A1'] = 'bold'
s4['A1'].font = Font(bold=True, italic=True, size=14, name='Arial', color='FF336699', underline='single')
s4['B1'] = 'fill'
s4['B1'].fill = PatternFill('solid', fgColor='FFFFCC00')
s4['C1'] = 'border'
s4['C1'].border = Border(left=Side('thin'), right=Side('thick', color='FFFF0000'), top=Side('dashed'), bottom=Side('double'))
s4['D1'] = 'align'
s4['D1'].alignment = Alignment(horizontal='center', vertical='top', wrap_text=True, indent=2, text_rotation=45)
for col, fmt in enumerate(['0.00', '#,##0', '0.0%', '$#,##0.00', '0.00E+00', '# ?/?', '@', '"x"0'], start=1):
    c = s4.cell(3, col, 1234.5678)
    c.number_format = fmt
s4.merge_cells('A5:C6')
s4['A5'] = 'merged'
s4.column_dimensions['A'].width = 25
s4.row_dimensions[1].height = 30
s4.freeze_panes = 'B2'

wb.save(out + '/fx_openpyxl.xlsx')

# ---------------------------------------------------------------- hand built package
CT = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="xml" ContentType="application/xml"/>
<Default Extension="png" ContentType="image/png"/>
<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>
<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/worksheets/sheet2.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>
<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>
<Override PartName="/xl/sharedStrings.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sharedStrings+xml"/>
<Override PartName="/xl/calcChain.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.calcChain+xml"/>
<Override PartName="/xl/drawings/drawing1.xml" ContentType="application/vnd.openxmlformats-officedocument.drawing+xml"/>
<Override PartName="/xl/charts/chart1.xml" ContentType="application/vnd.openxmlformats-officedocument.drawingml.chart+xml"/>
</Types>'''
RELS = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/></Relationships>'''
WB = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">
<workbookPr date1904="1"/>
<bookViews><workbookView activeTab="1"/></bookViews>
<sheets><sheet name="Shared" sheetId="3" r:id="rId1"/><sheet name="Misc" sheetId="7" state="hidden" r:id="rId2"/></sheets>
<definedNames><definedName name="_xlnm.Print_Area" localSheetId="0">Shared!$A$1:$C$5</definedName><definedName name="Rate">Shared!$A$1</definedName></definedNames>
<calcPr calcId="191029"/></workbook>'''
WBR = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>
<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet2.xml"/>
<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
<Relationship Id="rId4" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/sharedStrings" Target="sharedStrings.xml"/>
<Relationship Id="rId5" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/calcChain" Target="calcChain.xml"/>
</Relationships>'''
STYLES = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">
<numFmts count="1"><numFmt numFmtId="164" formatCode="yyyy\\-mm\\-dd"/></numFmts>
<fonts count="1"><font><sz val="11"/><name val="Calibri"/></font></fonts>
<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>
<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>
<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>
<cellXfs count="3"><xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/><xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/><xf numFmtId="10" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/></cellXfs>
<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>
<dxfs count="1"><dxf><font><b/></font></dxf></dxfs>
</styleSheet>'''
SST = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<sst xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" count="3" uniqueCount="3"><si><t>alpha</t></si><si><r><rPr><b/><sz val="11"/></rPr><t>rich </t></r><r><t>text</t></r></si><si><t xml:space="preserve">  padded  </t></si></sst>'''
SHEET1 = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" xmlns:mc="http://schemas.openxmlformats.org/markup-compatibility/2006" xmlns:x14="http://schemas.microsoft.com/office/spreadsheetml/2009/9/main" mc:Ignorable="x14">
<dimension ref="A1:D6"/>
<sheetViews><sheetView workbookViewId="0"><selection activeCell="A1"/></sheetView></sheetViews>
<sheetFormatPr defaultRowHeight="15"/>
<cols><col min="1" max="3" width="12.5" customWidth="1"/><col min="4" max="4" width="30" hidden="1"/></cols>
<sheetData>
<row r="1"><c r="A1"><v>10</v></c><c r="B1" t="s"><v>0</v></c><c r="C1" t="s"><v>1</v></c><c r="D1" t="s"><v>2</v></c></row>
<row r="2" ht="22.5" customHeight="1"><c r="A2"><f t="shared" ref="A2:A5" si="0">A1*2</f><v>20</v></c><c r="B2"><f t="shared" ref="B2:C3" si="1">$A2+B$1</f><v>0</v></c><c r="C2"><f t="shared" si="1"/><v>0</v></c></row>
<row r="3"><c r="A3"><f t="shared" si="0"/><v>40</v></c><c r="B3"><f t="shared" si="1"/><v>0</v></c><c r="C3"><f t="shared" si="1"/><v>0</v></c></row>
<row r="4"><c r="A4"><f t="shared" si="0"/><v>80</v></c><c r="B4" t="b"><v>1</v></c><c r="C4" t="e"><v>#DIV/0!</v></c></row>
<row r="5"><c r="A5"><f t="shared" si="0"/><v>160</v></c><c r="B5" t="str"><f>"x"&amp;"y"</f><v>xy</v></c><c r="C5"><f t="array" ref="C5:C6">SUM(A1:A5)</f><v>310</v></c></row>
<row r="6"><c r="C6"><v>310</v></c><c t="inlineStr"><is><t>no ref attr</t></is></c><c r="E6" t="inlineStr"><is><r><rPr><i/></rPr><t>inl</t></r><r><t>ine</t></r></is></c></row>
<row r="7"><c r="A7" s="1"><v>1</v></c><c r="B7" s="1"><v>43831</v></c><c r="C7" s="2"><v>0.25</v></c><c r="D7" t="d"><v>2021-03-04T05:06:07</v></c><c r="E7" t="n"><v>1E+3</v></c><c r="F7"/></row>
</sheetData>
<mergeCells count="1"><mergeCell ref="E1:F2"/></mergeCells>
<conditionalFormatting sqref="A1:A5"><cfRule type="cellIs" dxfId="0" priority="1" operator="greaterThan"><formula>50</formula></cfRule></conditionalFormatting>
<drawing r:id="rId1"/>
<extLst><ext uri="{78C0D931-6437-407d-A8EE-F0AAD7539E65}" xmlns:x14="http://schemas.microsoft.com/office/spreadsheetml/2009/9/main"><x14:conditionalFormattings><x14:conditionalFormatting xmlns:xm="http://schemas.microsoft.com/office/excel/2006/main"><x14:cfRule type="dataBar" id="{0F2C42F0-1E63-4E86-A1E8-0C3D4C6C8F1A}"><x14:dataBar minLength="0" maxLength="100"><x14:cfvo type="autoMin"/><x14:cfvo type="autoMax"/></x14:dataBar></x14:cfRule><xm:sqref>A1:A5</xm:sqref></x14:conditionalFormatting></x14:conditionalFormattings></ext></extLst>
</worksheet>'''
SHEET1R = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/drawing" Target="../drawings/drawing1.xml"/></Relationships>'''
DRAWING = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<xdr:wsDr xmlns:xdr="http://schemas.openxmlformats.org/drawingml/2006/spreadsheetDrawing" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><xdr:twoCellAnchor><xdr:from><xdr:col>4</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>8</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:from><xdr:to><xdr:col>10</xdr:col><xdr:colOff>0</xdr:colOff><xdr:row>20</xdr:row><xdr:rowOff>0</xdr:rowOff></xdr:to><xdr:graphicFrame macro=""><xdr:nvGraphicFramePr><xdr:cNvPr id="2" name="Chart 1"/><xdr:cNvGraphicFramePr/></xdr:nvGraphicFramePr><xdr:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/></xdr:xfrm><a:graphic><a:graphicData uri="http://schemas.openxmlformats.org/drawingml/2006/chart"><c:chart xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" r:id="rId1"/></a:graphicData></a:graphic></xdr:graphicFrame><xdr:clientData/></xdr:twoCellAnchor></xdr:wsDr>'''
DRAWINGR = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/chart" Target="../charts/chart1.xml"/></Relationships>'''
CHART = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<c:chartSpace xmlns:c="http://schemas.openxmlformats.org/drawingml/2006/chart" xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main"><c:chart><c:plotArea><c:layout/><c:barChart><c:barDir val="col"/><c:grouping val="clustered"/><c:ser><c:idx val="0"/><c:order val="0"/><c:val><c:numRef><c:f>Shared!$A$1:$A$5</c:f></c:numRef></c:val></c:ser><c:axId val="1"/><c:axId val="2"/></c:barChart><c:catAx><c:axId val="1"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:delete val="0"/><c:axPos val="b"/><c:crossAx val="2"/></c:catAx><c:valAx><c:axId val="2"/><c:scaling><c:orientation val="minMax"/></c:scaling><c:delete val="0"/><c:axPos val="l"/><c:crossAx val="1"/></c:valAx></c:plotArea></c:chart></c:chartSpace>'''
SHEET2 = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData><row r="1"><c r="A1" t="s"><v>0</v></c></row></sheetData></worksheet>'''
CALC = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<calcChain xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><c r="A2" i="1"/></calcChain>'''
with zipfile.ZipFile(out + '/fx_handmade.xlsx', 'w', zipfile.ZIP_DEFLATED) as z:
    z.writestr('[Content_Types].xml', CT)
    z.writestr('_rels/.rels', RELS)
    z.writestr('xl/workbook.xml', WB)
    z.writestr('xl/_rels/workbook.xml.rels', WBR)
    z.writestr('xl/styles.xml', STYLES)
    z.writestr('xl/sharedStrings.xml', SST)
    z.writestr('xl/worksheets/sheet1.xml', SHEET1)
    z.writestr('xl/worksheets/_rels/sheet1.xml.rels', SHEET1R)
    z.writestr('xl/worksheets/sheet2.xml', SHEET2)
    z.writestr('xl/drawings/drawing1.xml', DRAWING)
    z.writestr('xl/drawings/_rels/drawing1.xml.rels', DRAWINGR)
    z.writestr('xl/charts/chart1.xml', CHART)
    z.writestr('xl/calcChain.xml', CALC)
print('fixtures written')
