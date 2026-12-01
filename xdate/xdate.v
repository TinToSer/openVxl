// Package xdate converts between Excel serial numbers and calendar dates.
//
// It reproduces Excel's quirks faithfully: the fictitious 1900-02-29 (serial
// 60) of the 1900 date system, the 1904 "Mac" epoch, fractional days as time
// of day, and the heuristic openpyxl uses to decide whether a number format
// represents a date.  All arithmetic is timezone free.
module xdate

import time

pub enum Epoch {
	windows1900
	mac1904
}

// DateTime is a calendar date and time of day without a timezone.
pub struct DateTime {
pub mut:
	year   int
	month  int
	day    int
	hour   int
	minute int
	second int
	nano   int
}

pub fn (d DateTime) str() string {
	return '${d.year:04}-${d.month:02}-${d.day:02} ${d.hour:02}:${d.minute:02}:${d.second:02}'
}

pub fn is_leap(y int) bool {
	return (y % 4 == 0 && y % 100 != 0) || y % 400 == 0
}

pub fn days_in_month(y int, m int) int {
	return match m {
		1, 3, 5, 7, 8, 10, 12 {
			31
		}
		4, 6, 9, 11 {
			30
		}
		else {
			if is_leap(y) {
				29
			} else {
				28
			}
		}
	}
}

// days_from_civil returns the day count since 1970-01-01 (proleptic Gregorian).
pub fn days_from_civil(year int, month int, day int) i64 {
	y := i64(if month <= 2 { year - 1 } else { year })
	era := (if y >= 0 { y } else { y - 399 }) / 400
	yoe := y - era * 400
	mp := i64((month + 9) % 12)
	doy := (153 * mp + 2) / 5 + i64(day) - 1
	doe := yoe * 365 + yoe / 4 - yoe / 100 + doy
	return era * 146097 + doe - 719468
}

// civil_from_days is the inverse of days_from_civil.
pub fn civil_from_days(z_in i64) (int, int, int) {
	z := z_in + 719468
	era := (if z >= 0 { z } else { z - 146096 }) / 146097
	doe := z - era * 146097
	yoe := (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
	y := yoe + era * 400
	doy := doe - (365 * yoe + yoe / 4 - yoe / 100)
	mp := (5 * doy + 2) / 153
	d := doy - (153 * mp + 2) / 5 + 1
	m := if mp < 10 { mp + 3 } else { mp - 9 }
	return int(if m <= 2 {
		y + 1
	} else {
		y
	}), int(m), int(d)
}

// weekday returns 0 (Sunday) .. 6 (Saturday).
pub fn weekday(year int, month int, day int) int {
	d := days_from_civil(year, month, day)
	return int(((d % 7) + 11) % 7) // 1970-01-01 was a Thursday (4)
}

// day_of_year returns 1..366.
pub fn day_of_year(year int, month int, day int) int {
	return int(days_from_civil(year, month, day) - days_from_civil(year, 1, 1)) + 1
}

const base_1900 = i64(-25569) // days_from_civil(1899,12,30)
const base_1904 = i64(-24107) // days_from_civil(1904,1,1)
const ms_per_day = i64(86_400_000)

// to_serial converts a date/time to an Excel serial number.
pub fn to_serial(d DateTime, epoch Epoch) f64 {
	days := days_from_civil(d.year, d.month, d.day)
	mut serial := f64(0)
	match epoch {
		.mac1904 {
			serial = f64(days - base_1904)
		}
		.windows1900 {
			// Excel believes 1900 was a leap year: dates before 1900-03-01 sit one day lower
			if d.year == 1900 && d.month == 2 && d.day == 29 {
				serial = 60
			} else if days < days_from_civil(1900, 3, 1) {
				serial = f64(days - days_from_civil(1899, 12, 31))
			} else {
				serial = f64(days - base_1900)
			}
		}
	}

	secs := f64(d.hour * 3600 + d.minute * 60 + d.second) + f64(d.nano) / 1e9
	return serial + secs / 86400.0
}

// time_fraction converts a time of day to a fraction of a day.
pub fn time_fraction(hour int, minute int, second int) f64 {
	return f64(hour * 3600 + minute * 60 + second) / 86400.0
}

// from_serial converts an Excel serial number to a date/time.  The time of
// day is rounded to the nearest millisecond to hide binary floating point noise.
pub fn from_serial(serial f64, epoch Epoch) DateTime {
	mut whole := i64(serial)
	if f64(whole) > serial {
		whole-- // floor for negative values
	}
	mut ms := i64((serial - f64(whole)) * f64(ms_per_day) + 0.5)
	if ms >= ms_per_day {
		ms -= ms_per_day
		whole++
	}
	mut y := 0
	mut m := 0
	mut d := 0
	match epoch {
		.mac1904 {
			y, m, d = civil_from_days(whole + base_1904)
		}
		.windows1900 {
			if whole == 60 {
				y, m, d = 1900, 2, 29 // the famous non-existent day
			} else if whole < 60 {
				y, m, d = civil_from_days(whole + days_from_civil(1899, 12, 31))
			} else {
				y, m, d = civil_from_days(whole + base_1900)
			}
		}
	}

	return DateTime{
		year:   y
		month:  m
		day:    d
		hour:   int(ms / 3_600_000)
		minute: int((ms / 60_000) % 60)
		second: int((ms / 1000) % 60)
		nano:   int(ms % 1000) * 1_000_000
	}
}

// from_time converts a V time.Time (its wall-clock fields) to a DateTime.
pub fn from_time(t time.Time) DateTime {
	return DateTime{
		year:   t.year
		month:  t.month
		day:    t.day
		hour:   t.hour
		minute: t.minute
		second: t.second
		nano:   t.nanosecond
	}
}

// to_time converts to a V time.Time with the same wall-clock fields.
pub fn (d DateTime) to_time() time.Time {
	return time.new(time.Time{
		year:       d.year
		month:      d.month
		day:        d.day
		hour:       d.hour
		minute:     d.minute
		second:     d.second
		nanosecond: d.nano
	})
}

// is_valid_date reports whether y-m-d is a real calendar date.
pub fn is_valid_date(y int, m int, d int) bool {
	return m >= 1 && m <= 12 && d >= 1 && d <= days_in_month(y, m)
}

// is_date_format reports whether an Excel number format code displays dates
// or times (the same heuristic as openpyxl.utils.datetime.is_date_format).
pub fn is_date_format(fmt string) bool {
	if fmt.len == 0 || fmt == 'General' {
		return false
	}
	// only the first section decides
	mut first := fmt
	mut in_q := false
	mut in_b := false
	for i, c in fmt {
		if c == `"` {
			in_q = !in_q
		} else if !in_q && c == `[` {
			in_b = true
		} else if !in_q && c == `]` {
			in_b = false
		} else if c == `;` && !in_q && !in_b {
			first = fmt[..i]
			break
		}
	}
	mut prev := u8(0)
	in_q = false
	in_b = false
	for c in first {
		if c == `"` && !in_b {
			in_q = !in_q
			prev = c
			continue
		}
		if in_q {
			prev = c
			continue
		}
		if c == `[` {
			in_b = true
			prev = c
			continue
		}
		if c == `]` {
			in_b = false
			prev = c
			continue
		}
		if in_b {
			prev = c
			continue
		}
		lc := c | 0x20
		if (lc == `d` || lc == `m` || lc == `h` || lc == `y` || lc == `s`) && prev != `_`
			&& prev != `\\` {
			return true
		}
		prev = c
	}
	return false
}

// is_elapsed_format reports whether a format shows elapsed time ([h], [m], [s]),
// i.e. a duration that may exceed 24 hours rather than a point in time.
pub fn is_elapsed_format(fmt string) bool {
	mut in_q := false
	mut i := 0
	for i < fmt.len {
		c := fmt[i]
		if c == `"` {
			in_q = !in_q
		} else if !in_q && c == `[` {
			mut j := i + 1
			for j < fmt.len && fmt[j] != `]` {
				j++
			}
			inner := fmt[i + 1..if j > fmt.len { fmt.len } else { j }].to_lower()
			if inner == 'h' || inner == 'hh' || inner == 'm' || inner == 'mm' || inner == 's'
				|| inner == 'ss' {
				return true
			}
			i = j
		} else if !in_q && c == `;` {
			return false // only the first section decides
		}
		i++
	}
	return false
}
