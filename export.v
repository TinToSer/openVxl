module openvxl

import strings
import x.json2
import openvxl.coord
import openvxl.numfmt

// ---------------------------------------------------------------- JSON Export / Import

pub struct JsonOptions {
pub:
	header_row  bool = true // true -> array of objects keyed by row 1; false -> 2-D array
	formatted   bool        // true -> formatted display strings instead of raw typed JSON values
	pretty      bool        // indent output
}

fn json_escape_str(s string) string {
	mut sb := strings.new_builder(s.len + 2)
	sb.write_u8(`"`)
	for c in s {
		match c {
			`"` { sb.write_string('\\"') }
			`\\` { sb.write_string('\\\\') }
			`\n` { sb.write_string('\\n') }
			`\r` { sb.write_string('\\r') }
			`\t` { sb.write_string('\\t') }
			else {
				if c < 0x20 {
					sb.write_string('\\u00${c:02x}')
				} else {
					sb.write_u8(c)
				}
			}
		}
	}
	sb.write_u8(`"`)
	return sb.str()
}

fn cell_to_json(v CellValue, disp string, formatted bool) string {
	if formatted {
		return if v.is_empty() { 'null' } else { json_escape_str(disp) }
	}
	return match v {
		Empty { 'null' }
		string { json_escape_str(v) }
		int { '${v}' }
		i64 { '${v}' }
		f64 { num_to_str(v) }
		bool { if v { 'true' } else { 'false' } }
		else { json_escape_str(v.str()) }
	}
}

// to_json exports the worksheet as JSON (either an array of objects using row 1
// as keys, or a 2-D JSON array).
pub fn (ws &Worksheet) to_json(opts JsonOptions) string {
	max_r := ws.max_row()
	max_c := ws.max_col()
	if max_r == 0 || max_c == 0 {
		return '[]'
	}
	mut f := numfmt.new_formatter(ws.epoch())
	nl := if opts.pretty { '\n' } else { '' }
	ind := if opts.pretty { '  ' } else { '' }
	sep := if opts.pretty { ': ' } else { ':' }
	mut sb := strings.new_builder(512)
	sb.write_u8(`[`)
	if opts.header_row {
		mut headers := []string{cap: max_c}
		for c in 1 .. max_c + 1 {
			h := ws.display_with(1, c, mut f)
			headers << if h != '' { h } else { coord.col_name(c) }
		}
		mut first := true
		for rn in 2 .. max_r + 1 {
			if !first {
				sb.write_u8(`,`)
			}
			first = false
			sb.write_string(nl + ind + '{')
			for c in 1 .. max_c + 1 {
				if c > 1 {
					sb.write_u8(`,`)
				}
				v := ws.get(rn, c)
				disp := if opts.formatted { ws.display_with(rn, c, mut f) } else { '' }
				sb.write_string(json_escape_str(headers[c - 1]) + sep +
					cell_to_json(v, disp, opts.formatted))
			}
			sb.write_u8(`}`)
		}
	} else {
		for rn in 1 .. max_r + 1 {
			if rn > 1 {
				sb.write_u8(`,`)
			}
			sb.write_string(nl + ind + '[')
			for c in 1 .. max_c + 1 {
				if c > 1 {
					sb.write_u8(`,`)
				}
				v := ws.get(rn, c)
				disp := if opts.formatted { ws.display_with(rn, c, mut f) } else { '' }
				sb.write_string(cell_to_json(v, disp, opts.formatted))
			}
			sb.write_u8(`]`)
		}
	}
	if opts.pretty {
		sb.write_u8(`\n`)
	}
	sb.write_u8(`]`)
	return sb.str()
}

fn json_any_to_cell(v json2.Any) CellValue {
	match v {
		json2.Null { return CellValue(Empty{}) }
		bool { return CellValue(v) }
		i64 { return CellValue(v) }
		int { return CellValue(i64(v)) }
		f64 { return CellValue(v) }
		string { return CellValue(v) }
		else { return CellValue(v.str()) }
	}
}

// load_json populates the worksheet from a JSON array of objects (writes headers
// in row 1 and records in rows 2..) or a 2-D JSON array (writes directly at A1).
pub fn (mut ws Worksheet) load_json(json_text string) ! {
	parsed := json2.decode[json2.Any](json_text) or { return error('openvxl: invalid JSON: ${err}') }
	arr := parsed.as_array()
	if arr.len == 0 {
		return
	}
	first := arr[0]
	if first is map[string]json2.Any {
		// Array of objects: preserve key order from all objects
		mut keys := []string{}
		for item in arr {
			mp := item.as_map()
			for k, _ in mp {
				if k !in keys {
					keys << k
				}
			}
		}
		for ci, k in keys {
			ws.set_text(1, ci + 1, k)!
		}
		for ri, item in arr {
			mp := item.as_map()
			for ci, k in keys {
				if val := mp[k] {
					cv := json_any_to_cell(val)
					if !cv.is_empty() {
						ws.set(ri + 2, ci + 1, cv)!
					}
				}
			}
		}
	} else {
		// 2-D array
		for ri, item in arr {
			row := item.as_array()
			for ci, val in row {
				cv := json_any_to_cell(val)
				if !cv.is_empty() {
					ws.set(ri + 1, ci + 1, cv)!
				}
			}
		}
	}
}

// ---------------------------------------------------------------- Markdown Export

fn md_escape(s string) string {
	return s.replace('|', '\\|').replace('\r\n', '<br>').replace('\n', '<br>')
}

// to_markdown renders the worksheet as a GitHub-Flavored Markdown table.
pub fn (ws &Worksheet) to_markdown() string {
	max_r := ws.max_row()
	max_c := ws.max_col()
	if max_r == 0 || max_c == 0 {
		return ''
	}
	mut f := numfmt.new_formatter(ws.epoch())
	mut sb := strings.new_builder(512)
	// Header row (row 1)
	sb.write_u8(`|`)
	for c in 1 .. max_c + 1 {
		sb.write_string(' ${md_escape(ws.display_with(1, c, mut f))} |')
	}
	sb.write_u8(`\n`)
	// Alignment separator row
	sb.write_u8(`|`)
	for c in 1 .. max_c + 1 {
		mut is_num := max_r >= 2 && ws.get(2, c).kind() == .number
		sb.write_string(if is_num { ' ---: |' } else { ' --- |' })
	}
	sb.write_u8(`\n`)
	for rn in 2 .. max_r + 1 {
		sb.write_u8(`|`)
		for c in 1 .. max_c + 1 {
			sb.write_string(' ${md_escape(ws.display_with(rn, c, mut f))} |')
		}
		sb.write_u8(`\n`)
	}
	return sb.str()
}

// ---------------------------------------------------------------- HTML Export

pub struct HtmlOptions {
pub:
	include_styles bool = true // emit inline CSS for fonts, fills, borders, alignment
	table_class    string
	skip_hidden    bool // omit hidden rows and columns
}

fn html_escape(s string) string {
	return s.replace('&', '&amp;').replace('<', '&lt;').replace('>', '&gt;').replace('"', '&quot;')
		.replace('\r\n', '<br>').replace('\n', '<br>')
}

fn argb_to_css(c Color) string {
	if c.rgb.len == 8 {
		return '#' + c.rgb[2..]
	}
	if c.rgb.len == 6 {
		return '#' + c.rgb
	}
	return ''
}

fn cell_inline_css(st Style) string {
	mut rules := []string{}
	if st.font.bold {
		rules << 'font-weight:bold'
	}
	if st.font.italic {
		rules << 'font-style:italic'
	}
	if st.font.underline != '' && st.font.strike {
		rules << 'text-decoration:underline line-through'
	} else if st.font.underline != '' {
		rules << 'text-decoration:underline'
	} else if st.font.strike {
		rules << 'text-decoration:line-through'
	}
	if st.font.size > 0 && st.font.size != 11 {
		rules << 'font-size:${num_to_str(st.font.size)}pt'
	}
	fc := argb_to_css(st.font.color)
	if fc != '' {
		rules << 'color:${fc}'
	}
	if st.fill.pattern_type == 'solid' {
		bg := argb_to_css(st.fill.fg)
		if bg != '' {
			rules << 'background-color:${bg}'
		}
	}
	if st.alignment.horizontal != '' {
		al := match st.alignment.horizontal {
			'center', 'centerContinuous' { 'center' }
			'right' { 'right' }
			'justify' { 'justify' }
			else { 'left' }
		}
		rules << 'text-align:${al}'
	}
	if st.alignment.vertical != '' {
		va := match st.alignment.vertical {
			'top' { 'top' }
			'center' { 'middle' }
			else { 'bottom' }
		}
		rules << 'vertical-align:${va}'
	}
	return rules.join(';')
}

// to_html renders the worksheet as an HTML <table>, preserving merged cells
// (colspan/rowspan) and optional inline CSS styling.
pub fn (ws &Worksheet) to_html(opts HtmlOptions) string {
	max_r := ws.max_row()
	max_c := ws.max_col()
	mut sb := strings.new_builder(1024)
	if opts.table_class != '' {
		sb.write_string('<table class="${html_escape(opts.table_class)}">\n')
	} else {
		sb.write_string('<table>\n')
	}
	if max_r == 0 || max_c == 0 {
		sb.write_string('</table>\n')
		return sb.str()
	}
	mut f := numfmt.new_formatter(ws.epoch())
	for rn in 1 .. max_r + 1 {
		if opts.skip_hidden {
			if r := ws.rows[rn] {
				if r.hidden {
					continue
				}
			}
		}
		sb.write_string('  <tr>')
		for col in 1 .. max_c + 1 {
			if opts.skip_hidden {
				if cd := ws.col_dim(col) {
					if cd.hidden {
						continue
					}
				}
			}
			mut colspan := 1
			mut rowspan := 1
			if m := ws.merge_of(rn, col) {
				if m.min_row != rn || m.min_col != col {
					continue // covered by top-left of merged range
				}
				colspan = m.cols()
				rowspan = m.rows()
			}
			sb.write_string('<td')
			if colspan > 1 {
				sb.write_string(' colspan="${colspan}"')
			}
			if rowspan > 1 {
				sb.write_string(' rowspan="${rowspan}"')
			}
			if opts.include_styles {
				sid := ws.cell_style_rc(rn, col)
				if sid > 0 {
					css := cell_inline_css(ws.wb.styles.style_of(sid))
					if css != '' {
						sb.write_string(' style="${css}"')
					}
				}
			}
			sb.write_u8(`>`)
			sb.write_string(html_escape(ws.display_with(rn, col, mut f)))
			sb.write_string('</td>')
		}
		sb.write_string('</tr>\n')
	}
	sb.write_string('</table>\n')
	return sb.str()
}

// ---------------------------------------------------------------- Workbook Diff

pub struct CellDiff {
pub:
	sheet       string
	cell        string
	old_value   string
	new_value   string
	old_formula string
	new_formula string
}

pub struct WorkbookDiff {
pub mut:
	added_sheets   []string
	removed_sheets []string
	cell_diffs     []CellDiff
}

pub fn (d WorkbookDiff) is_empty() bool {
	return d.added_sheets.len == 0 && d.removed_sheets.len == 0 && d.cell_diffs.len == 0
}

// diff compares two workbooks sheet-by-sheet and cell-by-cell (values and
// formulas) and returns a structured WorkbookDiff.
pub fn diff(a &Workbook, b &Workbook) WorkbookDiff {
	mut out := WorkbookDiff{}
	for sa in a.sheets {
		if b.sheet_index(sa.name) < 0 {
			out.removed_sheets << sa.name
		}
	}
	for sb in b.sheets {
		if a.sheet_index(sb.name) < 0 {
			out.added_sheets << sb.name
			continue
		}
		sa := a.sheet(sb.name) or { continue }
		if sa.opaque || sb.opaque || sa.is_chart_sheet || sb.is_chart_sheet {
			continue
		}
		max_r := if sa.max_row() > sb.max_row() { sa.max_row() } else { sb.max_row() }
		max_c := if sa.max_col() > sb.max_col() { sa.max_col() } else { sb.max_col() }
		for rn in 1 .. max_r + 1 {
			ra_exists := rn in sa.rows
			rb_exists := rn in sb.rows
			if !ra_exists && !rb_exists {
				continue
			}
			for col in 1 .. max_c + 1 {
				ca := sa.cell(rn, col) or { Cell{ col: col } }
				cb := sb.cell(rn, col) or { Cell{ col: col } }
				va := ca.value.str()
				vb := cb.value.str()
				if va != vb || ca.formula != cb.formula {
					out.cell_diffs << CellDiff{
						sheet:       sb.name
						cell:        coord.cell_name(col, rn)
						old_value:   va
						new_value:   vb
						old_formula: ca.formula
						new_formula: cb.formula
					}
				}
			}
		}
	}
	return out
}
