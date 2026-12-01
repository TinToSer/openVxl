module openvxl

import openvxl.formula

// num_is compares a cell with a number regardless of the integer/float variant.
fn num_is(ws &Worksheet, ref string, want f64) bool {
	v := ws.get_value(ref) or { return false }
	f := v.as_f64() or { return false }
	return f == want
}

fn ops_book() !&Workbook {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	for r in 1 .. 6 {
		ws.set_value('A${r}', r * 10)!
		ws.set_value('B${r}', 'row${r}')!
	}
	ws.set_formula('C1', 'SUM(A1:A5)')!
	ws.set_formula('C2', 'A3+A4')!
	ws.set_formula('C3', '$A$5*2')!
	ws.merge_cells('B2:B3')!
	ws.set_hyperlink('B4', 'https://example.com', false, '', '')!
	ws.add_comment('A5', 'me', 'note')!
	ws.add_data_validation(list_validation('A2:A4', ['1', '2']))!
	ws.set_auto_filter('A1:B5')!
	ws.set_row_height(4, 33)!
	mut s2 := wb.create_sheet('Other')!
	s2.set_formula('A1', 'Sheet1!A5+Sheet1!C1')!
	s2.set_formula('A2', 'SUM(Sheet1!A1:A5)')!
	wb.set_defined_name('Tail', 'Sheet1!$A$4:$A$5', '')!
	return wb
}

fn test_insert_rows_shifts_cells_and_references() {
	mut wb := ops_book()!
	mut ws := wb.sheet('Sheet1')!
	ws.insert_rows(3, 2)! // two rows before row 3
	assert num_is(ws, 'A2', 20)
	assert ws.get_value('A3')! == CellValue(Empty{})
	assert num_is(ws, 'A5', 30) // old row 3
	assert num_is(ws, 'A7', 50) // old row 5
	assert ws.get_formula('C1')! == 'SUM(A1:A7)' // range containing the insertion point grows
	assert ws.get_formula('C2')! == 'A5+A6' // C2 stays on row 2, its refs moved
	assert ws.get_formula('C5')! == '\$A\$7*2' // the row holding C3 moved to row 5
	assert ws.merged_ranges() == ['B2:B5'] // merge B2:B3 spans the new rows
	assert ws.row_height(6) == 33 // the row height travelled with its row
	assert ws.hyperlink('B6') != none
	assert ws.comment('A7') != none
	assert ws.validations[0].sqref == 'A2:A6'
	assert ws.auto_filter.ref == 'A1:B7'
	// formulas on other sheets and defined names follow
	other := wb.sheet('Other')!
	assert other.get_formula('A1')! == 'Sheet1!A7+Sheet1!C1'
	assert other.get_formula('A2')! == 'SUM(Sheet1!A1:A7)'
	assert wb.defined_name('Tail', '')? == 'Sheet1!\$A\$6:\$A\$7'
}

fn test_remove_rows_and_ref_errors() {
	mut wb := ops_book()!
	mut ws := wb.sheet('Sheet1')!
	ws.remove_rows(3, 1)! // delete row 3
	assert num_is(ws, 'A3', 40)
	assert num_is(ws, 'A4', 50)
	assert ws.get_formula('C1')! == 'SUM(A1:A4)'
	// C2 referenced A3 (deleted) and A4 (now A3)
	assert ws.get_formula('C2')! == '#REF!+A3'
	// the row that held C3 is gone with it; its neighbour keeps a valid formula
	assert ws.merged_ranges() == [] // B2:B3 shrank to a single cell, so the merge disappears
	other := wb.sheet('Other')!
	assert other.get_formula('A2')! == 'SUM(Sheet1!A1:A4)'
	assert wb.defined_name('Tail', '')? == 'Sheet1!\$A\$3:\$A\$4'
}

fn test_insert_and_remove_columns() {
	mut wb := ops_book()!
	mut ws := wb.sheet('Sheet1')!
	ws.set_col_width('B:B', 22)!
	ws.insert_cols(2, 1)! // blank column B, old B becomes C
	assert num_is(ws, 'A1', 10)
	assert ws.get_value('B1')! == CellValue(Empty{})
	assert ws.get_value('C1')! == CellValue('row1')
	assert ws.get_formula('D1')! == 'SUM(A1:A5)' // refs to column A are unaffected
	assert ws.col_width(3) == 22
	ws.remove_cols(2, 1)!
	assert ws.get_value('B1')! == CellValue('row1')
	assert ws.col_width(2) == 22
	ws.remove_cols(1, 1)! // delete column A; formulas that used it now point nowhere
	assert ws.get_value('A1')! == CellValue('row1')
	assert ws.get_formula('B1')!.contains('#REF!')
}

fn test_duplicate_row() {
	mut wb := ops_book()!
	mut ws := wb.sheet('Sheet1')!
	ws.duplicate_row(2)!
	assert ws.get_value('B2')! == CellValue('row2')
	assert ws.get_value('B3')! == CellValue('row2')
	assert ws.get_formula('C3')! == 'A5+A6' // C2's formula (A4+A5 after the insert) translated down one row
	assert num_is(ws, 'A4', 30)
}

fn test_move_range_with_and_without_translation() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_value('A1', 1)!
	ws.set_value('A2', 2)!
	ws.set_formula('B1', 'A1+A2')!
	ws.move_range('A1:B2', 3, 2, true)!
	assert ws.get_value('A1')! == CellValue(Empty{})
	assert num_is(ws, 'C4', 1)
	assert num_is(ws, 'C5', 2)
	assert ws.get_formula('D4')! == 'C4+C5' // relative references re-based
	ws.move_range('C4:D5', -3, -2, false)!
	assert ws.get_formula('B1')! == 'C4+C5' // moved verbatim
	ws.move_range('A1:A1', -1, 0, false) or { return }
	assert false, 'moving off the sheet must fail'
}

// span returns (-1, -1) when the interval was deleted entirely.
fn span(lo int, hi int, index int, delta int) (int, int) {
	a, b := formula.adjust_span(lo, hi, index, delta) or { return -1, -1 }
	return a, b
}

fn test_adjust_span_rules() {
	// insertion before, inside, after
	lo, hi := span(5, 10, 3, 2)
	assert lo == 7 && hi == 12
	lo2, hi2 := span(5, 10, 7, 2)
	assert lo2 == 5 && hi2 == 12
	lo3, hi3 := span(5, 10, 11, 2)
	assert lo3 == 5 && hi3 == 10
	// deletion overlapping the start / end / middle / everything
	a, b := span(5, 10, 3, -3) // deletes rows 3..5
	assert a == 3 && b == 7
	c, d := span(5, 10, 9, -4) // deletes rows 9..12
	assert c == 5 && d == 8
	e, f := span(5, 10, 6, -2) // deletes rows 6..7
	assert e == 5 && f == 8
	g, _ := span(5, 10, 4, -8) // 4..11 covers it all
	assert g == -1
}
