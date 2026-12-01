// quickstart: create a workbook, style it, add formulas, save, reopen and read it back.
//
//   v -path "@vlib|@vmodules|D:/Work" run examples/quickstart.v
module main

import openvxl

fn run() ! {
	mut wb := openvxl.new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.name = 'Sales'

	// values: strings, numbers and booleans convert implicitly
	ws.set_row_at('A1', ['Product', 'Units', 'Unit price', 'Revenue'])!
	ws.add_row('Widget', 120, 2.5)!
	ws.add_row('Gadget', 75, 11.0)!
	ws.add_row('Doohickey', 310, 0.99)!
	for r in 2 .. 5 {
		ws.set_formula('D${r}', 'B${r}*C${r}')! // formulas are plain text
	}
	ws.set_formula('D6', 'SUM(D2:D4)')!
	ws.set_value('C6', 'Total')!

	// styles: build one, get an id, apply it to a cell or a range
	header := wb.new_style(openvxl.Style{
		font:      openvxl.Font{
			bold:  true
			color: openvxl.rgb('FFFFFF')
		}
		fill:      openvxl.solid_fill('2F5597')
		alignment: openvxl.Alignment{
			horizontal: 'center'
		}
	})
	money := wb.new_style(openvxl.Style{
		num_fmt: '"$"#,##0.00'
	})
	ws.apply_style_id('A1:D1', header)!
	ws.apply_style_id('C2:D6', money)!

	// layout
	ws.set_col_width('A:A', 16)!
	ws.set_col_width('B:D', 12)!
	ws.freeze_panes('A2')!
	ws.set_hyperlink('A2', 'https://example.com/widget', false, 'Widget', 'Open the product page')!
	ws.add_comment('D6', 'Analyst', 'Total revenue for the quarter')!

	// formulas can be evaluated without Excel
	wb.calculate()!
	println('D6 = ${wb.calc_cell_value('Sales', 'D6')!}')
	wb.save('quickstart.xlsx')!
	println('saved quickstart.xlsx')

	// read it back
	back := openvxl.open('quickstart.xlsx')!
	s := back.sheet('Sales')!
	for row in s.rows_text() {
		println(row.join(' | '))
	}
	println('formula in D3: =${s.get_formula('D3')!}')
}

fn main() {
	run() or {
		eprintln('error: ${err}')
		exit(1)
	}
}
