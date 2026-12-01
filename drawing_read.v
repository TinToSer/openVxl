module openvxl

import openvxl.coord
import openvxl.xml

// parse_drawing_objects inspects a preserved drawing XML part and populates
// ws.loaded_pictures and ws.loaded_charts so users can read images and charts
// from existing workbooks without disturbing verbatim round-trip preservation.
fn (mut c ReadCtx) parse_drawing_objects(mut ws Worksheet, drawing_part string) {
	if !c.zr.has(drawing_part) {
		return
	}
	doc := c.zr.read_string(drawing_part) or { return }
	root := xml.parse(doc) or { return }
	rels := c.read_rels(drawing_part)
	mut by_id := map[string]RawRel{}
	for r in rels {
		by_id[r.id] = r
	}
	for anchor in root.children {
		if anchor.name !in ['twoCellAnchor', 'oneCellAnchor', 'absoluteAnchor'] {
			continue
		}
		mut anchor_cell := 'A1'
		mut off_x := 0
		mut off_y := 0
		if from := anchor.child('from') {
			col := if cn := from.child('col') { cn.content().int() + 1 } else { 1 }
			row := if rn := from.child('row') { rn.content().int() + 1 } else { 1 }
			anchor_cell = coord.cell_name(col, row)
			if co := from.child('colOff') {
				off_x = int(co.content().i64() / 9525)
			}
			if ro := from.child('rowOff') {
				off_y = int(ro.content().i64() / 9525)
			}
		}
		// Picture
		if pic_node := anchor.child('pic') {
			if p := c.extract_picture(pic_node, anchor_cell, off_x, off_y, by_id) {
				ws.loaded_pictures << p
			}
		}
		// Chart inside graphicFrame
		if gf := anchor.child('graphicFrame') {
			if ch := c.extract_chart(gf, anchor_cell, off_x, off_y, by_id) {
				ws.loaded_charts << ch
			}
		}
	}
}

fn (c &ReadCtx) extract_picture(pic_node xml.Node, anchor_cell string, off_x int, off_y int, by_id map[string]RawRel) ?Picture {
	bf := pic_node.child('blipFill')?
	blip := bf.child('blip')?
	mut rid := blip.attr_ns('r', 'embed')
	if rid == '' {
		rid = blip.attr('embed')
	}
	rel := by_id[rid] or { return none }
	data := c.zr.read(rel.part) or { return none }
	ext := if rel.part.contains('.') { rel.part.all_after_last('.').to_lower() } else { '' }
	mut p := Picture{
		cell:     anchor_cell
		data:     data
		ext:      ext
		offset_x: off_x
		offset_y: off_y
	}
	if nv := pic_node.child('nvPicPr') {
		if cnv := nv.child('cNvPr') {
			p.name = cnv.attr('name')
			p.alt_text = cnv.attr('descr')
			p.title = cnv.attr('title')
			if hl := cnv.child('hlinkClick') {
				mut hrid := hl.attr_ns('r', 'id')
				if hrid == '' {
					hrid = hl.attr('id')
				}
				if hrel := by_id[hrid] {
					p.hyperlink = hrel.target
				}
			}
		}
	}
	if sp := pic_node.child('spPr') {
		if xf := sp.child('xfrm') {
			if ex := xf.child('ext') {
				p.width = int(ex.attr('cx').i64() / 9525)
				p.height = int(ex.attr('cy').i64() / 9525)
			}
		}
	}
	if p.width == 0 || p.height == 0 {
		if info := image_info(data) {
			p.width = info.width
			p.height = info.height
		}
	}
	return p
}

fn (c &ReadCtx) extract_chart(gf xml.Node, anchor_cell string, off_x int, off_y int, by_id map[string]RawRel) ?Chart {
	g := gf.child('graphic')?
	gd := g.child('graphicData')?
	ch_ref := gd.child('chart')?
	mut rid := ch_ref.attr_ns('r', 'id')
	if rid == '' {
		rid = ch_ref.attr('id')
	}
	rel := by_id[rid] or { return none }
	doc := c.zr.read_string(rel.part) or { return none }
	root := xml.parse(doc) or { return none }
	ch_node := root.child('chart') or { return none }
	mut ch := Chart{
		cell:     anchor_cell
		offset_x: off_x
		offset_y: off_y
	}
	if nv := gf.child('nvGraphicFramePr') {
		if cnv := nv.child('cNvPr') {
			ch.name = cnv.attr('name')
			ch.alt_text = cnv.attr('descr')
		}
	}
	if t := ch_node.child('title') {
		ch.title = extract_chart_title_text(t)
	}
	if leg := ch_node.child('legend') {
		ch.show_legend = true
		if lp := leg.child('legendPos') {
			ch.legend_position = lp.attr('val')
		}
	} else {
		ch.show_legend = false
	}
	if pa := ch_node.child('plotArea') {
		mut first_group := true
		for child in pa.children {
			ct := detect_chart_type(child) or { continue }
			series := extract_chart_series(child)
			if first_group {
				ch.typ = ct
				ch.series = series
				first_group = false
			} else {
				ch.combo << Chart{
					typ:    ct
					series: series
				}
			}
		}
		if pa.has_child('dTable') {
			ch.show_data_table = true
		}
	}
	return ch
}

fn extract_chart_title_text(n xml.Node) string {
	mut out := ''
	for ch in n.children {
		if ch.name == 't' {
			out += ch.content()
		} else {
			out += extract_chart_title_text(ch)
		}
	}
	return out
}

fn detect_chart_type(n xml.Node) ?ChartType {
	grp := if g := n.child('grouping') { g.attr('val') } else { '' }
	match n.name {
		'barChart' {
			is_bar := if d := n.child('barDir') { d.attr('val') == 'bar' } else { false }
			return match grp {
				'stacked' { if is_bar { ChartType.bar_stacked } else { ChartType.col_stacked } }
				'percentStacked' { if is_bar { ChartType.bar_percent_stacked } else { ChartType.col_percent_stacked } }
				else { if is_bar { ChartType.bar } else { ChartType.col } }
			}
		}
		'bar3DChart' {
			is_bar := if d := n.child('barDir') { d.attr('val') == 'bar' } else { false }
			return if is_bar { ChartType.bar_3d } else { ChartType.col_3d }
		}
		'lineChart' {
			return match grp {
				'stacked' { ChartType.line_stacked }
				'percentStacked' { ChartType.line_percent_stacked }
				else { ChartType.line }
			}
		}
		'line3DChart' {
			return ChartType.line_3d
		}
		'areaChart' {
			return match grp {
				'stacked' { ChartType.area_stacked }
				'percentStacked' { ChartType.area_percent_stacked }
				else { ChartType.area }
			}
		}
		'area3DChart' {
			return ChartType.area_3d
		}
		'pieChart' {
			return ChartType.pie
		}
		'pie3DChart' {
			return ChartType.pie_3d
		}
		'ofPieChart' {
			t := if pt := n.child('ofPieType') { pt.attr('val') } else { 'pie' }
			return if t == 'bar' { ChartType.bar_of_pie } else { ChartType.pie_of_pie }
		}
		'doughnutChart' {
			return ChartType.doughnut
		}
		'radarChart' {
			st := if rs := n.child('radarStyle') { rs.attr('val') } else { '' }
			return if st == 'filled' { ChartType.radar_filled } else { ChartType.radar }
		}
		'scatterChart' {
			st := if ss := n.child('scatterStyle') { ss.attr('val') } else { '' }
			return match st {
				'smoothMarker' { ChartType.scatter_smooth }
				'smooth' { ChartType.scatter_smooth_no_markers }
				'line' { ChartType.scatter_lines_no_markers }
				else { ChartType.scatter }
			}
		}
		'bubbleChart' {
			return ChartType.bubble
		}
		'stockChart' {
			return if n.has_child('upDownBars') { ChartType.stock_ohlc } else { ChartType.stock_hlc }
		}
		'surfaceChart' {
			return ChartType.surface
		}
		'surface3DChart' {
			return ChartType.surface_3d
		}
		else {
			return none
		}
	}
}

fn extract_formula_or_text(n xml.Node) string {
	if sr := n.child('strRef') {
		if f := sr.child('f') {
			return f.content()
		}
	}
	if nr := n.child('numRef') {
		if f := nr.child('f') {
			return f.content()
		}
	}
	if v := n.child('v') {
		return v.content()
	}
	return ''
}

fn extract_chart_series(group xml.Node) []ChartSeries {
	mut out := []ChartSeries{}
	for ser in group.all('ser') {
		mut s := ChartSeries{}
		if tx := ser.child('tx') {
			s.name = extract_formula_or_text(tx)
		}
		if cat := ser.child('cat') {
			s.categories = extract_formula_or_text(cat)
		} else if xv := ser.child('xVal') {
			s.categories = extract_formula_or_text(xv)
		}
		if val := ser.child('val') {
			s.values = extract_formula_or_text(val)
		} else if yv := ser.child('yVal') {
			s.values = extract_formula_or_text(yv)
		}
		if bs := ser.child('bubbleSize') {
			s.sizes = extract_formula_or_text(bs)
		}
		out << s
	}
	return out
}

// get_pictures returns all pictures on this worksheet (both loaded from an
// existing file and newly added via add_picture).
pub fn (ws &Worksheet) get_pictures() []Picture {
	mut out := []Picture{cap: ws.loaded_pictures.len + ws.pictures.len}
	out << ws.loaded_pictures
	out << ws.pictures
	return out
}

// get_charts returns all charts on this worksheet (both loaded from an
// existing file and newly added via add_chart).
pub fn (ws &Worksheet) get_charts() []Chart {
	mut out := []Chart{cap: ws.loaded_charts.len + ws.charts.len}
	out << ws.loaded_charts
	out << ws.charts
	return out
}
