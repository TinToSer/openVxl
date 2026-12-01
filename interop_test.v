module openvxl

import os
import time

// Builds a feature rich workbook.  When OPENVXL_TEST_OUT is set the file is
// written there so scripts can open it with openpyxl / excelize.
fn build_demo() !&Workbook {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_value('A1', 'Name')!
	ws.set_value('B1', 'Qty')!
	ws.set_value('C1', 'Price')!
	ws.set_value('D1', 'Total')!
	items := [['Apple', '3', '1.25'], ['Banana', '12', '0.5'],
		['Cherry', '100', '12.75']]
	for i, it in items {
		r := i + 2
		ws.set_value('A${r}', it[0])!
		ws.set_value('B${r}', it[1].int())!
		ws.set_value('C${r}', it[2].f64())!
		ws.set_formula('D${r}', 'B${r}*C${r}')!
	}
	ws.set_value('A6', 'Done?')!
	ws.set_value('B6', true)!
	ws.set_value('A7', '=== literal text ===')! // starts with = -> treated as a formula by design
	ws.set_text(8, 1, '=== really text ===')!
	ws.set_value('A9', time.Time{ year: 2024, month: 2, day: 29, hour: 13, minute: 30 })!
	ws.set_value('A10', 'a & b < c "q" é中')!
	// styles
	hdr := wb.new_style(Style{
		font:      Font{
			bold:  true
			color: rgb('FFFFFF')
		}
		fill:      solid_fill('4472C4')
		alignment: Alignment{
			horizontal: 'center'
		}
		border:    box_border('thin', '000000')
	})
	ws.apply_style_id('A1:D1', hdr)!
	money := wb.new_style(Style{ num_fmt: '$#,##0.00' })
	ws.apply_style_id('C2:D4', money)!
	pct := wb.new_style(Style{
		num_fmt: '0.0%'
		font:    Font{
			italic: true
		}
	})
	ws.set_style_id('B6', pct)!
	// layout
	ws.merge_cells('A12:C12')!
	ws.set_value('A12', 'merged title')!
	ws.set_col_width('A:A', 18)!
	ws.set_col_width('B:D', 11.5)!
	ws.set_row_height(1, 24)!
	ws.freeze_panes('A2')!
	ws.set_tab_color('FF0000')
	// features
	ws.set_hyperlink('A2', 'https://example.com/apple?a=1&b=2', false, 'Apple', 'open site')!
	ws.set_hyperlink('A3', 'Sheet2!A1', true, '', '')!
	ws.add_comment('B2', 'Tester', 'Check this quantity')!
	ws.add_data_validation(list_validation('B2:B4', ['1', '2', '3']))!
	ws.add_conditional_format('D2:D4', [
		cf_cell_is('greaterThan', ['10'], Style{
			fill: solid_fill('FFC7CE')
			font: Font{
				color: rgb('9C0006')
			}
		}),
		cf_color_scale(['F8696B', 'FFEB84', '63BE7B']),
	])!
	ws.set_print_area('A1:D10')
	ws.set_page_setup('landscape', 9, 0)
	ws.set_header_footer('&CReport', '&C&P of &N')
	wb.set_defined_name('TaxRate', 'Sheet1!$C$2', '')!
	wb.set_defined_name('Local', 'Sheet1!$A$1', 'Sheet1')!
	mut s2 := wb.create_sheet('Sheet2')!
	s2.add_row('id', 'name')!
	s2.add_row(1, 'x')!
	s2.add_row(2, 'y')!
	s2.add_row(3, 'z')!
	s2.add_table(Table{ ref: 'A1:B4', name: 'People', style_name: 'TableStyleMedium2' })!
	s2.protect('secret', SheetProtection{ format_cells: true })
	mut s3 := wb.create_sheet('Q&A sheet')!
	s3.set_value('A1', 'in a quoted-name sheet')!
	s3.set_auto_filter('A1:A1')!
	wb.props.title = 'Demo "title"'
	wb.props.creator = 'openVxl'
	return wb
}

fn test_build_demo_and_write() {
	mut wb := build_demo()!
	data := wb.to_bytes()!
	assert data.len > 2000
	out := os.getenv('OPENVXL_TEST_OUT')
	if out != '' {
		os.write_file_array(os.join_path(out, 'demo.xlsx'), data)!
	}
}

fn test_roundtrip_demo() {
	mut wb := build_demo()!
	data := wb.to_bytes()!
	back := open_bytes(data, OpenOptions{})!
	assert back.sheet_names() == ['Sheet1', 'Sheet2', 'Q&A sheet']
	ws := back.sheet('Sheet1')!
	assert ws.get_value('A1')! == CellValue('Name')
	assert ws.get_formula('D2')! == 'B2*C2'
	assert ws.merged_ranges() == ['A12:C12']
	assert ws.frozen_cell() == 'A2'
}

fn test_read_only_matches_full_reader_on_demo() {
	mut wb := build_demo()!
	data := wb.to_bytes()!
	full := open_bytes(data, OpenOptions{})!
	mut ro := open_read_only_bytes(data, OpenOptions{})!
	assert ro.sheet_names == full.sheet_names()
	mut it := ro.rows('Sheet1')!
	fs := full.sheet('Sheet1')!
	for {
		row := it.next() or { break }
		for c in row.cells {
			want := fs.get(row.index, c.col)
			assert c.value == want, 'cell ${row.index},${c.col}: ${c.value} vs ${want}'
		}
	}
	assert it.error() == ''
}
