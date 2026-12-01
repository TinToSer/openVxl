module openvxl

import openvxl.formula

// RawRel is a relationship that openvxl does not interpret but preserves.
pub struct RawRel {
pub mut:
	id       string
	typ      string
	target   string // as written in the .rels file
	external bool
	part     string // resolved absolute part name for internal targets
}

@[heap]
pub struct Workbook {
pub mut:
	sheets        []&Worksheet
	styles        &StyleSheet = new_stylesheet()
	defined_names []DefinedName
	props         DocProps
	custom_props  []CustomProp
	date1904      bool
	view          WorkbookView
	calc          CalcProps
	protection    WorkbookProtection
	code_name     string
	theme         string // raw theme1.xml, "" = built-in Office theme
	macro_enabled bool   // .xlsm: keep VBA project
	path          string // file this workbook was opened from / saved to
	// preserved package content
	parts      map[string][]u8   // untouched parts keyed by absolute name ("xl/media/image1.png")
	part_types map[string]string // content types of preserved parts
	wb_rels    []RawRel          // workbook relationships that are preserved
	raw          map[string]string // unknown <workbook> children, by element name
	next_id      int
	custom_funcs map[string]formula.FnSpec @[str: skip] // user-registered UDFs
}

// register_function registers a custom formula function (UDF) on the workbook
// so wb.evaluate() / wb.calculate() can execute it just like a built-in function.
pub fn (mut wb Workbook) register_function(name string, min_args int, max_args int, f formula.FnImpl) {
	wb.custom_funcs[name.to_upper()] = formula.FnSpec{
		f:   f
		min: min_args
		max: max_args
	}
}

// new_workbook creates an empty workbook with one sheet named "Sheet1".
pub fn new_workbook() &Workbook {
	mut wb := &Workbook{}
	wb.create_sheet('Sheet1') or { panic(err) }
	return wb
}

// new_workbook_empty creates a workbook without any sheet (write-only style).
pub fn new_workbook_empty() &Workbook {
	return &Workbook{}
}

// ---------------------------------------------------------------- sheets

fn validate_sheet_name(name string) ! {
	if name.len == 0 {
		return error('openvxl: sheet name must not be empty')
	}
	if name.runes().len > max_sheet_name_len {
		return error('openvxl: sheet name "${name}" is longer than ${max_sheet_name_len} characters')
	}
	for c in name {
		if c == `\\` || c == `/` || c == `?` || c == `*` || c == `[` || c == `]` || c == `:` {
			return error('openvxl: sheet name "${name}" contains an invalid character (\\ / ? * [ ] :)')
		}
	}
	if name[0] == `'` || name[name.len - 1] == `'` {
		return error('openvxl: sheet name must not start or end with an apostrophe')
	}
}

// sheet_index returns the position of a sheet by name (case-insensitive), or -1.
pub fn (wb &Workbook) sheet_index(name string) int {
	lname := name.to_lower()
	for i, s in wb.sheets {
		if s.name.to_lower() == lname {
			return i
		}
	}
	return -1
}

// sheet returns a worksheet by name.
pub fn (wb &Workbook) sheet(name string) !&Worksheet {
	i := wb.sheet_index(name)
	if i < 0 {
		return error('openvxl: sheet "${name}" does not exist')
	}
	return wb.sheets[i]
}

// sheet_at returns a worksheet by position.
pub fn (wb &Workbook) sheet_at(index int) !&Worksheet {
	if index < 0 || index >= wb.sheets.len {
		return error('openvxl: sheet index ${index} is out of range')
	}
	return wb.sheets[index]
}

// sheet_names lists the sheet names in tab order.
pub fn (wb &Workbook) sheet_names() []string {
	mut out := []string{cap: wb.sheets.len}
	for s in wb.sheets {
		out << s.name
	}
	return out
}

// active returns the active worksheet.
pub fn (wb &Workbook) active() !&Worksheet {
	return wb.sheet_at(wb.view.active_tab)
}

// set_active makes the named sheet the active tab.
pub fn (mut wb Workbook) set_active(name string) ! {
	i := wb.sheet_index(name)
	if i < 0 {
		return error('openvxl: sheet "${name}" does not exist')
	}
	wb.view.active_tab = i
	for k, mut s in wb.sheets {
		s.view.tab_selected = k == i
	}
}

// create_sheet appends a new empty worksheet and returns it.
pub fn (mut wb Workbook) create_sheet(name string) !&Worksheet {
	validate_sheet_name(name)!
	if wb.sheet_index(name) >= 0 {
		return error('openvxl: a sheet named "${name}" already exists')
	}
	mut ws := &Worksheet{
		name: name
		wb:   wb
	}
	if wb.sheets.len == 0 {
		ws.view.tab_selected = true
	}
	wb.sheets << ws
	return ws
}

// insert_sheet creates a sheet at a given tab position.
pub fn (mut wb Workbook) insert_sheet(index int, name string) !&Worksheet {
	ws := wb.create_sheet(name)!
	wb.move_sheet(name, index)!
	return ws
}

// move_sheet moves a sheet to a new tab position (defined names keep their sheet).
pub fn (mut wb Workbook) move_sheet(name string, new_index int) ! {
	i := wb.sheet_index(name)
	if i < 0 {
		return error('openvxl: sheet "${name}" does not exist')
	}
	mut to := new_index
	if to < 0 {
		to = 0
	}
	if to >= wb.sheets.len {
		to = wb.sheets.len - 1
	}
	if i == to {
		return
	}
	s := wb.sheets[i]
	active := wb.sheets[wb.view.active_tab]
	// sheet scoped names refer to sheet positions: remap them
	mut order := []int{len: wb.sheets.len, init: index}
	order.delete(i)
	order.insert(to, i)
	mut remap := map[int]int{}
	for newpos, oldpos in order {
		remap[oldpos] = newpos
	}
	for mut dn in wb.defined_names {
		if dn.local_sheet >= 0 {
			dn.local_sheet = remap[dn.local_sheet] or { dn.local_sheet }
		}
	}
	wb.sheets.delete(i)
	wb.sheets.insert(to, s)
	for k, sh in wb.sheets {
		if sh == active {
			wb.view.active_tab = k
		}
	}
}

// delete_sheet removes a sheet.  The last remaining sheet cannot be deleted.
pub fn (mut wb Workbook) delete_sheet(name string) ! {
	i := wb.sheet_index(name)
	if i < 0 {
		return error('openvxl: sheet "${name}" does not exist')
	}
	if wb.sheets.len == 1 {
		return error('openvxl: a workbook must keep at least one sheet')
	}
	deleted_name := wb.sheets[i].name
	wb.sheets.delete(i)
	// invalidate references to the deleted sheet
	for mut dn in wb.defined_names {
		dn.value = formula.invalidate_sheet(dn.value, deleted_name)
	}
	for mut s in wb.sheets {
		for _, mut r in s.rows {
			for mut c in r.cells {
				if c.formula != '' {
					c.formula = formula.invalidate_sheet(c.formula, deleted_name)
				}
			}
		}
	}
	// drop / shift sheet scoped defined names
	mut kept := []DefinedName{}
	for dn in wb.defined_names {
		mut d := dn
		if d.local_sheet == i {
			continue
		}
		if d.local_sheet > i {
			d.local_sheet--
		}
		kept << d
	}
	wb.defined_names = kept
	if wb.view.active_tab >= wb.sheets.len {
		wb.view.active_tab = wb.sheets.len - 1
	} else if wb.view.active_tab > i {
		wb.view.active_tab--
	}
	if wb.view.active_tab < 0 {
		wb.view.active_tab = 0
	}
	wb.sheets[wb.view.active_tab].view.tab_selected = true
}

// rename_sheet renames a sheet and rewrites references to it in formulas and
// defined names.
pub fn (mut wb Workbook) rename_sheet(old string, new_name string) ! {
	i := wb.sheet_index(old)
	if i < 0 {
		return error('openvxl: sheet "${old}" does not exist')
	}
	validate_sheet_name(new_name)!
	j := wb.sheet_index(new_name)
	if j >= 0 && j != i {
		return error('openvxl: a sheet named "${new_name}" already exists')
	}
	prev := wb.sheets[i].name
	wb.sheets[i].name = new_name
	if prev == new_name {
		return
	}
	wb.rewrite_sheet_refs(prev, new_name)
}

// copy_sheet duplicates a sheet under a new name and returns the copy.
pub fn (mut wb Workbook) copy_sheet(from string, to string) !&Worksheet {
	src := wb.sheet(from)!
	if src.opaque {
		return error('openvxl: sheet "${from}" cannot be copied (it is not a worksheet)')
	}
	mut dst := wb.create_sheet(to)!
	dst.state = src.state
	dst.view = src.view
	dst.view.tab_selected = false
	dst.props = src.props
	dst.format = src.format
	dst.margins = src.margins
	dst.page_setup = src.page_setup
	dst.print_options = src.print_options
	dst.header_footer = src.header_footer
	dst.protection = src.protection
	dst.cols = src.cols.clone()
	dst.merges = src.merges.clone()
	dst.hyperlinks = src.hyperlinks.clone()
	dst.comments = src.comments.clone()
	dst.validations = src.validations.clone()
	dst.cond_formats = src.cond_formats.clone()
	dst.auto_filter = src.auto_filter
	dst.row_breaks = src.row_breaks.clone()
	dst.col_breaks = src.col_breaks.clone()
	dst.sparklines = src.sparklines.clone()
	dst.pictures = src.pictures.clone()
	dst.charts = src.charts.clone()
	dst.print_area = src.print_area
	dst.print_titles_rows = src.print_titles_rows
	dst.print_titles_cols = src.print_titles_cols
	dst.raw = src.raw.clone()
	for t in src.tables {
		mut nt := t
		nt.name = '${t.name}_${wb.sheets.len}'
		nt.display_name = nt.name
		dst.tables << nt
	}
	for k, r in src.rows {
		mut nr := &Row{
			cells:         r.cells.clone()
			height:        r.height
			custom_height: r.custom_height
			hidden:        r.hidden
			outline_level: r.outline_level
			collapsed:     r.collapsed
			style:         r.style
			custom_format: r.custom_format
			thick_top:     r.thick_top
			thick_bottom:  r.thick_bottom
		}
		dst.rows[k] = nr
	}
	return dst
}

// ---------------------------------------------------------------- styles

// new_style registers a Style and returns its id for use with set_style_id.
pub fn (mut wb Workbook) new_style(st Style) int {
	return wb.styles.register(st)
}

// add_named_style registers a reusable cell style ("Title", "Good", ...) that
// cells can reference through Style.named_style.
pub fn (mut wb Workbook) add_named_style(name string, st Style) ! {
	for ns in wb.styles.named_styles {
		if ns.name == name {
			return error('openvxl: a named style "${name}" already exists')
		}
	}
	mut base := st
	base.named_style = ''
	xf_font := wb.styles.font_id(base.font)
	xf_fill := wb.styles.fill_id(base.fill)
	xf_border := wb.styles.border_id(base.border)
	nf := wb.styles.num_fmt_id(base.num_fmt)
	wb.styles.cell_style_xfs << Xf{
		num_fmt_id:       nf
		font_id:          xf_font
		fill_id:          xf_fill
		border_id:        xf_border
		alignment:        base.alignment
		protection:       base.protection
		has_alignment:    !base.alignment.is_default()
		has_protection:   !base.protection.is_default()
		apply_number_fmt: nf != 0
		apply_font:       true
		apply_fill:       xf_fill != 0
		apply_border:     xf_border != 0
	}
	wb.styles.named_styles << NamedStyle{
		name:   name
		xf_id:  wb.styles.cell_style_xfs.len - 1
		custom: false
	}
}

// ---------------------------------------------------------------- defined names

// set_defined_name creates or replaces a named range.  scope is a sheet
// name for a sheet-scoped name or "" for a workbook-scoped one.
pub fn (mut wb Workbook) set_defined_name(name string, refers_to string, scope string) ! {
	if name.len == 0 {
		return error('openvxl: defined name must not be empty')
	}
	mut local := -1
	if scope != '' {
		local = wb.sheet_index(scope)
		if local < 0 {
			return error('openvxl: sheet "${scope}" does not exist')
		}
	}
	rt := if refers_to.starts_with('=') { refers_to[1..] } else { refers_to }
	for mut dn in wb.defined_names {
		if dn.name == name && dn.local_sheet == local {
			dn.value = rt
			return
		}
	}
	wb.defined_names << DefinedName{
		name:        name
		value:       rt
		local_sheet: local
	}
}

// defined_name returns the formula a name refers to.
pub fn (wb &Workbook) defined_name(name string, scope string) ?string {
	local := if scope == '' { -1 } else { wb.sheet_index(scope) }
	for dn in wb.defined_names {
		if dn.name == name && dn.local_sheet == local {
			return dn.value
		}
	}
	return none
}

// delete_defined_name removes a name.
pub fn (mut wb Workbook) delete_defined_name(name string, scope string) ! {
	local := if scope == '' { -1 } else { wb.sheet_index(scope) }
	for i, dn in wb.defined_names {
		if dn.name == name && dn.local_sheet == local {
			wb.defined_names.delete(i)
			return
		}
	}
	return error('openvxl: defined name "${name}" does not exist')
}

// ---------------------------------------------------------------- excelize style wrappers

// set_cell_value stores a value in sheet!cell (excelize SetCellValue).
pub fn (mut wb Workbook) set_cell_value(sheet string, cell string, v CellValue) ! {
	mut ws := wb.sheet(sheet)!
	ws.set_value(cell, v)!
}

// get_cell_value returns the displayed (formatted) text of sheet!cell.
pub fn (wb &Workbook) get_cell_value(sheet string, cell string) !string {
	ws := wb.sheet(sheet)!
	return ws.display_ref(cell)!
}

// get_cell_raw returns the stored value of sheet!cell.
pub fn (wb &Workbook) get_cell_raw(sheet string, cell string) !CellValue {
	ws := wb.sheet(sheet)!
	return ws.get_value(cell)!
}

pub fn (mut wb Workbook) set_cell_formula(sheet string, cell string, formula_str string) ! {
	mut ws := wb.sheet(sheet)!
	ws.set_formula(cell, formula_str)!
}

pub fn (wb &Workbook) get_cell_formula(sheet string, cell string) !string {
	ws := wb.sheet(sheet)!
	return ws.get_formula(cell)!
}

pub fn (mut wb Workbook) set_cell_style(sheet string, top_left string, bottom_right string, style_id int) ! {
	mut ws := wb.sheet(sheet)!
	rng := if bottom_right == '' || bottom_right == top_left {
		top_left
	} else {
		'${top_left}:${bottom_right}'
	}
	ws.apply_style_id(rng, style_id)!
}

pub fn (mut wb Workbook) merge_cell(sheet string, top_left string, bottom_right string) ! {
	mut ws := wb.sheet(sheet)!
	ws.merge_cells('${top_left}:${bottom_right}')!
}

pub fn (mut wb Workbook) unmerge_cell(sheet string, top_left string, bottom_right string) ! {
	mut ws := wb.sheet(sheet)!
	ws.unmerge_cells('${top_left}:${bottom_right}')!
}

pub fn (mut wb Workbook) set_col_width(sheet string, start_col string, end_col string, width f64) ! {
	mut ws := wb.sheet(sheet)!
	ws.set_col_width('${start_col}:${end_col}', width)!
}

pub fn (mut wb Workbook) set_row_height(sheet string, row int, height f64) ! {
	mut ws := wb.sheet(sheet)!
	ws.set_row_height(row, height)!
}

// get_rows returns the display text of every row of a sheet.
pub fn (wb &Workbook) get_rows(sheet string) ![][]string {
	ws := wb.sheet(sheet)!
	return ws.rows_text()
}

// get_cols returns the display text of every column of a sheet.
pub fn (wb &Workbook) get_cols(sheet string) ![][]string {
	ws := wb.sheet(sheet)!
	mut out := [][]string{}
	for c in 1 .. ws.max_col() + 1 {
		out << ws.col_values(c)
	}
	return out
}

// ---------------------------------------------------------------- misc helpers

// rewrite_sheet_refs updates formulas, defined names, charts, validations,
// conditional formats, sparklines, hyperlinks and print areas after a rename.
fn (mut wb Workbook) rewrite_sheet_refs(old string, new_name string) {
	for mut dn in wb.defined_names {
		dn.value = formula.rename_sheet(dn.value, old, new_name)
	}
	for mut s in wb.sheets {
		for _, mut r in s.rows {
			for mut c in r.cells {
				if c.formula != '' {
					c.formula = formula.rename_sheet(c.formula, old, new_name)
				}
			}
		}
		for mut c in s.charts {
			for mut ser in c.series {
				ser.name = formula.rename_sheet(ser.name, old, new_name)
				ser.categories = formula.rename_sheet(ser.categories, old, new_name)
				ser.values = formula.rename_sheet(ser.values, old, new_name)
				ser.sizes = formula.rename_sheet(ser.sizes, old, new_name)
			}
			for mut cc in c.combo {
				for mut ser in cc.series {
					ser.name = formula.rename_sheet(ser.name, old, new_name)
					ser.categories = formula.rename_sheet(ser.categories, old, new_name)
					ser.values = formula.rename_sheet(ser.values, old, new_name)
					ser.sizes = formula.rename_sheet(ser.sizes, old, new_name)
				}
			}
		}
		for mut dv in s.validations {
			dv.formula1 = formula.rename_sheet(dv.formula1, old, new_name)
			dv.formula2 = formula.rename_sheet(dv.formula2, old, new_name)
		}
		for mut cf in s.cond_formats {
			for mut rule in cf.rules {
				for idx, f in rule.formulas {
					rule.formulas[idx] = formula.rename_sheet(f, old, new_name)
				}
			}
		}
		for mut sg in s.sparklines {
			for mut sp in sg.sparklines {
				sp.range = formula.rename_sheet(sp.range, old, new_name)
			}
		}
		for mut hl in s.hyperlinks {
			if hl.location != '' {
				hl.location = formula.rename_sheet(hl.location, old, new_name)
			}
		}
		s.print_area = formula.rename_sheet(s.print_area, old, new_name)
	}
}
