// dump prints every cell of a workbook in a stable text format.  The same
// format is produced by scripts/dump.py (openpyxl) so the two readers can be
// diffed against each other.
//
//   v -path "@vlib|@vmodules|D:/Work" run examples/dump.v book.xlsx
module main

import os
import time
import openvxl
import openvxl.xdate

fn render(v openvxl.CellValue) string {
	return match v {
		openvxl.Empty {
			''
		}
		string {
			"'${v}'"
		}
		int {
			'${v}'
		}
		i64 {
			'${v}'
		}
		f64 {
			openvxl.num_to_str(v)
		}
		bool {
			if v {
				'True'
			} else {
				'False'
			}
		}
		openvxl.CellError {
			v.str()
		}
		xdate.DateTime {
			'dt:${v.year:04}-${v.month:02}-${v.day:02}T${v.hour:02}:${v.minute:02}:${v.second:02}'
		}
		time.Time {
			'time'
		}
		openvxl.RichText {
			"'${v.plain()}'"
		}
	}
}

fn main() {
	if os.args.len < 2 {
		eprintln('usage: dump file.xlsx')
		exit(2)
	}
	wb := openvxl.open(os.args[1]) or {
		eprintln('ERROR: ${err}')
		exit(1)
	}
	println('SHEETS ${wb.sheet_names()}')
	for ws in wb.sheets {
		if ws.opaque {
			println('SHEET ${ws.name} (opaque)')
			continue
		}
		println('SHEET ${ws.name}')
		for rn in ws.sorted_rows() {
			r := ws.rows[rn] or { continue }
			for c in r.cells {
				if c.value is openvxl.Empty && c.formula == '' {
					continue
				}
				code := wb.styles.number_format(c.style)
				ref := '${openvxl.col_letters(c.col)}${rn}'
				f := if c.formula != '' { '=${c.formula}' } else { '' }
				println('CELL ${ref} value=${render(c.value)} formula=${f} fmt=${code}')
			}
		}
		mut merges := ws.merged_ranges()
		merges.sort()
		println('MERGES ${merges}')
	}
}
