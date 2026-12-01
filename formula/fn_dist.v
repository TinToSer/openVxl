module formula

import math

// ---------------------------------------------------------------- Special Functions
// High-precision Lanczos log-gamma, regularized incomplete gamma (series + CF),
// and regularized incomplete beta (Lentz continued fraction).

fn lgamma(z f64) f64 {
	// Lanczos approximation (g=7, n=9) accurate to ~15 digits
	p := [
		0.99999999999980993,
		676.5203681218851,
		-1259.1392167224028,
		771.32342877765313,
		-176.61502916214059,
		12.507343278686905,
		-0.13857109526572012,
		9.9843695780195716e-6,
		1.5056327351493116e-7,
	]
	if z < 0.5 {
		return math.log(math.pi / math.sin(math.pi * z)) - lgamma(1.0 - z)
	}
	zz := z - 1.0
	mut x := p[0]
	for i in 1 .. p.len {
		x += p[i] / (zz + f64(i))
	}
	t := zz + 7.5
	return 0.5 * math.log(2.0 * math.pi) + (zz + 0.5) * math.log(t) - t + math.log(x)
}

fn gamma_val(z f64) !f64 {
	if z <= 0 && z == math.floor(z) {
		return error('#NUM!')
	}
	if z < 0.5 {
		return math.pi / (math.sin(math.pi * z) * math.exp(lgamma(1.0 - z)))
	}
	return math.exp(lgamma(z))
}

fn lbeta(a f64, b f64) f64 {
	return lgamma(a) + lgamma(b) - lgamma(a + b)
}

// Lower regularized incomplete gamma P(a, x)
fn gammainc_p(a f64, x f64) f64 {
	if x <= 0 {
		return 0.0
	}
	if x < a + 1.0 {
		// Series representation
		mut ap := a
		mut sum := 1.0 / a
		mut del := sum
		for _ in 0 .. 400 {
			ap += 1.0
			del *= x / ap
			sum += del
			if math.abs(del) < math.abs(sum) * 1e-14 {
				break
			}
		}
		return sum * math.exp(-x + a * math.log(x) - lgamma(a))
	}
	return 1.0 - gammainc_q(a, x)
}

// Upper regularized incomplete gamma Q(a, x) via modified Lentz CF
fn gammainc_q(a f64, x f64) f64 {
	if x <= 0 {
		return 1.0
	}
	if x < a + 1.0 {
		return 1.0 - gammainc_p(a, x)
	}
	fpmin := 1e-300
	mut b := x + 1.0 - a
	mut c := 1.0 / fpmin
	mut d := 1.0 / b
	mut h := d
	for i in 1 .. 400 {
		an := -f64(i) * (f64(i) - a)
		b += 2.0
		d = an * d + b
		if math.abs(d) < fpmin {
			d = fpmin
		}
		c = b + an / c
		if math.abs(c) < fpmin {
			c = fpmin
		}
		d = 1.0 / d
		del := d * c
		h *= del
		if math.abs(del - 1.0) < 1e-14 {
			break
		}
	}
	return math.exp(-x + a * math.log(x) - lgamma(a)) * h
}

// Regularized incomplete beta I_x(a, b) via Lentz's continued fraction
fn betacf(a f64, b f64, x f64) f64 {
	fpmin := 1e-300
	qab := a + b
	qap := a + 1.0
	qam := a - 1.0
	mut c := 1.0
	mut d := 1.0 - qab * x / qap
	if math.abs(d) < fpmin {
		d = fpmin
	}
	d = 1.0 / d
	mut h := d
	for m in 1 .. 400 {
		fm := f64(m)
		m2 := 2.0 * fm
		mut aa := fm * (b - fm) * x / ((qam + m2) * (a + m2))
		d = 1.0 + aa * d
		if math.abs(d) < fpmin {
			d = fpmin
		}
		c = 1.0 + aa / c
		if math.abs(c) < fpmin {
			c = fpmin
		}
		d = 1.0 / d
		h *= d * c
		aa = -(a + fm) * (qab + fm) * x / ((a + m2) * (qap + m2))
		d = 1.0 + aa * d
		if math.abs(d) < fpmin {
			d = fpmin
		}
		c = 1.0 + aa / c
		if math.abs(c) < fpmin {
			c = fpmin
		}
		d = 1.0 / d
		del := d * c
		h *= del
		if math.abs(del - 1.0) < 1e-14 {
			break
		}
	}
	return h
}

fn betainc(x f64, a f64, b f64) f64 {
	if x <= 0.0 {
		return 0.0
	}
	if x >= 1.0 {
		return 1.0
	}
	bt := math.exp(lgamma(a + b) - lgamma(a) - lgamma(b) + a * math.log(x) + b * math.log(1.0 - x))
	if x < (a + 1.0) / (a + b + 2.0) {
		return bt * betacf(a, b, x) / a
	}
	return 1.0 - bt * betacf(b, a, 1.0 - x) / b
}

// Generic monotone CDF inverter via bracketed bisection
fn invert_cdf(p f64, lo_init f64, hi_init f64, expand_hi bool, cdf fn (f64) f64) f64 {
	mut lo := lo_init
	mut hi := hi_init
	if expand_hi {
		for cdf(hi) < p && hi < 1e15 {
			hi *= 2.0
		}
	}
	for _ in 0 .. 120 {
		mid := 0.5 * (lo + hi)
		if mid == lo || mid == hi {
			break
		}
		if cdf(mid) < p {
			lo = mid
		} else {
			hi = mid
		}
		if math.abs(hi - lo) <= 1e-12 * math.max(1.0, math.abs(mid)) {
			break
		}
	}
	return 0.5 * (lo + hi)
}

// ---------------------------------------------------------------- Gamma & Beta Distributions

fn fn_gamma(mut ev Evaluator, args []Expr) !Value {
	return fin(gamma_val(ev.num(args[0])!)!)
}

fn fn_gammaln(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	if x <= 0 {
		return error('#NUM!')
	}
	return fin(lgamma(x))
}

fn fn_gamma_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	alpha := ev.num(args[1])!
	beta := ev.num(args[2])!
	cum := ev.boolean(args[3])!
	if x < 0 || alpha <= 0 || beta <= 0 {
		return error('#NUM!')
	}
	if cum {
		return fin(gammainc_p(alpha, x / beta))
	}
	if x == 0 {
		if alpha == 1.0 {
			return fin(1.0 / beta)
		}
		return if alpha < 1.0 { error('#NUM!') } else { Value(f64(0)) }
	}
	return fin(math.exp((alpha - 1.0) * math.log(x) - x / beta - alpha * math.log(beta) - lgamma(alpha)))
}

fn fn_gamma_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	alpha := ev.num(args[1])!
	beta := ev.num(args[2])!
	if p < 0 || p >= 1 || alpha <= 0 || beta <= 0 {
		return error('#NUM!')
	}
	if p == 0 {
		return Value(f64(0))
	}
	hi := math.max(alpha * beta * 2.0, 1.0)
	return fin(invert_cdf(p, 0.0, hi, true, fn [alpha, beta] (x f64) f64 {
		return gammainc_p(alpha, x / beta)
	}))
}

fn fn_beta_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	alpha := ev.num(args[1])!
	beta := ev.num(args[2])!
	cum := ev.boolean(args[3])!
	a := ev.opt_num(args, 4, 0)!
	b := ev.opt_num(args, 5, 1)!
	if alpha <= 0 || beta <= 0 || a >= b || x < a || x > b {
		return error('#NUM!')
	}
	z := (x - a) / (b - a)
	if cum {
		return fin(betainc(z, alpha, beta))
	}
	if z == 0 || z == 1 {
		return Value(f64(0))
	}
	return fin(math.exp((alpha - 1.0) * math.log(z) + (beta - 1.0) * math.log(1.0 - z) - lbeta(alpha, beta)) / (b - a))
}

fn fn_beta_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	alpha := ev.num(args[1])!
	beta := ev.num(args[2])!
	a := ev.opt_num(args, 3, 0)!
	b := ev.opt_num(args, 4, 1)!
	if p <= 0 || p >= 1 || alpha <= 0 || beta <= 0 || a >= b {
		return error('#NUM!')
	}
	z := invert_cdf(p, 0.0, 1.0, false, fn [alpha, beta] (x f64) f64 {
		return betainc(x, alpha, beta)
	})
	return fin(a + z * (b - a))
}

// ---------------------------------------------------------------- Student's t Distribution

fn t_cdf(t f64, df f64) f64 {
	x := df / (df + t * t)
	ib := betainc(x, 0.5 * df, 0.5)
	if t >= 0 {
		return 1.0 - 0.5 * ib
	}
	return 0.5 * ib
}

fn t_pdf(t f64, df f64) f64 {
	return math.exp(lgamma(0.5 * (df + 1.0)) - lgamma(0.5 * df) - 0.5 * math.log(df * math.pi) - 0.5 * (df + 1.0) * math.log(1.0 + t * t / df))
}

fn fn_t_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	cum := ev.boolean(args[2])!
	if df < 1 {
		return error('#NUM!')
	}
	return fin(if cum { t_cdf(x, df) } else { t_pdf(x, df) })
}

fn fn_t_dist_2t(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if x < 0 || df < 1 {
		return error('#NUM!')
	}
	return fin(betainc(df / (df + x * x), 0.5 * df, 0.5))
}

fn fn_t_dist_rt(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if df < 1 {
		return error('#NUM!')
	}
	return fin(1.0 - t_cdf(x, df))
}

fn fn_tdist_legacy(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	tails := int(math.floor(ev.num(args[2])!))
	if x < 0 || df < 1 || (tails != 1 && tails != 2) {
		return error('#NUM!')
	}
	p2 := betainc(df / (df + x * x), 0.5 * df, 0.5)
	return fin(if tails == 2 { p2 } else { 0.5 * p2 })
}

fn t_inv_val(p f64, df f64) f64 {
	if p == 0.5 {
		return 0.0
	}
	if p < 0.5 {
		return -t_inv_val(1.0 - p, df)
	}
	return invert_cdf(p, 0.0, 2.0, true, fn [df] (x f64) f64 {
		return t_cdf(x, df)
	})
}

fn fn_t_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if p <= 0 || p >= 1 || df < 1 {
		return error('#NUM!')
	}
	return fin(t_inv_val(p, df))
}

fn fn_t_inv_2t(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if p <= 0 || p > 1 || df < 1 {
		return error('#NUM!')
	}
	return fin(t_inv_val(1.0 - 0.5 * p, df))
}

fn fn_t_test(mut ev Evaluator, args []Expr) !Value {
	a1 := ev.numbers([args[0]])!
	a2 := ev.numbers([args[1]])!
	tails := int(math.floor(ev.num(args[2])!))
	kind := int(math.floor(ev.num(args[3])!))
	if (tails != 1 && tails != 2) || kind < 1 || kind > 3 {
		return error('#NUM!')
	}
	if a1.len < 2 || a2.len < 2 {
		return error('#DIV/0!')
	}
	mut t_stat := 0.0
	mut df := 0.0
	if kind == 1 {
		// Paired t-test
		if a1.len != a2.len {
			return error('#N/A')
		}
		n := a1.len
		mut sum := 0.0
		mut diffs := []f64{len: n}
		for i in 0 .. n {
			diffs[i] = a1[i] - a2[i]
			sum += diffs[i]
		}
		avg := sum / f64(n)
		mut ss := 0.0
		for d in diffs {
			ss += (d - avg) * (d - avg)
		}
		if ss == 0 {
			return error('#DIV/0!')
		}
		se := math.sqrt(ss / f64(n * (n - 1)))
		t_stat = math.abs(avg / se)
		df = f64(n - 1)
	} else {
		n1 := f64(a1.len)
		n2 := f64(a2.len)
		mut m1 := 0.0
		for x in a1 {
			m1 += x
		}
		m1 /= n1
		mut m2 := 0.0
		for x in a2 {
			m2 += x
		}
		m2 /= n2
		mut v1 := 0.0
		for x in a1 {
			v1 += (x - m1) * (x - m1)
		}
		v1 /= (n1 - 1.0)
		mut v2 := 0.0
		for x in a2 {
			v2 += (x - m2) * (x - m2)
		}
		v2 /= (n2 - 1.0)
		if kind == 2 {
			// Two-sample equal variance
			df = n1 + n2 - 2.0
			sp2 := ((n1 - 1.0) * v1 + (n2 - 1.0) * v2) / df
			se := math.sqrt(sp2 * (1.0 / n1 + 1.0 / n2))
			if se == 0 {
				return error('#DIV/0!')
			}
			t_stat = math.abs(m1 - m2) / se
		} else {
			// Welch's unequal variance
			s1 := v1 / n1
			s2 := v2 / n2
			se := math.sqrt(s1 + s2)
			if se == 0 {
				return error('#DIV/0!')
			}
			t_stat = math.abs(m1 - m2) / se
			df = (s1 + s2) * (s1 + s2) / (s1 * s1 / (n1 - 1.0) + s2 * s2 / (n2 - 1.0))
		}
	}
	p2 := betainc(df / (df + t_stat * t_stat), 0.5 * df, 0.5)
	return fin(if tails == 2 { p2 } else { 0.5 * p2 })
}

// ---------------------------------------------------------------- Chi-Square Distribution

fn fn_chisq_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	cum := ev.boolean(args[2])!
	if x < 0 || df < 1 {
		return error('#NUM!')
	}
	k := 0.5 * df
	if cum {
		return fin(gammainc_p(k, 0.5 * x))
	}
	if x == 0 {
		return if df == 2 { Value(f64(0.5)) } else if df < 2 { error('#NUM!') } else { Value(f64(0)) }
	}
	return fin(math.exp((k - 1.0) * math.log(x) - 0.5 * x - k * math.log(2.0) - lgamma(k)))
}

fn fn_chisq_dist_rt(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if x < 0 || df < 1 {
		return error('#NUM!')
	}
	return fin(gammainc_q(0.5 * df, 0.5 * x))
}

fn fn_chisq_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if p < 0 || p >= 1 || df < 1 {
		return error('#NUM!')
	}
	if p == 0 {
		return Value(f64(0))
	}
	k := 0.5 * df
	return fin(invert_cdf(p, 0.0, math.max(df * 2.0, 2.0), true, fn [k] (x f64) f64 {
		return gammainc_p(k, 0.5 * x)
	}))
}

fn fn_chisq_inv_rt(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	df := math.floor(ev.num(args[1])!)
	if p <= 0 || p > 1 || df < 1 {
		return error('#NUM!')
	}
	if p == 1 {
		return Value(f64(0))
	}
	k := 0.5 * df
	return fin(invert_cdf(1.0 - p, 0.0, math.max(df * 2.0, 2.0), true, fn [k] (x f64) f64 {
		return gammainc_p(k, 0.5 * x)
	}))
}

fn fn_chisq_test(mut ev Evaluator, args []Expr) !Value {
	actual := ev.range_array(args[0])!
	expected := ev.range_array(args[1])!
	if actual.rows != expected.rows || actual.cols != expected.cols {
		return error('#N/A')
	}
	mut stat := 0.0
	for i in 0 .. actual.data.len {
		av := actual.data[i]
		evv := expected.data[i]
		if av is f64 && evv is f64 {
			if evv == 0 {
				return error('#DIV/0!')
			}
			d := av - evv
			stat += d * d / evv
		}
	}
	df := if actual.rows > 1 && actual.cols > 1 {
		f64((actual.rows - 1) * (actual.cols - 1))
	} else {
		f64(actual.rows * actual.cols - 1)
	}
	if df < 1 {
		return error('#NUM!')
	}
	return fin(gammainc_q(0.5 * df, 0.5 * stat))
}

// ---------------------------------------------------------------- F Distribution

fn f_cdf(x f64, d1 f64, d2 f64) f64 {
	if x <= 0 {
		return 0.0
	}
	return betainc(d1 * x / (d1 * x + d2), 0.5 * d1, 0.5 * d2)
}

fn fn_f_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	d1 := math.floor(ev.num(args[1])!)
	d2 := math.floor(ev.num(args[2])!)
	cum := ev.boolean(args[3])!
	if x < 0 || d1 < 1 || d2 < 1 {
		return error('#NUM!')
	}
	if cum {
		return fin(f_cdf(x, d1, d2))
	}
	if x == 0 {
		return if d1 == 2 { Value(f64(1.0)) } else if d1 < 2 { error('#NUM!') } else { Value(f64(0)) }
	}
	num := 0.5 * d1 * math.log(d1) + 0.5 * d2 * math.log(d2) + (0.5 * d1 - 1.0) * math.log(x)
	den := lbeta(0.5 * d1, 0.5 * d2) + 0.5 * (d1 + d2) * math.log(d1 * x + d2)
	return fin(math.exp(num - den))
}

fn fn_f_dist_rt(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	d1 := math.floor(ev.num(args[1])!)
	d2 := math.floor(ev.num(args[2])!)
	if x < 0 || d1 < 1 || d2 < 1 {
		return error('#NUM!')
	}
	return fin(1.0 - f_cdf(x, d1, d2))
}

fn fn_f_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	d1 := math.floor(ev.num(args[1])!)
	d2 := math.floor(ev.num(args[2])!)
	if p < 0 || p >= 1 || d1 < 1 || d2 < 1 {
		return error('#NUM!')
	}
	if p == 0 {
		return Value(f64(0))
	}
	return fin(invert_cdf(p, 0.0, 2.0, true, fn [d1, d2] (x f64) f64 {
		return f_cdf(x, d1, d2)
	}))
}

fn fn_f_inv_rt(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	d1 := math.floor(ev.num(args[1])!)
	d2 := math.floor(ev.num(args[2])!)
	if p <= 0 || p > 1 || d1 < 1 || d2 < 1 {
		return error('#NUM!')
	}
	if p == 1 {
		return Value(f64(0))
	}
	return fin(invert_cdf(1.0 - p, 0.0, 2.0, true, fn [d1, d2] (x f64) f64 {
		return f_cdf(x, d1, d2)
	}))
}

// ---------------------------------------------------------------- Other Distributions & Tests

fn fn_weibull_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	alpha := ev.num(args[1])!
	beta := ev.num(args[2])!
	cum := ev.boolean(args[3])!
	if x < 0 || alpha <= 0 || beta <= 0 {
		return error('#NUM!')
	}
	if cum {
		return fin(1.0 - math.exp(-math.pow(x / beta, alpha)))
	}
	return fin((alpha / math.pow(beta, alpha)) * math.pow(x, alpha - 1.0) * math.exp(-math.pow(x / beta, alpha)))
}

fn std_norm_cdf(z f64) f64 {
	return 0.5 * (1.0 + math.erf(z / math.sqrt2))
}

fn std_norm_pdf(z f64) f64 {
	return math.exp(-0.5 * z * z) / math.sqrt(2.0 * math.pi)
}

fn std_norm_inv(p f64) f64 {
	if p == 0.5 {
		return 0.0
	}
	if p < 0.5 {
		return -std_norm_inv(1.0 - p)
	}
	return invert_cdf(p, 0.0, 2.0, true, std_norm_cdf)
}

fn fn_lognorm_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	mu := ev.num(args[1])!
	sd := ev.num(args[2])!
	cum := if args.len > 3 { ev.boolean(args[3])! } else { true }
	if x <= 0 || sd <= 0 {
		return error('#NUM!')
	}
	z := (math.log(x) - mu) / sd
	if cum {
		return fin(std_norm_cdf(z))
	}
	return fin(std_norm_pdf(z) / (x * sd))
}

fn fn_lognorm_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	mu := ev.num(args[1])!
	sd := ev.num(args[2])!
	if p <= 0 || p >= 1 || sd <= 0 {
		return error('#NUM!')
	}
	return fin(math.exp(mu + sd * std_norm_inv(p)))
}

fn log_combin(n f64, k f64) f64 {
	return lgamma(n + 1.0) - lgamma(k + 1.0) - lgamma(n - k + 1.0)
}

fn fn_hypgeom_dist(mut ev Evaluator, args []Expr) !Value {
	ss := math.floor(ev.num(args[0])!)
	ns := math.floor(ev.num(args[1])!)
	ps := math.floor(ev.num(args[2])!)
	np := math.floor(ev.num(args[3])!)
	cum := if args.len > 4 { ev.boolean(args[4])! } else { false }
	if ss < 0 || ns <= 0 || ps < 0 || np <= 0 || ns > np || ps > np {
		return error('#NUM!')
	}
	pmf := fn [ns, ps, np] (k f64) f64 {
		if k < 0 || k > ns || k > ps || ns - k > np - ps {
			return 0.0
		}
		return math.exp(log_combin(ps, k) + log_combin(np - ps, ns - k) - log_combin(np, ns))
	}
	if !cum {
		return fin(pmf(ss))
	}
	mut total := 0.0
	for k in 0 .. int(ss) + 1 {
		total += pmf(f64(k))
	}
	return fin(total)
}

fn fn_negbinom_dist(mut ev Evaluator, args []Expr) !Value {
	nf := math.floor(ev.num(args[0])!)
	ns := math.floor(ev.num(args[1])!)
	p := ev.num(args[2])!
	cum := if args.len > 3 { ev.boolean(args[3])! } else { false }
	if nf < 0 || ns < 1 || p <= 0 || p > 1 {
		return error('#NUM!')
	}
	pmf := fn [ns, p] (k f64) f64 {
		return math.exp(log_combin(k + ns - 1.0, ns - 1.0) + ns * math.log(p) + k * math.log(1.0 - p))
	}
	if !cum {
		return fin(pmf(nf))
	}
	mut total := 0.0
	for k in 0 .. int(nf) + 1 {
		total += pmf(f64(k))
	}
	return fin(total)
}

fn fn_binom_inv(mut ev Evaluator, args []Expr) !Value {
	trials := int(math.floor(ev.num(args[0])!))
	p := ev.num(args[1])!
	alpha := ev.num(args[2])!
	if trials < 0 || p < 0 || p > 1 || alpha <= 0 || alpha >= 1 {
		return error('#NUM!')
	}
	mut cdf := 0.0
	for k in 0 .. trials + 1 {
		pmf := if p == 0 {
			if k == 0 { 1.0 } else { 0.0 }
		} else if p == 1 {
			if k == trials { 1.0 } else { 0.0 }
		} else {
			math.exp(log_combin(f64(trials), f64(k)) + f64(k) * math.log(p) + f64(trials - k) * math.log(1.0 - p))
		}
		cdf += pmf
		if cdf >= alpha {
			return f64(k)
		}
	}
	return f64(trials)
}

fn fn_confidence_norm(mut ev Evaluator, args []Expr) !Value {
	alpha := ev.num(args[0])!
	sd := ev.num(args[1])!
	size := math.floor(ev.num(args[2])!)
	if alpha <= 0 || alpha >= 1 || sd <= 0 || size < 1 {
		return error('#NUM!')
	}
	z := std_norm_inv(1.0 - 0.5 * alpha)
	return fin(z * sd / math.sqrt(size))
}

fn fn_confidence_t(mut ev Evaluator, args []Expr) !Value {
	alpha := ev.num(args[0])!
	sd := ev.num(args[1])!
	size := math.floor(ev.num(args[2])!)
	if alpha <= 0 || alpha >= 1 || sd <= 0 || size <= 1 {
		return error('#NUM!')
	}
	t := t_inv_val(1.0 - 0.5 * alpha, size - 1.0)
	return fin(t * sd / math.sqrt(size))
}

fn fn_z_test(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers([args[0]])!
	x := ev.num(args[1])!
	if nums.len == 0 {
		return error('#N/A')
	}
	mut sum := 0.0
	for v in nums {
		sum += v
	}
	avg := sum / f64(nums.len)
	mut sigma := 0.0
	if args.len > 2 && args[2] !is Missing {
		sigma = ev.num(args[2])!
	} else {
		if nums.len < 2 {
			return error('#DIV/0!')
		}
		mut ss := 0.0
		for v in nums {
			ss += (v - avg) * (v - avg)
		}
		sigma = math.sqrt(ss / f64(nums.len - 1))
	}
	if sigma <= 0 {
		return error('#DIV/0!')
	}
	z := (avg - x) / (sigma / math.sqrt(f64(nums.len)))
	return fin(1.0 - std_norm_cdf(z))
}

fn fn_fisher(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	if x <= -1 || x >= 1 {
		return error('#NUM!')
	}
	return fin(0.5 * math.log((1.0 + x) / (1.0 - x)))
}

fn fn_fisherinv(mut ev Evaluator, args []Expr) !Value {
	y := ev.num(args[0])!
	e2 := math.exp(2.0 * y)
	return fin((e2 - 1.0) / (e2 + 1.0))
}

fn fn_permutationa(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(ev.num(args[0])!)
	k := math.floor(ev.num(args[1])!)
	if n < 0 || k < 0 {
		return error('#NUM!')
	}
	return fin(math.pow(n, k))
}

fn fn_combina(mut ev Evaluator, args []Expr) !Value {
	n := math.floor(ev.num(args[0])!)
	k := math.floor(ev.num(args[1])!)
	if n < 0 || k < 0 {
		return error('#NUM!')
	}
	if n == 0 && k == 0 {
		return Value(f64(1))
	}
	if n == 0 {
		return error('#NUM!')
	}
	return fin(combin(n + k - 1.0, k))
}

fn fn_phi(mut ev Evaluator, args []Expr) !Value {
	return fin(std_norm_pdf(ev.num(args[0])!))
}

fn fn_gauss(mut ev Evaluator, args []Expr) !Value {
	return fin(std_norm_cdf(ev.num(args[0])!) - 0.5)
}

// ---------------------------------------------------------------- Analytics & Regression

fn percentrank_calc(mut ev Evaluator, args []Expr, exclusive bool) !Value {
	mut nums := ev.numbers([args[0]])!
	x := ev.num(args[1])!
	sig := int(math.floor(ev.opt_num(args, 2, 3)!))
	if nums.len == 0 || sig < 1 {
		return error('#NUM!')
	}
	nums.sort()
	if x < nums[0] || x > nums[nums.len - 1] {
		return error('#N/A')
	}
	n := f64(nums.len)
	mut rank := 0.0
	mut exact := false
	for i, v in nums {
		if v == x {
			rank = if exclusive { f64(i + 1) / (n + 1.0) } else if nums.len == 1 { 1.0 } else { f64(i) / (n - 1.0) }
			exact = true
			break
		}
	}
	if !exact {
		// Interpolate between adjacent values
		for i in 0 .. nums.len - 1 {
			if nums[i] < x && x < nums[i + 1] {
				frac := (x - nums[i]) / (nums[i + 1] - nums[i])
				r0 := if exclusive { f64(i + 1) / (n + 1.0) } else { f64(i) / (n - 1.0) }
				r1 := if exclusive { f64(i + 2) / (n + 1.0) } else { f64(i + 1) / (n - 1.0) }
				rank = r0 + frac * (r1 - r0)
				break
			}
		}
	}
	scale := math.pow(10.0, f64(sig))
	return fin(math.trunc(rank * scale) / scale)
}

fn fn_percentrank_inc(mut ev Evaluator, args []Expr) !Value {
	return percentrank_calc(mut ev, args, false)
}

fn fn_percentrank_exc(mut ev Evaluator, args []Expr) !Value {
	return percentrank_calc(mut ev, args, true)
}

fn fn_trimmean(mut ev Evaluator, args []Expr) !Value {
	mut nums := ev.numbers([args[0]])!
	pct := ev.num(args[1])!
	if nums.len == 0 || pct < 0 || pct >= 1 {
		return error('#NUM!')
	}
	nums.sort()
	drop_each := int(math.floor(f64(nums.len) * pct / 2.0))
	if 2 * drop_each >= nums.len {
		return error('#NUM!')
	}
	mut sum := 0.0
	mut cnt := 0
	for i in drop_each .. nums.len - drop_each {
		sum += nums[i]
		cnt++
	}
	return fin(sum / f64(cnt))
}

fn fn_steyx(mut ev Evaluator, args []Expr) !Value {
	ya := ev.range_array(args[0])!
	xa := ev.range_array(args[1])!
	if ya.data.len != xa.data.len {
		return error('#N/A')
	}
	mut xs := []f64{}
	mut ys := []f64{}
	for i in 0 .. xa.data.len {
		xv := xa.data[i]
		yv := ya.data[i]
		if xv is f64 && yv is f64 {
			xs << xv
			ys << yv
		}
	}
	n := xs.len
	if n < 3 {
		return error('#DIV/0!')
	}
	mut mx := 0.0
	mut my := 0.0
	for i in 0 .. n {
		mx += xs[i]
		my += ys[i]
	}
	mx /= f64(n)
	my /= f64(n)
	mut sxx := 0.0
	mut syy := 0.0
	mut sxy := 0.0
	for i in 0 .. n {
		dx := xs[i] - mx
		dy := ys[i] - my
		sxx += dx * dx
		syy += dy * dy
		sxy += dx * dy
	}
	if sxx == 0 {
		return error('#DIV/0!')
	}
	val := (syy - sxy * sxy / sxx) / f64(n - 2)
	return fin(math.sqrt(if val < 0 { 0.0 } else { val }))
}

fn fn_frequency(mut ev Evaluator, args []Expr) !Value {
	data := ev.numbers([args[0]])!
	bins := ev.numbers([args[1]])!
	mut out := new_array(bins.len + 1, 1)
	mut counts := []int{len: bins.len + 1}
	for v in data {
		mut placed := false
		for i, b in bins {
			if v <= b {
				counts[i]++
				placed = true
				break
			}
		}
		if !placed {
			counts[bins.len]++
		}
	}
	for i, c in counts {
		out.set(i, 0, f64(c))
	}
	return out
}

fn fn_aggregate(mut ev Evaluator, args []Expr) !Value {
	fn_num := int(math.floor(ev.num(args[0])!))
	opt := int(math.floor(ev.num(args[1])!))
	if fn_num < 1 || fn_num > 19 || opt < 0 || opt > 7 {
		return error('#VALUE!')
	}
	ignore_errs := opt in [2, 3, 6, 7]
	// Gather numbers, optionally ignoring errors
	mut nums := []f64{}
	has_k := fn_num >= 14
	val_end := if has_k { args.len - 1 } else { args.len }
	for i in 2 .. val_end {
		v := ev.eval(args[i])
		for x in ev.flat(v) {
			match x {
				f64 {
					nums << x
				}
				FErr {
					if !ignore_errs {
						return error(x.kind.text())
					}
				}
				else {}
			}
		}
	}
	if has_k {
		if args.len < 4 {
			return error('#VALUE!')
		}
		k := ev.num(args[args.len - 1])!
		if nums.len == 0 {
			return error('#NUM!')
		}
		nums.sort()
		match fn_num {
			14 { // LARGE
				ki := int(math.floor(k))
				if ki < 1 || ki > nums.len {
					return error('#NUM!')
				}
				return nums[nums.len - ki]
			}
			15 { // SMALL
				ki := int(math.floor(k))
				if ki < 1 || ki > nums.len {
					return error('#NUM!')
				}
				return nums[ki - 1]
			}
			16 { // PERCENTILE.INC
				if k < 0 || k > 1 {
					return error('#NUM!')
				}
				idx := k * f64(nums.len - 1)
				lo := int(math.floor(idx))
				hi := int(math.ceil(idx))
				return nums[lo] + (idx - f64(lo)) * (nums[hi] - nums[lo])
			}
			17 { // QUARTILE.INC
				qi := int(math.floor(k))
				if qi < 0 || qi > 4 {
					return error('#NUM!')
				}
				p := f64(qi) * 0.25
				idx := p * f64(nums.len - 1)
				lo := int(math.floor(idx))
				hi := int(math.ceil(idx))
				return nums[lo] + (idx - f64(lo)) * (nums[hi] - nums[lo])
			}
			18 { // PERCENTILE.EXC
				if k <= 0 || k >= 1 {
					return error('#NUM!')
				}
				pos := k * f64(nums.len + 1)
				if pos < 1 || pos > f64(nums.len) {
					return error('#NUM!')
				}
				lo := int(math.floor(pos)) - 1
				hi := int(math.ceil(pos)) - 1
				return nums[lo] + (pos - math.floor(pos)) * (nums[hi] - nums[lo])
			}
			19 { // QUARTILE.EXC
				qi := int(math.floor(k))
				if qi < 1 || qi > 3 {
					return error('#NUM!')
				}
				pos := f64(qi) * 0.25 * f64(nums.len + 1)
				if pos < 1 || pos > f64(nums.len) {
					return error('#NUM!')
				}
				lo := int(math.floor(pos)) - 1
				hi := int(math.ceil(pos)) - 1
				return nums[lo] + (pos - math.floor(pos)) * (nums[hi] - nums[lo])
			}
			else {
				return error('#VALUE!')
			}
		}
	}
	match fn_num {
		1 { // AVERAGE
			if nums.len == 0 {
				return error('#DIV/0!')
			}
			mut s := 0.0
			for x in nums {
				s += x
			}
			return fin(s / f64(nums.len))
		}
		2 { // COUNT
			return f64(nums.len)
		}
		3 { // COUNTA
			mut n := 0
			for i in 2 .. args.len {
				for x in ev.flat(ev.eval(args[i])) {
					if x is FErr {
						if !ignore_errs {
							return error(x.kind.text())
						}
						continue
					}
					if x !is Blank {
						n++
					}
				}
			}
			return f64(n)
		}
		4 { // MAX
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
		5 { // MIN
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
		6 { // PRODUCT
			if nums.len == 0 {
				return Value(f64(0))
			}
			mut p := 1.0
			for x in nums {
				p *= x
			}
			return fin(p)
		}
		7 { // STDEV.S
			return fin(math.sqrt(db_var_calc(nums, true)!))
		}
		8 { // STDEV.P
			return fin(math.sqrt(db_var_calc(nums, false)!))
		}
		9 { // SUM
			mut s := 0.0
			for x in nums {
				s += x
			}
			return fin(s)
		}
		10 { // VAR.S
			return fin(db_var_calc(nums, true)!)
		}
		11 { // VAR.P
			return fin(db_var_calc(nums, false)!)
		}
		12 { // MEDIAN
			if nums.len == 0 {
				return error('#NUM!')
			}
			nums.sort()
			mid := nums.len / 2
			return if nums.len % 2 == 1 { nums[mid] } else { 0.5 * (nums[mid - 1] + nums[mid]) }
		}
		13 { // MODE.SNGL
			if nums.len == 0 {
				return error('#N/A')
			}
			mut best_val := nums[0]
			mut best_cnt := 1
			for i, v in nums {
				mut c := 0
				for j in i .. nums.len {
					if nums[j] == v {
						c++
					}
				}
				if c > best_cnt {
					best_cnt = c
					best_val = v
				}
			}
			if best_cnt < 2 {
				return error('#N/A')
			}
			return best_val
		}
		else {
			return error('#VALUE!')
		}
	}
}

fn simple_ols(xs []f64, ys []f64, with_const bool) !(f64, f64) {
	n := xs.len
	if n == 0 || n != ys.len {
		return error('#REF!')
	}
	if !with_const {
		mut sxx := 0.0
		mut sxy := 0.0
		for i in 0 .. n {
			sxx += xs[i] * xs[i]
			sxy += xs[i] * ys[i]
		}
		if sxx == 0 {
			return error('#DIV/0!')
		}
		return sxy / sxx, 0.0
	}
	mut mx := 0.0
	mut my := 0.0
	for i in 0 .. n {
		mx += xs[i]
		my += ys[i]
	}
	mx /= f64(n)
	my /= f64(n)
	mut sxx := 0.0
	mut sxy := 0.0
	for i in 0 .. n {
		sxx += (xs[i] - mx) * (xs[i] - mx)
		sxy += (xs[i] - mx) * (ys[i] - my)
	}
	if sxx == 0 {
		return error('#DIV/0!')
	}
	slope := sxy / sxx
	intercept := my - slope * mx
	return slope, intercept
}

fn fn_linest(mut ev Evaluator, args []Expr) !Value {
	ys := ev.numbers([args[0]])!
	mut xs := []f64{}
	if args.len > 1 && args[1] !is Missing {
		xs = ev.numbers([args[1]])!
	} else {
		for i in 0 .. ys.len {
			xs << f64(i + 1)
		}
	}
	with_const := ev.opt_bool(args, 2, true)!
	slope, intercept := simple_ols(xs, ys, with_const)!
	mut out := new_array(1, 2)
	out.set(0, 0, fin(slope))
	out.set(0, 1, fin(intercept))
	return out
}

fn fn_trend(mut ev Evaluator, args []Expr) !Value {
	ys := ev.numbers([args[0]])!
	mut xs := []f64{}
	if args.len > 1 && args[1] !is Missing {
		xs = ev.numbers([args[1]])!
	} else {
		for i in 0 .. ys.len {
			xs << f64(i + 1)
		}
	}
	with_const := ev.opt_bool(args, 3, true)!
	slope, intercept := simple_ols(xs, ys, with_const)!
	mut new_xs := Array{}
	if args.len > 2 && args[2] !is Missing {
		new_xs = ev.range_array(args[2])!
	} else {
		new_xs = new_array(xs.len, 1)
		for i, x in xs {
			new_xs.set(i, 0, x)
		}
	}
	mut out := new_array(new_xs.rows, new_xs.cols)
	for i, v in new_xs.data {
		x := to_num(v)!
		out.data[i] = fin(slope * x + intercept)
	}
	return out
}

fn fn_growth(mut ev Evaluator, args []Expr) !Value {
	ys := ev.numbers([args[0]])!
	mut ln_ys := []f64{cap: ys.len}
	for y in ys {
		if y <= 0 {
			return error('#NUM!')
		}
		ln_ys << math.log(y)
	}
	mut xs := []f64{}
	if args.len > 1 && args[1] !is Missing {
		xs = ev.numbers([args[1]])!
	} else {
		for i in 0 .. ys.len {
			xs << f64(i + 1)
		}
	}
	with_const := ev.opt_bool(args, 3, true)!
	slope, intercept := simple_ols(xs, ln_ys, with_const)!
	mut new_xs := Array{}
	if args.len > 2 && args[2] !is Missing {
		new_xs = ev.range_array(args[2])!
	} else {
		new_xs = new_array(xs.len, 1)
		for i, x in xs {
			new_xs.set(i, 0, x)
		}
	}
	mut out := new_array(new_xs.rows, new_xs.cols)
	for i, v in new_xs.data {
		x := to_num(v)!
		out.data[i] = fin(math.exp(slope * x + intercept))
	}
	return out
}

fn reg_dist(mut m map[string]FnSpec) {
	reg(mut m, 'GAMMA', 1, 1, fn_gamma)
	reg(mut m, 'GAMMALN', 1, 1, fn_gammaln)
	reg(mut m, 'GAMMALN.PRECISE', 1, 1, fn_gammaln)
	reg(mut m, 'GAMMA.DIST', 4, 4, fn_gamma_dist)
	reg(mut m, 'GAMMADIST', 4, 4, fn_gamma_dist)
	reg(mut m, 'GAMMA.INV', 3, 3, fn_gamma_inv)
	reg(mut m, 'GAMMAINV', 3, 3, fn_gamma_inv)
	reg(mut m, 'BETA.DIST', 4, 6, fn_beta_dist)
	reg(mut m, 'BETA.INV', 3, 5, fn_beta_inv)
	reg(mut m, 'BETAINV', 3, 5, fn_beta_inv)
	reg(mut m, 'T.DIST', 3, 3, fn_t_dist)
	reg(mut m, 'T.DIST.2T', 2, 2, fn_t_dist_2t)
	reg(mut m, 'T.DIST.RT', 2, 2, fn_t_dist_rt)
	reg(mut m, 'TDIST', 3, 3, fn_tdist_legacy)
	reg(mut m, 'T.INV', 2, 2, fn_t_inv)
	reg(mut m, 'T.INV.2T', 2, 2, fn_t_inv_2t)
	reg(mut m, 'TINV', 2, 2, fn_t_inv_2t)
	reg(mut m, 'T.TEST', 4, 4, fn_t_test)
	reg(mut m, 'TTEST', 4, 4, fn_t_test)
	reg(mut m, 'CHISQ.DIST', 3, 3, fn_chisq_dist)
	reg(mut m, 'CHISQ.DIST.RT', 2, 2, fn_chisq_dist_rt)
	reg(mut m, 'CHIDIST', 2, 2, fn_chisq_dist_rt)
	reg(mut m, 'CHISQ.INV', 2, 2, fn_chisq_inv)
	reg(mut m, 'CHISQ.INV.RT', 2, 2, fn_chisq_inv_rt)
	reg(mut m, 'CHIINV', 2, 2, fn_chisq_inv_rt)
	reg(mut m, 'CHISQ.TEST', 2, 2, fn_chisq_test)
	reg(mut m, 'CHITEST', 2, 2, fn_chisq_test)
	reg(mut m, 'F.DIST', 4, 4, fn_f_dist)
	reg(mut m, 'F.DIST.RT', 3, 3, fn_f_dist_rt)
	reg(mut m, 'FDIST', 3, 3, fn_f_dist_rt)
	reg(mut m, 'F.INV', 3, 3, fn_f_inv)
	reg(mut m, 'F.INV.RT', 3, 3, fn_f_inv_rt)
	reg(mut m, 'FINV', 3, 3, fn_f_inv_rt)
	reg(mut m, 'WEIBULL.DIST', 4, 4, fn_weibull_dist)
	reg(mut m, 'WEIBULL', 4, 4, fn_weibull_dist)
	reg(mut m, 'LOGNORM.DIST', 3, 4, fn_lognorm_dist)
	reg(mut m, 'LOGNORMDIST', 3, 3, fn_lognorm_dist)
	reg(mut m, 'LOGNORM.INV', 3, 3, fn_lognorm_inv)
	reg(mut m, 'LOGINV', 3, 3, fn_lognorm_inv)
	reg(mut m, 'HYPGEOM.DIST', 5, 5, fn_hypgeom_dist)
	reg(mut m, 'HYPGEOMDIST', 4, 4, fn_hypgeom_dist)
	reg(mut m, 'NEGBINOM.DIST', 4, 4, fn_negbinom_dist)
	reg(mut m, 'NEGBINOMDIST', 3, 3, fn_negbinom_dist)
	reg(mut m, 'BINOM.INV', 3, 3, fn_binom_inv)
	reg(mut m, 'CRITBINOM', 3, 3, fn_binom_inv)
	reg(mut m, 'CONFIDENCE.NORM', 3, 3, fn_confidence_norm)
	reg(mut m, 'CONFIDENCE', 3, 3, fn_confidence_norm)
	reg(mut m, 'CONFIDENCE.T', 3, 3, fn_confidence_t)
	reg(mut m, 'Z.TEST', 2, 3, fn_z_test)
	reg(mut m, 'ZTEST', 2, 3, fn_z_test)
	reg(mut m, 'FISHER', 1, 1, fn_fisher)
	reg(mut m, 'FISHERINV', 1, 1, fn_fisherinv)
	reg(mut m, 'PERMUTATIONA', 2, 2, fn_permutationa)
	reg(mut m, 'COMBINA', 2, 2, fn_combina)
	reg(mut m, 'PHI', 1, 1, fn_phi)
	reg(mut m, 'GAUSS', 1, 1, fn_gauss)
	reg(mut m, 'PERCENTRANK', 2, 3, fn_percentrank_inc)
	reg(mut m, 'PERCENTRANK.INC', 2, 3, fn_percentrank_inc)
	reg(mut m, 'PERCENTRANK.EXC', 2, 3, fn_percentrank_exc)
	reg(mut m, 'TRIMMEAN', 2, 2, fn_trimmean)
	reg(mut m, 'STEYX', 2, 2, fn_steyx)
	reg(mut m, 'FREQUENCY', 2, 2, fn_frequency)
	reg(mut m, 'AGGREGATE', 3, -1, fn_aggregate)
	reg(mut m, 'LINEST', 1, 4, fn_linest)
	reg(mut m, 'TREND', 1, 4, fn_trend)
	reg(mut m, 'GROWTH', 1, 4, fn_growth)
}
