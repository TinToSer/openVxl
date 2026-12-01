module formula

import math

fn pmt_calc(r f64, n f64, pv f64, fv f64, typ f64) f64 {
	if r == 0 {
		return -(pv + fv) / n
	}
	p := math.pow(1 + r, n)
	return -(pv * p + fv) * r / ((1 + r * typ) * (p - 1))
}

fn fv_calc(r f64, n f64, pmt f64, pv f64, typ f64) f64 {
	if r == 0 {
		return -(pv + pmt * n)
	}
	p := math.pow(1 + r, n)
	return -(pv * p + pmt * (1 + r * typ) * (p - 1) / r)
}

fn pv_calc(r f64, n f64, pmt f64, fv f64, typ f64) f64 {
	if r == 0 {
		return -(fv + pmt * n)
	}
	p := math.pow(1 + r, n)
	return -(fv + pmt * (1 + r * typ) * (p - 1) / r) / p
}

fn fn_pmt(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	n := ev.num(args[1])!
	pv := ev.num(args[2])!
	fv := ev.opt_num(args, 3, 0)!
	t := ev.opt_num(args, 4, 0)!
	if n == 0 {
		return error('#NUM!')
	}
	return fin(pmt_calc(r, n, pv, fv, if t != 0 { 1 } else { 0 }))
}

fn fn_fv(mut ev Evaluator, args []Expr) !Value {
	return fin(fv_calc(ev.num(args[0])!, ev.num(args[1])!, ev.num(args[2])!,
		ev.opt_num(args, 3, 0)!, if ev.opt_num(args, 4, 0)! != 0 { 1 } else { 0 }))
}

fn fn_pv(mut ev Evaluator, args []Expr) !Value {
	return fin(pv_calc(ev.num(args[0])!, ev.num(args[1])!, ev.num(args[2])!,
		ev.opt_num(args, 3, 0)!, if ev.opt_num(args, 4, 0)! != 0 { 1 } else { 0 }))
}

fn fn_nper(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	pmt := ev.num(args[1])!
	pv := ev.num(args[2])!
	fv := ev.opt_num(args, 3, 0)!
	t := if ev.opt_num(args, 4, 0)! != 0 { 1.0 } else { 0.0 }
	if r == 0 {
		if pmt == 0 {
			return error('#NUM!')
		}
		return -(pv + fv) / pmt
	}
	num := pmt * (1 + r * t) - fv * r
	den := pmt * (1 + r * t) + pv * r
	if den == 0 || num / den <= 0 {
		return error('#NUM!')
	}
	return fin(math.log(num / den) / math.log(1 + r))
}

fn fn_rate(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	pmt := ev.num(args[1])!
	pv := ev.num(args[2])!
	fv := ev.opt_num(args, 3, 0)!
	t := if ev.opt_num(args, 4, 0)! != 0 { 1.0 } else { 0.0 }
	mut r := ev.opt_num(args, 5, 0.1)!
	for _ in 0 .. 100 {
		if r <= -1 {
			r = -0.99
		}
		p := math.pow(1 + r, n)
		f := pv * p + pmt * (1 + r * t) * (p - 1) / r + fv
		// numeric derivative keeps the implementation compact and robust
		h := 1e-7
		p2 := math.pow(1 + r + h, n)
		f2 := pv * p2 + pmt * (1 + (r + h) * t) * (p2 - 1) / (r + h) + fv
		d := (f2 - f) / h
		if d == 0 {
			break
		}
		nr := r - f / d
		if math.abs(nr - r) < 1e-12 {
			return nr
		}
		r = nr
	}
	return error('#NUM!')
}

fn ipmt_calc(r f64, per f64, n f64, pv f64, fv f64, typ f64) f64 {
	pmt := pmt_calc(r, n, pv, fv, typ)
	if typ == 0 {
		return fv_calc(r, per - 1, pmt, pv, 0) * r
	}
	if per == 1 {
		return 0
	}
	return (fv_calc(r, per - 2, pmt, pv, 1) - pmt) * r
}

fn fn_ipmt(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	per := ev.num(args[1])!
	n := ev.num(args[2])!
	pv := ev.num(args[3])!
	fv := ev.opt_num(args, 4, 0)!
	t := if ev.opt_num(args, 5, 0)! != 0 { 1.0 } else { 0.0 }
	if per < 1 || per > n {
		return error('#NUM!')
	}
	return fin(ipmt_calc(r, per, n, pv, fv, t))
}

fn fn_ppmt(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	per := ev.num(args[1])!
	n := ev.num(args[2])!
	pv := ev.num(args[3])!
	fv := ev.opt_num(args, 4, 0)!
	t := if ev.opt_num(args, 5, 0)! != 0 { 1.0 } else { 0.0 }
	if per < 1 || per > n {
		return error('#NUM!')
	}
	return fin(pmt_calc(r, n, pv, fv, t) - ipmt_calc(r, per, n, pv, fv, t))
}

fn fn_cumipmt(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	n := ev.num(args[1])!
	pv := ev.num(args[2])!
	s := int(ev.num(args[3])!)
	e := int(ev.num(args[4])!)
	t := if ev.num(args[5])! != 0 { 1.0 } else { 0.0 }
	if r <= 0 || n <= 0 || pv <= 0 || s < 1 || e < s || f64(e) > n {
		return error('#NUM!')
	}
	mut total := 0.0
	for k in s .. e + 1 {
		total += ipmt_calc(r, f64(k), n, pv, 0, t)
	}
	return fin(total)
}

fn fn_cumprinc(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	n := ev.num(args[1])!
	pv := ev.num(args[2])!
	s := int(ev.num(args[3])!)
	e := int(ev.num(args[4])!)
	t := if ev.num(args[5])! != 0 { 1.0 } else { 0.0 }
	if r <= 0 || n <= 0 || pv <= 0 || s < 1 || e < s || f64(e) > n {
		return error('#NUM!')
	}
	mut total := 0.0
	for k in s .. e + 1 {
		total += pmt_calc(r, n, pv, 0, t) - ipmt_calc(r, f64(k), n, pv, 0, t)
	}
	return fin(total)
}

fn fn_npv(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	vals := ev.numbers(args[1..])!
	if r == -1 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for i, v in vals {
		s += v / math.pow(1 + r, f64(i + 1))
	}
	return fin(s)
}

fn npv_at(vals []f64, r f64) f64 {
	mut s := 0.0
	for i, v in vals {
		s += v / math.pow(1 + r, f64(i))
	}
	return s
}

fn solve_irr(vals []f64, guess f64) !f64 {
	mut has_pos := false
	mut has_neg := false
	for v in vals {
		if v > 0 {
			has_pos = true
		}
		if v < 0 {
			has_neg = true
		}
	}
	if !has_pos || !has_neg {
		return error('#NUM!')
	}
	mut r := guess
	for _ in 0 .. 200 {
		f := npv_at(vals, r)
		h := 1e-7
		d := (npv_at(vals, r + h) - f) / h
		if d == 0 {
			break
		}
		nr := r - f / d
		if nr <= -1 {
			r = (r - 1) / 2
			continue
		}
		if math.abs(nr - r) < 1e-12 {
			return nr
		}
		r = nr
	}
	// bisection fallback
	mut lo := -0.99
	mut hi := 10.0
	if npv_at(vals, lo) * npv_at(vals, hi) > 0 {
		return error('#NUM!')
	}
	for _ in 0 .. 300 {
		mid := (lo + hi) / 2
		if npv_at(vals, lo) * npv_at(vals, mid) <= 0 {
			hi = mid
		} else {
			lo = mid
		}
	}
	return (lo + hi) / 2
}

fn fn_irr(mut ev Evaluator, args []Expr) !Value {
	vals := ev.numbers([args[0]])!
	guess := ev.opt_num(args, 1, 0.1)!
	return solve_irr(vals, guess)!
}

fn fn_mirr(mut ev Evaluator, args []Expr) !Value {
	vals := ev.numbers([args[0]])!
	fr := ev.num(args[1])!
	rr := ev.num(args[2])!
	n := vals.len
	mut pos := 0.0
	mut neg := 0.0
	for i, v in vals {
		if v > 0 {
			pos += v * math.pow(1 + rr, f64(n - 1 - i))
		} else {
			neg += v / math.pow(1 + fr, f64(i))
		}
	}
	if pos == 0 || neg == 0 {
		return error('#DIV/0!')
	}
	return math.pow(-pos / neg, 1.0 / f64(n - 1)) - 1
}

fn fn_xnpv(mut ev Evaluator, args []Expr) !Value {
	r := ev.num(args[0])!
	vals := ev.numbers([args[1]])!
	dates := ev.numbers([args[2]])!
	if vals.len != dates.len || vals.len == 0 {
		return error('#NUM!')
	}
	mut s := 0.0
	for i, v in vals {
		s += v / math.pow(1 + r, (dates[i] - dates[0]) / 365.0)
	}
	return fin(s)
}

fn fn_xirr(mut ev Evaluator, args []Expr) !Value {
	vals := ev.numbers([args[0]])!
	dates := ev.numbers([args[1]])!
	guess := ev.opt_num(args, 2, 0.1)!
	if vals.len != dates.len || vals.len < 2 {
		return error('#NUM!')
	}
	f := fn [vals, dates] (r f64) f64 {
		mut s := 0.0
		for i, v in vals {
			s += v / math.pow(1 + r, (dates[i] - dates[0]) / 365.0)
		}
		return s
	}
	mut r := guess
	for _ in 0 .. 200 {
		y := f(r)
		h := 1e-7
		d := (f(r + h) - y) / h
		if d == 0 {
			break
		}
		nr := r - y / d
		if nr <= -1 {
			r = (r - 1) / 2
			continue
		}
		if math.abs(nr - r) < 1e-10 {
			return nr
		}
		r = nr
	}
	return error('#NUM!')
}

fn fn_sln(mut ev Evaluator, args []Expr) !Value {
	life := ev.num(args[2])!
	if life == 0 {
		return error('#DIV/0!')
	}
	return (ev.num(args[0])! - ev.num(args[1])!) / life
}

fn fn_syd(mut ev Evaluator, args []Expr) !Value {
	cost := ev.num(args[0])!
	salv := ev.num(args[1])!
	life := ev.num(args[2])!
	per := ev.num(args[3])!
	if life <= 0 || per < 1 || per > life {
		return error('#NUM!')
	}
	return (cost - salv) * (life - per + 1) * 2 / (life * (life + 1))
}

fn fn_ddb(mut ev Evaluator, args []Expr) !Value {
	cost := ev.num(args[0])!
	salv := ev.num(args[1])!
	life := ev.num(args[2])!
	period := ev.num(args[3])!
	factor := ev.opt_num(args, 4, 2)!
	if cost < 0 || salv < 0 || life <= 0 || period < 1 || period > life || factor <= 0 {
		return error('#NUM!')
	}
	mut book := cost
	mut dep := 0.0
	for _ in 0 .. int(math.ceil(period)) {
		dep = math.min(book * factor / life, math.max(book - salv, 0))
		book -= dep
	}
	return dep
}

fn fn_db(mut ev Evaluator, args []Expr) !Value {
	cost := ev.num(args[0])!
	salv := ev.num(args[1])!
	life := ev.num(args[2])!
	period := int(ev.num(args[3])!)
	month := ev.opt_num(args, 4, 12)!
	if cost < 0 || salv < 0 || life <= 0 || period < 1 || month < 1 || month > 12 {
		return error('#NUM!')
	}
	rate := math.round((1 - math.pow(salv / cost, 1.0 / life)) * 1000) / 1000
	mut total := 0.0
	mut dep := cost * rate * month / 12
	if period == 1 {
		return dep
	}
	total = dep
	for p in 2 .. period + 1 {
		if f64(p) > life {
			dep = (cost - total) * rate * (12 - month) / 12
		} else {
			dep = (cost - total) * rate
		}
		total += dep
	}
	return dep
}

fn fn_effect(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	p := math.floor(ev.num(args[1])!)
	if n <= 0 || p < 1 {
		return error('#NUM!')
	}
	return math.pow(1 + n / p, p) - 1
}

fn fn_nominal(mut ev Evaluator, args []Expr) !Value {
	e := ev.num(args[0])!
	p := math.floor(ev.num(args[1])!)
	if e <= 0 || p < 1 {
		return error('#NUM!')
	}
	return p * (math.pow(1 + e, 1.0 / p) - 1)
}

// ---------------------------------------------------------------- engineering

fn parse_radix(s string, radix int) !i64 {
	if s.len == 0 || s.len > 10 {
		return error('#NUM!')
	}
	mut n := i64(0)
	for c in s.to_upper() {
		mut d := 0
		if c >= `0` && c <= `9` {
			d = int(c - `0`)
		} else if c >= `A` && c <= `F` {
			d = int(c - `A`) + 10
		} else {
			return error('#NUM!')
		}
		if d >= radix {
			return error('#NUM!')
		}
		n = n * i64(radix) + i64(d)
	}
	// 10-digit two's complement
	bits := match radix {
		2 { 10 }
		8 { 30 }
		else { 40 }
	}

	if s.len == 10 && n >= i64(math.pow(2, f64(bits - 1))) {
		n -= i64(math.pow(2, f64(bits)))
	}
	return n
}

fn to_radix(n_in i64, radix int, places int) !string {
	mut n := n_in
	bits := match radix {
		2 { 10 }
		8 { 30 }
		else { 40 }
	}

	limit := i64(math.pow(2, f64(bits - 1)))
	if n < -limit || n >= limit {
		return error('#NUM!')
	}
	if n < 0 {
		n += i64(math.pow(2, f64(bits)))
	}
	digits := '0123456789ABCDEF'
	mut s := ''
	if n == 0 {
		s = '0'
	}
	for n > 0 {
		s = digits[int(n % i64(radix))].ascii_str() + s
		n /= i64(radix)
	}
	for s.len < places {
		s = '0' + s
	}
	if places > 0 && s.len > places && n_in >= 0 {
		return error('#NUM!')
	}
	return s
}

fn fn_bin2dec(mut ev Evaluator, args []Expr) !Value {
	return f64(parse_radix(ev.text(args[0])!, 2)!)
}

fn fn_oct2dec(mut ev Evaluator, args []Expr) !Value {
	return f64(parse_radix(ev.text(args[0])!, 8)!)
}

fn fn_hex2dec(mut ev Evaluator, args []Expr) !Value {
	return f64(parse_radix(ev.text(args[0])!, 16)!)
}

fn fn_dec2bin(mut ev Evaluator, args []Expr) !Value {
	return to_radix(i64(math.trunc(ev.num(args[0])!)), 2, int(ev.opt_num(args, 1, 0)!))!
}

fn fn_dec2oct(mut ev Evaluator, args []Expr) !Value {
	return to_radix(i64(math.trunc(ev.num(args[0])!)), 8, int(ev.opt_num(args, 1, 0)!))!
}

fn fn_dec2hex(mut ev Evaluator, args []Expr) !Value {
	return to_radix(i64(math.trunc(ev.num(args[0])!)), 16, int(ev.opt_num(args, 1, 0)!))!
}

fn bit_args(mut ev Evaluator, args []Expr) !(i64, i64) {
	a := ev.num(args[0])!
	b := ev.num(args[1])!
	if a < 0 || b < 0 || a != math.floor(a) || b != math.floor(b) {
		return error('#NUM!')
	}
	return i64(a), i64(b)
}

fn fn_bitand(mut ev Evaluator, args []Expr) !Value {
	a, b := bit_args(mut ev, args)!
	return f64(a & b)
}

fn fn_bitor(mut ev Evaluator, args []Expr) !Value {
	a, b := bit_args(mut ev, args)!
	return f64(a | b)
}

fn fn_bitxor(mut ev Evaluator, args []Expr) !Value {
	a, b := bit_args(mut ev, args)!
	return f64(a ^ b)
}

fn fn_bitlshift(mut ev Evaluator, args []Expr) !Value {
	a := i64(ev.num(args[0])!)
	s := int(ev.num(args[1])!)
	if a < 0 || s > 53 || s < -53 {
		return error('#NUM!')
	}
	if s >= 0 {
		return f64(a * i64(math.pow(2, f64(s))))
	}
	return f64(a / i64(math.pow(2, f64(-s))))
}

fn fn_bitrshift(mut ev Evaluator, args []Expr) !Value {
	a := i64(ev.num(args[0])!)
	s := int(ev.num(args[1])!)
	if a < 0 || s > 53 || s < -53 {
		return error('#NUM!')
	}
	if s >= 0 {
		return f64(a / i64(math.pow(2, f64(s))))
	}
	return f64(a * i64(math.pow(2, f64(-s))))
}

fn fn_delta(mut ev Evaluator, args []Expr) !Value {
	return if ev.num(args[0])! == ev.opt_num(args, 1, 0)! { f64(1) } else { f64(0) }
}

fn fn_gestep(mut ev Evaluator, args []Expr) !Value {
	return if ev.num(args[0])! >= ev.opt_num(args, 1, 0)! { f64(1) } else { f64(0) }
}

fn reg_fin(mut m map[string]FnSpec) {
	reg(mut m, 'PMT', 3, 5, fn_pmt)
	reg(mut m, 'FV', 3, 5, fn_fv)
	reg(mut m, 'PV', 3, 5, fn_pv)
	reg(mut m, 'NPER', 3, 5, fn_nper)
	reg(mut m, 'RATE', 3, 6, fn_rate)
	reg(mut m, 'IPMT', 4, 6, fn_ipmt)
	reg(mut m, 'PPMT', 4, 6, fn_ppmt)
	reg(mut m, 'CUMIPMT', 6, 6, fn_cumipmt)
	reg(mut m, 'CUMPRINC', 6, 6, fn_cumprinc)
	reg(mut m, 'NPV', 2, -1, fn_npv)
	reg(mut m, 'IRR', 1, 2, fn_irr)
	reg(mut m, 'MIRR', 3, 3, fn_mirr)
	reg(mut m, 'XNPV', 3, 3, fn_xnpv)
	reg(mut m, 'XIRR', 2, 3, fn_xirr)
	reg(mut m, 'SLN', 3, 3, fn_sln)
	reg(mut m, 'SYD', 4, 4, fn_syd)
	reg(mut m, 'DDB', 4, 5, fn_ddb)
	reg(mut m, 'DB', 4, 5, fn_db)
	reg(mut m, 'EFFECT', 2, 2, fn_effect)
	reg(mut m, 'NOMINAL', 2, 2, fn_nominal)
	reg(mut m, 'BIN2DEC', 1, 1, fn_bin2dec)
	reg(mut m, 'OCT2DEC', 1, 1, fn_oct2dec)
	reg(mut m, 'HEX2DEC', 1, 1, fn_hex2dec)
	reg(mut m, 'DEC2BIN', 1, 2, fn_dec2bin)
	reg(mut m, 'DEC2OCT', 1, 2, fn_dec2oct)
	reg(mut m, 'DEC2HEX', 1, 2, fn_dec2hex)
	reg(mut m, 'BITAND', 2, 2, fn_bitand)
	reg(mut m, 'BITOR', 2, 2, fn_bitor)
	reg(mut m, 'BITXOR', 2, 2, fn_bitxor)
	reg(mut m, 'BITLSHIFT', 2, 2, fn_bitlshift)
	reg(mut m, 'BITRSHIFT', 2, 2, fn_bitrshift)
	reg(mut m, 'DELTA', 1, 2, fn_delta)
	reg(mut m, 'GESTEP', 1, 2, fn_gestep)
}
