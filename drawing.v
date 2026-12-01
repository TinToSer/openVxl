module openvxl

import os
import hash.fnv1a
import openvxl.xml
import openvxl.coord

// ---------------------------------------------------------------- public API

// add_picture embeds an image.  Set Picture.cell, .data and .ext (use
// add_picture_file to load a file and detect everything automatically).
pub fn (mut ws Worksheet) add_picture(pic Picture) ! {
	if pic.data.len == 0 {
		return error('openvxl: picture has no data')
	}
	mut p := pic
	info := image_info(p.data)!
	if info.ext == 'svg' {
		return error('openvxl: SVG pictures need a PNG fallback and are not supported; convert to PNG first')
	}
	if p.ext == '' {
		p.ext = info.ext
	}
	p.ext = p.ext.to_lower().trim_left('.')
	if p.ext == 'jpg' {
		p.ext = 'jpeg'
	}
	coord.parse_cell_ref(p.cell)!
	if p.width == 0 {
		p.width = int(f64(info.width) * p.scale_x)
	}
	if p.height == 0 {
		p.height = int(f64(info.height) * p.scale_y)
	}
	if p.width <= 0 || p.height <= 0 {
		return error('openvxl: picture has an invalid size')
	}
	ws.pictures << p
}

// add_picture_file loads an image file and places it at the given cell.
pub fn (mut ws Worksheet) add_picture_file(cell string, path string) ! {
	data := os.read_bytes(path) or { return error('openvxl: cannot read ${path}: ${err}') }
	ws.add_picture(Picture{
		cell: cell
		data: data
		name: os.file_name(path)
	})!
}

// add_chart places a chart on the sheet.
pub fn (mut ws Worksheet) add_chart(c Chart) ! {
	coord.parse_cell_ref(c.cell)!
	if c.series.len == 0 {
		return error('openvxl: a chart needs at least one series')
	}
	for s in c.series {
		if s.values == '' {
			return error('openvxl: every chart series needs a values range')
		}
	}
	ws.charts << c
}

// ---------------------------------------------------------------- anchoring

struct Anchor {
mut:
	from_col     int
	from_col_off i64
	from_row     int
	from_row_off i64
	to_col       int
	to_col_off   i64
	to_row       int
	to_row_off   i64
	cx           i64
	cy           i64
}

fn (ws &Worksheet) col_pixels(col int) int {
	if cd := ws.col_dim(col) {
		if cd.hidden {
			return 0
		}
	}
	return coord.col_width_to_pixels(ws.col_width(col))
}

fn (ws &Worksheet) row_pixels(row int) int {
	if r := ws.rows[row] {
		if r.hidden {
			return 0
		}
	}
	return coord.row_height_to_pixels(ws.row_height(row))
}

// anchor_for converts a cell + pixel offset + pixel size to a two-cell anchor.
fn (ws &Worksheet) anchor_for(cell string, off_x int, off_y int, w int, h int) !Anchor {
	c := coord.parse_cell_ref(cell)!
	mut col := c.col
	mut row := c.row
	mut sx := off_x
	mut sy := off_y
	for sx >= ws.col_pixels(col) && col < coord.max_cols {
		sx -= ws.col_pixels(col)
		col++
	}
	for sy >= ws.row_pixels(row) && row < coord.max_rows {
		sy -= ws.row_pixels(row)
		row++
	}
	mut ex := sx + w
	mut ey := sy + h
	mut ecol := col
	mut erow := row
	for ex >= ws.col_pixels(ecol) && ecol < coord.max_cols {
		ex -= ws.col_pixels(ecol)
		ecol++
	}
	for ey >= ws.row_pixels(erow) && erow < coord.max_rows {
		ey -= ws.row_pixels(erow)
		erow++
	}
	return Anchor{
		from_col:     col - 1
		from_col_off: coord.pixels_to_emu(sx)
		from_row:     row - 1
		from_row_off: coord.pixels_to_emu(sy)
		to_col:       ecol - 1
		to_col_off:   coord.pixels_to_emu(ex)
		to_row:       erow - 1
		to_row_off:   coord.pixels_to_emu(ey)
		cx:           coord.pixels_to_emu(w)
		cy:           coord.pixels_to_emu(h)
	}
}

fn write_anchor_pos(mut w xml.Writer, tag string, col int, col_off i64, row int, row_off i64) {
	w.start(tag)
	w.elem('xdr:col', '${col}')
	w.elem('xdr:colOff', '${col_off}')
	w.elem('xdr:row', '${row}')
	w.elem('xdr:rowOff', '${row_off}')
	w.end()
}

// ---------------------------------------------------------------- drawing part

fn max_shape_id(doc string) int {
	mut best := 1
	mut i := 0
	for {
		j := doc.index_after_('cNvPr', i)
		if j < 0 {
			break
		}
		k := doc.index_after_('id="', j)
		if k < 0 {
			break
		}
		mut e := k + 4
		for e < doc.len && doc[e] >= `0` && doc[e] <= `9` {
			e++
		}
		n := doc[k + 4..e].int()
		if n > best {
			best = n
		}
		i = e
	}
	return best
}

fn (mut p Packager) media_part(data []u8, ext string) !string {
	key := '${data.len}-${fnv1a.sum64(data)}-${ext}'
	if part := p.media[key] {
		return part
	}
	part := p.namer.next('xl/media', 'image', ext)
	p.files << PendingFile{
		name: part
		data: data
	}
	p.ct.add_default(ext, image_content_type(ext))
	p.media[key] = part
	return part
}

// write_drawing writes (or extends) the sheet's drawing and returns the
// relationship id the worksheet must reference.
fn (mut p Packager) write_drawing(mut ws Worksheet, mut rels []RawRel) !string {
	has_new := ws.pictures.len > 0 || ws.charts.len > 0 || ws.shapes.len > 0
	if !has_new {
		return ws.preserved_drawing
	}
	mut drawing_part := ''
	mut sheet_rid := ''
	mut base_doc := ''
	mut drawing_rels := []RawRel{}
	if ws.preserved_drawing != '' {
		for r in rels {
			if r.id == ws.preserved_drawing {
				drawing_part = r.part
				sheet_rid = r.id
			}
		}
	}
	mut shape_id := 1
	if drawing_part != '' && drawing_part in p.wb.parts {
		base_doc = p.wb.parts[drawing_part].bytestr()
		shape_id = max_shape_id(base_doc)
		rname := rels_part_name(drawing_part)
		if rname in p.wb.parts {
			root := xml.parse_bytes(p.wb.parts[rname])!
			for r in root.all('Relationship') {
				external := r.attr('TargetMode').to_lower() == 'external'
				drawing_rels << RawRel{
					id:       r.attr('Id')
					typ:      r.attr('Type')
					target:   r.attr('Target')
					external: external
					part:     if external {
						''
					} else {
						resolve_target(drawing_part, r.attr('Target'))
					}
				}
			}
		}
	} else {
		drawing_part = p.namer.next('xl/drawings', 'drawing', 'xml')
	}
	mut sb := []string{}
	for pic in ws.pictures {
		part := p.media_part(pic.data, pic.ext)!
		rid := next_rid(drawing_rels)
		drawing_rels << RawRel{
			id:     rid
			typ:    rel_image
			part:   part
			target: part
		}
		shape_id++
		mut link_rid := ''
		if pic.hyperlink != '' {
			link_rid = next_rid(drawing_rels)
			drawing_rels << RawRel{
				id:       link_rid
				typ:      rel_hyperlink
				target:   pic.hyperlink
				external: true
			}
		}
		sb << picture_anchor_xml(ws, pic, rid, link_rid, shape_id)!
	}
	for c in ws.charts {
		cpart := p.write_chart(c)!
		rid := next_rid(drawing_rels)
		drawing_rels << RawRel{
			id:     rid
			typ:    rel_chart
			part:   cpart
			target: cpart
		}
		shape_id++
		sb << chart_anchor_xml(ws, c, rid, shape_id)!
	}
	for sh in ws.shapes {
		shape_id++
		sb << shape_anchor_xml(ws, sh, shape_id)!
	}
	new_anchors := sb.join('')
	mut doc := ''
	if base_doc != '' {
		// splice before the closing </...wsDr>
		idx := base_doc.last_index('</') or { return error('openvxl: malformed drawing part') }
		doc = base_doc[..idx] + new_anchors + base_doc[idx..]
	} else {
		doc =
			'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<xdr:wsDr xmlns:xdr="${ns_xdr}" xmlns:a="${ns_a}">' +
			new_anchors + '</xdr:wsDr>'
	}
	rels_doc := rels_xml(drawing_rels, drawing_part)
	if drawing_part in p.wb.parts {
		p.overrides[drawing_part] = doc.bytes()
		p.overrides[rels_part_name(drawing_part)] = rels_doc.bytes()
		return sheet_rid
	}
	p.add_xml(drawing_part, ct_drawing, doc)!
	p.add_xml(rels_part_name(drawing_part), '', rels_doc)!
	rid := next_rid(rels)
	rels << RawRel{
		id:     rid
		typ:    rel_drawing
		part:   drawing_part
		target: drawing_part
	}
	return rid
}

fn picture_anchor_xml(ws &Worksheet, pic Picture, rid string, link_rid string, id int) !string {
	a := ws.anchor_for(pic.cell, pic.offset_x, pic.offset_y, pic.width, pic.height)!
	mut w := xml.new_writer()
	edit := match pic.positioning {
		'absolute' { 'absolute' }
		'twoCell' { 'twoCell' }
		else { 'oneCell' }
	}

	w.start('xdr:twoCellAnchor', 'xmlns:xdr', ns_xdr, 'xmlns:a', ns_a, 'xmlns:r', ns_r, 'editAs',
		edit)
	write_anchor_pos(mut w, 'xdr:from', a.from_col, a.from_col_off, a.from_row, a.from_row_off)
	write_anchor_pos(mut w, 'xdr:to', a.to_col, a.to_col_off, a.to_row, a.to_row_off)
	w.start('xdr:pic')
	w.start('xdr:nvPicPr')
	name := if pic.name != '' { pic.name } else { 'Picture ${id - 1}' }
	mut ca := ['id', '${id}', 'name', name]
	if pic.alt_text != '' {
		ca << ['descr', pic.alt_text]
	}
	if pic.title != '' {
		ca << ['title', pic.title]
	}
	if link_rid != '' {
		w.start('xdr:cNvPr', ...ca)
		w.empty('a:hlinkClick', 'r:id', link_rid)
		w.end()
	} else {
		w.empty('xdr:cNvPr', ...ca)
	}
	w.start('xdr:cNvPicPr')
	w.empty('a:picLocks', 'noChangeAspect', if pic.lock_aspect { '1' } else { '0' })
	w.end()
	w.end()
	w.start('xdr:blipFill')
	w.empty('a:blip', 'r:embed', rid)
	w.start('a:stretch')
	w.empty('a:fillRect')
	w.end()
	w.end()
	w.start('xdr:spPr')
	w.start('a:xfrm')
	w.empty('a:off', 'x', '0', 'y', '0')
	w.empty('a:ext', 'cx', '${a.cx}', 'cy', '${a.cy}')
	w.end()
	w.start('a:prstGeom', 'prst', 'rect')
	w.empty('a:avLst')
	w.end()
	w.end()
	w.end()
	w.empty('xdr:clientData', ...if pic.print && pic.locked {
		[]string{}
	} else {
		['fPrintsWithSheet', if pic.print { '1' } else { '0' }, 'fLocksWithSheet', if pic.locked {
			'1'
		} else {
			'0'
		}]
	})
	return w.str()
}

fn chart_anchor_xml(ws &Worksheet, c Chart, rid string, id int) !string {
	a := ws.anchor_for(c.cell, c.offset_x, c.offset_y, c.width, c.height)!
	mut w := xml.new_writer()
	w.start('xdr:twoCellAnchor', 'xmlns:xdr', ns_xdr, 'xmlns:a', ns_a, 'xmlns:r', ns_r)
	write_anchor_pos(mut w, 'xdr:from', a.from_col, a.from_col_off, a.from_row, a.from_row_off)
	write_anchor_pos(mut w, 'xdr:to', a.to_col, a.to_col_off, a.to_row, a.to_row_off)
	w.start('xdr:graphicFrame', 'macro', '')
	w.start('xdr:nvGraphicFramePr')
	name := if c.name != '' { c.name } else { 'Chart ${id - 1}' }
	mut ca := ['id', '${id}', 'name', name]
	if c.alt_text != '' {
		ca << ['descr', c.alt_text]
	}
	w.empty('xdr:cNvPr', ...ca)
	w.empty('xdr:cNvGraphicFramePr')
	w.end()
	w.start('xdr:xfrm')
	w.empty('a:off', 'x', '0', 'y', '0')
	w.empty('a:ext', 'cx', '0', 'cy', '0')
	w.end()
	w.start('a:graphic')
	w.start('a:graphicData', 'uri', ns_c)
	w.empty('c:chart', 'xmlns:c', ns_c, 'xmlns:r', ns_r, 'r:id', rid)
	w.end()
	w.end()
	w.end()
	w.empty('xdr:clientData')
	return w.str()
}

// pictures returns the number of images placed on the sheet (new ones only).
pub fn (ws &Worksheet) picture_count() int {
	return ws.pictures.len
}
