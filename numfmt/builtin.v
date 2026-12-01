module numfmt

// builtin_formats maps the predefined number format ids of ECMA-376 §18.8.30
// to their format codes (en-US).
const builtin_formats = {
	0:  'General'
	1:  '0'
	2:  '0.00'
	3:  '#,##0'
	4:  '#,##0.00'
	9:  '0%'
	10: '0.00%'
	11: '0.00E+00'
	12: '# ?/?'
	13: '# ??/??'
	14: 'mm-dd-yy'
	15: 'd-mmm-yy'
	16: 'd-mmm'
	17: 'mmm-yy'
	18: 'h:mm AM/PM'
	19: 'h:mm:ss AM/PM'
	20: 'h:mm'
	21: 'h:mm:ss'
	22: 'm/d/yy h:mm'
	37: '#,##0_);(#,##0)'
	38: '#,##0_);[Red](#,##0)'
	39: '#,##0.00_);(#,##0.00)'
	40: '#,##0.00_);[Red](#,##0.00)'
	41: '_(* #,##0_);_(* \\(#,##0\\);_(* "-"_);_(@_)'
	42: '_("$"* #,##0_);_("$"* \\(#,##0\\);_("$"* "-"_);_(@_)'
	43: '_(* #,##0.00_);_(* \\(#,##0.00\\);_(* "-"??_);_(@_)'
	44: '_("$"* #,##0.00_);_("$"* \\(#,##0.00\\);_("$"* "-"??_);_(@_)'
	45: 'mm:ss'
	46: '[h]:mm:ss'
	47: 'mmss.0'
	48: '##0.0E+0'
	49: '@'
}

// what Excel really displays (en-US) for the locale dependent builtin ids
const display_overrides = {
	14: 'm/d/yyyy'
	22: 'm/d/yyyy h:mm'
	27: 'yyyy"年"m"月"'
	28: 'm"月"d"日"'
	29: 'm"月"d"日"'
	30: 'm/d/yy'
	31: 'yyyy"年"m"月"d"日"'
	32: 'h"时"mm"分"'
	33: 'h"时"mm"分"ss"秒"'
	34: 'AM/PM h"时"mm"分"'
	35: 'AM/PM h"时"mm"分"ss"秒"'
	36: 'yyyy"年"m"月"'
	50: 'yyyy"年"m"月"'
	51: 'm"月"d"日"'
	52: 'yyyy"年"m"月"'
	53: 'm"月"d"日"'
	54: 'm"月"d"日"'
	55: 'AM/PM h"时"mm"分"'
	56: 'AM/PM h"时"mm"分"ss"秒"'
	57: 'yyyy"年"m"月"'
	58: 'm"月"d"日"'
}

// builtin_code returns the format code for a predefined id.
pub fn builtin_code(id int) ?string {
	if c := builtin_formats[id] {
		return c
	}
	if c := display_overrides[id] {
		return c
	}
	return none
}

// builtin_id returns the predefined id of a format code (exact match).
pub fn builtin_id(code string) ?int {
	for id, c in builtin_formats {
		if c == code {
			return id
		}
	}
	return none
}

// display_code returns the code to render with: Excel shows the short date
// of the current locale for id 14 (m/d/yyyy in en-US), and so on.
pub fn display_code(id int) ?string {
	if c := display_overrides[id] {
		return c
	}
	return builtin_code(id)
}

const month_names = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August',
	'September', 'October', 'November', 'December']
const day_names = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday']

const color_names = {
	'black':   '000000'
	'blue':    '0000FF'
	'cyan':    '00FFFF'
	'green':   '00FF00'
	'magenta': 'FF00FF'
	'red':     'FF0000'
	'white':   'FFFFFF'
	'yellow':  'FFFF00'
}
