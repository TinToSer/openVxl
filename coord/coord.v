// Package coord handles spreadsheet coordinates: column letters, A1 cell
// references (absolute and relative), rectangular ranges, multi-ranges,
// sheet-qualified references and the unit conversions used for column widths,
// row heights and drawing anchors.
//
// It merges the helpers of openpyxl (utils.cell, worksheet.cell_range,
// utils.units) and excelize (CellNameToCoordinates, SplitCellName, ...).
module coord

import strings

pub const max_cols = 16384
pub const max_rows = 1048576

// ---------------------------------------------------------------- columns

// column_name_to_number converts "A" -> 1, "AA" -> 27, "XFD" -> 16384.
pub fn column_name_to_number(name string) !int {
	if name.len == 0 || name.len > 3 {
		return error('coord: invalid column name "${name}"')
	}
	mut n := 0
	for c in name {
		mut ch := c
		if ch >= `a` && ch <= `z` {
			ch = ch - 32
		}
		if ch < `A` || ch > `Z` {
			return error('coord: invalid column name "${name}"')
		}
		n = n * 26 + int(ch - `A`) + 1
	}
	if n > max_cols {
		return error('coord: column "${name}" exceeds the maximum of XFD')
	}
	return n
}

// column_number_to_name converts 1 -> "A", 27 -> "AA".
pub fn column_number_to_name(num int) !string {
	if num < 1 || num > max_cols {
		return error('coord: column number ${num} is out of range 1..${max_cols}')
	}
	mut n := num
	mut buf := [u8(0), 0, 0]
	mut i := 3
	for n > 0 {
		i--
		n--
		buf[i] = u8(`A`) + u8(n % 26)
		n /= 26
	}
	return buf[i..].bytestr()
}

// col_name is column_number_to_name that never fails (returns "" when out of range).
pub fn col_name(num int) string {
	return column_number_to_name(num) or { '' }
}

// ---------------------------------------------------------------- cells

// CellRef is a parsed A1 reference with its absolute ($) markers.
pub struct CellRef {
pub mut:
	col     int
	row     int
	col_abs bool
	row_abs bool
}

// parse_cell_ref parses "A1", "$A$1", "a1" (case-insensitive).
pub fn parse_cell_ref(s string) !CellRef {
	mut i := 0
	mut r := CellRef{}
	if i < s.len && s[i] == `$` {
		r.col_abs = true
		i++
	}
	cs := i
	for i < s.len && ((s[i] >= `A` && s[i] <= `Z`) || (s[i] >= `a` && s[i] <= `z`)) {
		i++
	}
	if i == cs {
		return error('coord: invalid cell reference "${s}"')
	}
	r.col = column_name_to_number(s[cs..i]) or {
		return error('coord: invalid cell reference "${s}"')
	}
	if i < s.len && s[i] == `$` {
		r.row_abs = true
		i++
	}
	rs := i
	for i < s.len && s[i] >= `0` && s[i] <= `9` {
		i++
	}
	if i == rs || i != s.len {
		return error('coord: invalid cell reference "${s}"')
	}
	if i - rs > 8 {
		return error('coord: invalid cell reference "${s}"')
	}
	r.row = s[rs..i].int()
	if r.row < 1 || r.row > max_rows {
		return error('coord: row ${r.row} is out of range in "${s}"')
	}
	return r
}

// to_string renders the reference ("$A$1" style when absolute flags are set).
pub fn (r CellRef) str() string {
	return '${if r.col_abs {
		'$'
	} else {
		''
	}}${col_name(r.col)}${if r.row_abs {
		'$'
	} else {
		''
	}}${r.row}'
}

// cell_name_to_coordinates returns (column, row) for "B3" -> (2, 3).
pub fn cell_name_to_coordinates(cell string) !(int, int) {
	r := parse_cell_ref(cell)!
	return r.col, r.row
}

// coordinates_to_cell_name returns "B3" for (2, 3); `abs` yields "$B$3".
pub fn coordinates_to_cell_name(col int, row int, abs ...bool) !string {
	if col < 1 || col > max_cols || row < 1 || row > max_rows {
		return error('coord: coordinates (${col},${row}) are out of range')
	}
	a := abs.len > 0 && abs[0]
	n := column_number_to_name(col)!
	if a {
		return '$${n}$${row}'
	}
	return '${n}${row}'
}

// cell_name is coordinates_to_cell_name for trusted input ("" when invalid).
pub fn cell_name(col int, row int) string {
	return coordinates_to_cell_name(col, row) or { '' }
}

// split_cell_name splits "AB12" into ("AB", 12).
pub fn split_cell_name(cell string) !(string, int) {
	r := parse_cell_ref(cell)!
	return col_name(r.col), r.row
}

// ---------------------------------------------------------------- ranges

// Range is an inclusive rectangle of cells.
pub struct Range {
pub mut:
	min_col int
	min_row int
	max_col int
	max_row int
}

// parse_range parses "A1", "A1:C5", "$A$1:$C$5", whole columns "A:C" and
// whole rows "2:7".
pub fn parse_range(s string) !Range {
	t := s.trim_space()
	if t.len == 0 {
		return error('coord: empty range')
	}
	parts := t.split(':')
	if parts.len > 2 {
		return error('coord: invalid range "${s}"')
	}
	if parts.len == 1 {
		c := parse_cell_ref(parts[0])!
		return Range{c.col, c.row, c.col, c.row}
	}
	a, b := parts[0].replace('$', ''), parts[1].replace('$', '')
	// whole columns
	if a.len > 0 && b.len > 0 && is_alpha(a) && is_alpha(b) {
		c1 := column_name_to_number(a)!
		c2 := column_name_to_number(b)!
		return normalized(Range{c1, 1, c2, max_rows})
	}
	// whole rows
	if a.len > 0 && b.len > 0 && is_digits(a) && is_digits(b) {
		r1 := a.int()
		r2 := b.int()
		if r1 < 1 || r2 < 1 || r1 > max_rows || r2 > max_rows {
			return error('coord: row out of range in "${s}"')
		}
		return normalized(Range{1, r1, max_cols, r2})
	}
	c1 := parse_cell_ref(parts[0])!
	c2 := parse_cell_ref(parts[1])!
	return normalized(Range{c1.col, c1.row, c2.col, c2.row})
}

fn is_alpha(s string) bool {
	for c in s {
		if !((c >= `A` && c <= `Z`) || (c >= `a` && c <= `z`)) {
			return false
		}
	}
	return true
}

fn is_digits(s string) bool {
	for c in s {
		if c < `0` || c > `9` {
			return false
		}
	}
	return s.len > 0
}

fn normalized(r Range) Range {
	return Range{
		min_col: if r.min_col < r.max_col { r.min_col } else { r.max_col }
		max_col: if r.min_col < r.max_col { r.max_col } else { r.min_col }
		min_row: if r.min_row < r.max_row { r.min_row } else { r.max_row }
		max_row: if r.min_row < r.max_row { r.max_row } else { r.min_row }
	}
}

// range_from builds a Range from two corner cell names.
pub fn range_from(top_left string, bottom_right string) !Range {
	a := parse_cell_ref(top_left)!
	b := parse_cell_ref(bottom_right)!
	return normalized(Range{a.col, a.row, b.col, b.row})
}

// bounds returns (min_col, min_row, max_col, max_row).
pub fn (r Range) bounds() (int, int, int, int) {
	return r.min_col, r.min_row, r.max_col, r.max_row
}

pub fn (r Range) cols() int {
	return r.max_col - r.min_col + 1
}

pub fn (r Range) rows() int {
	return r.max_row - r.min_row + 1
}

// size is the cell count.
pub fn (r Range) size() i64 {
	return i64(r.cols()) * i64(r.rows())
}

pub fn (r Range) is_single() bool {
	return r.min_col == r.max_col && r.min_row == r.max_row
}

pub fn (r Range) is_whole_columns() bool {
	return r.min_row == 1 && r.max_row == max_rows
}

pub fn (r Range) is_whole_rows() bool {
	return r.min_col == 1 && r.max_col == max_cols
}

// str renders "A1:C5", "A1" for a single cell, "A:C"/"2:7" for whole spans.
pub fn (r Range) str() string {
	if r.is_whole_columns() && !r.is_whole_rows() {
		return '${col_name(r.min_col)}:${col_name(r.max_col)}'
	}
	if r.is_whole_rows() && !r.is_whole_columns() {
		return '${r.min_row}:${r.max_row}'
	}
	if r.is_single() {
		return cell_name(r.min_col, r.min_row)
	}
	return '${cell_name(r.min_col, r.min_row)}:${cell_name(r.max_col, r.max_row)}'
}

// abs_str renders the range with absolute markers ("$A$1:$C$5").
pub fn (r Range) abs_str() string {
	a := coordinates_to_cell_name(r.min_col, r.min_row, true) or { '' }
	if r.is_single() {
		return a
	}
	b := coordinates_to_cell_name(r.max_col, r.max_row, true) or { '' }
	return '${a}:${b}'
}

pub fn (r Range) contains(col int, row int) bool {
	return col >= r.min_col && col <= r.max_col && row >= r.min_row && row <= r.max_row
}

pub fn (r Range) contains_cell(cell string) bool {
	c := parse_cell_ref(cell) or { return false }
	return r.contains(c.col, c.row)
}

pub fn (r Range) is_subset_of(o Range) bool {
	return r.min_col >= o.min_col && r.max_col <= o.max_col && r.min_row >= o.min_row
		&& r.max_row <= o.max_row
}

pub fn (r Range) is_disjoint(o Range) bool {
	return r.max_col < o.min_col || o.max_col < r.min_col || r.max_row < o.min_row
		|| o.max_row < r.min_row
}

// intersection returns the overlap of two ranges, or none when disjoint.
pub fn (r Range) intersection(o Range) ?Range {
	if r.is_disjoint(o) {
		return none
	}
	return Range{
		min_col: if r.min_col > o.min_col { r.min_col } else { o.min_col }
		min_row: if r.min_row > o.min_row { r.min_row } else { o.min_row }
		max_col: if r.max_col < o.max_col { r.max_col } else { o.max_col }
		max_row: if r.max_row < o.max_row { r.max_row } else { o.max_row }
	}
}

// union returns the bounding box of both ranges.
pub fn (r Range) union(o Range) Range {
	return Range{
		min_col: if r.min_col < o.min_col { r.min_col } else { o.min_col }
		min_row: if r.min_row < o.min_row { r.min_row } else { o.min_row }
		max_col: if r.max_col > o.max_col { r.max_col } else { o.max_col }
		max_row: if r.max_row > o.max_row { r.max_row } else { o.max_row }
	}
}

// shift moves the whole range; the result is clamped/validated.
pub fn (r Range) shift(dcol int, drow int) !Range {
	n := Range{r.min_col + dcol, r.min_row + drow, r.max_col + dcol, r.max_row + drow}
	if n.min_col < 1 || n.min_row < 1 || n.max_col > max_cols || n.max_row > max_rows {
		return error('coord: shifting "${r.str()}" by (${dcol},${drow}) leaves the sheet')
	}
	return n
}

// expand grows the range outwards by the given number of cells.
pub fn (r Range) expand(right int, down int, left int, up int) Range {
	return Range{
		min_col: if r.min_col - left < 1 { 1 } else { r.min_col - left }
		min_row: if r.min_row - up < 1 { 1 } else { r.min_row - up }
		max_col: if r.max_col + right > max_cols { max_cols } else { r.max_col + right }
		max_row: if r.max_row + down > max_rows { max_rows } else { r.max_row + down }
	}
}

// shrink contracts the range inwards (never below one cell).
pub fn (r Range) shrink(right int, bottom int, left int, top int) Range {
	mut n := Range{r.min_col + left, r.min_row + top, r.max_col - right, r.max_row - bottom}
	if n.min_col > n.max_col {
		n.min_col = r.min_col
		n.max_col = r.min_col
	}
	if n.min_row > n.max_row {
		n.min_row = r.min_row
		n.max_row = r.min_row
	}
	return n
}

// cells returns every (col,row) pair of the range in row-major order.
// Guarded against absurd sizes: whole-column ranges are rejected.
pub fn (r Range) cells() ![][2]int {
	if r.size() > 5_000_000 {
		return error('coord: range ${r.str()} is too large to enumerate')
	}
	mut out := [][2]int{cap: int(r.size())}
	for row in r.min_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			out << [col, row]!
		}
	}
	return out
}

// ---------------------------------------------------------------- multi ranges

// MultiRange is a space separated list of ranges, as stored in `sqref`.
pub struct MultiRange {
pub mut:
	ranges []Range
}

pub fn parse_multi_range(s string) !MultiRange {
	mut m := MultiRange{}
	for part in s.split(' ') {
		if part.len == 0 {
			continue
		}
		m.ranges << parse_range(part)!
	}
	return m
}

pub fn (m MultiRange) str() string {
	mut parts := []string{cap: m.ranges.len}
	for r in m.ranges {
		parts << r.str()
	}
	return parts.join(' ')
}

pub fn (m MultiRange) contains(col int, row int) bool {
	for r in m.ranges {
		if r.contains(col, row) {
			return true
		}
	}
	return false
}

pub fn (mut m MultiRange) add(r Range) {
	m.ranges << r
}

// ---------------------------------------------------------------- sheet refs

// quote_sheet_name wraps a sheet name in single quotes when required
// (spaces, punctuation, leading digit, or looks like a cell reference).
pub fn quote_sheet_name(name string) string {
	mut need := name.len == 0
	for i, c in name {
		ok := (c >= `A` && c <= `Z`) || (c >= `a` && c <= `z`) || c == `_`
			|| c >= 0x80 || (c >= `0` && c <= `9` && i > 0) || (c == `.` && i > 0)
		if !ok {
			need = true
			break
		}
	}
	if !need {
		// a name such as "A1" or "R1C1" must be quoted too
		if parse_cell_ref(name) or { CellRef{} }.col > 0 {
			need = true
		}
		up := name.to_upper()
		if up == 'TRUE' || up == 'FALSE' || (up.len > 1 && up[0] == `R` && is_digits(up[1..])) {
			need = true
		}
	}
	if !need {
		return name
	}
	return "'" + name.replace("'", "''") + "'"
}

// unquote_sheet_name removes surrounding quotes and un-doubles apostrophes.
pub fn unquote_sheet_name(s string) string {
	if s.len >= 2 && s[0] == `'` && s[s.len - 1] == `'` {
		return s[1..s.len - 1].replace("''", "'")
	}
	return s
}

// split_sheet_ref splits "Sheet1!A1:B2" or "'My Sheet'!A1" into the sheet
// name and the remaining reference.  has_sheet is false for plain references.
pub fn split_sheet_ref(ref string) (string, string, bool) {
	mut in_quote := false
	mut i := 0
	for i < ref.len {
		c := ref[i]
		if c == `'` {
			if in_quote && i + 1 < ref.len && ref[i + 1] == `'` {
				i += 2
				continue
			}
			in_quote = !in_quote
		} else if c == `!` && !in_quote {
			return unquote_sheet_name(ref[..i]), ref[i + 1..], true
		}
		i++
	}
	return '', ref, false
}

// join_sheet_ref is the inverse of split_sheet_ref.
pub fn join_sheet_ref(sheet string, ref string) string {
	return '${quote_sheet_name(sheet)}!${ref}'
}

// ---------------------------------------------------------------- units

pub const emu_per_pixel = 9525
pub const emu_per_inch = 914400
pub const emu_per_cm = 360000
pub const emu_per_mm = 36000
pub const emu_per_point = 12700

pub fn pixels_to_emu(px int) i64 {
	return i64(px) * emu_per_pixel
}

pub fn emu_to_pixels(emu i64) int {
	return int(emu / emu_per_pixel)
}

pub fn cm_to_emu(cm f64) i64 {
	return i64(cm * emu_per_cm)
}

pub fn inch_to_emu(inch f64) i64 {
	return i64(inch * emu_per_inch)
}

pub fn points_to_emu(pt f64) i64 {
	return i64(pt * emu_per_point)
}

pub fn pixels_to_points(px f64) f64 {
	return px * 72.0 / 96.0
}

pub fn points_to_pixels(pt f64) f64 {
	return pt * 96.0 / 72.0
}

// col_width_to_pixels converts an Excel column width (in characters of the
// default font, max digit width 7px) to pixels.
pub fn col_width_to_pixels(width f64) int {
	if width <= 0 {
		return 0
	}
	if width < 1 {
		return ceil_int(width * 12.0 + 0.5)
	}
	return ceil_int(width * 7.0 + 0.5 + 5.0)
}

// pixels_to_col_width is the inverse of col_width_to_pixels.
pub fn pixels_to_col_width(px int) f64 {
	if px <= 0 {
		return 0
	}
	if px < 12 {
		return f64(px) / 12.0
	}
	return f64(px - 5) / 7.0
}

// row_height_to_pixels converts points to pixels.
pub fn row_height_to_pixels(pt f64) int {
	if pt <= 0 {
		return 0
	}
	return ceil_int(4.0 / 3.0 * pt)
}

fn ceil_int(f f64) int {
	i := int(f)
	return if f > f64(i) { i + 1 } else { i }
}

// debug helper used by tests
pub fn describe(r Range) string {
	mut sb := strings.new_builder(32)
	sb.write_string('${r.str()} (${r.cols()}x${r.rows()})')
	return sb.str()
}
