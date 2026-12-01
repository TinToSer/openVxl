// Package numfmt renders values the way Excel displays them: it implements
// the number-format-code language (sections, conditions, colours, digit
// placeholders, thousands separators and scaling, percent, scientific and
// fraction formats, date/time/elapsed formats, text sections and "General").
//
// Rounding follows Excel: values are first reduced to 15 significant decimal
// digits and then rounded half away from zero on that decimal expansion, so
// 2.675 formatted with "0.00" yields 2.68 and 0.1+0.2 displays as 0.3.
module numfmt

import math
import strings
import openvxl.xdate

enum TK {
	lit
	zero
	hash
	qmark
	point
	comma
	percent
	exp
	slash
	at
	general
	year
	month
	minute
	day
	hour
	second
	ampm
	frac_sec
	elapsed_h
	elapsed_m
	elapsed_s
	pad
	fill
}

struct Tok {
mut:
	kind TK
	text string
	n    int
}

enum SecKind {
	number
	date
	text
	general
}

struct Section {
mut:
	toks     []Tok
	has_cond bool
	cond_op  string
	cond_val f64
	color    string
	kind     SecKind
	// numeric analysis
	thousands bool
	scale     int
	percents  int
	has_exp   bool
	has_frac  bool
	has_ampm  bool
	has_fsec  bool
	has_time  bool
	has_text  bool
	n_digits  int // total digit placeholders
	// the formatted text of an "empty" literal-only section
	literal_only bool
}

// Formatted is the result of rendering with its optional colour directive.
pub struct Formatted {
pub:
	text  string
	color string // "red", "blue", ... or "" when the code names none
}

// Formatter caches parsed format codes; reuse one when formatting many cells.
pub struct Formatter {
pub mut:
	epoch  xdate.Epoch
	locale Locale = locale_en_us()
mut:
	cache map[string][]Section
}

pub fn new_formatter(epoch xdate.Epoch) Formatter {
	return Formatter{
		epoch:  epoch
		locale: locale_en_us()
	}
}

// new_formatter_locale creates a Formatter using a specific locale (e.g. locale_de_de()).
pub fn new_formatter_locale(epoch xdate.Epoch, locale Locale) Formatter {
	return Formatter{
		epoch:  epoch
		locale: locale
	}
}

// ---------------------------------------------------------------- parsing

fn split_sections(code string) []string {
	mut parts := []string{}
	mut in_q := false
	mut in_b := false
	mut start := 0
	mut i := 0
	for i < code.len {
		c := code[i]
		if c == `\\` || c == `_` || c == `*` {
			i += 2
			continue
		}
		if c == `"` && !in_b {
			in_q = !in_q
		} else if !in_q && c == `[` {
			in_b = true
		} else if !in_q && c == `]` {
			in_b = false
		} else if c == `;` && !in_q && !in_b {
			parts << code[start..i]
			start = i + 1
		}
		i++
	}
	parts << code[start..]
	return parts
}

fn parse_condition(b string, mut s Section) bool {
	if b.len < 2 {
		return false
	}
	mut op := ''
	mut rest := ''
	if b.starts_with('>=') || b.starts_with('<=') || b.starts_with('<>') {
		op = b[..2]
		rest = b[2..]
	} else if b[0] == `>` || b[0] == `<` || b[0] == `=` {
		op = b[..1]
		rest = b[1..]
	} else {
		return false
	}
	s.has_cond = true
	s.cond_op = op
	s.cond_val = rest.trim_space().f64()
	return true
}

fn has_prefix_ci(s string, pos int, p string) bool {
	if pos + p.len > s.len {
		return false
	}
	return s[pos..pos + p.len].to_upper() == p
}

fn parse_section(raw string) Section {
	mut s := Section{}
	mut i := 0
	for i < raw.len {
		c := raw[i]
		match c {
			`"` {
				mut j := i + 1
				for j < raw.len && raw[j] != `"` {
					j++
				}
				s.toks << Tok{.lit, raw[i + 1..if j > raw.len { raw.len } else { j }], 0}
				i = j + 1
			}
			`\\` {
				if i + 1 < raw.len {
					// keep a whole UTF-8 sequence together
					mut n := 1
					for i + 1 + n < raw.len && (raw[i + 1 + n] & 0xc0) == 0x80 {
						n++
					}
					s.toks << Tok{.lit, raw[i + 1..i + 1 + n], 0}
					i += 1 + n
				} else {
					i++
				}
			}
			`_` {
				s.toks << Tok{.pad, ' ', 0}
				i += 2
			}
			`*` {
				s.toks << Tok{.fill, '', 0}
				i += 2
			}
			`[` {
				mut j := i + 1
				for j < raw.len && raw[j] != `]` {
					j++
				}
				b := raw[i + 1..if j > raw.len { raw.len } else { j }]
				i = j + 1
				lb := b.to_lower()
				if lb in color_names {
					s.color = lb
				} else if lb.starts_with('color') && lb.len > 5 {
					s.color = lb
				} else if parse_condition(b, mut s) {
				} else if b.len > 0 && b[0] == `$` {
					dash := b.index_u8(`-`)
					cur := if dash < 0 { b[1..] } else { b[1..dash] }
					if cur.len > 0 {
						s.toks << Tok{.lit, cur, 0}
					}
				} else if lb == 'h' || lb == 'hh' {
					s.toks << Tok{.elapsed_h, '', lb.len}
				} else if lb == 'm' || lb == 'mm' {
					s.toks << Tok{.elapsed_m, '', lb.len}
				} else if lb == 's' || lb == 'ss' {
					s.toks << Tok{.elapsed_s, '', lb.len}
				}
			}
			`0` {
				s.toks << Tok{.zero, '0', 0}
				i++
			}
			`#` {
				s.toks << Tok{.hash, '#', 0}
				i++
			}
			`?` {
				s.toks << Tok{.qmark, '?', 0}
				i++
			}
			`.` {
				// fractional seconds: ".000" right after a seconds token
				if s.toks.len > 0 && s.toks.last().kind == .second && i + 1 < raw.len
					&& raw[i + 1] == `0` {
					mut n := 0
					for i + 1 + n < raw.len && raw[i + 1 + n] == `0` {
						n++
					}
					s.toks << Tok{.frac_sec, '', n}
					i += 1 + n
				} else {
					s.toks << Tok{.point, '.', 0}
					i++
				}
			}
			`,` {
				s.toks << Tok{.comma, ',', 0}
				i++
			}
			`%` {
				s.toks << Tok{.percent, '%', 0}
				i++
			}
			`@` {
				s.toks << Tok{.at, '@', 0}
				i++
			}
			`/` {
				s.toks << Tok{.slash, '/', 0}
				i++
			}
			`E`, `e` {
				if i + 1 < raw.len && (raw[i + 1] == `+` || raw[i + 1] == `-`) {
					s.toks << Tok{.exp, raw[i..i + 2], 0}
					i += 2
				} else {
					s.toks << Tok{.lit, c.ascii_str(), 0}
					i++
				}
			}
			`G`, `g` {
				if has_prefix_ci(raw, i, 'GENERAL') {
					s.toks << Tok{.general, '', 0}
					i += 7
				} else {
					s.toks << Tok{.lit, c.ascii_str(), 0}
					i++
				}
			}
			`y`, `Y`, `m`, `M`, `d`, `D`, `h`, `H`, `s`, `S` {
				lc := c | 0x20
				mut n := 0
				for i + n < raw.len && (raw[i + n] | 0x20) == lc {
					n++
				}
				kind := match lc {
					`y` { TK.year }
					`m` { TK.month }
					`d` { TK.day }
					`h` { TK.hour }
					else { TK.second }
				}

				s.toks << Tok{kind, '', n}
				i += n
			}
			`A`, `a`, `P`, `p` {
				if has_prefix_ci(raw, i, 'AM/PM') {
					s.toks << Tok{.ampm, raw[i..i + 5], 0}
					i += 5
				} else if has_prefix_ci(raw, i, 'A/P') {
					s.toks << Tok{.ampm, raw[i..i + 3], 0}
					i += 3
				} else {
					s.toks << Tok{.lit, c.ascii_str(), 0}
					i++
				}
			}
			else {
				// keep multi-byte characters together
				mut n := 1
				for i + n < raw.len && (raw[i + n] & 0xc0) == 0x80 {
					n++
				}
				s.toks << Tok{.lit, raw[i..i + n], 0}
				i += n
			}
		}
	}
	analyse(mut s)
	return s
}

fn is_ph(k TK) bool {
	return k == .zero || k == .hash || k == .qmark
}

fn analyse(mut s Section) {
	mut is_date := false
	for t in s.toks {
		match t.kind {
			.year, .month, .day, .hour, .second, .ampm, .elapsed_h, .elapsed_m, .elapsed_s,
			.frac_sec {
				is_date = true
			}
			else {}
		}
	}
	if is_date {
		s.kind = .date
		// numeric-only tokens degrade to literals in date sections
		for mut t in s.toks {
			match t.kind {
				.slash { t = Tok{.lit, '/', 0} }
				.comma { t = Tok{.lit, ',', 0} }
				.percent { t = Tok{.lit, '%', 0} }
				.point { t = Tok{.lit, '.', 0} }
				.zero, .hash, .qmark { t = Tok{.lit, t.text, 0} }
				.exp { t = Tok{.lit, t.text, 0} }
				else {}
			}
		}
		// m / mm is minutes next to hours or seconds, months otherwise
		for i in 0 .. s.toks.len {
			if s.toks[i].kind != .month {
				continue
			}
			mut minute := false
			mut j := i - 1
			for j >= 0 {
				k := s.toks[j].kind
				if k == .hour || k == .elapsed_h {
					minute = true
					break
				}
				if k != .lit && k != .pad && k != .fill {
					break
				}
				j--
			}
			if !minute {
				j = i + 1
				for j < s.toks.len {
					k := s.toks[j].kind
					if k == .second || k == .elapsed_s {
						minute = true
						break
					}
					if k != .lit && k != .pad && k != .fill {
						break
					}
					j++
				}
			}
			if minute {
				s.toks[i].kind = .minute
			}
		}
		for t in s.toks {
			match t.kind {
				.ampm { s.has_ampm = true }
				.frac_sec { s.has_fsec = true }
				.hour, .minute, .second, .elapsed_h, .elapsed_m, .elapsed_s { s.has_time = true }
				else {}
			}
		}
		return
	}
	// ---- numeric / text / general
	mut first_ph := -1
	mut last_ph := -1
	mut exp_idx := -1
	for i, t in s.toks {
		if t.kind == .exp && exp_idx < 0 {
			exp_idx = i
		}
		if is_ph(t.kind) && (exp_idx < 0 || i < exp_idx) {
			if first_ph < 0 {
				first_ph = i
			}
			last_ph = i
		}
		if t.kind == .at {
			s.has_text = true
		}
	}
	// a slash between digit placeholders/literal digits is a fraction
	for i, t in s.toks {
		if t.kind == .slash && i > 0 && is_ph(s.toks[i - 1].kind) {
			s.has_frac = true
		}
	}
	if !s.has_frac {
		for mut t in s.toks {
			if t.kind == .slash {
				t = Tok{.lit, '/', 0}
			}
		}
	}
	s.has_exp = exp_idx >= 0
	// commas: between placeholders = thousands; after the last = scaling; before = literal
	for i in 0 .. s.toks.len {
		if s.toks[i].kind != .comma {
			continue
		}
		if first_ph >= 0 && i > first_ph && i < last_ph {
			s.thousands = true
			s.toks[i].kind = .fill // swallowed
		} else if last_ph >= 0 && i > last_ph && (exp_idx < 0 || i < exp_idx) {
			// only commas directly attached to the placeholder block scale
			mut attached := true
			for k in last_ph + 1 .. i {
				if s.toks[k].kind != .comma && s.toks[k].kind != .fill {
					attached = false
				}
			}
			if attached {
				s.scale++
				s.toks[i].kind = .fill
			} else {
				s.toks[i] = Tok{.lit, ',', 0}
			}
		} else {
			s.toks[i] = Tok{.lit, ',', 0}
		}
	}
	for t in s.toks {
		if t.kind == .percent {
			s.percents++
		}
		if is_ph(t.kind) {
			s.n_digits++
		}
	}
	mut has_general := false
	for t in s.toks {
		if t.kind == .general {
			has_general = true
		}
	}
	if has_general {
		s.kind = .general
	} else if s.n_digits > 0 || s.has_exp {
		s.kind = .number
	} else if s.has_text {
		s.kind = .text
	} else {
		s.kind = .number
		s.literal_only = true
	}
}

fn (mut f Formatter) sections(code string) []Section {
	if code in f.cache {
		return f.cache[code]
	}
	mut out := []Section{}
	for p in split_sections(code) {
		out << parse_section(p)
	}
	f.cache[code] = out
	return out
}

// ---------------------------------------------------------------- decimal

struct Decimal {
mut:
	digits []u8 // most significant first, trailing zeros trimmed
	point  int  // value = 0.DIGITS x 10^point  (digits before the decimal point)
}

fn decimal_of(v f64) Decimal {
	if v == 0.0 {
		return Decimal{}
	}
	s := '${v:.14e}'
	e_idx := s.index_u8(`e`)
	if e_idx < 0 {
		return Decimal{}
	}
	mant := s[..e_idx]
	mut exp := s[e_idx + 1..].int()
	mut digits := []u8{cap: 16}
	for c in mant {
		if c >= `0` && c <= `9` {
			digits << c - `0`
		}
	}
	for digits.len > 0 && digits.last() == 0 {
		digits.delete_last()
	}
	exp++
	return Decimal{digits, exp}
}

fn (mut d Decimal) round_to(frac int) {
	idx := d.point + frac
	if idx < 0 {
		d.digits = []u8{}
		d.point = 0
		return
	}
	if idx >= d.digits.len {
		return
	}
	round_up := d.digits[idx] >= 5
	d.digits = d.digits[..idx].clone()
	if round_up {
		mut i := idx - 1
		for i >= 0 {
			if d.digits[i] == 9 {
				d.digits[i] = 0
				i--
			} else {
				d.digits[i]++
				break
			}
		}
		if i < 0 {
			d.digits.insert(0, 1)
			d.point++
		}
	}
	for d.digits.len > 0 && d.digits.last() == 0 {
		d.digits.delete_last()
	}
	if d.digits.len == 0 {
		d.point = 0
	}
}

// int_str returns the integer digits ("" when the value is below 1).
fn (d &Decimal) int_str() string {
	if d.point <= 0 || d.digits.len == 0 {
		return ''
	}
	mut sb := strings.new_builder(d.point)
	for i in 0 .. d.point {
		sb.write_u8(if i < d.digits.len { d.digits[i] + `0` } else { `0` })
	}
	return sb.str()
}

// frac_str returns exactly n fractional digits (zero padded).
fn (d &Decimal) frac_str(n int) string {
	mut sb := strings.new_builder(n)
	for k in 0 .. n {
		idx := d.point + k
		sb.write_u8(if idx >= 0 && idx < d.digits.len { d.digits[idx] + `0` } else { `0` })
	}
	return sb.str()
}

// ---------------------------------------------------------------- general

fn format_general(v f64) string {
	if v == 0.0 {
		return '0'
	}
	neg := v < 0
	a := if neg { -v } else { v }
	mut d := decimal_of(a)
	exp10 := d.point - 1
	mut out := ''
	if exp10 >= 11 || exp10 < -4 {
		// scientific: the mantissa fits an 11 character budget
		abs_e := if exp10 < 0 { -exp10 } else { exp10 }
		decs := if abs_e >= 100 { 4 } else { 5 }
		mut e := exp10
		d.point = 1
		d.round_to(decs)
		if d.point > 1 {
			d.point = 1 // 9.999995 rounded up to 10.00000
			e++
		}
		first := if d.digits.len > 0 { u8(d.digits[0] + 48).ascii_str() } else { '0' }
		mut rest := ''
		for k in 1 .. d.digits.len {
			rest += u8(d.digits[k] + 48).ascii_str()
		}
		sign := if e < 0 { '-' } else { '+' }
		ae := if e < 0 { -e } else { e }
		es := if ae < 10 { '0${ae}' } else { '${ae}' }
		out = '${first}${if rest.len > 0 { '.' + rest } else { '' }}E${sign}${es}'
	} else {
		int_digits := if d.point > 0 { d.point } else { 1 }
		decs := if exp10 >= 0 { 10 - int_digits } else { 9 }
		d.round_to(if decs < 0 { 0 } else { decs })
		ip := d.int_str()
		mut fp := d.frac_str(if decs < 0 { 0 } else { decs })
		for fp.len > 0 && fp[fp.len - 1] == `0` {
			fp = fp[..fp.len - 1]
		}
		out = (if ip.len == 0 { '0' } else { ip }) + (if fp.len > 0 { '.' + fp } else { '' })
	}
	return if neg { '-' + out } else { out }
}

// ---------------------------------------------------------------- selection

fn cond_matches(s &Section, v f64) bool {
	return match s.cond_op {
		'>' { v > s.cond_val }
		'<' { v < s.cond_val }
		'>=' { v >= s.cond_val }
		'<=' { v <= s.cond_val }
		'=' { v == s.cond_val }
		'<>' { v != s.cond_val }
		else { false }
	}
}

// choose picks the section for a number; use_abs says whether the sign is
// carried by the section (the second section of "pos;neg" shows no minus).
fn choose(secs []Section, v f64) (int, bool) {
	n := secs.len
	mut any_cond := false
	for s in secs {
		if s.has_cond {
			any_cond = true
		}
	}
	if any_cond {
		for i, s in secs {
			if s.has_cond {
				if cond_matches(&s, v) {
					return i, v < 0 && (i > 0 || s.cond_op.starts_with('<'))
				}
			} else if i < 3 {
				return i, v < 0 && i > 0
			}
		}
		return n - 1, v < 0
	}
	if n == 1 {
		return 0, false
	}
	if v < 0 {
		return 1, true
	}
	if v == 0 && n >= 3 {
		return 2, false
	}
	return 0, false
}

// ---------------------------------------------------------------- rendering

fn pad_digits(ph TK) string {
	return match ph {
		.zero { '0' }
		.qmark { ' ' }
		else { '' }
	}
}

fn render_plain(s &Section, v f64) string {
	// scale: percents (x100 each) and trailing commas (/1000 each)
	mut d := decimal_of(v)
	if d.digits.len > 0 {
		d.point += 2 * s.percents - 3 * s.scale
	}
	// split placeholders around the decimal point
	mut point_idx := -1
	for i, t in s.toks {
		if t.kind == .point {
			point_idx = i
			break
		}
	}
	mut n_int := 0
	mut n_frac := 0
	for i, t in s.toks {
		if is_ph(t.kind) {
			if point_idx >= 0 && i > point_idx {
				n_frac++
			} else {
				n_int++
			}
		}
	}
	d.round_to(n_frac)
	ip := d.int_str()
	fp := d.frac_str(n_frac)
	mut last_sig := -1
	for k in 0 .. fp.len {
		if fp[k] != `0` {
			last_sig = k
		}
	}
	mut sb := strings.new_builder(32)
	mut int_seen := 0
	mut frac_seen := 0
	for i, t in s.toks {
		match t.kind {
			.zero, .hash, .qmark {
				if point_idx >= 0 && i > point_idx {
					if frac_seen <= last_sig {
						sb.write_u8(fp[frac_seen])
					} else {
						sb.write_string(pad_digits(t.kind))
					}
					frac_seen++
				} else {
					pos := n_int - 1 - int_seen // digit position counted from the right
					if int_seen == 0 && ip.len > n_int {
						// surplus high digits are printed at the first placeholder
						for k in 0 .. ip.len - n_int {
							sb.write_u8(ip[k])
							p := ip.len - 1 - k
							if s.thousands && p > 0 && p % 3 == 0 {
								sb.write_u8(`,`)
							}
						}
					}
					mut wrote := false
					if pos < ip.len {
						sb.write_u8(ip[ip.len - 1 - pos])
						wrote = true
					} else {
						pd := pad_digits(t.kind)
						sb.write_string(pd)
						wrote = pd == '0'
					}
					if wrote && s.thousands && pos > 0 && pos % 3 == 0 {
						sb.write_u8(`,`)
					}
					int_seen++
				}
			}
			.point {
				sb.write_u8(`.`)
			}
			.lit, .pad {
				sb.write_string(t.text)
			}
			.percent {
				sb.write_u8(`%`)
			}
			else {}
		}
	}
	return sb.str()
}

fn render_number_locale(s &Section, v f64, loc Locale) string {
	dec := if loc.decimal.len > 0 { loc.decimal } else { '.' }
	thou := if loc.thousands.len > 0 { loc.thousands } else { ',' }
	raw := render_number(s, v)
	if dec == '.' && thou == ',' {
		return raw
	}
	// Swap decimal/thousands separators only in numeric characters (preserve literals where possible)
	mut out := strings.new_builder(raw.len + 4)
	for i, ch in raw {
		if ch == `,` && s.thousands && i > 0 && raw[i - 1] >= `0` && raw[i - 1] <= `9`
			&& i + 1 < raw.len && raw[i + 1] >= `0` && raw[i + 1] <= `9` {
			out.write_string(thou)
		} else if ch == `.` && ((i > 0 && raw[i - 1] >= `0` && raw[i - 1] <= `9`)
			|| (i + 1 < raw.len && raw[i + 1] >= `0` && raw[i + 1] <= `9`)) {
			out.write_string(dec)
		} else {
			out.write_u8(ch)
		}
	}
	return out.str()
}

fn render_exp(s &Section, v f64) string {
	mut exp_idx := -1
	for i, t in s.toks {
		if t.kind == .exp {
			exp_idx = i
			break
		}
	}
	mut point_idx := -1
	mut n_int := 0
	mut n_frac := 0
	for i in 0 .. exp_idx {
		t := s.toks[i]
		if t.kind == .point {
			point_idx = i
		} else if is_ph(t.kind) {
			if point_idx >= 0 {
				n_frac++
			} else {
				n_int++
			}
		}
	}
	mut exp_digits := 0
	mut after := exp_idx + 1
	for after < s.toks.len && is_ph(s.toks[after].kind) {
		if s.toks[after].kind == .zero {
			exp_digits++
		}
		after++
	}
	mut d := decimal_of(v)
	mut e := 0
	if d.digits.len > 0 {
		e = d.point - 1
		mut shift := 0
		if n_int > 1 {
			shift = ((e % n_int) + n_int) % n_int
		}
		e -= shift
		d.point = 1 + shift
		d.round_to(n_frac)
		if d.point > 1 + shift {
			// rounding carried into a new integer digit (9.99 -> 10.0)
			e++
			d.point = 1 + shift
			if shift > 0 && d.digits.len > 0 {
				// engineering notation: re-normalise
				d = decimal_of(v)
				d.point = 1 + shift
			}
		}
	}
	ip := d.int_str()
	fp := d.frac_str(n_frac)
	mut last_sig := -1
	for k in 0 .. fp.len {
		if fp[k] != `0` {
			last_sig = k
		}
	}
	mut sb := strings.new_builder(32)
	mut int_seen := 0
	mut frac_seen := 0
	for i in 0 .. exp_idx {
		t := s.toks[i]
		match t.kind {
			.zero, .hash, .qmark {
				if point_idx >= 0 && i > point_idx {
					if frac_seen <= last_sig {
						sb.write_u8(fp[frac_seen])
					} else {
						sb.write_string(pad_digits(t.kind))
					}
					frac_seen++
				} else {
					pos := n_int - 1 - int_seen
					if int_seen == 0 && ip.len > n_int {
						sb.write_string(ip[..ip.len - n_int])
					}
					if pos < ip.len {
						sb.write_u8(ip[ip.len - 1 - pos])
					} else {
						sb.write_string(pad_digits(t.kind))
					}
					int_seen++
				}
			}
			.point {
				sb.write_u8(`.`)
			}
			.lit, .pad {
				sb.write_string(t.text)
			}
			else {}
		}
	}
	sign := if e < 0 {
		'-'
	} else if s.toks[exp_idx].text.ends_with('+') {
		'+'
	} else {
		''
	}
	ae := if e < 0 { -e } else { e }
	mut es := '${ae}'
	for es.len < exp_digits {
		es = '0' + es
	}
	sb.write_string('E${sign}${es}')
	for i in after .. s.toks.len {
		t := s.toks[i]
		if t.kind == .lit || t.kind == .pad {
			sb.write_string(t.text)
		}
	}
	return sb.str()
}

fn gcd(a int, b int) int {
	mut x := a
	mut y := b
	for y != 0 {
		x, y = y, x % y
	}
	return x
}

fn render_fraction(s &Section, v f64) string {
	mut slash := -1
	for i, t in s.toks {
		if t.kind == .slash {
			slash = i
			break
		}
	}
	// numerator placeholders directly before the slash
	mut ns := slash
	for ns > 0 && is_ph(s.toks[ns - 1].kind) {
		ns--
	}
	n_num := slash - ns
	// whole-number placeholders before the numerator (separated by literals)
	mut whole_ph := 0
	for i in 0 .. ns {
		if is_ph(s.toks[i].kind) {
			whole_ph++
		}
	}
	// denominator: placeholders or fixed literal digits
	mut de := slash + 1
	mut den_ph := 0
	mut fixed_den := 0
	for de < s.toks.len {
		t := s.toks[de]
		if is_ph(t.kind) {
			den_ph++
			de++
		} else if t.kind == .lit && t.text.len == 1 && t.text[0] >= `0` && t.text[0] <= `9` {
			fixed_den = fixed_den * 10 + int(t.text[0] - `0`)
			de++
		} else {
			break
		}
	}
	scaled := v * f64(pow10(2 * s.percents))
	mut whole := i64(0)
	mut frac := scaled
	if whole_ph > 0 {
		whole = i64(scaled)
		frac = scaled - f64(whole)
	}
	mut num := 0
	mut den := 1
	if fixed_den > 0 {
		den = fixed_den
		num = int(frac * f64(den) + 0.5)
	} else {
		max_den := pow10(if den_ph > 0 { den_ph } else { 1 }) - 1
		mut best_err := 1e18
		for dd in 1 .. max_den + 1 {
			nn := int(frac * f64(dd) + 0.5)
			err := math.abs(frac - f64(nn) / f64(dd))
			if err < best_err - 1e-15 {
				best_err = err
				num = nn
				den = dd
				if err < 1e-12 {
					break
				}
			}
		}
		g := gcd(num, den)
		if g > 1 {
			num /= g
			den /= g
		}
	}
	if whole_ph > 0 && num >= den && den > 0 {
		whole += i64(num / den)
		num = num % den
	}
	mut sb := strings.new_builder(24)
	for i, t in s.toks {
		if i >= ns && i <= de - 1 && (is_ph(t.kind) || t.kind == .slash || t.kind == .lit) {
			if i == ns {
				// emit the whole fraction block once
				if num == 0 && whole_ph > 0 {
					sb.write_string(' '.repeat(n_num + 1 +
						if den_ph > 0 { den_ph } else { fixed_den.str().len }))
				} else {
					mut ns_str := '${num}'
					if ns_str.len < n_num {
						mut pre := ''
						for k in 0 .. n_num - ns_str.len {
							pre += match s.toks[ns + k].kind {
								.zero { '0' }
								.qmark { ' ' }
								else { '' }
							}
						}
						ns_str = pre + ns_str
					}
					mut ds_str := '${den}'
					if fixed_den == 0 {
						for ds_str.len < den_ph {
							ds_str += ' '
						}
					}
					sb.write_string('${ns_str}/${ds_str}')
				}
			}
			continue
		}
		match t.kind {
			.zero, .hash, .qmark {
				if i < ns {
					ws := '${whole}'
					if whole == 0 && t.kind != .zero {
						sb.write_string(pad_digits(t.kind))
					} else {
						sb.write_string(ws)
					}
				}
			}
			.lit, .pad {
				sb.write_string(t.text)
			}
			.percent {
				sb.write_u8(`%`)
			}
			else {}
		}
	}
	return sb.str()
}

fn pow10(n int) int {
	mut r := 1
	for _ in 0 .. n {
		r *= 10
	}
	return r
}

fn render_number(s &Section, v f64) string {
	if s.literal_only {
		mut sb := strings.new_builder(16)
		for t in s.toks {
			if t.kind == .lit || t.kind == .pad {
				sb.write_string(t.text)
			}
		}
		return sb.str()
	}
	if s.has_exp {
		return render_exp(s, v)
	}
	if s.has_frac {
		return render_fraction(s, v)
	}
	return render_plain(s, v)
}

fn render_general_section(s &Section, v f64) string {
	mut sb := strings.new_builder(24)
	for t in s.toks {
		match t.kind {
			.general { sb.write_string(format_general(v)) }
			.lit, .pad { sb.write_string(t.text) }
			else {}
		}
	}
	return sb.str()
}

fn render_text_section(s &Section, text string) string {
	mut sb := strings.new_builder(text.len + 8)
	for t in s.toks {
		match t.kind {
			.at { sb.write_string(text) }
			.lit, .pad { sb.write_string(t.text) }
			else {}
		}
	}
	return sb.str()
}

fn render_date(s &Section, serial f64, epoch xdate.Epoch, loc Locale) string {
	if serial < 0 {
		return '##########'
	}
	// without fractional seconds Excel rounds the displayed time to the second
	adj := if s.has_time && !s.has_fsec { serial + 0.5 / 86400.0 } else { serial }
	dt := xdate.from_serial(adj, epoch)
	total_secs := i64(adj * 86400.0)
	mut sb := strings.new_builder(32)
	mut h12 := dt.hour % 12
	if h12 == 0 {
		h12 = 12
	}
	for t in s.toks {
		match t.kind {
			.year {
				if t.n <= 2 {
					sb.write_string('${dt.year % 100:02}')
				} else {
					sb.write_string('${dt.year:04}')
				}
			}
			.month {
				ms := if loc.months.len == 12 { loc.months } else { month_names }
				mshort := if loc.months_short.len == 12 { loc.months_short } else { []string{} }
				match t.n {
					1 {
						sb.write_string('${dt.month}')
					}
					2 {
						sb.write_string('${dt.month:02}')
					}
					3 {
						if mshort.len == 12 {
							sb.write_string(mshort[dt.month - 1])
						} else {
							sb.write_string(ms[dt.month - 1][..3])
						}
					}
					4 {
						sb.write_string(ms[dt.month - 1])
					}
					else {
						runes := ms[dt.month - 1].runes()
						if runes.len > 0 {
							sb.write_string(runes[0].str())
						}
					}
				}
			}
			.day {
				wd := xdate.weekday(dt.year, dt.month, dt.day)
				// Excel's 1900 calendar is one day off before 1900-03-01 (and has a Feb 29)
				early := epoch == .windows1900 && dt.year == 1900
					&& (dt.month == 1 || dt.month == 2)
				wdi := if early { (wd + 6) % 7 } else { wd }
				ds := if loc.days.len == 7 { loc.days } else { day_names }
				dshort := if loc.days_short.len == 7 { loc.days_short } else { []string{} }
				match t.n {
					1 {
						sb.write_string('${dt.day}')
					}
					2 {
						sb.write_string('${dt.day:02}')
					}
					3 {
						if dshort.len == 7 {
							sb.write_string(dshort[wdi])
						} else {
							sb.write_string(ds[wdi][..3])
						}
					}
					else {
						sb.write_string(ds[wdi])
					}
				}
			}
			.hour {
				hv := if s.has_ampm { h12 } else { dt.hour }
				sb.write_string(if t.n >= 2 { '${hv:02}' } else { '${hv}' })
			}
			.minute {
				sb.write_string(if t.n >= 2 { '${dt.minute:02}' } else { '${dt.minute}' })
			}
			.second {
				sb.write_string(if t.n >= 2 { '${dt.second:02}' } else { '${dt.second}' })
			}
			.frac_sec {
				ms := dt.nano / 1_000_000
				mut f := '${ms:03}'
				if t.n < 3 {
					f = f[..t.n]
				}
				sb.write_string('.${f}')
			}
			.ampm {
				pm := dt.hour >= 12
				txt := t.text
				if txt.len == 5 {
					am, pmv := if txt[0] == `a` { 'am', 'pm' } else { 'AM', 'PM' }
					sb.write_string(if pm { pmv } else { am })
				} else {
					am, pmv := if txt[0] == `a` { 'a', 'p' } else { 'A', 'P' }
					sb.write_string(if pm { pmv } else { am })
				}
			}
			.elapsed_h {
				h := total_secs / 3600
				sb.write_string(if t.n >= 2 { '${h:02}' } else { '${h}' })
			}
			.elapsed_m {
				m := total_secs / 60
				sb.write_string(if t.n >= 2 { '${m:02}' } else { '${m}' })
			}
			.elapsed_s {
				sb.write_string(if t.n >= 2 { '${total_secs:02}' } else { '${total_secs}' })
			}
			.lit, .pad {
				sb.write_string(t.text)
			}
			else {}
		}
	}
	return sb.str()
}

// ---------------------------------------------------------------- public API

// format_ex renders a number with the given format code.
pub fn (mut f Formatter) format_ex(v f64, code string) Formatted {
	if code.len == 0 || code == 'General' {
		return Formatted{format_general(v), ''}
	}
	secs := f.sections(code)
	if secs.len == 0 {
		return Formatted{format_general(v), ''}
	}
	idx, use_abs := choose(secs, v)
	s := &secs[idx]
	av := if use_abs && v < 0 { -v } else { v }
	text := match s.kind {
		.date {
			render_date(s, v, f.epoch, f.locale)
		}
		.general {
			render_general_section(s, av)
		}
		.text {
			render_text_section(s, format_general(v))
		}
		.number {
			mut body := render_number_locale(s, if av < 0 { -av } else { av }, f.locale)
			// the minus sign belongs in front when the section does not carry it
			if v < 0 && !use_abs && !s.literal_only {
				body = '-' + body
			}
			body
		}
	}

	return Formatted{text, s.color}
}

// format_f64 renders a number with the given format code.
pub fn (mut f Formatter) format_f64(v f64, code string) string {
	return f.format_ex(v, code).text
}

// format_text renders a string with the text section of a format code.
pub fn (mut f Formatter) format_text(s string, code string) string {
	if code.len == 0 || code == 'General' || code == '@' {
		return s
	}
	secs := f.sections(code)
	if secs.len == 4 {
		return render_text_section(&secs[3], s)
	}
	if secs.len == 1 && secs[0].kind == .text {
		return render_text_section(&secs[0], s)
	}
	return s
}

// format_f64 renders v with `code` using the 1900 date system.
pub fn format_f64(v f64, code string) string {
	mut f := new_formatter(.windows1900)
	return f.format_f64(v, code)
}

// format_f64_epoch renders v with an explicit date system.
pub fn format_f64_epoch(v f64, code string, epoch xdate.Epoch) string {
	mut f := new_formatter(epoch)
	return f.format_f64(v, code)
}

// format_text renders a text value with `code`.
pub fn format_text(s string, code string) string {
	mut f := new_formatter(.windows1900)
	return f.format_text(s, code)
}

// is_date_code reports whether `code` renders dates/times.
pub fn is_date_code(code string) bool {
	return xdate.is_date_format(code)
}
