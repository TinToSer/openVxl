module formula

import math

// ---------------------------------------------------------------- Database Functions
// DSUM, DAVERAGE, DCOUNT, DCOUNTA, DMAX, DMIN, DPRODUCT, DGET, DSTDEV, DSTDEVP, DVAR, DVARP

fn db_select(mut ev Evaluator, args []Expr, allow_blank_field bool) ![]Value {
	db := ev.range_array(args[0])!
	crit := ev.range_array(args[2])!
	if db.rows < 2 || crit.rows < 2 {
		return error('#VALUE!')
	}
	// Resolve target column index in database
	mut col_idx := -1
	if !(allow_blank_field && args[1] is Missing) {
		fv := ev.scalar(ev.eval(args[1]))
		if fv is FErr {
			return error(fv.kind.text())
		}
		if fv is f64 {
			ci := int(math.floor(fv)) - 1
			if ci < 0 || ci >= db.cols {
				return error('#VALUE!')
			}
			col_idx = ci
		} else {
			fname := to_text(fv).to_lower()
			for c in 0 .. db.cols {
				if to_text(db.get(0, c)).to_lower() == fname {
					col_idx = c
					break
				}
			}
			if col_idx < 0 {
				return error('#VALUE!')
			}
		}
	}
	// Map each criteria column header to its database column index (-1 if not found)
	mut crit_cols := []int{len: crit.cols, init: -1}
	for cc in 0 .. crit.cols {
		cname := to_text(crit.get(0, cc)).to_lower()
		if cname == '' {
			continue
		}
		for dc in 0 .. db.cols {
			if to_text(db.get(0, dc)).to_lower() == cname {
				crit_cols[cc] = dc
				break
			}
		}
	}
	// Collect matching database rows: rows in criteria are OR'd; columns within a criteria row are AND'd
	mut out := []Value{}
	for dr in 1 .. db.rows {
		mut row_matched := false
		for cr in 1 .. crit.rows {
			mut all_ok := true
			for cc in 0 .. crit.cols {
				cv := crit.get(cr, cc)
				if cv is Blank {
					continue
				}
				if cv is string && cv == '' {
					continue
				}
				dc := crit_cols[cc]
				if dc < 0 {
					all_ok = false
					break
				}
				cell_v := db.get(dr, dc)
				// Excel database text criteria match prefix by default when no operator/wildcard
				if !db_criterion_matches(cv, cell_v) {
					all_ok = false
					break
				}
			}
			if all_ok {
				row_matched = true
				break
			}
		}
		if row_matched {
			if col_idx >= 0 {
				out << db.get(dr, col_idx)
			} else {
				out << Value(f64(1))
			}
		}
	}
	return out
}

fn db_criterion_matches(crit_val Value, cell_val Value) bool {
	if crit_val is string {
		s := crit_val
		if s.starts_with('<>') || s.starts_with('>=') || s.starts_with('<=')
			|| s.starts_with('=') || s.starts_with('>') || s.starts_with('<')
			|| s.contains('*') || s.contains('?') {
			c := parse_criteria(crit_val)
			return c.matches(cell_val)
		}
		if _ := parse_number_text(s) {
			c := parse_criteria(crit_val)
			return c.matches(cell_val)
		}
		// Plain text in Excel D* functions matches prefix (case-insensitive)
		return to_text(cell_val).to_lower().starts_with(s.to_lower())
	}
	c := parse_criteria(crit_val)
	return c.matches(cell_val)
}

fn db_numbers(vals []Value) ![]f64 {
	mut out := []f64{}
	for v in vals {
		match v {
			f64 { out << v }
			FErr { return error(v.kind.text()) }
			else {}
		}
	}
	return out
}

fn fn_dsum(mut ev Evaluator, args []Expr) !Value {
	nums := db_numbers(db_select(mut ev, args, false)!)!
	mut s := 0.0
	for x in nums {
		s += x
	}
	return fin(s)
}

fn fn_daverage(mut ev Evaluator, args []Expr) !Value {
	nums := db_numbers(db_select(mut ev, args, false)!)!
	if nums.len == 0 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for x in nums {
		s += x
	}
	return fin(s / f64(nums.len))
}

fn fn_dcount(mut ev Evaluator, args []Expr) !Value {
	vals := db_select(mut ev, args, true)!
	mut n := 0
	for v in vals {
		if v is f64 {
			n++
		}
	}
	return f64(n)
}

fn fn_dcounta(mut ev Evaluator, args []Expr) !Value {
	vals := db_select(mut ev, args, true)!
	mut n := 0
	for v in vals {
		if v !is Blank {
			n++
		}
	}
	return f64(n)
}

fn fn_dmax(mut ev Evaluator, args []Expr) !Value {
	nums := db_numbers(db_select(mut ev, args, false)!)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums[1..] {
		if x > m {
			m = x
		}
	}
	return m
}

fn fn_dmin(mut ev Evaluator, args []Expr) !Value {
	nums := db_numbers(db_select(mut ev, args, false)!)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums[1..] {
		if x < m {
			m = x
		}
	}
	return m
}

fn fn_dproduct(mut ev Evaluator, args []Expr) !Value {
	nums := db_numbers(db_select(mut ev, args, false)!)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut p := 1.0
	for x in nums {
		p *= x
	}
	return fin(p)
}

fn fn_dget(mut ev Evaluator, args []Expr) !Value {
	vals := db_select(mut ev, args, false)!
	if vals.len == 0 {
		return error('#VALUE!')
	}
	if vals.len > 1 {
		return error('#NUM!')
	}
	return vals[0]
}

fn db_var_calc(nums []f64, sample bool) !f64 {
	if (sample && nums.len < 2) || (!sample && nums.len < 1) {
		return error('#DIV/0!')
	}
	mut sum := 0.0
	for x in nums {
		sum += x
	}
	avg := sum / f64(nums.len)
	mut ss := 0.0
	for x in nums {
		d := x - avg
		ss += d * d
	}
	denom := if sample { f64(nums.len - 1) } else { f64(nums.len) }
	return ss / denom
}

fn fn_dvar(mut ev Evaluator, args []Expr) !Value {
	return fin(db_var_calc(db_numbers(db_select(mut ev, args, false)!)!, true)!)
}

fn fn_dvarp(mut ev Evaluator, args []Expr) !Value {
	return fin(db_var_calc(db_numbers(db_select(mut ev, args, false)!)!, false)!)
}

fn fn_dstdev(mut ev Evaluator, args []Expr) !Value {
	return fin(math.sqrt(db_var_calc(db_numbers(db_select(mut ev, args, false)!)!, true)!))
}

fn fn_dstdevp(mut ev Evaluator, args []Expr) !Value {
	return fin(math.sqrt(db_var_calc(db_numbers(db_select(mut ev, args, false)!)!, false)!))
}

fn reg_db(mut m map[string]FnSpec) {
	reg(mut m, 'DSUM', 3, 3, fn_dsum)
	reg(mut m, 'DAVERAGE', 3, 3, fn_daverage)
	reg(mut m, 'DCOUNT', 3, 3, fn_dcount)
	reg(mut m, 'DCOUNTA', 3, 3, fn_dcounta)
	reg(mut m, 'DMAX', 3, 3, fn_dmax)
	reg(mut m, 'DMIN', 3, 3, fn_dmin)
	reg(mut m, 'DPRODUCT', 3, 3, fn_dproduct)
	reg(mut m, 'DGET', 3, 3, fn_dget)
	reg(mut m, 'DVAR', 3, 3, fn_dvar)
	reg(mut m, 'DVARP', 3, 3, fn_dvarp)
	reg(mut m, 'DSTDEV', 3, 3, fn_dstdev)
	reg(mut m, 'DSTDEVP', 3, 3, fn_dstdevp)
}
