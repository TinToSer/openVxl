module openvxl

import strings
import openvxl.coord

// ---------------------------------------------------------------- built-in named styles

struct BuiltinStyle {
	id    int
	style Style
}

// builtin_style_def returns Excel's definition of a built-in cell style.
fn builtin_style_def(name string) ?BuiltinStyle {
	thin_grey := side('thin', 'B2B2B2')
	match name {
		'Title' {
			return BuiltinStyle{15, Style{
				font: Font{
					name:   'Calibri Light'
					size:   18
					color:  rgb('44546A')
					scheme: 'major'
				}
			}}
		}
		'Heading 1' {
			return BuiltinStyle{16, Style{
				font:   Font{
					bold:  true
					size:  15
					color: rgb('44546A')
				}
				border: Border{
					bottom: side('thick', '4472C4')
				}
			}}
		}
		'Heading 2' {
			return BuiltinStyle{17, Style{
				font:   Font{
					bold:  true
					size:  13
					color: rgb('44546A')
				}
				border: Border{
					bottom: side('thick', 'A9C0E8')
				}
			}}
		}
		'Heading 3' {
			return BuiltinStyle{18, Style{
				font:   Font{
					bold:  true
					size:  11
					color: rgb('44546A')
				}
				border: Border{
					bottom: side('medium', '8FAADC')
				}
			}}
		}
		'Heading 4' {
			return BuiltinStyle{19, Style{
				font: Font{
					bold:  true
					size:  11
					color: rgb('44546A')
				}
			}}
		}
		'Good' {
			return BuiltinStyle{26, Style{
				font: Font{
					color: rgb('006100')
				}
				fill: solid_fill('C6EFCE')
			}}
		}
		'Bad' {
			return BuiltinStyle{27, Style{
				font: Font{
					color: rgb('9C0006')
				}
				fill: solid_fill('FFC7CE')
			}}
		}
		'Neutral' {
			return BuiltinStyle{28, Style{
				font: Font{
					color: rgb('9C5700')
				}
				fill: solid_fill('FFEB9C')
			}}
		}
		'Input' {
			return BuiltinStyle{20, Style{
				font:   Font{
					color: rgb('3F3F76')
				}
				fill:   solid_fill('FFCC99')
				border: Border{
					left:   thin_grey
					right:  thin_grey
					top:    thin_grey
					bottom: thin_grey
				}
			}}
		}
		'Output' {
			return BuiltinStyle{21, Style{
				font:   Font{
					bold:  true
					color: rgb('3F3F3F')
				}
				fill:   solid_fill('F2F2F2')
				border: box_border('thin', '3F3F3F')
			}}
		}
		'Calculation' {
			return BuiltinStyle{22, Style{
				font:   Font{
					bold:  true
					color: rgb('FA7D00')
				}
				fill:   solid_fill('F2F2F2')
				border: box_border('thin', '7F7F7F')
			}}
		}
		'Check Cell' {
			return BuiltinStyle{23, Style{
				font:   Font{
					bold:  true
					color: rgb('FFFFFF')
				}
				fill:   solid_fill('A5A5A5')
				border: box_border('double', '3F3F3F')
			}}
		}
		'Linked Cell' {
			return BuiltinStyle{24, Style{
				font:   Font{
					color: rgb('FA7D00')
				}
				border: Border{
					bottom: side('double', 'FF8001')
				}
			}}
		}
		'Total' {
			return BuiltinStyle{25, Style{
				font:   Font{
					bold: true
				}
				border: Border{
					top:    side('thin', '4472C4')
					bottom: side('double', '4472C4')
				}
			}}
		}
		'Note' {
			return BuiltinStyle{10, Style{
				fill:   solid_fill('FFFFCC')
				border: box_border('thin', 'B2B2B2')
			}}
		}
		'Warning Text' {
			return BuiltinStyle{11, Style{
				font: Font{
					color: rgb('FF0000')
				}
			}}
		}
		'Explanatory Text' {
			return BuiltinStyle{53, Style{
				font: Font{
					italic: true
					color:  rgb('7F7F7F')
				}
			}}
		}
		'Hyperlink' {
			return BuiltinStyle{8, Style{
				font: Font{
					underline: 'single'
					color:     rgb('0563C1')
				}
			}}
		}
		'Followed Hyperlink' {
			return BuiltinStyle{9, Style{
				font: Font{
					underline: 'single'
					color:     rgb('954F72')
				}
			}}
		}
		'Comma' {
			return BuiltinStyle{3, Style{
				num_fmt: '_(* #,##0.00_);_(* \\(#,##0.00\\);_(* "-"??_);_(@_)'
			}}
		}
		'Comma [0]' {
			return BuiltinStyle{6, Style{
				num_fmt: '_(* #,##0_);_(* \\(#,##0\\);_(* "-"_);_(@_)'
			}}
		}
		'Currency' {
			return BuiltinStyle{4, Style{
				num_fmt: '_("\$"* #,##0.00_);_("\$"* \\(#,##0.00\\);_("\$"* "-"??_);_(@_)'
			}}
		}
		'Currency [0]' {
			return BuiltinStyle{7, Style{
				num_fmt: '_("\$"* #,##0_);_("\$"* \\(#,##0\\);_("\$"* "-"_);_(@_)'
			}}
		}
		'Percent' {
			return BuiltinStyle{5, Style{
				num_fmt: '0%'
			}}
		}
		else {
			return none
		}
	}
}

// builtin_style_names lists the cell styles use_builtin_style can create.
pub fn builtin_style_names() []string {
	return ['Title', 'Heading 1', 'Heading 2', 'Heading 3', 'Heading 4', 'Good', 'Bad', 'Neutral',
		'Input', 'Output', 'Calculation', 'Check Cell', 'Linked Cell', 'Total', 'Note',
		'Warning Text', 'Explanatory Text', 'Hyperlink', 'Followed Hyperlink', 'Comma', 'Comma [0]',
		'Currency', 'Currency [0]', 'Percent']
}

// use_builtin_style makes one of Excel's built-in cell styles available and
// returns a ready-to-use cell style id: ws.set_style_id('A1', wb.use_builtin_style('Good')!).
pub fn (mut wb Workbook) use_builtin_style(name string) !int {
	def := builtin_style_def(name) or { return error('openvxl: unknown built-in style "${name}"') }
	mut exists := false
	for ns in wb.styles.named_styles {
		if ns.name == name {
			exists = true
		}
	}
	if !exists {
		wb.add_named_style(name, def.style)!
		wb.styles.named_styles[wb.styles.named_styles.len - 1].builtin_id = def.id
	}
	mut st := def.style
	st.named_style = name
	return wb.styles.register(st)
}

// ---------------------------------------------------------------- CSV

fn csv_escape(s string, delim u8) string {
	if s.contains_u8(delim) || s.contains('"') || s.contains('\n') || s.contains('\r') {
		return '"' + s.replace('"', '""') + '"'
	}
	return s
}

// to_csv renders the sheet as the text Excel shows, one line per row.
pub fn (ws &Worksheet) to_csv(delim string) string {
	d := if delim.len == 0 { u8(`,`) } else { delim[0] }
	rows := ws.rows_text()
	mut sb := strings.new_builder(1024)
	max_c := ws.max_col()
	for r in rows {
		for c in 0 .. max_c {
			if c > 0 {
				sb.write_u8(d)
			}
			if c < r.len {
				sb.write_string(csv_escape(r[c], d))
			}
		}
		sb.write_string('\n')
	}
	return sb.str()
}

// parse_csv splits CSV text into records (RFC 4180 quoting, any of \n \r\n \r).
pub fn parse_csv(text string, delim string) [][]string {
	d := if delim.len == 0 { u8(`,`) } else { delim[0] }
	mut rows := [][]string{}
	mut row := []string{}
	mut field := strings.new_builder(32)
	mut in_q := false
	mut i := 0
	mut pending := false
	for i < text.len {
		c := text[i]
		if in_q {
			if c == `"` {
				if i + 1 < text.len && text[i + 1] == `"` {
					field.write_u8(`"`)
					i++
				} else {
					in_q = false
				}
			} else {
				field.write_u8(c)
			}
		} else if c == `"` && field.len == 0 {
			in_q = true
			pending = true
		} else if c == d {
			row << field.str()
			field = strings.new_builder(32)
			pending = true
		} else if c == `\n` || c == `\r` {
			if c == `\r` && i + 1 < text.len && text[i + 1] == `\n` {
				i++
			}
			row << field.str()
			field = strings.new_builder(32)
			rows << row
			row = []string{}
			pending = false
		} else {
			field.write_u8(c)
			pending = true
		}
		i++
	}
	if pending || field.len > 0 || row.len > 0 {
		row << field.str()
		rows << row
	}
	return rows
}

// load_csv fills the sheet from CSV text starting at A1.  With guess_types
// numbers and TRUE/FALSE become typed cells; everything else stays text.
pub fn (mut ws Worksheet) load_csv(text string, delim string, guess_types bool) ! {
	for ri, rec in parse_csv(text, delim) {
		for ci, f in rec {
			if f == '' {
				continue
			}
			if guess_types {
				if n := parse_number(f) {
					if f.contains('.') || f.contains('e') || f.contains('E') {
						ws.set(ri + 1, ci + 1, n)!
					} else {
						ws.set(ri + 1, ci + 1, i64(n))!
					}
					continue
				}
				if f == 'TRUE' || f == 'FALSE' {
					ws.set(ri + 1, ci + 1, f == 'TRUE')!
					continue
				}
			}
			ws.set_text(ri + 1, ci + 1, f)!
		}
	}
}

// ---------------------------------------------------------------- search & replace

// search returns the references of cells whose displayed text contains `text`
// (case-insensitive unless match_case).
pub fn (ws &Worksheet) search(text string, match_case bool) []string {
	needle := if match_case { text } else { text.to_lower() }
	mut out := []string{}
	for rn in ws.sorted_rows() {
		r := ws.rows[rn] or { continue }
		for c in r.cells {
			v := ws.display_text(rn, c.col)
			hay := if match_case { v } else { v.to_lower() }
			if hay.contains(needle) {
				out << coord.cell_name(c.col, rn)
			}
		}
	}
	return out
}

// replace substitutes text inside string cells and returns how many cells changed.
pub fn (mut ws Worksheet) replace(old string, new_text string) int {
	if old == '' {
		return 0
	}
	mut n := 0
	for _, mut r in ws.rows {
		for mut c in r.cells {
			if c.formula != '' {
				continue
			}
			cur := c.value
			if cur is string {
				if cur.contains(old) {
					c.value = CellValue(cur.replace(old, new_text))
					n++
				}
			}
		}
	}
	return n
}

// get_all returns the used range as a 2-D list of values.
pub fn (ws &Worksheet) get_all() [][]CellValue {
	return ws.iter_rows(1, 0, 1, 0)
}
