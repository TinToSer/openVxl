module formula

import math
import openvxl.xdate

fn serial_to_dt(ev &Evaluator, serial f64) xdate.DateTime {
	return xdate.from_serial(serial, ev.epoch)
}

fn dt_to_serial(ev &Evaluator, y int, m int, d int) f64 {
	return xdate.to_serial(xdate.DateTime{
		year:  y
		month: m
		day:   d
	}, ev.epoch)
}

// make_date builds a serial from possibly out-of-range parts (month 13 rolls
// into the next year, day 0 is the last day of the previous month, ...).
fn make_date(ev &Evaluator, y_in int, m_in int, d_in int) !f64 {
	mut y := y_in
	if y >= 0 && y < 1900 {
		y += 1900
	}
	mut m := m_in - 1
	y += int(math.floor(f64(m) / 12.0))
	m = ((m % 12) + 12) % 12
	if y < 1900 || y > 9999 {
		if ev.epoch == .windows1900 {
			return error('#NUM!')
		}
	}
	base := dt_to_serial(ev, y, m + 1, 1)
	res := base + f64(d_in - 1)
	if res < 0 {
		return error('#NUM!')
	}
	return res
}

fn fn_date(mut ev Evaluator, args []Expr) !Value {
	y := int(math.floor(ev.num(args[0])!))
	m := int(math.floor(ev.num(args[1])!))
	d := int(math.floor(ev.num(args[2])!))
	return make_date(ev, y, m, d)!
}

fn fn_year(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n < 0 {
		return error('#NUM!')
	}
	return f64(serial_to_dt(ev, n).year)
}

fn fn_month(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n < 0 {
		return error('#NUM!')
	}
	return f64(serial_to_dt(ev, n).month)
}

fn fn_day(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	if n < 0 {
		return error('#NUM!')
	}
	return f64(serial_to_dt(ev, n).day)
}

fn frac_parts(n f64) (int, int, int) {
	f := n - math.floor(n)
	total := int(math.round(f * 86400.0))
	t := total % 86400
	return t / 3600, (t / 60) % 60, t % 60
}

fn fn_hour(mut ev Evaluator, args []Expr) !Value {
	h, _, _ := frac_parts(ev.num(args[0])!)
	return f64(h)
}

fn fn_minute(mut ev Evaluator, args []Expr) !Value {
	_, m, _ := frac_parts(ev.num(args[0])!)
	return f64(m)
}

fn fn_second(mut ev Evaluator, args []Expr) !Value {
	_, _, s := frac_parts(ev.num(args[0])!)
	return f64(s)
}

fn fn_time(mut ev Evaluator, args []Expr) !Value {
	h := int(ev.num(args[0])!)
	m := int(ev.num(args[1])!)
	s := int(ev.num(args[2])!)
	if h < 0 || m < 0 || s < 0 || h > 32767 || m > 32767 || s > 32767 {
		return error('#NUM!')
	}
	total := h * 3600 + m * 60 + s
	return f64(total % 86400) / 86400.0
}

fn fn_today(mut ev Evaluator, _args []Expr) !Value {
	return math.floor(ev.now_serial())
}

fn fn_now(mut ev Evaluator, _args []Expr) !Value {
	return ev.now_serial()
}

// weekday_of returns 0=Sunday..6=Saturday using Excel's calendar.
fn weekday_of(ev &Evaluator, serial f64) int {
	n := math.floor(serial)
	d := xdate.from_serial(n, ev.epoch)
	wd := xdate.weekday(d.year, d.month, d.day)
	if ev.epoch == .windows1900 && n < 60 {
		return (wd + 6) % 7
	}
	if ev.epoch == .windows1900 && n == 60 {
		return 3
	}
	return wd
}

fn fn_weekday(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	typ := int(ev.opt_num(args, 1, 1)!)
	wd := weekday_of(ev, n) // 0 = Sunday
	return match typ {
		1 { f64(wd + 1) }
		2 { f64((wd + 6) % 7 + 1) }
		3 { f64((wd + 6) % 7) }
		11, 12, 13, 14, 15, 16, 17 { f64((wd - (typ - 10) % 7 + 7) % 7 + 1) }
		else { return error('#NUM!') }
	}
}

fn iso_week(ev &Evaluator, serial f64) (int, int) {
	n := math.floor(serial)
	d := xdate.from_serial(n, ev.epoch)
	wd := (weekday_of(ev, n) + 6) % 7 // Monday = 0
	// Thursday of this week decides the ISO year
	thursday := n - f64(wd) + 3
	td := xdate.from_serial(thursday, ev.epoch)
	jan1 := xdate.to_serial(xdate.DateTime{
		year:  td.year
		month: 1
		day:   1
	}, ev.epoch)
	_ = d
	return int((thursday - jan1) / 7) + 1, td.year
}

fn fn_isoweeknum(mut ev Evaluator, args []Expr) !Value {
	w, _ := iso_week(ev, ev.num(args[0])!)
	return f64(w)
}

fn fn_weeknum(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	typ := int(ev.opt_num(args, 1, 1)!)
	if typ == 21 {
		w, _ := iso_week(ev, n)
		return f64(w)
	}
	d := serial_to_dt(ev, n)
	jan1 := xdate.to_serial(xdate.DateTime{
		year:  d.year
		month: 1
		day:   1
	}, ev.epoch)
	start_wd := match typ {
		1, 17 { 0 } // week starts Sunday
		2, 11 { 1 }
		12 { 2 }
		13 { 3 }
		14 { 4 }
		15 { 5 }
		16 { 6 }
		else { return error('#NUM!') }
	}

	jan1_wd := weekday_of(ev, jan1)
	offset := (jan1_wd - start_wd + 7) % 7
	return f64(int((math.floor(n) - jan1 + f64(offset)) / 7) + 1)
}

fn fn_edate(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	months := int(math.trunc(ev.num(args[1])!))
	d := serial_to_dt(ev, n)
	mut m := d.month - 1 + months
	mut y := d.year + int(math.floor(f64(m) / 12.0))
	m = ((m % 12) + 12) % 12 + 1
	mut day := d.day
	dim := xdate.days_in_month(y, m)
	if day > dim {
		day = dim
	}
	if y < 1900 {
		return error('#NUM!')
	}
	return dt_to_serial(ev, y, m, day)
}

fn fn_eomonth(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	months := int(math.trunc(ev.num(args[1])!))
	d := serial_to_dt(ev, n)
	mut m := d.month - 1 + months
	y := d.year + int(math.floor(f64(m) / 12.0))
	m = ((m % 12) + 12) % 12 + 1
	return dt_to_serial(ev, y, m, xdate.days_in_month(y, m))
}

fn fn_days(mut ev Evaluator, args []Expr) !Value {
	return math.floor(ev.num(args[0])!) - math.floor(ev.num(args[1])!)
}

fn fn_days360(mut ev Evaluator, args []Expr) !Value {
	a := serial_to_dt(ev, ev.num(args[0])!)
	b := serial_to_dt(ev, ev.num(args[1])!)
	european := ev.opt_bool(args, 2, false)!
	mut d1 := a.day
	mut d2 := b.day
	if european {
		if d1 == 31 {
			d1 = 30
		}
		if d2 == 31 {
			d2 = 30
		}
	} else {
		a_last_feb := a.month == 2 && a.day == xdate.days_in_month(a.year, 2)
		b_last_feb := b.month == 2 && b.day == xdate.days_in_month(b.year, 2)
		if a_last_feb && b_last_feb {
			d2 = 30
		}
		if a_last_feb {
			d1 = 30
		}
		if d2 == 31 && d1 >= 30 {
			d2 = 30
		}
		if d1 == 31 {
			d1 = 30
		}
	}
	return f64((b.year - a.year) * 360 + (b.month - a.month) * 30 + (d2 - d1))
}

fn holidays_from(mut ev Evaluator, args []Expr, i int) ![]int {
	mut out := []int{}
	if i < args.len && args[i] !is Missing {
		for x in ev.flat(ev.eval(args[i])) {
			if x is f64 {
				out << int(math.floor(x))
			}
		}
	}
	return out
}

fn is_workday(ev &Evaluator, n int, weekend []bool, hol []int) bool {
	wd := weekday_of(ev, f64(n)) // 0=Sunday
	return !weekend[wd] && n !in hol
}

fn weekend_mask(mut ev Evaluator, args []Expr, i int) ![]bool {
	mut mask := [true, false, false, false, false, false, true] // Sunday..Saturday
	if i < args.len && args[i] !is Missing {
		v := ev.val(args[i])!
		if v is f64 {
			code := int(v)
			mask = []bool{len: 7}
			if code >= 1 && code <= 7 {
				// 1 = Sat+Sun, 2 = Sun+Mon ... 7 = Fri+Sat
				first := (code + 5) % 7 // Saturday for 1
				mask[first] = true
				mask[(first + 1) % 7] = true
			} else if code >= 11 && code <= 17 {
				mask[(code - 11 + 0) % 7] = true
			} else {
				return error('#NUM!')
			}
		} else if v is string {
			if v.len != 7 {
				return error('#VALUE!')
			}
			mask = []bool{len: 7}
			for k in 0 .. 7 {
				mask[(k + 1) % 7] = v[k] == `1` // string starts on Monday
			}
		}
	}
	return mask
}

fn fn_networkdays(mut ev Evaluator, args []Expr) !Value {
	a := int(math.floor(ev.num(args[0])!))
	b := int(math.floor(ev.num(args[1])!))
	hol := holidays_from(mut ev, args, 2)!
	weekend := [true, false, false, false, false, false, true]
	return count_workdays(ev, a, b, weekend, hol)
}

fn fn_networkdays_intl(mut ev Evaluator, args []Expr) !Value {
	a := int(math.floor(ev.num(args[0])!))
	b := int(math.floor(ev.num(args[1])!))
	weekend := weekend_mask(mut ev, args, 2)!
	hol := holidays_from(mut ev, args, 3)!
	return count_workdays(ev, a, b, weekend, hol)
}

fn count_workdays(ev &Evaluator, a int, b int, weekend []bool, hol []int) Value {
	lo := if a <= b { a } else { b }
	hi := if a <= b { b } else { a }
	mut n := 0
	for d in lo .. hi + 1 {
		if is_workday(ev, d, weekend, hol) {
			n++
		}
	}
	return f64(if a <= b {
		n
	} else {
		-n
	})
}

fn workday_shift(ev &Evaluator, start int, days int, weekend []bool, hol []int) int {
	mut d := start
	mut left := if days < 0 { -days } else { days }
	step := if days < 0 { -1 } else { 1 }
	for left > 0 {
		d += step
		if is_workday(ev, d, weekend, hol) {
			left--
		}
	}
	return d
}

fn fn_workday(mut ev Evaluator, args []Expr) !Value {
	start := int(math.floor(ev.num(args[0])!))
	days := int(ev.num(args[1])!)
	hol := holidays_from(mut ev, args, 2)!
	return f64(workday_shift(ev, start, days, [true, false, false, false, false, false, true], hol))
}

fn fn_workday_intl(mut ev Evaluator, args []Expr) !Value {
	start := int(math.floor(ev.num(args[0])!))
	days := int(ev.num(args[1])!)
	weekend := weekend_mask(mut ev, args, 2)!
	hol := holidays_from(mut ev, args, 3)!
	return f64(workday_shift(ev, start, days, weekend, hol))
}

fn fn_yearfrac(mut ev Evaluator, args []Expr) !Value {
	mut a := math.floor(ev.num(args[0])!)
	mut b := math.floor(ev.num(args[1])!)
	basis := int(ev.opt_num(args, 2, 0)!)
	if a > b {
		a, b = b, a
	}
	da := serial_to_dt(ev, a)
	db := serial_to_dt(ev, b)
	match basis {
		0 {
			mut d1 := da.day
			mut d2 := db.day
			if d1 == 31 {
				d1 = 30
			}
			if d2 == 31 && d1 >= 30 {
				d2 = 30
			}
			return f64((db.year - da.year) * 360 + (db.month - da.month) * 30 + d2 - d1) / 360.0
		}
		1 {
			// actual/actual
			mut days_in_year := 365.0
			if da.year == db.year {
				if xdate.is_leap(da.year) {
					days_in_year = 366
				}
			} else {
				mut total := 0.0
				for y in da.year .. db.year + 1 {
					total += if xdate.is_leap(y) { 366.0 } else { 365.0 }
				}
				days_in_year = total / f64(db.year - da.year + 1)
			}
			return (b - a) / days_in_year
		}
		2 {
			return (b - a) / 360.0
		}
		3 {
			return (b - a) / 365.0
		}
		4 {
			mut d1 := da.day
			mut d2 := db.day
			if d1 == 31 {
				d1 = 30
			}
			if d2 == 31 {
				d2 = 30
			}
			return f64((db.year - da.year) * 360 + (db.month - da.month) * 30 + d2 - d1) / 360.0
		}
		else {
			return error('#NUM!')
		}
	}
}

fn fn_datedif(mut ev Evaluator, args []Expr) !Value {
	a := ev.num(args[0])!
	b := ev.num(args[1])!
	unit := ev.text(args[2])!.to_upper()
	if a > b {
		return error('#NUM!')
	}
	da := serial_to_dt(ev, a)
	db := serial_to_dt(ev, b)
	mut months := (db.year - da.year) * 12 + (db.month - da.month)
	if db.day < da.day {
		months--
	}
	return match unit {
		'Y' {
			f64(months / 12)
		}
		'M' {
			f64(months)
		}
		'D' {
			math.floor(b) - math.floor(a)
		}
		'MD' {
			mut d := db.day - da.day
			if d < 0 {
				pm := if db.month == 1 { 12 } else { db.month - 1 }
				py := if db.month == 1 { db.year - 1 } else { db.year }
				d += xdate.days_in_month(py, pm)
			}
			f64(d)
		}
		'YM' {
			f64(months % 12)
		}
		'YD' {
			mut y := db.year
			mut anniv := dt_to_serial(ev, y, da.month, if da.month == 2 && da.day == 29
				&& !xdate.is_leap(y) {
				28
			} else {
				da.day
			})
			if anniv > math.floor(b) {
				y--
				anniv = dt_to_serial(ev, y, da.month, if da.month == 2 && da.day == 29
					&& !xdate.is_leap(y) {
					28
				} else {
					da.day
				})
			}
			math.floor(b) - anniv
		}
		else {
			return error('#NUM!')
		}
	}
}

const month_abbr = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov',
	'dec']

fn month_from_name(s string) int {
	l := s.to_lower()
	for i, m in month_abbr {
		if l.starts_with(m) {
			return i + 1
		}
	}
	return 0
}

// parse_time_text parses "13:45", "1:30:15 PM" into a day fraction.
fn parse_time_text(s string) ?f64 {
	mut t := s.trim_space().to_upper()
	mut pm := false
	mut am := false
	if t.ends_with('PM') {
		pm = true
		t = t[..t.len - 2].trim_space()
	} else if t.ends_with('AM') {
		am = true
		t = t[..t.len - 2].trim_space()
	}
	parts := t.split(':')
	if parts.len < 2 || parts.len > 3 {
		return none
	}
	mut h := parts[0].int()
	m := parts[1].int()
	sec := if parts.len == 3 { parts[2].f64() } else { 0.0 }
	if parts[0] == '' || parts[1] == '' {
		return none
	}
	if pm && h < 12 {
		h += 12
	}
	if am && h == 12 {
		h = 0
	}
	if h > 23 || m > 59 || sec >= 60 {
		return none
	}
	return (f64(h) * 3600 + f64(m) * 60 + sec) / 86400.0
}

// parse_date_text understands ISO (2024-02-29), US (2/29/2024), "29-Feb-2024"
// and "Feb 29, 2024", optionally followed by a time.
fn parse_date_text(s_in string) ?f64 {
	s := s_in.trim_space()
	if s.len == 0 {
		return none
	}
	// split date and time on the first space that precedes a time
	mut date_part := s
	mut time_part := ''
	if i := s.last_index(' ') {
		if s[i + 1..].contains(':') || s.to_upper().ends_with('AM') || s.to_upper().ends_with('PM') {
			// the time may be "1:30 PM": keep the whole tail after the date
			mut j := i
			if s.to_upper().ends_with('AM') || s.to_upper().ends_with('PM') {
				if k := s[..i].last_index(' ') {
					j = k
				}
			}
			date_part = s[..j].trim_space()
			time_part = s[j..].trim_space()
		}
	}
	mut frac := 0.0
	if time_part != '' {
		frac = parse_time_text(time_part)?
	} else if s.contains(':') && !s.contains('-') && !s.contains('/') {
		return parse_time_text(s)
	}
	mut y := 0
	mut m := 0
	mut d := 0
	if date_part.contains('-') && date_part.len >= 8 && date_part[4] == `-` {
		p := date_part.split('-')
		if p.len != 3 {
			return none
		}
		y = p[0].int()
		m = p[1].int()
		d = p[2].int()
	} else if date_part.contains('/') {
		p := date_part.split('/')
		if p.len != 3 {
			return none
		}
		m = p[0].int()
		d = p[1].int()
		y = p[2].int()
		if y < 100 {
			y += if y < 30 { 2000 } else { 1900 }
		}
	} else if date_part.contains('-') {
		p := date_part.split('-')
		if p.len != 3 {
			return none
		}
		d = p[0].int()
		m = month_from_name(p[1])
		y = p[2].int()
		if y < 100 {
			y += if y < 30 { 2000 } else { 1900 }
		}
	} else {
		// "Feb 29, 2024" / "29 Feb 2024"
		p := date_part.replace(',', ' ').split(' ').filter(it != '')
		if p.len != 3 {
			return none
		}
		m = month_from_name(p[0])
		if m > 0 {
			d = p[1].int()
			y = p[2].int()
		} else {
			d = p[0].int()
			m = month_from_name(p[1])
			y = p[2].int()
		}
	}
	if m < 1 || m > 12 || d < 1 || y < 1900 || !xdate.is_valid_date(y, m, d) {
		return none
	}
	return xdate.to_serial(xdate.DateTime{
		year:  y
		month: m
		day:   d
	}, .windows1900) + frac
}

fn fn_datevalue(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	v := parse_date_text(s) or { return error('#VALUE!') }
	return math.floor(v)
}

fn fn_timevalue(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	if t := parse_time_text(s) {
		return t
	}
	v := parse_date_text(s) or { return error('#VALUE!') }
	return v - math.floor(v)
}

fn reg_date(mut m map[string]FnSpec) {
	reg(mut m, 'DATE', 3, 3, fn_date)
	reg(mut m, 'YEAR', 1, 1, fn_year)
	reg(mut m, 'MONTH', 1, 1, fn_month)
	reg(mut m, 'DAY', 1, 1, fn_day)
	reg(mut m, 'HOUR', 1, 1, fn_hour)
	reg(mut m, 'MINUTE', 1, 1, fn_minute)
	reg(mut m, 'SECOND', 1, 1, fn_second)
	reg(mut m, 'TIME', 3, 3, fn_time)
	reg(mut m, 'TODAY', 0, 0, fn_today)
	reg(mut m, 'NOW', 0, 0, fn_now)
	reg(mut m, 'WEEKDAY', 1, 2, fn_weekday)
	reg(mut m, 'WEEKNUM', 1, 2, fn_weeknum)
	reg(mut m, 'ISOWEEKNUM', 1, 1, fn_isoweeknum)
	reg(mut m, 'EDATE', 2, 2, fn_edate)
	reg(mut m, 'EOMONTH', 2, 2, fn_eomonth)
	reg(mut m, 'DAYS', 2, 2, fn_days)
	reg(mut m, 'DAYS360', 2, 3, fn_days360)
	reg(mut m, 'NETWORKDAYS', 2, 3, fn_networkdays)
	reg(mut m, 'NETWORKDAYS.INTL', 2, 4, fn_networkdays_intl)
	reg(mut m, 'WORKDAY', 2, 3, fn_workday)
	reg(mut m, 'WORKDAY.INTL', 2, 4, fn_workday_intl)
	reg(mut m, 'YEARFRAC', 2, 3, fn_yearfrac)
	reg(mut m, 'DATEDIF', 3, 3, fn_datedif)
	reg(mut m, 'DATEVALUE', 1, 1, fn_datevalue)
	reg(mut m, 'TIMEVALUE', 1, 1, fn_timevalue)
}
