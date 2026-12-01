module openvxl

import openvxl.xml

// ---------------------------------------------------------------- small helpers

fn c_val(mut w xml.Writer, tag string, val string) {
	w.empty(tag, 'val', val)
}

fn c_bool(mut w xml.Writer, tag string, v bool) {
	w.empty(tag, 'val', if v { '1' } else { '0' })
}

fn write_solid_fill(mut w xml.Writer, hex string) {
	w.start('a:solidFill')
	w.empty('a:srgbClr', 'val', hex.trim_left('#').to_upper())
	w.end()
}

fn write_line_props(mut w xml.Writer, l ChartLine) {
	if l.none {
		w.start('a:ln')
		w.empty('a:noFill')
		w.end()
		return
	}
	if l.color == '' && l.width == 0 && l.dash == '' {
		return
	}
	mut a := []string{}
	if l.width > 0 {
		a << ['w', '${int(l.width * 12700)}']
	}
	w.start('a:ln', ...a)
	if l.color != '' {
		write_solid_fill(mut w, l.color)
	}
	if l.dash != '' {
		w.empty('a:prstDash', 'val', l.dash)
	}
	w.end()
}

fn write_tx_pr(mut w xml.Writer, f ChartFont, rot int) {
	if f.name == '' && f.size == 0 && !f.bold && !f.italic && f.color == '' && rot == 0 {
		return
	}
	mut body := []string{}
	if rot != 0 {
		body << ['rot', '${rot * 60000}', 'vert', 'horz']
	}
	w.start('c:txPr')
	w.empty('a:bodyPr', ...body)
	w.empty('a:lstStyle')
	w.start('a:p')
	w.start('a:pPr')
	mut a := []string{}
	if f.size > 0 {
		a << ['sz', '${int(f.size * 100)}']
	}
	if f.bold {
		a << ['b', '1']
	}
	if f.italic {
		a << ['i', '1']
	}
	w.start('a:defRPr', ...a)
	if f.color != '' {
		write_solid_fill(mut w, f.color)
	}
	if f.name != '' {
		w.empty('a:latin', 'typeface', f.name)
	}
	w.end()
	w.end()
	w.empty('a:endParaRPr', 'lang', 'en-US')
	w.end()
	w.end()
}

fn write_rich_title(mut w xml.Writer, text string, f ChartFont, overlay bool) {
	w.start('c:title')
	w.start('c:tx')
	w.start('c:rich')
	w.empty('a:bodyPr')
	w.empty('a:lstStyle')
	w.start('a:p')
	w.start('a:pPr')
	mut da := []string{}
	if f.size > 0 {
		da << ['sz', '${int(f.size * 100)}']
	}
	da << ['b', if f.bold { '1' } else { '0' }]
	if f.italic {
		da << ['i', '1']
	}
	w.start('a:defRPr', ...da)
	if f.color != '' {
		write_solid_fill(mut w, f.color)
	}
	if f.name != '' {
		w.empty('a:latin', 'typeface', f.name)
	}
	w.end()
	w.end()
	w.start('a:r')
	mut ra := ['lang', 'en-US']
	if f.size > 0 {
		ra << ['sz', '${int(f.size * 100)}']
	}
	ra << ['b', if f.bold { '1' } else { '0' }]
	if f.italic {
		ra << ['i', '1']
	}
	w.start('a:rPr', ...ra)
	if f.color != '' {
		write_solid_fill(mut w, f.color)
	}
	if f.name != '' {
		w.empty('a:latin', 'typeface', f.name)
	}
	w.end()
	w.elem('a:t', text)
	w.end()
	w.end()
	w.end()
	w.end()
	c_bool(mut w, 'c:overlay', overlay)
	w.end()
}

fn is_literal_name(s string) bool {
	return !s.contains('!')
}

fn write_series_name(mut w xml.Writer, name string) {
	if name == '' {
		return
	}
	w.start('c:tx')
	if is_literal_name(name) {
		w.elem('c:v', name)
	} else {
		w.start('c:strRef')
		w.elem('c:f', name)
		w.end()
	}
	w.end()
}

fn write_data_labels(mut w xml.Writer, d DataLabels, is_pie bool) {
	if !d.enabled {
		return
	}
	w.start('c:dLbls')
	if d.number_format != '' {
		w.empty('c:numFmt', 'formatCode', d.number_format, 'sourceLinked', '0')
	}
	write_tx_pr(mut w, d.font, 0)
	if d.position != '' {
		c_val(mut w, 'c:dLblPos', d.position)
	}
	c_bool(mut w, 'c:showLegendKey', d.show_legend_key)
	c_bool(mut w, 'c:showVal', d.show_value)
	c_bool(mut w, 'c:showCatName', d.show_category)
	c_bool(mut w, 'c:showSerName', d.show_series)
	c_bool(mut w, 'c:showPercent', d.show_percent)
	c_bool(mut w, 'c:showBubbleSize', false)
	if d.separator != '' {
		w.elem('c:separator', d.separator)
	}
	if is_pie {
		c_bool(mut w, 'c:showLeaderLines', true)
	}
	w.end()
}

fn write_trendline(mut w xml.Writer, kind string) {
	if kind == '' {
		return
	}
	w.start('c:trendline')
	c_val(mut w, 'c:trendlineType', kind)
	if kind == 'poly' {
		c_val(mut w, 'c:order', '2')
	}
	if kind == 'movingAvg' {
		c_val(mut w, 'c:period', '2')
	}
	c_bool(mut w, 'c:dispRSqr', false)
	c_bool(mut w, 'c:dispEq', false)
	w.end()
}

fn write_marker(mut w xml.Writer, m ChartMarker) {
	if m.symbol == '' && m.size == 0 && m.fill_color == '' && m.line_color == '' {
		return
	}
	w.start('c:marker')
	c_val(mut w, 'c:symbol', if m.symbol == '' { 'auto' } else { m.symbol })
	if m.size > 0 {
		c_val(mut w, 'c:size', '${m.size}')
	}
	if m.fill_color != '' || m.line_color != '' {
		w.start('c:spPr')
		if m.fill_color != '' {
			write_solid_fill(mut w, m.fill_color)
		}
		if m.line_color != '' {
			write_line_props(mut w, ChartLine{ color: m.line_color })
		}
		w.end()
	}
	w.end()
}

enum ChartFamily {
	bar
	line
	area
	pie
	of_pie
	doughnut
	radar
	scatter
	bubble
	bar3d
	line3d
	area3d
	pie3d
	stock
	surface
	surface3d
}

fn family_of(t ChartType) ChartFamily {
	return match t {
		.col, .col_stacked, .col_percent_stacked, .bar, .bar_stacked, .bar_percent_stacked { .bar }
		.line, .line_stacked, .line_percent_stacked { .line }
		.area, .area_stacked, .area_percent_stacked { .area }
		.pie { .pie }
		.pie_of_pie, .bar_of_pie { .of_pie }
		.doughnut { .doughnut }
		.radar, .radar_filled { .radar }
		.scatter, .scatter_smooth, .scatter_smooth_no_markers, .scatter_lines,
		.scatter_lines_no_markers { .scatter }
		.bubble { .bubble }
		.col_3d, .bar_3d { .bar3d }
		.line_3d { .line3d }
		.area_3d { .area3d }
		.pie_3d { .pie3d }
		.stock_hlc, .stock_ohlc { .stock }
		.surface { .surface }
		.surface_3d { .surface3d }
	}
}

fn grouping_of(t ChartType) string {
	return match t {
		.col_stacked, .bar_stacked, .line_stacked, .area_stacked {
			'stacked'
		}
		.col_percent_stacked, .bar_percent_stacked, .line_percent_stacked, .area_percent_stacked {
			'percentStacked'
		}
		.col_3d, .bar_3d {
			'clustered'
		}
		else {
			if family_of(t) == .bar || family_of(t) == .bar3d {
				'clustered'
			} else {
				'standard'
			}
		}
	}
}

fn bar_dir(t ChartType) string {
	return match t {
		.bar, .bar_stacked, .bar_percent_stacked, .bar_3d { 'bar' }
		else { 'col' }
	}
}

// write_series emits one <c:ser> in the child order required by its chart family.
fn write_series(mut w xml.Writer, s ChartSeries, fam ChartFamily, ctype ChartType, idx int, c &Chart) {
	w.start('c:ser')
	c_val(mut w, 'c:idx', '${idx}')
	c_val(mut w, 'c:order', '${idx}')
	write_series_name(mut w, s.name)
	// spPr
	has_line := s.line.color != '' || s.line.width > 0 || s.line.dash != '' || s.line.none
	if s.fill_color != '' || has_line {
		w.start('c:spPr')
		is_line_like := fam == .line || fam == .scatter
		if is_line_like {
			if s.fill_color != '' && !has_line {
				write_line_props(mut w, ChartLine{ color: s.fill_color, width: 2.25 })
			} else {
				write_line_props(mut w, s.line)
			}
		} else {
			if s.fill_color != '' {
				write_solid_fill(mut w, s.fill_color)
			}
			write_line_props(mut w, s.line)
		}
		w.end()
	}
	if fam == .bar || fam == .bar3d || fam == .bubble {
		c_bool(mut w, 'c:invertIfNegative', s.invert_if_negative)
	}
	if fam == .line || fam == .line3d || fam == .scatter || fam == .radar || fam == .stock {
		mut m := s.marker
		if (fam == .line && ctype == .line && m.symbol == '')
			|| ctype == .scatter_smooth_no_markers || ctype == .scatter_lines_no_markers {
			m.symbol = 'none'
		}
		write_marker(mut w, m)
	}
	for pi, pc in s.point_colors {
		w.start('c:dPt')
		c_val(mut w, 'c:idx', '${pi}')
		if fam == .bar || fam == .bar3d {
			c_bool(mut w, 'c:invertIfNegative', false)
		}
		w.start('c:spPr')
		write_solid_fill(mut w, pc)
		w.end()
		w.end()
	}
	labels := if s.labels.enabled { s.labels } else { c.data_labels }
	write_data_labels(mut w, labels, fam == .pie || fam == .pie3d || fam == .of_pie || fam == .doughnut)
	if fam != .pie && fam != .doughnut && fam != .pie3d && fam != .of_pie && fam != .surface
		&& fam != .surface3d {
		write_trendline(mut w, s.trendline)
	}
	if fam == .scatter || fam == .bubble {
		if s.categories != '' {
			w.start('c:xVal')
			w.start('c:numRef')
			w.elem('c:f', s.categories)
			w.end()
			w.end()
		}
		w.start('c:yVal')
		w.start('c:numRef')
		w.elem('c:f', s.values)
		w.end()
		w.end()
		if fam == .bubble {
			w.start('c:bubbleSize')
			w.start('c:numRef')
			w.elem('c:f', if s.sizes != '' { s.sizes } else { s.values })
			w.end()
			w.end()
		}
	} else {
		if s.categories != '' {
			w.start('c:cat')
			w.start('c:strRef')
			w.elem('c:f', s.categories)
			w.end()
			w.end()
		}
		w.start('c:val')
		w.start('c:numRef')
		w.elem('c:f', s.values)
		w.end()
		w.end()
	}
	if fam == .line || fam == .scatter {
		c_bool(mut w, 'c:smooth', s.smooth || ctype == .scatter_smooth
			|| ctype == .scatter_smooth_no_markers)
	}
	w.end()
}

fn write_cat_ax(mut w xml.Writer, id int, cross int, pos string, a ChartAxis, delete bool) {
	w.start('c:catAx')
	c_val(mut w, 'c:axId', '${id}')
	w.start('c:scaling')
	if a.log_base > 0 {
		c_val(mut w, 'c:logBase', num_to_str(a.log_base))
	}
	c_val(mut w, 'c:orientation', if a.reverse { 'maxMin' } else { 'minMax' })
	w.end()
	c_bool(mut w, 'c:delete', a.hidden || delete)
	c_val(mut w, 'c:axPos', pos)
	if a.major_gridlines {
		w.start('c:majorGridlines')
		w.end()
	}
	if a.title != '' {
		write_rich_title(mut w, a.title, a.title_font, false)
	}
	if a.number_format != '' {
		w.empty('c:numFmt', 'formatCode', a.number_format, 'sourceLinked', '0')
	}
	c_val(mut w, 'c:majorTickMark', 'out')
	c_val(mut w, 'c:minorTickMark', 'none')
	c_val(mut w, 'c:tickLblPos', if a.tick_label_pos == '' { 'nextTo' } else { a.tick_label_pos })
	if a.line.color != '' || a.line.width > 0 || a.line.none {
		w.start('c:spPr')
		write_line_props(mut w, a.line)
		w.end()
	}
	write_tx_pr(mut w, a.font, a.label_rotation)
	c_val(mut w, 'c:crossAx', '${cross}')
	c_val(mut w, 'c:crosses', if a.crosses == '' { 'autoZero' } else { a.crosses })
	c_bool(mut w, 'c:auto', true)
	c_val(mut w, 'c:lblAlgn', 'ctr')
	c_val(mut w, 'c:lblOffset', '100')
	c_bool(mut w, 'c:noMultiLvlLbl', false)
	w.end()
}

fn write_val_ax(mut w xml.Writer, id int, cross int, pos string, a ChartAxis, cross_between string, delete bool, crosses string, grid_default bool) {
	w.start('c:valAx')
	c_val(mut w, 'c:axId', '${id}')
	w.start('c:scaling')
	if a.log_base > 0 {
		c_val(mut w, 'c:logBase', num_to_str(a.log_base))
	}
	c_val(mut w, 'c:orientation', if a.reverse { 'maxMin' } else { 'minMax' })
	if a.has_max {
		c_val(mut w, 'c:max', num_to_str(a.max))
	}
	if a.has_min {
		c_val(mut w, 'c:min', num_to_str(a.min))
	}
	w.end()
	c_bool(mut w, 'c:delete', a.hidden || delete)
	c_val(mut w, 'c:axPos', pos)
	if a.major_gridlines || (grid_default && !a.no_gridlines) {
		w.start('c:majorGridlines')
		w.end()
	}
	if a.minor_gridlines {
		w.start('c:minorGridlines')
		w.end()
	}
	if a.title != '' {
		write_rich_title(mut w, a.title, a.title_font, false)
	}
	if a.number_format != '' {
		w.empty('c:numFmt', 'formatCode', a.number_format, 'sourceLinked', '0')
	} else {
		w.empty('c:numFmt', 'formatCode', 'General', 'sourceLinked', '1')
	}
	c_val(mut w, 'c:majorTickMark', 'out')
	c_val(mut w, 'c:minorTickMark', 'none')
	c_val(mut w, 'c:tickLblPos', if a.tick_label_pos == '' { 'nextTo' } else { a.tick_label_pos })
	if a.line.color != '' || a.line.width > 0 || a.line.none {
		w.start('c:spPr')
		write_line_props(mut w, a.line)
		w.end()
	}
	write_tx_pr(mut w, a.font, a.label_rotation)
	c_val(mut w, 'c:crossAx', '${cross}')
	c_val(mut w, 'c:crosses', if crosses != '' {
		crosses
	} else if a.crosses == '' {
		'autoZero'
	} else {
		a.crosses
	})
	c_val(mut w, 'c:crossBetween', cross_between)
	if a.major_unit > 0 {
		c_val(mut w, 'c:majorUnit', num_to_str(a.major_unit))
	}
	if a.minor_unit > 0 {
		c_val(mut w, 'c:minorUnit', num_to_str(a.minor_unit))
	}
	w.end()
}

fn write_ser_ax(mut w xml.Writer, id int, cross int) {
	w.start('c:serAx')
	c_val(mut w, 'c:axId', '${id}')
	w.start('c:scaling')
	c_val(mut w, 'c:orientation', 'minMax')
	w.end()
	c_bool(mut w, 'c:delete', false)
	c_val(mut w, 'c:axPos', 'b')
	c_val(mut w, 'c:majorTickMark', 'out')
	c_val(mut w, 'c:minorTickMark', 'none')
	c_val(mut w, 'c:tickLblPos', 'nextTo')
	c_val(mut w, 'c:crossAx', '${cross}')
	c_val(mut w, 'c:crosses', 'autoZero')
	w.end()
}

// write_chart_group emits one chart-type element with its series.
fn write_chart_group(mut w xml.Writer, c &Chart, ctype ChartType, series []ChartSeries, first_idx int, ax_cat int, ax_val int) {
	fam := family_of(ctype)
	grouping := grouping_of(ctype)
	match fam {
		.bar, .bar3d {
			w.start(if fam == .bar3d { 'c:bar3DChart' } else { 'c:barChart' })
			c_val(mut w, 'c:barDir', bar_dir(ctype))
			c_val(mut w, 'c:grouping', grouping)
			c_bool(mut w, 'c:varyColors', false)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			gap := if c.gap_width >= 0 { c.gap_width } else { 150 }
			c_val(mut w, 'c:gapWidth', '${gap}')
			if fam == .bar && (grouping == 'stacked' || grouping == 'percentStacked') {
				c_val(mut w, 'c:overlap', '100')
			} else if c.overlap != 0 && fam == .bar {
				c_val(mut w, 'c:overlap', '${c.overlap}')
			}
			if fam == .bar3d {
				c_val(mut w, 'c:shape', 'box')
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			if fam == .bar3d {
				c_val(mut w, 'c:axId', '300')
			}
			w.end()
		}
		.line, .line3d {
			w.start(if fam == .line3d { 'c:line3DChart' } else { 'c:lineChart' })
			c_val(mut w, 'c:grouping', grouping)
			c_bool(mut w, 'c:varyColors', false)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			if fam == .line {
				c_bool(mut w, 'c:marker', true)
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			if fam == .line3d {
				c_val(mut w, 'c:axId', '300')
			}
			w.end()
		}
		.area, .area3d {
			w.start(if fam == .area3d { 'c:area3DChart' } else { 'c:areaChart' })
			c_val(mut w, 'c:grouping', grouping)
			c_bool(mut w, 'c:varyColors', false)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			if fam == .area3d {
				c_val(mut w, 'c:axId', '300')
			}
			w.end()
		}
		.pie, .pie3d {
			w.start(if fam == .pie3d { 'c:pie3DChart' } else { 'c:pieChart' })
			c_bool(mut w, 'c:varyColors', c.vary_colors)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			if fam == .pie {
				c_val(mut w, 'c:firstSliceAng', '${c.first_slice_angle}')
			}
			w.end()
		}
		.of_pie {
			w.start('c:ofPieChart')
			c_val(mut w, 'c:ofPieType', if ctype == .bar_of_pie { 'bar' } else { 'pie' })
			c_bool(mut w, 'c:varyColors', c.vary_colors)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:gapWidth', '150')
			c_val(mut w, 'c:secondPieSize', '75')
			w.end()
		}
		.doughnut {
			w.start('c:doughnutChart')
			c_bool(mut w, 'c:varyColors', c.vary_colors)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:firstSliceAng', '${c.first_slice_angle}')
			c_val(mut w, 'c:holeSize', '${c.hole_size}')
			w.end()
		}
		.radar {
			w.start('c:radarChart')
			c_val(mut w, 'c:radarStyle', if ctype == .radar_filled { 'filled' } else { 'marker' })
			c_bool(mut w, 'c:varyColors', false)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			w.end()
		}
		.scatter {
			w.start('c:scatterChart')
			style := match ctype {
				.scatter_smooth { 'smoothMarker' }
				.scatter_smooth_no_markers { 'smooth' }
				.scatter_lines { 'lineMarker' }
				.scatter_lines_no_markers { 'line' }
				else { 'lineMarker' }
			}

			c_val(mut w, 'c:scatterStyle', style)
			c_bool(mut w, 'c:varyColors', false)
			for i, s in series {
				mut ss := s
				if ctype == .scatter && !ss.line.none && ss.line.color == '' && ss.line.width == 0 {
					// markers only
					ss.line = ChartLine{
						none: true
					}
				}
				write_series(mut w, ss, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			w.end()
		}
		.bubble {
			w.start('c:bubbleChart')
			c_bool(mut w, 'c:varyColors', false)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:bubbleScale', '${c.bubble_scale}')
			c_bool(mut w, 'c:showNegBubbles', false)
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			w.end()
		}
		.stock {
			w.start('c:stockChart')
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			w.empty('c:hiLowLines')
			if ctype == .stock_ohlc {
				w.start('c:upDownBars')
				c_val(mut w, 'c:gapWidth', '150')
				w.empty('c:upBars')
				w.empty('c:downBars')
				w.end()
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			w.end()
		}
		.surface, .surface3d {
			w.start(if fam == .surface3d { 'c:surface3DChart' } else { 'c:surfaceChart' })
			c_bool(mut w, 'c:wireframe', false)
			for i, s in series {
				write_series(mut w, s, fam, ctype, first_idx + i, c)
			}
			c_val(mut w, 'c:axId', '${ax_cat}')
			c_val(mut w, 'c:axId', '${ax_val}')
			c_val(mut w, 'c:axId', '300')
			w.end()
		}
	}
}

// chart_xml renders a complete chart part.
fn chart_xml(c &Chart, date1904 bool) string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('c:chartSpace', 'xmlns:c', ns_c, 'xmlns:a', ns_a, 'xmlns:r', ns_r)
	c_bool(mut w, 'c:date1904', date1904)
	c_val(mut w, 'c:lang', 'en-US')
	c_bool(mut w, 'c:roundedCorners', c.rounded_corners)
	if c.style > 0 {
		c_val(mut w, 'c:style', '${c.style}')
	}
	w.start('c:chart')
	if c.title != '' {
		write_rich_title(mut w, c.title, c.title_font, c.title_overlay)
		c_bool(mut w, 'c:autoTitleDeleted', false)
	} else {
		c_bool(mut w, 'c:autoTitleDeleted', true)
	}
	fam := family_of(c.typ)
	is_3d := fam == .bar3d || fam == .line3d || fam == .area3d || fam == .pie3d || fam == .surface3d
	needs_ser_ax := fam == .bar3d || fam == .line3d || fam == .area3d || fam == .surface
		|| fam == .surface3d
	if is_3d {
		w.start('c:view3D')
		c_val(mut w, 'c:rotX', '15')
		c_val(mut w, 'c:rotY', '20')
		c_bool(mut w, 'c:rAngAx', fam != .pie3d)
		w.end()
	}
	w.start('c:plotArea')
	w.empty('c:layout')
	// split series between primary and secondary axes
	mut primary := []ChartSeries{}
	mut secondary := []ChartSeries{}
	for s in c.series {
		if s.secondary {
			secondary << s
		} else {
			primary << s
		}
	}
	if primary.len == 0 {
		primary = secondary.clone()
		secondary = []ChartSeries{}
	}
	has_axes := fam != .pie && fam != .doughnut && fam != .pie3d && fam != .of_pie
	write_chart_group(mut w, c, c.typ, primary, 0, 10, 100)
	mut next_idx := primary.len
	mut combo_secondary := false
	if secondary.len > 0 {
		combo_secondary = true
		write_chart_group(mut w, c, c.typ, secondary, next_idx, 20, 200)
		next_idx += secondary.len
	}
	for cc in c.combo {
		mut combo_c := cc
		if combo_c.series.len == 0 {
			continue
		}
		// a combo series group can live on the secondary axes
		mut on_secondary := false
		for s in combo_c.series {
			if s.secondary {
				on_secondary = true
			}
		}
		if on_secondary {
			combo_secondary = true
			write_chart_group(mut w, &combo_c, combo_c.typ, combo_c.series, next_idx, 20, 200)
		} else {
			write_chart_group(mut w, &combo_c, combo_c.typ, combo_c.series, next_idx, 10, 100)
		}
		next_idx += combo_c.series.len
	}
	if has_axes {
		if fam == .scatter || fam == .bubble {
			write_val_ax(mut w, 10, 100, 'b', c.x_axis, 'midCat', false, '', false)
			write_val_ax(mut w, 100, 10, 'l', c.y_axis, 'midCat', false, '', true)
			if combo_secondary {
				write_val_ax(mut w, 20, 200, 't', c.x2_axis, 'midCat', true, '', false)
				write_val_ax(mut w, 200, 20, 'r', c.y2_axis, 'midCat', false, 'max', false)
			}
		} else {
			horizontal := bar_dir(c.typ) == 'bar' && (fam == .bar || fam == .bar3d)
			cat_pos := if horizontal { 'l' } else { 'b' }
			val_pos := if horizontal { 'b' } else { 'l' }
			cross_between := if fam == .area || fam == .area3d { 'midCat' } else { 'between' }
			write_cat_ax(mut w, 10, 100, cat_pos, c.x_axis, false)
			write_val_ax(mut w, 100, 10, val_pos, c.y_axis, cross_between, false, '', true)
			if needs_ser_ax {
				write_ser_ax(mut w, 300, 100)
			}
			if combo_secondary {
				write_cat_ax(mut w, 20, 200, cat_pos, c.x2_axis, c.x2_axis.title == '')
				write_val_ax(mut w, 200, 20, if horizontal { 't' } else { 'r' }, c.y2_axis,
					cross_between, false, 'max', false)
			}
		}
	}
	if c.show_data_table && has_axes {
		w.start('c:dTable')
		c_bool(mut w, 'c:showHorzBorder', true)
		c_bool(mut w, 'c:showVertBorder', true)
		c_bool(mut w, 'c:showOutline', true)
		c_bool(mut w, 'c:showKeys', true)
		w.end()
	}
	if c.plot_area_fill != '' {
		w.start('c:spPr')
		write_solid_fill(mut w, c.plot_area_fill)
		w.end()
	}
	w.end() // plotArea
	if c.show_legend {
		w.start('c:legend')
		c_val(mut w, 'c:legendPos', c.legend_position)
		c_bool(mut w, 'c:overlay', false)
		write_tx_pr(mut w, c.legend_font, 0)
		w.end()
	}
	c_bool(mut w, 'c:plotVisOnly', true)
	c_val(mut w, 'c:dispBlanksAs', c.show_blanks_as)
	w.end() // chart
	if c.chart_area_fill != '' || !c.chart_area_border {
		w.start('c:spPr')
		if c.chart_area_fill != '' {
			write_solid_fill(mut w, c.chart_area_fill)
		}
		if !c.chart_area_border {
			write_line_props(mut w, ChartLine{ none: true })
		}
		w.end()
	}
	w.start('c:printSettings')
	w.empty('c:headerFooter')
	w.empty('c:pageMargins', 'b', '0.75', 'l', '0.7', 'r', '0.7', 't', '0.75', 'header', '0.3',
		'footer', '0.3')
	w.empty('c:pageSetup')
	w.end()
	return w.str()
}

fn (mut p Packager) write_chart(c Chart) !string {
	part := p.namer.next('xl/charts', 'chart', 'xml')
	p.add_xml(part, ct_chart, chart_xml(&c, p.wb.date1904))!
	return part
}
