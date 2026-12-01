module openvxl

import os
import openvxl.coord

// ---------------------------------------------------------------- hyperlinks

// set_hyperlink links a cell to a URL ("https://...", "mailto:...", a file
// path) or, when internal is true, to a location in the workbook
// ("Sheet2!A1").  display and tooltip are optional.
pub fn (mut ws Worksheet) set_hyperlink(ref string, target string, internal bool, display string, tooltip string) ! {
	r := coord.parse_range(ref)!
	norm := r.str()
	if !internal && target.len > 2079 {
		return error('openvxl: hyperlink target is longer than 2079 characters')
	}
	mut h := Hyperlink{
		ref:     norm
		display: display
		tooltip: tooltip
	}
	if internal {
		h.location = target
	} else {
		h.target = target
	}
	for i, ex in ws.hyperlinks {
		if ex.ref == norm {
			ws.hyperlinks[i] = h
			return
		}
	}
	ws.hyperlinks << h
}

// hyperlink returns the link attached to a cell, if any.
pub fn (ws &Worksheet) hyperlink(ref string) ?Hyperlink {
	c := coord.parse_cell_ref(ref) or { return none }
	for h in ws.hyperlinks {
		r := coord.parse_range(h.ref) or { continue }
		if r.contains(c.col, c.row) {
			return h
		}
	}
	return none
}

// remove_hyperlink deletes the link on a cell/range.
pub fn (mut ws Worksheet) remove_hyperlink(ref string) ! {
	norm := coord.parse_range(ref)!.str()
	for i, h in ws.hyperlinks {
		if h.ref == norm {
			ws.hyperlinks.delete(i)
			return
		}
	}
}

// ---------------------------------------------------------------- comments

// add_comment attaches a note to a cell (replacing an existing one).
pub fn (mut ws Worksheet) add_comment(ref string, author string, text string) ! {
	c := coord.parse_cell_ref(ref)!
	norm := coord.cell_name(c.col, c.row)
	cm := Comment{
		ref:    norm
		author: author
		text:   text
	}
	for i, ex in ws.comments {
		if ex.ref == norm {
			ws.comments[i] = cm
			return
		}
	}
	ws.comments << cm
}

// add_rich_comment attaches a note made of formatted runs.
pub fn (mut ws Worksheet) add_rich_comment(ref string, author string, runs []RichRun) ! {
	ws.add_comment(ref, author, '')!
	c := coord.parse_cell_ref(ref)!
	norm := coord.cell_name(c.col, c.row)
	for i, ex in ws.comments {
		if ex.ref == norm {
			ws.comments[i].rich = RichText{
				runs: runs
			}
			ws.comments[i].has_rich = true
			ws.comments[i].text = ws.comments[i].rich.plain()
		}
	}
}

// comment returns the note on a cell, if any.
pub fn (ws &Worksheet) comment(ref string) ?Comment {
	c := coord.parse_cell_ref(ref) or { return none }
	norm := coord.cell_name(c.col, c.row)
	for cm in ws.comments {
		if cm.ref == norm {
			return cm
		}
	}
	return none
}

// remove_comment deletes the note on a cell.
pub fn (mut ws Worksheet) remove_comment(ref string) ! {
	c := coord.parse_cell_ref(ref)!
	norm := coord.cell_name(c.col, c.row)
	for i, cm in ws.comments {
		if cm.ref == norm {
			ws.comments.delete(i)
			return
		}
	}
}

// ---------------------------------------------------------------- data validation

// add_data_validation attaches a validation rule to a range.
pub fn (mut ws Worksheet) add_data_validation(dv DataValidation) ! {
	if dv.sqref == '' {
		return error('openvxl: data validation needs a range')
	}
	coord.parse_multi_range(dv.sqref)!
	if dv.typ == 'list' && dv.formula1 == '' {
		return error('openvxl: a list validation needs formula1 (items or a range)')
	}
	if dv.typ == 'list' && dv.formula1.starts_with('"') && dv.formula1.len > 257 {
		return error('openvxl: a literal drop-down list is limited to 255 characters; reference a range instead')
	}
	ws.validations << dv
}

// remove_data_validation deletes the rules whose range equals sqref.
pub fn (mut ws Worksheet) remove_data_validation(sqref string) {
	mut kept := []DataValidation{}
	for dv in ws.validations {
		if dv.sqref != sqref {
			kept << dv
		}
	}
	ws.validations = kept
}

// ---------------------------------------------------------------- conditional formatting

// add_conditional_format applies rules to a range.  Rules built with the
// cf_* helpers carry their own Style, converted to a dxf when saving.
pub fn (mut ws Worksheet) add_conditional_format(sqref string, rules []CfRule) ! {
	coord.parse_multi_range(sqref)!
	ws.cond_formats << ConditionalFormat{
		sqref: sqref
		rules: rules
	}
}

// cf_cell_is highlights cells by comparing their value (operator: between,
// notBetween, equal, notEqual, greaterThan, lessThan, greaterThanOrEqual, lessThanOrEqual).
pub fn cf_cell_is(operator string, formulas []string, style Style) CfRule {
	return CfRule{
		typ:       'cellIs'
		operator:  operator
		formulas:  formulas
		style:     style
		has_style: true
	}
}

// cf_expression highlights cells for which a formula is true.
pub fn cf_expression(formula string, style Style) CfRule {
	return CfRule{
		typ:       'expression'
		formulas:  [formula]
		style:     style
		has_style: true
	}
}

// cf_contains_text highlights cells containing text.
pub fn cf_contains_text(text string, first_cell string, style Style) CfRule {
	return CfRule{
		typ:       'containsText'
		operator:  'containsText'
		text:      text
		formulas:  ['NOT(ISERROR(SEARCH("${text}",${first_cell})))']
		style:     style
		has_style: true
	}
}

// cf_top10 highlights the top/bottom N items (or percent).
pub fn cf_top10(rank int, percent bool, bottom bool, style Style) CfRule {
	return CfRule{
		typ:       'top10'
		rank:      rank
		percent:   percent
		bottom:    bottom
		style:     style
		has_style: true
	}
}

// cf_above_average highlights values above (or below) the average.
pub fn cf_above_average(above bool, style Style) CfRule {
	return CfRule{
		typ:           'aboveAverage'
		above_average: above
		style:         style
		has_style:     true
	}
}

// cf_duplicate_values highlights duplicates (or uniques when unique is true).
pub fn cf_duplicate_values(unique bool, style Style) CfRule {
	return CfRule{
		typ:       if unique { 'uniqueValues' } else { 'duplicateValues' }
		style:     style
		has_style: true
	}
}

// cf_color_scale builds a 2- or 3-colour scale ("min","percentile 50","max").
pub fn cf_color_scale(colors []string) CfRule {
	mut cs := ColorScale{}
	if colors.len == 2 {
		cs.values = [CfValue{'min', ''}, CfValue{'max', ''}]
	} else {
		cs.values = [CfValue{'min', ''}, CfValue{'percentile', '50'},
			CfValue{'max', ''}]
	}
	for c in colors {
		cs.colors << rgb(c)
	}
	return CfRule{
		typ:         'colorScale'
		color_scale: cs
	}
}

// cf_data_bar builds a data bar of the given colour.
pub fn cf_data_bar(color string) CfRule {
	return CfRule{
		typ:      'dataBar'
		data_bar: DataBar{
			min:   CfValue{'min', ''}
			max:   CfValue{'max', ''}
			color: rgb(color)
		}
	}
}

// cf_icon_set builds an icon set ("3Arrows", "3TrafficLights1", "5Rating", ...).
pub fn cf_icon_set(name string) CfRule {
	n := name[0..1].int()
	mut values := []CfValue{}
	for i in 0 .. n {
		values << CfValue{'percent', '${i * 100 / n}'}
	}
	return CfRule{
		typ:      'iconSet'
		icon_set: IconSet{
			name:   name
			values: values
		}
	}
}

// ---------------------------------------------------------------- tables & filters

// add_table turns a range into an Excel table (ListObject).  The header
// cells of the first row become the column names.
pub fn (mut ws Worksheet) add_table(t Table) ! {
	r := coord.parse_range(t.ref)!
	if r.rows() < 1 || r.cols() < 1 {
		return error('openvxl: invalid table range ${t.ref}')
	}
	mut name := t.name
	if name == '' {
		name = 'Table${ws.wb.table_count() + 1}'
	}
	if name.contains(' ') {
		return error('openvxl: table name "${name}" must not contain spaces')
	}
	if ws.wb.table_exists(name) {
		return error('openvxl: a table named "${name}" already exists')
	}
	mut nt := t
	nt.name = name
	nt.display_name = if t.display_name == '' { name } else { t.display_name }
	nt.ref = r.str()
	ws.tables << nt
}

fn (wb &Workbook) table_count() int {
	mut n := 0
	for s in wb.sheets {
		n += s.tables.len
	}
	return n
}

fn (wb &Workbook) table_exists(name string) bool {
	for s in wb.sheets {
		for t in s.tables {
			if t.name.to_lower() == name.to_lower() {
				return true
			}
		}
	}
	return false
}

// set_auto_filter shows filter drop-downs on a range ("A1:D100"); "" removes it.
pub fn (mut ws Worksheet) set_auto_filter(ref string) ! {
	if ref == '' {
		ws.auto_filter = AutoFilter{}
		return
	}
	r := coord.parse_range(ref)!
	ws.auto_filter = AutoFilter{
		ref: r.str()
	}
}

// ---------------------------------------------------------------- protection

// protect locks the sheet (optionally with a password) with the given permissions.
pub fn (mut ws Worksheet) protect(password string, perms SheetProtection) {
	mut p := perms
	p.enabled = true
	if password != '' {
		p.password = hash_password(password)
	}
	ws.protection = p
}

// protect_sha512 locks the sheet using Office 2013+ SHA-512 salted password
// hashing (100,000 spins) instead of the legacy 16-bit XOR hash.
pub fn (mut ws Worksheet) protect_sha512(password string, perms SheetProtection) ! {
	mut p := perms
	p.enabled = true
	p.password = ''
	if password != '' {
		h, s := hash_password_sha512(password, 100000)!
		p.algorithm_name = 'SHA-512'
		p.hash_value = h
		p.salt_value = s
		p.spin_count = 100000
	}
	ws.protection = p
}

// verify_password checks whether `password` matches the sheet's protection password.
pub fn (ws &Worksheet) verify_password(password string) bool {
	p := ws.protection
	if !p.enabled {
		return true
	}
	return verify_protection_password(password, p.password, p.algorithm_name, p.hash_value,
		p.salt_value, p.spin_count)
}

// unprotect removes sheet protection.
pub fn (mut ws Worksheet) unprotect() {
	ws.protection = SheetProtection{}
}

// protect_structure locks the workbook structure (no adding/removing/renaming sheets).
pub fn (mut wb Workbook) protect_structure(password string) {
	wb.protection.lock_structure = true
	if password != '' {
		wb.protection.password = hash_password(password)
	}
}

// protect_structure_sha512 locks workbook structure with modern SHA-512 hashing.
pub fn (mut wb Workbook) protect_structure_sha512(password string) ! {
	wb.protection.lock_structure = true
	wb.protection.password = ''
	if password != '' {
		h, s := hash_password_sha512(password, 100000)!
		wb.protection.algorithm_name = 'SHA-512'
		wb.protection.hash_value = h
		wb.protection.salt_value = s
		wb.protection.spin_count = 100000
	}
}

// verify_structure_password checks whether `password` matches the workbook's structure password.
pub fn (wb &Workbook) verify_structure_password(password string) bool {
	p := wb.protection
	if !p.lock_structure && !p.lock_windows && !p.lock_revision {
		return true
	}
	return verify_protection_password(password, p.password, p.algorithm_name, p.hash_value,
		p.salt_value, p.spin_count)
}

// ---------------------------------------------------------------- page setup

// set_page_setup configures printing: orientation "portrait"/"landscape",
// paper size id (9 = A4, 1 = Letter), scale in percent, or fit to pages.
pub fn (mut ws Worksheet) set_page_setup(orientation string, paper_size int, scale int) {
	ws.page_setup.orientation = orientation
	ws.page_setup.paper_size = paper_size
	ws.page_setup.scale = scale
	ws.page_setup.has = true
}

// fit_to_pages scales the printout to a number of pages wide/tall (0 = automatic).
pub fn (mut ws Worksheet) fit_to_pages(wide int, tall int) {
	ws.props.fit_to_page = true
	ws.page_setup.fit_to_width = wide
	ws.page_setup.fit_to_height = tall
	ws.page_setup.has = true
}

// set_print_area limits printing to a range ("A1:H40"); "" clears it.
pub fn (mut ws Worksheet) set_print_area(area string) {
	ws.print_area = area
}

// set_print_titles repeats rows ("1:2") and/or columns ("A:B") on every page.
pub fn (mut ws Worksheet) set_print_titles(rows string, cols string) {
	ws.print_titles_rows = rows
	ws.print_titles_cols = cols
}

// set_header_footer sets the odd-page header and footer (codes such as
// "&C&P of &N" are Excel header/footer codes).
pub fn (mut ws Worksheet) set_header_footer(header string, footer string) {
	ws.header_footer.odd_header = header
	ws.header_footer.odd_footer = footer
}

// add_row_break inserts a manual page break after a row.
pub fn (mut ws Worksheet) add_row_break(after_row int) {
	ws.row_breaks << PageBreak{
		id:  after_row
		max: coord.max_cols - 1
	}
}

// add_col_break inserts a manual page break after a column.
pub fn (mut ws Worksheet) add_col_break(after_col int) {
	ws.col_breaks << PageBreak{
		id:  after_col
		max: coord.max_rows - 1
	}
}

// ---------------------------------------------------------------- view

pub fn (mut ws Worksheet) set_zoom(percent int) ! {
	if percent < 10 || percent > 400 {
		return error('openvxl: zoom must be between 10 and 400')
	}
	ws.view.zoom_scale = percent
}

pub fn (mut ws Worksheet) show_gridlines(show bool) {
	ws.view.show_grid_lines = show
}

// set_tab_color colours the sheet tab ("FF0000").
pub fn (mut ws Worksheet) set_tab_color(hex string) {
	ws.props.tab_color = rgb(hex)
}

pub fn (mut ws Worksheet) set_state(state SheetState) {
	ws.state = state
}

// ---------------------------------------------------------------- document properties

// set_doc_props replaces the document properties.
pub fn (mut wb Workbook) set_doc_props(p DocProps) {
	wb.props = p
}

// set_custom_property adds or replaces a custom document property.
pub fn (mut wb Workbook) set_custom_property(name string, v CellValue) {
	for i, cp in wb.custom_props {
		if cp.name == name {
			wb.custom_props[i].value = v
			return
		}
	}
	wb.custom_props << CustomProp{
		name:  name
		value: v
	}
}

// ---------------------------------------------------------------- tables / background / errors / protected ranges

// delete_table removes a table by name.
pub fn (mut ws Worksheet) delete_table(name string) ! {
	lo := name.to_lower()
	for i, t in ws.tables {
		if t.name.to_lower() == lo || t.display_name.to_lower() == lo {
			ws.tables.delete(i)
			return
		}
	}
	return error('openvxl: table "${name}" does not exist on sheet "${ws.name}"')
}

// set_background sets a tiled background image on the worksheet (from raw bytes).
pub fn (mut ws Worksheet) set_background(data []u8) ! {
	if data.len == 0 {
		ws.background_data = []
		ws.background_ext = ''
		return
	}
	info := image_info(data)!
	ws.background_data = data.clone()
	ws.background_ext = if info.ext == 'jpg' { 'jpeg' } else { info.ext }
}

// set_background_file loads an image file and sets it as the worksheet background.
pub fn (mut ws Worksheet) set_background_file(path string) ! {
	data := os.read_bytes(path) or { return error('openvxl: cannot read ${path}: ${err}') }
	ws.set_background(data)!
}

// add_ignored_error suppresses Excel's green error-indicator triangles on a range.
pub fn (mut ws Worksheet) add_ignored_error(ie IgnoredError) ! {
	if ie.sqref == '' {
		return error('openvxl: ignored error needs a cell or range (sqref)')
	}
	coord.parse_multi_range(ie.sqref)!
	ws.ignored_errors << ie
}

// add_protected_range registers an editable range ("Allow Users to Edit Ranges")
// on a protected sheet.  If password is provided and not already a 4-hex hash,
// it is hashed automatically.
pub fn (mut ws Worksheet) add_protected_range(pr ProtectedRange) ! {
	if pr.name == '' || pr.sqref == '' {
		return error('openvxl: protected range needs both name and sqref')
	}
	coord.parse_multi_range(pr.sqref)!
	mut copy := pr
	if copy.password != '' {
		copy.password = hash_password(copy.password)
	}
	ws.protected_ranges << copy
}
