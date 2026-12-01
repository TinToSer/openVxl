module formula

import openvxl.coord

// Axis selects the dimension a structural edit works on.
pub enum Axis {
	row
	col
}

// adjust_span moves the [lo, hi] interval of a reference when `delta` rows (or
// columns) are inserted at `index` (delta > 0) or when -delta rows starting at
// `index` are deleted (delta < 0).  none means the whole interval was deleted.
pub fn adjust_span(lo int, hi int, index int, delta int) ?(int, int) {
	if delta == 0 {
		return lo, hi
	}
	if delta > 0 {
		nlo := if lo >= index { lo + delta } else { lo }
		nhi := if hi >= index { hi + delta } else { hi }
		return nlo, nhi
	}
	n := -delta
	last := index + n - 1
	nlo := if lo < index {
		lo
	} else if lo <= last {
		index
	} else {
		lo - n
	}
	nhi := if hi < index {
		hi
	} else if hi <= last {
		index - 1
	} else {
		hi - n
	}
	if nlo > nhi {
		return none
	}
	return nlo, nhi
}

struct Endpoint {
	col_s string
	row_s string
}

fn endpoint_of(s string) ?Endpoint {
	if s.len == 0 {
		return none
	}
	if is_row_ref(s) {
		return Endpoint{'', s}
	}
	if is_col_ref(s) {
		return Endpoint{s, ''}
	}
	parts := split_cell_ref(s) or { return none }
	return Endpoint{parts[0], parts[1]}
}

fn col_num(col_s string) int {
	return coord.column_name_to_number(col_s.trim_left('$')) or { 0 }
}

fn with_marker(old string, n int, is_col bool) string {
	abs := old.starts_with('$')
	body := if is_col { coord.col_name(n) } else { n.str() }
	return if abs { '$' + body } else { body }
}

// adjust_operand rewrites one reference token ("Sheet1!A1:B5", "$C$3", "2:4").
// ok is false when the reference was deleted (the caller substitutes #REF!).
fn adjust_operand(tok string, owner string, target string, axis Axis, index int, delta int) (string, bool) {
	mut prefix := ''
	mut rest := tok
	mut sheet := owner
	mut has_prefix := false
	mut in_q := false
	mut bang := -1
	for i, c in tok {
		if c == `'` {
			in_q = !in_q
		} else if c == `!` && !in_q {
			bang = i
		}
	}
	if bang >= 0 {
		prefix = tok[..bang + 1]
		rest = tok[bang + 1..]
		sheet = coord.unquote_sheet_name(tok[..bang])
		has_prefix = true
	}
	_ = has_prefix
	if sheet.to_lower() != target.to_lower() {
		return tok, true
	}
	parts := rest.split(':')
	if parts.len == 1 {
		e := endpoint_of(rest) or { return tok, true }
		if e.col_s == '' || e.row_s == '' {
			return tok, true
		}
		if axis == .row {
			n := e.row_s.trim_left('$').int()
			lo, _ := adjust_span(n, n, index, delta) or { return prefix + '#REF!', false }
			return prefix + e.col_s + with_marker(e.row_s, lo, false), true
		}
		n := col_num(e.col_s)
		lo, _ := adjust_span(n, n, index, delta) or { return prefix + '#REF!', false }
		return prefix + with_marker(e.col_s, lo, true) + e.row_s, true
	}
	if parts.len != 2 {
		return tok, true
	}
	a := endpoint_of(parts[0]) or { return tok, true }
	b := endpoint_of(parts[1]) or { return tok, true }
	if axis == .row {
		// whole-column references ("A:A") are untouched by row edits
		if a.row_s == '' && b.row_s == '' {
			return tok, true
		}
		if a.row_s == '' || b.row_s == '' {
			return tok, true
		}
		r1 := a.row_s.trim_left('$').int()
		r2 := b.row_s.trim_left('$').int()
		lo, hi := adjust_span(r1, r2, index, delta) or { return prefix + '#REF!', false }
		return prefix + a.col_s + with_marker(a.row_s, lo, false) + ':' + b.col_s +
			with_marker(b.row_s, hi, false), true
	}
	if a.col_s == '' || b.col_s == '' {
		return tok, true
	}
	c1 := col_num(a.col_s)
	c2 := col_num(b.col_s)
	lo, hi := adjust_span(c1, c2, index, delta) or { return prefix + '#REF!', false }
	return prefix + with_marker(a.col_s, lo, true) + a.row_s + ':' +
		with_marker(b.col_s, hi, true) + b.row_s, true
}

// adjust rewrites every reference in a formula that points into `target`
// after rows/columns were inserted (delta > 0) or deleted (delta < 0) at
// `index`.  `owner` is the sheet the formula lives on (unqualified references
// belong to it).  The formula may be given with or without the leading '='.
pub fn adjust(src string, owner string, target string, axis Axis, index int, delta int) !string {
	if src.len == 0 || delta == 0 {
		return src
	}
	with_eq := src[0] == `=`
	tokens := tokenize(if with_eq { src } else { '=' + src })!
	mut out := []u8{cap: src.len + 8}
	if with_eq {
		out << `=`
	}
	for t in tokens {
		if t.typ == .operand && t.sub == .range {
			s, _ := adjust_operand(t.value, owner, target, axis, index, delta)
			out << s.bytes()
		} else {
			out << t.value.bytes()
		}
	}
	return out.bytestr()
}

// adjust_range moves a plain rectangle (merged cells, tables, ...) the same way
// formulas move: none when it was deleted completely.
pub fn adjust_range(r coord.Range, axis Axis, index int, delta int) ?coord.Range {
	if axis == .row {
		lo, hi := adjust_span(r.min_row, r.max_row, index, delta)?
		return coord.Range{r.min_col, lo, r.max_col, hi}
	}
	lo, hi := adjust_span(r.min_col, r.max_col, index, delta)?
	return coord.Range{lo, r.min_row, hi, r.max_row}
}

fn split_sheet_prefix(tok string) (string, string, bool) {
	mut in_q := false
	mut bang := -1
	for i, c in tok {
		if c == `'` {
			in_q = !in_q
		} else if c == `!` && !in_q {
			bang = i
		}
	}
	if bang < 0 {
		return '', tok, false
	}
	return tok[..bang], tok[bang + 1..], true
}

// rename_sheet rewrites references to `old_name` (case-insensitive, quoted or
// unquoted, including 3-D sheet ranges like Sheet1:Sheet3!A1) to `new_name`.
pub fn rename_sheet(src string, old_name string, new_name string) string {
	if src.len == 0 || old_name.len == 0 {
		return src
	}
	with_eq := src[0] == `=`
	tokens := tokenize(if with_eq { src } else { '=' + src }) or { return src }
	old_lo := old_name.to_lower()
	new_q := coord.quote_sheet_name(new_name)
	mut out := []u8{cap: src.len + 16}
	if with_eq {
		out << `=`
	}
	for t in tokens {
		if t.typ == .operand && t.sub == .range {
			prefix, rest, has_bang := split_sheet_prefix(t.value)
			if has_bang {
				unq := coord.unquote_sheet_name(prefix)
				if unq.contains(':') {
					parts := unq.split(':')
					if parts.len == 2 {
						mut a := parts[0]
						mut b := parts[1]
						mut changed := false
						if a.to_lower() == old_lo {
							a = new_name
							changed = true
						}
						if b.to_lower() == old_lo {
							b = new_name
							changed = true
						}
						if changed {
							combined := '${a}:${b}'
							q := if coord.quote_sheet_name(a) != a || coord.quote_sheet_name(b) != b {
								"'${combined.replace("'", "''")}'"
							} else {
								combined
							}
							out << '${q}!${rest}'.bytes()
							continue
						}
					}
				} else if unq.to_lower() == old_lo {
					out << '${new_q}!${rest}'.bytes()
					continue
				}
			}
		}
		out << t.value.bytes()
	}
	return out.bytestr()
}

// invalidate_sheet replaces references to a deleted sheet with #REF!.
pub fn invalidate_sheet(src string, deleted_name string) string {
	if src.len == 0 || deleted_name.len == 0 {
		return src
	}
	with_eq := src[0] == `=`
	tokens := tokenize(if with_eq { src } else { '=' + src }) or { return src }
	del_lo := deleted_name.to_lower()
	mut out := []u8{cap: src.len + 8}
	if with_eq {
		out << `=`
	}
	for t in tokens {
		if t.typ == .operand && t.sub == .range {
			prefix, _, has_bang := split_sheet_prefix(t.value)
			if has_bang {
				unq := coord.unquote_sheet_name(prefix)
				if unq.to_lower() == del_lo {
					out << '#REF!'.bytes()
					continue
				}
			}
		}
		out << t.value.bytes()
	}
	return out.bytestr()
}
