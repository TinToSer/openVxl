module openvxl

import strings
import openvxl.coord
import openvxl.zip
import openvxl.xdate

// StreamCell is a value with an optional style and formula for streamed rows.
pub struct StreamCell {
pub:
	value   CellValue
	style   int
	formula string
}

// styled wraps a value with a style id: sw.set_row('A1', [styled(1.5, money), ...]).
pub fn styled(v CellValue, style int) StreamCell {
	return StreamCell{
		value: v
		style: style
	}
}

// formula_cell creates a streamed formula cell.
pub fn formula_cell(f string, style int) StreamCell {
	return StreamCell{
		formula: f
		style:   style
	}
}

// StreamRowOpts are optional row properties.
pub struct StreamRowOpts {
pub:
	height        f64
	hidden        bool
	style         int
	outline_level int
}

// StreamState holds the compressed rows of a sheet written in streaming mode.
@[heap]
pub struct StreamState {
mut:
	entry     zip.StreamEntry
	started   bool
	last_row  int
	max_col   int
	row_count int
	buf       strings.Builder
	col_names []string // cached column letters, grown lazily
	sst       SharedStrings // unused: streamed strings are inline
}

// drain pushes the serialised rows into the compressor.
fn (mut st StreamState) drain() {
	if st.buf.len > 0 {
		st.entry.write_string(st.buf.str())
		st.buf = strings.new_builder(4096)
	}
}

fn (mut st StreamState) snapshot(ws &Worksheet, tail string) ([]u8, u32, u64) {
	if !st.started {
		st.begin(ws)
	}
	st.drain()
	return st.entry.snapshot(('</sheetData>' + tail).bytes())
}

fn (mut st StreamState) begin(ws &Worksheet) {
	st.started = true
	st.entry.write_string(sheet_head(ws, ws.view.tab_selected, false) + '<sheetData>')
}

// StreamWriter appends rows to a sheet one by one with constant memory: rows
// are serialised and compressed immediately and never kept as cell objects.
// Configure the sheet (column widths, panes, ...) through sheet() *before*
// writing the first row; merges, tables, validations etc. can be added any time.
@[heap]
pub struct StreamWriter {
mut:
	wb    &Workbook
	ws    &Worksheet
	state &StreamState
}

// new_stream_writer switches an empty sheet into streaming mode.
pub fn (mut wb Workbook) new_stream_writer(sheet string) !&StreamWriter {
	mut ws := wb.sheet(sheet)!
	if ws.rows.len > 0 {
		return error('openvxl: sheet "${sheet}" already has data; streaming needs an empty sheet')
	}
	if !isnil(ws.stream) {
		return error('openvxl: sheet "${sheet}" is already being streamed')
	}
	st := &StreamState{
		entry: zip.new_stream_entry(6)
		buf:   strings.new_builder(4096)
	}
	ws.stream = st
	return &StreamWriter{
		wb:    wb
		ws:    ws
		state: st
	}
}

// sheet returns the underlying worksheet for column widths, merges, tables ...
pub fn (mut sw StreamWriter) sheet() &Worksheet {
	return sw.ws
}

fn (mut sw StreamWriter) ensure_started() {
	if !sw.state.started {
		sw.state.begin(sw.ws)
	}
}

// set_row writes one row.  `ref` is the top-left cell ("A1"; its row number
// selects the row, its column the first cell).  Rows must come in ascending order.
pub fn (mut sw StreamWriter) set_row(ref string, cells []StreamCell, opts StreamRowOpts) ! {
	row, col := parse_ref(ref)!
	sw.write_cells(row, col, cells, opts)!
}

// write_row writes plain values starting at column A of the given row.
pub fn (mut sw StreamWriter) write_row(row int, values []CellValue) ! {
	mut cells := []StreamCell{cap: values.len}
	for v in values {
		cells << StreamCell{
			value: v
		}
	}
	sw.write_cells(row, 1, cells, StreamRowOpts{})!
}

// write appends a row below the last written one: sw.write('Apple', 3, 1.5)!
pub fn (mut sw StreamWriter) write(values ...CellValue) ! {
	sw.write_row(sw.state.last_row + 1, values)!
}

fn (mut sw StreamWriter) write_cells(row int, col int, cells []StreamCell, opts StreamRowOpts) ! {
	if row <= sw.state.last_row {
		return error('openvxl: stream rows must be written in ascending order (row ${row} after ${sw.state.last_row})')
	}
	check_rc(row, col)!
	if col + cells.len - 1 > coord.max_cols {
		return error('openvxl: row ${row} has too many cells')
	}
	sw.ensure_started()
	epoch := if sw.wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
	sw.state.buf.write_string('<row r="${row}"')
	if opts.style > 0 {
		sw.state.buf.write_string(' s="${opts.style}" customFormat="1"')
	}
	if opts.height > 0 {
		sw.state.buf.write_string(' ht="${num_to_str(opts.height)}" customHeight="1"')
	}
	if opts.hidden {
		sw.state.buf.write_string(' hidden="1"')
	}
	if opts.outline_level > 0 {
		sw.state.buf.write_string(' outlineLevel="${opts.outline_level}"')
		if opts.outline_level > sw.ws.format.outline_level_row {
			sw.ws.format.outline_level_row = opts.outline_level
		}
	}
	if cells.len == 0 {
		sw.state.buf.write_string('/>')
	} else {
		sw.state.buf.write_u8(`>`)
		need := col + cells.len + 1
		if sw.state.col_names.len < need {
			old := sw.state.col_names.len
			for c_idx in old .. need {
				sw.state.col_names << if c_idx == 0 { '' } else { coord.col_name(c_idx) }
			}
		}
		if col + cells.len - 1 > sw.state.max_col {
			sw.state.max_col = col + cells.len - 1
		}
		for i, sc in cells {
			c := col + i
			mut value := sc.value.normalized()
			mut ftext := if sc.formula.starts_with('=') { sc.formula[1..] } else { sc.formula }
			if ftext == '' {
				if value is string {
					text := value
					if text.len > 1 && text[0] == `=` {
						ftext = text[1..]
						value = CellValue(Empty{})
					} else {
						value = CellValue(truncate_text(text))
					}
				}
			}
			mut style := sc.style
			// dates need a date format or Excel shows the serial number
			if value is xdate.DateTime && !sw.wb.styles.is_date_xf(style) {
				mut st := sw.wb.styles.style_of(style)
				st.num_fmt = date_format_for(value)
				style = sw.wb.styles.register(st)
			}
			cell := Cell{
				col:     c
				value:   value
				style:   style
				formula: ftext
			}
			write_cell(mut sw.state.buf, row, &cell, sw.state.col_names, mut sw.state.sst, epoch,
				true)
		}
		sw.state.buf.write_string('</row>')
	}
	sw.state.last_row = row
	sw.state.row_count++
	// hand the serialised rows to the compressor in sizeable chunks
	if sw.state.buf.len >= 256 * 1024 {
		sw.state.drain()
	}
}

// flush pushes buffered rows into the compressed stream.  It is called
// automatically when the workbook is saved.
pub fn (mut sw StreamWriter) flush() ! {
	sw.ensure_started()
	sw.state.drain()
}

// rows_written returns how many rows were written so far.
pub fn (sw &StreamWriter) rows_written() int {
	return sw.state.row_count
}

// max_row returns the highest row number written so far.
pub fn (sw &StreamWriter) max_row() int {
	return sw.state.last_row
}

// max_col returns the highest column number written so far.
pub fn (sw &StreamWriter) max_col() int {
	return sw.state.max_col
}

// set_col_width sets column width on the streamed sheet (must be called before the first row).
pub fn (mut sw StreamWriter) set_col_width(cols string, width f64) ! {
	if sw.state.started {
		return error('openvxl: set_col_width on a StreamWriter must be called before writing rows')
	}
	sw.ws.set_col_width(cols, width)!
}

// merge_cells registers a merged range on the streamed sheet (allowed at any time before save).
pub fn (mut sw StreamWriter) merge_cells(range_ref string) ! {
	sw.ws.merge_cells(range_ref)!
}
