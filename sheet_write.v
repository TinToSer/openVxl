module openvxl

import strings
import time
import openvxl.xml
import openvxl.xdate
import openvxl.coord

// SheetLinks carries the relationship ids a worksheet needs in its XML.
struct SheetLinks {
mut:
	drawing_rid    string
	legacy_rid     string
	bg_rid         string
	table_rids     []string
	hyperlink_rids map[int]string // index into ws.hyperlinks
}

fn bool01(b bool) string {
	return if b { '1' } else { '0' }
}

// legacy 16-bit sheet password hash (ECMA-376 part 4, 14.7.1)
pub fn hash_password(password string) string {
	mut h := u32(0)
	runes := password.runes()
	for i, ch in runes {
		idx := i + 1
		mut v := u32(ch) << u32(idx)
		rotated := v >> 15
		v &= 0x7fff
		h ^= (v | rotated)
	}
	h ^= u32(runes.len)
	h ^= 0xCE4B
	return '${h:04X}'
}

fn write_sheet_pr(ws &Worksheet) string {
	p := ws.props
	has_outline := !p.summary_below || !p.summary_right || p.apply_styles || !p.show_outline_symbols
	has_ps := p.fit_to_page || !p.auto_page_breaks
	if !p.tab_color.is_set() && p.code_name == '' && !p.filter_mode && !has_outline && !has_ps {
		return ''
	}
	mut w := xml.new_writer()
	mut a := []string{}
	if p.code_name != '' {
		a << ['codeName', p.code_name]
	}
	if p.filter_mode {
		a << ['filterMode', '1']
	}
	w.start('sheetPr', ...a)
	write_color(mut w, 'tabColor', p.tab_color)
	if has_outline {
		mut o := []string{}
		if !p.summary_below {
			o << ['summaryBelow', '0']
		}
		if !p.summary_right {
			o << ['summaryRight', '0']
		}
		if p.apply_styles {
			o << ['applyStyles', '1']
		}
		if !p.show_outline_symbols {
			o << ['showOutlineSymbols', '0']
		}
		w.empty('outlinePr', ...o)
	}
	if has_ps {
		mut o := []string{}
		if p.fit_to_page {
			o << ['fitToPage', '1']
		}
		if !p.auto_page_breaks {
			o << ['autoPageBreaks', '0']
		}
		w.empty('pageSetUpPr', ...o)
	}
	return w.str()
}

fn write_sheet_views(ws &Worksheet, selected bool) string {
	v := ws.view
	mut a := []string{}
	if !v.show_formulas {
	} else {
		a << ['showFormulas', '1']
	}
	if !v.show_grid_lines {
		a << ['showGridLines', '0']
	}
	if !v.show_row_col_headers {
		a << ['showRowColHeaders', '0']
	}
	if !v.show_zeros {
		a << ['showZeros', '0']
	}
	if v.right_to_left {
		a << ['rightToLeft', '1']
	}
	if selected {
		a << ['tabSelected', '1']
	}
	if !v.show_ruler {
		a << ['showRuler', '0']
	}
	if !v.show_outline_symbols {
		a << ['showOutlineSymbols', '0']
	}
	if v.view != '' && v.view != 'normal' {
		a << ['view', v.view]
	}
	if v.top_left_cell != '' {
		a << ['topLeftCell', v.top_left_cell]
	}
	if v.zoom_scale != 100 && v.zoom_scale > 0 {
		a << ['zoomScale', '${v.zoom_scale}']
	}
	if v.zoom_scale_normal > 0 {
		a << ['zoomScaleNormal', '${v.zoom_scale_normal}']
	} else if v.zoom_scale != 100 && v.zoom_scale > 0 {
		a << ['zoomScaleNormal', '${v.zoom_scale}']
	}
	a << ['workbookViewId', '0']
	mut w := xml.new_writer()
	w.start('sheetViews')
	w.start('sheetView', ...a)
	if v.has_pane {
		p := v.pane
		mut pa := []string{}
		if p.x_split != 0 {
			pa << ['xSplit', num_to_str(p.x_split)]
		}
		if p.y_split != 0 {
			pa << ['ySplit', num_to_str(p.y_split)]
		}
		if p.top_left_cell != '' {
			pa << ['topLeftCell', p.top_left_cell]
		}
		if p.active_pane != '' {
			pa << ['activePane', p.active_pane]
		}
		if p.state != '' {
			pa << ['state', p.state]
		}
		w.empty('pane', ...pa)
	}
	for s in v.selections {
		mut sa := []string{}
		if s.pane != '' {
			sa << ['pane', s.pane]
		}
		if s.active_cell != '' {
			sa << ['activeCell', s.active_cell]
		}
		if s.active_cell_id > 0 {
			sa << ['activeCellId', '${s.active_cell_id}']
		}
		if s.sqref != '' {
			sa << ['sqref', s.sqref]
		}
		w.empty('selection', ...sa)
	}
	return w.str()
}

fn write_sheet_format(ws &Worksheet) string {
	f := ws.format
	mut a := []string{}
	if f.base_col_width > 0 {
		a << ['baseColWidth', '${f.base_col_width}']
	}
	if f.default_col_width > 0 {
		a << ['defaultColWidth', num_to_str(f.default_col_width)]
	}
	a << ['defaultRowHeight', if f.default_row_height > 0 {
		num_to_str(f.default_row_height)
	} else {
		'15'
	}]
	if f.custom_height {
		a << ['customHeight', '1']
	}
	if f.zero_height {
		a << ['zeroHeight', '1']
	}
	if f.thick_top {
		a << ['thickTop', '1']
	}
	if f.thick_bottom {
		a << ['thickBottom', '1']
	}
	if f.outline_level_row > 0 {
		a << ['outlineLevelRow', '${f.outline_level_row}']
	}
	if f.outline_level_col > 0 {
		a << ['outlineLevelCol', '${f.outline_level_col}']
	}
	mut w := xml.new_writer()
	w.empty('sheetFormatPr', ...a)
	return w.str()
}

fn write_cols(ws &Worksheet) string {
	if ws.cols.len == 0 {
		return ''
	}
	mut merged := []ColDim{}
	for cd in ws.cols {
		if merged.len > 0 {
			last := merged[merged.len - 1]
			if last.max + 1 == cd.min && last.same_format(cd) {
				merged[merged.len - 1].max = cd.max
				continue
			}
		}
		merged << cd
	}
	mut w := xml.new_writer()
	w.start('cols')
	for cd in merged {
		mut a := ['min', '${cd.min}', 'max', '${cd.max}']
		width := if cd.width > 0 { cd.width } else { 9.140625 }
		a << ['width', num_to_str(width)]
		if cd.style > 0 {
			a << ['style', '${cd.style}']
		}
		if cd.hidden {
			a << ['hidden', '1']
		}
		if cd.best_fit {
			a << ['bestFit', '1']
		}
		if cd.custom_width {
			a << ['customWidth', '1']
		}
		if cd.outline_level > 0 {
			a << ['outlineLevel', '${cd.outline_level}']
		}
		if cd.collapsed {
			a << ['collapsed', '1']
		}
		w.empty('col', ...a)
	}
	return w.str()
}

// write_sheet_data serialises <sheetData>.
fn write_sheet_data(ws &Worksheet, mut sst SharedStrings, epoch xdate.Epoch) string {
	rows := ws.sorted_rows()
	max_c := ws.max_col()
	mut names := []string{len: max_c + 2}
	for i in 1 .. max_c + 1 {
		names[i] = coord.col_name(i)
	}
	mut sb := strings.new_builder(1024 + rows.len * 64)
	sb.write_string('<sheetData>')
	for rn in rows {
		r := ws.rows[rn] or { continue }
		has_attrs := r.height > 0 || r.hidden || r.outline_level > 0 || r.collapsed || r.style > 0
			|| r.custom_format || r.thick_top || r.thick_bottom
		if r.cells.len == 0 && !has_attrs {
			continue
		}
		sb.write_string('<row r="')
		sb.write_string(rn.str())
		sb.write_u8(`"`)
		if r.style > 0 || r.custom_format {
			sb.write_string(' s="${r.style}" customFormat="1"')
		}
		if r.height > 0 {
			sb.write_string(' ht="${num_to_str(r.height)}"')
			if r.custom_height {
				sb.write_string(' customHeight="1"')
			}
		}
		if r.hidden {
			sb.write_string(' hidden="1"')
		}
		if r.outline_level > 0 {
			sb.write_string(' outlineLevel="${r.outline_level}"')
		}
		if r.collapsed {
			sb.write_string(' collapsed="1"')
		}
		if r.thick_top {
			sb.write_string(' thickTop="1"')
		}
		if r.thick_bottom {
			sb.write_string(' thickBot="1"')
		}
		if r.cells.len == 0 {
			sb.write_string('/>')
			continue
		}
		sb.write_u8(`>`)
		for c in r.cells {
			write_cell(mut sb, rn, c, names, mut sst, epoch, false)
		}
		sb.write_string('</row>')
	}
	sb.write_string('</sheetData>')
	return sb.str()
}

fn write_cell(mut sb strings.Builder, row int, c &Cell, names []string, mut sst SharedStrings, epoch xdate.Epoch, inline bool) {
	sb.write_string('<c r="')
	sb.write_string(names[c.col])
	sb.write_string(row.str())
	sb.write_u8(`"`)
	if c.style > 0 {
		sb.write_string(' s="')
		sb.write_string(c.style.str())
		sb.write_u8(`"`)
	}
	has_f := c.formula != ''
	// inline strings keep streamed sheets independent of the shared string table
	if inline && !has_f {
		mut done := false
		match c.value {
			string {
				sb.write_string(' t="inlineStr"><is>')
				write_t(mut sb, c.value)
				sb.write_string('</is></c>')
				done = true
			}
			RichText {
				sb.write_string(' t="inlineStr"><is>')
				for run in c.value.runs {
					write_rich_run(mut sb, run)
				}
				sb.write_string('</is></c>')
				done = true
			}
			else {}
		}

		if done {
			return
		}
	}
	// value and type
	mut t := ''
	mut v := ''
	match c.value {
		Empty {}
		string {
			if has_f {
				t = 'str'
				v = xml.escape_text(c.value)
			} else {
				t = 's'
				v = sst.add(c.value).str()
			}
		}
		int {
			v = c.value.str()
		}
		i64 {
			v = c.value.str()
		}
		f64 {
			v = num_to_str(c.value)
		}
		bool {
			t = 'b'
			v = if c.value { '1' } else { '0' }
		}
		CellError {
			t = 'e'
			v = c.value.str()
		}
		xdate.DateTime {
			v = num_to_str(xdate.to_serial(c.value, epoch))
		}
		time.Time {
			v = num_to_str(xdate.to_serial(xdate.from_time(c.value), epoch))
		}
		RichText {
			if has_f {
				t = 'str'
				v = xml.escape_text(c.value.plain())
			} else {
				t = 's'
				v = sst.add_rich(c.value).str()
			}
		}
	}

	if t != '' {
		sb.write_string(' t="')
		sb.write_string(t)
		sb.write_u8(`"`)
	}
	if !has_f && v == '' {
		sb.write_string('/>')
		return
	}
	sb.write_u8(`>`)
	if has_f {
		sb.write_string('<f')
		match c.fkind {
			.array {
				sb.write_string(' t="array" ref="')
				sb.write_string(c.fref)
				sb.write_u8(`"`)
			}
			.data_table {
				sb.write_string(' t="dataTable"')
				if c.fref != '' {
					sb.write_string(' ref="')
					sb.write_string(c.fref)
					sb.write_u8(`"`)
				}
			}
			else {}
		}

		mut i := 0
		for i + 1 < c.fattrs.len {
			sb.write_u8(` `)
			sb.write_string(c.fattrs[i])
			sb.write_string('="')
			sb.write_string(xml.escape_attr(c.fattrs[i + 1]))
			sb.write_u8(`"`)
			i += 2
		}
		if c.formula == ' ' {
			sb.write_string('/>')
		} else {
			sb.write_u8(`>`)
			sb.write_string(xml.escape_text(c.formula))
			sb.write_string('</f>')
		}
	}
	if v != '' {
		sb.write_string('<v>')
		sb.write_string(v)
		sb.write_string('</v>')
	}
	sb.write_string('</c>')
}

fn write_sheet_protection(p SheetProtection) string {
	if !p.enabled {
		return ''
	}
	mut a := ['sheet', '1']
	if p.objects {
		a << ['objects', '1']
	}
	if p.scenarios {
		a << ['scenarios', '1']
	}
	// permission attributes: format*/insert*/delete*/sort/autoFilter/pivotTables default to
	// "locked" (1); write 0 where the permission is granted.
	if p.format_cells {
		a << ['formatCells', '0']
	}
	if p.format_columns {
		a << ['formatColumns', '0']
	}
	if p.format_rows {
		a << ['formatRows', '0']
	}
	if p.insert_columns {
		a << ['insertColumns', '0']
	}
	if p.insert_rows {
		a << ['insertRows', '0']
	}
	if p.insert_hyperlinks {
		a << ['insertHyperlinks', '0']
	}
	if p.delete_columns {
		a << ['deleteColumns', '0']
	}
	if p.delete_rows {
		a << ['deleteRows', '0']
	}
	if !p.select_locked_cells {
		a << ['selectLockedCells', '1']
	}
	if p.sort {
		a << ['sort', '0']
	}
	if p.auto_filter {
		a << ['autoFilter', '0']
	}
	if p.pivot_tables {
		a << ['pivotTables', '0']
	}
	if !p.select_unlocked_cells {
		a << ['selectUnlockedCells', '1']
	}
	if p.password != '' {
		a << ['password', p.password]
	}
	if p.hash_value != '' {
		a << ['algorithmName', p.algorithm_name]
		a << ['hashValue', p.hash_value]
		a << ['saltValue', p.salt_value]
		a << ['spinCount', '${p.spin_count}']
	}
	mut w := xml.new_writer()
	w.empty('sheetProtection', ...a)
	return w.str()
}

fn write_auto_filter(af AutoFilter) string {
	if af.ref == '' {
		return ''
	}
	mut w := xml.new_writer()
	if af.columns.len == 0 {
		w.empty('autoFilter', 'ref', af.ref)
		return w.str()
	}
	w.start('autoFilter', 'ref', af.ref)
	for fc in af.columns {
		w.start('filterColumn', 'colId', '${fc.col_id}')
		if fc.top10 {
			mut a := ['val', num_to_str(fc.top10_value)]
			if fc.top10_bottom {
				a << ['top', '0']
			}
			if fc.top10_percent {
				a << ['percent', '1']
			}
			w.empty('top10', ...a)
		} else if fc.custom_op1 != '' {
			w.start('customFilters', ...if fc.custom_and { ['and', '1'] } else { []string{} })
			w.empty('customFilter', 'operator', fc.custom_op1, 'val', fc.custom_val1)
			if fc.custom_op2 != '' {
				w.empty('customFilter', 'operator', fc.custom_op2, 'val', fc.custom_val2)
			}
			w.end()
		} else {
			w.start('filters', ...if fc.include_blank { ['blank', '1'] } else { []string{} })
			for v in fc.values {
				w.empty('filter', 'val', v)
			}
			w.end()
		}
		w.end()
	}
	return w.str()
}

fn write_merges(ws &Worksheet) string {
	if ws.merges.len == 0 {
		return ''
	}
	mut w := xml.new_writer()
	w.start('mergeCells', 'count', '${ws.merges.len}')
	for m in ws.merges {
		w.empty('mergeCell', 'ref', m.str())
	}
	return w.str()
}

fn write_cf_value(mut w xml.Writer, v CfValue) {
	if v.value != '' {
		w.empty('cfvo', 'type', v.typ, 'val', v.value)
	} else {
		w.empty('cfvo', 'type', v.typ)
	}
}

fn write_cond_formats(mut wb Workbook, mut ws Worksheet) string {
	if ws.cond_formats.len == 0 {
		return ''
	}
	mut w := xml.new_writer()
	mut prio := 1
	for i in 0 .. ws.cond_formats.len {
		w.start('conditionalFormatting', 'sqref', ws.cond_formats[i].sqref)
		for j in 0 .. ws.cond_formats[i].rules.len {
			mut rule := ws.cond_formats[i].rules[j]
			if rule.has_style && !rule.has_dxf {
				rule.dxf_id = wb.styles.dxf_id(rule.style.to_dxf())
				rule.has_dxf = true
				ws.cond_formats[i].rules[j] = rule
			}
			if rule.priority <= 0 {
				rule.priority = prio
			}
			prio = if rule.priority >= prio { rule.priority + 1 } else { prio + 1 }
			mut a := ['type', rule.typ, 'priority', '${rule.priority}']
			if rule.has_dxf && rule.typ !in ['colorScale', 'dataBar', 'iconSet'] {
				a << ['dxfId', '${rule.dxf_id}']
			}
			if rule.stop_if_true {
				a << ['stopIfTrue', '1']
			}
			match rule.typ {
				'aboveAverage' {
					if !rule.above_average {
						a << ['aboveAverage', '0']
					}
					if rule.equal_average {
						a << ['equalAverage', '1']
					}
					if rule.std_dev > 0 {
						a << ['stdDev', '${rule.std_dev}']
					}
				}
				'top10' {
					a << ['rank', '${rule.rank}']
					if rule.percent {
						a << ['percent', '1']
					}
					if rule.bottom {
						a << ['bottom', '1']
					}
				}
				'timePeriod' {
					a << ['timePeriod', rule.time_period]
				}
				'containsText', 'notContainsText', 'beginsWith', 'endsWith' {
					a << ['operator', rule.operator]
					a << ['text', rule.text]
				}
				else {
					if rule.operator != '' {
						a << ['operator', rule.operator]
					}
				}
			}

			w.start('cfRule', ...a)
			match rule.typ {
				'colorScale' {
					w.start('colorScale')
					for v in rule.color_scale.values {
						write_cf_value(mut w, v)
					}
					for c in rule.color_scale.colors {
						write_color(mut w, 'color', c)
					}
					w.end()
				}
				'dataBar' {
					mut da := []string{}
					if !rule.data_bar.show_value {
						da << ['showValue', '0']
					}
					da << ['minLength', '${rule.data_bar.min_length}', 'maxLength',
						'${rule.data_bar.max_length}']
					w.start('dataBar', ...da)
					write_cf_value(mut w, rule.data_bar.min)
					write_cf_value(mut w, rule.data_bar.max)
					write_color(mut w, 'color', rule.data_bar.color)
					w.end()
				}
				'iconSet' {
					mut ia := ['iconSet', rule.icon_set.name]
					if !rule.icon_set.show_value {
						ia << ['showValue', '0']
					}
					if rule.icon_set.reverse {
						ia << ['reverse', '1']
					}
					if !rule.icon_set.percent {
						ia << ['percent', '0']
					}
					w.start('iconSet', ...ia)
					for v in rule.icon_set.values {
						write_cf_value(mut w, v)
					}
					w.end()
				}
				else {
					for f in rule.formulas {
						w.elem('formula', f)
					}
				}
			}

			w.end()
		}
		w.end()
	}
	return w.str()
}

fn write_data_validations(ws &Worksheet) string {
	if ws.validations.len == 0 {
		return ''
	}
	mut w := xml.new_writer()
	w.start('dataValidations', 'count', '${ws.validations.len}')
	for dv in ws.validations {
		mut a := []string{}
		if dv.typ != '' && dv.typ != 'none' {
			a << ['type', dv.typ]
		}
		if dv.error_style != '' && dv.error_style != 'stop' {
			a << ['errorStyle', dv.error_style]
		}
		if dv.operator != '' && dv.operator != 'between' {
			a << ['operator', dv.operator]
		}
		if dv.allow_blank {
			a << ['allowBlank', '1']
		}
		if !dv.show_dropdown {
			a << ['showDropDown', '1']
		}
		if dv.show_input {
			a << ['showInputMessage', '1']
		}
		if dv.show_error {
			a << ['showErrorMessage', '1']
		}
		if dv.error_title != '' {
			a << ['errorTitle', dv.error_title]
		}
		if dv.error != '' {
			a << ['error', dv.error]
		}
		if dv.prompt_title != '' {
			a << ['promptTitle', dv.prompt_title]
		}
		if dv.prompt != '' {
			a << ['prompt', dv.prompt]
		}
		a << ['sqref', dv.sqref]
		w.start('dataValidation', ...a)
		if dv.formula1 != '' {
			w.elem('formula1', dv.formula1)
		}
		if dv.formula2 != '' {
			w.elem('formula2', dv.formula2)
		}
		w.end()
	}
	return w.str()
}

fn write_hyperlinks(ws &Worksheet, links &SheetLinks) string {
	if ws.hyperlinks.len == 0 {
		return ''
	}
	mut w := xml.new_writer()
	w.start('hyperlinks')
	for i, h in ws.hyperlinks {
		mut a := ['ref', h.ref]
		if rid := links.hyperlink_rids[i] {
			a << ['r:id', rid]
		}
		if h.location != '' {
			a << ['location', h.location]
		}
		if h.tooltip != '' {
			a << ['tooltip', h.tooltip]
		}
		if h.display != '' {
			a << ['display', h.display]
		}
		w.empty('hyperlink', ...a)
	}
	return w.str()
}

fn write_page_parts(ws &Worksheet) (string, string, string, string) {
	// printOptions, pageMargins, pageSetup, headerFooter
	mut po := ''
	if ws.print_options.grid_lines || ws.print_options.headings
		|| ws.print_options.horizontal_centered || ws.print_options.vertical_centered {
		mut a := []string{}
		if ws.print_options.horizontal_centered {
			a << ['horizontalCentered', '1']
		}
		if ws.print_options.vertical_centered {
			a << ['verticalCentered', '1']
		}
		if ws.print_options.headings {
			a << ['headings', '1']
		}
		if ws.print_options.grid_lines {
			a << ['gridLines', '1', 'gridLinesSet', '1']
		}
		mut w := xml.new_writer()
		w.empty('printOptions', ...a)
		po = w.str()
	}
	m := ws.margins
	mut wm := xml.new_writer()
	wm.empty('pageMargins', 'left', num_to_str(m.left), 'right', num_to_str(m.right), 'top',
		num_to_str(m.top), 'bottom', num_to_str(m.bottom), 'header', num_to_str(m.header),
		'footer', num_to_str(m.footer))
	mut ps := ''
	if ws.page_setup.has {
		s := ws.page_setup
		mut a := []string{}
		if s.paper_size > 0 {
			a << ['paperSize', '${s.paper_size}']
		}
		if s.scale > 0 {
			a << ['scale', '${s.scale}']
		}
		if s.first_page_number > 0 {
			a << ['firstPageNumber', '${s.first_page_number}']
		}
		if s.fit_to_width >= 0 && s.fit_to_width != 1 {
			a << ['fitToWidth', '${s.fit_to_width}']
		}
		if s.fit_to_height >= 0 && s.fit_to_height != 1 {
			a << ['fitToHeight', '${s.fit_to_height}']
		}
		if s.page_order != '' {
			a << ['pageOrder', s.page_order]
		}
		if s.orientation != '' {
			a << ['orientation', s.orientation]
		}
		if s.use_first_page_number {
			a << ['useFirstPageNumber', '1']
		}
		if s.black_and_white {
			a << ['blackAndWhite', '1']
		}
		if s.draft {
			a << ['draft', '1']
		}
		if s.cell_comments != '' {
			a << ['cellComments', s.cell_comments]
		}
		if s.errors != '' {
			a << ['errors', s.errors]
		}
		if s.horizontal_dpi > 0 {
			a << ['horizontalDpi', '${s.horizontal_dpi}']
		}
		if s.vertical_dpi > 0 {
			a << ['verticalDpi', '${s.vertical_dpi}']
		}
		mut w := xml.new_writer()
		w.empty('pageSetup', ...a)
		ps = w.str()
	}
	mut hf := ''
	if !ws.header_footer.is_empty() || ws.header_footer.different_odd_even
		|| ws.header_footer.different_first {
		h := ws.header_footer
		mut a := []string{}
		if h.different_odd_even {
			a << ['differentOddEven', '1']
		}
		if h.different_first {
			a << ['differentFirst', '1']
		}
		if !h.scale_with_doc {
			a << ['scaleWithDoc', '0']
		}
		if !h.align_with_margins {
			a << ['alignWithMargins', '0']
		}
		mut w := xml.new_writer()
		w.start('headerFooter', ...a)
		if h.odd_header != '' {
			w.elem('oddHeader', h.odd_header)
		}
		if h.odd_footer != '' {
			w.elem('oddFooter', h.odd_footer)
		}
		if h.even_header != '' {
			w.elem('evenHeader', h.even_header)
		}
		if h.even_footer != '' {
			w.elem('evenFooter', h.even_footer)
		}
		if h.first_header != '' {
			w.elem('firstHeader', h.first_header)
		}
		if h.first_footer != '' {
			w.elem('firstFooter', h.first_footer)
		}
		hf = w.str()
	}
	return po, wm.str(), ps, hf
}

fn write_breaks(tag string, breaks []PageBreak) string {
	if breaks.len == 0 {
		return ''
	}
	mut manual := 0
	for b in breaks {
		if b.man {
			manual++
		}
	}
	mut w := xml.new_writer()
	w.start(tag, 'count', '${breaks.len}', 'manualBreakCount', '${manual}')
	for b in breaks {
		mut a := ['id', '${b.id}']
		if b.max > 0 {
			a << ['max', '${b.max}']
		}
		if b.min > 0 {
			a << ['min', '${b.min}']
		}
		if b.man {
			a << ['man', '1']
		}
		if b.pt {
			a << ['pt', '1']
		}
		w.empty('brk', ...a)
	}
	return w.str()
}

// sheet_head returns everything that precedes <sheetData>.
fn sheet_head(ws &Worksheet, selected bool, with_dimension bool) string {
	mut sb := strings.new_builder(1024)
	sb.write_string('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
	sb.write_string('<worksheet xmlns="${ns_main}" xmlns:r="${ns_r}">')
	sb.write_string(write_sheet_pr(ws))
	if with_dimension {
		sb.write_string('<dimension ref="${ws.dimension()}"/>')
	}
	sb.write_string(write_sheet_views(ws, selected))
	sb.write_string(write_sheet_format(ws))
	sb.write_string(write_cols(ws))
	return sb.str()
}

fn write_protected_ranges(ws &Worksheet) string {
	if ws.protected_ranges.len == 0 {
		return ws.raw['protectedRanges'] or { '' }
	}
	mut w := xml.new_writer()
	w.start('protectedRanges')
	for pr in ws.protected_ranges {
		mut a := ['sqref', pr.sqref, 'name', pr.name]
		if pr.password != '' {
			a << ['password', pr.password]
		}
		w.empty('protectedRange', ...a)
	}
	return w.str()
}

fn write_ignored_errors(ws &Worksheet) string {
	if ws.ignored_errors.len == 0 {
		return ws.raw['ignoredErrors'] or { '' }
	}
	mut w := xml.new_writer()
	w.start('ignoredErrors')
	for ie in ws.ignored_errors {
		mut a := ['sqref', ie.sqref]
		if ie.eval_error {
			a << ['evalError', '1']
		}
		if ie.two_digit_text_year {
			a << ['twoDigitTextYear', '1']
		}
		if ie.number_stored_as_text {
			a << ['numberStoredAsText', '1']
		}
		if ie.formula {
			a << ['formula', '1']
		}
		if ie.formula_range {
			a << ['formulaRange', '1']
		}
		if ie.unlocked_formula {
			a << ['unlockedFormula', '1']
		}
		if ie.empty_cell_ref {
			a << ['emptyCellReference', '1']
		}
		if ie.list_data_validation {
			a << ['listDataValidation', '1']
		}
		if ie.calculated_column {
			a << ['calculatedColumn', '1']
		}
		w.empty('ignoredError', ...a)
	}
	return w.str()
}

// sheet_tail returns everything that follows </sheetData>, in schema order.
fn sheet_tail(mut wb Workbook, mut ws Worksheet, links &SheetLinks) string {
	mut sb := strings.new_builder(2048)
	sb.write_string(ws.raw['sheetCalcPr'] or { '' })
	sb.write_string(write_sheet_protection(ws.protection))
	sb.write_string(write_protected_ranges(ws))
	sb.write_string(ws.raw['scenarios'] or { '' })
	sb.write_string(write_auto_filter(ws.auto_filter))
	sb.write_string(ws.raw['sortState'] or { '' })
	sb.write_string(ws.raw['dataConsolidate'] or { '' })
	sb.write_string(ws.raw['customSheetViews'] or { '' })
	sb.write_string(write_merges(ws))
	sb.write_string(ws.raw['phoneticPr'] or { '' })
	sb.write_string(write_cond_formats(mut wb, mut ws))
	sb.write_string(write_data_validations(ws))
	sb.write_string(write_hyperlinks(ws, links))
	po, pm, ps, hf := write_page_parts(ws)
	sb.write_string(po)
	sb.write_string(pm)
	sb.write_string(ps)
	sb.write_string(hf)
	sb.write_string(write_breaks('rowBreaks', ws.row_breaks))
	sb.write_string(write_breaks('colBreaks', ws.col_breaks))
	sb.write_string(ws.raw['customProperties'] or { '' })
	sb.write_string(ws.raw['cellWatches'] or { '' })
	sb.write_string(write_ignored_errors(ws))
	sb.write_string(ws.raw['smartTags'] or { '' })
	if links.drawing_rid != '' {
		sb.write_string('<drawing r:id="${links.drawing_rid}"/>')
	}
	if links.legacy_rid != '' {
		sb.write_string('<legacyDrawing r:id="${links.legacy_rid}"/>')
	}
	sb.write_string(ws.raw['legacyDrawingHF'] or { '' })
	sb.write_string(ws.raw['drawingHF'] or { '' })
	if links.bg_rid != '' {
		sb.write_string('<picture r:id="${links.bg_rid}"/>')
	} else {
		sb.write_string(ws.raw['picture'] or { '' })
	}
	sb.write_string(ws.raw['oleObjects'] or { '' })
	sb.write_string(ws.raw['controls'] or { '' })
	sb.write_string(ws.raw['webPublishItems'] or { '' })
	if links.table_rids.len > 0 {
		sb.write_string('<tableParts count="${links.table_rids.len}">')
		for rid in links.table_rids {
			sb.write_string('<tablePart r:id="${rid}"/>')
		}
		sb.write_string('</tableParts>')
	}
	sb.write_string(write_ext_list(ws))
	sb.write_string('</worksheet>')
	return sb.str()
}

// sheet_xml assembles the complete worksheet part.
fn sheet_xml(mut wb Workbook, mut ws Worksheet, mut sst SharedStrings, links &SheetLinks, selected bool) string {
	epoch := if wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
	head := sheet_head(ws, selected, true)
	data := write_sheet_data(ws, mut sst, epoch)
	tail := sheet_tail(mut wb, mut ws, links)
	return head + data + tail
}

// write_ext_list emits <extLst> with sparklines and the preserved extensions.
fn write_ext_list(ws &Worksheet) string {
	if ws.sparklines.len == 0 && ws.raw_exts.len == 0 {
		return ''
	}
	mut sb := strings.new_builder(256)
	sb.write_string('<extLst>')
	for e in ws.raw_exts {
		sb.write_string(e)
	}
	if ws.sparklines.len > 0 {
		sb.write_string(write_sparkline_ext(ws.sparklines))
	}
	sb.write_string('</extLst>')
	return sb.str()
}
