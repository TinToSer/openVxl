module openvxl

import math

fn approx(v CellValue, want f64) bool {
	f := v.as_f64() or { return false }
	return math.abs(f - want) < 1e-9 * (1 + math.abs(want))
}

fn calc_workbook() !&Workbook {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_row_at('A1', ['Item', 'Qty', 'Price', 'Total'])!
	ws.add_row('apple', 3, 1.5)!
	ws.add_row('pear', 4, 2.0)!
	ws.add_row('plum', 10, 0.25)!
	for r in 2 .. 5 {
		ws.set_formula('D${r}', 'B${r}*C${r}')!
	}
	ws.set_formula('D6', 'SUM(D2:D4)')!
	ws.set_formula('E1', 'D6*Rate')!
	wb.set_defined_name('Rate', 'Sheet2!$A$1', '')!
	mut s2 := wb.create_sheet('Sheet2')!
	s2.set_value('A1', 0.5)!
	s2.set_formula('A2', 'Sheet1!D6+A1')!
	s2.set_formula('A3', "'Sheet1'!E1*2")!
	return wb
}

fn test_dependent_formulas_across_sheets() {
	mut wb := calc_workbook()!
	assert approx(wb.evaluate('Sheet1', 'D2')!, 4.5)
	assert approx(wb.evaluate('Sheet1', 'D6')!, 4.5 + 8 + 2.5)
	assert approx(wb.evaluate('Sheet2', 'A2')!, 15.5) // depends on Sheet1!D6 and A1
	assert approx(wb.evaluate('Sheet1', 'E1')!, 15 * 0.5) // defined name Rate
	assert approx(wb.evaluate('Sheet2', 'A3')!, 15) // chain: A3 -> E1 -> D6 -> D2:D4
	assert wb.calc_cell_value('Sheet1', 'D2')! == '4.5'
}

fn test_calculate_fills_cached_values_and_survives_roundtrip() {
	mut wb := calc_workbook()!
	wb.calculate()!
	ws := wb.sheet('Sheet1')!
	assert approx(ws.get_value('D6')!, 15)
	assert approx(ws.get_value('E1')!, 7.5)
	data := wb.to_bytes()!
	back := open_bytes(data, OpenOptions{})!
	bs := back.sheet('Sheet1')!
	assert approx(bs.get_value('D3')!, 8) // cached value is stored next to the formula
	assert bs.get_formula('D3')! == 'B3*C3'
}

fn test_evaluate_adhoc_formula() {
	mut wb := calc_workbook()!
	v := wb.evaluate_formula('Sheet1', 'G1', 'SUMIF(B2:B4,">3",D2:D4)')!
	assert approx(v, 10.5)
	w := wb.evaluate_formula('Sheet1', 'G1', 'IFERROR(VLOOKUP("pear",A2:D4,4,FALSE),"?")')!
	assert approx(w, 8)
	x := wb.evaluate_formula('Sheet1', 'G1', 'TEXT(D6,"0.00")&" total"')!
	assert x == CellValue('15.00 total')
}

fn test_circular_references_do_not_hang() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_formula('A1', 'B1+1')!
	ws.set_formula('B1', 'A1+1')!
	ws.set_formula('C1', 'C1')!
	v := wb.evaluate('Sheet1', 'A1')!
	assert v == CellValue(CellError.circular)
	w := wb.evaluate('Sheet1', 'C1')!
	assert w == CellValue(CellError.circular)
}

fn test_error_values_flow_through() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_formula('A1', '1/0')!
	ws.set_formula('A2', 'A1+1')!
	ws.set_formula('A3', 'IFERROR(A2,-1)')!
	ws.set_formula('A4', 'MATCH(9,B1:B3,0)')!
	assert wb.evaluate('Sheet1', 'A2')! == CellValue(CellError.div0)
	assert approx(wb.evaluate('Sheet1', 'A3')!, -1)
	assert wb.evaluate('Sheet1', 'A4')! == CellValue(CellError.na)
	assert wb.calc_cell_value('Sheet1', 'A2')! == '#DIV/0!'
}

fn test_dates_use_the_workbook_epoch() {
	mut wb := new_workbook()
	wb.date1904 = true
	mut ws := wb.sheet('Sheet1')!
	ws.set_formula('A1', 'DATE(2024,2,29)')!
	ws.set_formula('A2', 'YEAR(A1)')!
	assert approx(wb.evaluate('Sheet1', 'A1')!, 45351 - 1462)
	assert approx(wb.evaluate('Sheet1', 'A2')!, 2024)
}

fn test_array_formula_fills_its_range() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	for i in 1 .. 4 {
		ws.set_value('A${i}', i * 10)!
	}
	ws.set_array_formula('B1:B3', 'A1:A3*2')!
	wb.calculate()!
	assert approx(ws.get_value('B1')!, 20)
	assert approx(ws.get_value('B2')!, 40)
	assert approx(ws.get_value('B3')!, 60)
}

fn test_structured_table_references() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_row_at('A1', ['Name', 'Qty', 'Price', 'Total'])!
	ws.add_row('a', 2, 5)!
	ws.add_row('b', 3, 7)!
	ws.add_row('c', 4, 9)!
	ws.add_table(Table{ ref: 'A1:D4', name: 'Sales' })!
	ws.set_formula('E1', 'SUM(Sales[Qty])')!
	ws.set_formula('E2', 'SUMPRODUCT(Sales[Qty],Sales[Price])')!
	ws.set_formula('E3', 'ROWS(Sales[#All])*10+COLUMNS(Sales[#All])')!
	ws.set_formula('D2', '[@Qty]*[@Price]')!
	ws.set_formula('D3', 'Sales[[#This Row],[Qty]]*2')!
	assert approx(wb.evaluate('Sheet1', 'E1')!, 9)
	assert approx(wb.evaluate('Sheet1', 'E2')!, 2 * 5 + 3 * 7 + 4 * 9)
	assert approx(wb.evaluate('Sheet1', 'E3')!, 44)
	assert approx(wb.evaluate('Sheet1', 'D2')!, 10)
	assert approx(wb.evaluate('Sheet1', 'D3')!, 6)
}

fn test_rename_sheet_rewrites_formulas() {
	mut wb := calc_workbook()!
	wb.rename_sheet('Sheet2', 'Rates & Co')!
	ws := wb.sheet('Sheet1')!
	assert wb.defined_name('Rate', '')? == "'Rates & Co'!\$A\$1"
	assert approx(wb.evaluate('Sheet1', 'E1')!, 7.5)
	s2 := wb.sheet('Rates & Co')!
	assert s2.get_formula('A2')! == 'Sheet1!D6+A1'
	_ = ws
}
