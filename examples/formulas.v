// formulas: use the calculation engine and number formatting without Excel.
//
//   v -path "@vlib|@vmodules|D:/Work" run examples/formulas.v
module main

import openvxl
import openvxl.numfmt
import openvxl.formula

fn run() ! {
	mut wb := openvxl.new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.add_row('region', 'sales', 'target')!
	ws.add_row('north', 120, 100)!
	ws.add_row('south', 80, 100)!
	ws.add_row('east', 150, 120)!
	ws.set_formula('D2', 'IF(B2>=C2,"hit","miss")')!
	ws.set_formula('E1', 'SUMIF(A2:A4,"*th",B2:B4)')!
	ws.set_formula('E2', 'XLOOKUP("east",A2:A4,B2:B4)')!
	ws.set_formula('E3', 'TEXT(SUM(B2:B4)/SUM(C2:C4),"0.0%")')!
	ws.set_formula('E4', 'PMT(0.05/12,360,200000)')!

	for ref in ['D2', 'E1', 'E2', 'E3', 'E4'] {
		println('${ref}: =${ws.get_formula(ref)!}  ->  ${wb.calc_cell_value('Sheet1', ref)!}')
	}

	// ad-hoc evaluation
	v := wb.evaluate_formula('Sheet1', 'A1', 'DATE(2024,2,29)+30')!
	println('serial: ${v.str()}  formatted: ${numfmt.format_f64(v.as_f64() or { 0 },
		'dddd, mmmm d, yyyy')}')

	// the number format engine on its own
	for code in ['#,##0.00', '0.0%', '0.00E+00', '# ?/?', '[h]:mm:ss', '"$"#,##0;[Red]("$"#,##0)'] {
		println('${code:28}  ${numfmt.format_f64(1234.5678, code)}')
	}

	// the formula tools: translate (copy/paste semantics) and tokenise
	moved := formula.translate('=SUM(A1:B2)*$C$1', 3, 1)!
	println('translated: ${moved}')
	println('${formula.function_names().len} functions available')
}

fn main() {
	run() or {
		eprintln('error: ${err}')
		exit(1)
	}
}
