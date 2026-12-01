module openvxl

import time
import openvxl.coord
import openvxl.xdate
import openvxl.numfmt

pub enum FormulaKind {
	normal
	array
	data_table
}

// Cell is one populated cell.  `value` holds the literal value, or the cached
// result when `formula` is set.
pub struct Cell {
pub mut:
	col     int
	value   CellValue = Empty{}
	style   int    // index into the workbook cell xf table
	formula string // without the leading '='
	fkind   FormulaKind
	fref    string   // range of an array formula
	fattrs  []string // extra <f> attributes as name/value pairs (data tables etc.)
}

// has_formula reports whether the cell carries a formula.
pub fn (c Cell) has_formula() bool {
	return c.formula != ''
}

@[heap]
pub struct Worksheet {
pub mut:
	name              string
	state             SheetState
	wb                &Workbook = unsafe { nil } @[str: skip]
	rows              map[int]&Row
	cols              []ColDim
	merges            []coord.Range
	hyperlinks        []Hyperlink
	comments          []Comment
	validations       []DataValidation
	cond_formats      []ConditionalFormat
	tables            []Table
	auto_filter       AutoFilter
	view              SheetView
	props             SheetProps
	format            SheetFormat
	margins           PageMargins
	page_setup        PageSetup
	print_options     PrintOptions
	header_footer     HeaderFooter
	row_breaks        []PageBreak
	col_breaks        []PageBreak
	protection        SheetProtection
	sparklines        []SparklineGroup
	pictures          []Picture
	charts            []Chart
	shapes            []Shape
	pivot_tables      []PivotTable
	ignored_errors    []IgnoredError
	protected_ranges  []ProtectedRange
	background_data   []u8
	background_ext    string
	// Chart sheet model (when this sheet was created via create_chart_sheet)
	is_chart_sheet    bool
	chart_sheet_chart Chart
	// Loaded drawings exposed for inspection (originals remain preserved verbatim)
	loaded_pictures   []Picture
	loaded_charts     []Chart
	print_area        string
	print_titles_rows string
	print_titles_cols string
	// preserved content that openvxl does not model
	raw                map[string]string
	raw_exts           []string // <ext> blocks of <extLst> that are preserved verbatim
	opaque             bool     // chartsheet / dialogsheet kept verbatim
	opaque_part        string   // original part name of an opaque sheet
	opaque_data        []u8
	opaque_ct          string
	opaque_rel         string
	preserved_rels     []RawRel
	preserved_drawing  string // part name of an existing drawing kept verbatim
	has_dimension_hint bool
	stream             &StreamState = unsafe { nil } @[str: skip] // set while the sheet is written with a StreamWriter
}

// ---------------------------------------------------------------- rows

fn (r &Row) lower_bound(col int) int {
	mut lo := 0
	mut hi := r.cells.len
	for lo < hi {
		mid := (lo + hi) / 2
		if r.cells[mid].col < col {
			lo = mid + 1
		} else {
			hi = mid
		}
	}
	return lo
}

fn (r &Row) find(col int) int {
	p := r.lower_bound(col)
	if p < r.cells.len && r.cells[p].col == col {
		return p
	}
	return -1
}

fn (mut ws Worksheet) row_mut(row int) &Row {
	if r := ws.rows[row] {
		return r
	}
	r := &Row{}
	ws.rows[row] = r
	return r
}

// touch returns a pointer to the cell, creating it if needed.  The pointer is
// only valid until the next structural change of the sheet.
fn (mut ws Worksheet) touch(row int, col int) &Cell {
	mut r := ws.row_mut(row)
	if r.cells.len == 0 || r.cells[r.cells.len - 1].col < col {
		r.cells << Cell{
			col: col
		}
		return unsafe { &r.cells[r.cells.len - 1] }
	}
	p := r.lower_bound(col)
	if p < r.cells.len && r.cells[p].col == col {
		return unsafe { &r.cells[p] }
	}
	r.cells.insert(p, Cell{
		col: col
	})
	return unsafe { &r.cells[p] }
}

fn check_rc(row int, col int) ! {
	if row < 1 || row > coord.max_rows || col < 1 || col > coord.max_cols {
		return error('openvxl: cell (row ${row}, column ${col}) is outside the sheet limits')
	}
}

fn parse_ref(ref string) !(int, int) {
	c := coord.parse_cell_ref(ref)!
	return c.row, c.col
}

// sorted_rows returns the row numbers that exist, ascending.
pub fn (ws &Worksheet) sorted_rows() []int {
	mut keys := ws.rows.keys()
	keys.sort()
	return keys
}

// ---------------------------------------------------------------- cells (row, col)

fn truncate_text(s string) string {
	if s.len <= max_cell_chars {
		return s
	}
	// never cut in the middle of a UTF-8 sequence
	mut n := max_cell_chars
	for n > 0 && (s[n] & 0xc0) == 0x80 {
		n--
	}
	return s[..n]
}

// set stores a value at (row, col), 1-based.  Strings that start with "="
// are stored as formulas (like openpyxl); use set_text to store such text
// literally.  Dates get a date number format when the cell has none.
pub fn (mut ws Worksheet) set(row int, col int, v CellValue) ! {
	check_rc(row, col)!
	mut value := v.normalized()
	if value is string {
		if value.len > 1 && value[0] == `=` {
			ws.set_formula_rc(row, col, value[1..])!
			return
		}
		value = truncate_text(value)
	}
	mut style_for_date := -1
	if value is xdate.DateTime {
		cur := ws.cell_style_rc(row, col)
		if !ws.wb.styles.is_date_xf(cur) {
			code := if value.hour == 0 && value.minute == 0 && value.second == 0 && value.nano == 0 {
				'yyyy-mm-dd'
			} else if value.year <= 1900 {
				'h:mm:ss'
			} else {
				'yyyy-mm-dd h:mm:ss'
			}
			mut st := ws.wb.styles.style_of(cur)
			st.num_fmt = code
			style_for_date = ws.wb.styles.register(st)
		}
	}
	mut c := ws.touch(row, col)
	c.value = value
	c.formula = ''
	c.fkind = .normal
	c.fref = ''
	c.fattrs = []
	if style_for_date >= 0 {
		c.style = style_for_date
	}
}

// set_text stores a string verbatim, even when it starts with "=".
pub fn (mut ws Worksheet) set_text(row int, col int, s string) ! {
	check_rc(row, col)!
	mut c := ws.touch(row, col)
	c.value = CellValue(truncate_text(s))
	c.formula = ''
	c.fkind = .normal
}

// get returns the stored value (the cached result for formula cells).
pub fn (ws &Worksheet) get(row int, col int) CellValue {
	r := ws.rows[row] or { return Empty{} }
	p := r.find(col)
	if p < 0 {
		return Empty{}
	}
	return r.cells[p].value
}

// cell returns a copy of the cell at (row, col), or none when it is blank.
pub fn (ws &Worksheet) cell(row int, col int) ?Cell {
	r := ws.rows[row] or { return none }
	p := r.find(col)
	if p < 0 {
		return none
	}
	return r.cells[p]
}

pub fn (ws &Worksheet) cell_style_rc(row int, col int) int {
	r := ws.rows[row] or { return 0 }
	p := r.find(col)
	if p < 0 {
		return 0
	}
	return r.cells[p].style
}

// set_formula_rc stores a formula (without the leading '=').
pub fn (mut ws Worksheet) set_formula_rc(row int, col int, formula string) ! {
	check_rc(row, col)!
	mut c := ws.touch(row, col)
	c.formula = if formula.starts_with('=') { formula[1..] } else { formula }
	c.fkind = .normal
	c.fref = ''
	c.value = Empty{}
}

// set_cell_style_rc assigns a style id (see Workbook.new_style).
pub fn (mut ws Worksheet) set_cell_style_rc(row int, col int, style_id int) ! {
	check_rc(row, col)!
	if style_id < 0 || style_id >= ws.wb.styles.cell_xfs.len {
		return error('openvxl: style id ${style_id} does not exist')
	}
	mut c := ws.touch(row, col)
	c.style = style_id
}

// clear_cell removes the cell completely (value, formula and style).
pub fn (mut ws Worksheet) clear_cell(row int, col int) {
	mut r := ws.rows[row] or { return }
	p := r.find(col)
	if p >= 0 {
		r.cells.delete(p)
	}
}

// ---------------------------------------------------------------- cells (A1)

// set_value stores a value at an A1 reference, e.g. ws.set_value('B2', 3.5).
pub fn (mut ws Worksheet) set_value(ref string, v CellValue) ! {
	row, col := parse_ref(ref)!
	ws.set(row, col, v)!
}

// get_value returns the stored value of an A1 reference.
pub fn (ws &Worksheet) get_value(ref string) !CellValue {
	row, col := parse_ref(ref)!
	return ws.get(row, col)
}

// set_formula stores a formula such as "SUM(A1:A10)" (a leading '=' is optional).
pub fn (mut ws Worksheet) set_formula(ref string, formula string) ! {
	row, col := parse_ref(ref)!
	ws.set_formula_rc(row, col, formula)!
}

// get_formula returns the formula of a cell ('' if none), without '='.
pub fn (ws &Worksheet) get_formula(ref string) !string {
	row, col := parse_ref(ref)!
	c := ws.cell(row, col) or { return '' }
	return c.formula
}

// set_array_formula stores an array (CSE) formula over a range.
pub fn (mut ws Worksheet) set_array_formula(range_ref string, formula string) ! {
	r := coord.parse_range(range_ref)!
	check_rc(r.min_row, r.min_col)!
	mut c := ws.touch(r.min_row, r.min_col)
	c.formula = if formula.starts_with('=') { formula[1..] } else { formula }
	c.fkind = .array
	c.fref = r.str()
}

// set_style_id assigns a style id to a cell.
pub fn (mut ws Worksheet) set_style_id(ref string, style_id int) ! {
	row, col := parse_ref(ref)!
	ws.set_cell_style_rc(row, col, style_id)!
}

// style_id returns the style id of a cell (0 = default).
pub fn (ws &Worksheet) style_id(ref string) !int {
	row, col := parse_ref(ref)!
	return ws.cell_style_rc(row, col)
}

// set_style registers a Style and applies it to a cell or a range ("A1:C3").
pub fn (mut ws Worksheet) set_style(ref string, st Style) ! {
	id := ws.wb.styles.register(st)
	ws.apply_style_id(ref, id)!
}

// apply_style_id applies a style id to a cell or range.
pub fn (mut ws Worksheet) apply_style_id(ref string, id int) ! {
	r := coord.parse_range(ref)!
	if r.size() > 2_000_000 {
		return error('openvxl: range ${ref} is too large to style cell by cell; use set_col_style / set_row_style')
	}
	for row in r.min_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			mut c := ws.touch(row, col)
			c.style = id
		}
	}
}

// style returns the decoded Style of a cell.
pub fn (ws &Worksheet) style(ref string) !Style {
	row, col := parse_ref(ref)!
	return ws.wb.styles.style_of(ws.cell_style_rc(row, col))
}

// update_style modifies the style of a cell/range in place:
//   ws.update_style('A1:C1', fn (mut s Style) { s.font.bold = true })!
pub fn (mut ws Worksheet) update_style(ref string, f fn (mut Style)) ! {
	r := coord.parse_range(ref)!
	if r.size() > 2_000_000 {
		return error('openvxl: range ${ref} is too large')
	}
	mut cache := map[int]int{}
	for row in r.min_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			cur := ws.cell_style_rc(row, col)
			nid := if cur in cache {
				cache[cur]
			} else {
				mut st := ws.wb.styles.style_of(cur)
				f(mut st)
				id := ws.wb.styles.register(st)
				cache[cur] = id
				id
			}
			mut c := ws.touch(row, col)
			c.style = nid
		}
	}
}

// ---------------------------------------------------------------- display

fn (ws &Worksheet) epoch() xdate.Epoch {
	return if ws.wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
}

// display_text returns the text Excel would show for the cell: the value
// rendered through its number format.
pub fn (ws &Worksheet) display_text(row int, col int) string {
	mut f := numfmt.new_formatter(ws.epoch())
	return ws.display_with(row, col, mut f)
}

fn (ws &Worksheet) display_with(row int, col int, mut f numfmt.Formatter) string {
	c := ws.cell(row, col) or { return '' }
	code := ws.wb.styles.number_format(c.style)
	return match c.value {
		Empty {
			''
		}
		string {
			f.format_text(c.value, code)
		}
		int {
			f.format_f64(f64(c.value), code)
		}
		i64 {
			f.format_f64(f64(c.value), code)
		}
		f64 {
			f.format_f64(c.value, code)
		}
		bool {
			if c.value {
				'TRUE'
			} else {
				'FALSE'
			}
		}
		CellError {
			c.value.str()
		}
		xdate.DateTime {
			f.format_f64(xdate.to_serial(c.value, ws.epoch()), if xdate.is_date_format(code) {
				code
			} else {
				'yyyy-mm-dd h:mm:ss'
			})
		}
		time.Time {
			c.value.format_ss()
		}
		RichText {
			c.value.plain()
		}
	}
}

// display_ref is display_text for an A1 reference.
pub fn (ws &Worksheet) display_ref(ref string) !string {
	row, col := parse_ref(ref)!
	return ws.display_text(row, col)
}

// ---------------------------------------------------------------- dimensions

// max_row returns the highest used row number (0 for an empty sheet).
pub fn (ws &Worksheet) max_row() int {
	mut m := 0
	for k, r in ws.rows {
		if r.cells.len > 0 || r.height != 0 || r.hidden {
			if k > m {
				m = k
			}
		}
	}
	return m
}

// max_col returns the highest used column number (0 for an empty sheet).
pub fn (ws &Worksheet) max_col() int {
	mut m := 0
	for _, r in ws.rows {
		if r.cells.len > 0 && r.cells[r.cells.len - 1].col > m {
			m = r.cells[r.cells.len - 1].col
		}
	}
	return m
}

// min_row / min_col are the lowest used row/column (0 for an empty sheet).
pub fn (ws &Worksheet) min_row() int {
	mut m := 0
	for k, r in ws.rows {
		if r.cells.len > 0 && (m == 0 || k < m) {
			m = k
		}
	}
	return m
}

pub fn (ws &Worksheet) min_col() int {
	mut m := 0
	for _, r in ws.rows {
		if r.cells.len > 0 && (m == 0 || r.cells[0].col < m) {
			m = r.cells[0].col
		}
	}
	return m
}

// dimension returns the used range ("A1:C10", or "A1" for an empty sheet).
pub fn (ws &Worksheet) dimension() string {
	if ws.max_row() == 0 {
		return 'A1'
	}
	r := coord.Range{
		min_col: ws.min_col()
		min_row: ws.min_row()
		max_col: ws.max_col()
		max_row: ws.max_row()
	}
	return r.str()
}

// ---------------------------------------------------------------- bulk helpers

// append writes a row of values below the last used row, like openpyxl's
// ws.append([...]).  It returns the row number written.
pub fn (mut ws Worksheet) append(values []CellValue) !int {
	row := ws.max_row() + 1
	ws.set_row(row, values)!
	return row
}

// add_row appends a row built from mixed-type arguments:
//   ws.add_row('Apple', 3, 1.25, true)!
pub fn (mut ws Worksheet) add_row(values ...CellValue) !int {
	return ws.append(values)
}

// set_row writes values starting at column A of the given row.
pub fn (mut ws Worksheet) set_row(row int, values []CellValue) ! {
	for i, v in values {
		if v is Empty {
			continue
		}
		ws.set(row, i + 1, v)!
	}
}

// set_row_at writes values starting at an A1 reference, going right.
pub fn (mut ws Worksheet) set_row_at(ref string, values []CellValue) ! {
	row, col := parse_ref(ref)!
	for i, v in values {
		if v is Empty {
			continue
		}
		ws.set(row, col + i, v)!
	}
}

// set_col_at writes values starting at an A1 reference, going down.
pub fn (mut ws Worksheet) set_col_at(ref string, values []CellValue) ! {
	row, col := parse_ref(ref)!
	for i, v in values {
		if v is Empty {
			continue
		}
		ws.set(row + i, col, v)!
	}
}

// set_block writes a 2-D block of values with its top-left cell at ref.
pub fn (mut ws Worksheet) set_block(ref string, data [][]CellValue) ! {
	row, col := parse_ref(ref)!
	for ri, line in data {
		for ci, v in line {
			if v is Empty {
				continue
			}
			ws.set(row + ri, col + ci, v)!
		}
	}
}

// iter_rows returns the values of a rectangular region (openpyxl iter_rows).
// A zero bound means "up to the used range".
pub fn (ws &Worksheet) iter_rows(min_row int, max_row int, min_col int, max_col int) [][]CellValue {
	r0 := if min_row > 0 { min_row } else { 1 }
	r1 := if max_row > 0 { max_row } else { ws.max_row() }
	c0 := if min_col > 0 { min_col } else { 1 }
	c1 := if max_col > 0 { max_col } else { ws.max_col() }
	n_rows := if r1 >= r0 { r1 - r0 + 1 } else { 0 }
	width := if c1 >= c0 { c1 - c0 + 1 } else { 0 }
	mut out := [][]CellValue{cap: n_rows}
	for row in r0 .. r1 + 1 {
		mut line := []CellValue{len: width, init: CellValue(Empty{})}
		if r := ws.rows[row] {
			start := r.lower_bound(c0)
			for i in start .. r.cells.len {
				cc := r.cells[i]
				if cc.col > c1 {
					break
				}
				line[cc.col - c0] = cc.value
			}
		}
		out << line
	}
	return out
}

// rows_text returns every used row as display strings (excelize GetRows).
pub fn (ws &Worksheet) rows_text() [][]string {
	mut f := numfmt.new_formatter(ws.epoch())
	max_r := ws.max_row()
	max_c := ws.max_col()
	mut out := [][]string{cap: max_r}
	for row in 1 .. max_r + 1 {
		mut line := []string{}
		if r := ws.rows[row] {
			if r.cells.len > 0 {
				last := r.cells[r.cells.len - 1].col
				line = []string{len: if last <= max_c { last } else { max_c }}
				for cc in r.cells {
					line[cc.col - 1] = ws.display_with(row, cc.col, mut f)
				}
			}
		}
		out << line
	}
	return out
}

// col_values returns the display text of a column (excelize GetCols for one column).
pub fn (ws &Worksheet) col_values(col int) []string {
	mut f := numfmt.new_formatter(ws.epoch())
	mut out := []string{}
	for row in 1 .. ws.max_row() + 1 {
		out << ws.display_with(row, col, mut f)
	}
	for out.len > 0 && out.last() == '' {
		out.delete_last()
	}
	return out
}

// ---------------------------------------------------------------- merge

// merge_cells merges a range such as "A1:C3".  Overlapping merges are rejected.
pub fn (mut ws Worksheet) merge_cells(range_ref string) ! {
	r := coord.parse_range(range_ref)!
	if r.is_single() {
		return error('openvxl: cannot merge a single cell (${range_ref})')
	}
	for m in ws.merges {
		if !m.is_disjoint(r) {
			return error('openvxl: ${range_ref} overlaps the merged range ${m.str()}')
		}
	}
	ws.merges << r
}

// unmerge_cells removes the merge that exactly matches the range.
pub fn (mut ws Worksheet) unmerge_cells(range_ref string) ! {
	r := coord.parse_range(range_ref)!
	for i, m in ws.merges {
		if m.min_col == r.min_col && m.min_row == r.min_row && m.max_col == r.max_col
			&& m.max_row == r.max_row {
			ws.merges.delete(i)
			return
		}
	}
	return error('openvxl: ${range_ref} is not a merged range')
}

// merged_ranges lists the merged ranges as A1 strings.
pub fn (ws &Worksheet) merged_ranges() []string {
	mut out := []string{cap: ws.merges.len}
	for m in ws.merges {
		out << m.str()
	}
	return out
}

// merge_of returns the merged range containing a cell, if any.
pub fn (ws &Worksheet) merge_of(row int, col int) ?coord.Range {
	for m in ws.merges {
		if m.contains(col, row) {
			return m
		}
	}
	return none
}

// ---------------------------------------------------------------- columns & rows

// col_dim_apply splits/merges column runs so that f is applied to exactly [min,max].
fn (mut ws Worksheet) col_dim_apply(min int, max int, f fn (mut ColDim)) {
	mut out := []ColDim{cap: ws.cols.len + 2}
	mut cursor := min
	mut applied := false
	for cd in ws.cols {
		if cd.max < min || cd.min > max {
			if cd.min > max && !applied {
				// gap before this run
				if cursor <= max {
					mut n := ColDim{
						min: cursor
						max: max
					}
					f(mut n)
					out << n
				}
				applied = true
			}
			out << cd
			continue
		}
		// overlap: left remainder
		if cd.min < min {
			mut l := cd
			l.max = min - 1
			out << l
		}
		// gap between cursor and this run's start
		if cd.min > cursor {
			mut g := ColDim{
				min: cursor
				max: cd.min - 1
			}
			f(mut g)
			out << g
		}
		mut mid := cd
		mid.min = if cd.min > min { cd.min } else { min }
		mid.max = if cd.max < max { cd.max } else { max }
		f(mut mid)
		out << mid
		cursor = mid.max + 1
		// right remainder
		if cd.max > max {
			mut r := cd
			r.min = max + 1
			out << r
		}
	}
	if !applied && cursor <= max {
		mut n := ColDim{
			min: cursor
			max: max
		}
		f(mut n)
		out << n
	}
	out.sort(a.min < b.min)
	ws.cols = out
}

// col_dim returns the dimension record that covers a column, if any.
pub fn (ws &Worksheet) col_dim(col int) ?ColDim {
	for cd in ws.cols {
		if col >= cd.min && col <= cd.max {
			return cd
		}
	}
	return none
}

fn parse_col_span(spec string) !(int, int) {
	if spec.contains(':') {
		parts := spec.split(':')
		if parts.len != 2 {
			return error('openvxl: invalid column span "${spec}"')
		}
		a := coord.column_name_to_number(parts[0].replace('$', ''))!
		b := coord.column_name_to_number(parts[1].replace('$', ''))!
		lo := if a < b { a } else { b }
		hi := if a < b { b } else { a }
		return lo, hi
	}
	c := coord.column_name_to_number(spec.replace('$', ''))!
	return c, c
}

// set_col_width sets the width (in characters) of a column or span, e.g. "A", "B:D".
pub fn (mut ws Worksheet) set_col_width(cols string, width f64) ! {
	if width < 0 || width > max_col_width {
		return error('openvxl: column width must be between 0 and ${max_col_width}')
	}
	a, b := parse_col_span(cols)!
	ws.col_dim_apply(a, b, fn [width] (mut c ColDim) {
		c.width = width
		c.custom_width = true
	})
}

// col_width returns the width of a column (the sheet default when unset).
pub fn (ws &Worksheet) col_width(col int) f64 {
	if cd := ws.col_dim(col) {
		if cd.custom_width {
			return cd.width
		}
	}
	return if ws.format.default_col_width > 0 { ws.format.default_col_width } else { 8.43 }
}

pub fn (mut ws Worksheet) set_col_hidden(cols string, hidden bool) ! {
	a, b := parse_col_span(cols)!
	ws.col_dim_apply(a, b, fn [hidden] (mut c ColDim) {
		c.hidden = hidden
	})
}

pub fn (mut ws Worksheet) set_col_style(cols string, style_id int) ! {
	a, b := parse_col_span(cols)!
	ws.col_dim_apply(a, b, fn [style_id] (mut c ColDim) {
		c.style = style_id
	})
}

// set_col_outline groups columns at an outline level (0..7).
pub fn (mut ws Worksheet) set_col_outline(cols string, level int) ! {
	if level < 0 || level > 7 {
		return error('openvxl: outline level must be 0..7')
	}
	a, b := parse_col_span(cols)!
	ws.col_dim_apply(a, b, fn [level] (mut c ColDim) {
		c.outline_level = level
	})
	if level > ws.format.outline_level_col {
		ws.format.outline_level_col = level
	}
}

// set_row_height sets a row height in points (0 resets to the default).
pub fn (mut ws Worksheet) set_row_height(row int, height f64) ! {
	if row < 1 || row > coord.max_rows {
		return error('openvxl: row ${row} is out of range')
	}
	if height < 0 || height > max_row_height {
		return error('openvxl: row height must be between 0 and ${max_row_height}')
	}
	mut r := ws.row_mut(row)
	r.height = height
	r.custom_height = height > 0
}

// row_height returns the height of a row in points.
pub fn (ws &Worksheet) row_height(row int) f64 {
	if r := ws.rows[row] {
		if r.height > 0 {
			return r.height
		}
	}
	return if ws.format.default_row_height > 0 { ws.format.default_row_height } else { 15.0 }
}

pub fn (mut ws Worksheet) set_row_hidden(row int, hidden bool) ! {
	if row < 1 || row > coord.max_rows {
		return error('openvxl: row ${row} is out of range')
	}
	mut r := ws.row_mut(row)
	r.hidden = hidden
}

pub fn (mut ws Worksheet) set_row_style(row int, style_id int) ! {
	if row < 1 || row > coord.max_rows {
		return error('openvxl: row ${row} is out of range')
	}
	mut r := ws.row_mut(row)
	r.style = style_id
	r.custom_format = true
}

pub fn (mut ws Worksheet) set_row_outline(row int, level int) ! {
	if level < 0 || level > 7 {
		return error('openvxl: outline level must be 0..7')
	}
	if row < 1 || row > coord.max_rows {
		return error('openvxl: row ${row} is out of range')
	}
	mut r := ws.row_mut(row)
	r.outline_level = level
	if level > ws.format.outline_level_row {
		ws.format.outline_level_row = level
	}
}

// ---------------------------------------------------------------- panes

// freeze_panes freezes everything above and to the left of the cell ("A2"
// freezes the first row, "B1" the first column, "B2" both).
pub fn (mut ws Worksheet) freeze_panes(top_left string) ! {
	if top_left == '' || top_left == 'A1' {
		ws.unfreeze_panes()
		return
	}
	row, col := parse_ref(top_left)!
	mut p := Pane{
		top_left_cell: top_left.replace('$', '')
		state:         'frozen'
	}
	if col > 1 {
		p.x_split = f64(col - 1)
	}
	if row > 1 {
		p.y_split = f64(row - 1)
	}
	p.active_pane = if col > 1 && row > 1 {
		'bottomRight'
	} else if col > 1 {
		'topRight'
	} else {
		'bottomLeft'
	}
	ws.view.has_pane = true
	ws.view.pane = p
	ws.view.selections = []
	if col > 1 && row > 1 {
		ws.view.selections << Selection{
			pane: 'topRight'
		}
		ws.view.selections << Selection{
			pane: 'bottomLeft'
		}
	}
	ws.view.selections << Selection{
		pane:        p.active_pane
		active_cell: p.top_left_cell
		sqref:       p.top_left_cell
	}
}

// unfreeze_panes removes any frozen or split pane.
pub fn (mut ws Worksheet) unfreeze_panes() {
	ws.view.has_pane = false
	ws.view.pane = Pane{}
	ws.view.selections = []
}

// frozen_cell returns the top-left cell of the scrollable area ('' when not frozen).
pub fn (ws &Worksheet) frozen_cell() string {
	if ws.view.has_pane && ws.view.pane.state.starts_with('frozen') {
		return ws.view.pane.top_left_cell
	}
	return ''
}
