module formula

import math
import strings
import openvxl.coord
import openvxl.numfmt

// Blank is an empty cell / omitted argument.
pub struct Blank {}

// Omitted marks an optional LAMBDA parameter that was not supplied by the caller.
pub struct Omitted {}

// LambdaVal is a first-class LAMBDA(param1, ..., body) closure.
pub struct LambdaVal {
pub:
	params   []string
	body     Expr
	captured map[string]Value
}

pub enum ErrKind {
	null
	div0
	value
	ref
	name
	num
	na
	spill
	calc
	circular
}

pub fn (k ErrKind) text() string {
	return match k {
		.null { '#NULL!' }
		.div0 { '#DIV/0!' }
		.value { '#VALUE!' }
		.ref { '#REF!' }
		.name { '#NAME?' }
		.num { '#NUM!' }
		.na { '#N/A' }
		.spill { '#SPILL!' }
		.calc { '#CALC!' }
		.circular { '#CIRCULAR!' }
	}
}

// FErr is an error value flowing through a calculation.
pub struct FErr {
pub:
	kind ErrKind
}

// Array is a 2-D block of values stored row-major.
pub struct Array {
pub mut:
	rows int
	cols int
	data []Value
}

// RangeRef is an unevaluated reference to cells; functions that need the
// shape of a range (ROW, INDEX, VLOOKUP ...) receive it before it is read.
pub struct RangeRef {
pub:
	sheet string
	r     coord.Range
}

pub type Value = Blank | Omitted | f64 | string | bool | FErr | Array | RangeRef | LambdaVal

pub fn err(k ErrKind) Value {
	return FErr{k}
}

pub const e_div0 = FErr{.div0}
pub const e_value = FErr{.value}
pub const e_ref = FErr{.ref}
pub const e_name = FErr{.name}
pub const e_num = FErr{.num}
pub const e_na = FErr{.na}

pub fn parse_err_text(s string) ?ErrKind {
	return match s.to_upper() {
		'#NULL!' { ErrKind.null }
		'#DIV/0!' { ErrKind.div0 }
		'#VALUE!' { ErrKind.value }
		'#REF!' { ErrKind.ref }
		'#NAME?' { ErrKind.name }
		'#NUM!' { ErrKind.num }
		'#N/A' { ErrKind.na }
		'#SPILL!' { ErrKind.spill }
		'#CALC!' { ErrKind.calc }
		else { none }
	}
}

pub fn is_err(v Value) bool {
	return v is FErr
}

fn new_array(rows int, cols int) Array {
	return Array{
		rows: rows
		cols: cols
		data: []Value{len: rows * cols, init: Value(Blank{})}
	}
}

pub fn (a &Array) get(r int, c int) Value {
	return a.data[r * a.cols + c]
}

pub fn (mut a Array) set(r int, c int, v Value) {
	a.data[r * a.cols + c] = v
}

// ---------------------------------------------------------------- number <-> text

// number_to_text converts a number the way Excel does when it concatenates
// or compares text: up to 15 significant digits, no padding.
pub fn number_to_text(f f64) string {
	if f == 0 {
		return '0'
	}
	if math.is_nan(f) || math.is_inf(f, 0) {
		return '#NUM!'
	}
	if f == math.floor(f) && math.abs(f) < 1e15 {
		return '${i64(f)}'
	}
	s := '${f:.14e}'
	e_idx := s.index_u8(`e`)
	mant := s[..e_idx]
	exp := s[e_idx + 1..].int()
	neg := mant.starts_with('-')
	mut digits := mant.replace('-', '').replace('.', '')
	for digits.len > 1 && digits[digits.len - 1] == `0` {
		digits = digits[..digits.len - 1]
	}
	mut out := ''
	if exp >= 15 || exp < -9 {
		out = digits[..1]
		if digits.len > 1 {
			out += '.' + digits[1..]
		}
		sign := if exp < 0 { '-' } else { '+' }
		ae := if exp < 0 { -exp } else { exp }
		out += 'E${sign}${if ae < 10 { '0' } else { '' }}${ae}'
	} else if exp >= 0 {
		if digits.len <= exp + 1 {
			out = digits + '0'.repeat(exp + 1 - digits.len)
		} else {
			out = digits[..exp + 1] + '.' + digits[exp + 1..]
		}
	} else {
		out = '0.' + '0'.repeat(-exp - 1) + digits
	}
	return if neg { '-' + out } else { out }
}

// parse_number_text reads a number the way VALUE() does: optional sign,
// thousands separators, percent, currency symbol and exponent are accepted.
pub fn parse_number_text(s string) ?f64 {
	mut t := s.trim_space()
	if t.len == 0 {
		return none
	}
	mut pct := 0
	for t.ends_with('%') {
		pct++
		t = t[..t.len - 1].trim_space()
	}
	mut neg := false
	if t.starts_with('(') && t.ends_with(')') && t.len > 2 {
		neg = true
		t = t[1..t.len - 1]
	}
	if t.starts_with('$') {
		t = t[1..]
	}
	if t.starts_with('-') {
		neg = !neg
		t = t[1..]
	} else if t.starts_with('+') {
		t = t[1..]
	}
	if t.starts_with('$') {
		t = t[1..]
	}
	if t.len == 0 {
		return none
	}
	// thousands separators
	if t.contains(',') {
		parts := t.split('.')
		ip := parts[0]
		groups := ip.split(',')
		if groups[0].len == 0 || groups[0].len > 3 {
			return none
		}
		for g in groups[1..] {
			if g.len != 3 {
				return none
			}
		}
		t = ip.replace(',', '') + if parts.len > 1 { '.' + parts[1] } else { '' }
	}
	mut digits := 0
	mut dots := 0
	mut i := 0
	for i < t.len {
		c := t[i]
		if c >= `0` && c <= `9` {
			digits++
		} else if c == `.` {
			dots++
		} else {
			break
		}
		i++
	}
	if digits == 0 || dots > 1 {
		return none
	}
	if i < t.len {
		if t[i] != `e` && t[i] != `E` {
			return none
		}
		i++
		if i < t.len && (t[i] == `+` || t[i] == `-`) {
			i++
		}
		mut ed := 0
		for i < t.len && t[i] >= `0` && t[i] <= `9` {
			ed++
			i++
		}
		if ed == 0 || i != t.len {
			return none
		}
	}
	mut v := t.f64()
	for _ in 0 .. pct {
		v /= 100.0
	}
	return if neg { -v } else { v }
}

// ---------------------------------------------------------------- coercion

// scalar reduces arrays and ranges to a single value by taking the top-left element.
pub fn first_of(v Value) Value {
	if v is Array {
		if v.data.len == 0 {
			return Blank{}
		}
		return v.data[0]
	}
	return v
}

// to_num converts for arithmetic.  Booleans count as 1/0, text must parse.
pub fn to_num(v Value) !f64 {
	match v {
		Blank, Omitted {
			return 0
		}
		f64 {
			return v
		}
		bool {
			return if v { 1.0 } else { 0.0 }
		}
		string {
			if n := parse_number_text(v) {
				return n
			}
			return error('#VALUE!')
		}
		FErr {
			return error(v.kind.text())
		}
		Array {
			return to_num(first_of(v))
		}
		RangeRef, LambdaVal {
			return error('#VALUE!')
		}
	}
}

// to_text converts for concatenation / text functions.
pub fn to_text(v Value) string {
	return match v {
		Blank, Omitted {
			''
		}
		f64 {
			number_to_text(v)
		}
		bool {
			if v {
				'TRUE'
			} else {
				'FALSE'
			}
		}
		string {
			v
		}
		FErr {
			v.kind.text()
		}
		Array {
			if v.data.len > 0 {
				to_text(v.data[0])
			} else {
				''
			}
		}
		RangeRef {
			''
		}
		LambdaVal {
			'#CALC!'
		}
	}
}

pub fn to_bool(v Value) !bool {
	match v {
		Blank, Omitted {
			return false
		}
		bool {
			return v
		}
		f64 {
			return v != 0
		}
		string {
			u := v.to_upper()
			if u == 'TRUE' {
				return true
			}
			if u == 'FALSE' {
				return false
			}
			return error('#VALUE!')
		}
		FErr {
			return error(v.kind.text())
		}
		Array {
			return to_bool(first_of(v))
		}
		RangeRef, LambdaVal {
			return error('#VALUE!')
		}
	}
}

// err_from converts the message of an error produced by to_num & co. back to a value.
pub fn err_from(e IError) Value {
	m := e.msg()
	if k := parse_err_text(m) {
		return FErr{k}
	}
	return FErr{.value}
}

// ---------------------------------------------------------------- comparison

fn type_rank(v Value) int {
	return match v {
		Blank { 0 }
		f64 { 1 }
		string { 2 }
		bool { 3 }
		else { 4 }
	}
}

// compare orders two scalar values like Excel: numbers < text < logical;
// text compares case-insensitively; blanks adopt the other side's type.
pub fn compare(a_in Value, b_in Value) int {
	mut a := first_of(a_in)
	mut b := first_of(b_in)
	if a is Blank {
		a = match b {
			string { Value('') }
			bool { Value(false) }
			else { Value(f64(0)) }
		}
	}
	if b is Blank {
		b = match a {
			string { Value('') }
			bool { Value(false) }
			else { Value(f64(0)) }
		}
	}
	ra := type_rank(a)
	rb := type_rank(b)
	if ra != rb {
		return if ra < rb { -1 } else { 1 }
	}
	match a {
		f64 {
			bv := b as f64
			return if a < bv {
				-1
			} else if a > bv {
				1
			} else {
				0
			}
		}
		string {
			bs := (b as string).to_lower()
			as_ := a.to_lower()
			return if as_ < bs {
				-1
			} else if as_ > bs {
				1
			} else {
				0
			}
		}
		bool {
			bb := b as bool
			return if a == bb {
				0
			} else if !a {
				-1
			} else {
				1
			}
		}
		else {
			return 0
		}
	}
}

// ---------------------------------------------------------------- wildcard / criteria

// wildcard_match implements Excel's * ? ~ pattern matching (case-insensitive).
pub fn wildcard_match(pattern string, text string) bool {
	p := pattern.to_lower().runes()
	t := text.to_lower().runes()
	return wm(p, 0, t, 0)
}

fn wm(p []rune, pi_ int, t []rune, ti_ int) bool {
	mut pi := pi_
	mut ti := ti_
	for pi < p.len {
		c := p[pi]
		if c == `*` {
			for pi < p.len && p[pi] == `*` {
				pi++
			}
			if pi == p.len {
				return true
			}
			for k in ti .. t.len + 1 {
				if wm(p, pi, t, k) {
					return true
				}
			}
			return false
		}
		if ti >= t.len {
			return false
		}
		if c == `?` {
			pi++
			ti++
			continue
		}
		mut lit := c
		if c == `~` && pi + 1 < p.len {
			pi++
			lit = p[pi]
		}
		if t[ti] != lit {
			return false
		}
		pi++
		ti++
	}
	return ti == t.len
}

// Criteria is a parsed COUNTIF/SUMIF style condition.
pub struct Criteria {
pub mut:
	op      string // =, <>, <, <=, >, >=
	number  f64
	is_num  bool
	text    string
	is_bool bool
	flag    bool
	blank   bool
}

pub fn parse_criteria(v Value) Criteria {
	mut c := Criteria{
		op: '='
	}
	match v {
		f64 {
			c.is_num = true
			c.number = v
			return c
		}
		bool {
			c.is_bool = true
			c.flag = v
			return c
		}
		Blank {
			c.is_num = true
			c.number = 0
			return c
		}
		else {}
	}

	s := to_text(v)
	mut rest := s
	for op in ['<>', '>=', '<=', '=', '>', '<'] {
		if s.starts_with(op) {
			c.op = op
			rest = s[op.len..]
			break
		}
	}
	if rest == '' && c.op == '=' {
		c.blank = true
		c.text = ''
		return c
	}
	if n := parse_number_text(rest) {
		c.is_num = true
		c.number = n
		return c
	}
	u := rest.to_upper()
	if u == 'TRUE' || u == 'FALSE' {
		c.is_bool = true
		c.flag = u == 'TRUE'
		return c
	}
	c.text = rest
	return c
}

pub fn (c &Criteria) matches(v Value) bool {
	x := first_of(v)
	if c.is_num {
		n := match x {
			f64 {
				x
			}
			string {
				// text that looks numeric does not match a numeric criterion
				return c.op == '<>'
			}
			bool {
				return c.op == '<>'
			}
			Blank {
				if c.op == '=' || c.op == '<>' {
					return c.op == '<>'
				}
				return false
			}
			else {
				return false
			}
		}

		return match c.op {
			'=' { n == c.number }
			'<>' { n != c.number }
			'<' { n < c.number }
			'<=' { n <= c.number }
			'>' { n > c.number }
			'>=' { n >= c.number }
			else { false }
		}
	}
	if c.is_bool {
		b := match x {
			bool {
				x
			}
			else {
				return c.op == '<>'
			}
		}

		return if c.op == '<>' { b != c.flag } else { b == c.flag }
	}
	// text / blank criteria
	if c.blank {
		return x is Blank || (x is string && x == '')
	}
	s := match x {
		string {
			x
		}
		f64 {
			number_to_text(x)
		}
		bool {
			if x { 'TRUE' } else { 'FALSE' }
		}
		Blank {
			''
		}
		else {
			return false
		}
	}

	has_wild := c.text.contains('*') || c.text.contains('?') || c.text.contains('~')
	matched := if has_wild { wildcard_match(c.text, s) } else { s.to_lower() == c.text.to_lower() }
	return match c.op {
		'=' {
			matched
		}
		'<>' {
			!matched
		}
		'<' {
			s.to_lower() < c.text.to_lower()
		}
		'<=' {
			s.to_lower() <= c.text.to_lower()
		}
		'>' {
			s.to_lower() > c.text.to_lower()
		}
		'>=' {
			s.to_lower() >= c.text.to_lower()
		}
		else {
			false
		}
	}
}

// format_value renders a value for TEXT() style output.
pub fn format_for_text(v f64, code string, mut f numfmt.Formatter) string {
	return f.format_f64(v, code)
}

fn join_text(parts []string) string {
	mut sb := strings.new_builder(32)
	for p in parts {
		sb.write_string(p)
	}
	return sb.str()
}
