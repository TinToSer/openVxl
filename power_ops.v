module openvxl

import math
import openvxl.coord
import openvxl.formula
import openvxl.numfmt

// ---------------------------------------------------------------- Auto-Fit Columns & Rows

pub struct AutoFitOptions {
pub:
	min_width         f64 = 4.0
	max_width         f64 = 80.0
	padding           f64 = 2.5
	skip_multi_merges bool = true // ignore merged cells that span multiple columns
}

fn rune_display_width(r rune) f64 {
	// CJK / fullwidth characters take roughly 2 Latin character cells
	c := u32(r)
	if (c >= 0x1100 && c <= 0x115f) || (c >= 0x2e80 && c <= 0xa4cf)
		|| (c >= 0xac00 && c <= 0xd7a3) || (c >= 0xf900 && c <= 0xfaff)
		|| (c >= 0xfe10 && c <= 0xfe6f) || (c >= 0xff00 && c <= 0xff60)
		|| (c >= 0x20000 && c <= 0x2fffd) {
		return 2.0
	}
	if r == `W` || r == `M` || r == `@` || r == `%` {
		return 1.25
	}
	if r == `i` || r == `l` || r == `I` || r == `1` || r == `.` || r == `,` || r == `:` || r == `;` {
		return 0.65
	}
	return 1.0
}

fn measure_text_width(text string, font Font) f64 {
	if text.len == 0 {
		return 0.0
	}
	size_scale := if font.size > 0 { font.size / 11.0 } else { 1.0 }
	bold_scale := if font.bold { 1.08 } else { 1.0 }
	mut best := 0.0
	for line in text.split('\n') {
		mut w := 0.0
		for r in line.runes() {
			if r == `\r` {
				continue
			}
			w += rune_display_width(r)
		}
		w = w * size_scale * bold_scale
		if w > best {
			best = w
		}
	}
	return best
}

// auto_fit_col calculates and applies an optimal width for one column (1-based)
// based on the formatted display text, font size, bold weight and CJK widths.
pub fn (mut ws Worksheet) auto_fit_col(col int, opts AutoFitOptions) !f64 {
	if col < 1 || col > coord.max_cols {
		return error('openvxl: column ${col} is out of range')
	}
	mut f := numfmt.new_formatter(ws.epoch())
	mut best := 0.0
	af_range := if ws.auto_filter.ref != '' {
		coord.parse_range(ws.auto_filter.ref) or { coord.Range{} }
	} else {
		coord.Range{}
	}
	for rn in ws.sorted_rows() {
		r := ws.rows[rn] or { continue }
		p := r.find(col)
		if p < 0 {
			continue
		}
		if opts.skip_multi_merges {
			if m := ws.merge_of(rn, col) {
				if m.cols() > 1 {
					continue
				}
			}
		}
		txt := ws.display_with(rn, col, mut f)
		if txt.len == 0 {
			continue
		}
		st := ws.wb.styles.style_of(r.cells[p].style)
		mut w := measure_text_width(txt, st.font)
		// Extra room for AutoFilter dropdown arrow in header row
		if af_range.min_row == rn && col >= af_range.min_col && col <= af_range.max_col {
			w += 2.5
		}
		if w > best {
			best = w
		}
	}
	mut final_w := if best > 0 { best + opts.padding } else { 8.43 }
	min_w := if opts.min_width > 0 { opts.min_width } else { 4.0 }
	max_w := if opts.max_width > 0 { opts.max_width } else { 80.0 }
	if final_w < min_w {
		final_w = min_w
	}
	if final_w > max_w {
		final_w = max_w
	}
	if final_w > max_col_width {
		final_w = max_col_width
	}
	final_w = math.round(final_w * 100.0) / 100.0
	ws.set_col_width(coord.col_name(col), final_w)!
	return final_w
}

// auto_fit_cols sizes every populated column on the worksheet automatically.
pub fn (mut ws Worksheet) auto_fit_cols(opts AutoFitOptions) ! {
	mc := ws.max_col()
	for c in 1 .. mc + 1 {
		ws.auto_fit_col(c, opts)!
	}
}

// auto_fit_rows adjusts row heights based on font size, explicit newlines and
// wrapped text against each column's current width.
pub fn (mut ws Worksheet) auto_fit_rows() ! {
	mut f := numfmt.new_formatter(ws.epoch())
	for rn in ws.sorted_rows() {
		r := ws.rows[rn] or { continue }
		mut max_h := 0.0
		for c in r.cells {
			txt := ws.display_with(rn, c.col, mut f)
			st := ws.wb.styles.style_of(c.style)
			pt := if st.font.size > 0 { st.font.size } else { 11.0 }
			line_h := pt * 1.38
			mut lines := 0
			col_w := ws.col_width(c.col)
			for seg in txt.split('\n') {
				if st.alignment.wrap_text && col_w > 1.0 {
					seg_w := measure_text_width(seg, st.font)
					wrapped := int(math.ceil(seg_w / (col_w - 0.5)))
					lines += if wrapped > 1 { wrapped } else { 1 }
				} else {
					lines++
				}
			}
			if lines < 1 {
				lines = 1
			}
			h := line_h * f64(lines) + 2.0
			if h > max_h {
				max_h = h
			}
		}
		if max_h > 15.0 {
			if max_h > max_row_height {
				max_h = max_row_height
			}
			ws.set_row_height(rn, math.round(max_h * 10.0) / 10.0)!
		}
	}
}

// ---------------------------------------------------------------- Active AutoFilter Execution

fn match_custom_filter(op string, target string, cell_val CellValue, display string) bool {
	if target_num := parse_number(target) {
		if cell_num := cell_val.as_f64() {
			return match op {
				'equal', '' { cell_num == target_num }
				'notEqual' { cell_num != target_num }
				'greaterThan' { cell_num > target_num }
				'greaterThanOrEqual' { cell_num >= target_num }
				'lessThan' { cell_num < target_num }
				'lessThanOrEqual' { cell_num <= target_num }
				else { false }
			}
		}
	}
	has_wild := target.contains('*') || target.contains('?') || target.contains('~')
	eq := if has_wild {
		formula.wildcard_match(target, display)
	} else {
		display.to_lower() == target.to_lower()
	}
	return match op {
		'equal', '' { eq }
		'notEqual' { !eq }
		'greaterThan' { display.to_lower() > target.to_lower() }
		'greaterThanOrEqual' { display.to_lower() >= target.to_lower() }
		'lessThan' { display.to_lower() < target.to_lower() }
		'lessThanOrEqual' { display.to_lower() <= target.to_lower() }
		else { eq }
	}
}

// apply_auto_filter evaluates ws.auto_filter.columns against the rows in the
// auto-filter range and sets row.hidden accordingly (just like Excel does when
// applying a filter).  Returns the number of visible data rows.
pub fn (mut ws Worksheet) apply_auto_filter() !int {
	if ws.auto_filter.ref == '' {
		return error('openvxl: sheet "${ws.name}" has no auto_filter range')
	}
	r := coord.parse_range(ws.auto_filter.ref)!
	if r.rows() < 2 {
		return 0
	}
	mut f := numfmt.new_formatter(ws.epoch())
	// Precompute top10 thresholds per FilterColumn
	mut top10_cut := map[int]f64{}
	for idx, fc in ws.auto_filter.columns {
		if !fc.top10 {
			continue
		}
		col := r.min_col + fc.col_id
		mut nums := []f64{}
		for rn in r.min_row + 1 .. r.max_row + 1 {
			v := ws.get(rn, col)
			if n := v.as_f64() {
				nums << n
			}
		}
		if nums.len == 0 {
			continue
		}
		nums.sort()
		mut k := if fc.top10_percent {
			int(math.ceil(f64(nums.len) * fc.top10_value / 100.0))
		} else {
			int(math.floor(fc.top10_value))
		}
		if k < 1 {
			k = 1
		}
		if k > nums.len {
			k = nums.len
		}
		top10_cut[idx] = if fc.top10_bottom { nums[k - 1] } else { nums[nums.len - k] }
	}
	mut visible := 0
	for rn in r.min_row + 1 .. r.max_row + 1 {
		mut keep := true
		for idx, fc in ws.auto_filter.columns {
			col := r.min_col + fc.col_id
			cv := ws.get(rn, col)
			disp := ws.display_with(rn, col, mut f)
			if fc.top10 {
				if cut := top10_cut[idx] {
					if n := cv.as_f64() {
						if fc.top10_bottom {
							if n > cut {
								keep = false
							}
						} else {
							if n < cut {
								keep = false
							}
						}
					} else {
						keep = false
					}
				}
			} else if fc.custom_op1 != '' {
				m1 := match_custom_filter(fc.custom_op1, fc.custom_val1, cv, disp)
				if fc.custom_op2 != '' {
					m2 := match_custom_filter(fc.custom_op2, fc.custom_val2, cv, disp)
					if fc.custom_and {
						if !(m1 && m2) {
							keep = false
						}
					} else {
						if !(m1 || m2) {
							keep = false
						}
					}
				} else if !m1 {
					keep = false
				}
			} else if fc.values.len > 0 || fc.include_blank {
				mut matched := false
				if cv.is_empty() || disp == '' {
					matched = fc.include_blank
				} else {
					for allowed in fc.values {
						if disp.to_lower() == allowed.to_lower() {
							matched = true
							break
						}
					}
				}
				if !matched {
					keep = false
				}
			}
			if !keep {
				break
			}
		}
		ws.set_row_hidden(rn, !keep)!
		if keep {
			visible++
		}
	}
	ws.props.filter_mode = ws.auto_filter.columns.len > 0
	return visible
}

// clear_auto_filter_rows unhides every data row inside the auto-filter range.
pub fn (mut ws Worksheet) clear_auto_filter_rows() {
	if ws.auto_filter.ref == '' {
		return
	}
	r := coord.parse_range(ws.auto_filter.ref) or { return }
	for rn in r.min_row + 1 .. r.max_row + 1 {
		if mut row := ws.rows[rn] {
			row.hidden = false
		}
	}
	ws.props.filter_mode = false
}

// ---------------------------------------------------------------- In-Memory Range Sorting

// SortKey specifies one sort column (1-based worksheet column number) and direction.
pub struct SortKey {
pub:
	col  int // 1-based column index (e.g. 1 = A, 2 = B)
	desc bool
}

fn cell_sort_rank(v CellValue) int {
	return match v {
		int, i64, f64 { 1 }
		string, RichText { 2 }
		bool { 3 }
		CellError { 4 }
		Empty { 5 }
		else { 1 }
	}
}

fn compare_cell_values(a CellValue, b CellValue) int {
	ra := cell_sort_rank(a)
	rb := cell_sort_rank(b)
	if ra != rb {
		return if ra < rb { -1 } else { 1 }
	}
	if ra == 5 {
		return 0
	}
	if ra == 1 {
		fa := a.as_f64() or { 0.0 }
		fb := b.as_f64() or { 0.0 }
		return if fa < fb { -1 } else if fa > fb { 1 } else { 0 }
	}
	if ra == 3 {
		ba := if a is bool { a } else { false }
		bb := if b is bool { b } else { false }
		return if ba == bb { 0 } else if !ba { -1 } else { 1 }
	}
	sa := a.str().to_lower()
	sb := b.str().to_lower()
	return if sa < sb { -1 } else if sa > sb { 1 } else { 0 }
}

// sort_range sorts the rows inside `range_ref` by one or more SortKeys,
// moving values, styles, and translating relative formulas cleanly.
// Blank cells always sort to the bottom (matching Excel).
pub fn (mut ws Worksheet) sort_range(range_ref string, keys []SortKey, has_header bool) ! {
	if keys.len == 0 {
		return error('openvxl: sort_range needs at least one SortKey')
	}
	r := coord.parse_range(range_ref)!
	first_row := if has_header { r.min_row + 1 } else { r.min_row }
	if first_row >= r.max_row {
		return
	}
	for k in keys {
		if k.col < r.min_col || k.col > r.max_col {
			return error('openvxl: sort column ${k.col} is outside ${range_ref}')
		}
	}
	n := r.max_row - first_row + 1
	// Snapshot rows inside the range
	mut snapshots := [][]Cell{len: n}
	for idx in 0 .. n {
		rn := first_row + idx
		mut row_cells := []Cell{}
		if row := ws.rows[rn] {
			for c in row.cells {
				if c.col >= r.min_col && c.col <= r.max_col {
					row_cells << c
				}
			}
		}
		snapshots[idx] = row_cells
	}
	// Stable insertion sort on row indices
	mut order := []int{len: n, init: index}
	get_val := fn [snapshots] (row_idx int, col int) CellValue {
		for c in snapshots[row_idx] {
			if c.col == col {
				return c.value
			}
		}
		return CellValue(Empty{})
	}
	for i in 1 .. n {
		cur := order[i]
		mut j := i - 1
		for j >= 0 {
			mut cmp := 0
			for k in keys {
				va := get_val(order[j], k.col)
				vb := get_val(cur, k.col)
				// Blanks always go last regardless of asc/desc
				if va.is_empty() && vb.is_empty() {
					cmp = 0
				} else if va.is_empty() {
					cmp = 1
				} else if vb.is_empty() {
					cmp = -1
				} else {
					cmp = compare_cell_values(va, vb)
					if k.desc {
						cmp = -cmp
					}
				}
				if cmp != 0 {
					break
				}
			}
			if cmp > 0 {
				order[j + 1] = order[j]
				j--
			} else {
				break
			}
		}
		order[j + 1] = cur
	}
	// Clear target region and write sorted rows back (translating relative formulas)
	for rn in first_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			ws.clear_cell(rn, col)
		}
	}
	for new_idx, old_idx in order {
		new_row := first_row + new_idx
		drow := new_idx - old_idx
		for c in snapshots[old_idx] {
			mut nc := c
			if drow != 0 && nc.formula != '' && nc.formula != ' ' {
				nc.formula = formula.translate(nc.formula, drow, 0) or { nc.formula }
			}
			mut dst := ws.touch(new_row, nc.col)
			dst.value = nc.value
			dst.style = nc.style
			dst.formula = nc.formula
			dst.fkind = nc.fkind
			dst.fref = nc.fref
			dst.fattrs = nc.fattrs
		}
	}
}

// ---------------------------------------------------------------- Data Validation Execution

// ValidationError reports one cell that violates a DataValidation rule.
pub struct ValidationError {
pub:
	sheet     string
	cell      string
	value     string
	rule_type string
	message   string
}

fn check_dv_operator(op string, val f64, f1 f64, f2 f64) bool {
	return match op {
		'between', '' { val >= f1 && val <= f2 }
		'notBetween' { val < f1 || val > f2 }
		'equal' { val == f1 }
		'notEqual' { val != f1 }
		'greaterThan' { val > f1 }
		'lessThan' { val < f1 }
		'greaterThanOrEqual' { val >= f1 }
		'lessThanOrEqual' { val <= f1 }
		else { true }
	}
}

// validate checks every populated cell covered by DataValidation rules on this
// worksheet and returns all violations found.
pub fn (mut ws Worksheet) validate() []ValidationError {
	mut errs := []ValidationError{}
	for dv in ws.validations {
		ranges := coord.parse_multi_range(dv.sqref) or { continue }
		// Pre-resolve list values when typ == 'list'
		mut allowed := []string{}
		if dv.typ == 'list' {
			f1 := dv.formula1.trim_space()
			if f1.starts_with('"') && f1.ends_with('"') && f1.len >= 2 {
				for item in f1[1..f1.len - 1].split(',') {
					allowed << item.trim_space()
				}
			} else if f1 != '' {
				src_sh, src_rng, has_sh := coord.split_sheet_ref(f1.trim_left('='))
				src_ws := ws.wb.sheet(if has_sh { src_sh } else { ws.name }) or { continue }
				if lr := coord.parse_range(src_rng) {
					for rr in lr.min_row .. lr.max_row + 1 {
						for cc in lr.min_col .. lr.max_col + 1 {
							v := src_ws.get(rr, cc)
							if !v.is_empty() {
								allowed << v.str()
							}
						}
					}
				}
			}
		}
		for rng in ranges.ranges {
			// Cap scanning to the sheet's used range so whole-column rules stay fast
			max_r := if rng.max_row > ws.max_row() { ws.max_row() } else { rng.max_row }
			max_c := if rng.max_col > ws.max_col() { ws.max_col() } else { rng.max_col }
			for rn in rng.min_row .. max_r + 1 {
				for col in rng.min_col .. max_c + 1 {
					v := ws.get(rn, col)
					if v.is_empty() {
						if !dv.allow_blank {
							errs << ValidationError{
								sheet:     ws.name
								cell:      coord.cell_name(col, rn)
								value:     ''
								rule_type: dv.typ
								message:   if dv.error != '' { dv.error } else { 'blank value not allowed' }
							}
						}
						continue
					}
					ref := coord.cell_name(col, rn)
					mut ok := true
					match dv.typ {
						'whole', 'decimal', 'date', 'time' {
							if n := v.as_f64() {
								if dv.typ == 'whole' && n != math.floor(n) {
									ok = false
								} else {
									v1 := ws.wb.evaluate_formula(ws.name, ref, dv.formula1) or {
										CellValue(Empty{})
									}
									v2 := if dv.formula2 != '' {
										ws.wb.evaluate_formula(ws.name, ref, dv.formula2) or {
											CellValue(Empty{})
										}
									} else {
										CellValue(f64(0))
									}
									f1 := v1.as_f64() or { 0.0 }
									f2 := v2.as_f64() or { 0.0 }
									ok = check_dv_operator(dv.operator, n, f1, f2)
								}
							} else {
								ok = false
							}
						}
						'textLength' {
							len_f := f64(v.str().runes().len)
							v1 := ws.wb.evaluate_formula(ws.name, ref, dv.formula1) or {
								CellValue(Empty{})
							}
							v2 := if dv.formula2 != '' {
								ws.wb.evaluate_formula(ws.name, ref, dv.formula2) or {
									CellValue(Empty{})
								}
							} else {
								CellValue(f64(0))
							}
							ok = check_dv_operator(dv.operator, len_f, v1.as_f64() or { 0.0 },
								v2.as_f64() or { 0.0 })
						}
						'list' {
							s := v.str()
							ok = false
							for a in allowed {
								if a == s {
									ok = true
									break
								}
							}
						}
						'custom' {
							if dv.formula1 != '' {
								// Translate relative references from top-left of range to current cell
								expr := formula.translate(dv.formula1, rn - rng.min_row, col - rng.min_col) or {
									dv.formula1
								}
								res := ws.wb.evaluate_formula(ws.name, ref, expr) or {
									CellValue(false)
								}
								ok = match res {
									bool { res }
									f64 { res != 0 }
									int { res != 0 }
									i64 { res != 0 }
									else { false }
								}
							}
						}
						else {}
					}
					if !ok {
						errs << ValidationError{
							sheet:     ws.name
							cell:      ref
							value:     v.str()
							rule_type: dv.typ
							message:   if dv.error != '' {
								dv.error
							} else {
								'value "${v.str()}" violates ${dv.typ} validation'
							}
						}
					}
				}
			}
		}
	}
	return errs
}

// validate checks DataValidation rules across every worksheet in the workbook.
pub fn (mut wb Workbook) validate() []ValidationError {
	mut out := []ValidationError{}
	for mut ws in wb.sheets {
		if ws.opaque || ws.is_chart_sheet {
			continue
		}
		out << ws.validate()
	}
	return out
}

// ---------------------------------------------------------------- Ergonomic Range & Layout Ops

pub struct CopyOptions {
pub:
	copy_values    bool = true
	copy_styles    bool = true
	copy_formulas  bool = true
	translate      bool = true
	copy_merges    bool = true
}

// copy_range copies a rectangular range to `dst_top_left` (without clearing the
// source), preserving styles, translating relative formulas and replicating merges.
pub fn (mut ws Worksheet) copy_range(src_ref string, dst_top_left string, opts CopyOptions) ! {
	src := coord.parse_range(src_ref)!
	dst_r, dst_c := parse_ref(dst_top_left)!
	drow := dst_r - src.min_row
	dcol := dst_c - src.min_col
	_ := src.shift(dcol, drow)!
	mut copied := []Cell{}
	mut src_rows := []int{}
	for rn in src.min_row .. src.max_row + 1 {
		row := ws.rows[rn] or { continue }
		for c in row.cells {
			if c.col < src.min_col || c.col > src.max_col {
				continue
			}
			copied << c
			src_rows << rn
		}
	}
	for i, c in copied {
		tr := src_rows[i] + drow
		tc := c.col + dcol
		mut dst := ws.touch(tr, tc)
		if opts.copy_values {
			dst.value = c.value
		}
		if opts.copy_styles {
			dst.style = c.style
		}
		if opts.copy_formulas && c.formula != '' {
			if opts.translate && c.formula != ' ' {
				dst.formula = formula.translate(c.formula, drow, dcol) or { '#REF!' }
			} else {
				dst.formula = c.formula
			}
			dst.fkind = c.fkind
			dst.fref = c.fref
			dst.fattrs = c.fattrs
		}
	}
	if opts.copy_merges {
		for m in ws.merges.clone() {
			if m.min_row >= src.min_row && m.max_row <= src.max_row && m.min_col >= src.min_col
				&& m.max_col <= src.max_col {
				nm := m.shift(dcol, drow) or { continue }
				ws.merge_cells(nm.str()) or {}
			}
		}
	}
}

// clear_range removes all values, formulas and styles inside a range.
pub fn (mut ws Worksheet) clear_range(range_ref string) ! {
	r := coord.parse_range(range_ref)!
	for rn in r.min_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			ws.clear_cell(rn, col)
		}
	}
}

// clear_values clears values and formulas in a range while keeping cell styles.
pub fn (mut ws Worksheet) clear_values(range_ref string) ! {
	r := coord.parse_range(range_ref)!
	for rn in r.min_row .. r.max_row + 1 {
		if mut row := ws.rows[rn] {
			for mut c in row.cells {
				if c.col >= r.min_col && c.col <= r.max_col {
					c.value = Empty{}
					c.formula = ''
					c.fkind = .normal
					c.fref = ''
				}
			}
		}
	}
}

// clear_styles resets the style of every cell in a range back to default (0).
pub fn (mut ws Worksheet) clear_styles(range_ref string) ! {
	r := coord.parse_range(range_ref)!
	for rn in r.min_row .. r.max_row + 1 {
		if mut row := ws.rows[rn] {
			for mut c in row.cells {
				if c.col >= r.min_col && c.col <= r.max_col {
					c.style = 0
				}
			}
		}
	}
}

// set_border_outline draws an outer perimeter border around a rectangular range
// without overwriting any inner borders or other styles of the cells inside it.
pub fn (mut ws Worksheet) set_border_outline(range_ref string, border_style string, hex_color string) ! {
	r := coord.parse_range(range_ref)!
	s := side(border_style, hex_color)
	for rn in r.min_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			is_top := rn == r.min_row
			is_bot := rn == r.max_row
			is_left := col == r.min_col
			is_right := col == r.max_col
			if !(is_top || is_bot || is_left || is_right) {
				continue
			}
			cur := ws.cell_style_rc(rn, col)
			mut st := ws.wb.styles.style_of(cur)
			if is_top {
				st.border.top = s
			}
			if is_bot {
				st.border.bottom = s
			}
			if is_left {
				st.border.left = s
			}
			if is_right {
				st.border.right = s
			}
			id := ws.wb.styles.register(st)
			mut cell := ws.touch(rn, col)
			cell.style = id
		}
	}
}

// group_rows groups rows [start_row..end_row] at an outline level (1..7) and
// optionally collapses them (setting hidden on grouped rows and collapsed on
// the summary row).
pub fn (mut ws Worksheet) group_rows(start_row int, end_row int, level int, collapsed bool) ! {
	if start_row < 1 || end_row < start_row || end_row > coord.max_rows {
		return error('openvxl: invalid row group ${start_row}..${end_row}')
	}
	if level < 1 || level > 7 {
		return error('openvxl: outline level must be 1..7')
	}
	for rn in start_row .. end_row + 1 {
		ws.set_row_outline(rn, level)!
		if collapsed {
			ws.set_row_hidden(rn, true)!
		}
	}
	if collapsed {
		summary := if ws.props.summary_below { end_row + 1 } else { start_row - 1 }
		if summary >= 1 && summary <= coord.max_rows {
			mut sr := ws.row_mut(summary)
			sr.collapsed = true
		}
	}
}

// group_cols groups columns [start_col..end_col] at an outline level (1..7) and
// optionally collapses them.
pub fn (mut ws Worksheet) group_cols(start_col string, end_col string, level int, collapsed bool) ! {
	if level < 1 || level > 7 {
		return error('openvxl: outline level must be 1..7')
	}
	a, b := parse_col_span('${start_col}:${end_col}')!
	ws.set_col_outline('${start_col}:${end_col}', level)!
	if collapsed {
		ws.set_col_hidden('${start_col}:${end_col}', true)!
		summary := if ws.props.summary_right { b + 1 } else { a - 1 }
		if summary >= 1 && summary <= coord.max_cols {
			ws.col_dim_apply(summary, summary, fn (mut cd ColDim) {
				cd.collapsed = true
			})
		}
	}
}

// split_panes creates a non-frozen split view at pixel coordinates (x_split, y_split).
pub fn (mut ws Worksheet) split_panes(x_split f64, y_split f64, top_left string) ! {
	if top_left != '' {
		parse_ref(top_left)!
	}
	ws.view.has_pane = true
	ws.view.pane = Pane{
		x_split:       x_split
		y_split:       y_split
		top_left_cell: top_left
		active_pane:   if x_split > 0 && y_split > 0 {
			'bottomRight'
		} else if x_split > 0 {
			'topRight'
		} else {
			'bottomLeft'
		}
		state:         'split'
	}
}

// ---------------------------------------------------------------- Workbook-wide Search & Replace

pub struct SearchHit {
pub:
	sheet string
	cell  string
	text  string
}

// search finds every cell across all worksheets whose displayed text contains `text`.
pub fn (wb &Workbook) search(text string, match_case bool) []SearchHit {
	mut hits := []SearchHit{}
	for ws in wb.sheets {
		if ws.opaque || ws.is_chart_sheet {
			continue
		}
		for ref in ws.search(text, match_case) {
			disp := ws.display_ref(ref) or { '' }
			hits << SearchHit{
				sheet: ws.name
				cell:  ref
				text:  disp
			}
		}
	}
	return hits
}

// replace substitutes text across all string cells in every worksheet and
// returns the total number of cells updated.
pub fn (mut wb Workbook) replace(old string, new_text string) int {
	mut total := 0
	for mut ws in wb.sheets {
		if ws.opaque || ws.is_chart_sheet {
			continue
		}
		total += ws.replace(old, new_text)
	}
	return total
}
