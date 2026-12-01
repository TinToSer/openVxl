module openvxl

import os
import openvxl.zip
import openvxl.xml
import openvxl.xdate

// OpenOptions tunes how a workbook is loaded.
pub struct OpenOptions {
pub:
	// convert_dates turns numbers with a date number format into DateTime values
	// (openpyxl behaviour).  Set to false to keep the raw serial numbers.
	convert_dates bool = true
	// password decrypts an encrypted (agile / standard) workbook.
	password string
}

struct ReadCtx {
mut:
	wb           &Workbook
	zr           zip.Reader
	opts         OpenOptions
	ct_overrides map[string]string
	strs         []string
	rich         map[int]RichText
	date_xf      []bool
	ns_decls     []string // flattened xmlns:* declarations of the part being read
	lazy         bool     // read-only mode: do not parse worksheets, remember their part names
}

// open loads a workbook from a file with default options.
pub fn open(path string) !&Workbook {
	return open_with(path, OpenOptions{})
}

// open_with loads a workbook from a file.
pub fn open_with(path string, opts OpenOptions) !&Workbook {
	data := os.read_bytes(path) or { return error('openvxl: cannot read ${path}: ${err}') }
	mut wb := open_bytes(data, opts)!
	wb.path = path
	return wb
}

// open_bytes loads a workbook from the bytes of an .xlsx/.xlsm archive.
pub fn open_bytes(data []u8, opts OpenOptions) !&Workbook {
	mut bytes := []u8{}
	if is_cfb(data) {
		bytes = decrypt_package(data, opts.password)!
	} else {
		unsafe {
			bytes = data
		}
	}
	zr := zip.new_reader(bytes) or { return error('openvxl: not a valid xlsx file: ${err}') }
	mut wb := &Workbook{}
	mut c := ReadCtx{
		wb:   wb
		zr:   zr
		opts: opts
	}
	c.load()!
	return wb
}

// ---------------------------------------------------------------- helpers

fn (c &ReadCtx) text(part string) !string {
	return c.zr.read_string(part) or { return error('openvxl: missing part ${part}: ${err}') }
}

fn rel_kind(typ string) string {
	return typ.all_after_last('/')
}

fn (c &ReadCtx) read_rels(owner string) []RawRel {
	name := rels_part_name(owner)
	if !c.zr.has(name) {
		return []RawRel{}
	}
	doc := c.zr.read_string(name) or { return []RawRel{} }
	root := xml.parse(doc) or { return []RawRel{} }
	mut out := []RawRel{}
	for r in root.all('Relationship') {
		external := r.attr('TargetMode').to_lower() == 'external'
		target := r.attr('Target')
		mut rr := RawRel{
			id:       r.attr('Id')
			typ:      r.attr('Type')
			target:   target
			external: external
		}
		if !external {
			rr.part = resolve_target(owner, target)
		}
		out << rr
	}
	return out
}

// preserve copies a part, its relationships part and everything it points to.
fn (mut c ReadCtx) preserve(part string) {
	if part == '' || part in c.wb.parts || !c.zr.has(part) {
		return
	}
	data := c.zr.read(part) or { return }
	c.wb.parts[part] = data
	if ct := c.ct_overrides[part] {
		c.wb.part_types[part] = ct
	}
	rels_name := rels_part_name(part)
	if c.zr.has(rels_name) {
		rdata := c.zr.read(rels_name) or { []u8{} }
		c.wb.parts[rels_name] = rdata
		for r in c.read_rels(part) {
			if !r.external {
				c.preserve(r.part)
			}
		}
	}
}

// serialize_raw re-emits a DOM node, adding the namespace declarations that
// were in scope at the part root so the fragment stays well-formed.
fn (c &ReadCtx) serialize_raw(n xml.Node) string {
	mut w := xml.new_writer()
	write_node_ns(mut w, n, c.ns_decls)
	return w.str()
}

fn collect_ns(attrs []xml.Attr) []string {
	mut out := []string{}
	for a in attrs {
		if a.prefix == 'xmlns' && a.name != 'r' {
			out << 'xmlns:${a.name}'
			out << a.value
		}
	}
	return out
}

// ---------------------------------------------------------------- main load

fn (mut c ReadCtx) load() ! {
	if c.zr.has('[Content_Types].xml') {
		if doc := c.zr.read_string('[Content_Types].xml') {
			if root := xml.parse(doc) {
				for o in root.all('Override') {
					c.ct_overrides[o.attr('PartName').trim_left('/')] = o.attr('ContentType')
				}
			}
		}
	}
	// package relationships
	pkg_rels := c.read_rels('')
	mut wb_part := ''
	mut core_part := ''
	mut app_part := ''
	mut custom_part := ''
	for r in pkg_rels {
		match rel_kind(r.typ) {
			'officeDocument' { wb_part = r.part }
			'core-properties' { core_part = r.part }
			'extended-properties' { app_part = r.part }
			'custom-properties' { custom_part = r.part }
			else {}
		}
	}
	if wb_part == '' {
		if c.zr.has('xl/workbook.xml') {
			wb_part = 'xl/workbook.xml'
		} else {
			return error('openvxl: not a spreadsheet package (no workbook part found)')
		}
	}
	if ct := c.ct_overrides[wb_part] {
		c.wb.macro_enabled = ct.contains('macroEnabled')
	}
	c.load_props(core_part, app_part, custom_part)
	// workbook
	wb_rels := c.read_rels(wb_part)
	mut by_id := map[string]RawRel{}
	for r in wb_rels {
		by_id[r.id] = r
	}
	mut shared_part := ''
	mut styles_part := ''
	mut theme_part := ''
	for r in wb_rels {
		match rel_kind(r.typ) {
			'sharedStrings' {
				shared_part = r.part
			}
			'styles' {
				styles_part = r.part
			}
			'theme' {
				theme_part = r.part
			}
			'worksheet', 'chartsheet', 'dialogsheet', 'macrosheet', 'calcChain' {}
			else {
				// anything else (pivot caches, external links, vba, customXml ...) is kept as is
				c.wb.wb_rels << r
				if !r.external {
					c.preserve(r.part)
				}
			}
		}
	}
	if styles_part != '' && c.zr.has(styles_part) {
		c.wb.styles = parse_stylesheet(c.text(styles_part)!)!
	} else {
		c.wb.styles = new_stylesheet()
	}
	if theme_part != '' && c.zr.has(theme_part) {
		c.wb.theme = c.text(theme_part) or { '' }
	}
	if shared_part != '' && c.zr.has(shared_part) {
		c.load_shared_strings(shared_part)!
	}
	c.date_xf = []bool{len: c.wb.styles.cell_xfs.len}
	for i in 0 .. c.wb.styles.cell_xfs.len {
		code := c.wb.styles.number_format(i)
		c.date_xf[i] = xdate.is_date_format(code) && !xdate.is_elapsed_format(code)
	}
	c.load_workbook_xml(wb_part, by_id)!
}

fn (mut c ReadCtx) load_props(core_part string, app_part string, custom_part string) {
	mut p := DocProps{
		creator: ''
	}
	if core_part != '' && c.zr.has(core_part) {
		if doc := c.zr.read_string(core_part) {
			if n := xml.parse(doc) {
				for ch in n.children {
					v := ch.content()
					match ch.name {
						'title' { p.title = v }
						'subject' { p.subject = v }
						'creator' { p.creator = v }
						'keywords' { p.keywords = v }
						'description' { p.description = v }
						'lastModifiedBy' { p.last_modified_by = v }
						'category' { p.category = v }
						'contentStatus' { p.content_status = v }
						'language' { p.language = v }
						'identifier' { p.identifier = v }
						'version' { p.version = v }
						'revision' { p.revision = v }
						'created' { p.created = v }
						'modified' { p.modified = v }
						else {}
					}
				}
			}
		}
	}
	if app_part != '' && c.zr.has(app_part) {
		if doc := c.zr.read_string(app_part) {
			if n := xml.parse(doc) {
				for ch in n.children {
					v := ch.content()
					match ch.name {
						'Application' { p.application = v }
						'AppVersion' { p.app_version = v }
						'Company' { p.company = v }
						'Manager' { p.manager = v }
						'DocSecurity' { p.doc_security = v.int() }
						'ScaleCrop' { p.scale_crop = v == 'true' }
						'LinksUpToDate' { p.links_up_to_date = v == 'true' }
						'SharedDoc' { p.shared_doc = v == 'true' }
						'HyperlinksChanged' { p.hyperlinks_changed = v == 'true' }
						else {}
					}
				}
			}
		}
	}
	c.wb.props = p
	if custom_part != '' && c.zr.has(custom_part) {
		if doc := c.zr.read_string(custom_part) {
			if n := xml.parse(doc) {
				for pr in n.all('property') {
					if pr.children.len == 0 {
						continue
					}
					v := pr.children[0]
					val := v.content()
					mut cv := CellValue(val)
					match v.name {
						'i4', 'i2', 'i1', 'int', 'ui4', 'ui2', 'ui1' { cv = CellValue(val.int()) }
						'i8', 'ui8' { cv = CellValue(val.i64()) }
						'r8', 'r4', 'decimal' { cv = CellValue(val.f64()) }
						'bool' { cv = CellValue(val == 'true' || val == '1') }
						else {}
					}

					c.wb.custom_props << CustomProp{
						name:  pr.attr('name')
						value: cv
					}
				}
			}
		}
	}
}

fn (mut c ReadCtx) load_shared_strings(part string) ! {
	doc := c.text(part)!
	mut p := xml.new_parser(doc)
	p.keep_whitespace = true
	for {
		t := p.next()!
		if t.kind == .eof {
			break
		}
		if t.kind != .start || t.name != 'si' {
			continue
		}
		idx := c.strs.len
		mut runs := []RichRun{}
		mut plain := ''
		mut any_fmt := false
		mut cur := RichRun{}
		mut depth := 1
		mut in_r := false
		mut skip_depth := 0 // inside <rPh>
		for depth > 0 {
			u := p.next()!
			match u.kind {
				.start {
					depth++
					if skip_depth > 0 {
						continue
					}
					match u.name {
						'rPh' {
							skip_depth = depth
						}
						'r' {
							in_r = true
							cur = RichRun{}
						}
						'rPr' {
							node := p.read_node(u)!
							depth--
							cur.font = parse_run_font(node)
							cur.has_font = true
							any_fmt = true
						}
						't' {
							txt := decode_x_escapes(p.read_text()!)
							depth--
							if in_r {
								cur.text += txt
							} else {
								plain += txt
							}
						}
						else {}
					}
				}
				.end {
					if skip_depth > 0 && depth == skip_depth {
						skip_depth = 0
					}
					if u.name == 'r' && in_r && skip_depth == 0 {
						runs << cur
						in_r = false
					}
					depth--
				}
				.eof {
					return error('openvxl: truncated shared strings')
				}
				else {}
			}
		}
		if runs.len > 0 {
			if any_fmt {
				c.rich[idx] = RichText{
					runs: runs
				}
			}
			mut s := ''
			for r in runs {
				s += r.text
			}
			c.strs << s
		} else {
			c.strs << plain
		}
	}
}

fn parse_run_font(n xml.Node) Font {
	mut f := Font{}
	f.bold = bool_child(n, 'b')
	f.italic = bool_child(n, 'i')
	f.strike = bool_child(n, 'strike')
	f.outline = bool_child(n, 'outline')
	f.shadow = bool_child(n, 'shadow')
	f.condense = bool_child(n, 'condense')
	f.extend = bool_child(n, 'extend')
	if u := n.child('u') {
		f.underline = if u.has_attr('val') { u.attr('val') } else { 'single' }
	}
	if c := n.child('vertAlign') {
		f.vert_align = c.attr('val')
	}
	if c := n.child('sz') {
		f.size = c.attr('val').f64()
	}
	if c := n.child('color') {
		f.color = parse_color(c)
	}
	if c := n.child('rFont') {
		f.name = c.attr('val')
	}
	if c := n.child('family') {
		f.family = c.attr('val').int()
	}
	if c := n.child('charset') {
		f.charset = c.attr('val').int()
	}
	if c := n.child('scheme') {
		f.scheme = c.attr('val')
	}
	return f
}

// ---------------------------------------------------------------- workbook.xml

fn (mut c ReadCtx) load_workbook_xml(wb_part string, by_id map[string]RawRel) ! {
	doc := c.text(wb_part)!
	root := xml.parse(doc)!
	c.ns_decls = collect_ns(root.attrs)
	mut wb := c.wb
	if pr := root.child('workbookPr') {
		wb.date1904 = attr_bool(pr.attr('date1904'))
		wb.code_name = pr.attr('codeName')
	}
	if pt := root.child('workbookProtection') {
		wb.protection.lock_structure = attr_bool(pt.attr('lockStructure'))
		wb.protection.lock_windows = attr_bool(pt.attr('lockWindows'))
		wb.protection.lock_revision = attr_bool(pt.attr('lockRevision'))
		wb.protection.password = pt.attr('workbookPassword')
		wb.protection.algorithm_name = pt.attr('workbookAlgorithmName')
		wb.protection.hash_value = pt.attr('workbookHashValue')
		wb.protection.salt_value = pt.attr('workbookSaltValue')
		wb.protection.spin_count = pt.attr('workbookSpinCount').int()
	}
	if bv := root.child('bookViews') {
		if v := bv.child('workbookView') {
			wb.view.active_tab = v.attr('activeTab').int()
			wb.view.first_sheet = v.attr('firstSheet').int()
			if v.has_attr('tabRatio') {
				wb.view.tab_ratio = v.attr('tabRatio').int()
			}
			if v.has_attr('windowWidth') {
				wb.view.window_width = v.attr('windowWidth').int()
			}
			if v.has_attr('windowHeight') {
				wb.view.window_height = v.attr('windowHeight').int()
			}
			wb.view.x_window = v.attr('xWindow').int()
			wb.view.y_window = v.attr('yWindow').int()
			wb.view.minimized = attr_bool(v.attr('minimized'))
			if v.has_attr('showHorizontalScroll') {
				wb.view.show_horizontal_scroll = attr_bool(v.attr('showHorizontalScroll'))
			}
			if v.has_attr('showVerticalScroll') {
				wb.view.show_vertical_scroll = attr_bool(v.attr('showVerticalScroll'))
			}
			if v.has_attr('showSheetTabs') {
				wb.view.show_sheet_tabs = attr_bool(v.attr('showSheetTabs'))
			}
		}
	}
	if cp := root.child('calcPr') {
		if cp.has_attr('calcId') {
			wb.calc.calc_id = cp.attr('calcId').int()
		}
		wb.calc.calc_mode = cp.attr('calcMode')
		wb.calc.full_calc_on_load = attr_bool(cp.attr('fullCalcOnLoad'))
		wb.calc.iterate = attr_bool(cp.attr('iterate'))
		wb.calc.iterate_count = cp.attr('iterateCount').int()
		wb.calc.precision_as_displayed = cp.attr('fullPrecision') == '0'
	} else {
		wb.calc.full_calc_on_load = true
	}
	// raw, unmodelled workbook children
	for n in root.children {
		match n.name {
			'functionGroups', 'externalReferences', 'oleSize', 'customWorkbookViews',
			'pivotCaches', 'smartTagPr', 'smartTagTypes', 'webPublishing', 'fileRecoveryPr',
			'webPublishObjects', 'extLst' {
				wb.raw[n.name] = c.serialize_raw(n)
			}
			else {}
		}
	}
	// sheets
	sheets_node := root.child('sheets') or { return error('openvxl: workbook has no <sheets>') }
	for sn in sheets_node.all('sheet') {
		name := sn.attr('name')
		rid := sn.attr_ns('r', 'id')
		mut rel := by_id[rid] or {
			// tolerate a different prefix for the relationships namespace
			mut found := RawRel{}
			for a in sn.attrs {
				if a.name == 'id' && a.prefix != '' {
					found = by_id[a.value] or { RawRel{} }
				}
			}
			found
		}
		if rel.id == '' {
			return error('openvxl: sheet "${name}" has no valid relationship')
		}
		mut ws := &Worksheet{
			name: name
			wb:   wb
		}
		match sn.attr('state') {
			'hidden' { ws.state = .hidden }
			'veryHidden' { ws.state = .very_hidden }
			else {}
		}

		kind := rel_kind(rel.typ)
		if kind == 'worksheet' {
			if c.lazy {
				ws.opaque_part = rel.part
			} else {
				c.read_worksheet(mut ws, rel.part)!
			}
		} else {
			ws.opaque = true
			ws.opaque_part = rel.part
			ws.opaque_rel = rel.typ
			ws.opaque_ct = c.ct_overrides[rel.part] or { ct_chartsheet }
			c.preserve(rel.part)
		}
		wb.sheets << ws
	}
	if wb.view.active_tab >= wb.sheets.len {
		wb.view.active_tab = 0
	}
	for i, mut s in wb.sheets {
		s.view.tab_selected = i == wb.view.active_tab
	}
	// defined names
	if dns := root.child('definedNames') {
		for dn in dns.all('definedName') {
			name := dn.attr('name')
			local := if dn.has_attr('localSheetId') { dn.attr('localSheetId').int() } else { -1 }
			val := dn.content()
			if local >= 0 && local < wb.sheets.len {
				mut s := wb.sheets[local]
				if name == '_xlnm.Print_Area' {
					s.print_area = val
					continue
				}
				if name == '_xlnm.Print_Titles' {
					for part in split_top_level_commas(val) {
						bare := part.all_after_last('!')
						if is_row_span(bare) {
							s.print_titles_rows = bare
						} else if bare.len > 0 {
							s.print_titles_cols = bare
						}
					}
					continue
				}
				if name == '_xlnm._FilterDatabase' {
					continue
				}
			}
			wb.defined_names << DefinedName{
				name:        name
				value:       val
				local_sheet: local
				hidden:      attr_bool(dn.attr('hidden'))
				comment:     dn.attr('comment')
			}
		}
	}
}

fn is_row_span(s string) bool {
	t := s.replace('$', '')
	parts := t.split(':')
	if parts.len != 2 {
		return false
	}
	return parts[0].len > 0 && parts[0][0] >= `0` && parts[0][0] <= `9`
}

fn split_top_level_commas(s string) []string {
	mut out := []string{}
	mut in_q := false
	mut start := 0
	for i, ch in s {
		if ch == `'` {
			in_q = !in_q
		} else if ch == `,` && !in_q {
			out << s[start..i]
			start = i + 1
		}
	}
	out << s[start..]
	return out
}

fn (c &ReadCtx) epoch() xdate.Epoch {
	return if c.wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
}
