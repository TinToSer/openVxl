// roundtrip opens a workbook and saves it again, exercising everything the
// reader keeps (and everything it deliberately preserves verbatim).
//
//   v -path "@vlib|@vmodules|D:/Work" run examples/roundtrip.v in.xlsx out.xlsx
module main

import os
import openvxl

fn main() {
	if os.args.len < 3 {
		eprintln('usage: roundtrip in.xlsx out.xlsx')
		exit(2)
	}
	mut wb := openvxl.open(os.args[1]) or {
		eprintln('open failed: ${err}')
		exit(1)
	}
	wb.save(os.args[2]) or {
		eprintln('save failed: ${err}')
		exit(1)
	}
	println('saved ${os.args[2]}')
}
