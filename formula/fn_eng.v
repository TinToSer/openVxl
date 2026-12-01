module formula

import math

// ---------------------------------------------------------------- Complex Numbers

struct Complex {
	re     f64
	im     f64
	suffix string // 'i' or 'j'
}

fn parse_complex(s_in string) !Complex {
	s := s_in.trim_space()
	if s.len == 0 {
		return error('#NUM!')
	}
	mut suf := 'i'
	last := s[s.len - 1]
	if last != `i` && last != `j` {
		n := parse_number_text(s) or { return error('#NUM!') }
		return Complex{n, 0.0, 'i'}
	}
	suf = last.ascii_str()
	body := s[..s.len - 1]
	if body == '' || body == '+' {
		return Complex{0.0, 1.0, suf}
	}
	if body == '-' {
		return Complex{0.0, -1.0, suf}
	}
	// Find the +/- separating real and imaginary parts (not inside exponent e+ / e-)
	mut split := -1
	for i := body.len - 1; i > 0; i-- {
		c := body[i]
		if (c == `+` || c == `-`) && body[i - 1] != `e` && body[i - 1] != `E` {
			split = i
			break
		}
	}
	if split < 0 {
		im := parse_number_text(body) or { return error('#NUM!') }
		return Complex{0.0, im, suf}
	}
	re := parse_number_text(body[..split]) or { return error('#NUM!') }
	im_str := body[split..]
	im := if im_str == '+' {
		1.0
	} else if im_str == '-' {
		-1.0
	} else {
		parse_number_text(im_str) or { return error('#NUM!') }
	}
	return Complex{re, im, suf}
}

fn format_complex(re f64, im f64, suf string) !string {
	if math.is_nan(re) || math.is_inf(re, 0) || math.is_nan(im) || math.is_inf(im, 0) {
		return error('#NUM!')
	}
	s := if suf == 'j' { 'j' } else { 'i' }
	r := if math.abs(re) < 1e-15 { 0.0 } else { re }
	m := if math.abs(im) < 1e-15 { 0.0 } else { im }
	if m == 0.0 {
		return number_to_text(r)
	}
	im_part := if m == 1.0 {
		s
	} else if m == -1.0 {
		'-' + s
	} else {
		number_to_text(m) + s
	}
	if r == 0.0 {
		return im_part
	}
	if m > 0 {
		return number_to_text(r) + '+' + im_part
	}
	return number_to_text(r) + im_part
}

fn arg_complex(mut ev Evaluator, e Expr) !Complex {
	v := ev.val(e)!
	match v {
		f64 { return Complex{v, 0.0, 'i'} }
		string { return parse_complex(v) }
		else { return error('#VALUE!') }
	}
}

fn fn_complex(mut ev Evaluator, args []Expr) !Value {
	re := ev.num(args[0])!
	im := ev.num(args[1])!
	suf := ev.opt_text(args, 2, 'i')!
	if suf != 'i' && suf != 'j' {
		return error('#VALUE!')
	}
	return format_complex(re, im, suf)!
}

fn fn_imreal(mut ev Evaluator, args []Expr) !Value {
	return arg_complex(mut ev, args[0])!.re
}

fn fn_imaginary(mut ev Evaluator, args []Expr) !Value {
	return arg_complex(mut ev, args[0])!.im
}

fn fn_imabs(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	return fin(math.hypot(z.re, z.im))
}

fn fn_imargument(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	if z.re == 0 && z.im == 0 {
		return error('#DIV/0!')
	}
	return fin(math.atan2(z.im, z.re))
}

fn fn_imconjugate(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	return format_complex(z.re, -z.im, z.suffix)!
}

fn fn_imsum(mut ev Evaluator, args []Expr) !Value {
	mut re := 0.0
	mut im := 0.0
	mut suf := 'i'
	for a in args {
		v := ev.eval(a)
		for x in ev.flat(v) {
			if x is Blank {
				continue
			}
			if x is FErr {
				return error(x.kind.text())
			}
			z := if x is f64 { Complex{x, 0.0, 'i'} } else { parse_complex(to_text(x))! }
			re += z.re
			im += z.im
			if z.suffix == 'j' {
				suf = 'j'
			}
		}
	}
	return format_complex(re, im, suf)!
}

fn fn_imsub(mut ev Evaluator, args []Expr) !Value {
	a := arg_complex(mut ev, args[0])!
	b := arg_complex(mut ev, args[1])!
	return format_complex(a.re - b.re, a.im - b.im, a.suffix)!
}

fn fn_improduct(mut ev Evaluator, args []Expr) !Value {
	mut re := 1.0
	mut im := 0.0
	mut suf := 'i'
	for a in args {
		v := ev.eval(a)
		for x in ev.flat(v) {
			if x is Blank {
				continue
			}
			if x is FErr {
				return error(x.kind.text())
			}
			z := if x is f64 { Complex{x, 0.0, 'i'} } else { parse_complex(to_text(x))! }
			nre := re * z.re - im * z.im
			nim := re * z.im + im * z.re
			re = nre
			im = nim
			if z.suffix == 'j' {
				suf = 'j'
			}
		}
	}
	return format_complex(re, im, suf)!
}

fn fn_imdiv(mut ev Evaluator, args []Expr) !Value {
	a := arg_complex(mut ev, args[0])!
	b := arg_complex(mut ev, args[1])!
	den := b.re * b.re + b.im * b.im
	if den == 0 {
		return error('#NUM!')
	}
	return format_complex((a.re * b.re + a.im * b.im) / den, (a.im * b.re - a.re * b.im) / den,
		a.suffix)!
}

fn fn_impower(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	n := ev.num(args[1])!
	r := math.hypot(z.re, z.im)
	if r == 0 {
		return if n == 0 { error('#NUM!') } else { '0' }
	}
	theta := math.atan2(z.im, z.re)
	rn := math.pow(r, n)
	return format_complex(rn * math.cos(n * theta), rn * math.sin(n * theta), z.suffix)!
}

fn fn_imsqrt(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	r := math.hypot(z.re, z.im)
	theta := math.atan2(z.im, z.re)
	sr := math.sqrt(r)
	return format_complex(sr * math.cos(0.5 * theta), sr * math.sin(0.5 * theta), z.suffix)!
}

fn fn_imexp(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	er := math.exp(z.re)
	return format_complex(er * math.cos(z.im), er * math.sin(z.im), z.suffix)!
}

fn fn_imln(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	r := math.hypot(z.re, z.im)
	if r == 0 {
		return error('#NUM!')
	}
	return format_complex(math.log(r), math.atan2(z.im, z.re), z.suffix)!
}

fn fn_imlog10(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	r := math.hypot(z.re, z.im)
	if r == 0 {
		return error('#NUM!')
	}
	k := 1.0 / math.ln10
	return format_complex(math.log(r) * k, math.atan2(z.im, z.re) * k, z.suffix)!
}

fn fn_imlog2(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	r := math.hypot(z.re, z.im)
	if r == 0 {
		return error('#NUM!')
	}
	k := 1.0 / math.ln2
	return format_complex(math.log(r) * k, math.atan2(z.im, z.re) * k, z.suffix)!
}

fn fn_imsin(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	return format_complex(math.sin(z.re) * math.cosh(z.im), math.cos(z.re) * math.sinh(z.im),
		z.suffix)!
}

fn fn_imcos(mut ev Evaluator, args []Expr) !Value {
	z := arg_complex(mut ev, args[0])!
	return format_complex(math.cos(z.re) * math.cosh(z.im), -math.sin(z.re) * math.sinh(z.im),
		z.suffix)!
}

// ---------------------------------------------------------------- Error Functions & Base Conversions

fn fn_erf(mut ev Evaluator, args []Expr) !Value {
	lo := ev.num(args[0])!
	if args.len > 1 && args[1] !is Missing {
		hi := ev.num(args[1])!
		return fin(math.erf(hi) - math.erf(lo))
	}
	return fin(math.erf(lo))
}

fn fn_erfc(mut ev Evaluator, args []Expr) !Value {
	return fin(math.erfc(ev.num(args[0])!))
}

fn parse_signed_base(s string, base int, bits int) !i64 {
	t := s.trim_space().to_upper()
	if t.len == 0 || t.len > 10 {
		return error('#NUM!')
	}
	mut v := u64(0)
	for c in t {
		mut d := 0
		if c >= `0` && c <= `9` {
			d = int(c - `0`)
		} else if c >= `A` && c <= `F` {
			d = int(c - `A`) + 10
		} else {
			return error('#NUM!')
		}
		if d >= base {
			return error('#NUM!')
		}
		v = v * u64(base) + u64(d)
	}
	max_u := u64(1) << u64(bits)
	half := u64(1) << u64(bits - 1)
	if v >= max_u {
		return error('#NUM!')
	}
	if v >= half {
		return i64(v) - i64(max_u)
	}
	return i64(v)
}

fn format_signed_base(n i64, base int, bits int, places int) !string {
	half := i64(u64(1) << u64(bits - 1))
	if n < -half || n >= half {
		return error('#NUM!')
	}
	if n < 0 {
		u := u64(n) + (u64(1) << u64(bits))
		return u_to_base(u, base, 0)
	}
	s := u_to_base(u64(n), base, 0)
	if places > 0 {
		if places < s.len || places > 10 {
			return error('#NUM!')
		}
		return '0'.repeat(places - s.len) + s
	}
	return s
}

fn u_to_base(v_in u64, base int, _ int) string {
	if v_in == 0 {
		return '0'
	}
	digits := '0123456789ABCDEF'
	mut v := v_in
	mut out := ''
	for v > 0 {
		out = digits[int(v % u64(base))].ascii_str() + out
		v /= u64(base)
	}
	return out
}

fn fn_bin2oct(mut ev Evaluator, args []Expr) !Value {
	n := parse_signed_base(ev.text(args[0])!, 2, 10)!
	places := int(ev.opt_num(args, 1, 0)!)
	return format_signed_base(n, 8, 30, places)!
}

fn fn_bin2hex(mut ev Evaluator, args []Expr) !Value {
	n := parse_signed_base(ev.text(args[0])!, 2, 10)!
	places := int(ev.opt_num(args, 1, 0)!)
	return format_signed_base(n, 16, 40, places)!
}

fn fn_oct2bin(mut ev Evaluator, args []Expr) !Value {
	n := parse_signed_base(ev.text(args[0])!, 8, 30)!
	places := int(ev.opt_num(args, 1, 0)!)
	return format_signed_base(n, 2, 10, places)!
}

fn fn_oct2hex(mut ev Evaluator, args []Expr) !Value {
	n := parse_signed_base(ev.text(args[0])!, 8, 30)!
	places := int(ev.opt_num(args, 1, 0)!)
	return format_signed_base(n, 16, 40, places)!
}

fn fn_hex2bin(mut ev Evaluator, args []Expr) !Value {
	n := parse_signed_base(ev.text(args[0])!, 16, 40)!
	places := int(ev.opt_num(args, 1, 0)!)
	return format_signed_base(n, 2, 10, places)!
}

fn fn_hex2oct(mut ev Evaluator, args []Expr) !Value {
	n := parse_signed_base(ev.text(args[0])!, 16, 40)!
	places := int(ev.opt_num(args, 1, 0)!)
	return format_signed_base(n, 8, 30, places)!
}

// ---------------------------------------------------------------- CONVERT

struct UnitDef {
	cat     string
	factor  f64  // multiply value by factor to get base unit
	si_ok   bool // accepts SI prefixes (k, m, c, ...)
}

fn lookup_unit(u string) ?(string, f64) {
	units := {
		// Mass (base: g)
		'g':      UnitDef{'mass', 1.0, true}
		'sg':     UnitDef{'mass', 14593.9029372, false}
		'lbm':    UnitDef{'mass', 453.59237, false}
		'u':      UnitDef{'mass', 1.6605390666e-24, true}
		'ozm':    UnitDef{'mass', 28.349523125, false}
		'grain':  UnitDef{'mass', 0.06479891, false}
		'stone':  UnitDef{'mass', 6350.29318, false}
		'ton':    UnitDef{'mass', 907184.74, false}
		// Distance (base: m)
		'm':      UnitDef{'dist', 1.0, true}
		'mi':     UnitDef{'dist', 1609.344, false}
		'Nmi':    UnitDef{'dist', 1852.0, false}
		'in':     UnitDef{'dist', 0.0254, false}
		'ft':     UnitDef{'dist', 0.3048, false}
		'yd':     UnitDef{'dist', 0.9144, false}
		'ang':    UnitDef{'dist', 1e-10, true}
		'ly':     UnitDef{'dist', 9.4607304725808e15, false}
		'parsec': UnitDef{'dist', 3.085677581491367e16, true}
		// Time (base: sec)
		'yr':     UnitDef{'time', 31557600.0, false}
		'day':    UnitDef{'time', 86400.0, false}
		'hr':     UnitDef{'time', 3600.0, false}
		'mn':     UnitDef{'time', 60.0, false}
		'sec':    UnitDef{'time', 1.0, true}
		's':      UnitDef{'time', 1.0, true}
		// Pressure (base: Pa)
		'Pa':     UnitDef{'press', 1.0, true}
		'p':      UnitDef{'press', 1.0, true}
		'atm':    UnitDef{'press', 101325.0, false}
		'at':     UnitDef{'press', 101325.0, false}
		'mmHg':   UnitDef{'press', 133.322387415, false}
		'psi':    UnitDef{'press', 6894.757293168, false}
		'Torr':   UnitDef{'press', 133.322368421, false}
		// Force (base: N)
		'N':      UnitDef{'force', 1.0, true}
		'dyn':    UnitDef{'force', 1e-5, true}
		'lbf':    UnitDef{'force', 4.4482216152605, false}
		// Energy (base: J)
		'J':      UnitDef{'energy', 1.0, true}
		'e':      UnitDef{'energy', 1e-7, true}
		'c':      UnitDef{'energy', 4.184, true}
		'cal':    UnitDef{'energy', 4.1868, true}
		'eV':     UnitDef{'energy', 1.602176634e-19, true}
		'Wh':     UnitDef{'energy', 3600.0, true}
		'BTU':    UnitDef{'energy', 1055.05585262, false}
		// Power (base: W)
		'W':      UnitDef{'power', 1.0, true}
		'HP':     UnitDef{'power', 745.6998715822702, false}
		'PS':     UnitDef{'power', 735.49875, false}
		// Volume (base: l)
		'l':      UnitDef{'vol', 1.0, true}
		'L':      UnitDef{'vol', 1.0, true}
		'gal':    UnitDef{'vol', 3.785411784, false}
		'qt':     UnitDef{'vol', 0.946352946, false}
		'pt':     UnitDef{'vol', 0.473176473, false}
		'cup':    UnitDef{'vol', 0.2365882365, false}
		'oz':     UnitDef{'vol', 0.0295735295625, false}
		'tbs':    UnitDef{'vol', 0.01478676478125, false}
		'tsp':    UnitDef{'vol', 0.00492892159375, false}
		'm3':     UnitDef{'vol', 1000.0, false}
		// Area (base: m2)
		'm2':     UnitDef{'area', 1.0, false}
		'ft2':    UnitDef{'area', 0.09290304, false}
		'in2':    UnitDef{'area', 0.00064516, false}
		'yd2':    UnitDef{'area', 0.83612736, false}
		'mi2':    UnitDef{'area', 2589988.110336, false}
		'ha':     UnitDef{'area', 10000.0, false}
		'ar':     UnitDef{'area', 100.0, false}
		'us_acre': UnitDef{'area', 4046.872609874252, false}
		'uk_acre': UnitDef{'area', 4046.8564224, false}
		// Speed (base: m/s)
		'm/s':    UnitDef{'speed', 1.0, false}
		'm/h':    UnitDef{'speed', 1.0 / 3600.0, false}
		'km/h':   UnitDef{'speed', 1000.0 / 3600.0, false}
		'mph':    UnitDef{'speed', 1609.344 / 3600.0, false}
		'kn':     UnitDef{'speed', 1852.0 / 3600.0, false}
		// Information (base: bit)
		'bit':    UnitDef{'info', 1.0, true}
		'byte':   UnitDef{'info', 8.0, true}
	}
	if d := units[u] {
		return d.cat, d.factor
	}
	// Check SI and binary prefixes
	prefixes := {
		'Y':  1e24
		'Z':  1e21
		'E':  1e18
		'P':  1e15
		'T':  1e12
		'G':  1e9
		'M':  1e6
		'k':  1e3
		'h':  1e2
		'da': 1e1
		'd':  1e-1
		'c':  1e-2
		'm':  1e-3
		'u':  1e-6
		'n':  1e-9
		'p':  1e-12
		'f':  1e-15
		'a':  1e-18
		'Ki': 1024.0
		'Mi': 1048576.0
		'Gi': 1073741824.0
		'Ti': 1099511627776.0
	}
	for pfx, mult in prefixes {
		if u.starts_with(pfx) && u.len > pfx.len {
			rest := u[pfx.len..]
			if d := units[rest] {
				if d.si_ok {
					return d.cat, d.factor * mult
				}
			}
		}
	}
	return none
}

fn is_temp_unit(u string) bool {
	return u in ['C', 'cel', 'F', 'fah', 'K', 'kel', 'Rank', 'Reau']
}

fn to_kelvin(v f64, u string) f64 {
	return match u {
		'C', 'cel' { v + 273.15 }
		'F', 'fah' { (v - 32.0) * 5.0 / 9.0 + 273.15 }
		'K', 'kel' { v }
		'Rank' { v * 5.0 / 9.0 }
		'Reau' { v * 1.25 + 273.15 }
		else { v }
	}
}

fn from_kelvin(k f64, u string) f64 {
	return match u {
		'C', 'cel' { k - 273.15 }
		'F', 'fah' { (k - 273.15) * 9.0 / 5.0 + 32.0 }
		'K', 'kel' { k }
		'Rank' { k * 9.0 / 5.0 }
		'Reau' { (k - 273.15) * 0.8 }
		else { k }
	}
}

fn fn_convert(mut ev Evaluator, args []Expr) !Value {
	v := ev.num(args[0])!
	from_u := ev.text(args[1])!
	to_u := ev.text(args[2])!
	if is_temp_unit(from_u) && is_temp_unit(to_u) {
		return fin(from_kelvin(to_kelvin(v, from_u), to_u))
	}
	cat1, f1 := lookup_unit(from_u) or { return error('#N/A') }
	cat2, f2 := lookup_unit(to_u) or { return error('#N/A') }
	if cat1 != cat2 {
		return error('#N/A')
	}
	return fin(v * f1 / f2)
}

fn reg_eng(mut m map[string]FnSpec) {
	reg(mut m, 'COMPLEX', 2, 3, fn_complex)
	reg(mut m, 'IMREAL', 1, 1, fn_imreal)
	reg(mut m, 'IMAGINARY', 1, 1, fn_imaginary)
	reg(mut m, 'IMABS', 1, 1, fn_imabs)
	reg(mut m, 'IMARGUMENT', 1, 1, fn_imargument)
	reg(mut m, 'IMCONJUGATE', 1, 1, fn_imconjugate)
	reg(mut m, 'IMSUM', 1, -1, fn_imsum)
	reg(mut m, 'IMSUB', 2, 2, fn_imsub)
	reg(mut m, 'IMPRODUCT', 1, -1, fn_improduct)
	reg(mut m, 'IMDIV', 2, 2, fn_imdiv)
	reg(mut m, 'IMPOWER', 2, 2, fn_impower)
	reg(mut m, 'IMSQRT', 1, 1, fn_imsqrt)
	reg(mut m, 'IMEXP', 1, 1, fn_imexp)
	reg(mut m, 'IMLN', 1, 1, fn_imln)
	reg(mut m, 'IMLOG10', 1, 1, fn_imlog10)
	reg(mut m, 'IMLOG2', 1, 1, fn_imlog2)
	reg(mut m, 'IMSIN', 1, 1, fn_imsin)
	reg(mut m, 'IMCOS', 1, 1, fn_imcos)
	reg(mut m, 'ERF', 1, 2, fn_erf)
	reg(mut m, 'ERF.PRECISE', 1, 1, fn_erf)
	reg(mut m, 'ERFC', 1, 1, fn_erfc)
	reg(mut m, 'ERFC.PRECISE', 1, 1, fn_erfc)
	reg(mut m, 'BIN2OCT', 1, 2, fn_bin2oct)
	reg(mut m, 'BIN2HEX', 1, 2, fn_bin2hex)
	reg(mut m, 'OCT2BIN', 1, 2, fn_oct2bin)
	reg(mut m, 'OCT2HEX', 1, 2, fn_oct2hex)
	reg(mut m, 'HEX2BIN', 1, 2, fn_hex2bin)
	reg(mut m, 'HEX2OCT', 1, 2, fn_hex2oct)
	reg(mut m, 'CONVERT', 3, 3, fn_convert)
}
