module formula

import openvxl.coord

// translate_ref shifts one reference operand ("A1", "$B$2:C3", "Sheet1!A:B",
// "3:4" or a defined name) by a row/column delta.  Absolute parts stay put.
fn translate_ref(operand string, rdelta int, cdelta int) !string {
	// split the sheet prefix at the last '!'
	mut ws_part := ''
	mut rest := operand
	bang := operand.last_index('!') or { -1 }
	if bang >= 0 {
		ws_part = operand[..bang + 1]
		rest = operand[bang + 1..]
	}
	if rest.contains(':') {
		// whole rows / whole columns / general ranges
		parts := rest.split(':')
		mut out := []string{cap: parts.len}
		if parts.len == 2 && is_row_ref(parts[0]) && is_row_ref(parts[1]) {
			out << translate_row(parts[0], rdelta)!
			out << translate_row(parts[1], rdelta)!
			return ws_part + out.join(':')
		}
		if parts.len == 2 && is_col_ref(parts[0]) && is_col_ref(parts[1]) {
			out << translate_col(parts[0], cdelta)!
			out << translate_col(parts[1], cdelta)!
			return ws_part + out.join(':')
		}
		for p in parts {
			out << translate_ref(p, rdelta, cdelta)!
		}
		return ws_part + out.join(':')
	}
	// single cell?
	split := split_cell_ref(rest) or { return operand } // a name: leave untouched
	col_s := split[0]
	row_s := split[1]
	return ws_part + translate_col(col_s, cdelta)! + translate_row(row_s, rdelta)!
}

fn is_row_ref(s string) bool {
	mut t := s
	if t.starts_with('$') {
		t = t[1..]
	}
	if t.len == 0 || t.len > 7 || t[0] == `0` {
		return false
	}
	for c in t {
		if c < `0` || c > `9` {
			return false
		}
	}
	return true
}

fn is_col_ref(s string) bool {
	mut t := s
	if t.starts_with('$') {
		t = t[1..]
	}
	if t.len == 0 || t.len > 3 {
		return false
	}
	for c in t {
		if !((c >= `a` && c <= `z`) || (c >= `A` && c <= `Z`)) {
			return false
		}
	}
	return true
}

// split_cell_ref splits "$AB$12" into ["$AB", "$12"]; none when s is not a cell.
fn split_cell_ref(s string) ?[]string {
	mut i := 0
	if i < s.len && s[i] == `$` {
		i++
	}
	cs := i
	for i < s.len && ((s[i] >= `a` && s[i] <= `z`) || (s[i] >= `A` && s[i] <= `Z`)) {
		i++
	}
	if i == cs || i - cs > 3 {
		return none
	}
	rs := i
	if i < s.len && s[i] == `$` {
		i++
	}
	ds := i
	for i < s.len && s[i] >= `0` && s[i] <= `9` {
		i++
	}
	if i == ds || i != s.len || s[ds] == `0` || i - ds > 7 {
		return none
	}
	return [s[..rs], s[rs..]]
}

fn translate_row(row_str string, rdelta int) !string {
	if row_str.starts_with('$') {
		return row_str
	}
	n := row_str.int() + rdelta
	if n <= 0 || n > coord.max_rows {
		return error('formula: reference moves outside the sheet')
	}
	return n.str()
}

fn translate_col(col_str string, cdelta int) !string {
	if col_str.starts_with('$') {
		return col_str
	}
	n := coord.column_name_to_number(col_str) or {
		return error('formula: reference moves outside the sheet')
	}
	m := n + cdelta
	if m < 1 || m > coord.max_cols {
		return error('formula: reference moves outside the sheet')
	}
	return coord.column_number_to_name(m)!
}

// translate shifts every relative reference of a formula by the given
// offsets, exactly as Excel does when a formula is copied to another cell.
// The formula may be given with or without the leading '='.
pub fn translate(src string, rdelta int, cdelta int) !string {
	if src.len == 0 {
		return ''
	}
	with_eq := src[0] == `=`
	tokens := tokenize(if with_eq { src } else { '=' + src })!
	mut out := []u8{cap: src.len + 8}
	if with_eq {
		out << `=`
	}
	for t in tokens {
		if t.typ == .operand && t.sub == .range {
			out << translate_ref(t.value, rdelta, cdelta)!.bytes()
		} else {
			out << t.value.bytes()
		}
	}
	return out.bytestr()
}

// translate_between translates a formula written in the cell `origin` so it
// can live in the cell `dest` (both plain A1 references).
pub fn translate_between(src string, origin string, dest string) !string {
	o := coord.parse_cell_ref(origin)!
	d := coord.parse_cell_ref(dest)!
	return translate(src, d.row - o.row, d.col - o.col)
}
