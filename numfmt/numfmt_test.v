module numfmt

fn chk(v f64, code string, want string) {
	got := format_f64(v, code)
	assert got == want, 'format ${v} with [${code}]: want "${want}" got "${got}"'
}

fn test_basic_digit_placeholders() {
	chk(3.7, '0', '4')
	chk(0.5, '0', '1') // half rounds away from zero
	chk(2.5, '0', '3')
	chk(-2.5, '0', '-3')
	chk(3.14159, '0.00', '3.14')
	chk(2.675, '0.00', '2.68') // Excel rounds on the 15-digit decimal, not the binary value
	chk(1.0, '0.00', '1.00')
	chk(-1.005, '0.00', '-1.01')
	chk(7.0, '000', '007')
	chk(123.0, '00000', '00123')
	chk(12345.0, '0000', '12345') // surplus digits are never dropped
	chk(0.0, '0', '0')
	chk(0.0, '0.00', '0.00')
	chk(-0.001, '0.00', '-0.00') // Excel shows the sign here
}

fn test_optional_digits() {
	chk(0.5, '#.##', '.5')
	chk(5.0, '0.##', '5.')
	chk(1.5, '0.0#', '1.5')
	chk(1.05, '0.0#', '1.05')
	chk(0.0, '#', '')
	chk(5.0, '#', '5')
	chk(1.5, '0.0?', '1.5 ')
	chk(12.0, '#,##0', '12')
}

fn test_thousands_and_scaling() {
	chk(1234567.0, '#,##0', '1,234,567')
	chk(999.0, '#,##0', '999')
	chk(1000.0, '#,##0', '1,000')
	chk(1234.5, '#,##0', '1,235')
	chk(1234567.891, '#,##0.00', '1,234,567.89')
	chk(5.0, '0,000', '0,005')
	chk(5.0, '#,###', '5')
	chk(12345.0, '0.0,', '12.3') // trailing comma divides by 1000
	chk(12345678.0, '0.0,,"M"', '12.3M')
	chk(-1234.0, '#,##0', '-1,234')
	chk(1e9, '#,##0', '1,000,000,000')
}

fn test_percent() {
	chk(0.256, '0.0%', '25.6%')
	chk(0.5, '0%', '50%')
	chk(1.0, '0.00%', '100.00%')
	chk(-0.05, '0%', '-5%')
}

fn test_literals_and_escapes() {
	chk(1234.5, '$#,##0.00', '$1,234.50')
	chk(1234.5, '"$"#,##0.00', '$1,234.50')
	chk(-5.0, '$#,##0.00', '-$5.00')
	chk(5.0, '0" units"', '5 units')
	chk(5.0, r'0\ \u\n\i\t', '5 unit')
	chk(5.0, '[$€-407] #,##0.00', '€ 5.00')
	chk(5.0, '[$-409]0', '5')
	chk(42.0, '"#"0', '#42')
	chk(5.0, '0.0_)', '5.0 ')
	chk(5.0, '"é"0', 'é5')
}

fn test_sections_and_conditions() {
	chk(5.0, '#,##0_);(#,##0)', '5 ')
	chk(-1234.0, '#,##0_);(#,##0)', '(1,234)')
	chk(-5.0, '0.00;-0.00', '-5.00')
	chk(-5.0, '0.00;(0.00)', '(5.00)') // second section carries the sign itself
	chk(0.0, '0;-0;"zero"', 'zero')
	chk(5.0, '0;-0;"zero"', '5')
	chk(150.0, '[>=100]0.0;0', '150.0')
	chk(50.0, '[>=100]0.0;0', '50')
	chk(5.0, '[<10]"small";[<100]"medium";"large"', 'small')
	chk(50.0, '[<10]"small";[<100]"medium";"large"', 'medium')
	chk(500.0, '[<10]"small";[<100]"medium";"large"', 'large')
	chk(5.0, '"only literal"', 'only literal')
}

fn test_colors() {
	mut f := new_formatter(.windows1900)
	r := f.format_ex(5, '[Red]0.00;[Blue]-0.00')
	assert r.text == '5.00' && r.color == 'red'
	b := f.format_ex(-5, '[Red]0.00;[Blue]-0.00')
	assert b.text == '-5.00' && b.color == 'blue'
	assert f.format_ex(1, '0').color == ''
}

fn test_scientific() {
	chk(12345.0, '0.00E+00', '1.23E+04')
	chk(0.000123, '0.00E+00', '1.23E-04')
	chk(0.0, '0.0E+0', '0.0E+0')
	chk(99999.0, '0.00E+00', '1.00E+05') // rounding carries into the exponent
	chk(12345.0, '##0.0E+0', '12.3E+3') // engineering notation
	chk(5.0, '0.0E-0', '5.0E0')
	chk(0.05, '0.0E-0', '5.0E-2')
	chk(-12345.0, '0.00E+00', '-1.23E+04')
}

fn test_fractions() {
	chk(0.5, '# ?/?', ' 1/2')
	chk(3.25, '# ?/?', '3 1/4')
	chk(3.14159, '# ??/??', '3 14/99')
	chk(0.75, '?/?', '3/4')
	chk(1.5, '?/?', '3/2') // improper fraction when there is no whole part
	chk(2.0, '# ?/?', '2    ')
	chk(0.3, '# ?/8', ' 2/8')
	chk(3.5, '# ??/??', '3  1/2 ') // numerator right-aligned, denominator left-aligned
}

fn test_general() {
	chk(0.0, 'General', '0')
	chk(100.0, 'General', '100')
	chk(-0.5, 'General', '-0.5')
	chk(0.1 + 0.2, 'General', '0.3')
	chk(1234567.891, 'General', '1234567.891')
	chk(3.14159265358979, 'General', '3.141592654')
	chk(1.0 / 3.0, 'General', '0.333333333')
	chk(12345678901.0, 'General', '12345678901')
	chk(123456789012.0, 'General', '1.23457E+11')
	chk(0.00001234, 'General', '1.234E-05')
	chk(0.0001234, 'General', '0.0001234')
	chk(1e-10, 'General', '1E-10')
	chk(1e100, 'General', '1E+100')
	chk(5.0, '', '5')
	chk(5.0, 'General" units"', '5 units')
}

fn test_text_formats() {
	assert format_text('abc', '@') == 'abc'
	assert format_text('abc', '"Name: "@') == 'Name: abc'
	assert format_text('abc', '0;0;0;"txt "@') == 'txt abc'
	assert format_text('abc', '0.00') == 'abc' // number formats leave text alone
	assert format_text('abc', 'General') == 'abc'
	assert format_text('abc', ';;;') == '' // ;;; hides everything, text included
	assert format_text('hidden', '0;0;0;') == '' // empty 4th section hides text
}

// 43831.75 = 2020-01-01 18:00:00, a Wednesday
fn test_dates() {
	chk(43831.75, 'yyyy-mm-dd', '2020-01-01')
	chk(43831.75, 'd/m/yy', '1/1/20')
	chk(43831.75, 'dd/mm/yyyy', '01/01/2020')
	chk(43831.75, 'dddd, mmmm d, yyyy', 'Wednesday, January 1, 2020')
	chk(43831.75, 'ddd', 'Wed')
	chk(43831.75, 'mmm-yy', 'Jan-20')
	chk(43831.75, 'mmmmm', 'J')
	chk(43831.75, 'h:mm AM/PM', '6:00 PM')
	chk(43831.75, 'hh:mm:ss', '18:00:00')
	chk(43831.75, 'h:mm a/p', '6:00 p')
	chk(43831.75, 'h:mm am/pm', '6:00 pm')
	chk(43831.25, 'h AM/PM', '6 AM')
	chk(43831.0, 'h AM/PM', '12 AM')
	chk(43831.5, 'h AM/PM', '12 PM')
	chk(43831.75, 'm/d/yyyy h:mm', '1/1/2020 18:00')
	chk(43831.75, 'yyyy-mm-dd hh:mm:ss', '2020-01-01 18:00:00')
	chk(43831.75, '"Date: "yyyy', 'Date: 2020')
}

fn test_month_vs_minute_disambiguation() {
	chk(43831.75, 'mm/dd', '01/01') // month
	chk(43831.75 + 5.0 / 1440.0, 'hh:mm', '18:05') // minute (after h)
	chk(5.0 / 1440.0 + 7.0 / 86400.0, 'mm:ss', '05:07') // minute (before s)
	chk(43831.75, 'mm-dd-yy', '01-01-20')
}

fn test_elapsed_and_fractional_seconds() {
	chk(1.5, '[h]:mm:ss', '36:00:00')
	chk(0.5, '[mm]:ss', '720:00')
	chk(0.5, '[ss]', '43200')
	chk(2.0 + 3.0 / 24.0, '[h]:mm', '51:00')
	chk(0.5 + 0.123 / 86400.0, 'hh:mm:ss.000', '12:00:00.123')
	chk(0.5 + 0.7 / 86400.0, 'hh:mm:ss', '12:00:01') // seconds round, they do not truncate
}

fn test_excel_1900_quirks() {
	chk(60.0, 'yyyy-mm-dd', '1900-02-29')
	chk(60.0, 'dddd', 'Wednesday')
	chk(1.0, 'dddd', 'Sunday') // Excel's 1900 calendar starts on a Sunday
	chk(61.0, 'dddd', 'Thursday')
	chk(0.0, 'yyyy-mm-dd', '1899-12-31')
	chk(-1.0, 'yyyy-mm-dd', '##########')
}

fn test_1904_epoch() {
	assert format_f64_epoch(0, 'yyyy-mm-dd', .mac1904) == '1904-01-01'
	assert format_f64_epoch(1462, 'yyyy-mm-dd', .mac1904) == '1908-01-02'
}

fn test_builtin_ids() {
	assert builtin_code(0)? == 'General'
	assert builtin_code(2)? == '0.00'
	assert builtin_code(49)? == '@'
	assert builtin_id('0.00%')? == 10
	assert builtin_id('#,##0')? == 3
	assert builtin_code(99) == none
	// what Excel really shows for id 14 in en-US
	assert format_f64(43831, display_code(14)?) == '1/1/2020'
	assert format_f64(43831.75, display_code(22)?) == '1/1/2020 18:00'
	assert format_f64(43831.75, builtin_code(21)?) == '18:00:00'
	assert format_f64(1234.5, builtin_code(4)?) == '1,234.50'
	assert format_f64(0.5, builtin_code(9)?) == '50%'
}

fn test_accounting_formats() {
	// 41-44 are the stock accounting formats
	chk(1234.0, builtin_code(37) or { '' }, '1,234 ')
	chk(-1234.0, builtin_code(37) or { '' }, '(1,234)')
	chk(-1234.5, builtin_code(40) or { '' }, '(1,234.50)')
	chk(0.0, builtin_code(43) or { '' }, ' -   ') // zero shows a dash; ?? and _) add padding
}

fn test_formatter_cache_is_consistent() {
	mut f := new_formatter(.windows1900)
	for _ in 0 .. 3 {
		assert f.format_f64(1234.5, '#,##0.00') == '1,234.50'
		assert f.format_f64(43831, 'yyyy') == '2020'
	}
	assert f.cache.len == 2
}

fn test_garbage_formats_never_panic() {
	for code in ['', ';', ';;;;;', '"unterminated', '[', '[Red', '0.0.0', '#,,,,,0', 'E+', '0E+',
		'/', '?/', '0/0', '@@', '\\', '_', '*', 'yyyymmddhhmmss', 'AM/PM', '[h', '.', ',', '%%%%',
		'mmmmmmmm', '0;0;0;0;0'] {
		for v in [0.0, -1.5, 3.14159, 1e15, 1e-15, 43831.5, 60.0, -43831.5] {
			_ := format_f64(v, code)
		}
		_ := format_text('x', code)
	}
}
