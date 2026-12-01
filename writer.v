module openvxl

import os
import time
import openvxl.zip
import openvxl.xml
import openvxl.coord
import openvxl.xdate

// Packager assembles the OPC package while a workbook is being saved.
struct PendingFile {
	name string
	data []u8
	// precompressed members carry a finished raw deflate stream
	packed bool
	crc    u32
	size   u64
}

struct Packager {
mut:
	wb            &Workbook
	files         []PendingFile
	level         int = 6
	ct            ContentTypes
	namer         PartNamer
	sst           SharedStrings
	media         map[string]string // image bytes key -> part name
	pivot_caches  []PivotCacheRef
	next_cache_id int = 1
	// overrides replace the bytes of a preserved part for this save only
	overrides map[string][]u8
}

fn (mut p Packager) add_part(name string, content_type string, data []u8) ! {
	p.files << PendingFile{
		name: name
		data: data
	}
	if content_type != '' {
		p.ct.add_override(name, content_type)
	}
}

fn (mut p Packager) add_xml(name string, content_type string, doc string) ! {
	p.add_part(name, content_type, doc.bytes())!
}

fn utc_now_w3c() string {
	t := time.utc()
	return '${t.year:04}-${t.month:02}-${t.day:02}T${t.hour:02}:${t.minute:02}:${t.second:02}Z'
}

// ---------------------------------------------------------------- docProps

fn core_props_xml(p DocProps) string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('cp:coreProperties', 'xmlns:cp', ns_cp, 'xmlns:dc', ns_dc, 'xmlns:dcterms', ns_dcterms,
		'xmlns:dcmitype', ns_dcmitype, 'xmlns:xsi', ns_xsi)
	if p.title != '' {
		w.elem('dc:title', p.title)
	}
	if p.subject != '' {
		w.elem('dc:subject', p.subject)
	}
	if p.creator != '' {
		w.elem('dc:creator', p.creator)
	}
	if p.keywords != '' {
		w.elem('cp:keywords', p.keywords)
	}
	if p.description != '' {
		w.elem('dc:description', p.description)
	}
	if p.last_modified_by != '' {
		w.elem('cp:lastModifiedBy', p.last_modified_by)
	}
	if p.revision != '' {
		w.elem('cp:revision', p.revision)
	}
	if p.category != '' {
		w.elem('cp:category', p.category)
	}
	if p.content_status != '' {
		w.elem('cp:contentStatus', p.content_status)
	}
	if p.language != '' {
		w.elem('dc:language', p.language)
	}
	if p.identifier != '' {
		w.elem('dc:identifier', p.identifier)
	}
	if p.version != '' {
		w.elem('cp:version', p.version)
	}
	now := utc_now_w3c()
	w.elem('dcterms:created', if p.created != '' { p.created } else { now }, 'xsi:type',
		'dcterms:W3CDTF')
	w.elem('dcterms:modified', if p.modified != '' { p.modified } else { now }, 'xsi:type',
		'dcterms:W3CDTF')
	return w.str()
}

fn app_props_xml(p DocProps, sheet_names []string) string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('Properties', 'xmlns', ns_ep, 'xmlns:vt', ns_vt)
	w.elem('Application', p.application)
	w.elem('DocSecurity', '${p.doc_security}')
	w.elem('ScaleCrop', if p.scale_crop { 'true' } else { 'false' })
	w.start('HeadingPairs')
	w.start('vt:vector', 'size', '2', 'baseType', 'variant')
	w.start('vt:variant')
	w.elem('vt:lpstr', 'Worksheets')
	w.end()
	w.start('vt:variant')
	w.elem('vt:i4', '${sheet_names.len}')
	w.end()
	w.end()
	w.end()
	w.start('TitlesOfParts')
	w.start('vt:vector', 'size', '${sheet_names.len}', 'baseType', 'lpstr')
	for n in sheet_names {
		w.elem('vt:lpstr', n)
	}
	w.end()
	w.end()
	if p.manager != '' {
		w.elem('Manager', p.manager)
	}
	if p.company != '' {
		w.elem('Company', p.company)
	}
	w.elem('LinksUpToDate', if p.links_up_to_date { 'true' } else { 'false' })
	w.elem('SharedDoc', if p.shared_doc { 'true' } else { 'false' })
	w.elem('HyperlinksChanged', if p.hyperlinks_changed { 'true' } else { 'false' })
	w.elem('AppVersion', p.app_version)
	return w.str()
}

fn custom_props_xml(props []CustomProp) string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('Properties', 'xmlns', ns_cust, 'xmlns:vt', ns_vt)
	for i, cp in props {
		w.start('property', 'fmtid', '{D5CDD505-2E9C-101B-9397-08002B2CF9AE}', 'pid', '${i + 2}',
			'name', cp.name)
		match cp.value {
			string { w.elem('vt:lpwstr', cp.value) }
			int { w.elem('vt:i4', '${cp.value}') }
			i64 { w.elem('vt:i8', '${cp.value}') }
			f64 { w.elem('vt:r8', num_to_str(cp.value)) }
			bool { w.elem('vt:bool', if cp.value { 'true' } else { 'false' }) }
			else { w.elem('vt:lpwstr', cp.value.str()) }
		}

		w.end()
	}
	return w.str()
}

// ---------------------------------------------------------------- workbook.xml

fn abs_ref(ref string) string {
	// "A1:B2" -> "$A$1:$B$2"; sheet qualified refs are kept
	sheet, rest, has := coord.split_sheet_ref(ref)
	r := coord.parse_range(rest) or { return ref }
	a := r.abs_str()
	return if has { coord.join_sheet_ref(sheet, a) } else { a }
}

fn (wb &Workbook) auto_defined_names() []DefinedName {
	mut out := []DefinedName{}
	for i, ws in wb.sheets {
		if ws.opaque {
			continue
		}
		q := coord.quote_sheet_name(ws.name)
		if ws.print_area != '' {
			mut ref := ws.print_area
			if !ref.contains('!') {
				mut parts := []string{}
				for p in ref.split(',') {
					parts << '${q}!${abs_ref(p.trim_space())}'
				}
				ref = parts.join(',')
			}
			out << DefinedName{
				name:        '_xlnm.Print_Area'
				value:       ref
				local_sheet: i
			}
		}
		if ws.print_titles_rows != '' || ws.print_titles_cols != '' {
			mut parts := []string{}
			if ws.print_titles_cols != '' {
				parts << '${q}!${abs_titles(ws.print_titles_cols)}'
			}
			if ws.print_titles_rows != '' {
				parts << '${q}!${abs_titles(ws.print_titles_rows)}'
			}
			out << DefinedName{
				name:        '_xlnm.Print_Titles'
				value:       parts.join(',')
				local_sheet: i
			}
		}
		if ws.auto_filter.ref != '' {
			out << DefinedName{
				name:        '_xlnm._FilterDatabase'
				value:       '${q}!${abs_ref(ws.auto_filter.ref)}'
				local_sheet: i
				hidden:      true
			}
		}
	}
	return out
}

// abs_titles converts "1:2" / "A:B" to "$1:$2" / "$A:$B".
fn abs_titles(s string) string {
	if s.contains('$') {
		return s
	}
	parts := s.split(':')
	if parts.len == 2 {
		return '$${parts[0]}:$${parts[1]}'
	}
	return '$${s}'
}

fn workbook_xml(wb &Workbook, sheet_rids []string, sheet_ids []int, pivot_caches []PivotCacheRef) string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('workbook', 'xmlns', ns_main, 'xmlns:r', ns_r)
	w.empty('fileVersion', 'appName', 'xl', 'lastEdited', '7', 'lowestEdited', '7', 'rupBuild',
		'22228')
	mut pr := []string{}
	if wb.date1904 {
		pr << ['date1904', '1']
	}
	pr << ['defaultThemeVersion', '166925']
	if wb.code_name != '' {
		pr << ['codeName', wb.code_name]
	}
	w.empty('workbookPr', ...pr)
	pt := wb.protection
	if pt.lock_structure || pt.lock_windows || pt.lock_revision {
		mut a := []string{}
		if pt.lock_structure {
			a << ['lockStructure', '1']
		}
		if pt.lock_windows {
			a << ['lockWindows', '1']
		}
		if pt.lock_revision {
			a << ['lockRevision', '1']
		}
		if pt.password != '' {
			a << ['workbookPassword', pt.password]
		}
		if pt.hash_value != '' {
			a << ['workbookAlgorithmName', pt.algorithm_name, 'workbookHashValue', pt.hash_value,
				'workbookSaltValue', pt.salt_value, 'workbookSpinCount', '${pt.spin_count}']
		}
		w.empty('workbookProtection', ...a)
	}
	v := wb.view
	mut va := []string{}
	if v.x_window != 0 {
		va << ['xWindow', '${v.x_window}']
	}
	if v.y_window != 0 {
		va << ['yWindow', '${v.y_window}']
	}
	va << ['windowWidth', '${v.window_width}', 'windowHeight', '${v.window_height}']
	if v.minimized {
		va << ['minimized', '1']
	}
	if !v.show_horizontal_scroll {
		va << ['showHorizontalScroll', '0']
	}
	if !v.show_vertical_scroll {
		va << ['showVerticalScroll', '0']
	}
	if !v.show_sheet_tabs {
		va << ['showSheetTabs', '0']
	}
	if v.tab_ratio != 600 {
		va << ['tabRatio', '${v.tab_ratio}']
	}
	if v.first_sheet > 0 {
		va << ['firstSheet', '${v.first_sheet}']
	}
	if v.active_tab > 0 {
		va << ['activeTab', '${v.active_tab}']
	}
	w.start('bookViews')
	w.empty('workbookView', ...va)
	w.end()
	w.start('sheets')
	for i, ws in wb.sheets {
		mut a := ['name', ws.name, 'sheetId', '${sheet_ids[i]}']
		if ws.state != .visible {
			a << ['state', ws.state.attr()]
		}
		a << ['r:id', sheet_rids[i]]
		w.empty('sheet', ...a)
	}
	w.end()
	w.raw(wb.raw['functionGroups'] or { '' })
	w.raw(wb.raw['externalReferences'] or { '' })
	mut names := []DefinedName{}
	names << wb.defined_names
	names << wb.auto_defined_names()
	if names.len > 0 {
		w.start('definedNames')
		for dn in names {
			mut a := ['name', dn.name]
			if dn.local_sheet >= 0 {
				a << ['localSheetId', '${dn.local_sheet}']
			}
			if dn.hidden {
				a << ['hidden', '1']
			}
			if dn.comment != '' {
				a << ['comment', dn.comment]
			}
			w.elem('definedName', dn.value, ...a)
		}
		w.end()
	}
	c := wb.calc
	mut ca := ['calcId', '${c.calc_id}']
	if c.calc_mode != '' {
		ca << ['calcMode', c.calc_mode]
	}
	if c.full_calc_on_load {
		ca << ['fullCalcOnLoad', '1']
	}
	if c.iterate {
		ca << ['iterate', '1']
		if c.iterate_count > 0 {
			ca << ['iterateCount', '${c.iterate_count}']
		}
	}
	if c.precision_as_displayed {
		ca << ['fullPrecision', '0']
	}
	w.empty('calcPr', ...ca)
	w.raw(wb.raw['oleSize'] or { '' })
	w.raw(wb.raw['customWorkbookViews'] or { '' })
	if pivot_caches.len > 0 {
		existing_pc := wb.raw['pivotCaches'] or { '' }
		if existing_pc != '' && existing_pc.contains('</pivotCaches>') {
			mut extra := ''
			for pc in pivot_caches {
				extra += '<pivotCache cacheId="${pc.cache_id}" r:id="${pc.rid}"/>'
			}
			w.raw(existing_pc.replace('</pivotCaches>', extra + '</pivotCaches>'))
		} else {
			w.start('pivotCaches')
			for pc in pivot_caches {
				w.empty('pivotCache', 'cacheId', '${pc.cache_id}', 'r:id', pc.rid)
			}
			w.end()
		}
	} else {
		w.raw(wb.raw['pivotCaches'] or { '' })
	}
	w.raw(wb.raw['smartTagPr'] or { '' })
	w.raw(wb.raw['smartTagTypes'] or { '' })
	w.raw(wb.raw['webPublishing'] or { '' })
	w.raw(wb.raw['fileRecoveryPr'] or { '' })
	w.raw(wb.raw['webPublishObjects'] or { '' })
	w.raw(wb.raw['extLst'] or { '' })
	return w.str()
}

// ---------------------------------------------------------------- save

// to_bytes serialises the workbook to an .xlsx archive in memory.
pub fn (mut wb Workbook) to_bytes() ![]u8 {
	if wb.sheets.len == 0 {
		return error('openvxl: a workbook needs at least one sheet before it can be saved')
	}
	if wb.view.active_tab < 0 || wb.view.active_tab >= wb.sheets.len {
		wb.view.active_tab = 0
	}
	mut p := Packager{
		wb: wb
		ct: new_content_types()
	}
	for name, _ in wb.parts {
		p.namer.reserve(name)
	}
	// ---- worksheets (generate first: they feed the shared string table)
	mut root_rels := []RawRel{}
	mut wb_rels := wb.wb_rels.clone()
	mut sheet_rids := []string{}
	mut sheet_ids := []int{}
	mut next_sheet_id := 1
	p.assign_object_ids()
	wb.fix_date_styles()
	for i in 0 .. wb.sheets.len {
		mut ws := wb.sheets[i]
		mut part := ''
		mut rel_type := rel_worksheet
		if ws.is_chart_sheet {
			part = p.namer.next('xl/chartsheets', 'sheet', 'xml')
			p.write_chart_sheet(mut ws, part, i == wb.view.active_tab)!
			rel_type = rel_chartsheet
		} else if ws.opaque {
			part = ws.opaque_part
			rel_type = ws.opaque_rel
		} else {
			part = p.namer.next('xl/worksheets', 'sheet', 'xml')
			p.write_worksheet(mut ws, part, i, mut wb_rels)!
		}
		rid := next_rid(wb_rels)
		wb_rels << RawRel{
			id:     rid
			typ:    rel_type
			part:   part
			target: part
		}
		sheet_rids << rid
		sheet_ids << next_sheet_id
		next_sheet_id++
	}
	// ---- styles, theme, shared strings
	mut rid := next_rid(wb_rels)
	wb_rels << RawRel{
		id:     rid
		typ:    rel_styles
		part:   'xl/styles.xml'
		target: 'xl/styles.xml'
	}
	p.add_xml('xl/styles.xml', ct_styles, wb.styles.to_xml())!
	rid = next_rid(wb_rels)
	wb_rels << RawRel{
		id:     rid
		typ:    rel_theme
		part:   'xl/theme/theme1.xml'
		target: 'xl/theme/theme1.xml'
	}
	theme := if wb.theme != '' { wb.theme } else { default_theme_xml() }
	p.add_xml('xl/theme/theme1.xml', ct_theme, theme)!
	if p.sst.items.len > 0 {
		rid = next_rid(wb_rels)
		wb_rels << RawRel{
			id:     rid
			typ:    rel_shared_strings
			part:   'xl/sharedStrings.xml'
			target: 'xl/sharedStrings.xml'
		}
		p.add_xml('xl/sharedStrings.xml', ct_shared_strings, p.sst.to_xml())!
	}
	// ---- workbook
	macro := wb.macro_enabled
	p.add_xml('xl/workbook.xml', if macro { ct_workbook_macro } else { ct_workbook }, workbook_xml(wb,
		sheet_rids, sheet_ids, p.pivot_caches))!
	p.add_xml('xl/_rels/workbook.xml.rels', '', rels_xml(wb_rels, 'xl/workbook.xml'))!
	// ---- document properties
	mut props := wb.props
	props.modified = utc_now_w3c()
	if props.created == '' {
		props.created = props.modified
	}
	root_rels << RawRel{
		id:     'rId1'
		typ:    rel_workbook
		target: 'xl/workbook.xml'
		part:   'xl/workbook.xml'
	}
	root_rels << RawRel{
		id:     'rId2'
		typ:    rel_core
		target: 'docProps/core.xml'
		part:   'docProps/core.xml'
	}
	root_rels << RawRel{
		id:     'rId3'
		typ:    rel_app
		target: 'docProps/app.xml'
		part:   'docProps/app.xml'
	}
	p.add_xml('docProps/core.xml', ct_core, core_props_xml(props))!
	p.add_xml('docProps/app.xml', ct_app, app_props_xml(props, wb.sheet_names()))!
	if wb.custom_props.len > 0 {
		root_rels << RawRel{
			id:     'rId4'
			typ:    rel_custom
			target: 'docProps/custom.xml'
			part:   'docProps/custom.xml'
		}
		p.add_xml('docProps/custom.xml', ct_custom, custom_props_xml(wb.custom_props))!
	}
	p.add_xml('_rels/.rels', '', rels_xml(root_rels, ''))!
	// ---- preserved parts (charts, pivots, media, vba ... we do not interpret)
	mut names := wb.parts.keys()
	names.sort()
	for name in names {
		p.files << PendingFile{
			name: name
			data: p.overrides[name] or { wb.parts[name] }
		}
		if ctype := wb.part_types[name] {
			p.ct.add_override(name, ctype)
		} else if name.contains('.') && !name.ends_with('.rels') {
			ext := name.all_after_last('.')
			if ext != 'xml' {
				p.ct.add_default(ext, image_or_binary_type(ext))
			}
		}
	}
	// ---- [Content_Types].xml goes first for maximum reader compatibility
	mut zw := zip.new_writer()
	zw.level = p.level
	zw.add('[Content_Types].xml', p.ct.to_xml().bytes())!
	for f in p.files {
		if f.packed {
			zw.add_precompressed(f.name, f.data, f.crc, f.size)!
		} else {
			zw.add(f.name, f.data)!
		}
	}
	return zw.finish()!
}

fn image_or_binary_type(ext string) string {
	t := image_content_type(ext)
	if t != 'application/octet-stream' {
		return t
	}
	return match ext.to_lower() {
		'bin' { 'application/vnd.ms-office.vbaProject' }
		'vml' { ct_vml }
		else { 'application/octet-stream' }
	}
}

// save writes the workbook to path (or to the path it was opened from when path is "").
pub fn (mut wb Workbook) save(path string) ! {
	target := if path != '' { path } else { wb.path }
	if target == '' {
		return error('openvxl: no file name given and the workbook was not opened from a file')
	}
	data := wb.to_bytes()!
	os.write_file_array(target, data) or { return error('openvxl: cannot write ${target}: ${err}') }
	wb.path = target
}

// ---------------------------------------------------------------- per-sheet parts

fn (mut p Packager) assign_object_ids() {
	mut chart_id := 1
	mut pic_id := 1
	for mut ws in p.wb.sheets {
		for mut c in ws.charts {
			c.id = chart_id
			chart_id++
		}
		for mut pic in ws.pictures {
			pic.id = pic_id
			pic_id++
		}
	}
	// table ids must be unique across the workbook; names too
	mut tid := 1
	for mut ws in p.wb.sheets {
		for mut t in ws.tables {
			t.id = tid
			tid++
		}
	}
}

fn (mut p Packager) write_worksheet(mut ws Worksheet, part string, index int, mut wb_rels []RawRel) ! {
	mut wb := p.wb
	mut rels := ws.preserved_rels.clone()
	mut links := SheetLinks{}
	// external hyperlinks need relationships
	for i, h in ws.hyperlinks {
		if h.target != '' {
			rid := next_rid(rels)
			rels << RawRel{
				id:       rid
				typ:      rel_hyperlink
				target:   h.target
				external: true
			}
			links.hyperlink_rids[i] = rid
		}
	}
	// drawing (pictures + charts + shapes, possibly merged into a preserved drawing)
	if ws.pictures.len > 0 || ws.charts.len > 0 || ws.shapes.len > 0 || ws.preserved_drawing != '' {
		links.drawing_rid = p.write_drawing(mut ws, mut rels)!
	}
	// sheet background picture
	if ws.background_data.len > 0 {
		bg_part := p.media_part(ws.background_data, ws.background_ext)!
		rid := next_rid(rels)
		rels << RawRel{
			id:     rid
			typ:    rel_image
			part:   bg_part
			target: bg_part
		}
		links.bg_rid = rid
	}
	// comments + legacy VML
	if ws.comments.len > 0 {
		links.legacy_rid = p.write_comments(mut ws, mut rels)!
	}
	// tables
	for mut t in ws.tables {
		rid := p.write_table(mut ws, mut t, mut rels)!
		links.table_rids << rid
	}
	// pivot tables
	if ws.pivot_tables.len > 0 {
		p.write_pivot_tables(mut ws, mut rels, mut wb_rels)!
	}
	selected := index == wb.view.active_tab
	if !isnil(ws.stream) {
		tail := sheet_tail(mut wb, mut ws, &links)
		packed, crc, size := ws.stream.snapshot(ws, tail)
		p.files << PendingFile{
			name:   part
			data:   packed
			packed: true
			crc:    crc
			size:   size
		}
		p.ct.add_override(part, ct_worksheet)
	} else {
		doc := sheet_xml(mut wb, mut ws, mut p.sst, &links, selected)
		p.add_xml(part, ct_worksheet, doc)!
	}
	if rels.len > 0 {
		p.add_xml(rels_part_name(part), '', rels_xml(rels, part))!
	}
}

fn (mut p Packager) write_comments(mut ws Worksheet, mut rels []RawRel) !string {
	idx := p.namer.next('xl', 'comments', 'xml')
	mut authors := []string{}
	for c in ws.comments {
		if c.author !in authors {
			authors << c.author
		}
	}
	mut w := xml.new_writer()
	w.declaration()
	w.start('comments', 'xmlns', ns_main)
	w.start('authors')
	for a in authors {
		w.elem('author', a)
	}
	w.end()
	w.start('commentList')
	for c in ws.comments {
		w.start('comment', 'ref', c.ref, 'authorId', '${authors.index(c.author)}')
		w.start('text')
		if c.has_rich {
			for run in c.rich.runs {
				w.start('r')
				if run.has_font {
					mut rw := xml.new_writer()
					write_run_props(mut rw, run.font)
					w.raw(rw.str())
				}
				mut sb_attr := []string{}
				if needs_preserve(run.text) {
					sb_attr << ['xml:space', 'preserve']
				}
				w.elem('t', protect_x_escapes(run.text), ...sb_attr)
				w.end()
			}
		} else {
			mut sb_attr := []string{}
			if needs_preserve(c.text) {
				sb_attr << ['xml:space', 'preserve']
			}
			w.elem('t', protect_x_escapes(c.text), ...sb_attr)
		}
		w.end()
		w.end()
	}
	w.end()
	p.add_xml(idx, ct_comments, w.str())!
	rid := next_rid(rels)
	rels << RawRel{
		id:     rid
		typ:    rel_comments
		part:   idx
		target: idx
	}
	// VML shapes
	vml := p.namer.next('xl/drawings', 'vmlDrawing', 'vml')
	p.add_part(vml, '', comments_vml(ws.comments).bytes())!
	p.ct.add_default('vml', ct_vml)
	vrid := next_rid(rels)
	rels << RawRel{
		id:     vrid
		typ:    rel_vml
		part:   vml
		target: vml
	}
	return vrid
}

fn comments_vml(comments []Comment) string {
	mut w := xml.new_writer()
	w.start('xml', 'xmlns:v', ns_vml, 'xmlns:o', ns_vml_o, 'xmlns:x', ns_vml_x)
	w.start('o:shapelayout', 'v:ext', 'edit')
	w.empty('o:idmap', 'v:ext', 'edit', 'data', '1')
	w.end()
	w.start('v:shapetype', 'id', '_x0000_t202', 'coordsize', '21600,21600', 'o:spt', '202', 'path',
		'm,l,21600r21600,l21600,xe')
	w.empty('v:stroke', 'joinstyle', 'miter')
	w.empty('v:path', 'gradientshapeok', 't', 'o:connecttype', 'rect')
	w.end()
	for i, c in comments {
		cell := coord.parse_cell_ref(c.ref) or { continue }
		left := cell.col // 0-based col + 1
		top := if cell.row - 2 < 0 { 0 } else { cell.row - 2 }
		cols_w := c.width / 64 + 1
		rows_h := c.height / 20 + 1
		w.start('v:shape', 'id', '_x0000_s${1025 + i}', 'type', '#_x0000_t202', 'style', 'position:absolute;margin-left:59.25pt;margin-top:1.5pt;width:${c.width}px;height:${c.height}px;z-index:${
			i + 1};visibility:${if c.visible {
			'visible'
		} else {
			'hidden'
		}}', 'fillcolor', '#ffffe1', 'o:insetmode', 'auto')
		w.empty('v:fill', 'color2', '#ffffe1')
		w.empty('v:shadow', 'on', 't', 'color', 'black', 'obscured', 't')
		w.empty('v:path', 'o:connecttype', 'none')
		w.start('v:textbox', 'style', 'mso-direction-alt:auto')
		w.raw('<div style="text-align:left"></div>')
		w.end()
		w.start('x:ClientData', 'ObjectType', 'Note')
		w.empty('x:MoveWithCells')
		w.empty('x:SizeWithCells')
		w.elem('x:Anchor', '${left}, 15, ${top}, 2, ${left + cols_w}, 15, ${top + rows_h}, 4')
		w.elem('x:AutoFill', 'False')
		w.elem('x:Row', '${cell.row - 1}')
		w.elem('x:Column', '${cell.col - 1}')
		if c.visible {
			w.empty('x:Visible')
		}
		w.end()
		w.end()
	}
	return w.str()
}

fn (mut p Packager) write_table(mut ws Worksheet, mut t Table, mut rels []RawRel) !string {
	r := coord.parse_range(t.ref)!
	// make sure the header cells carry the column names
	mut cols := t.columns.clone()
	if cols.len == 0 || cols.len != r.cols() {
		cols = []TableColumn{}
		for i in 0 .. r.cols() {
			mut nm := ''
			if t.show_header_row {
				v := ws.get(r.min_row, r.min_col + i)
				nm = if v is Empty { '' } else { v.str() }
			}
			if nm == '' {
				nm = 'Column${i + 1}'
			}
			cols << TableColumn{
				name: nm
			}
		}
	}
	if t.show_header_row {
		for i, c in cols {
			cur := ws.get(r.min_row, r.min_col + i)
			if cur is Empty || cur.str() != c.name {
				ws.set_text(r.min_row, r.min_col + i, c.name)!
			}
		}
	}
	t.columns = cols
	name := if t.name != '' { t.name } else { 'Table${t.id}' }
	display := if t.display_name != '' { t.display_name } else { name }
	part := p.namer.next('xl/tables', 'table', 'xml')
	mut a := ['xmlns', ns_main, 'id', '${t.id}', 'name', name, 'displayName', display, 'ref', t.ref]
	if !t.show_header_row {
		a << ['headerRowCount', '0']
	}
	if t.totals_row {
		a << ['totalsRowCount', '1']
	} else {
		a << ['totalsRowShown', '0']
	}
	mut w := xml.new_writer()
	w.declaration()
	w.start('table', ...a)
	if t.has_autofilter && t.show_header_row {
		auto_ref := if t.totals_row {
			coord.Range{r.min_col, r.min_row, r.max_col, r.max_row - 1}.str()
		} else {
			t.ref
		}
		w.empty('autoFilter', 'ref', auto_ref)
	}
	w.start('tableColumns', 'count', '${cols.len}')
	for i, c in cols {
		mut ca := ['id', '${i + 1}', 'name', c.name]
		if c.totals_function != '' {
			ca << ['totalsRowFunction', c.totals_function]
		}
		if c.totals_label != '' {
			ca << ['totalsRowLabel', c.totals_label]
		}
		if c.calculated_formula != '' {
			w.start('tableColumn', ...ca)
			w.elem('calculatedColumnFormula', c.calculated_formula)
			w.end()
		} else {
			w.empty('tableColumn', ...ca)
		}
	}
	w.end()
	w.empty('tableStyleInfo', 'name', t.style_name, 'showFirstColumn', bool01(t.show_first_column),
		'showLastColumn', bool01(t.show_last_column), 'showRowStripes', bool01(t.show_row_stripes),
		'showColumnStripes', bool01(t.show_column_stripes))
	p.add_xml(part, ct_table, w.str())!
	rid := next_rid(rels)
	rels << RawRel{
		id:     rid
		typ:    rel_table
		part:   part
		target: part
	}
	return rid
}

// date_format_for picks a number format for a date/time value.
fn date_format_for(d xdate.DateTime) string {
	if d.hour == 0 && d.minute == 0 && d.second == 0 && d.nano == 0 {
		return 'yyyy-mm-dd'
	}
	if d.year <= 1900 {
		return 'h:mm:ss'
	}
	return 'yyyy-mm-dd h:mm:ss'
}

// fix_date_styles gives every date/time cell a date number format; without
// one Excel would display the raw serial number.
fn (mut wb Workbook) fix_date_styles() {
	mut cache := map[string]int{}
	for mut ws in wb.sheets {
		for _, mut r in ws.rows {
			for mut c in r.cells {
				mut dt := xdate.DateTime{}
				match c.value {
					xdate.DateTime {
						dt = c.value
					}
					time.Time {
						dt = xdate.from_time(c.value)
					}
					else {
						continue
					}
				}

				if wb.styles.is_date_xf(c.style) {
					continue
				}
				code := date_format_for(dt)
				key := '${c.style}|${code}'
				if key in cache {
					c.style = cache[key]
					continue
				}
				mut st := wb.styles.style_of(c.style)
				st.num_fmt = code
				id := wb.styles.register(st)
				cache[key] = id
				c.style = id
			}
		}
	}
}
