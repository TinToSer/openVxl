module formula

import math
import rand
import regex
import strings

// ---------------------------------------------------------------- LET / LAMBDA / Higher-order

fn expr_ident(e Expr) !string {
	match e {
		NameExpr {
			if e.sheet == '' && e.name.len > 0 {
				return e.name
			}
		}
		else {}
	}
	return error('#NAME?')
}

fn fn_let(mut ev Evaluator, args []Expr) !Value {
	if args.len < 3 || args.len % 2 == 0 {
		return error('#VALUE!')
	}
	mut frame := map[string]Value{}
	ev.locals << frame
	defer {
		ev.locals.delete_last()
	}
	mut i := 0
	for i + 1 < args.len {
		name := expr_ident(args[i])!
		val := ev.eval(args[i + 1])
		ev.locals[ev.locals.len - 1][name.to_lower()] = val
		i += 2
	}
	return ev.eval(args[args.len - 1])
}

fn fn_lambda(mut ev Evaluator, args []Expr) !Value {
	if args.len < 1 {
		return error('#VALUE!')
	}
	mut params := []string{cap: args.len - 1}
	for i in 0 .. args.len - 1 {
		params << expr_ident(args[i])!
	}
	return Value(LambdaVal{
		params:   params
		body:     args[args.len - 1]
		captured: ev.capture_locals()
	})
}

fn fn_isomitted(mut ev Evaluator, args []Expr) !Value {
	v := ev.eval(args[0])
	return v is Omitted
}

fn eval_lambda_arg(mut ev Evaluator, e Expr) !LambdaVal {
	v := ev.eval(e)
	if v is FErr {
		return error(v.kind.text())
	}
	if v is LambdaVal {
		return v
	}
	return error('#VALUE!')
}

fn fn_map(mut ev Evaluator, args []Expr) !Value {
	if args.len < 2 {
		return error('#VALUE!')
	}
	lam := eval_lambda_arg(mut ev, args[args.len - 1])!
	mut arrs := []Array{cap: args.len - 1}
	mut rows := 1
	mut cols := 1
	for i in 0 .. args.len - 1 {
		a := ev.range_array(args[i])!
		if a.rows > rows {
			rows = a.rows
		}
		if a.cols > cols {
			cols = a.cols
		}
		arrs << a
	}
	mut out := new_array(rows, cols)
	for r in 0 .. rows {
		for c in 0 .. cols {
			mut call_args := []Value{cap: arrs.len}
			mut oob := false
			for a in arrs {
				ri := if a.rows == 1 { 0 } else { r }
				ci := if a.cols == 1 { 0 } else { c }
				if ri >= a.rows || ci >= a.cols {
					oob = true
					break
				}
				call_args << a.get(ri, ci)
			}
			if oob {
				out.set(r, c, FErr{.na})
			} else {
				out.set(r, c, ev.scalar(ev.invoke_lambda(lam, call_args)))
			}
		}
	}
	return out
}

fn fn_reduce(mut ev Evaluator, args []Expr) !Value {
	mut acc := if args[0] is Missing { Value(Blank{}) } else { ev.eval(args[0]) }
	arr := ev.range_array(args[1])!
	lam := eval_lambda_arg(mut ev, args[2])!
	for v in arr.data {
		acc = ev.invoke_lambda(lam, [acc, v])
	}
	return acc
}

fn fn_scan(mut ev Evaluator, args []Expr) !Value {
	mut acc := if args[0] is Missing { Value(Blank{}) } else { ev.eval(args[0]) }
	arr := ev.range_array(args[1])!
	lam := eval_lambda_arg(mut ev, args[2])!
	mut out := new_array(arr.rows, arr.cols)
	for i, v in arr.data {
		acc = ev.invoke_lambda(lam, [acc, v])
		out.data[i] = ev.scalar(acc)
	}
	return out
}

fn fn_byrow(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	lam := eval_lambda_arg(mut ev, args[1])!
	mut out := new_array(arr.rows, 1)
	for r in 0 .. arr.rows {
		mut row_arr := new_array(1, arr.cols)
		for c in 0 .. arr.cols {
			row_arr.set(0, c, arr.get(r, c))
		}
		out.set(r, 0, ev.scalar(ev.invoke_lambda(lam, [Value(row_arr)])))
	}
	return out
}

fn fn_bycol(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	lam := eval_lambda_arg(mut ev, args[1])!
	mut out := new_array(1, arr.cols)
	for c in 0 .. arr.cols {
		mut col_arr := new_array(arr.rows, 1)
		for r in 0 .. arr.rows {
			col_arr.set(r, 0, arr.get(r, c))
		}
		out.set(0, c, ev.scalar(ev.invoke_lambda(lam, [Value(col_arr)])))
	}
	return out
}

fn fn_makearray(mut ev Evaluator, args []Expr) !Value {
	rows := int(math.floor(ev.num(args[0])!))
	cols := int(math.floor(ev.num(args[1])!))
	if rows <= 0 || cols <= 0 {
		return error('#VALUE!')
	}
	lam := eval_lambda_arg(mut ev, args[2])!
	mut out := new_array(rows, cols)
	for r in 0 .. rows {
		for c in 0 .. cols {
			out.set(r, c, ev.scalar(ev.invoke_lambda(lam, [Value(f64(r + 1)), Value(f64(c + 1))])))
		}
	}
	return out
}

// ---------------------------------------------------------------- Dynamic Array Manipulation

fn fn_sortby(mut ev Evaluator, args []Expr) !Value {
	if args.len < 2 {
		return error('#VALUE!')
	}
	arr := ev.range_array(args[0])!
	mut by_arrs := []Array{}
	mut orders := []int{}
	mut i := 1
	for i < args.len {
		by := ev.range_array(args[i])!
		mut ord := 1
		if i + 1 < args.len {
			if args[i + 1] !is Missing {
				ord = int(ev.num(args[i + 1])!)
				if ord != 1 && ord != -1 {
					return error('#VALUE!')
				}
			}
		}
		by_arrs << by
		orders << ord
		i += 2
	}
	// Determine row-wise or column-wise sorting
	by_row := by_arrs[0].rows == arr.rows && (by_arrs[0].cols == 1 || arr.rows > 1)
	if by_row {
		for b in by_arrs {
			if b.rows != arr.rows {
				return error('#VALUE!')
			}
		}
		mut idx := []int{len: arr.rows, init: index}
		for a_i in 0 .. idx.len {
			for b_i in a_i + 1 .. idx.len {
				mut swap := false
				for k, by in by_arrs {
					c := compare(by.get(idx[a_i], 0), by.get(idx[b_i], 0)) * orders[k]
					if c != 0 {
						swap = c > 0
						break
					}
				}
				if swap {
					idx[a_i], idx[b_i] = idx[b_i], idx[a_i]
				}
			}
		}
		mut out := new_array(arr.rows, arr.cols)
		for nr, old_r in idx {
			for c in 0 .. arr.cols {
				out.set(nr, c, arr.get(old_r, c))
			}
		}
		return out
	}
	// Column-wise sort
	for b in by_arrs {
		if b.cols != arr.cols {
			return error('#VALUE!')
		}
	}
	mut idx := []int{len: arr.cols, init: index}
	for a_i in 0 .. idx.len {
		for b_i in a_i + 1 .. idx.len {
			mut swap := false
			for k, by in by_arrs {
				c := compare(by.get(0, idx[a_i]), by.get(0, idx[b_i])) * orders[k]
				if c != 0 {
					swap = c > 0
					break
				}
			}
			if swap {
				idx[a_i], idx[b_i] = idx[b_i], idx[a_i]
			}
		}
	}
	mut out := new_array(arr.rows, arr.cols)
	for r in 0 .. arr.rows {
		for nc, old_c in idx {
			out.set(r, nc, arr.get(r, old_c))
		}
	}
	return out
}

fn fn_vstack(mut ev Evaluator, args []Expr) !Value {
	mut arrs := []Array{cap: args.len}
	mut total_rows := 0
	mut max_cols := 0
	for a in args {
		ar := ev.range_array(a)!
		total_rows += ar.rows
		if ar.cols > max_cols {
			max_cols = ar.cols
		}
		arrs << ar
	}
	mut out := new_array(total_rows, max_cols)
	mut r_off := 0
	for ar in arrs {
		for r in 0 .. ar.rows {
			for c in 0 .. max_cols {
				if c < ar.cols {
					out.set(r_off + r, c, ar.get(r, c))
				} else {
					out.set(r_off + r, c, FErr{.na})
				}
			}
		}
		r_off += ar.rows
	}
	return out
}

fn fn_hstack(mut ev Evaluator, args []Expr) !Value {
	mut arrs := []Array{cap: args.len}
	mut max_rows := 0
	mut total_cols := 0
	for a in args {
		ar := ev.range_array(a)!
		total_cols += ar.cols
		if ar.rows > max_rows {
			max_rows = ar.rows
		}
		arrs << ar
	}
	mut out := new_array(max_rows, total_cols)
	mut c_off := 0
	for ar in arrs {
		for r in 0 .. max_rows {
			for c in 0 .. ar.cols {
				if r < ar.rows {
					out.set(r, c_off + c, ar.get(r, c))
				} else {
					out.set(r, c_off + c, FErr{.na})
				}
			}
		}
		c_off += ar.cols
	}
	return out
}

fn collect_flat_filtered(a Array, ignore int, scan_by_col bool) []Value {
	mut out := []Value{}
	if scan_by_col {
		for c in 0 .. a.cols {
			for r in 0 .. a.rows {
				v := a.get(r, c)
				if skip_flat(v, ignore) {
					continue
				}
				out << v
			}
		}
	} else {
		for r in 0 .. a.rows {
			for c in 0 .. a.cols {
				v := a.get(r, c)
				if skip_flat(v, ignore) {
					continue
				}
				out << v
			}
		}
	}
	return out
}

fn skip_flat(v Value, ignore int) bool {
	return match ignore {
		1 { v is Blank }
		2 { v is FErr }
		3 { v is Blank || v is FErr }
		else { false }
	}
}

fn fn_tocol(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	ignore := int(ev.opt_num(args, 1, 0)!)
	by_col := ev.opt_bool(args, 2, false)!
	vals := collect_flat_filtered(arr, ignore, by_col)
	if vals.len == 0 {
		return error('#CALC!')
	}
	mut out := new_array(vals.len, 1)
	for i, v in vals {
		out.data[i] = v
	}
	return out
}

fn fn_torow(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	ignore := int(ev.opt_num(args, 1, 0)!)
	by_col := ev.opt_bool(args, 2, false)!
	vals := collect_flat_filtered(arr, ignore, by_col)
	if vals.len == 0 {
		return error('#CALC!')
	}
	mut out := new_array(1, vals.len)
	for i, v in vals {
		out.data[i] = v
	}
	return out
}

fn fn_wraprows(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	if arr.rows > 1 && arr.cols > 1 {
		return error('#VALUE!')
	}
	wc := int(ev.num(args[1])!)
	if wc <= 0 {
		return error('#NUM!')
	}
	pad := if args.len > 2 && args[2] !is Missing { ev.scalar(ev.eval(args[2])) } else { Value(FErr{.na}) }
	rows := (arr.data.len + wc - 1) / wc
	mut out := new_array(rows, wc)
	for i in 0 .. rows * wc {
		out.data[i] = if i < arr.data.len { arr.data[i] } else { pad }
	}
	return out
}

fn fn_wrapcols(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	if arr.rows > 1 && arr.cols > 1 {
		return error('#VALUE!')
	}
	wc := int(ev.num(args[1])!)
	if wc <= 0 {
		return error('#NUM!')
	}
	pad := if args.len > 2 && args[2] !is Missing { ev.scalar(ev.eval(args[2])) } else { Value(FErr{.na}) }
	cols := (arr.data.len + wc - 1) / wc
	mut out := new_array(wc, cols)
	for c in 0 .. cols {
		for r in 0 .. wc {
			idx := c * wc + r
			out.set(r, c, if idx < arr.data.len { arr.data[idx] } else { pad })
		}
	}
	return out
}

fn fn_take(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	has_r := args.len > 1 && args[1] !is Missing
	has_c := args.len > 2 && args[2] !is Missing
	mut r_start := 0
	mut r_end := arr.rows
	if has_r {
		rn := int(ev.num(args[1])!)
		if rn == 0 {
			return error('#VALUE!')
		}
		if rn > 0 {
			r_end = if rn < arr.rows { rn } else { arr.rows }
		} else {
			take := -rn
			r_start = if take >= arr.rows { 0 } else { arr.rows - take }
		}
	}
	mut c_start := 0
	mut c_end := arr.cols
	if has_c {
		cn := int(ev.num(args[2])!)
		if cn == 0 {
			return error('#VALUE!')
		}
		if cn > 0 {
			c_end = if cn < arr.cols { cn } else { arr.cols }
		} else {
			take := -cn
			c_start = if take >= arr.cols { 0 } else { arr.cols - take }
		}
	}
	mut out := new_array(r_end - r_start, c_end - c_start)
	for r in r_start .. r_end {
		for c in c_start .. c_end {
			out.set(r - r_start, c - c_start, arr.get(r, c))
		}
	}
	return out
}

fn fn_drop(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	has_r := args.len > 1 && args[1] !is Missing
	has_c := args.len > 2 && args[2] !is Missing
	mut r_start := 0
	mut r_end := arr.rows
	if has_r {
		rn := int(ev.num(args[1])!)
		if rn > 0 {
			r_start = rn
		} else if rn < 0 {
			r_end = arr.rows + rn
		}
	}
	mut c_start := 0
	mut c_end := arr.cols
	if has_c {
		cn := int(ev.num(args[2])!)
		if cn > 0 {
			c_start = cn
		} else if cn < 0 {
			c_end = arr.cols + cn
		}
	}
	if r_start >= r_end || c_start >= c_end {
		return error('#CALC!')
	}
	mut out := new_array(r_end - r_start, c_end - c_start)
	for r in r_start .. r_end {
		for c in c_start .. c_end {
			out.set(r - r_start, c - c_start, arr.get(r, c))
		}
	}
	return out
}

fn fn_chooserows(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	mut picked := []int{}
	for i in 1 .. args.len {
		idx_arr := ev.range_array(args[i])!
		for v in idx_arr.data {
			n := int(to_num(v)!)
			if n == 0 || n > arr.rows || n < -arr.rows {
				return error('#VALUE!')
			}
			picked << if n > 0 { n - 1 } else { arr.rows + n }
		}
	}
	mut out := new_array(picked.len, arr.cols)
	for nr, r in picked {
		for c in 0 .. arr.cols {
			out.set(nr, c, arr.get(r, c))
		}
	}
	return out
}

fn fn_choosecols(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	mut picked := []int{}
	for i in 1 .. args.len {
		idx_arr := ev.range_array(args[i])!
		for v in idx_arr.data {
			n := int(to_num(v)!)
			if n == 0 || n > arr.cols || n < -arr.cols {
				return error('#VALUE!')
			}
			picked << if n > 0 { n - 1 } else { arr.cols + n }
		}
	}
	mut out := new_array(arr.rows, picked.len)
	for r in 0 .. arr.rows {
		for nc, c in picked {
			out.set(r, nc, arr.get(r, c))
		}
	}
	return out
}

fn fn_expand(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	rows := if args.len > 1 && args[1] !is Missing { int(ev.num(args[1])!) } else { arr.rows }
	cols := if args.len > 2 && args[2] !is Missing { int(ev.num(args[2])!) } else { arr.cols }
	if rows < arr.rows || cols < arr.cols {
		return error('#VALUE!')
	}
	pad := if args.len > 3 && args[3] !is Missing { ev.scalar(ev.eval(args[3])) } else { Value(FErr{.na}) }
	mut out := new_array(rows, cols)
	for r in 0 .. rows {
		for c in 0 .. cols {
			out.set(r, c, if r < arr.rows && c < arr.cols { arr.get(r, c) } else { pad })
		}
	}
	return out
}

fn fn_randarray(mut ev Evaluator, args []Expr) !Value {
	rows := int(ev.opt_num(args, 0, 1)!)
	cols := int(ev.opt_num(args, 1, 1)!)
	lo := ev.opt_num(args, 2, 0)!
	hi := ev.opt_num(args, 3, 1)!
	whole := ev.opt_bool(args, 4, false)!
	if rows <= 0 || cols <= 0 || lo > hi {
		return error('#VALUE!')
	}
	mut out := new_array(rows, cols)
	for i in 0 .. rows * cols {
		if whole {
			a := math.ceil(lo)
			b := math.floor(hi)
			if a > b {
				return error('#VALUE!')
			}
			out.data[i] = a + math.floor(rand.f64() * (b - a + 1))
		} else {
			out.data[i] = lo + rand.f64() * (hi - lo)
		}
	}
	return out
}

// ---------------------------------------------------------------- Modern Text / Regex / Info

fn split_by_delims(s string, delims []string, ignore_empty bool, case_insensitive bool) []string {
	if delims.len == 0 {
		return [s]
	}
	hay := if case_insensitive { s.to_lower() } else { s }
	mut d_cmp := []string{cap: delims.len}
	for d in delims {
		if d.len > 0 {
			d_cmp << if case_insensitive { d.to_lower() } else { d }
		}
	}
	if d_cmp.len == 0 {
		return [s]
	}
	mut out := []string{}
	mut start := 0
	mut i := 0
	for i < s.len {
		mut matched_len := 0
		for d in d_cmp {
			if i + d.len <= hay.len && hay[i..i + d.len] == d {
				if d.len > matched_len {
					matched_len = d.len
				}
			}
		}
		if matched_len > 0 {
			piece := s[start..i]
			if !ignore_empty || piece.len > 0 {
				out << piece
			}
			i += matched_len
			start = i
		} else {
			i++
		}
	}
	tail := s[start..]
	if !ignore_empty || tail.len > 0 {
		out << tail
	}
	return out
}

fn fn_textsplit(mut ev Evaluator, args []Expr) !Value {
	text := ev.text(args[0])!
	mut col_delims := []string{}
	if args.len > 1 && args[1] !is Missing {
		a := ev.range_array(args[1])!
		for v in a.data {
			col_delims << to_text(v)
		}
	}
	mut row_delims := []string{}
	if args.len > 2 && args[2] !is Missing {
		a := ev.range_array(args[2])!
		for v in a.data {
			row_delims << to_text(v)
		}
	}
	ignore_empty := ev.opt_bool(args, 3, false)!
	match_mode := int(ev.opt_num(args, 4, 0)!)
	pad := if args.len > 5 && args[5] !is Missing { ev.scalar(ev.eval(args[5])) } else { Value(FErr{.na}) }
	ci := match_mode == 1

	row_strs := if row_delims.len > 0 {
		split_by_delims(text, row_delims, ignore_empty, ci)
	} else {
		[text]
	}
	mut grid := [][]string{cap: row_strs.len}
	mut max_c := 1
	for rs in row_strs {
		parts := if col_delims.len > 0 {
			split_by_delims(rs, col_delims, ignore_empty, ci)
		} else {
			[rs]
		}
		if parts.len > max_c {
			max_c = parts.len
		}
		grid << parts
	}
	if grid.len == 0 {
		return error('#CALC!')
	}
	mut out := new_array(grid.len, max_c)
	for r, row in grid {
		for c in 0 .. max_c {
			if c < row.len {
				out.set(r, c, row[c])
			} else {
				out.set(r, c, pad)
			}
		}
	}
	return out
}

fn fn_valuetotext(mut ev Evaluator, args []Expr) !Value {
	v := ev.scalar(ev.eval(args[0]))
	fmt := int(ev.opt_num(args, 1, 0)!)
	if fmt != 0 && fmt != 1 {
		return error('#VALUE!')
	}
	if fmt == 1 && v is string {
		return '"${v.replace('"', '""')}"'
	}
	return to_text(v)
}

fn fn_arraytotext(mut ev Evaluator, args []Expr) !Value {
	arr := ev.range_array(args[0])!
	fmt := int(ev.opt_num(args, 1, 0)!)
	if fmt != 0 && fmt != 1 {
		return error('#VALUE!')
	}
	if fmt == 0 {
		mut parts := []string{cap: arr.data.len}
		for v in arr.data {
			parts << to_text(v)
		}
		return parts.join(', ')
	}
	mut row_strs := []string{cap: arr.rows}
	for r in 0 .. arr.rows {
		mut cols := []string{cap: arr.cols}
		for c in 0 .. arr.cols {
			v := arr.get(r, c)
			if v is string {
				cols << '"${v.replace('"', '""')}"'
			} else {
				cols << to_text(v)
			}
		}
		row_strs << cols.join(',')
	}
	return '{${row_strs.join(';')}}'
}

fn compile_regex(pat string, case_insensitive bool) !regex.RE {
	p := if case_insensitive { pat.to_lower() } else { pat }
	return regex.regex_opt(p) or { return error('#VALUE!') }
}

fn fn_regexmatch(mut ev Evaluator, args []Expr) !Value {
	text := ev.text(args[0])!
	pat := ev.text(args[1])!
	ci := int(ev.opt_num(args, 2, 0)!) == 1
	mut re := compile_regex(pat, ci)!
	hay := if ci { text.to_lower() } else { text }
	indices := re.find_all(hay)
	return indices.len >= 2
}

fn fn_regexextract(mut ev Evaluator, args []Expr) !Value {
	text := ev.text(args[0])!
	pat := ev.text(args[1])!
	mode := int(ev.opt_num(args, 2, 0)!)
	ci := int(ev.opt_num(args, 3, 0)!) == 1
	mut re := compile_regex(pat, ci)!
	hay := if ci { text.to_lower() } else { text }
	indices := re.find_all(hay)
	if indices.len < 2 {
		return error('#N/A')
	}
	if mode == 1 {
		n := indices.len / 2
		mut out := new_array(1, n)
		for k in 0 .. n {
			out.set(0, k, text[indices[k * 2]..indices[k * 2 + 1]])
		}
		return out
	}
	return text[indices[0]..indices[1]]
}

fn fn_regexreplace(mut ev Evaluator, args []Expr) !Value {
	text := ev.text(args[0])!
	pat := ev.text(args[1])!
	repl := ev.text(args[2])!
	occ := int(ev.opt_num(args, 3, 0)!)
	ci := int(ev.opt_num(args, 4, 0)!) == 1
	mut re := compile_regex(pat, ci)!
	hay := if ci { text.to_lower() } else { text }
	indices := re.find_all(hay)
	if indices.len == 0 {
		return text
	}
	n_matches := indices.len / 2
	mut target_idx := -1
	if occ > 0 {
		if occ > n_matches {
			return text
		}
		target_idx = occ - 1
	} else if occ < 0 {
		if -occ > n_matches {
			return text
		}
		target_idx = n_matches + occ
	}
	mut sb := strings.new_builder(text.len)
	mut pos := 0
	for k in 0 .. n_matches {
		s := indices[k * 2]
		e := indices[k * 2 + 1]
		if target_idx < 0 || k == target_idx {
			sb.write_string(text[pos..s])
			sb.write_string(repl)
			pos = e
		}
	}
	sb.write_string(text[pos..])
	return sb.str()
}

fn fn_encodeurl(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	hex := '0123456789ABCDEF'
	mut sb := strings.new_builder(s.len)
	for b in s.bytes() {
		if (b >= `A` && b <= `Z`) || (b >= `a` && b <= `z`) || (b >= `0` && b <= `9`)
			|| b == `-` || b == `_` || b == `.` || b == `~` {
			sb.write_u8(b)
		} else {
			sb.write_u8(`%`)
			sb.write_u8(hex[b >> 4])
			sb.write_u8(hex[b & 0x0f])
		}
	}
	return sb.str()
}

fn fn_formulatext(mut ev Evaluator, args []Expr) !Value {
	rr := ev.ref_arg(args[0])!
	lookup := ev.formula_lookup or { return error('#N/A') }
	f := lookup(rr.sheet, rr.r.min_row, rr.r.min_col)
	if f == '' {
		return error('#N/A')
	}
	return '=' + f
}

fn fn_isformula(mut ev Evaluator, args []Expr) !Value {
	rr := ev.ref_arg(args[0])!
	lookup := ev.formula_lookup or { return false }
	return lookup(rr.sheet, rr.r.min_row, rr.r.min_col) != ''
}

fn fn_sheet(mut ev Evaluator, args []Expr) !Value {
	mut target := ev.sheet
	if args.len > 0 && args[0] !is Missing {
		v := ev.eval(args[0])
		if v is RangeRef {
			target = v.sheet
		} else if v is FErr {
			return error(v.kind.text())
		} else {
			target = to_text(v)
		}
	}
	tlo := target.to_lower()
	for i, s in ev.sheet_names {
		if s.to_lower() == tlo {
			return f64(i + 1)
		}
	}
	return error('#N/A')
}

fn fn_sheets(mut ev Evaluator, args []Expr) !Value {
	if args.len == 0 || args[0] is Missing {
		cnt := if ev.sheet_names.len > 0 { ev.sheet_names.len } else { 1 }
		return f64(cnt)
	}
	e := args[0]
	if e is Ref3DExpr {
		f_lo := e.first_sheet.to_lower()
		l_lo := e.last_sheet.to_lower()
		mut i0 := -1
		mut i1 := -1
		for i, s in ev.sheet_names {
			if s.to_lower() == f_lo {
				i0 = i
			}
			if s.to_lower() == l_lo {
				i1 = i
			}
		}
		if i0 < 0 || i1 < 0 {
			return error('#REF!')
		}
		diff := if i1 >= i0 { i1 - i0 + 1 } else { i0 - i1 + 1 }
		return f64(diff)
	}
	_ := ev.ref_arg(e)!
	return f64(1)
}

fn reg_modern(mut m map[string]FnSpec) {
	reg(mut m, 'LET', 3, -1, fn_let)
	reg(mut m, 'LAMBDA', 1, -1, fn_lambda)
	reg(mut m, 'ISOMITTED', 1, 1, fn_isomitted)
	reg(mut m, 'MAP', 2, -1, fn_map)
	reg(mut m, 'REDUCE', 3, 3, fn_reduce)
	reg(mut m, 'SCAN', 3, 3, fn_scan)
	reg(mut m, 'BYROW', 2, 2, fn_byrow)
	reg(mut m, 'BYCOL', 2, 2, fn_bycol)
	reg(mut m, 'MAKEARRAY', 3, 3, fn_makearray)
	reg(mut m, 'SORTBY', 2, -1, fn_sortby)
	reg(mut m, 'VSTACK', 1, -1, fn_vstack)
	reg(mut m, 'HSTACK', 1, -1, fn_hstack)
	reg(mut m, 'TOCOL', 1, 3, fn_tocol)
	reg(mut m, 'TOROW', 1, 3, fn_torow)
	reg(mut m, 'WRAPROWS', 2, 3, fn_wraprows)
	reg(mut m, 'WRAPCOLS', 2, 3, fn_wrapcols)
	reg(mut m, 'TAKE', 2, 3, fn_take)
	reg(mut m, 'DROP', 2, 3, fn_drop)
	reg(mut m, 'CHOOSEROWS', 2, -1, fn_chooserows)
	reg(mut m, 'CHOOSECOLS', 2, -1, fn_choosecols)
	reg(mut m, 'EXPAND', 2, 4, fn_expand)
	reg(mut m, 'RANDARRAY', 0, 5, fn_randarray)
	reg(mut m, 'TEXTSPLIT', 2, 6, fn_textsplit)
	reg(mut m, 'VALUETOTEXT', 1, 2, fn_valuetotext)
	reg(mut m, 'ARRAYTOTEXT', 1, 2, fn_arraytotext)
	reg(mut m, 'REGEXMATCH', 2, 3, fn_regexmatch)
	reg(mut m, 'REGEXEXTRACT', 2, 4, fn_regexextract)
	reg(mut m, 'REGEXREPLACE', 3, 5, fn_regexreplace)
	reg(mut m, 'ENCODEURL', 1, 1, fn_encodeurl)
	reg(mut m, 'FORMULATEXT', 1, 1, fn_formulatext)
	reg(mut m, 'ISFORMULA', 1, 1, fn_isformula)
	reg(mut m, 'SHEET', 0, 1, fn_sheet)
	reg(mut m, 'SHEETS', 0, 1, fn_sheets)
}
