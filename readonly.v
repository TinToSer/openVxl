module openvxl

import os
import time
import openvxl.zip
import openvxl.xml
import openvxl.numfmt
import openvxl.xdate

// ReadOnlyWorkbook gives forward-only access to the rows of large sheets
// without building the whole cell model (openpyxl's read_only mode).  Styles
// and shared strings are loaded; worksheet XML is parsed lazily, row by row.
@[heap]
pub struct ReadOnlyWorkbook {
pub:
	sheet_names []string
mut:
	ctx   &ReadCtx
	parts map[string]string // sheet name (lower case) -> part name
}

// open_read_only opens a workbook for streaming reads.
pub fn open_read_only(path string) !&ReadOnlyWorkbook {
	return open_read_only_with(path, OpenOptions{})
}

// open_read_only_with opens a workbook for streaming reads with options (e.g. password).
pub fn open_read_only_with(path string, opts OpenOptions) !&ReadOnlyWorkbook {
	data := os.read_bytes(path) or { return error('openvxl: cannot read ${path}: ${err}') }
	return open_read_only_bytes(data, opts)
}

pub fn open_read_only_bytes(data []u8, opts OpenOptions) !&ReadOnlyWorkbook {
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
	mut c := &ReadCtx{
		wb:   wb
		zr:   zr
		opts: opts
		lazy: true
	}
	c.load()!
	mut parts := map[string]string{}
	mut names := []string{}
	for ws in wb.sheets {
		names << ws.name
		if ws.opaque_part != '' && !ws.opaque {
			parts[ws.name.to_lower()] = ws.opaque_part
		}
	}
	return &ReadOnlyWorkbook{
		sheet_names: names
		ctx:         c
		parts:       parts
	}
}

// styles returns the workbook stylesheet (number formats, fonts ...).
pub fn (b &ReadOnlyWorkbook) styles() &StyleSheet {
	return b.ctx.wb.styles
}

// epoch returns the workbook's date epoch (1900 or 1904).
pub fn (b &ReadOnlyWorkbook) epoch() xdate.Epoch {
	return b.ctx.epoch()
}

// RowData is one row produced by a RowIter.
pub struct RowData {
pub:
	index         int // 1-based row number
	cells         []Cell
	height        f64
	hidden        bool
	outline_level int
}

// values returns the row as a dense list from column A to its last cell.
pub fn (r &RowData) values() []CellValue {
	if r.cells.len == 0 {
		return []CellValue{}
	}
	last := r.cells[r.cells.len - 1].col
	mut out := []CellValue{len: last, init: CellValue(Empty{})}
	for c in r.cells {
		out[c.col - 1] = c.value
	}
	return out
}

// get returns the value of a column (1-based) or Empty.
pub fn (r &RowData) get(col int) CellValue {
	for c in r.cells {
		if c.col == col {
			return c.value
		}
		if c.col > col {
			break
		}
	}
	return CellValue(Empty{})
}

// display_values returns the row's cells rendered through their number formats
// (matching Excel's display text), from column A to the last populated cell.
pub fn (r &RowData) display_values(styles &StyleSheet, epoch xdate.Epoch) []string {
	if r.cells.len == 0 {
		return []string{}
	}
	last := r.cells[r.cells.len - 1].col
	mut out := []string{len: last}
	mut f := numfmt.new_formatter(epoch)
	for c in r.cells {
		code := styles.number_format(c.style)
		out[c.col - 1] = match c.value {
			Empty {
				''
			}
			string {
				f.format_text(c.value, code)
			}
			int {
				f.format_f64(f64(c.value), code)
			}
			i64 {
				f.format_f64(f64(c.value), code)
			}
			f64 {
				f.format_f64(c.value, code)
			}
			bool {
				if c.value { 'TRUE' } else { 'FALSE' }
			}
			CellError {
				c.value.str()
			}
			xdate.DateTime {
				f.format_f64(xdate.to_serial(c.value, epoch), if xdate.is_date_format(code) {
					code
				} else {
					'yyyy-mm-dd h:mm:ss'
				})
			}
			time.Time {
				c.value.format_ss()
			}
			RichText {
				c.value.plain()
			}
		}
	}
	return out
}

// RowIter walks the rows of one sheet.
@[heap]
pub struct RowIter {
mut:
	ctx      &ReadCtx
	p        xml.Parser
	shfm     map[int]SharedFormula
	prev_row int
	started  bool
	done     bool
	last_err string
}

// rows starts a forward iteration over the rows of a sheet.
pub fn (mut b ReadOnlyWorkbook) rows(sheet string) !&RowIter {
	part := b.parts[sheet.to_lower()] or {
		return error('openvxl: sheet "${sheet}" does not exist')
	}
	doc := b.ctx.text(part)!
	return &RowIter{
		ctx: b.ctx
		p:   xml.new_parser(doc)
	}
}

// error returns the parse error that stopped the iteration, if any.
pub fn (it &RowIter) error() string {
	return it.last_err
}

// next returns the next row, or none at the end of the sheet (or on a parse
// error, which is then available through error()).
pub fn (mut it RowIter) next() ?RowData {
	if it.done {
		return none
	}
	if !it.started {
		// advance to <sheetData>
		for {
			t := it.p.next() or {
				it.fail(err.msg())
				return none
			}
			if t.kind == .eof {
				it.done = true
				return none
			}
			if t.kind == .start && t.name == 'sheetData' {
				it.started = true
				break
			}
		}
	}
	for {
		t := it.p.next() or {
			it.fail(err.msg())
			return none
		}
		match t.kind {
			.eof {
				it.done = true
				return none
			}
			.end {
				if t.name == 'sheetData' {
					it.done = true
					return none
				}
			}
			.start {
				if t.name != 'row' {
					it.p.skip() or {
						it.fail(err.msg())
						return none
					}
					continue
				}
				return it.read_row(t)
			}
			else {}
		}
	}
	return none
}

fn (mut it RowIter) fail(msg string) {
	it.last_err = msg
	it.done = true
}

fn (mut it RowIter) read_row(t xml.Token) ?RowData {
	mut rn := t.attr('r').int()
	if rn <= 0 {
		rn = it.prev_row + 1
	}
	it.prev_row = rn
	mut row := Row{}
	if t.has_attr('ht') {
		row.height = t.attr('ht').f64()
	}
	row.hidden = attr_bool(t.attr('hidden'))
	row.outline_level = t.attr('outlineLevel').int()
	if t.self_closing {
		it.p.skip() or {
			it.fail(err.msg())
			return none
		}
	} else {
		mut next_col := 1
		for {
			u := it.p.next() or {
				it.fail(err.msg())
				return none
			}
			if u.kind == .end {
				break
			}
			if u.kind == .eof {
				it.fail('truncated row ${rn}')
				return none
			}
			if u.kind != .start {
				continue
			}
			if u.name != 'c' {
				it.p.skip() or {
					it.fail(err.msg())
					return none
				}
				continue
			}
			next_col = it.ctx.parse_cell(mut row, rn, u, mut it.p, next_col, mut it.shfm) or {
				it.fail(err.msg())
				return none
			}
		}
	}
	return RowData{
		index:         rn
		cells:         row.cells
		height:        row.height
		hidden:        row.hidden
		outline_level: row.outline_level
	}
}
