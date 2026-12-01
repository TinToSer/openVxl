module formula

import math

// scalar_nofail evaluates an argument to a scalar value without turning errors into IError.
fn (mut ev Evaluator) soft(e Expr) Value {
	return ev.scalar(ev.eval(e))
}

fn fn_if(mut ev Evaluator, args []Expr) !Value {
	c := ev.val(args[0])!
	cond := to_bool(c)!
	if cond {
		if args.len > 1 {
			if args[1] is Missing {
				return Value(f64(0))
			}
			return ev.eval(args[1])
		}
		return true
	}
	if args.len > 2 {
		if args[2] is Missing {
			return Value(f64(0))
		}
		return ev.eval(args[2])
	}
	return false
}

fn fn_ifs(mut ev Evaluator, args []Expr) !Value {
	if args.len % 2 != 0 {
		return error('#N/A')
	}
	mut i := 0
	for i < args.len {
		if to_bool(ev.val(args[i])!)! {
			return ev.eval(args[i + 1])
		}
		i += 2
	}
	return error('#N/A')
}

fn fn_iferror(mut ev Evaluator, args []Expr) !Value {
	v := ev.soft(args[0])
	if v is FErr {
		return ev.eval(args[1])
	}
	return v
}

fn fn_ifna(mut ev Evaluator, args []Expr) !Value {
	v := ev.soft(args[0])
	if v is FErr && v.kind == .na {
		return ev.eval(args[1])
	}
	return v
}

fn logical_values(mut ev Evaluator, args []Expr) ![]bool {
	mut out := []bool{}
	for a in args {
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				match x {
					bool { out << x }
					f64 { out << (x != 0) }
					FErr { return error(x.kind.text()) }
					else {}
				}
			}
		} else {
			if v is FErr {
				return error(v.kind.text())
			}
			if v is Blank {
				continue
			}
			out << to_bool(v)!
		}
	}
	if out.len == 0 {
		return error('#VALUE!')
	}
	return out
}

fn fn_and(mut ev Evaluator, args []Expr) !Value {
	for b in logical_values(mut ev, args)! {
		if !b {
			return false
		}
	}
	return true
}

fn fn_or(mut ev Evaluator, args []Expr) !Value {
	for b in logical_values(mut ev, args)! {
		if b {
			return true
		}
	}
	return false
}

fn fn_xor(mut ev Evaluator, args []Expr) !Value {
	mut n := 0
	for b in logical_values(mut ev, args)! {
		if b {
			n++
		}
	}
	return n % 2 == 1
}

fn fn_not(mut ev Evaluator, args []Expr) !Value {
	return !to_bool(ev.val(args[0])!)!
}

fn fn_true(mut _ev Evaluator, _args []Expr) !Value {
	return true
}

fn fn_false(mut _ev Evaluator, _args []Expr) !Value {
	return false
}

fn fn_switch(mut ev Evaluator, args []Expr) !Value {
	target := ev.val(args[0])!
	mut i := 1
	for i + 1 < args.len {
		c := ev.val(args[i])!
		if compare(target, c) == 0 {
			return ev.eval(args[i + 1])
		}
		i += 2
	}
	if i < args.len {
		return ev.eval(args[i]) // default
	}
	return error('#N/A')
}

fn reg_logic(mut m map[string]FnSpec) {
	reg(mut m, 'IF', 1, 3, fn_if)
	reg(mut m, 'IFS', 2, -1, fn_ifs)
	reg(mut m, 'IFERROR', 2, 2, fn_iferror)
	reg(mut m, 'IFNA', 2, 2, fn_ifna)
	reg(mut m, 'AND', 1, -1, fn_and)
	reg(mut m, 'OR', 1, -1, fn_or)
	reg(mut m, 'XOR', 1, -1, fn_xor)
	reg(mut m, 'NOT', 1, 1, fn_not)
	reg(mut m, 'TRUE', 0, 0, fn_true)
	reg(mut m, 'FALSE', 0, 0, fn_false)
	reg(mut m, 'SWITCH', 3, -1, fn_switch)
}

// ---------------------------------------------------------------- information

fn fn_isblank(mut ev Evaluator, args []Expr) !Value {
	return ev.soft(args[0]) is Blank
}

fn fn_isnumber(mut ev Evaluator, args []Expr) !Value {
	return ev.soft(args[0]) is f64
}

fn fn_istext(mut ev Evaluator, args []Expr) !Value {
	return ev.soft(args[0]) is string
}

fn fn_isnontext(mut ev Evaluator, args []Expr) !Value {
	return ev.soft(args[0]) !is string
}

fn fn_islogical(mut ev Evaluator, args []Expr) !Value {
	return ev.soft(args[0]) is bool
}

fn fn_iserror(mut ev Evaluator, args []Expr) !Value {
	return ev.soft(args[0]) is FErr
}

fn fn_iserr(mut ev Evaluator, args []Expr) !Value {
	v := ev.soft(args[0])
	if v is FErr {
		return v.kind != .na
	}
	return false
}

fn fn_isna(mut ev Evaluator, args []Expr) !Value {
	v := ev.soft(args[0])
	if v is FErr {
		return v.kind == .na
	}
	return false
}

fn fn_isref(mut ev Evaluator, args []Expr) !Value {
	return ev.eval(args[0]) is RangeRef
}

fn fn_iseven(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(math.abs(ev.num(args[0])!))
	return i64(n) % 2 == 0
}

fn fn_isodd(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(math.abs(ev.num(args[0])!))
	return i64(n) % 2 == 1
}

fn fn_n(mut ev Evaluator, args []Expr) !Value {
	v := ev.val(args[0])!
	return match v {
		f64 {
			v
		}
		bool {
			if v {
				f64(1)
			} else {
				f64(0)
			}
		}
		else {
			f64(0)
		}
	}
}

fn fn_t(mut ev Evaluator, args []Expr) !Value {
	v := ev.val(args[0])!
	if v is string {
		return v
	}
	return ''
}

fn fn_na(mut _ev Evaluator, _args []Expr) !Value {
	return error('#N/A')
}

fn fn_type(mut ev Evaluator, args []Expr) !Value {
	raw := ev.eval(args[0])
	if raw is Array || (raw is RangeRef && !raw.r.is_single()) {
		return Value(f64(64))
	}
	v := ev.scalar(raw)
	return match v {
		f64, Blank { f64(1) }
		string { f64(2) }
		bool { f64(4) }
		FErr { f64(16) }
		else { f64(1) }
	}
}

fn fn_error_type(mut ev Evaluator, args []Expr) !Value {
	v := ev.soft(args[0])
	if v is FErr {
		return match v.kind {
			.null { f64(1) }
			.div0 { f64(2) }
			.value { f64(3) }
			.ref { f64(4) }
			.name { f64(5) }
			.num { f64(6) }
			.na { f64(7) }
			else { f64(8) }
		}
	}
	return error('#N/A')
}

fn reg_info(mut m map[string]FnSpec) {
	reg(mut m, 'ISBLANK', 1, 1, fn_isblank)
	reg(mut m, 'ISNUMBER', 1, 1, fn_isnumber)
	reg(mut m, 'ISTEXT', 1, 1, fn_istext)
	reg(mut m, 'ISNONTEXT', 1, 1, fn_isnontext)
	reg(mut m, 'ISLOGICAL', 1, 1, fn_islogical)
	reg(mut m, 'ISERROR', 1, 1, fn_iserror)
	reg(mut m, 'ISERR', 1, 1, fn_iserr)
	reg(mut m, 'ISNA', 1, 1, fn_isna)
	reg(mut m, 'ISREF', 1, 1, fn_isref)
	reg(mut m, 'ISEVEN', 1, 1, fn_iseven)
	reg(mut m, 'ISODD', 1, 1, fn_isodd)
	reg(mut m, 'N', 1, 1, fn_n)
	reg(mut m, 'T', 1, 1, fn_t)
	reg(mut m, 'NA', 0, 0, fn_na)
	reg(mut m, 'TYPE', 1, 1, fn_type)
	reg(mut m, 'ERROR.TYPE', 1, 1, fn_error_type)
}
