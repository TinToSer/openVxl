module formula

import openvxl.coord

// lookup_eq compares a lookup value with a candidate for exact matching.
fn lookup_eq(a Value, b Value, wildcard bool) bool {
	match a {
		f64 {
			if b is f64 {
				return a == b
			}
			return false
		}
		string {
			if b is string {
				if wildcard && (a.contains('*') || a.contains('?') || a.contains('~')) {
					return wildcard_match(a, b)
				}
				return a.to_lower() == b.to_lower()
			}
			return false
		}
		bool {
			if b is bool {
				return a == b
			}
			return false
		}
		Blank {
			return b is Blank
		}
		else {
			return false
		}
	}
}

fn same_kind(a Value, b Value) bool {
	return match a {
		f64 { b is f64 }
		string { b is string }
		bool { b is bool }
		else { false }
	}
}

// approx_index finds the position of the largest value <= key (ascending data)
// among comparable cells; -1 when none.
fn approx_index(key Value, cells []Value) int {
	mut best := -1
	for i, c in cells {
		if !same_kind(key, c) {
			continue
		}
		if compare(c, key) <= 0 {
			if best < 0 || compare(c, cells[best]) >= 0 {
				best = i
			}
		}
	}
	return best
}

fn fn_vlookup(mut ev Evaluator, args []Expr) !Value {
	key := ev.val(args[0])!
	tbl := ev.range_array(args[1])!
	col := int(ev.num(args[2])!)
	approx := ev.opt_bool(args, 3, true)!
	if col < 1 {
		return error('#VALUE!')
	}
	if col > tbl.cols {
		return error('#REF!')
	}
	mut first_col := []Value{cap: tbl.rows}
	for r in 0 .. tbl.rows {
		first_col << tbl.get(r, 0)
	}
	mut idx := -1
	if approx {
		idx = approx_index(key, first_col)
	} else {
		for i, c in first_col {
			if lookup_eq(key, c, true) {
				idx = i
				break
			}
		}
	}
	if idx < 0 {
		return error('#N/A')
	}
	return tbl.get(idx, col - 1)
}

fn fn_hlookup(mut ev Evaluator, args []Expr) !Value {
	key := ev.val(args[0])!
	tbl := ev.range_array(args[1])!
	row := int(ev.num(args[2])!)
	approx := ev.opt_bool(args, 3, true)!
	if row < 1 {
		return error('#VALUE!')
	}
	if row > tbl.rows {
		return error('#REF!')
	}
	mut first_row := []Value{cap: tbl.cols}
	for c in 0 .. tbl.cols {
		first_row << tbl.get(0, c)
	}
	mut idx := -1
	if approx {
		idx = approx_index(key, first_row)
	} else {
		for i, c in first_row {
			if lookup_eq(key, c, true) {
				idx = i
				break
			}
		}
	}
	if idx < 0 {
		return error('#N/A')
	}
	return tbl.get(row - 1, idx)
}

fn fn_lookup(mut ev Evaluator, args []Expr) !Value {
	key := ev.val(args[0])!
	vec := ev.range_array(args[1])!
	idx := approx_index(key, vec.data)
	if idx < 0 {
		return error('#N/A')
	}
	if args.len > 2 {
		res := ev.range_array(args[2])!
		if idx >= res.data.len {
			return error('#N/A')
		}
		return res.data[idx]
	}
	return vec.data[idx]
}

fn fn_match(mut ev Evaluator, args []Expr) !Value {
	key := ev.val(args[0])!
	arr := ev.range_array(args[1])!
	typ := int(ev.opt_num(args, 2, 1)!)
	cells := arr.data
	if typ == 0 {
		for i, c in cells {
			if lookup_eq(key, c, true) {
				return f64(i + 1)
			}
		}
		return error('#N/A')
	}
	if typ > 0 {
		idx := approx_index(key, cells)
		if idx < 0 {
			return error('#N/A')
		}
		return f64(idx + 1)
	}
	// -1: smallest value >= key (descending data)
	mut best := -1
	for i, c in cells {
		if !same_kind(key, c) {
			continue
		}
		if compare(c, key) >= 0 && (best < 0 || compare(c, cells[best]) <= 0) {
			best = i
		}
	}
	if best < 0 {
		return error('#N/A')
	}
	return f64(best + 1)
}

fn fn_index(mut ev Evaluator, args []Expr) !Value {
	v := ev.eval(args[0])
	row := int(ev.opt_num(args, 1, 0)!)
	mut col := int(ev.opt_num(args, 2, 0)!)
	if v is RangeRef {
		r := v.r
		// a single row / column vector: a lone index addresses that dimension
		mut rr := row
		if r.rows() == 1 && args.len == 2 {
			col = row
			rr = 0
		}
		if rr < 0 || col < 0 || rr > r.rows() || col > r.cols() {
			return error('#REF!')
		}
		mut sub := r
		if rr > 0 {
			sub.min_row = r.min_row + rr - 1
			sub.max_row = sub.min_row
		}
		if col > 0 {
			sub.min_col = r.min_col + col - 1
			sub.max_col = sub.min_col
		}
		return RangeRef{
			sheet: v.sheet
			r:     sub
		}
	}
	arr := ev.array_of(v)
	mut rr := row
	if arr.rows == 1 && args.len == 2 {
		col = row
		rr = 0
	}
	if rr < 0 || col < 0 || rr > arr.rows || col > arr.cols {
		return error('#REF!')
	}
	if rr > 0 && col > 0 {
		return arr.get(rr - 1, col - 1)
	}
	if rr > 0 {
		mut out := new_array(1, arr.cols)
		for c in 0 .. arr.cols {
			out.set(0, c, arr.get(rr - 1, c))
		}
		return out
	}
	if col > 0 {
		mut out := new_array(arr.rows, 1)
		for r in 0 .. arr.rows {
			out.set(r, 0, arr.get(r, col - 1))
		}
		return out
	}
	return arr
}

fn fn_choose(mut ev Evaluator, args []Expr) !Value {
	n := int(ev.num(args[0])!)
	if n < 1 || n >= args.len {
		return error('#VALUE!')
	}
	return ev.eval(args[n])
}

fn xmatch_index(key Value, cells []Value, mode int, search int) int {
	rev := search < 0
	mut best := -1
	for k in 0 .. cells.len {
		i := if rev { cells.len - 1 - k } else { k }
		c := cells[i]
		if mode == 0 || mode == 2 {
			if lookup_eq(key, c, mode == 2) {
				return i
			}
			continue
		}
		if !same_kind(key, c) {
			continue
		}
		cmp := compare(c, key)
		if cmp == 0 {
			return i
		}
		if mode == -1 && cmp < 0 && (best < 0 || compare(c, cells[best]) > 0) {
			best = i
		}
		if mode == 1 && cmp > 0 && (best < 0 || compare(c, cells[best]) < 0) {
			best = i
		}
	}
	return best
}

fn fn_xmatch(mut ev Evaluator, args []Expr) !Value {
	key := ev.val(args[0])!
	arr := ev.range_array(args[1])!
	mode := int(ev.opt_num(args, 2, 0)!)
	search := int(ev.opt_num(args, 3, 1)!)
	idx := xmatch_index(key, arr.data, mode, search)
	if idx < 0 {
		return error('#N/A')
	}
	return f64(idx + 1)
}

fn fn_xlookup(mut ev Evaluator, args []Expr) !Value {
	key := ev.val(args[0])!
	look := ev.range_array(args[1])!
	ret := ev.range_array(args[2])!
	mode := int(ev.opt_num(args, 4, 0)!)
	search := int(ev.opt_num(args, 5, 1)!)
	idx := xmatch_index(key, look.data, mode, search)
	if idx < 0 {
		if args.len > 3 && args[3] !is Missing {
			return ev.eval(args[3])
		}
		return error('#N/A')
	}
	if look.cols == 1 || (look.rows == 1 && ret.rows == 1) {
		if look.cols == 1 && look.rows > 1 {
			// vertical lookup: return the row of ret
			if idx >= ret.rows {
				return error('#VALUE!')
			}
			if ret.cols == 1 {
				return ret.get(idx, 0)
			}
			mut out := new_array(1, ret.cols)
			for c in 0 .. ret.cols {
				out.set(0, c, ret.get(idx, c))
			}
			return out
		}
		if idx >= ret.data.len {
			return error('#VALUE!')
		}
		return ret.data[idx]
	}
	// horizontal lookup: return the column of ret
	if idx >= ret.cols {
		return error('#VALUE!')
	}
	if ret.rows == 1 {
		return ret.get(0, idx)
	}
	mut out := new_array(ret.rows, 1)
	for r in 0 .. ret.rows {
		out.set(r, 0, ret.get(r, idx))
	}
	return out
}

fn fn_offset(mut ev Evaluator, args []Expr) !Value {
	base := ev.ref_arg(args[0])!
	dr := int(ev.num(args[1])!)
	dc := int(ev.num(args[2])!)
	h := if args.len > 3 && args[3] !is Missing { int(ev.num(args[3])!) } else { base.r.rows() }
	w := if args.len > 4 && args[4] !is Missing { int(ev.num(args[4])!) } else { base.r.cols() }
	if h < 1 || w < 1 {
		return error('#REF!')
	}
	nr := base.r.min_row + dr
	nc := base.r.min_col + dc
	if nr < 1 || nc < 1 || nr + h - 1 > coord.max_rows || nc + w - 1 > coord.max_cols {
		return error('#REF!')
	}
	return RangeRef{
		sheet: base.sheet
		r:     coord.Range{nc, nr, nc + w - 1, nr + h - 1}
	}
}

fn fn_indirect(mut ev Evaluator, args []Expr) !Value {
	text := ev.text(args[0])!
	a1 := ev.opt_bool(args, 1, true)!
	if !a1 {
		return error('#REF!')
	}
	mut rf := parse_reference(text) or {
		// maybe a defined name
		resolved := ev.ctx.resolve_name(text, ev.sheet) or { return error('#REF!') }
		return ev.eval(parse(resolved)!)
	}
	sheet := if rf.has_sheet { rf.sheet } else { ev.sheet }
	if !ev.ctx.sheet_exists(sheet) {
		return error('#REF!')
	}
	return RangeRef{
		sheet: sheet
		r:     rf.r
	}
}

fn fn_row(mut ev Evaluator, args []Expr) !Value {
	if args.len == 0 {
		return f64(ev.row)
	}
	v := ev.eval(args[0])
	if v is RangeRef {
		if v.r.rows() == 1 {
			return f64(v.r.min_row)
		}
		mut a := new_array(v.r.rows(), 1)
		for i in 0 .. v.r.rows() {
			a.set(i, 0, f64(v.r.min_row + i))
		}
		return a
	}
	return error('#VALUE!')
}

fn fn_column(mut ev Evaluator, args []Expr) !Value {
	if args.len == 0 {
		return f64(ev.col)
	}
	v := ev.eval(args[0])
	if v is RangeRef {
		if v.r.cols() == 1 {
			return f64(v.r.min_col)
		}
		mut a := new_array(1, v.r.cols())
		for i in 0 .. v.r.cols() {
			a.set(0, i, f64(v.r.min_col + i))
		}
		return a
	}
	return error('#VALUE!')
}

fn fn_rows(mut ev Evaluator, args []Expr) !Value {
	v := ev.eval(args[0])
	if v is RangeRef {
		return f64(v.r.rows())
	}
	return f64(ev.array_of(v).rows)
}

fn fn_columns(mut ev Evaluator, args []Expr) !Value {
	v := ev.eval(args[0])
	if v is RangeRef {
		return f64(v.r.cols())
	}
	return f64(ev.array_of(v).cols)
}

fn fn_address(mut ev Evaluator, args []Expr) !Value {
	row := int(ev.num(args[0])!)
	col := int(ev.num(args[1])!)
	abs := int(ev.opt_num(args, 2, 1)!)
	a1 := ev.opt_bool(args, 3, true)!
	sheet := if args.len > 4 && args[4] !is Missing { ev.text(args[4])! } else { '' }
	if row < 1 || col < 1 || row > coord.max_rows || col > coord.max_cols {
		return error('#VALUE!')
	}
	mut s := ''
	if a1 {
		cs := coord.col_name(col)
		s = match abs {
			1 { '\$${cs}\$${row}' }
			2 { '${cs}\$${row}' }
			3 { '\$${cs}${row}' }
			else { '${cs}${row}' }
		}
	} else {
		rs := match abs {
			1, 2 { 'R${row}' }
			else { 'R[${row}]' }
		}

		cs := match abs {
			1, 3 { 'C${col}' }
			else { 'C[${col}]' }
		}

		s = rs + cs
	}
	if sheet != '' {
		s = '${coord.quote_sheet_name(sheet)}!${s}'
	}
	return s
}

fn fn_transpose(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	mut out := new_array(a.cols, a.rows)
	for r in 0 .. a.rows {
		for c in 0 .. a.cols {
			out.set(c, r, a.get(r, c))
		}
	}
	return out
}

fn fn_sequence(mut ev Evaluator, args []Expr) !Value {
	rows := int(ev.num(args[0])!)
	cols := int(ev.opt_num(args, 1, 1)!)
	start := ev.opt_num(args, 2, 1)!
	step := ev.opt_num(args, 3, 1)!
	if rows < 1 || cols < 1 {
		return error('#VALUE!')
	}
	mut out := new_array(rows, cols)
	mut v := start
	for r in 0 .. rows {
		for c in 0 .. cols {
			out.set(r, c, v)
			v += step
		}
	}
	return out
}

fn fn_sort(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	idx := int(ev.opt_num(args, 1, 1)!)
	order := int(ev.opt_num(args, 2, 1)!)
	by_col := ev.opt_bool(args, 3, false)!
	n := if by_col { a.cols } else { a.rows }
	m := if by_col { a.rows } else { a.cols }
	if idx < 1 || idx > m {
		return error('#VALUE!')
	}
	mut order_idx := []int{len: n, init: index}
	order_idx.sort_with_compare(fn [a, idx, order, by_col] (x &int, y &int) int {
		vx := if by_col { a.get(idx - 1, *x) } else { a.get(*x, idx - 1) }
		vy := if by_col { a.get(idx - 1, *y) } else { a.get(*y, idx - 1) }
		c := compare(vx, vy)
		return if order < 0 { -c } else { c }
	})
	mut out := new_array(a.rows, a.cols)
	for k, src in order_idx {
		for j in 0 .. m {
			if by_col {
				out.set(j, k, a.get(j, src))
			} else {
				out.set(k, j, a.get(src, j))
			}
		}
	}
	return out
}

fn fn_unique(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	mut seen := map[string]bool{}
	mut keep := []int{}
	for r in 0 .. a.rows {
		mut key := ''
		for c in 0 .. a.cols {
			key += to_text(a.get(r, c)).to_lower() + '\x1f'
		}
		if key !in seen {
			seen[key] = true
			keep << r
		}
	}
	mut out := new_array(keep.len, a.cols)
	for i, r in keep {
		for c in 0 .. a.cols {
			out.set(i, c, a.get(r, c))
		}
	}
	return out
}

fn fn_filter(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	inc := ev.range_array(args[1])!
	mut keep := []int{}
	if inc.rows == a.rows && inc.cols == 1 {
		for r in 0 .. a.rows {
			if to_bool(inc.get(r, 0)) or { false } {
				keep << r
			}
		}
		if keep.len == 0 {
			if args.len > 2 {
				return ev.eval(args[2])
			}
			return error('#CALC!')
		}
		mut out := new_array(keep.len, a.cols)
		for i, r in keep {
			for c in 0 .. a.cols {
				out.set(i, c, a.get(r, c))
			}
		}
		return out
	}
	if inc.rows == 1 && inc.cols == a.cols {
		for c in 0 .. a.cols {
			if to_bool(inc.get(0, c)) or { false } {
				keep << c
			}
		}
		if keep.len == 0 {
			if args.len > 2 {
				return ev.eval(args[2])
			}
			return error('#CALC!')
		}
		mut out := new_array(a.rows, keep.len)
		for i, c in keep {
			for r in 0 .. a.rows {
				out.set(r, i, a.get(r, c))
			}
		}
		return out
	}
	return error('#VALUE!')
}

fn fn_hyperlink(mut ev Evaluator, args []Expr) !Value {
	if args.len > 1 {
		return ev.eval(args[1])
	}
	return ev.eval(args[0])
}

fn fn_areas(mut _ev Evaluator, _args []Expr) !Value {
	return Value(f64(1))
}

fn reg_lookup(mut m map[string]FnSpec) {
	reg(mut m, 'VLOOKUP', 3, 4, fn_vlookup)
	reg(mut m, 'HLOOKUP', 3, 4, fn_hlookup)
	reg(mut m, 'LOOKUP', 2, 3, fn_lookup)
	reg(mut m, 'MATCH', 2, 3, fn_match)
	reg(mut m, 'XMATCH', 2, 4, fn_xmatch)
	reg(mut m, 'XLOOKUP', 3, 6, fn_xlookup)
	reg(mut m, 'INDEX', 1, 3, fn_index)
	reg(mut m, 'CHOOSE', 2, -1, fn_choose)
	reg(mut m, 'OFFSET', 3, 5, fn_offset)
	reg(mut m, 'INDIRECT', 1, 2, fn_indirect)
	reg(mut m, 'ROW', 0, 1, fn_row)
	reg(mut m, 'COLUMN', 0, 1, fn_column)
	reg(mut m, 'ROWS', 1, 1, fn_rows)
	reg(mut m, 'COLUMNS', 1, 1, fn_columns)
	reg(mut m, 'ADDRESS', 2, 5, fn_address)
	reg(mut m, 'TRANSPOSE', 1, 1, fn_transpose)
	reg(mut m, 'SEQUENCE', 1, 4, fn_sequence)
	reg(mut m, 'SORT', 1, 4, fn_sort)
	reg(mut m, 'UNIQUE', 1, 3, fn_unique)
	reg(mut m, 'FILTER', 2, 3, fn_filter)
	reg(mut m, 'HYPERLINK', 1, 2, fn_hyperlink)
	reg(mut m, 'AREAS', 1, 1, fn_areas)
}
