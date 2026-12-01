module openvxl

import openvxl.coord
import openvxl.formula

// ---------------------------------------------------------------- helpers

fn clamp_range(r coord.Range) coord.Range {
	return coord.Range{
		min_col: if r.min_col < 1 { 1 } else { r.min_col }
		min_row: if r.min_row < 1 { 1 } else { r.min_row }
		max_col: if r.max_col > coord.max_cols { coord.max_cols } else { r.max_col }
		max_row: if r.max_row > coord.max_rows { coord.max_rows } else { r.max_row }
	}
}

// adjust_sqref updates a space separated reference list; '' means nothing is left.
fn adjust_sqref(sqref string, axis formula.Axis, index int, delta int) string {
	mut parts := []string{}
	for p in sqref.split(' ') {
		if p == '' {
			continue
		}
		r := coord.parse_range(p) or {
			parts << p
			continue
		}
		if nr := formula.adjust_range(r, axis, index, delta) {
			parts << clamp_range(nr).str()
		}
	}
	return parts.join(' ')
}

fn adjust_cell_ref(ref string, axis formula.Axis, index int, delta int) ?string {
	r := coord.parse_range(ref) or { return ref }
	nr := formula.adjust_range(r, axis, index, delta)?
	return clamp_range(nr).str()
}

fn adjust_text(src string, owner string, target string, axis formula.Axis, index int, delta int) string {
	if src == '' {
		return src
	}
	return formula.adjust(src, owner, target, axis, index, delta) or { src }
}

// ---------------------------------------------------------------- structural edits

// insert_rows inserts n blank rows before `row`, shifting everything below
// down and updating every reference in the workbook.
pub fn (mut ws Worksheet) insert_rows(row int, n int) ! {
	if row < 1 || row > coord.max_rows || n < 1 {
		return error('openvxl: invalid row insertion (row ${row}, count ${n})')
	}
	ws.structural(.row, row, n)
}

// remove_rows deletes n rows starting at `row`.
pub fn (mut ws Worksheet) remove_rows(row int, n int) ! {
	if row < 1 || row > coord.max_rows || n < 1 {
		return error('openvxl: invalid row removal (row ${row}, count ${n})')
	}
	ws.structural(.row, row, -n)
}

// insert_cols inserts n blank columns before `col`.
pub fn (mut ws Worksheet) insert_cols(col int, n int) ! {
	if col < 1 || col > coord.max_cols || n < 1 {
		return error('openvxl: invalid column insertion (column ${col}, count ${n})')
	}
	ws.structural(.col, col, n)
}

// remove_cols deletes n columns starting at `col`.
pub fn (mut ws Worksheet) remove_cols(col int, n int) ! {
	if col < 1 || col > coord.max_cols || n < 1 {
		return error('openvxl: invalid column removal (column ${col}, count ${n})')
	}
	ws.structural(.col, col, -n)
}

fn (mut ws Worksheet) structural(axis formula.Axis, index int, delta int) {
	// ---- 1. move the cells themselves
	if axis == .row {
		mut moved := map[int]&Row{}
		for k, r in ws.rows {
			if delta > 0 {
				nk := if k >= index { k + delta } else { k }
				if nk <= coord.max_rows {
					moved[nk] = r
				}
			} else {
				last := index - delta - 1
				if k >= index && k <= last {
					continue
				}
				moved[if k > last {
					k + delta
				} else {
					k
				}] = r
			}
		}
		ws.rows = moved.move()
	} else {
		for _, mut r in ws.rows {
			mut cells := []Cell{cap: r.cells.len}
			for c in r.cells {
				mut cc := c
				if delta > 0 {
					if cc.col >= index {
						cc.col += delta
					}
					if cc.col <= coord.max_cols {
						cells << cc
					}
				} else {
					last := index - delta - 1
					if cc.col >= index && cc.col <= last {
						continue
					}
					if cc.col > last {
						cc.col += delta
					}
					cells << cc
				}
			}
			r.cells = cells
		}
		// column dimensions
		mut dims := []ColDim{}
		for cd in ws.cols {
			if lo, hi := formula.adjust_span(cd.min, cd.max, index, delta) {
				mut nd := cd
				nd.min = lo
				nd.max = if hi > coord.max_cols { coord.max_cols } else { hi }
				dims << nd
			}
		}
		ws.cols = dims
	}
	// ---- 2. ranges owned by the sheet
	mut merges := []coord.Range{}
	for m in ws.merges {
		if nr := formula.adjust_range(m, axis, index, delta) {
			c := clamp_range(nr)
			if !c.is_single() {
				merges << c
			}
		}
	}
	ws.merges = merges
	mut links := []Hyperlink{}
	for h in ws.hyperlinks {
		if nr := adjust_cell_ref(h.ref, axis, index, delta) {
			mut nh := h
			nh.ref = nr
			links << nh
		}
	}
	ws.hyperlinks = links
	mut comments := []Comment{}
	for c in ws.comments {
		if nr := adjust_cell_ref(c.ref, axis, index, delta) {
			mut nc := c
			nc.ref = nr
			comments << nc
		}
	}
	ws.comments = comments
	mut vals := []DataValidation{}
	for dv in ws.validations {
		sq := adjust_sqref(dv.sqref, axis, index, delta)
		if sq != '' {
			mut nd := dv
			nd.sqref = sq
			nd.formula1 = adjust_text(dv.formula1, ws.name, ws.name, axis, index, delta)
			nd.formula2 = adjust_text(dv.formula2, ws.name, ws.name, axis, index, delta)
			vals << nd
		}
	}
	ws.validations = vals
	mut cfs := []ConditionalFormat{}
	for cf in ws.cond_formats {
		sq := adjust_sqref(cf.sqref, axis, index, delta)
		if sq != '' {
			mut ncf := cf
			ncf.sqref = sq
			for mut rule in ncf.rules {
				mut fs := []string{}
				for f in rule.formulas {
					fs << adjust_text(f, ws.name, ws.name, axis, index, delta)
				}
				rule.formulas = fs
			}
			cfs << ncf
		}
	}
	ws.cond_formats = cfs
	mut tables := []Table{}
	for t in ws.tables {
		if nr := adjust_cell_ref(t.ref, axis, index, delta) {
			mut nt := t
			nt.ref = nr
			tables << nt
		}
	}
	ws.tables = tables
	if ws.auto_filter.ref != '' {
		ws.auto_filter.ref = adjust_cell_ref(ws.auto_filter.ref, axis, index, delta) or { '' }
	}
	if ws.print_area != '' {
		ws.print_area = adjust_text(ws.print_area, ws.name, ws.name, axis, index, delta)
	}
	if axis == .row && ws.print_titles_rows != '' {
		ws.print_titles_rows = adjust_titles(ws.print_titles_rows, axis, index, delta)
	}
	if axis == .col && ws.print_titles_cols != '' {
		ws.print_titles_cols = adjust_titles(ws.print_titles_cols, axis, index, delta)
	}
	if axis == .row {
		ws.row_breaks = adjust_breaks(ws.row_breaks, index, delta)
	} else {
		ws.col_breaks = adjust_breaks(ws.col_breaks, index, delta)
	}
	for mut p in ws.pictures {
		p.cell = adjust_cell_ref(p.cell, axis, index, delta) or { coord.cell_name(1, 1) }
	}
	for mut c in ws.charts {
		c.cell = adjust_cell_ref(c.cell, axis, index, delta) or { coord.cell_name(1, 1) }
	}
	for mut g in ws.sparklines {
		mut kept := []Sparkline{}
		for s in g.sparklines {
			loc := adjust_cell_ref(s.location, axis, index, delta) or { continue }
			kept << Sparkline{
				location: loc
				range:    adjust_text(s.range, ws.name, ws.name, axis, index, delta)
			}
		}
		g.sparklines = kept
	}
	// ---- 3. formulas everywhere that point at this sheet
	ws.wb.adjust_formulas(ws.name, axis, index, delta)
}

fn adjust_titles(spec string, axis formula.Axis, index int, delta int) string {
	// "$1:$2" or "$A:$B"
	r := coord.parse_range(spec.replace('$', '')) or { return spec }
	nr := formula.adjust_range(r, axis, index, delta) or { return '' }
	return nr.str()
}

fn adjust_breaks(breaks []PageBreak, index int, delta int) []PageBreak {
	mut out := []PageBreak{}
	for b in breaks {
		// a break after row N sits between N and N+1
		if lo, _ := formula.adjust_span(b.id + 1, b.id + 1, index, delta) {
			mut nb := b
			nb.id = lo - 1
			out << nb
		}
	}
	return out
}

fn (mut wb Workbook) adjust_formulas(target string, axis formula.Axis, index int, delta int) {
	for mut s in wb.sheets {
		if s.opaque {
			continue
		}
		for _, mut r in s.rows {
			for mut c in r.cells {
				if c.formula != '' && c.formula != ' ' {
					c.formula = adjust_text(c.formula, s.name, target, axis, index, delta)
				}
				if c.fref != '' && s.name == target {
					c.fref = adjust_sqref(c.fref, axis, index, delta)
				}
			}
		}
		if s.name != target {
			// conditional formats / validations on other sheets can still point here
			for mut dv in s.validations {
				dv.formula1 = adjust_text(dv.formula1, s.name, target, axis, index, delta)
				dv.formula2 = adjust_text(dv.formula2, s.name, target, axis, index, delta)
			}
		}
		for mut c in s.charts {
			for mut ser in c.series {
				ser.name = adjust_ref_text(ser.name, target, axis, index, delta)
				ser.categories = adjust_ref_text(ser.categories, target, axis, index, delta)
				ser.values = adjust_ref_text(ser.values, target, axis, index, delta)
				ser.sizes = adjust_ref_text(ser.sizes, target, axis, index, delta)
			}
		}
	}
	for mut dn in wb.defined_names {
		dn.value = adjust_text(dn.value, '', target, axis, index, delta)
	}
}

// adjust_ref_text adjusts a chart reference such as "Sheet1!$A$2:$A$6" (no-op for literals).
fn adjust_ref_text(ref string, target string, axis formula.Axis, index int, delta int) string {
	if !ref.contains('!') {
		return ref
	}
	return adjust_text(ref, '', target, axis, index, delta)
}

// ---------------------------------------------------------------- duplicate / move

// duplicate_row copies a row (values, formulas translated down by one row,
// styles, height) into a new row inserted directly below it.
pub fn (mut ws Worksheet) duplicate_row(row int) ! {
	ws.insert_rows(row + 1, 1)!
	src := ws.rows[row] or { return }
	mut dst := ws.row_mut(row + 1)
	dst.height = src.height
	dst.custom_height = src.custom_height
	dst.hidden = src.hidden
	dst.outline_level = src.outline_level
	dst.style = src.style
	dst.custom_format = src.custom_format
	dst.cells = []Cell{cap: src.cells.len}
	for c in src.cells {
		mut nc := c
		if nc.formula != '' && nc.formula != ' ' {
			nc.formula = formula.translate(nc.formula, 1, 0) or { nc.formula }
		}
		dst.cells << nc
	}
}

// move_range moves the cells of a range by (rows, cols), overwriting whatever
// is at the destination.  With translate the relative references of moved
// formulas are re-based like a copy/paste would do.
pub fn (mut ws Worksheet) move_range(range_ref string, rows int, cols int, translate bool) ! {
	r := coord.parse_range(range_ref)!
	if r.size() > 5_000_000 {
		return error('openvxl: range ${range_ref} is too large to move')
	}
	dest := r.shift(cols, rows)!
	mut moved := []Cell{}
	mut rows_of := []int{}
	for row in r.min_row .. r.max_row + 1 {
		rr := ws.rows[row] or { continue }
		for c in rr.cells {
			if c.col < r.min_col || c.col > r.max_col {
				continue
			}
			mut nc := c
			if translate && nc.formula != '' && nc.formula != ' ' {
				nc.formula = formula.translate(nc.formula, rows, cols) or { '#REF!' }
			}
			moved << nc
			rows_of << row
		}
	}
	// clear source and destination, then drop the moved cells in
	for row in r.min_row .. r.max_row + 1 {
		for col in r.min_col .. r.max_col + 1 {
			ws.clear_cell(row, col)
		}
	}
	for row in dest.min_row .. dest.max_row + 1 {
		for col in dest.min_col .. dest.max_col + 1 {
			ws.clear_cell(row, col)
		}
	}
	for i, c in moved {
		mut cell := ws.touch(rows_of[i] + rows, c.col + cols)
		cell.value = c.value
		cell.style = c.style
		cell.formula = c.formula
		cell.fkind = c.fkind
		cell.fref = c.fref
		cell.fattrs = c.fattrs
	}
}
