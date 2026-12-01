module openvxl

import math
import time
import openvxl.coord
import openvxl.formula
import openvxl.numfmt
import openvxl.xdate

// CalcEngine evaluates the formulas of a workbook.  Results are memoised and
// circular references are reported as #CIRCULAR! (or solved iteratively when
// wb.calc.iterate is true).
@[heap]
struct CalcEngine {
mut:
	wb        &Workbook
	ev        formula.Evaluator
	cache     map[string]formula.Value
	prev_vals map[string]formula.Value // previous iteration values when iterate == true
	spills    map[string]formula.Array // dynamic array spill results keyed by anchor cell key
	visiting  map[string]bool
	cur_row   int
	cur_col   int
	iterate   bool
}

fn new_calc_engine(mut wb Workbook) &CalcEngine {
	mut e := &CalcEngine{
		wb:      wb
		ev:      formula.new_evaluator(&NullContext{})
		iterate: wb.calc.iterate
	}
	e.ev.ctx = e
	e.ev.epoch = if wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
	e.ev.sheet_names = wb.sheet_names()
	wb_ref := wb
	e.ev.formula_lookup = fn [wb_ref] (sheet string, row int, col int) string {
		ws := wb_ref.sheet(sheet) or { return '' }
		c := ws.cell(row, col) or { return '' }
		return c.formula
	}
	for name, spec in wb.custom_funcs {
		e.ev.funcs[name] = spec
	}
	return e
}

fn to_formula_value(v CellValue, epoch xdate.Epoch) formula.Value {
	return match v {
		Empty { formula.Blank{} }
		string { v }
		int { f64(v) }
		i64 { f64(v) }
		f64 { v }
		bool { v }
		CellError { formula.FErr{err_kind(v)} }
		xdate.DateTime { xdate.to_serial(v, epoch) }
		time.Time { xdate.to_serial(xdate.from_time(v), epoch) }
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
		formula.Blank, formula.Omitted {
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
		formula.LambdaVal {
			CellValue(CellError.calc)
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
	key := e.key(ws.name, row, col)
	c := ws.cell(row, col) or {
		if spilled := e.cache[key] {
			return spilled
		}
		return formula.Blank{}
	}
	if c.formula == '' {
		if spilled := e.cache[key] {
			return spilled
		}
		return to_formula_value(c.value, e.ev.epoch)
	}
	if cached_v := e.cache[key] {
		return cached_v
	}
	if e.visiting[key] {
		if e.iterate {
			return e.prev_vals[key] or { formula.Value(f64(0)) }
		}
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
	if c.fkind == .data_table {
		res = to_formula_value(c.value, e.ev.epoch)
	} else {
		// Evaluate preserving array results so both CSE and Excel 365 dynamic
		// arrays can spill cleanly.
		res = e.ev.calc_array(c.formula, ws.name, row, col)
	}
	e.ev.sheet = saved_sheet
	e.ev.row = saved_row
	e.ev.col = saved_col
	e.cur_row = saved_cur_row
	e.cur_col = saved_cur_col
	e.visiting.delete(key)
	// formulas that evaluate to blank show 0, arrays reduce to their top-left element
	// in the anchor cell while spilling the rest
	mut cached := res
	if res is formula.Blank {
		cached = f64(0)
	} else if res is formula.Array {
		if c.fkind == .array && c.fref != '' {
			cached = if res.data.len > 0 { res.data[0] } else { formula.Value(f64(0)) }
			e.spill_array(ws.name, c.fref, res)
		} else if res.rows > 1 || res.cols > 1 {
			// Dynamic array formula: check for spill collisions with non-empty cells
			if e.check_spill_clear(ws, row, col, res.rows, res.cols) {
				cached = if res.data.len > 0 { res.data[0] } else { formula.Value(f64(0)) }
				e.spills[key] = res
				for i in 0 .. res.rows {
					for j in 0 .. res.cols {
						if i == 0 && j == 0 {
							continue
						}
						e.cache[e.key(ws.name, row + i, col + j)] = res.get(i, j)
					}
				}
			} else {
				cached = formula.FErr{.spill}
			}
		} else {
			cached = if res.data.len > 0 { res.data[0] } else { formula.Value(f64(0)) }
		}
	}
	e.cache[key] = cached
	return cached
}

fn (e &CalcEngine) check_spill_clear(ws &Worksheet, row int, col int, rows int, cols int) bool {
	if row + rows - 1 > coord.max_rows || col + cols - 1 > coord.max_cols {
		return false
	}
	for i in 0 .. rows {
		for j in 0 .. cols {
			if i == 0 && j == 0 {
				continue
			}
			if c := ws.cell(row + i, col + j) {
				if c.formula != '' || !c.value.is_empty() {
					return false
				}
			}
		}
	}
	return true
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
// Dynamic array formulas automatically spill into adjacent empty cells (or
// report #SPILL! when obstructed).  When wb.calc.iterate is true, circular
// references are resolved iteratively up to wb.calc.iterate_count steps.
pub fn (mut wb Workbook) calculate() ! {
	max_iters := if wb.calc.iterate {
		if wb.calc.iterate_count > 0 { wb.calc.iterate_count } else { 100 }
	} else {
		1
	}
	delta_tol := if wb.calc.iterate_delta > 0 { wb.calc.iterate_delta } else { 0.001 }
	mut prev := map[string]formula.Value{}
	mut last_engine := new_calc_engine(mut wb)
	for iter in 0 .. max_iters {
		mut e := new_calc_engine(mut wb)
		e.prev_vals = prev.clone()
		for _, ws in wb.sheets {
			if ws.opaque {
				continue
			}
			for rn in ws.sorted_rows() {
				r := ws.rows[rn] or { continue }
				for c in r.cells {
					if c.formula == '' || c.fkind == .data_table {
						continue
					}
					e.cell(ws.name, rn, c.col)
				}
			}
		}
		last_engine = e
		if !wb.calc.iterate {
			break
		}
		// Check convergence
		mut max_diff := 0.0
		for k, v in e.cache {
			if v is f64 {
				old_v := prev[k] or { formula.Value(f64(0)) }
				old_f := if old_v is f64 { old_v } else { 0.0 }
				d := math.abs(v - old_f)
				if d > max_diff {
					max_diff = d
				}
			}
		}
		prev = e.cache.clone()
		if iter > 0 && max_diff <= delta_tol {
			break
		}
	}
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
				key := last_engine.key(ws.name, rn, c.col)
				v := last_engine.cache[key] or { formula.Value(formula.Blank{}) }
				results << CalcResult{si, rn, c.col, from_formula_value(v)}
				if c.fkind == .array && c.fref != '' {
					rng := coord.parse_range(c.fref) or { continue }
					for i in 0 .. rng.rows() {
						for j in 0 .. rng.cols() {
							if i == 0 && j == 0 {
								continue
							}
							cv := last_engine.cache[last_engine.key(ws.name, rng.min_row + i,
								rng.min_col + j)] or { continue }
							results << CalcResult{si, rng.min_row + i, rng.min_col + j, from_formula_value(cv)}
						}
					}
				} else if spilled := last_engine.spills[key] {
					for i in 0 .. spilled.rows {
						for j in 0 .. spilled.cols {
							if i == 0 && j == 0 {
								continue
							}
							results << CalcResult{si, rn + i, c.col + j, from_formula_value(spilled.get(i,
								j))}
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

// ---------------------------------------------------------------- formula auditing

fn format_qualified_cell(sheet string, row int, col int) string {
	return '${coord.quote_sheet_name(sheet)}!${coord.cell_name(col, row)}'
}

fn (wb &Workbook) expand_dep_cells(owner string, dep formula.CellDep) []string {
	mut sheets := []string{}
	if dep.end_sheet != '' {
		i0 := wb.sheet_index(dep.sheet)
		i1 := wb.sheet_index(dep.end_sheet)
		if i0 >= 0 && i1 >= 0 {
			lo := if i0 < i1 { i0 } else { i1 }
			hi := if i0 < i1 { i1 } else { i0 }
			for si in lo .. hi + 1 {
				sheets << wb.sheets[si].name
			}
		}
	} else {
		s := if dep.sheet != '' { dep.sheet } else { owner }
		if ws := wb.sheet(s) {
			sheets << ws.name
		}
	}
	mut out := []string{}
	for sh in sheets {
		ws := wb.sheet(sh) or { continue }
		mut r := dep.range
		mr := ws.max_row()
		mc := ws.max_col()
		if r.is_whole_columns() {
			r.max_row = if mr < r.min_row { r.min_row } else { mr }
		}
		if r.is_whole_rows() {
			r.max_col = if mc < r.min_col { r.min_col } else { mc }
		}
		if r.size() > 100_000 {
			continue
		}
		for row in r.min_row .. r.max_row + 1 {
			for col in r.min_col .. r.max_col + 1 {
				out << format_qualified_cell(sh, row, col)
			}
		}
	}
	return out
}

// formula_precedents returns the direct cell references ("Sheet1!A1") that the
// formula in sheet!ref depends on (expanding defined names one level).
pub fn (wb &Workbook) formula_precedents(sheet string, ref string) ![]string {
	row, col := parse_ref(ref)!
	ws := wb.sheet(sheet)!
	c := ws.cell(row, col) or { return []string{} }
	if c.formula == '' {
		return []string{}
	}
	deps, names := formula.dependencies(c.formula)!
	mut seen := map[string]bool{}
	mut out := []string{}
	for d in deps {
		for k in wb.expand_dep_cells(ws.name, d) {
			if !seen[k] {
				seen[k] = true
				out << k
			}
		}
	}
	for nm in names {
		val := wb.defined_name(nm, ws.name) or { wb.defined_name(nm, '') or { continue } }
		ndeps, _ := formula.dependencies(val) or { continue }
		for d in ndeps {
			for k in wb.expand_dep_cells(ws.name, d) {
				if !seen[k] {
					seen[k] = true
					out << k
				}
			}
		}
	}
	return out
}

// formula_dependents returns every formula cell ("Sheet1!B2") in the workbook
// that directly references sheet!ref.
pub fn (wb &Workbook) formula_dependents(sheet string, ref string) ![]string {
	row, col := parse_ref(ref)!
	ws := wb.sheet(sheet)!
	target := format_qualified_cell(ws.name, row, col).to_lower()
	mut out := []string{}
	for s in wb.sheets {
		if s.opaque {
			continue
		}
		for rn in s.sorted_rows() {
			r := s.rows[rn] or { continue }
			for c in r.cells {
				if c.formula == '' {
					continue
				}
				precs := wb.formula_precedents(s.name, coord.cell_name(c.col, rn)) or { continue }
				for p in precs {
					if p.to_lower() == target {
						out << format_qualified_cell(s.name, rn, c.col)
						break
					}
				}
			}
		}
	}
	return out
}

// detect_cycles scans all formulas in the workbook and returns every circular
// dependency chain found (each chain is a list of "Sheet!Cell" coordinates).
pub fn (wb &Workbook) detect_cycles() [][]string {
	mut adj := map[string][]string{}
	mut nodes := []string{}
	for s in wb.sheets {
		if s.opaque {
			continue
		}
		for rn in s.sorted_rows() {
			r := s.rows[rn] or { continue }
			for c in r.cells {
				if c.formula == '' {
					continue
				}
				id := format_qualified_cell(s.name, rn, c.col)
				nodes << id
				adj[id] = wb.formula_precedents(s.name, coord.cell_name(c.col, rn)) or { []string{} }
			}
		}
	}
	// 0 = unvisited, 1 = on stack, 2 = finished
	mut state := map[string]int{}
	mut stack := []string{}
	mut cycles := [][]string{}
	for n in nodes {
		if state[n] == 0 {
			dfs_cycles(n, adj, mut state, mut stack, mut cycles)
		}
	}
	return cycles
}

fn dfs_cycles(u string, adj map[string][]string, mut state map[string]int, mut stack []string, mut cycles [][]string) {
	state[u] = 1
	stack << u
	for v in adj[u] or { []string{} } {
		if v !in adj {
			continue
		}
		st := state[v]
		if st == 1 {
			idx := stack.index(v)
			if idx >= 0 {
				mut cyc := stack[idx..].clone()
				cyc << v
				cycles << cyc
			}
		} else if st == 0 {
			dfs_cycles(v, adj, mut state, mut stack, mut cycles)
		}
	}
	stack.delete_last()
	state[u] = 2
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
