module openvxl

import time
import openvxl.coord
import openvxl.formula
import openvxl.numfmt
import openvxl.xdate

// CalcEngine evaluates the formulas of a workbook.  Results are memoised and
// circular references are reported as #CIRCULAR! instead of looping.
@[heap]
struct CalcEngine {
mut:
	wb       &Workbook
	ev       formula.Evaluator
	cache    map[string]formula.Value
	visiting map[string]bool
	cur_row  int
	cur_col  int
}

fn new_calc_engine(mut wb Workbook) &CalcEngine {
	mut e := &CalcEngine{
		wb: wb
		ev: formula.new_evaluator(&NullContext{})
	}
	e.ev.ctx = e
	e.ev.epoch = if wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
	return e
}

fn to_formula_value(v CellValue) formula.Value {
	return match v {
		Empty { formula.Blank{} }
		string { v }
		int { f64(v) }
		i64 { f64(v) }
		f64 { v }
		bool { v }
		CellError { formula.FErr{err_kind(v)} }
		xdate.DateTime { xdate.to_serial(v, .windows1900) }
		time.Time { xdate.to_serial(xdate.from_time(v), .windows1900) }
		RichText { v.plain() }
	}
}

fn err_kind(e CellError) formula.ErrKind {
	return match e {
		.null { .null }
		.div0 { .div0 }
		.value { .value }
		.ref { .ref }
		.name { .name }
		.num { .num }
		.na { .na }
		.getting_data { .na }
		.spill { .spill }
		.calc { .calc }
		.circular { .circular }
	}
}

fn cell_error_of(k formula.ErrKind) CellError {
	return match k {
		.null { .null }
		.div0 { .div0 }
		.value { .value }
		.ref { .ref }
		.name { .name }
		.num { .num }
		.na { .na }
		.spill { .spill }
		.calc { .calc }
		.circular { .circular }
	}
}

// from_formula_value converts an evaluation result into a storable value.
fn from_formula_value(v formula.Value) CellValue {
	return match v {
		formula.Blank {
			CellValue(f64(0))
		}
		f64 {
			CellValue(v)
		}
		string {
			CellValue(v)
		}
		bool {
			CellValue(v)
		}
		formula.FErr {
			CellValue(cell_error_of(v.kind))
		}
		formula.Array {
			if v.data.len > 0 {
				from_formula_value(v.data[0])
			} else {
				CellValue(f64(0))
			}
		}
		formula.RangeRef {
			CellValue(CellError.value)
		}
	}
}

fn (e &CalcEngine) key(sheet string, row int, col int) string {
	return '${sheet.to_lower()}|${row}|${col}'
}

// NullContext is the placeholder context an evaluator holds before it is wired to a workbook.
struct NullContext {}

fn (mut n NullContext) cell(_ string, _ int, _ int) formula.Value {
	return formula.Blank{}
}

fn (mut n NullContext) used_range(_ string) (int, int) {
	return 0, 0
}

fn (mut n NullContext) sheet_exists(_ string) bool {
	return false
}

fn (mut n NullContext) resolve_name(_ string, _ string) ?string {
	return none
}

// ---------------------------------------------------------------- formula.Context

pub fn (mut e CalcEngine) cell(sheet string, row int, col int) formula.Value {
	ws := e.wb.sheet(sheet) or { return formula.FErr{.ref} }
	c := ws.cell(row, col) or { return formula.Blank{} }
	if c.formula == '' {
		return to_formula_value(c.value)
	}
	key := e.key(ws.name, row, col)
	if cached_v := e.cache[key] {
		return cached_v
	}
	if e.visiting[key] {
		return formula.FErr{.circular}
	}
	e.visiting[key] = true
	// the evaluator is re-entered for referenced formula cells: keep its position
	saved_sheet := e.ev.sheet
	saved_row := e.ev.row
	saved_col := e.ev.col
	saved_cur_row := e.cur_row
	saved_cur_col := e.cur_col
	e.cur_row = row
	e.cur_col = col
	mut res := formula.Value(formula.Blank{})
	if c.fkind == .array && c.fref != '' {
		res = e.ev.calc_array(c.formula, ws.name, row, col)
	} else if c.fkind == .data_table {
		res = to_formula_value(c.value)
	} else {
		res = e.ev.calc(c.formula, ws.name, row, col)
	}
	e.ev.sheet = saved_sheet
	e.ev.row = saved_row
	e.ev.col = saved_col
	e.cur_row = saved_cur_row
	e.cur_col = saved_cur_col
	e.visiting.delete(key)
	// formulas that evaluate to blank show 0, arrays are reduced to their first element
	mut cached := res
	if res is formula.Blank {
		cached = f64(0)
	} else if res is formula.Array {
		cached = if res.data.len > 0 { res.data[0] } else { formula.Value(f64(0)) }
	}
	e.cache[key] = cached
	if res is formula.Array && c.fkind == .array {
		e.spill_array(ws.name, c.fref, res)
	}
	return cached
}

// spill_array memoises the other cells of an array formula's range.
fn (mut e CalcEngine) spill_array(sheet string, fref string, a formula.Array) {
	r := coord.parse_range(fref) or { return }
	for i in 0 .. r.rows() {
		for j in 0 .. r.cols() {
			if i == 0 && j == 0 {
				continue
			}
			if i < a.rows && j < a.cols {
				e.cache[e.key(sheet, r.min_row + i, r.min_col + j)] = a.data[i * a.cols + j]
			} else if a.rows == 1 && a.cols == 1 {
				e.cache[e.key(sheet, r.min_row + i, r.min_col + j)] = a.data[0]
			} else {
				e.cache[e.key(sheet, r.min_row + i, r.min_col + j)] = formula.FErr{.na}
			}
		}
	}
}

pub fn (mut e CalcEngine) used_range(sheet string) (int, int) {
	ws := e.wb.sheet(sheet) or { return 0, 0 }
	return ws.max_row(), ws.max_col()
}

pub fn (mut e CalcEngine) sheet_exists(name string) bool {
	return e.wb.sheet_index(name) >= 0
}

pub fn (mut e CalcEngine) resolve_name(name string, sheet string) ?string {
	// structured reference: Table1[Col], Table1[[#This Row],[Col]], [@Col]
	if name.contains('[') {
		return e.resolve_table_ref(name, sheet)
	}
	local := e.wb.sheet_index(sheet)
	for dn in e.wb.defined_names {
		if dn.name.to_lower() == name.to_lower() && dn.local_sheet == local && local >= 0 {
			return dn.value
		}
	}
	for dn in e.wb.defined_names {
		if dn.name.to_lower() == name.to_lower() && dn.local_sheet < 0 {
			return dn.value
		}
	}
	return none
}

fn (mut e CalcEngine) resolve_table_ref(name string, sheet string) ?string {
	br := name.index_u8(`[`)
	mut tname := name[..br]
	spec := name[br..]
	mut table := Table{}
	mut tsheet := ''
	mut found := false
	for s in e.wb.sheets {
		for t in s.tables {
			if tname == '' {
				// [@Col] inside a table: use the table that contains the current cell
				r := coord.parse_range(t.ref) or { continue }
				if s.name == sheet && r.contains(e.cur_col, e.cur_row) {
					table = t
					tsheet = s.name
					found = true
				}
			} else if t.name.to_lower() == tname.to_lower()
				|| t.display_name.to_lower() == tname.to_lower() {
				table = t
				tsheet = s.name
				found = true
			}
		}
	}
	if !found {
		return none
	}
	r := coord.parse_range(table.ref) or { return none }
	header := if table.show_header_row { 1 } else { 0 }
	totals := if table.totals_row { 1 } else { 0 }
	data_top := r.min_row + header
	data_bottom := r.max_row - totals
	// split the spec into items: [a],[b] or a plain [Col]
	mut items := []string{}
	mut inner := spec
	if inner.starts_with('[') && inner.ends_with(']') {
		inner = inner[1..inner.len - 1]
	}
	if inner.starts_with('@') {
		items << '#This Row'
		col := inner[1..].trim('[]')
		if col != '' {
			items << col
		}
	} else {
		for part in inner.split(',') {
			items << part.trim_space().trim('[]')
		}
	}
	mut area := '#Data'
	mut cols := []string{}
	for it in items {
		if it.starts_with('#') {
			area = it
		} else if it != '' {
			cols << it
		}
	}
	mut col_lo := r.min_col
	mut col_hi := r.max_col
	if cols.len > 0 {
		// "Col1]:[Col3" style ranges arrive as "Col1:Col3" once the brackets are trimmed
		names := if cols[0].contains(':') {
			cols[0].split(':').map(it.trim('[]'))
		} else {
			cols.clone()
		}
		mut lo_idx := -1
		mut hi_idx := -1
		tws := e.wb.sheet(tsheet) or { return none }
		for i, cname in table_column_names(tws, table, r) {
			if cname.to_lower() == names[0].to_lower() {
				lo_idx = i
			}
			if cname.to_lower() == names[names.len - 1].to_lower() {
				hi_idx = i
			}
		}
		if lo_idx < 0 || hi_idx < 0 {
			return none
		}
		col_lo = r.min_col + lo_idx
		col_hi = r.min_col + hi_idx
	}
	mut top := data_top
	mut bottom := data_bottom
	match area.to_lower() {
		'#all' {
			top = r.min_row
			bottom = r.max_row
		}
		'#headers' {
			top = r.min_row
			bottom = r.min_row
		}
		'#totals' {
			top = r.max_row
			bottom = r.max_row
		}
		'#this row' {
			if e.cur_row < data_top || e.cur_row > data_bottom {
				return none
			}
			top = e.cur_row
			bottom = e.cur_row
		}
		else {}
	}

	rng := coord.Range{col_lo, top, col_hi, bottom}
	return '${coord.quote_sheet_name(tsheet)}!${rng.abs_str()}'
}

// ---------------------------------------------------------------- public API

// evaluate_formula evaluates formula text in the context of a cell without storing anything.
pub fn (mut wb Workbook) evaluate_formula(sheet string, ref string, formula_text string) !CellValue {
	row, col := parse_ref(ref)!
	wb.sheet(sheet)!
	mut e := new_calc_engine(mut wb)
	e.cur_row = row
	e.cur_col = col
	v := e.ev.calc(formula_text, sheet, row, col)
	return from_formula_value(v)
}

// evaluate returns the calculated value of a cell: the result of its formula
// (computed now, recursively) or its stored value.
pub fn (mut wb Workbook) evaluate(sheet string, ref string) !CellValue {
	row, col := parse_ref(ref)!
	ws := wb.sheet(sheet)!
	c := ws.cell(row, col) or { return CellValue(Empty{}) }
	if c.formula == '' {
		return c.value
	}
	mut e := new_calc_engine(mut wb)
	v := e.cell(ws.name, row, col)
	return from_formula_value(v)
}

// calc_cell_value is excelize's CalcCellValue: the calculated result of a cell
// rendered through its number format.
pub fn (mut wb Workbook) calc_cell_value(sheet string, ref string) !string {
	v := wb.evaluate(sheet, ref)!
	row, col := parse_ref(ref)!
	ws := wb.sheet(sheet)!
	style := ws.cell_style_rc(row, col)
	code := wb.styles.number_format(style)
	mut f := numfmt.new_formatter(ws.epoch())
	return match v {
		Empty {
			''
		}
		string {
			f.format_text(v, code)
		}
		f64 {
			f.format_f64(v, code)
		}
		int {
			f.format_f64(f64(v), code)
		}
		i64 {
			f.format_f64(f64(v), code)
		}
		bool {
			if v {
				'TRUE'
			} else {
				'FALSE'
			}
		}
		CellError {
			v.str()
		}
		else {
			v.str()
		}
	}
}

struct CalcResult {
	sheet int
	row   int
	col   int
	value CellValue
}

// calculate recomputes every formula in the workbook and stores the results
// as the cells' cached values (so readers that do not calculate, such as
// pandas or openpyxl with data_only=True, see numbers).
pub fn (mut wb Workbook) calculate() ! {
	mut e := new_calc_engine(mut wb)
	mut results := []CalcResult{}
	for si, ws in wb.sheets {
		if ws.opaque {
			continue
		}
		for rn in ws.sorted_rows() {
			r := ws.rows[rn] or { continue }
			for c in r.cells {
				if c.formula == '' || c.fkind == .data_table {
					continue
				}
				v := e.cell(ws.name, rn, c.col)
				results << CalcResult{si, rn, c.col, from_formula_value(v)}
				if c.fkind == .array && c.fref != '' {
					rng := coord.parse_range(c.fref) or { continue }
					for i in 0 .. rng.rows() {
						for j in 0 .. rng.cols() {
							if i == 0 && j == 0 {
								continue
							}
							cv := e.cache[e.key(ws.name, rng.min_row + i, rng.min_col + j)] or {
								continue
							}
							results << CalcResult{si, rng.min_row + i, rng.min_col + j, from_formula_value(cv)}
						}
					}
				}
			}
		}
	}
	for res in results {
		mut ws := wb.sheets[res.sheet]
		mut cell := ws.touch(res.row, res.col)
		cell.value = res.value
	}
}

// table_column_names returns the column names of a table, taking them from the
// header cells when the table has not been saved yet.
fn table_column_names(ws &Worksheet, t Table, r coord.Range) []string {
	if t.columns.len == r.cols() {
		mut out := []string{cap: t.columns.len}
		for c in t.columns {
			out << c.name
		}
		return out
	}
	mut out := []string{cap: r.cols()}
	for i in 0 .. r.cols() {
		v := ws.get(r.min_row, r.min_col + i)
		out << if v is Empty { 'Column${i + 1}' } else { v.str() }
	}
	return out
}
