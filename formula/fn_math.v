module formula

import math
import rand

// xl_round rounds half away from zero on the 15-digit decimal expansion, like Excel.
pub fn xl_round(x f64, digits int) f64 {
	if math.is_nan(x) || math.is_inf(x, 0) {
		return x
	}
	p := math.pow(10.0, f64(digits))
	y := x * p
	if math.is_inf(y, 0) {
		return x
	}
	// drop binary noise: 2.675 * 100 = 267.49999999999994
	y15 := '${y:.14e}'.f64()
	r := math.round(y15)
	return r / p
}

fn round_dir(x f64, digits int, up bool) f64 {
	p := math.pow(10.0, f64(digits))
	y := '${(x * p):.14e}'.f64()
	r := if up {
		if y >= 0 { math.ceil(y) } else { math.floor(y) }
	} else {
		math.trunc(y)
	}
	return r / p
}

fn fn_sum(mut ev Evaluator, args []Expr) !Value {
	mut s := 0.0
	for x in ev.numbers(args)! {
		s += x
	}
	return fin(s)
}

fn fn_product(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut p := 1.0
	for x in nums {
		p *= x
	}
	return fin(p)
}

fn fn_sumsq(mut ev Evaluator, args []Expr) !Value {
	mut s := 0.0
	for x in ev.numbers(args)! {
		s += x * x
	}
	return fin(s)
}

fn fn_sumproduct(mut ev Evaluator, args []Expr) !Value {
	mut arrays := []Array{}
	for a in args {
		arrays << ev.range_array(a)!
	}
	n := arrays[0].data.len
	for a in arrays {
		if a.rows != arrays[0].rows || a.cols != arrays[0].cols {
			return error('#VALUE!')
		}
	}
	mut total := 0.0
	for i in 0 .. n {
		mut p := 1.0
		for a in arrays {
			v := a.data[i]
			match v {
				f64 { p *= v }
				FErr { return error(v.kind.text()) }
				else { p = 0 }
			}
		}
		total += p
	}
	return fin(total)
}

fn pair_sums(mut ev Evaluator, args []Expr, f fn (f64, f64) f64) !Value {
	a := ev.range_array(args[0])!
	b := ev.range_array(args[1])!
	if a.data.len != b.data.len {
		return error('#N/A')
	}
	mut s := 0.0
	for i in 0 .. a.data.len {
		x := a.data[i]
		y := b.data[i]
		if x is f64 && y is f64 {
			s += f(x, y)
		}
	}
	return fin(s)
}

fn fn_sumx2my2(mut ev Evaluator, args []Expr) !Value {
	return pair_sums(mut ev, args, fn (x f64, y f64) f64 {
		return x * x - y * y
	})
}

fn fn_sumx2py2(mut ev Evaluator, args []Expr) !Value {
	return pair_sums(mut ev, args, fn (x f64, y f64) f64 {
		return x * x + y * y
	})
}

fn fn_sumxmy2(mut ev Evaluator, args []Expr) !Value {
	return pair_sums(mut ev, args, fn (x f64, y f64) f64 {
		return (x - y) * (x - y)
	})
}

fn fn_abs(mut ev Evaluator, args []Expr) !Value {
	return math.abs(ev.num(args[0])!)
}

fn fn_sign(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	return if n > 0 {
		f64(1)
	} else if n < 0 {
		f64(-1)
	} else {
		f64(0)
	}
}

fn fn_int(mut ev Evaluator, args []Expr) !Value {
	return math.floor(ev.num(args[0])!)
}

fn fn_sqrt(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n < 0 {
		return error('#NUM!')
	}
	return math.sqrt(n)
}

fn fn_sqrtpi(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n < 0 {
		return error('#NUM!')
	}
	return math.sqrt(n * math.pi)
}

fn fn_exp(mut ev Evaluator, args []Expr) !Value {
	return fin(math.exp(ev.num(args[0])!))
}

fn fn_ln(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n <= 0 {
		return error('#NUM!')
	}
	return math.log(n)
}

fn fn_log(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	base := ev.opt_num(args, 1, 10)!
	if n <= 0 || base <= 0 || base == 1 {
		return error('#NUM!')
	}
	return math.log(n) / math.log(base)
}

fn fn_log10(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n <= 0 {
		return error('#NUM!')
	}
	return math.log10(n)
}

fn fn_power(mut ev Evaluator, args []Expr) !Value {
	return scalar_binop('^', f64(ev.num(args[0])!), f64(ev.num(args[1])!))
}

fn fn_mod(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	d := ev.num(args[1])!
	if d == 0 {
		return error('#DIV/0!')
	}
	// result takes the sign of the divisor
	return fin(n - d * math.floor(n / d))
}

fn fn_quotient(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	d := ev.num(args[1])!
	if d == 0 {
		return error('#DIV/0!')
	}
	return math.trunc(n / d)
}

fn fn_round(mut ev Evaluator, args []Expr) !Value {
	return xl_round(ev.num(args[0])!, int(ev.num(args[1])!))
}

fn fn_roundup(mut ev Evaluator, args []Expr) !Value {
	return round_dir(ev.num(args[0])!, int(ev.num(args[1])!), true)
}

fn fn_rounddown(mut ev Evaluator, args []Expr) !Value {
	return round_dir(ev.num(args[0])!, int(ev.num(args[1])!), false)
}

fn fn_trunc(mut ev Evaluator, args []Expr) !Value {
	return round_dir(ev.num(args[0])!, int(ev.opt_num(args, 1, 0)!), false)
}

fn fn_mround(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	m := ev.num(args[1])!
	if m == 0 {
		return Value(f64(0))
	}
	if n * m < 0 {
		return error('#NUM!')
	}
	return xl_round(n / m, 0) * m
}

fn fn_ceiling(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	s := ev.opt_num(args, 1, 1)!
	if s == 0 {
		return Value(f64(0))
	}
	if n > 0 && s < 0 {
		return error('#NUM!')
	}
	return fin(math.ceil(n / s) * s)
}

fn fn_floor(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	s := ev.opt_num(args, 1, 1)!
	if s == 0 {
		return error('#DIV/0!')
	}
	if n > 0 && s < 0 {
		return error('#NUM!')
	}
	return fin(math.floor(n / s) * s)
}

fn fn_ceiling_math(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	mut s := ev.opt_num(args, 1, 1)!
	mode := ev.opt_num(args, 2, 0)!
	if s == 0 {
		return Value(f64(0))
	}
	s = math.abs(s)
	if n < 0 && mode != 0 {
		return fin(-math.ceil(-n / s) * s)
	}
	return fin(math.ceil(n / s) * s)
}

fn fn_floor_math(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	mut s := ev.opt_num(args, 1, 1)!
	mode := ev.opt_num(args, 2, 0)!
	if s == 0 {
		return Value(f64(0))
	}
	s = math.abs(s)
	if n < 0 && mode != 0 {
		return fin(-math.floor(-n / s) * s)
	}
	return fin(math.floor(n / s) * s)
}

fn fn_even(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	mut r := math.ceil(math.abs(n) / 2) * 2
	if n < 0 {
		r = -r
	}
	return r
}

fn fn_odd(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	mut r := math.ceil(math.abs(n))
	if int(r) % 2 == 0 {
		r += 1
	}
	if n < 0 {
		r = -r
	}
	return r
}

fn fn_pi(mut _ev Evaluator, _args []Expr) !Value {
	return math.pi
}

fn fn_rand(mut _ev Evaluator, _args []Expr) !Value {
	return rand.f64()
}

fn fn_randbetween(mut ev Evaluator, args []Expr) !Value {
	lo := math.ceil(ev.num(args[0])!)
	hi := math.floor(ev.num(args[1])!)
	if lo > hi {
		return error('#NUM!')
	}
	return lo + math.floor(rand.f64() * (hi - lo + 1))
}

fn math_unary(name string) FnImpl {
	return fn [name] (mut ev Evaluator, args []Expr) !Value {
		n := ev.num(args[0])!
		mut r := n
		match name {
			'SIN' {
				r = math.sin(n)
			}
			'COS' {
				r = math.cos(n)
			}
			'TAN' {
				r = math.tan(n)
			}
			'ASIN' {
				if n < -1 || n > 1 {
					return error('#NUM!')
				}
				r = math.asin(n)
			}
			'ACOS' {
				if n < -1 || n > 1 {
					return error('#NUM!')
				}
				r = math.acos(n)
			}
			'ATAN' {
				r = math.atan(n)
			}
			'SINH' {
				r = math.sinh(n)
			}
			'COSH' {
				r = math.cosh(n)
			}
			'TANH' {
				r = math.tanh(n)
			}
			'ASINH' {
				r = math.asinh(n)
			}
			'ACOSH' {
				if n < 1 {
					return error('#NUM!')
				}
				r = math.acosh(n)
			}
			'ATANH' {
				if n <= -1 || n >= 1 {
					return error('#NUM!')
				}
				r = math.atanh(n)
			}
			'DEGREES' {
				r = n * 180.0 / math.pi
			}
			'RADIANS' {
				r = n * math.pi / 180.0
			}
			'COT' {
				t := math.tan(n)
				if t == 0 {
					return error('#DIV/0!')
				}
				r = 1.0 / t
			}
			'SEC' {
				r = 1.0 / math.cos(n)
			}
			'CSC' {
				t := math.sin(n)
				if t == 0 {
					return error('#DIV/0!')
				}
				r = 1.0 / t
			}
			else {}
		}

		return fin(r)
	}
}

fn fn_atan2(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	y := ev.num(args[1])!
	if x == 0 && y == 0 {
		return error('#DIV/0!')
	}
	return math.atan2(y, x)
}

fn fn_fact(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(ev.num(args[0])!)
	if n < 0 || n > 170 {
		return error('#NUM!')
	}
	mut r := 1.0
	for i in 2 .. int(n) + 1 {
		r *= f64(i)
	}
	return r
}

fn fn_factdouble(mut ev Evaluator, args []Expr) !Value {
	n := int(math.floor(ev.num(args[0])!))
	if n < -1 {
		return error('#NUM!')
	}
	mut r := 1.0
	mut i := n
	for i > 1 {
		r *= f64(i)
		i -= 2
	}
	return r
}

fn combin(n f64, k f64) f64 {
	mut kk := k
	if kk > n - kk {
		kk = n - kk
	}
	mut r := 1.0
	for i in 1 .. int(kk) + 1 {
		r = r * (n - kk + f64(i)) / f64(i)
	}
	return math.round(r)
}

fn fn_combin(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(ev.num(args[0])!)
	k := math.floor(ev.num(args[1])!)
	if n < 0 || k < 0 || k > n {
		return error('#NUM!')
	}
	return combin(n, k)
}

fn fn_permut(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(ev.num(args[0])!)
	k := math.floor(ev.num(args[1])!)
	if n < 0 || k < 0 || k > n {
		return error('#NUM!')
	}
	mut r := 1.0
	for i in 0 .. int(k) {
		r *= n - f64(i)
	}
	return r
}

fn gcd2(a i64, b i64) i64 {
	mut x := a
	mut y := b
	for y != 0 {
		x, y = y, x % y
	}
	return x
}

fn fn_gcd(mut ev Evaluator, args []Expr) !Value {
	mut g := i64(0)
	for n in ev.numbers(args)! {
		if n < 0 {
			return error('#NUM!')
		}
		g = gcd2(g, i64(math.floor(n)))
	}
	return f64(g)
}

fn fn_lcm(mut ev Evaluator, args []Expr) !Value {
	mut l := i64(1)
	for n in ev.numbers(args)! {
		if n < 0 {
			return error('#NUM!')
		}
		v := i64(math.floor(n))
		if v == 0 {
			return Value(f64(0))
		}
		l = l / gcd2(l, v) * v
	}
	return f64(l)
}

// ---- conditional sums

fn criteria_mask(mut ev Evaluator, range_e Expr, crit_e Expr) !([]bool, Array) {
	rng := ev.range_array(range_e)!
	cv := ev.scalar(ev.eval(crit_e))
	if cv is FErr {
		return error(cv.kind.text())
	}
	c := parse_criteria(cv)
	mut mask := []bool{len: rng.data.len}
	for i, v in rng.data {
		mask[i] = c.matches(v)
	}
	return mask, rng
}

// sized_like reads the cells of `e` laid out like `shape` (SUMIF's sum_range rule).
fn (mut ev Evaluator) sized_like(e Expr, shape Array) !Array {
	v := ev.eval(e)
	if v is RangeRef {
		mut r := v.r
		r.max_row = r.min_row + shape.rows - 1
		r.max_col = r.min_col + shape.cols - 1
		return ev.materialize(RangeRef{ sheet: v.sheet, r: r })
	}
	return ev.range_array(e)
}

fn fn_sumif(mut ev Evaluator, args []Expr) !Value {
	mask, rng := criteria_mask(mut ev, args[0], args[1])!
	vals := if args.len > 2 { ev.sized_like(args[2], rng)! } else { rng }
	mut s := 0.0
	for i, m in mask {
		if m && i < vals.data.len {
			x := vals.data[i]
			match x {
				f64 { s += x }
				FErr { return error(x.kind.text()) }
				else {}
			}
		}
	}
	return fin(s)
}

fn ifs_mask(mut ev Evaluator, args []Expr, first_crit int) ![]bool {
	mut mask := []bool{}
	mut dims_rows := -1
	mut dims_cols := -1
	mut i := first_crit
	for i + 1 < args.len {
		m, rng := criteria_mask(mut ev, args[i], args[i + 1])!
		if dims_rows < 0 {
			dims_rows = rng.rows
			dims_cols = rng.cols
			mask = m.clone()
		} else {
			if rng.rows != dims_rows || rng.cols != dims_cols {
				return error('#VALUE!')
			}
			for k in 0 .. mask.len {
				mask[k] = mask[k] && m[k]
			}
		}
		i += 2
	}
	return mask
}

fn fn_sumifs(mut ev Evaluator, args []Expr) !Value {
	if args.len < 3 || args.len % 2 == 0 {
		return error('#VALUE!')
	}
	mask := ifs_mask(mut ev, args, 1)!
	vals := ev.range_array(args[0])!
	if vals.data.len != mask.len {
		return error('#VALUE!')
	}
	mut s := 0.0
	for i, m in mask {
		if m {
			x := vals.data[i]
			if x is f64 {
				s += x
			}
		}
	}
	return fin(s)
}

fn fn_subtotal(mut ev Evaluator, args []Expr) !Value {
	code := int(ev.num(args[0])!)
	base := if code > 100 { code - 100 } else { code }
	mut call_args := args[1..].clone()
	name := match base {
		1 { 'AVERAGE' }
		2 { 'COUNT' }
		3 { 'COUNTA' }
		4 { 'MAX' }
		5 { 'MIN' }
		6 { 'PRODUCT' }
		7 { 'STDEV' }
		8 { 'STDEVP' }
		9 { 'SUM' }
		10 { 'VAR' }
		11 { 'VARP' }
		else { return error('#VALUE!') }
	}

	spec := ev.funcs[name] or { return error('#NAME?') }
	f := spec.f
	return f(mut ev, call_args)
}

fn fn_roman(mut ev Evaluator, args []Expr) !Value {
	mut n := int(ev.num(args[0])!)
	if n < 0 || n > 3999 {
		return error('#VALUE!')
	}
	if n == 0 {
		return ''
	}
	vals := [1000, 900, 500, 400, 100, 90, 50, 40, 10, 9, 5, 4, 1]
	syms := ['M', 'CM', 'D', 'CD', 'C', 'XC', 'L', 'XL', 'X', 'IX', 'V', 'IV', 'I']
	mut out := ''
	for i, v in vals {
		for n >= v {
			out += syms[i]
			n -= v
		}
	}
	return out
}

fn fn_arabic(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!.to_upper()
	m := {
		`I`: 1
		`V`: 5
		`X`: 10
		`L`: 50
		`C`: 100
		`D`: 500
		`M`: 1000
	}
	mut total := 0
	mut prev := 0
	for i := s.len - 1; i >= 0; i-- {
		v := m[s[i]] or { return error('#VALUE!') }
		if v < prev {
			total -= v
		} else {
			total += v
			prev = v
		}
	}
	return f64(total)
}

fn fn_base(mut ev Evaluator, args []Expr) !Value {
	mut n := i64(ev.num(args[0])!)
	radix := int(ev.num(args[1])!)
	min_len := int(ev.opt_num(args, 2, 0)!)
	if n < 0 || radix < 2 || radix > 36 {
		return error('#NUM!')
	}
	digits := '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ'
	mut s := ''
	if n == 0 {
		s = '0'
	}
	for n > 0 {
		s = digits[int(n % i64(radix))].ascii_str() + s
		n /= i64(radix)
	}
	for s.len < min_len {
		s = '0' + s
	}
	return s
}

fn fn_decimal(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!.to_upper()
	radix := int(ev.num(args[1])!)
	if radix < 2 || radix > 36 {
		return error('#NUM!')
	}
	mut n := 0.0
	for c in s {
		mut d := 0
		if c >= `0` && c <= `9` {
			d = int(c - `0`)
		} else if c >= `A` && c <= `Z` {
			d = int(c - `A`) + 10
		} else {
			return error('#NUM!')
		}
		if d >= radix {
			return error('#NUM!')
		}
		n = n * f64(radix) + f64(d)
	}
	return n
}

fn reg_math(mut m map[string]FnSpec) {
	reg(mut m, 'SUM', 1, -1, fn_sum)
	reg(mut m, 'PRODUCT', 1, -1, fn_product)
	reg(mut m, 'SUMSQ', 1, -1, fn_sumsq)
	reg(mut m, 'SUMPRODUCT', 1, -1, fn_sumproduct)
	reg(mut m, 'SUMX2MY2', 2, 2, fn_sumx2my2)
	reg(mut m, 'SUMX2PY2', 2, 2, fn_sumx2py2)
	reg(mut m, 'SUMXMY2', 2, 2, fn_sumxmy2)
	reg(mut m, 'ABS', 1, 1, fn_abs)
	reg(mut m, 'SIGN', 1, 1, fn_sign)
	reg(mut m, 'INT', 1, 1, fn_int)
	reg(mut m, 'SQRT', 1, 1, fn_sqrt)
	reg(mut m, 'SQRTPI', 1, 1, fn_sqrtpi)
	reg(mut m, 'EXP', 1, 1, fn_exp)
	reg(mut m, 'LN', 1, 1, fn_ln)
	reg(mut m, 'LOG', 1, 2, fn_log)
	reg(mut m, 'LOG10', 1, 1, fn_log10)
	reg(mut m, 'POWER', 2, 2, fn_power)
	reg(mut m, 'MOD', 2, 2, fn_mod)
	reg(mut m, 'QUOTIENT', 2, 2, fn_quotient)
	reg(mut m, 'ROUND', 2, 2, fn_round)
	reg(mut m, 'ROUNDUP', 2, 2, fn_roundup)
	reg(mut m, 'ROUNDDOWN', 2, 2, fn_rounddown)
	reg(mut m, 'TRUNC', 1, 2, fn_trunc)
	reg(mut m, 'MROUND', 2, 2, fn_mround)
	reg(mut m, 'CEILING', 1, 2, fn_ceiling)
	reg(mut m, 'FLOOR', 1, 2, fn_floor)
	reg(mut m, 'CEILING.MATH', 1, 3, fn_ceiling_math)
	reg(mut m, 'FLOOR.MATH', 1, 3, fn_floor_math)
	reg(mut m, 'CEILING.PRECISE', 1, 2, fn_ceiling_math)
	reg(mut m, 'FLOOR.PRECISE', 1, 2, fn_floor_math)
	reg(mut m, 'ISO.CEILING', 1, 2, fn_ceiling_math)
	reg(mut m, 'EVEN', 1, 1, fn_even)
	reg(mut m, 'ODD', 1, 1, fn_odd)
	reg(mut m, 'PI', 0, 0, fn_pi)
	reg(mut m, 'RAND', 0, 0, fn_rand)
	reg(mut m, 'RANDBETWEEN', 2, 2, fn_randbetween)
	for name in ['SIN', 'COS', 'TAN', 'ASIN', 'ACOS', 'ATAN', 'SINH', 'COSH', 'TANH', 'ASINH',
		'ACOSH', 'ATANH', 'DEGREES', 'RADIANS', 'COT', 'SEC', 'CSC'] {
		reg(mut m, name, 1, 1, math_unary(name))
	}
	reg(mut m, 'ATAN2', 2, 2, fn_atan2)
	reg(mut m, 'FACT', 1, 1, fn_fact)
	reg(mut m, 'FACTDOUBLE', 1, 1, fn_factdouble)
	reg(mut m, 'COMBIN', 2, 2, fn_combin)
	reg(mut m, 'PERMUT', 2, 2, fn_permut)
	reg(mut m, 'GCD', 1, -1, fn_gcd)
	reg(mut m, 'LCM', 1, -1, fn_lcm)
	reg(mut m, 'SUMIF', 2, 3, fn_sumif)
	reg(mut m, 'SUMIFS', 3, -1, fn_sumifs)
	reg(mut m, 'SUBTOTAL', 2, -1, fn_subtotal)
	reg(mut m, 'ROMAN', 1, 2, fn_roman)
	reg(mut m, 'ARABIC', 1, 1, fn_arabic)
	reg(mut m, 'BASE', 2, 3, fn_base)
	reg(mut m, 'DECIMAL', 2, 2, fn_decimal)
}
