module formula

import math

// ---------------------------------------------------------------- Extended Financial Functions

fn fn_fvschedule(mut ev Evaluator, args []Expr) !Value {
	mut p := ev.num(args[0])!
	rates := ev.numbers([args[1]])!
	for r in rates {
		p *= (1.0 + r)
	}
	return fin(p)
}

fn fn_pduration(mut ev Evaluator, args []Expr) !Value {
	rate := ev.num(args[0])!
	pv := ev.num(args[1])!
	fv := ev.num(args[2])!
	if rate <= 0 || pv <= 0 || fv <= 0 {
		return error('#NUM!')
	}
	return fin((math.log(fv) - math.log(pv)) / math.log(1.0 + rate))
}

fn fn_rri(mut ev Evaluator, args []Expr) !Value {
	nper := ev.num(args[0])!
	pv := ev.num(args[1])!
	fv := ev.num(args[2])!
	if nper <= 0 || pv == 0 || (pv > 0 && fv < 0) || (pv < 0 && fv > 0) {
		return error('#NUM!')
	}
	if fv == 0 {
		return Value(f64(-1))
	}
	return fin(math.pow(fv / pv, 1.0 / nper) - 1.0)
}

fn fn_ispmt(mut ev Evaluator, args []Expr) !Value {
	rate := ev.num(args[0])!
	per := ev.num(args[1])!
	nper := ev.num(args[2])!
	pv := ev.num(args[3])!
	if nper == 0 {
		return error('#DIV/0!')
	}
	return fin(pv * rate * (per / nper - 1.0))
}

fn fn_vdb(mut ev Evaluator, args []Expr) !Value {
	cost := ev.num(args[0])!
	salvage := ev.num(args[1])!
	life := ev.num(args[2])!
	start_p := ev.num(args[3])!
	end_p := ev.num(args[4])!
	factor := ev.opt_num(args, 5, 2.0)!
	no_switch := ev.opt_bool(args, 6, false)!
	if cost < 0 || salvage < 0 || life <= 0 || start_p < 0 || end_p < start_p || end_p > life
		|| factor <= 0 {
		return error('#NUM!')
	}
	if start_p == end_p || cost <= salvage {
		return Value(f64(0))
	}
	rate := factor / life
	n_periods := int(math.ceil(end_p))
	mut book := cost
	mut total := 0.0
	for p in 0 .. n_periods {
		rem := life - f64(p)
		mut dep := book * rate
		if !no_switch && rem > 0 {
			sln := (book - salvage) / rem
			if sln > dep {
				dep = sln
			}
		}
		if book - dep < salvage {
			dep = book - salvage
		}
		if dep < 0 {
			dep = 0
		}
		book -= dep
		// Overlap of period [p, p+1] with [start_p, end_p]
		lo := math.max(f64(p), start_p)
		hi := math.min(f64(p + 1), end_p)
		if hi > lo {
			total += dep * (hi - lo)
		}
	}
	return fin(total)
}

fn fn_dollarde(mut ev Evaluator, args []Expr) !Value {
	frac_dollar := ev.num(args[0])!
	fraction := math.floor(ev.num(args[1])!)
	if fraction < 0 {
		return error('#NUM!')
	}
	if fraction < 1 {
		return error('#DIV/0!')
	}
	whole := math.trunc(frac_dollar)
	rem := frac_dollar - whole
	pow10 := math.pow(10.0, math.ceil(math.log10(fraction)))
	return fin(whole + rem * pow10 / fraction)
}

fn fn_dollarfr(mut ev Evaluator, args []Expr) !Value {
	dec_dollar := ev.num(args[0])!
	fraction := math.floor(ev.num(args[1])!)
	if fraction < 0 {
		return error('#NUM!')
	}
	if fraction < 1 {
		return error('#DIV/0!')
	}
	whole := math.trunc(dec_dollar)
	rem := dec_dollar - whole
	pow10 := math.pow(10.0, math.ceil(math.log10(fraction)))
	return fin(whole + rem * fraction / pow10)
}

fn yearfrac_simple(d1 f64, d2 f64, basis int) !f64 {
	if d1 >= d2 || basis < 0 || basis > 4 {
		return error('#NUM!')
	}
	days := d2 - d1
	return match basis {
		2 { days / 360.0 }
		3 { days / 365.0 }
		else { days / 365.0 }
	}
}

fn fn_disc(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	pr := ev.num(args[2])!
	redemption := ev.num(args[3])!
	basis := int(ev.opt_num(args, 4, 0)!)
	if settle >= maturity || pr <= 0 || redemption <= 0 || basis < 0 || basis > 4 {
		return error('#NUM!')
	}
	yf := yearfrac_simple(settle, maturity, basis)!
	return fin((redemption - pr) / redemption / yf)
}

fn fn_intrate(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	investment := ev.num(args[2])!
	redemption := ev.num(args[3])!
	basis := int(ev.opt_num(args, 4, 0)!)
	if settle >= maturity || investment <= 0 || redemption <= 0 || basis < 0 || basis > 4 {
		return error('#NUM!')
	}
	yf := yearfrac_simple(settle, maturity, basis)!
	return fin((redemption - investment) / investment / yf)
}

fn fn_received(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	investment := ev.num(args[2])!
	discount := ev.num(args[3])!
	basis := int(ev.opt_num(args, 4, 0)!)
	if settle >= maturity || investment <= 0 || discount <= 0 || basis < 0 || basis > 4 {
		return error('#NUM!')
	}
	yf := yearfrac_simple(settle, maturity, basis)!
	den := 1.0 - discount * yf
	if den <= 0 {
		return error('#NUM!')
	}
	return fin(investment / den)
}

fn fn_pricedisc(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	discount := ev.num(args[2])!
	redemption := ev.num(args[3])!
	basis := int(ev.opt_num(args, 4, 0)!)
	if settle >= maturity || discount <= 0 || redemption <= 0 || basis < 0 || basis > 4 {
		return error('#NUM!')
	}
	yf := yearfrac_simple(settle, maturity, basis)!
	return fin(redemption - discount * redemption * yf)
}

fn fn_yielddisc(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	pr := ev.num(args[2])!
	redemption := ev.num(args[3])!
	basis := int(ev.opt_num(args, 4, 0)!)
	if settle >= maturity || pr <= 0 || redemption <= 0 || basis < 0 || basis > 4 {
		return error('#NUM!')
	}
	yf := yearfrac_simple(settle, maturity, basis)!
	return fin((redemption - pr) / pr / yf)
}

fn fn_tbilleq(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	discount := ev.num(args[2])!
	dsm := maturity - settle
	if dsm <= 0 || dsm > 365 || discount <= 0 {
		return error('#NUM!')
	}
	if dsm <= 182 {
		return fin((365.0 * discount) / (360.0 - discount * dsm))
	}
	price := 100.0 * (1.0 - discount * dsm / 360.0)
	if price <= 0 {
		return error('#NUM!')
	}
	t := dsm / 365.0
	disc_term := t * t - (2.0 * t - 1.0) * (1.0 - 100.0 / price)
	if disc_term < 0 {
		return error('#NUM!')
	}
	return fin((-2.0 * t + 2.0 * math.sqrt(disc_term)) / (2.0 * t - 1.0))
}

fn fn_tbillprice(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	discount := ev.num(args[2])!
	dsm := maturity - settle
	if dsm <= 0 || dsm > 365 || discount <= 0 {
		return error('#NUM!')
	}
	return fin(100.0 * (1.0 - discount * dsm / 360.0))
}

fn fn_tbillyield(mut ev Evaluator, args []Expr) !Value {
	settle := math.floor(ev.num(args[0])!)
	maturity := math.floor(ev.num(args[1])!)
	pr := ev.num(args[2])!
	dsm := maturity - settle
	if dsm <= 0 || dsm > 365 || pr <= 0 {
		return error('#NUM!')
	}
	return fin(((100.0 - pr) / pr) * (360.0 / dsm))
}

fn reg_fin_ext(mut m map[string]FnSpec) {
	reg(mut m, 'FVSCHEDULE', 2, 2, fn_fvschedule)
	reg(mut m, 'PDURATION', 3, 3, fn_pduration)
	reg(mut m, 'RRI', 3, 3, fn_rri)
	reg(mut m, 'ISPMT', 4, 4, fn_ispmt)
	reg(mut m, 'VDB', 5, 7, fn_vdb)
	reg(mut m, 'DOLLARDE', 2, 2, fn_dollarde)
	reg(mut m, 'DOLLARFR', 2, 2, fn_dollarfr)
	reg(mut m, 'DISC', 4, 5, fn_disc)
	reg(mut m, 'INTRATE', 4, 5, fn_intrate)
	reg(mut m, 'RECEIVED', 4, 5, fn_received)
	reg(mut m, 'PRICEDISC', 4, 5, fn_pricedisc)
	reg(mut m, 'YIELDDISC', 4, 5, fn_yielddisc)
	reg(mut m, 'TBILLEQ', 3, 3, fn_tbilleq)
	reg(mut m, 'TBILLPRICE', 3, 3, fn_tbillprice)
	reg(mut m, 'TBILLYIELD', 3, 3, fn_tbillyield)
}
