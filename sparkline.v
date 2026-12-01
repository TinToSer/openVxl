module openvxl

import strings
import openvxl.xml

const sparkline_uri = '{05C60535-1F16-4fd2-B633-F4F36F0B64E0}'

// add_sparkline adds a sparkline group ("line", "column" or "stacked") to the sheet.
pub fn (mut ws Worksheet) add_sparkline(g SparklineGroup) ! {
	if g.sparklines.len == 0 {
		return error('openvxl: a sparkline group needs at least one sparkline')
	}
	for s in g.sparklines {
		if s.location == '' || s.range == '' {
			return error('openvxl: every sparkline needs a location and a data range')
		}
	}
	mut ng := g
	if ng.typ == '' {
		ng.typ = 'line'
	}
	ws.sparklines << ng
}

fn write_sparkline_ext(groups []SparklineGroup) string {
	mut sb := strings.new_builder(512)
	sb.write_string('<ext uri="${sparkline_uri}" xmlns:x14="${ns_x14}">')
	sb.write_string('<x14:sparklineGroups xmlns:xm="${ns_xm}">')
	for g in groups {
		mut a := []string{}
		if g.date_axis {
			a << ['dateAxis', '1']
		}
		if g.typ != '' && g.typ != 'line' {
			a << ['type', g.typ]
		}
		if g.line_weight > 0 {
			a << ['lineWeight', num_to_str(g.line_weight)]
		}
		if g.display_empty_cells_as != '' {
			a << ['displayEmptyCellsAs', g.display_empty_cells_as]
		}
		if g.markers {
			a << ['markers', '1']
		}
		if g.high {
			a << ['high', '1']
		}
		if g.low {
			a << ['low', '1']
		}
		if g.first {
			a << ['first', '1']
		}
		if g.last {
			a << ['last', '1']
		}
		if g.negative {
			a << ['negative', '1']
		}
		if g.display_x_axis {
			a << ['displayXAxis', '1']
		}
		if g.right_to_left {
			a << ['rightToLeft', '1']
		}
		if g.min_axis != '' {
			a << ['minAxisType', 'custom', 'manualMin', g.min_axis]
		}
		if g.max_axis != '' {
			a << ['maxAxisType', 'custom', 'manualMax', g.max_axis]
		}
		mut w := xml.new_writer()
		w.start('x14:sparklineGroup', ...a)
		sc := if g.series_color.is_set() { g.series_color } else { rgb('376092') }
		w.empty('x14:colorSeries', ...color_attrs(sc))
		nc := if g.negative_color.is_set() { g.negative_color } else { rgb('D00000') }
		w.empty('x14:colorNegative', ...color_attrs(nc))
		w.empty('x14:colorAxis', 'rgb', 'FF000000')
		mc := if g.marker_color.is_set() { g.marker_color } else { rgb('D00000') }
		w.empty('x14:colorMarkers', ...color_attrs(mc))
		fc := if g.first_color.is_set() { g.first_color } else { rgb('D00000') }
		w.empty('x14:colorFirst', ...color_attrs(fc))
		lc := if g.last_color.is_set() { g.last_color } else { rgb('D00000') }
		w.empty('x14:colorLast', ...color_attrs(lc))
		hc := if g.high_color.is_set() { g.high_color } else { rgb('D00000') }
		w.empty('x14:colorHigh', ...color_attrs(hc))
		lw := if g.low_color.is_set() { g.low_color } else { rgb('D00000') }
		w.empty('x14:colorLow', ...color_attrs(lw))
		w.start('x14:sparklines')
		for s in g.sparklines {
			w.start('x14:sparkline')
			w.elem('xm:f', s.range)
			w.elem('xm:sqref', s.location)
			w.end()
		}
		sb.write_string(w.str())
	}
	sb.write_string('</x14:sparklineGroups></ext>')
	return sb.str()
}

fn parse_sparkline_groups(ext xml.Node) []SparklineGroup {
	mut out := []SparklineGroup{}
	groups := ext.find('sparklineGroups') or { return out }
	for g in groups.all('sparklineGroup') {
		mut sg := SparklineGroup{
			typ:                    if g.attr('type') == '' { 'line' } else { g.attr('type') }
			line_weight:            g.attr('lineWeight').f64()
			markers:                attr_bool(g.attr('markers'))
			high:                   attr_bool(g.attr('high'))
			low:                    attr_bool(g.attr('low'))
			first:                  attr_bool(g.attr('first'))
			last:                   attr_bool(g.attr('last'))
			negative:               attr_bool(g.attr('negative'))
			display_x_axis:         attr_bool(g.attr('displayXAxis'))
			right_to_left:          attr_bool(g.attr('rightToLeft'))
			date_axis:              attr_bool(g.attr('dateAxis'))
			display_empty_cells_as: g.attr('displayEmptyCellsAs')
			min_axis:               g.attr('manualMin')
			max_axis:               g.attr('manualMax')
		}
		if c := g.child('colorSeries') {
			sg.series_color = parse_color(c)
		}
		if c := g.child('colorNegative') {
			sg.negative_color = parse_color(c)
		}
		if c := g.child('colorMarkers') {
			sg.marker_color = parse_color(c)
		}
		if c := g.child('colorFirst') {
			sg.first_color = parse_color(c)
		}
		if c := g.child('colorLast') {
			sg.last_color = parse_color(c)
		}
		if c := g.child('colorHigh') {
			sg.high_color = parse_color(c)
		}
		if c := g.child('colorLow') {
			sg.low_color = parse_color(c)
		}
		if sps := g.child('sparklines') {
			for sp in sps.all('sparkline') {
				mut s := Sparkline{}
				if f := sp.child('f') {
					s.range = f.content()
				}
				if q := sp.child('sqref') {
					s.location = q.content()
				}
				sg.sparklines << s
			}
		}
		out << sg
	}
	return out
}
