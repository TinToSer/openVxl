module openvxl

fn test_builtin_named_style_applies_its_formatting() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	good := wb.use_builtin_style('Good')!
	ws.set_value('A1', 'ok')!
	ws.set_style_id('A1', good)!
	st := ws.style('A1')!
	assert st.fill.fg.rgb == 'FFC6EFCE'
	assert st.font.color.rgb == 'FF006100'
	assert st.named_style == 'Good'
	// asking twice reuses the same style
	assert wb.use_builtin_style('Good')! == good
	pct := wb.use_builtin_style('Percent')!
	ws.set_value('B1', 0.25)!
	ws.set_style_id('B1', pct)!
	assert ws.display_ref('B1')! == '25%'
	wb.use_builtin_style('Nope') or { return }
	assert false
}

fn test_named_style_survives_save_and_load() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_value('A1', 'x')!
	ws.set_style_id('A1', wb.use_builtin_style('Heading 1')!)!
	back := open_bytes(wb.to_bytes()!, OpenOptions{})!
	bs := back.sheet('Sheet1')!
	st := bs.style('A1')!
	assert st.named_style == 'Heading 1'
	assert st.font.bold
	assert back.styles.named_styles.len == 2 // Normal + Heading 1
}

fn test_csv_roundtrip_and_quoting() {
	text := 'name,qty,note\r\n"Smith, J",3,"said ""hi""\nthere"\nplain,4.5,\n'
	recs := parse_csv(text, ',')
	assert recs.len == 3
	assert recs[1] == ['Smith, J', '3', 'said "hi"\nthere']
	assert recs[2] == ['plain', '4.5', '']
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.load_csv(text, ',', true)!
	assert ws.get_value('B2')!.as_f64()? == 3
	assert ws.get_value('B3')!.as_f64()? == 4.5
	assert ws.get_value('A2')! == CellValue('Smith, J')
	out := ws.to_csv(',')
	assert out == 'name,qty,note\n"Smith, J",3,"said ""hi""\nthere"\nplain,4.5,\n'
	assert parse_csv('a;b\n1;2', ';') == [['a', 'b'], ['1', '2']]
	assert parse_csv('', ',').len == 0
}

fn test_search_and_replace() {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.add_row('Apple pie', 3, 'apple')!
	ws.add_row('cherry', 'PIE chart')!
	assert ws.search('pie', false) == ['A1', 'B2']
	assert ws.search('pie', true) == ['A1']
	assert ws.search('3', false) == ['B1']
	assert ws.replace('pie', 'tart') == 1
	assert ws.get_value('A1')! == CellValue('Apple tart')
	assert ws.get_all().len == 2
}
