module openvxl

import openvxl.coord
import openvxl.xml

// ---------------------------------------------------------------- Shapes & Text Boxes

// Shape defines a DrawingML shape or text box placed on a worksheet.
// `typ` accepts any OOXML preset geometry: "rect", "roundRect", "ellipse",
// "diamond", "triangle", "rightArrow", "leftArrow", "upArrow", "downArrow",
// "star5", "wedgeRoundRectCallout", "textBox" (rendered as a borderless rect), etc.
pub struct Shape {
pub mut:
	cell       string // top-left anchor cell
	typ        string = 'rect'
	text       string
	font       ChartFont
	fill_color string // "RRGGBB", "" = no fill (or default light fill for shapes)
	no_fill    bool
	line       ChartLine
	width      int = 180 // pixels
	height     int = 80
	offset_x   int
	offset_y   int
	align      string = 'ctr' // l, ctr, r, just
	valign     string = 'ctr' // t, ctr, b
	rotation   int    // degrees clockwise
	name       string
	alt_text   string
	print      bool = true
	locked     bool = true
}

// add_shape places a DrawingML shape or text box on the worksheet.
pub fn (mut ws Worksheet) add_shape(s Shape) ! {
	coord.parse_cell_ref(s.cell)!
	if s.width <= 0 || s.height <= 0 {
		return error('openvxl: shape must have positive width and height')
	}
	ws.shapes << s
}

fn shape_anchor_xml(ws &Worksheet, s Shape, id int) !string {
	a := ws.anchor_for(s.cell, s.offset_x, s.offset_y, s.width, s.height)!
	is_textbox := s.typ == 'textBox' || s.typ == 'textbox'
	geom := if is_textbox { 'rect' } else if s.typ != '' { s.typ } else { 'rect' }
	mut w := xml.new_writer()
	w.start('xdr:twoCellAnchor', 'xmlns:xdr', ns_xdr, 'xmlns:a', ns_a, 'xmlns:r', ns_r)
	write_anchor_pos(mut w, 'xdr:from', a.from_col, a.from_col_off, a.from_row, a.from_row_off)
	write_anchor_pos(mut w, 'xdr:to', a.to_col, a.to_col_off, a.to_row, a.to_row_off)
	w.start('xdr:sp', 'macro', '', 'textlink', '')
	w.start('xdr:nvSpPr')
	name := if s.name != '' { s.name } else if is_textbox { 'TextBox ${id - 1}' } else { 'Shape ${id - 1}' }
	mut ca := ['id', '${id}', 'name', name]
	if s.alt_text != '' {
		ca << ['descr', s.alt_text]
	}
	w.empty('xdr:cNvPr', ...ca)
	if is_textbox {
		w.empty('xdr:cNvSpPr', 'txBox', '1')
	} else {
		w.empty('xdr:cNvSpPr')
	}
	w.end()
	w.start('xdr:spPr')
	mut xa := []string{}
	if s.rotation != 0 {
		xa << ['rot', '${s.rotation * 60000}']
	}
	w.start('a:xfrm', ...xa)
	w.empty('a:off', 'x', '0', 'y', '0')
	w.empty('a:ext', 'cx', '${a.cx}', 'cy', '${a.cy}')
	w.end()
	w.start('a:prstGeom', 'prst', geom)
	w.empty('a:avLst')
	w.end()
	if s.no_fill {
		w.empty('a:noFill')
	} else if s.fill_color != '' {
		write_solid_fill(mut w, s.fill_color)
	} else if !is_textbox {
		write_solid_fill(mut w, '4472C4')
	} else {
		write_solid_fill(mut w, 'FFFFFF')
	}
	has_line := s.line.color != '' || s.line.width > 0 || s.line.dash != '' || s.line.none
	if has_line {
		write_line_props(mut w, s.line)
	} else if !is_textbox {
		write_line_props(mut w, ChartLine{ color: '2F528F', width: 1.0 })
	}
	w.end() // spPr
	if s.text != '' || is_textbox {
		anchor := if s.valign != '' { s.valign } else { 'ctr' }
		w.start('xdr:txBody')
		w.empty('a:bodyPr', 'vertOverflow', 'clip', 'horzOverflow', 'clip', 'wrap', 'square',
			'anchor', anchor)
		w.empty('a:lstStyle')
		align := if s.align != '' { s.align } else { 'ctr' }
		for line in s.text.split('\n') {
			w.start('a:p')
			w.empty('a:pPr', 'algn', align)
			w.start('a:r')
			mut ra := ['lang', 'en-US']
			sz := if s.font.size > 0 { int(s.font.size * 100) } else { 1100 }
			ra << ['sz', '${sz}']
			if s.font.bold {
				ra << ['b', '1']
			}
			if s.font.italic {
				ra << ['i', '1']
			}
			w.start('a:rPr', ...ra)
			if s.font.color != '' {
				write_solid_fill(mut w, s.font.color)
			} else if !is_textbox && s.fill_color == '' && !s.no_fill {
				write_solid_fill(mut w, 'FFFFFF')
			} else {
				write_solid_fill(mut w, '000000')
			}
			if s.font.name != '' {
				w.empty('a:latin', 'typeface', s.font.name)
			}
			w.end()
			w.elem('a:t', line)
			w.end()
			w.end()
		}
		w.end() // txBody
	}
	w.end() // sp
	w.empty('xdr:clientData', ...if s.print && s.locked {
		[]string{}
	} else {
		['fPrintsWithSheet', if s.print { '1' } else { '0' }, 'fLocksWithSheet', if s.locked {
			'1'
		} else {
			'0'
		}]
	})
	return w.str()
}

// ---------------------------------------------------------------- Chart Sheets

// create_chart_sheet appends a dedicated Chart Sheet (like Excel's "Move Chart
// to New Sheet" / excelize's AddChartSheet / openpyxl's create_chartsheet).
pub fn (mut wb Workbook) create_chart_sheet(name string, chart Chart) !&Worksheet {
	validate_sheet_name(name)!
	if wb.sheet_index(name) >= 0 {
		return error('openvxl: a sheet named "${name}" already exists')
	}
	if chart.series.len == 0 {
		return error('openvxl: a chart sheet needs at least one series')
	}
	mut ws := &Worksheet{
		name:              name
		wb:                wb
		is_chart_sheet:    true
		chart_sheet_chart: chart
	}
	wb.sheets << ws
	return ws
}

fn (mut p Packager) write_chart_sheet(mut ws Worksheet, part string, selected bool) ! {
	cpart := p.write_chart(ws.chart_sheet_chart)!
	drawing_part := p.namer.next('xl/drawings', 'drawing', 'xml')
	drawing_rels := [
		RawRel{
			id:     'rId1'
			typ:    rel_chart
			part:   cpart
			target: cpart
		},
	]
	p.add_xml(rels_part_name(drawing_part), '', rels_xml(drawing_rels, drawing_part))!

	mut dw := xml.new_writer()
	dw.declaration()
	dw.start('xdr:wsDr', 'xmlns:xdr', ns_xdr, 'xmlns:a', ns_a)
	dw.start('xdr:relSizeAnchor', 'xmlns:r', ns_r)
	dw.start('xdr:from')
	dw.elem('xdr:x', '0')
	dw.elem('xdr:y', '0')
	dw.end()
	dw.start('xdr:to')
	dw.elem('xdr:x', '1')
	dw.elem('xdr:y', '1')
	dw.end()
	dw.start('xdr:graphicFrame', 'macro', '')
	dw.start('xdr:nvGraphicFramePr')
	name := if ws.chart_sheet_chart.name != '' { ws.chart_sheet_chart.name } else { 'Chart 1' }
	dw.empty('xdr:cNvPr', 'id', '2', 'name', name)
	dw.empty('xdr:cNvGraphicFramePr')
	dw.end()
	dw.start('xdr:xfrm')
	dw.empty('a:off', 'x', '0', 'y', '0')
	dw.empty('a:ext', 'cx', '0', 'cy', '0')
	dw.end()
	dw.start('a:graphic')
	dw.start('a:graphicData', 'uri', ns_c)
	dw.empty('c:chart', 'xmlns:c', ns_c, 'xmlns:r', ns_r, 'r:id', 'rId1')
	dw.end()
	dw.end()
	dw.end()
	dw.end()
	p.add_xml(drawing_part, ct_drawing, dw.str())!

	cs_rels := [
		RawRel{
			id:     'rId1'
			typ:    rel_drawing
			part:   drawing_part
			target: drawing_part
		},
	]
	p.add_xml(rels_part_name(part), '', rels_xml(cs_rels, part))!

	mut cw := xml.new_writer()
	cw.declaration()
	cw.start('chartsheet', 'xmlns', ns_main, 'xmlns:r', ns_r)
	cw.empty('sheetPr')
	cw.start('sheetViews')
	if selected {
		cw.empty('sheetView', 'tabSelected', '1', 'workbookViewId', '0')
	} else {
		cw.empty('sheetView', 'workbookViewId', '0')
	}
	cw.end()
	cw.empty('pageMargins', 'left', '0.7', 'right', '0.7', 'top', '0.75', 'bottom', '0.75',
		'header', '0.3', 'footer', '0.3')
	cw.empty('drawing', 'r:id', 'rId1')
	p.add_xml(part, ct_chartsheet, cw.str())!
}
