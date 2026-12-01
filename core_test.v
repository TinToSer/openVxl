module openvxl

fn test_model_basics() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_value('A1', 'hello')!
	ws.set_value('B2', 42)!
	ws.set_value('C3', 3.5)!
	ws.set_value('D4', true)!
	ws.set_formula('E5', 'SUM(B2:C3)')!
	assert ws.get_value('A1')! as string == 'hello'
	assert ws.max_row() == 5
	assert ws.max_col() == 5
	assert ws.dimension() == 'A1:E5'
}
