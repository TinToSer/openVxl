module openvxl

import math
import time
import openvxl.xdate

// Empty is the value of a blank cell.
pub struct Empty {}

// CellError is one of the spreadsheet error values.
pub enum CellError {
	null
	div0
	value
	ref
	name
	num
	na
	getting_data
	spill
	calc
	circular
}

// str returns the text Excel displays for the error.
pub fn (e CellError) str() string {
	return match e {
		.null { '#NULL!' }
		.div0 { '#DIV/0!' }
		.value { '#VALUE!' }
		.ref { '#REF!' }
		.name { '#NAME?' }
		.num { '#NUM!' }
		.na { '#N/A' }
		.getting_data { '#GETTING_DATA' }
		.spill { '#SPILL!' }
		.calc { '#CALC!' }
		.circular { '#CIRCULAR!' }
	}
}

// parse_error converts "#DIV/0!" and friends to a CellError.
pub fn parse_error(s string) ?CellError {
	return match s.to_upper() {
		'#NULL!' { CellError.null }
		'#DIV/0!' { CellError.div0 }
		'#VALUE!' { CellError.value }
		'#REF!' { CellError.ref }
		'#NAME?' { CellError.name }
		'#NUM!' { CellError.num }
		'#N/A' { CellError.na }
		'#GETTING_DATA' { CellError.getting_data }
		'#SPILL!' { CellError.spill }
		'#CALC!' { CellError.calc }
		else { none }
	}
}

// RichRun is a run of text with its own character formatting.
pub struct RichRun {
pub mut:
	text     string
	font     Font
	has_font bool
}

// RichText is a string made of differently formatted runs.
pub struct RichText {
pub mut:
	runs []RichRun
}

// plain returns the text without formatting.
pub fn (r RichText) plain() string {
	mut s := ''
	for run in r.runs {
		s += run.text
	}
	return s
}

// rich builds a RichText from plain-text runs, handy in examples.
pub fn rich(runs ...RichRun) RichText {
	return RichText{
		runs: runs
	}
}

// rich_run creates a formatted run.
pub fn rich_run(text string, font Font) RichRun {
	return RichRun{
		text:     text
		font:     font
		has_font: true
	}
}

// CellValue is everything a cell can hold.  Integer and floating point
// literals, strings and booleans convert implicitly where a CellValue is
// expected, so ws.set_value('A1', 42) just works.
pub type CellValue = Empty
	| string
	| int
	| i64
	| f64
	| bool
	| CellError
	| xdate.DateTime
	| time.Time
	| RichText

// CellType classifies the content of a cell.
pub enum CellType {
	empty
	string
	number
	bool
	date
	error
	rich
}

pub fn (v CellValue) is_empty() bool {
	return v is Empty
}

// kind returns the CellType of a value.
pub fn (v CellValue) kind() CellType {
	return match v {
		Empty { .empty }
		string { .string }
		int, i64, f64 { .number }
		bool { .bool }
		CellError { .error }
		xdate.DateTime, time.Time { .date }
		RichText { .rich }
	}
}

// num_to_str renders a number the way it is stored in the file: integers
// without a fraction, everything else with the shortest round-tripping digits.
pub fn num_to_str(f f64) string {
	if f == math.floor(f) && math.abs(f) < 1e15 {
		return '${i64(f)}'
	}
	mut s := '${f}'
	// V prints 1e+20 style exponents in lower case; Excel accepts both
	if s.ends_with('.0') {
		s = s[..s.len - 2]
	}
	return s
}

// str is the raw (unformatted) text of the value.
pub fn (v CellValue) str() string {
	return match v {
		Empty {
			''
		}
		string {
			v
		}
		int {
			i64(v).str()
		}
		i64 {
			i64(v).str()
		}
		f64 {
			num_to_str(v)
		}
		bool {
			if v {
				'TRUE'
			} else {
				'FALSE'
			}
		}
		CellError {
			v.str()
		}
		xdate.DateTime {
			v.str()
		}
		time.Time {
			v.format_ss()
		}
		RichText {
			v.plain()
		}
	}
}

// as_f64 converts numbers, booleans and numeric strings to f64.
pub fn (v CellValue) as_f64() ?f64 {
	return match v {
		int {
			f64(v)
		}
		i64 {
			f64(v)
		}
		f64 {
			v
		}
		bool {
			if v {
				f64(1)
			} else {
				f64(0)
			}
		}
		string {
			parse_number(v)
		}
		xdate.DateTime {
			xdate.to_serial(v, .windows1900)
		}
		else {
			none
		}
	}
}

// parse_number parses a decimal number with optional sign/exponent; unlike
// string.f64() it rejects garbage instead of returning 0.
pub fn parse_number(s string) ?f64 {
	t := s.trim_space()
	if t.len == 0 {
		return none
	}
	mut i := 0
	if t[0] == `+` || t[0] == `-` {
		i++
	}
	mut digits := 0
	mut seen_dot := false
	for i < t.len {
		c := t[i]
		if c >= `0` && c <= `9` {
			digits++
		} else if c == `.` && !seen_dot {
			seen_dot = true
		} else {
			break
		}
		i++
	}
	if digits == 0 {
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
	return t.f64()
}

// normalize converts time.Time to xdate.DateTime so downstream code only
// deals with one calendar type.
fn (v CellValue) normalized() CellValue {
	if v is time.Time {
		return CellValue(xdate.from_time(v))
	}
	if v is int {
		return CellValue(i64(v))
	}
	return v
}
