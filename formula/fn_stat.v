module formula

import math

fn fn_average(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for x in nums {
		s += x
	}
	return s / f64(nums.len)
}

fn fn_averagea(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers_a(args)!
	if nums.len == 0 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for x in nums {
		s += x
	}
	return s / f64(nums.len)
}

fn fn_count(mut ev Evaluator, args []Expr) !Value {
	mut n := 0
	for a in args {
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				if x is f64 {
					n++
				}
			}
		} else if v is f64 || v is bool {
			n++
		} else if v is string {
			if parse_number_text(v) != none {
				n++
			}
		}
	}
	return f64(n)
}

fn fn_counta(mut ev Evaluator, args []Expr) !Value {
	mut n := 0
	for a in args {
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				if x !is Blank {
					n++
				}
			}
		} else if v !is Blank {
			n++
		}
	}
	return f64(n)
}

fn fn_countblank(mut ev Evaluator, args []Expr) !Value {
	mut n := 0
	for x in ev.flat(ev.eval(args[0])) {
		if x is Blank {
			n++
		} else if x is string && x == '' {
			n++
		}
	}
	return f64(n)
}

fn fn_countif(mut ev Evaluator, args []Expr) !Value {
	mask, _ := criteria_mask(mut ev, args[0], args[1])!
	mut n := 0
	for m in mask {
		if m {
			n++
		}
	}
	return f64(n)
}

fn fn_countifs(mut ev Evaluator, args []Expr) !Value {
	if args.len < 2 || args.len % 2 != 0 {
		return error('#VALUE!')
	}
	mask := ifs_mask(mut ev, args, 0)!
	mut n := 0
	for m in mask {
		if m {
			n++
		}
	}
	return f64(n)
}

fn fn_averageif(mut ev Evaluator, args []Expr) !Value {
	mask, rng := criteria_mask(mut ev, args[0], args[1])!
	vals := if args.len > 2 { ev.sized_like(args[2], rng)! } else { rng }
	mut s := 0.0
	mut n := 0
	for i, m in mask {
		if m && i < vals.data.len {
			x := vals.data[i]
			if x is f64 {
				s += x
				n++
			}
		}
	}
	if n == 0 {
		return error('#DIV/0!')
	}
	return s / f64(n)
}

fn if_values(mut ev Evaluator, args []Expr) ![]f64 {
	if args.len < 3 || args.len % 2 == 0 {
		return error('#VALUE!')
	}
	mask := ifs_mask(mut ev, args, 1)!
	vals := ev.range_array(args[0])!
	if vals.data.len != mask.len {
		return error('#VALUE!')
	}
	mut out := []f64{}
	for i, m in mask {
		if m {
			x := vals.data[i]
			if x is f64 {
				out << x
			}
		}
	}
	return out
}

fn fn_averageifs(mut ev Evaluator, args []Expr) !Value {
	nums := if_values(mut ev, args)!
	if nums.len == 0 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for x in nums {
		s += x
	}
	return s / f64(nums.len)
}

fn fn_maxifs(mut ev Evaluator, args []Expr) !Value {
	nums := if_values(mut ev, args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums {
		if x > m {
			m = x
		}
	}
	return m
}

fn fn_minifs(mut ev Evaluator, args []Expr) !Value {
	nums := if_values(mut ev, args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums {
		if x < m {
			m = x
		}
	}
	return m
}

fn fn_max(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums {
		if x > m {
			m = x
		}
	}
	return m
}

fn fn_min(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums {
		if x < m {
			m = x
		}
	}
	return m
}

fn fn_maxa(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers_a(args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums {
		if x > m {
			m = x
		}
	}
	return m
}

fn fn_mina(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers_a(args)!
	if nums.len == 0 {
		return Value(f64(0))
	}
	mut m := nums[0]
	for x in nums {
		if x < m {
			m = x
		}
	}
	return m
}

fn sorted_nums(mut ev Evaluator, e Expr) ![]f64 {
	mut nums := ev.numbers([e])!
	nums.sort()
	return nums
}

fn fn_median(mut ev Evaluator, args []Expr) !Value {
	mut nums := ev.numbers(args)!
	if nums.len == 0 {
		return error('#NUM!')
	}
	nums.sort()
	n := nums.len
	return if n % 2 == 1 { nums[n / 2] } else { (nums[n / 2 - 1] + nums[n / 2]) / 2 }
}

fn fn_mode(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	mut counts := map[string]int{}
	mut best := 0
	mut best_v := 0.0
	for x in nums {
		k := '${x}'
		counts[k]++
	}
	for x in nums {
		c := counts['${x}']
		if c > best {
			best = c
			best_v = x
		}
	}
	if best < 2 {
		return error('#N/A')
	}
	return best_v
}

fn fn_large(mut ev Evaluator, args []Expr) !Value {
	mut nums := sorted_nums(mut ev, args[0])!
	k := int(ev.num(args[1])!)
	if k < 1 || k > nums.len {
		return error('#NUM!')
	}
	return nums[nums.len - k]
}

fn fn_small(mut ev Evaluator, args []Expr) !Value {
	nums := sorted_nums(mut ev, args[0])!
	k := int(ev.num(args[1])!)
	if k < 1 || k > nums.len {
		return error('#NUM!')
	}
	return nums[k - 1]
}

fn rank_of(mut ev Evaluator, args []Expr, avg bool) !Value {
	x := ev.num(args[0])!
	nums := ev.numbers([args[1]])!
	desc := ev.opt_num(args, 2, 0)! == 0
	mut greater := 0
	mut equal := 0
	for n in nums {
		if n == x {
			equal++
		} else if (desc && n > x) || (!desc && n < x) {
			greater++
		}
	}
	if equal == 0 {
		return error('#N/A')
	}
	if avg {
		return f64(greater) + (f64(equal) + 1.0) / 2.0
	}
	return f64(greater + 1)
}

fn fn_rank(mut ev Evaluator, args []Expr) !Value {
	return rank_of(mut ev, args, false)
}

fn fn_rank_avg(mut ev Evaluator, args []Expr) !Value {
	return rank_of(mut ev, args, true)
}

fn percentile_inc(sorted []f64, k f64) f64 {
	pos := k * f64(sorted.len - 1)
	lo := int(math.floor(pos))
	hi := int(math.ceil(pos))
	if lo == hi {
		return sorted[lo]
	}
	return sorted[lo] + (pos - f64(lo)) * (sorted[hi] - sorted[lo])
}

fn percentile_exc(sorted []f64, k f64) !f64 {
	n := f64(sorted.len)
	if k < 1.0 / (n + 1.0) || k > n / (n + 1.0) {
		return error('#NUM!')
	}
	pos := k * (n + 1.0) - 1.0
	lo := int(math.floor(pos))
	hi := int(math.ceil(pos))
	if lo == hi {
		return sorted[lo]
	}
	return sorted[lo] + (pos - f64(lo)) * (sorted[hi] - sorted[lo])
}

fn fn_percentile(mut ev Evaluator, args []Expr) !Value {
	nums := sorted_nums(mut ev, args[0])!
	k := ev.num(args[1])!
	if nums.len == 0 || k < 0 || k > 1 {
		return error('#NUM!')
	}
	return percentile_inc(nums, k)
}

fn fn_percentile_exc(mut ev Evaluator, args []Expr) !Value {
	nums := sorted_nums(mut ev, args[0])!
	k := ev.num(args[1])!
	if nums.len == 0 {
		return error('#NUM!')
	}
	return percentile_exc(nums, k)!
}

fn fn_quartile(mut ev Evaluator, args []Expr) !Value {
	nums := sorted_nums(mut ev, args[0])!
	q := int(ev.num(args[1])!)
	if nums.len == 0 || q < 0 || q > 4 {
		return error('#NUM!')
	}
	return percentile_inc(nums, f64(q) / 4.0)
}

fn fn_quartile_exc(mut ev Evaluator, args []Expr) !Value {
	nums := sorted_nums(mut ev, args[0])!
	q := int(ev.num(args[1])!)
	if nums.len == 0 || q < 1 || q > 3 {
		return error('#NUM!')
	}
	return percentile_exc(nums, f64(q) / 4.0)!
}

fn mean(nums []f64) f64 {
	mut s := 0.0
	for x in nums {
		s += x
	}
	return s / f64(nums.len)
}

fn variance(nums []f64, sample bool) !f64 {
	n := nums.len
	if n == 0 || (sample && n < 2) {
		return error('#DIV/0!')
	}
	m := mean(nums)
	mut ss := 0.0
	for x in nums {
		ss += (x - m) * (x - m)
	}
	return ss / f64(if sample {
		n - 1
	} else {
		n
	})
}

fn fn_var_s(mut ev Evaluator, args []Expr) !Value {
	return variance(ev.numbers(args)!, true)!
}

fn fn_var_p(mut ev Evaluator, args []Expr) !Value {
	return variance(ev.numbers(args)!, false)!
}

fn fn_stdev_s(mut ev Evaluator, args []Expr) !Value {
	return math.sqrt(variance(ev.numbers(args)!, true)!)
}

fn fn_stdev_p(mut ev Evaluator, args []Expr) !Value {
	return math.sqrt(variance(ev.numbers(args)!, false)!)
}

fn fn_devsq(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return error('#NUM!')
	}
	m := mean(nums)
	mut ss := 0.0
	for x in nums {
		ss += (x - m) * (x - m)
	}
	return ss
}

fn fn_avedev(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return error('#NUM!')
	}
	m := mean(nums)
	mut s := 0.0
	for x in nums {
		s += math.abs(x - m)
	}
	return s / f64(nums.len)
}

fn fn_geomean(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return error('#NUM!')
	}
	mut s := 0.0
	for x in nums {
		if x <= 0 {
			return error('#NUM!')
		}
		s += math.log(x)
	}
	return math.exp(s / f64(nums.len))
}

fn fn_harmean(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	if nums.len == 0 {
		return error('#N/A')
	}
	mut s := 0.0
	for x in nums {
		if x <= 0 {
			return error('#NUM!')
		}
		s += 1.0 / x
	}
	return f64(nums.len) / s
}

fn fn_skew(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	n := f64(nums.len)
	if nums.len < 3 {
		return error('#DIV/0!')
	}
	m := mean(nums)
	sd := math.sqrt(variance(nums, true)!)
	if sd == 0 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for x in nums {
		s += math.pow((x - m) / sd, 3)
	}
	return n / ((n - 1) * (n - 2)) * s
}

fn fn_kurt(mut ev Evaluator, args []Expr) !Value {
	nums := ev.numbers(args)!
	n := f64(nums.len)
	if nums.len < 4 {
		return error('#DIV/0!')
	}
	m := mean(nums)
	sd := math.sqrt(variance(nums, true)!)
	if sd == 0 {
		return error('#DIV/0!')
	}
	mut s := 0.0
	for x in nums {
		s += math.pow((x - m) / sd, 4)
	}
	return n * (n + 1) / ((n - 1) * (n - 2) * (n - 3)) * s - 3 * (n - 1) * (n - 1) / ((n - 2) * (n - 3))
}

// paired returns the numeric pairs of two equally sized ranges.
fn paired(mut ev Evaluator, a Expr, b Expr) !([]f64, []f64) {
	x := ev.range_array(a)!
	y := ev.range_array(b)!
	if x.data.len != y.data.len {
		return error('#N/A')
	}
	mut xs := []f64{}
	mut ys := []f64{}
	for i in 0 .. x.data.len {
		xv := x.data[i]
		yv := y.data[i]
		if xv is f64 && yv is f64 {
			xs << xv
			ys << yv
		}
	}
	if xs.len == 0 {
		return error('#DIV/0!')
	}
	return xs, ys
}

fn covariance(xs []f64, ys []f64, sample bool) !f64 {
	n := xs.len
	if n == 0 || (sample && n < 2) {
		return error('#DIV/0!')
	}
	mx := mean(xs)
	my := mean(ys)
	mut s := 0.0
	for i in 0 .. n {
		s += (xs[i] - mx) * (ys[i] - my)
	}
	return s / f64(if sample {
		n - 1
	} else {
		n
	})
}

fn fn_covar_p(mut ev Evaluator, args []Expr) !Value {
	xs, ys := paired(mut ev, args[0], args[1])!
	return covariance(xs, ys, false)!
}

fn fn_covar_s(mut ev Evaluator, args []Expr) !Value {
	xs, ys := paired(mut ev, args[0], args[1])!
	return covariance(xs, ys, true)!
}

fn fn_correl(mut ev Evaluator, args []Expr) !Value {
	xs, ys := paired(mut ev, args[0], args[1])!
	cov := covariance(xs, ys, false)!
	sx := math.sqrt(variance(xs, false)!)
	sy := math.sqrt(variance(ys, false)!)
	if sx == 0 || sy == 0 {
		return error('#DIV/0!')
	}
	return cov / (sx * sy)
}

fn fn_rsq(mut ev Evaluator, args []Expr) !Value {
	r := fn_correl(mut ev, args)!
	v := r as f64
	return v * v
}

fn regression(xs []f64, ys []f64) !(f64, f64) {
	vx := variance(xs, false)!
	if vx == 0 {
		return error('#DIV/0!')
	}
	slope := covariance(xs, ys, false)! / vx
	return slope, mean(ys) - slope * mean(xs)
}

fn fn_slope(mut ev Evaluator, args []Expr) !Value {
	ys, xs := paired(mut ev, args[0], args[1])!
	s, _ := regression(xs, ys)!
	return s
}

fn fn_intercept(mut ev Evaluator, args []Expr) !Value {
	ys, xs := paired(mut ev, args[0], args[1])!
	_, i := regression(xs, ys)!
	return i
}

fn fn_forecast(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	ys, xs := paired(mut ev, args[1], args[2])!
	s, i := regression(xs, ys)!
	return i + s * x
}

fn fn_standardize(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	m := ev.num(args[1])!
	sd := ev.num(args[2])!
	if sd <= 0 {
		return error('#NUM!')
	}
	return (x - m) / sd
}

fn norm_cdf(z f64) f64 {
	return 0.5 * math.erfc(-z / math.sqrt2)
}

fn norm_pdf(z f64) f64 {
	return math.exp(-0.5 * z * z) / math.sqrt(2.0 * math.pi)
}

// norm_inv is the inverse of the standard normal CDF (Acklam's algorithm plus one
// Halley refinement step).
fn norm_inv(p f64) f64 {
	a := [-3.969683028665376e+01, 2.209460984245205e+02, -2.759285104469687e+02,
		1.383577518672690e+02, -3.066479806614716e+01, 2.506628277459239e+00]
	b := [-5.447609879822406e+01, 1.615858368580409e+02, -1.556989798598866e+02,
		6.680131188771972e+01, -1.328068155288572e+01]
	c := [-7.784894002430293e-03, -3.223964580411365e-01, -2.400758277161838e+00,
		-2.549732539343734e+00, 4.374664141464968e+00, 2.938163982698783e+00]
	d := [7.784695709041462e-03, 3.224671290700398e-01, 2.445134137142996e+00, 3.754408661907416e+00]
	plow := 0.02425
	phigh := 1 - plow
	mut x := 0.0
	if p < plow {
		q := math.sqrt(-2 * math.log(p))
		x = (((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / (
			(((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
	} else if p <= phigh {
		q := p - 0.5
		r := q * q
		x = (((((a[0] * r + a[1]) * r + a[2]) * r + a[3]) * r + a[4]) * r + a[5]) * q / (
			((((b[0] * r + b[1]) * r + b[2]) * r + b[3]) * r + b[4]) * r + 1)
	} else {
		q := math.sqrt(-2 * math.log(1 - p))
		x = -(((((c[0] * q + c[1]) * q + c[2]) * q + c[3]) * q + c[4]) * q + c[5]) / (
			(((d[0] * q + d[1]) * q + d[2]) * q + d[3]) * q + 1)
	}
	e := norm_cdf(x) - p
	u := e * math.sqrt(2 * math.pi) * math.exp(x * x / 2)
	return x - u / (1 + x * u / 2)
}

fn fn_norm_s_dist(mut ev Evaluator, args []Expr) !Value {
	z := ev.num(args[0])!
	cum := ev.opt_bool(args, 1, true)!
	return if cum { norm_cdf(z) } else { norm_pdf(z) }
}

fn fn_norm_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	m := ev.num(args[1])!
	sd := ev.num(args[2])!
	cum := ev.boolean(args[3])!
	if sd <= 0 {
		return error('#NUM!')
	}
	z := (x - m) / sd
	return if cum { norm_cdf(z) } else { norm_pdf(z) / sd }
}

fn fn_norm_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	m := ev.num(args[1])!
	sd := ev.num(args[2])!
	if p <= 0 || p >= 1 || sd <= 0 {
		return error('#NUM!')
	}
	return m + sd * norm_inv(p)
}

fn fn_norm_s_inv(mut ev Evaluator, args []Expr) !Value {
	p := ev.num(args[0])!
	if p <= 0 || p >= 1 {
		return error('#NUM!')
	}
	return norm_inv(p)
}

fn fn_expon_dist(mut ev Evaluator, args []Expr) !Value {
	x := ev.num(args[0])!
	l := ev.num(args[1])!
	cum := ev.boolean(args[2])!
	if x < 0 || l <= 0 {
		return error('#NUM!')
	}
	return if cum { 1 - math.exp(-l * x) } else { l * math.exp(-l * x) }
}

fn fn_poisson_dist(mut ev Evaluator, args []Expr) !Value {
	x := math.floor(ev.num(args[0])!)
	mean_ := ev.num(args[1])!
	cum := ev.boolean(args[2])!
	if x < 0 || mean_ < 0 {
		return error('#NUM!')
	}
	pmf := fn [mean_] (k f64) f64 {
		return math.exp(-mean_ + k * math.log(mean_) - math.log_gamma(k + 1))
	}
	if !cum {
		return pmf(x)
	}
	mut s := 0.0
	for k in 0 .. int(x) + 1 {
		s += pmf(f64(k))
	}
	return s
}

fn fn_binom_dist(mut ev Evaluator, args []Expr) !Value {
	k := math.floor(ev.num(args[0])!)
	n := math.floor(ev.num(args[1])!)
	p := ev.num(args[2])!
	cum := ev.boolean(args[3])!
	if k < 0 || k > n || p < 0 || p > 1 {
		return error('#NUM!')
	}
	pmf := fn [n, p] (i f64) f64 {
		return combin(n, i) * math.pow(p, i) * math.pow(1 - p, n - i)
	}
	if !cum {
		return pmf(k)
	}
	mut s := 0.0
	for i in 0 .. int(k) + 1 {
		s += pmf(f64(i))
	}
	return s
}

fn reg_stat(mut m map[string]FnSpec) {
	reg(mut m, 'AVERAGE', 1, -1, fn_average)
	reg(mut m, 'AVERAGEA', 1, -1, fn_averagea)
	reg(mut m, 'COUNT', 1, -1, fn_count)
	reg(mut m, 'COUNTA', 1, -1, fn_counta)
	reg(mut m, 'COUNTBLANK', 1, 1, fn_countblank)
	reg(mut m, 'COUNTIF', 2, 2, fn_countif)
	reg(mut m, 'COUNTIFS', 2, -1, fn_countifs)
	reg(mut m, 'AVERAGEIF', 2, 3, fn_averageif)
	reg(mut m, 'AVERAGEIFS', 3, -1, fn_averageifs)
	reg(mut m, 'MAXIFS', 3, -1, fn_maxifs)
	reg(mut m, 'MINIFS', 3, -1, fn_minifs)
	reg(mut m, 'MAX', 1, -1, fn_max)
	reg(mut m, 'MIN', 1, -1, fn_min)
	reg(mut m, 'MAXA', 1, -1, fn_maxa)
	reg(mut m, 'MINA', 1, -1, fn_mina)
	reg(mut m, 'MEDIAN', 1, -1, fn_median)
	reg(mut m, 'MODE', 1, -1, fn_mode)
	reg(mut m, 'MODE.SNGL', 1, -1, fn_mode)
	reg(mut m, 'LARGE', 2, 2, fn_large)
	reg(mut m, 'SMALL', 2, 2, fn_small)
	reg(mut m, 'RANK', 2, 3, fn_rank)
	reg(mut m, 'RANK.EQ', 2, 3, fn_rank)
	reg(mut m, 'RANK.AVG', 2, 3, fn_rank_avg)
	reg(mut m, 'PERCENTILE', 2, 2, fn_percentile)
	reg(mut m, 'PERCENTILE.INC', 2, 2, fn_percentile)
	reg(mut m, 'PERCENTILE.EXC', 2, 2, fn_percentile_exc)
	reg(mut m, 'QUARTILE', 2, 2, fn_quartile)
	reg(mut m, 'QUARTILE.INC', 2, 2, fn_quartile)
	reg(mut m, 'QUARTILE.EXC', 2, 2, fn_quartile_exc)
	reg(mut m, 'VAR', 1, -1, fn_var_s)
	reg(mut m, 'VAR.S', 1, -1, fn_var_s)
	reg(mut m, 'VARP', 1, -1, fn_var_p)
	reg(mut m, 'VAR.P', 1, -1, fn_var_p)
	reg(mut m, 'STDEV', 1, -1, fn_stdev_s)
	reg(mut m, 'STDEV.S', 1, -1, fn_stdev_s)
	reg(mut m, 'STDEVP', 1, -1, fn_stdev_p)
	reg(mut m, 'STDEV.P', 1, -1, fn_stdev_p)
	reg(mut m, 'DEVSQ', 1, -1, fn_devsq)
	reg(mut m, 'AVEDEV', 1, -1, fn_avedev)
	reg(mut m, 'GEOMEAN', 1, -1, fn_geomean)
	reg(mut m, 'HARMEAN', 1, -1, fn_harmean)
	reg(mut m, 'SKEW', 1, -1, fn_skew)
	reg(mut m, 'KURT', 1, -1, fn_kurt)
	reg(mut m, 'COVAR', 2, 2, fn_covar_p)
	reg(mut m, 'COVARIANCE.P', 2, 2, fn_covar_p)
	reg(mut m, 'COVARIANCE.S', 2, 2, fn_covar_s)
	reg(mut m, 'CORREL', 2, 2, fn_correl)
	reg(mut m, 'PEARSON', 2, 2, fn_correl)
	reg(mut m, 'RSQ', 2, 2, fn_rsq)
	reg(mut m, 'SLOPE', 2, 2, fn_slope)
	reg(mut m, 'INTERCEPT', 2, 2, fn_intercept)
	reg(mut m, 'FORECAST', 3, 3, fn_forecast)
	reg(mut m, 'FORECAST.LINEAR', 3, 3, fn_forecast)
	reg(mut m, 'STANDARDIZE', 3, 3, fn_standardize)
	reg(mut m, 'NORM.S.DIST', 1, 2, fn_norm_s_dist)
	reg(mut m, 'NORMSDIST', 1, 1, fn_norm_s_dist)
	reg(mut m, 'NORM.DIST', 4, 4, fn_norm_dist)
	reg(mut m, 'NORMDIST', 4, 4, fn_norm_dist)
	reg(mut m, 'NORM.INV', 3, 3, fn_norm_inv)
	reg(mut m, 'NORMINV', 3, 3, fn_norm_inv)
	reg(mut m, 'NORM.S.INV', 1, 1, fn_norm_s_inv)
	reg(mut m, 'NORMSINV', 1, 1, fn_norm_s_inv)
	reg(mut m, 'EXPON.DIST', 3, 3, fn_expon_dist)
	reg(mut m, 'EXPONDIST', 3, 3, fn_expon_dist)
	reg(mut m, 'POISSON.DIST', 3, 3, fn_poisson_dist)
	reg(mut m, 'POISSON', 3, 3, fn_poisson_dist)
	reg(mut m, 'BINOM.DIST', 4, 4, fn_binom_dist)
	reg(mut m, 'BINOMDIST', 4, 4, fn_binom_dist)
}
