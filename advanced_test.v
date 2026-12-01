module openvxl

import math
import openvxl.formula
import openvxl.numfmt
import openvxl.xdate
import openvxl.zip

fn tiny_png() []u8 {
	// Valid 1x1 transparent PNG
	return [
		u8(0x89), 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48,
		0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00,
		0x1f, 0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, 0x0a, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63,
		0x00, 0x01, 0x00, 0x00, 0x05, 0x00, 0x01, 0x0d, 0x0a, 0x2d, 0xb4, 0x00, 0x00, 0x00, 0x00,
		0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82,
	]
}

fn test_dynamic_array_spilling_and_spill_error() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_formula('A1', 'SEQUENCE(3, 2, 10, 5)')!
	wb.calculate()!
	assert (ws.get_value('A1')!.as_f64() or { -1 }) == 10.0
	assert (ws.get_value('B1')!.as_f64() or { -1 }) == 15.0
	assert (ws.get_value('A2')!.as_f64() or { -1 }) == 20.0
	assert (ws.get_value('B3')!.as_f64() or { -1 }) == 35.0

	// Obstructed spill -> #SPILL!
	ws.set_value('D2', 'blocker')!
	ws.set_formula('D1', 'SEQUENCE(3, 1)')!
	wb.calculate()!
	assert ws.get_value('D1')!.str() == '#SPILL!'
}

fn test_3d_refs_udfs_iterative_and_auditing() {
	mut wb := new_workbook()
	mut q1 := wb.sheet('Sheet1')!
	wb.rename_sheet('Sheet1', 'Q1')!
	mut q2 := wb.create_sheet('Q2')!
	mut q3 := wb.create_sheet('Q3')!
	mut summary := wb.create_sheet('Summary')!

	q1.set_value('A1', 100)!
	q2.set_value('A1', 200)!
	q3.set_value('A1', 300)!
	summary.set_formula('A1', 'SUM(Q1:Q3!A1)')!
	summary.set_formula('A2', 'FORMULATEXT(A1)')!
	summary.set_formula('A3', 'ISFORMULA(A1)')!
	summary.set_formula('A4', 'SHEET(Q2!A1)')!
	summary.set_formula('A5', 'SHEETS()')!

	// Custom UDF
	wb.register_function('DOUBLEPLUS', 2, 2, fn (mut ev formula.Evaluator, args []formula.Expr) !formula.Value {
		a := ev.num(args[0])!
		b := ev.num(args[1])!
		return a * 2.0 + b
	})
	summary.set_formula('B1', 'DOUBLEPLUS(A1, 50)')!

	wb.calculate()!
	assert (summary.get_value('A1')!.as_f64() or { 0 }) == 600.0
	assert summary.get_value('A2')!.str() == '=SUM(Q1:Q3!A1)'
	assert (summary.get_value('A3')! as bool) == true
	assert (summary.get_value('A4')!.as_f64() or { 0 }) == 2.0
	assert (summary.get_value('A5')!.as_f64() or { 0 }) == 4.0
	assert (summary.get_value('B1')!.as_f64() or { 0 }) == 1250.0

	// Formula auditing: precedents & dependents (Q1..Q3 are quoted because Q1 looks like a cell ref)
	precs := wb.formula_precedents('Summary', 'A1')!
	assert "'Q1'!A1" in precs && "'Q2'!A1" in precs && "'Q3'!A1" in precs
	deps := wb.formula_dependents('Q2', 'A1')!
	assert 'Summary!A1' in deps

	// Iterative calculation + cycle detection
	mut wb2 := new_workbook()
	mut s := wb2.sheet('Sheet1')!
	// x = 0.5 * x + 10 -> converges to 20
	s.set_formula('A1', '0.5*A1 + 10')!
	cycles := wb2.detect_cycles()
	assert cycles.len == 1
	wb2.calc.iterate = true
	wb2.calc.iterate_count = 100
	wb2.calc.iterate_delta = 1e-6
	wb2.calculate()!
	assert math.abs((s.get_value('A1')!.as_f64() or { 0 }) - 20.0) < 1e-4
}

fn test_date1904_calc_and_sheet_rename_delete() {
	mut wb := new_workbook()
	wb.date1904 = true
	mut ws := wb.sheet('Sheet1')!
	ws.set_value('A1', xdate.DateTime{ year: 2026, month: 6, day: 15 })!
	ws.set_formula('B1', 'YEAR(A1)')!
	wb.calculate()!
	assert (ws.get_value('B1')!.as_f64() or { 0 }) == 2026.0

	// Rename & delete sheet reference updates
	mut ws2 := wb.create_sheet('Report')!
	ws2.set_formula('A1', "Sheet1!B1 + 'sheet1'!B1")!
	ws2.add_chart(Chart{
		cell:   'C1'
		typ:    .col
		series: [ChartSeries{
			name:   'Sheet1!\$A\$1'
			values: 'Sheet1!\$B\$1:\$B\$1'
		}]
	})!
	wb.rename_sheet('Sheet1', 'Raw Data')!
	assert ws2.get_formula('A1')! == "'Raw Data'!B1 + 'Raw Data'!B1"
	assert ws2.charts[0].series[0].values == "'Raw Data'!\$B\$1:\$B\$1"

	wb.delete_sheet('Raw Data')!
	assert ws2.get_formula('A1')! == '#REF! + #REF!'
}

fn test_pivot_tables_chart_sheets_shapes_and_reading_drawings() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.add_row('Region', 'Product', 'Sales')!
	ws.add_row('North', 'Widget', 120)!
	ws.add_row('South', 'Widget', 80)!
	ws.add_row('North', 'Gadget', 200)!
	ws.add_row('South', 'Gadget', 150)!

	// Pivot Table
	ws.add_pivot_table(PivotTable{
		name:        'SalesPivot'
		data_range:  'A1:C5'
		pivot_range: 'E1:H10'
		rows:        [PivotField{ name: 'Region' }]
		columns:     [PivotField{ name: 'Product' }]
		data:        [PivotField{ name: 'Sales', subtotal: 'sum' }]
	})!

	// Shape & TextBox
	ws.add_shape(Shape{
		cell:       'E12'
		typ:        'roundRect'
		text:       'Q4 Highlights'
		fill_color: '2F5597'
		width:      200
		height:     60
	})!
	ws.add_shape(Shape{
		cell: 'E16'
		typ:  'textBox'
		text: 'Notes'
	})!

	// Picture + Chart (to verify read-back via get_pictures / get_charts)
	ws.add_picture(Picture{
		cell:     'A8'
		data:     tiny_png()
		name:     'Logo'
		alt_text: 'Company Logo'
		width:    64
		height:   64
	})!
	ws.add_chart(Chart{
		cell:            'A12'
		typ:             .col_3d
		title:           'Regional Sales'
		show_data_table: true
		style:           10
		y2_axis:         ChartAxis{ title: 'Secondary' }
		series:          [
			ChartSeries{
				name:       'Sales'
				categories: 'Sheet1!\$A\$2:\$A\$5'
				values:     'Sheet1!\$C\$2:\$C\$5'
			},
		]
	})!

	// Sheet background, ignored errors, protected ranges
	ws.set_background(tiny_png())!
	ws.add_ignored_error(IgnoredError{
		sqref:                 'A2:A5'
		number_stored_as_text: true
	})!
	ws.add_protected_range(ProtectedRange{
		name:     'EditableSales'
		sqref:    'C2:C5'
		password: 'edit'
	})!

	// Chart sheet
	wb.create_chart_sheet('SalesChart', Chart{
		typ:    .pie_of_pie
		title:  'Sales Share'
		series: [
			ChartSeries{
				categories: 'Sheet1!\$A\$2:\$A\$5'
				values:     'Sheet1!\$C\$2:\$C\$5'
			},
		]
	})!

	bytes := wb.to_bytes()!
	zr := zip.new_reader(bytes)!
	assert zr.has('xl/pivotTables/pivotTable1.xml')
	assert zr.has('xl/pivotCache/pivotCacheDefinition1.xml')
	assert zr.has('xl/pivotCache/pivotCacheRecords1.xml')
	assert zr.has('xl/chartsheets/sheet1.xml')
	wb_xml := zr.read_string('xl/workbook.xml')!
	assert wb_xml.contains('<pivotCaches>')
	assert wb_xml.contains('SalesChart')
	dr_xml := zr.read_string('xl/drawings/drawing1.xml')!
	assert dr_xml.contains('Q4 Highlights')
	assert dr_xml.contains('txBox="1"')

	// Re-open and verify loaded pictures, charts, ignored errors, protected ranges!
	wb2 := open_bytes(bytes, OpenOptions{})!
	ws2 := wb2.sheet('Sheet1')!
	pics := ws2.get_pictures()
	assert pics.len == 1
	assert pics[0].name == 'Logo'
	assert pics[0].data == tiny_png()
	charts := ws2.get_charts()
	assert charts.len == 1
	assert charts[0].title == 'Regional Sales'
	assert charts[0].typ == .col_3d
	assert charts[0].show_data_table == true
	assert ws2.ignored_errors.len == 1 && ws2.ignored_errors[0].number_stored_as_text
	assert ws2.protected_ranges.len == 1 && ws2.protected_ranges[0].name == 'EditableSales'
}

fn test_sha512_protection_and_hmac_tamper() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_value('A1', 'secret')!
	ws.protect_sha512('hunter2', SheetProtection{ sort: true })!
	assert ws.verify_password('hunter2')
	assert !ws.verify_password('wrong')
	wb.protect_structure_sha512('structpw')!
	assert wb.verify_structure_password('structpw')
	assert !wb.verify_structure_password('nope')

	bytes := wb.to_bytes()!
	wb2 := open_bytes(bytes, OpenOptions{})!
	assert wb2.sheet('Sheet1')!.verify_password('hunter2')
	assert wb2.verify_structure_password('structpw')

	// Encrypted workbook HMAC check
	enc := wb.to_bytes_encrypted('topsecret')!
	wb3 := open_bytes(enc, OpenOptions{ password: 'topsecret' })!
	assert wb3.sheet('Sheet1')!.get_value('A1')!.str() == 'secret'
	// Read-only streaming with password + display_values
	mut ro := open_read_only_bytes(enc, OpenOptions{ password: 'topsecret' })!
	mut it := ro.rows('Sheet1')!
	row := it.next() or { panic('missing row') }
	assert row.display_values(ro.styles(), ro.epoch()) == ['secret']
}

fn test_autofit_sort_filter_validate_and_range_ops() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.add_row('Name', 'Score', 'Status')!
	ws.add_row('Charlie', 75, 'Pass')!
	ws.add_row('Alice', 95, 'Pass')!
	ws.add_row('Bob', 40, 'Fail')!
	ws.add_row('日本語テスト', 88, 'InvalidStatus')!

	// Auto-fit columns & rows
	ws.auto_fit_cols(AutoFitOptions{})!
	assert ws.col_width(1) > 12.0 // wide CJK string sized properly
	ws.auto_fit_rows()!

	// Sort by Score descending (col 2)
	ws.sort_range('A1:C5', [SortKey{ col: 2, desc: true }], true)!
	assert ws.get_value('A2')!.str() == 'Alice'
	assert ws.get_value('A5')!.str() == 'Bob'

	// Active AutoFilter execution: Score >= 80
	ws.set_auto_filter('A1:C5')!
	ws.auto_filter.columns << FilterColumn{
		col_id:      1
		custom_op1:  'greaterThanOrEqual'
		custom_val1: '80'
	}
	vis := ws.apply_auto_filter()!
	assert vis == 2 // Alice (95) and 日本語テスト (88)
	r2 := ws.rows[2] or { panic('missing row 2') }
	r4 := ws.rows[4] or { panic('missing row 4') }
	r5 := ws.rows[5] or { panic('missing row 5') }
	assert r2.hidden == false
	assert r4.hidden == true
	assert r5.hidden == true
	ws.clear_auto_filter_rows()
	assert r5.hidden == false

	// Data Validation execution
	ws.add_data_validation(list_validation('C2:C5', ['Pass', 'Fail']))!
	ws.add_data_validation(DataValidation{
		sqref:    'B2:B5'
		typ:      'whole'
		operator: 'between'
		formula1: '0'
		formula2: '100'
	})!
	verrs := wb.validate()
	assert verrs.len == 1
	assert verrs[0].value == 'InvalidStatus'

	// Copy range, border outline, grouping, search/replace
	ws.copy_range('A1:C2', 'E1', CopyOptions{})!
	assert ws.get_value('E2')!.str() == 'Alice'
	ws.set_border_outline('E1:G2', 'medium', '000000')!
	assert ws.style('E1')!.border.top.style == 'medium'
	assert ws.style('E1')!.border.bottom.style == ''
	assert ws.style('G2')!.border.right.style == 'medium'
	ws.group_rows(2, 4, 1, true)!
	gr2 := ws.rows[2] or { panic('missing row 2') }
	gr5 := ws.rows[5] or { panic('missing row 5') }
	assert gr2.outline_level == 1 && gr2.hidden
	assert gr5.collapsed
	hits := wb.search('Alice', true)
	assert hits.len == 2
}

fn test_json_markdown_html_diff_and_locales() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.load_json('[{"name":"Alice","age":30,"active":true},{"name":"Bob","age":25,"active":false}]')!
	assert ws.get_value('A1')!.str() == 'name'
	assert (ws.get_value('B2')!.as_f64() or { 0 }) == 30.0

	js := ws.to_json(JsonOptions{ header_row: true })
	assert js.contains('"name":"Alice"') && js.contains('"age":30') && js.contains('"active":true')

	md := ws.to_markdown()
	assert md.contains('| name | age | active |')
	assert md.contains('| Alice | 30 | TRUE |')

	ws.set_style('A1', Style{ font: Font{ bold: true, color: rgb('FFFFFF') }, fill: solid_fill('2F5597') })!
	ws.merge_cells('A4:B4')!
	ws.set_value('A4', 'Footer')!
	html := ws.to_html(HtmlOptions{ include_styles: true })
	assert html.contains('font-weight:bold')
	assert html.contains('background-color:#2F5597')
	assert html.contains('colspan="2"')

	// Workbook diff
	mut wb2 := open_bytes(wb.to_bytes()!, OpenOptions{})!
	mut ws2 := wb2.sheet('Sheet1')!
	ws2.set_value('B2', 31)!
	wb2.create_sheet('Extra')!
	d := diff(wb, wb2)
	assert d.added_sheets == ['Extra']
	assert d.cell_diffs.len == 1
	assert d.cell_diffs[0].cell == 'B2'
	assert d.cell_diffs[0].old_value == '30' && d.cell_diffs[0].new_value == '31'

	// Multi-locale numfmt
	mut de := numfmt.new_formatter_locale(.windows1900, numfmt.locale_de_de())
	assert de.format_f64(1234.56, '#,##0.00') == '1.234,56'
	dt_serial := xdate.to_serial(xdate.DateTime{ year: 2026, month: 3, day: 15 }, .windows1900)
	assert de.format_f64(dt_serial, 'dd mmmm yyyy') == '15 März 2026'
	mut fr := numfmt.new_formatter_locale(.windows1900, numfmt.locale_fr_fr())
	assert fr.format_f64(1234.56, '#,##0.00') == '1 234,56'
	mut ja := numfmt.new_formatter_locale(.windows1900, numfmt.locale_ja_jp())
	assert ja.format_f64(dt_serial, 'yyyy mmmm dd') == '2026 3月 15'
}
