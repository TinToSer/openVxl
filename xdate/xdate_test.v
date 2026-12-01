module xdate

fn dt(y int, m int, d int) DateTime {
	return DateTime{
		year:  y
		month: m
		day:   d
	}
}

fn test_known_serials_1900() {
	// reference values taken from Excel
	assert to_serial(dt(1900, 1, 1), .windows1900) == 1
	assert to_serial(dt(1900, 2, 28), .windows1900) == 59
	assert to_serial(dt(1900, 2, 29), .windows1900) == 60 // the Lotus bug
	assert to_serial(dt(1900, 3, 1), .windows1900) == 61
	assert to_serial(dt(1970, 1, 1), .windows1900) == 25569
	assert to_serial(dt(2000, 1, 1), .windows1900) == 36526
	assert to_serial(dt(2020, 1, 1), .windows1900) == 43831
	assert to_serial(dt(2024, 2, 29), .windows1900) == 45351
	assert to_serial(dt(9999, 12, 31), .windows1900) == 2958465
}

fn test_known_serials_1904() {
	assert to_serial(dt(1904, 1, 1), .mac1904) == 0
	assert to_serial(dt(1970, 1, 1), .mac1904) == 24107
	assert from_serial(0, .mac1904).str() == '1904-01-01 00:00:00'
}

fn test_serial_roundtrip_every_day() {
	// every day from 1900-03-01 to 2200 must survive a round trip
	mut s := 61.0
	for s < 109574 {
		d := from_serial(s, .windows1900)
		assert to_serial(d, .windows1900) == s, 'serial ${s} -> ${d} did not round-trip'
		assert is_valid_date(d.year, d.month, d.day)
		s += 1
	}
	for s2 in [0.0, 1000.0, 50000.0, 60000.0] {
		d := from_serial(s2, .mac1904)
		assert to_serial(d, .mac1904) == s2
	}
}

fn test_lotus_leap_bug_region() {
	assert from_serial(1, .windows1900).str() == '1900-01-01 00:00:00'
	assert from_serial(59, .windows1900).str() == '1900-02-28 00:00:00'
	d60 := from_serial(60, .windows1900)
	assert d60.year == 1900 && d60.month == 2 && d60.day == 29
	assert from_serial(61, .windows1900).str() == '1900-03-01 00:00:00'
	assert from_serial(0, .windows1900).str() == '1899-12-31 00:00:00'
}

fn test_time_of_day() {
	d := from_serial(43831.75, .windows1900)
	assert d.str() == '2020-01-01 18:00:00'
	d2 := from_serial(43831.5 + 1.0 / 86400.0 * 30.0, .windows1900)
	assert d2.hour == 12 && d2.minute == 0 && d2.second == 30
	// noise just below midnight rounds forward into the next day
	d3 := from_serial(43831.99999999999, .windows1900)
	assert d3.str() == '2020-01-02 00:00:00'
	assert to_serial(DateTime{
		year:  2020
		month: 1
		day:   1
		hour:  6
	}, .windows1900) == 43831.25
	assert time_fraction(12, 0, 0) == 0.5
}

fn test_fractional_only() {
	d := from_serial(0.25, .windows1900)
	assert d.hour == 6 && d.minute == 0
}

fn test_calendar_math() {
	assert is_leap(2000) && is_leap(2024) && !is_leap(1900) && !is_leap(2100)
	assert days_in_month(2024, 2) == 29 && days_in_month(2023, 2) == 28
	assert weekday(1970, 1, 1) == 4
	assert weekday(2024, 2, 29) == 4 // Thursday
	assert weekday(2000, 1, 1) == 6 // Saturday
	assert day_of_year(2024, 12, 31) == 366
	assert !is_valid_date(2023, 2, 29) && is_valid_date(2024, 2, 29)
	y, m, d := civil_from_days(0)
	assert y == 1970 && m == 1 && d == 1
}

fn test_time_conversion() {
	d := DateTime{
		year:   2021
		month:  7
		day:    4
		hour:   13
		minute: 5
		second: 9
	}
	t := d.to_time()
	assert t.year == 2021 && t.month == 7 && t.day == 4 && t.hour == 13
	assert from_time(t).str() == d.str()
}

fn test_is_date_format() {
	for f in ['yyyy-mm-dd', 'd/m/yy', 'h:mm:ss', 'mm:ss', '[h]:mm:ss', 'dd-mmm-yy',
		'm/d/yyyy h:mm AM/PM', '[$-409]dddd, mmmm d, yyyy', 'yyyy-mm-dd;@', 'hh:mm:ss.000'] {
		assert is_date_format(f), 'expected date format: ${f}'
	}
	for f in ['General', '0', '0.00', '#,##0', '0.00%', '0.00E+00', '"months "0', r'\d0', '[Red]0.00',
		'#,##0.00_);[Red](#,##0.00)', '@', '', r'0\h', '0.0 "sec"', '"d"0'] {
		assert !is_date_format(f), 'expected NOT a date format: ${f}'
	}
}
