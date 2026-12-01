module openvxl

import openvxl.xml
import openvxl.coord
import openvxl.xdate
import openvxl.formula

struct ReadLinks {
mut:
	drawing    string
	legacy     string
	table_rids []string
}

struct SharedFormula {
	text string
	row  int
	col  int
}

// fast_col_row parses "AB12" / "$AB$12" without allocating.
fn fast_col_row(s string) (int, int) {
	mut col := 0
	mut row := 0
	mut i := 0
	for i < s.len {
		c := s[i]
		if c == `$` {
			i++
			continue
		}
		if c >= `A` && c <= `Z` {
			col = col * 26 + int(c - `A`) + 1
		} else if c >= `a` && c <= `z` {
			col = col * 26 + int(c - `a`) + 1
		} else {
			break
		}
		i++
	}
	for i < s.len {
		c := s[i]
		if c >= `0` && c <= `9` {
			row = row * 10 + int(c - `0`)
		} else if c != `$` {
			break
		}
		i++
	}
	return col, row
}

fn (mut c ReadCtx) read_worksheet(mut ws Worksheet, part string) ! {
	doc := c.text(part)!
	rels := c.read_rels(part)
	mut by_id := map[string]RawRel{}
	for r in rels {
		by_id[r.id] = r
	}
	mut links := ReadLinks{}
	c.parse_sheet_xml(mut ws, doc, by_id, mut links)!
	mut has_comments := false
	for r in rels {
		if rel_kind(r.typ) == 'comments' {
			has_comments = true
		}
	}
	for r in rels {
		match rel_kind(r.typ) {
			'hyperlink' {}
			'comments' {
				if c.zr.has(r.part) {
					c.parse_comments(mut ws, r.part) or {}
				}
			}
			'vmlDrawing' {
				if has_comments && r.id == links.legacy {
					// regenerated from the comment model
				} else {
					ws.preserved_rels << r
					c.preserve(r.part)
				}
			}
			'table' {
				if c.zr.has(r.part) {
					c.parse_table(mut ws, r.part) or {}
				}
			}
			'drawing' {
				ws.preserved_drawing = r.id
				ws.preserved_rels << r
				c.preserve(r.part)
				c.parse_drawing_objects(mut ws, r.part)
			}
			else {
				ws.preserved_rels << r
				if !r.external {
					c.preserve(r.part)
				}
			}
		}
	}
}

fn (mut c ReadCtx) parse_comments(mut ws Worksheet, part string) ! {
	root := xml.parse(c.text(part)!)!
	mut authors := []string{}
	if a := root.child('authors') {
		for n in a.all('author') {
			authors << n.content()
		}
	}
	list := root.child('commentList') or { return }
	for n in list.all('comment') {
		mut cm := Comment{
			ref: n.attr('ref')
		}
		aid := n.attr('authorId').int()
		if aid >= 0 && aid < authors.len {
			cm.author = authors[aid]
		}
		if t := n.child('text') {
			mut runs := []RichRun{}
			mut plain := ''
			mut fmt_any := false
			for ch in t.children {
				if ch.name == 'r' {
					mut run := RichRun{}
					if rp := ch.child('rPr') {
						run.font = parse_run_font(rp)
						run.has_font = true
						fmt_any = true
					}
					if tt := ch.child('t') {
						run.text = decode_x_escapes(tt.content())
					}
					runs << run
					plain += run.text
				} else if ch.name == 't' {
					plain += decode_x_escapes(ch.content())
				}
			}
			cm.text = plain
			if fmt_any {
				cm.rich = RichText{
					runs: runs
				}
				cm.has_rich = true
			}
		}
		ws.comments << cm
	}
}

fn (mut c ReadCtx) parse_table(mut ws Worksheet, part string) ! {
	n := xml.parse(c.text(part)!)!
	mut t := Table{
		name:            n.attr('name')
		display_name:    n.attr('displayName')
		ref:             n.attr('ref')
		id:              n.attr('id').int()
		show_header_row: n.attr('headerRowCount') != '0'
		totals_row:      n.attr('totalsRowCount').int() > 0
		has_autofilter:  n.has_child('autoFilter')
	}
	if tc := n.child('tableColumns') {
		for col in tc.all('tableColumn') {
			mut cc := TableColumn{
				name:            col.attr('name')
				totals_function: col.attr('totalsRowFunction')
				totals_label:    col.attr('totalsRowLabel')
			}
			if f := col.child('calculatedColumnFormula') {
				cc.calculated_formula = f.content()
			}
			t.columns << cc
		}
	}
	if si := n.child('tableStyleInfo') {
		t.style_name = si.attr('name')
		t.show_first_column = attr_bool(si.attr('showFirstColumn'))
		t.show_last_column = attr_bool(si.attr('showLastColumn'))
		t.show_row_stripes = attr_bool(si.attr('showRowStripes'))
		t.show_column_stripes = attr_bool(si.attr('showColumnStripes'))
	}
	ws.tables << t
}

// ---------------------------------------------------------------- sheet xml

fn (mut c ReadCtx) parse_sheet_xml(mut ws Worksheet, doc string, by_id map[string]RawRel, mut links ReadLinks) ! {
	mut p := xml.new_parser(doc)
	mut shfm := map[int]SharedFormula{}
	mut got_view := false
	for {
		t := p.next()!
		match t.kind {
			.eof {
				break
			}
			.start {
				match t.name {
					'worksheet' {
						c.ns_decls = collect_ns(t.attrs)
					}
					'sheetPr' {
						n := p.read_node(t)!
						parse_sheet_pr(mut ws, n)
					}
					'sheetViews' {
						n := p.read_node(t)!
						if !got_view {
							if sv := n.child('sheetView') {
								parse_sheet_view(mut ws, sv)
								got_view = true
							}
						}
					}
					'sheetFormatPr' {
						ws.format = SheetFormat{
							default_col_width:  t.attr('defaultColWidth').f64()
							default_row_height: t.attr('defaultRowHeight').f64()
							base_col_width:     t.attr('baseColWidth').int()
							custom_height:      attr_bool(t.attr('customHeight'))
							zero_height:        attr_bool(t.attr('zeroHeight'))
							thick_top:          attr_bool(t.attr('thickTop'))
							thick_bottom:       attr_bool(t.attr('thickBottom'))
							outline_level_row:  t.attr('outlineLevelRow').int()
							outline_level_col:  t.attr('outlineLevelCol').int()
						}
						if ws.format.default_row_height == 15 {
							ws.format.default_row_height = 0
						}
						p.skip()!
					}
					'cols' {
						n := p.read_node(t)!
						for col in n.all('col') {
							mut cd := ColDim{
								min:           col.attr('min').int()
								max:           col.attr('max').int()
								width:         col.attr('width').f64()
								custom_width:  attr_bool(col.attr('customWidth'))
								hidden:        attr_bool(col.attr('hidden'))
								style:         col.attr('style').int()
								outline_level: col.attr('outlineLevel').int()
								collapsed:     attr_bool(col.attr('collapsed'))
								best_fit:      attr_bool(col.attr('bestFit'))
							}
							if cd.min >= 1 && cd.max >= cd.min {
								ws.cols << cd
							}
						}
					}
					'sheetData' {
						c.parse_sheet_data(mut ws, mut p, mut shfm)!
					}
					'sheetProtection' {
						parse_sheet_protection(mut ws, t)
						p.skip()!
					}
					'autoFilter' {
						n := p.read_node(t)!
						ws.auto_filter = parse_auto_filter(n)
					}
					'mergeCells' {
						n := p.read_node(t)!
						for m in n.all('mergeCell') {
							r := coord.parse_range(m.attr('ref')) or { continue }
							ws.merges << r
						}
					}
					'conditionalFormatting' {
						n := p.read_node(t)!
						ws.cond_formats << parse_cond_format(n)
					}
					'dataValidations' {
						n := p.read_node(t)!
						for d in n.all('dataValidation') {
							ws.validations << parse_data_validation(d)
						}
					}
					'hyperlinks' {
						n := p.read_node(t)!
						for h in n.all('hyperlink') {
							mut hl := Hyperlink{
								ref:      h.attr('ref')
								location: h.attr('location')
								display:  h.attr('display')
								tooltip:  h.attr('tooltip')
							}
							rid := h.attr_ns('r', 'id')
							if rid != '' {
								if r := by_id[rid] {
									hl.target = r.target
								}
							}
							ws.hyperlinks << hl
						}
					}
					'printOptions' {
						ws.print_options = PrintOptions{
							grid_lines:          attr_bool(t.attr('gridLines'))
							headings:            attr_bool(t.attr('headings'))
							horizontal_centered: attr_bool(t.attr('horizontalCentered'))
							vertical_centered:   attr_bool(t.attr('verticalCentered'))
						}
						p.skip()!
					}
					'pageMargins' {
						ws.margins = PageMargins{
							left:   t.attr('left').f64()
							right:  t.attr('right').f64()
							top:    t.attr('top').f64()
							bottom: t.attr('bottom').f64()
							header: t.attr('header').f64()
							footer: t.attr('footer').f64()
						}
						p.skip()!
					}
					'pageSetup' {
						ws.page_setup = PageSetup{
							orientation:           t.attr('orientation')
							paper_size:            t.attr('paperSize').int()
							scale:                 t.attr('scale').int()
							fit_to_width:          if t.has_attr('fitToWidth') {
								t.attr('fitToWidth').int()
							} else {
								-1
							}
							fit_to_height:         if t.has_attr('fitToHeight') {
								t.attr('fitToHeight').int()
							} else {
								-1
							}
							first_page_number:     t.attr('firstPageNumber').int()
							use_first_page_number: attr_bool(t.attr('useFirstPageNumber'))
							horizontal_dpi:        t.attr('horizontalDpi').int()
							vertical_dpi:          t.attr('verticalDpi').int()
							black_and_white:       attr_bool(t.attr('blackAndWhite'))
							draft:                 attr_bool(t.attr('draft'))
							cell_comments:         t.attr('cellComments')
							errors:                t.attr('errors')
							page_order:            t.attr('pageOrder')
							has:                   true
						}
						p.skip()!
					}
					'headerFooter' {
						n := p.read_node(t)!
						mut h := HeaderFooter{
							different_odd_even: attr_bool(n.attr('differentOddEven'))
							different_first:    attr_bool(n.attr('differentFirst'))
							scale_with_doc:     if n.has_attr('scaleWithDoc') {
								attr_bool(n.attr('scaleWithDoc'))
							} else {
								true
							}
							align_with_margins: if n.has_attr('alignWithMargins') {
								attr_bool(n.attr('alignWithMargins'))
							} else {
								true
							}
						}
						if x := n.child('oddHeader') {
							h.odd_header = x.content()
						}
						if x := n.child('oddFooter') {
							h.odd_footer = x.content()
						}
						if x := n.child('evenHeader') {
							h.even_header = x.content()
						}
						if x := n.child('evenFooter') {
							h.even_footer = x.content()
						}
						if x := n.child('firstHeader') {
							h.first_header = x.content()
						}
						if x := n.child('firstFooter') {
							h.first_footer = x.content()
						}
						ws.header_footer = h
					}
					'rowBreaks' {
						n := p.read_node(t)!
						ws.row_breaks = parse_breaks(n)
					}
					'colBreaks' {
						n := p.read_node(t)!
						ws.col_breaks = parse_breaks(n)
					}
					'drawing' {
						links.drawing = t.attr('id')
						p.skip()!
					}
					'legacyDrawing' {
						links.legacy = t.attr('id')
						p.skip()!
					}
					'tableParts' {
						n := p.read_node(t)!
						for tp in n.all('tablePart') {
							links.table_rids << tp.attr('id')
						}
					}
					'protectedRanges' {
						n := p.read_node(t)!
						for pr in n.all('protectedRange') {
							ws.protected_ranges << ProtectedRange{
								name:     pr.attr('name')
								sqref:    pr.attr('sqref')
								password: pr.attr('password')
							}
						}
					}
					'ignoredErrors' {
						n := p.read_node(t)!
						for ie in n.all('ignoredError') {
							ws.ignored_errors << IgnoredError{
								sqref:                 ie.attr('sqref')
								eval_error:            attr_bool(ie.attr('evalError'))
								two_digit_text_year:   attr_bool(ie.attr('twoDigitTextYear'))
								number_stored_as_text: attr_bool(ie.attr('numberStoredAsText'))
								formula:               attr_bool(ie.attr('formula'))
								formula_range:         attr_bool(ie.attr('formulaRange'))
								unlocked_formula:      attr_bool(ie.attr('unlockedFormula'))
								empty_cell_ref:        attr_bool(ie.attr('emptyCellReference'))
								list_data_validation:  attr_bool(ie.attr('listDataValidation'))
								calculated_column:     attr_bool(ie.attr('calculatedColumn'))
							}
						}
					}
					'sheetCalcPr', 'scenarios', 'sortState', 'dataConsolidate', 'customSheetViews',
					'phoneticPr', 'customProperties', 'cellWatches', 'smartTags', 'legacyDrawingHF',
					'drawingHF', 'picture', 'oleObjects', 'controls', 'webPublishItems' {
						n := p.read_node(t)!
						ws.raw[t.name] = c.serialize_raw(n)
					}
					'extLst' {
						n := p.read_node(t)!
						for ext in n.all('ext') {
							if ext.attr('uri') == sparkline_uri {
								ws.sparklines << parse_sparkline_groups(ext)
							} else {
								ws.raw_exts << c.serialize_raw(ext)
							}
						}
					}
					else {
						// dimension and anything unknown / AlternateContent
						p.skip()!
					}
				}
			}
			else {}
		}
	}
}

fn parse_sheet_pr(mut ws Worksheet, n xml.Node) {
	ws.props.code_name = n.attr('codeName')
	ws.props.filter_mode = attr_bool(n.attr('filterMode'))
	if tc := n.child('tabColor') {
		ws.props.tab_color = parse_color(tc)
	}
	if o := n.child('outlinePr') {
		if o.has_attr('summaryBelow') {
			ws.props.summary_below = attr_bool(o.attr('summaryBelow'))
		}
		if o.has_attr('summaryRight') {
			ws.props.summary_right = attr_bool(o.attr('summaryRight'))
		}
		ws.props.apply_styles = attr_bool(o.attr('applyStyles'))
		if o.has_attr('showOutlineSymbols') {
			ws.props.show_outline_symbols = attr_bool(o.attr('showOutlineSymbols'))
		}
	}
	if ps := n.child('pageSetUpPr') {
		ws.props.fit_to_page = attr_bool(ps.attr('fitToPage'))
		if ps.has_attr('autoPageBreaks') {
			ws.props.auto_page_breaks = attr_bool(ps.attr('autoPageBreaks'))
		}
	}
}

fn parse_sheet_view(mut ws Worksheet, sv xml.Node) {
	mut v := SheetView{}
	if sv.has_attr('showGridLines') {
		v.show_grid_lines = attr_bool(sv.attr('showGridLines'))
	}
	if sv.has_attr('showRowColHeaders') {
		v.show_row_col_headers = attr_bool(sv.attr('showRowColHeaders'))
	}
	if sv.has_attr('showZeros') {
		v.show_zeros = attr_bool(sv.attr('showZeros'))
	}
	if sv.has_attr('showOutlineSymbols') {
		v.show_outline_symbols = attr_bool(sv.attr('showOutlineSymbols'))
	}
	if sv.has_attr('showRuler') {
		v.show_ruler = attr_bool(sv.attr('showRuler'))
	}
	v.show_formulas = attr_bool(sv.attr('showFormulas'))
	v.right_to_left = attr_bool(sv.attr('rightToLeft'))
	v.tab_selected = attr_bool(sv.attr('tabSelected'))
	if sv.has_attr('zoomScale') {
		v.zoom_scale = sv.attr('zoomScale').int()
	}
	v.zoom_scale_normal = sv.attr('zoomScaleNormal').int()
	v.view = sv.attr('view')
	v.top_left_cell = sv.attr('topLeftCell')
	v.color_id = sv.attr('colorId').int()
	if pn := sv.child('pane') {
		v.has_pane = true
		v.pane = Pane{
			x_split:       pn.attr('xSplit').f64()
			y_split:       pn.attr('ySplit').f64()
			top_left_cell: pn.attr('topLeftCell')
			active_pane:   pn.attr('activePane')
			state:         pn.attr('state')
		}
	}
	for s in sv.all('selection') {
		v.selections << Selection{
			pane:           s.attr('pane')
			active_cell:    s.attr('activeCell')
			sqref:          s.attr('sqref')
			active_cell_id: s.attr('activeCellId').int()
		}
	}
	ws.view = v
}

fn parse_sheet_protection(mut ws Worksheet, t xml.Token) {
	// OOXML attributes are "locked" flags with Excel defaults; our fields mean "allowed"
	allow := fn [t] (name string, default_locked bool) bool {
		if !t.has_attr(name) {
			return !default_locked
		}
		return !attr_bool(t.attr(name))
	}
	ws.protection = SheetProtection{
		enabled:               attr_bool(t.attr('sheet'))
		password:              t.attr('password')
		algorithm_name:        t.attr('algorithmName')
		hash_value:            t.attr('hashValue')
		salt_value:            t.attr('saltValue')
		spin_count:            t.attr('spinCount').int()
		objects:               attr_bool(t.attr('objects'))
		scenarios:             attr_bool(t.attr('scenarios'))
		format_cells:          allow('formatCells', true)
		format_columns:        allow('formatColumns', true)
		format_rows:           allow('formatRows', true)
		insert_columns:        allow('insertColumns', true)
		insert_rows:           allow('insertRows', true)
		insert_hyperlinks:     allow('insertHyperlinks', true)
		delete_columns:        allow('deleteColumns', true)
		delete_rows:           allow('deleteRows', true)
		select_locked_cells:   allow('selectLockedCells', false)
		sort:                  allow('sort', true)
		auto_filter:           allow('autoFilter', true)
		pivot_tables:          allow('pivotTables', true)
		select_unlocked_cells: allow('selectUnlockedCells', false)
	}
}

fn parse_auto_filter(n xml.Node) AutoFilter {
	mut af := AutoFilter{
		ref: n.attr('ref')
	}
	for fc in n.all('filterColumn') {
		mut col := FilterColumn{
			col_id: fc.attr('colId').int()
		}
		if f := fc.child('filters') {
			col.include_blank = attr_bool(f.attr('blank'))
			for v in f.all('filter') {
				col.values << v.attr('val')
			}
		}
		if cf := fc.child('customFilters') {
			col.custom_and = attr_bool(cf.attr('and'))
			list := cf.all('customFilter')
			if list.len > 0 {
				col.custom_op1 = if list[0].attr('operator') == '' {
					'equal'
				} else {
					list[0].attr('operator')
				}
				col.custom_val1 = list[0].attr('val')
			}
			if list.len > 1 {
				col.custom_op2 = if list[1].attr('operator') == '' {
					'equal'
				} else {
					list[1].attr('operator')
				}
				col.custom_val2 = list[1].attr('val')
			}
		}
		if t := fc.child('top10') {
			col.top10 = true
			col.top10_value = t.attr('val').f64()
			col.top10_bottom = t.attr('top') == '0'
			col.top10_percent = attr_bool(t.attr('percent'))
		}
		af.columns << col
	}
	return af
}

fn parse_breaks(n xml.Node) []PageBreak {
	mut out := []PageBreak{}
	for b in n.all('brk') {
		out << PageBreak{
			id:  b.attr('id').int()
			min: b.attr('min').int()
			max: b.attr('max').int()
			man: attr_bool(b.attr('man'))
			pt:  attr_bool(b.attr('pt'))
		}
	}
	return out
}

fn parse_data_validation(d xml.Node) DataValidation {
	mut dv := DataValidation{
		sqref:         d.attr('sqref')
		typ:           d.attr('type')
		operator:      d.attr('operator')
		allow_blank:   attr_bool(d.attr('allowBlank'))
		show_input:    attr_bool(d.attr('showInputMessage'))
		show_error:    attr_bool(d.attr('showErrorMessage'))
		show_dropdown: !attr_bool(d.attr('showDropDown'))
		error_style:   d.attr('errorStyle')
		error_title:   d.attr('errorTitle')
		error:         d.attr('error')
		prompt_title:  d.attr('promptTitle')
		prompt:        d.attr('prompt')
	}
	if f := d.child('formula1') {
		dv.formula1 = f.content()
	}
	if f := d.child('formula2') {
		dv.formula2 = f.content()
	}
	return dv
}

fn parse_cfvo(n xml.Node) CfValue {
	return CfValue{
		typ:   n.attr('type')
		value: n.attr('val')
	}
}

fn parse_cond_format(n xml.Node) ConditionalFormat {
	mut cf := ConditionalFormat{
		sqref: n.attr('sqref')
	}
	for r in n.all('cfRule') {
		mut rule := CfRule{
			typ:           r.attr('type')
			priority:      r.attr('priority').int()
			operator:      r.attr('operator')
			text:          r.attr('text')
			rank:          r.attr('rank').int()
			percent:       attr_bool(r.attr('percent'))
			bottom:        attr_bool(r.attr('bottom'))
			above_average: if r.has_attr('aboveAverage') {
				attr_bool(r.attr('aboveAverage'))
			} else {
				true
			}
			equal_average: attr_bool(r.attr('equalAverage'))
			std_dev:       r.attr('stdDev').int()
			time_period:   r.attr('timePeriod')
			stop_if_true:  attr_bool(r.attr('stopIfTrue'))
		}
		if r.has_attr('dxfId') {
			rule.has_dxf = true
			rule.dxf_id = r.attr('dxfId').int()
		}
		for f in r.all('formula') {
			rule.formulas << f.content()
		}
		if cs := r.child('colorScale') {
			for v in cs.all('cfvo') {
				rule.color_scale.values << parse_cfvo(v)
			}
			for col in cs.all('color') {
				rule.color_scale.colors << parse_color(col)
			}
		}
		if db := r.child('dataBar') {
			vs := db.all('cfvo')
			if vs.len >= 2 {
				rule.data_bar.min = parse_cfvo(vs[0])
				rule.data_bar.max = parse_cfvo(vs[1])
			}
			if col := db.child('color') {
				rule.data_bar.color = parse_color(col)
			}
			if db.has_attr('showValue') {
				rule.data_bar.show_value = attr_bool(db.attr('showValue'))
			}
			if db.has_attr('minLength') {
				rule.data_bar.min_length = db.attr('minLength').int()
			}
			if db.has_attr('maxLength') {
				rule.data_bar.max_length = db.attr('maxLength').int()
			}
		}
		if icn := r.child('iconSet') {
			rule.icon_set.name = if icn.attr('iconSet') == '' {
				'3TrafficLights1'
			} else {
				icn.attr('iconSet')
			}
			for v in icn.all('cfvo') {
				rule.icon_set.values << parse_cfvo(v)
			}
			if icn.has_attr('showValue') {
				rule.icon_set.show_value = attr_bool(icn.attr('showValue'))
			}
			rule.icon_set.reverse = attr_bool(icn.attr('reverse'))
			if icn.has_attr('percent') {
				rule.icon_set.percent = attr_bool(icn.attr('percent'))
			}
		}
		cf.rules << rule
	}
	return cf
}

// ---------------------------------------------------------------- sheetData

fn (mut c ReadCtx) parse_sheet_data(mut ws Worksheet, mut p xml.Parser, mut shfm map[int]SharedFormula) ! {
	mut prev_row := 0
	for {
		t := p.next()!
		match t.kind {
			.end {
				if t.name == 'sheetData' {
					return
				}
			}
			.eof {
				return error('openvxl: truncated worksheet (no </sheetData>)')
			}
			.start {
				if t.name != 'row' {
					p.skip()!
					continue
				}
				mut rn := t.attr('r').int()
				if rn <= 0 {
					rn = prev_row + 1
				}
				prev_row = rn
				mut row := ws.row_mut(rn)
				if t.has_attr('ht') {
					row.height = t.attr('ht').f64()
					row.custom_height = attr_bool(t.attr('customHeight'))
				}
				row.hidden = attr_bool(t.attr('hidden'))
				if t.has_attr('outlineLevel') {
					row.outline_level = t.attr('outlineLevel').int()
					if row.outline_level > ws.format.outline_level_row {
						ws.format.outline_level_row = row.outline_level
					}
				}
				row.collapsed = attr_bool(t.attr('collapsed'))
				row.thick_top = attr_bool(t.attr('thickTop'))
				row.thick_bottom = attr_bool(t.attr('thickBot'))
				if attr_bool(t.attr('customFormat')) {
					row.style = t.attr('s').int()
					row.custom_format = true
				}
				if t.self_closing {
					p.skip()!
					continue
				}
				mut next_col := 1
				for {
					u := p.next()!
					if u.kind == .end {
						break
					}
					if u.kind == .eof {
						return error('openvxl: truncated row ${rn}')
					}
					if u.kind != .start {
						continue
					}
					if u.name != 'c' {
						p.skip()!
						continue
					}
					next_col = c.parse_cell(mut row, rn, u, mut p, next_col, mut shfm)!
				}
			}
			else {}
		}
	}
}

fn (mut c ReadCtx) parse_cell(mut row Row, rn int, t xml.Token, mut p xml.Parser, next_col int, mut shfm map[int]SharedFormula) !int {
	mut col := next_col
	if t.has_attr('r') {
		cc, _ := fast_col_row(t.attr('r'))
		if cc > 0 {
			col = cc
		}
	}
	typ := t.attr('t')
	mut cell := Cell{
		col:   col
		style: t.attr('s').int()
	}
	mut vtext := ''
	mut has_v := false
	mut ftext := ''
	mut has_f := false
	mut ftype := ''
	mut fref := ''
	mut fsi := -1
	mut fextra := []string{}
	mut inline_val := CellValue(Empty{})
	if t.self_closing {
		p.skip()!
	} else {
		for {
			u := p.next()!
			if u.kind == .end {
				break
			}
			if u.kind == .eof {
				return error('openvxl: truncated cell')
			}
			if u.kind != .start {
				continue
			}
			match u.name {
				'v' {
					vtext = p.read_text()!
					has_v = true
				}
				'f' {
					has_f = true
					ftype = u.attr('t')
					fref = u.attr('ref')
					if u.has_attr('si') {
						fsi = u.attr('si').int()
					}
					for a in u.attrs {
						if a.name !in ['t', 'ref', 'si'] {
							fextra << a.name
							fextra << a.value
						}
					}
					ftext = p.read_text()!
				}
				'is' {
					node := p.read_node(u)!
					inline_val = inline_string_value(node)
				}
				else {
					p.skip()!
				}
			}
		}
	}
	// ---- value
	match typ {
		's' {
			if has_v {
				idx := vtext.int()
				if idx >= 0 && idx < c.strs.len {
					if rt := c.rich[idx] {
						cell.value = CellValue(rt)
					} else {
						cell.value = CellValue(c.strs[idx])
					}
				}
			}
		}
		'str' {
			if has_v {
				cell.value = CellValue(decode_x_escapes(vtext))
			}
		}
		'inlineStr' {
			cell.value = inline_val
		}
		'b' {
			if has_v {
				cell.value = CellValue(vtext.trim_space() == '1' || vtext.trim_space() == 'true')
			}
		}
		'e' {
			if has_v {
				if e := parse_error(vtext.trim_space()) {
					cell.value = CellValue(e)
				} else {
					cell.value = CellValue(vtext)
				}
			}
		}
		'd' {
			if has_v {
				if dt := parse_iso_datetime(vtext) {
					cell.value = CellValue(dt)
					if cell.style >= c.date_xf.len || !c.date_xf[cell.style] {
						cell.style = c.date_style(cell.style, dt)
					}
				} else {
					cell.value = CellValue(vtext)
				}
			}
		}
		else {
			if has_v && vtext.len > 0 {
				cell.value = c.number_value(vtext, cell.style)
			}
		}
	}

	// ---- formula
	if has_f {
		match ftype {
			'shared' {
				if ftext != '' {
					shfm[fsi] = SharedFormula{
						text: ftext
						row:  rn
						col:  col
					}
					cell.formula = ftext
				} else if m := shfm[fsi] {
					cell.formula = formula.translate(m.text, rn - m.row, col - m.col) or { '#REF!' }
				}
			}
			'array' {
				cell.formula = ftext
				cell.fkind = .array
				cell.fref = fref
			}
			'dataTable' {
				cell.formula = if ftext == '' { ' ' } else { ftext }
				cell.fkind = .data_table
				cell.fref = fref
			}
			else {
				cell.formula = ftext
			}
		}

		cell.fattrs = fextra
	}
	// ---- store
	if row.cells.len == 0 || row.cells[row.cells.len - 1].col < col {
		row.cells << cell
	} else {
		pos := row.lower_bound(col)
		if pos < row.cells.len && row.cells[pos].col == col {
			row.cells[pos] = cell
		} else {
			row.cells.insert(pos, cell)
		}
	}
	return col + 1
}

fn (mut c ReadCtx) number_value(text string, style int) CellValue {
	s := text.trim_space()
	mut is_int := s.len > 0 && s.len < 16
	for i, ch in s {
		if !((ch >= `0` && ch <= `9`) || (i == 0 && ch == `-`)) {
			is_int = false
			break
		}
	}
	if c.opts.convert_dates && style < c.date_xf.len && c.date_xf[style] {
		f := s.f64()
		return CellValue(xdate.from_serial(f, c.epoch()))
	}
	if is_int && s != '-' {
		return CellValue(s.i64())
	}
	return CellValue(s.f64())
}

fn inline_string_value(n xml.Node) CellValue {
	mut runs := []RichRun{}
	mut plain := ''
	mut fmt_any := false
	for ch in n.children {
		if ch.name == 't' {
			plain += decode_x_escapes(ch.content())
		} else if ch.name == 'r' {
			mut run := RichRun{}
			if rp := ch.child('rPr') {
				run.font = parse_run_font(rp)
				run.has_font = true
				fmt_any = true
			}
			if tt := ch.child('t') {
				run.text = decode_x_escapes(tt.content())
			}
			runs << run
			plain += run.text
		}
	}
	if fmt_any {
		return CellValue(RichText{
			runs: runs
		})
	}
	return CellValue(plain)
}

// parse_iso_datetime handles the ISO 8601 values of t="d" cells.
fn parse_iso_datetime(s string) ?xdate.DateTime {
	t := s.trim_space()
	if t.len < 10 || t[4] != `-` || t[7] != `-` {
		return none
	}
	mut d := xdate.DateTime{
		year:  t[0..4].int()
		month: t[5..7].int()
		day:   t[8..10].int()
	}
	if t.len >= 16 && (t[10] == `T` || t[10] == ` `) {
		d.hour = t[11..13].int()
		d.minute = t[14..16].int()
		if t.len >= 19 {
			d.second = t[17..19].int()
		}
	}
	if !xdate.is_valid_date(d.year, d.month, d.day) {
		return none
	}
	return d
}

// date_style returns a style like `base` but with a date number format.
fn (mut c ReadCtx) date_style(base int, dt xdate.DateTime) int {
	mut st := c.wb.styles.style_of(base)
	st.num_fmt = date_format_for(dt)
	id := c.wb.styles.register(st)
	for c.date_xf.len <= id {
		c.date_xf << false
	}
	c.date_xf[id] = true
	return id
}
