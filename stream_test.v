module openvxl

import os
import time

fn test_stream_writer_basic_roundtrip() {
	mut wb := new_workbook()
	mut sw := wb.new_stream_writer('Sheet1')!
	mut sheet := sw.sheet()
	sheet.set_col_width('A:A', 20)!
	money := wb.new_style(Style{ num_fmt: '#,##0.00' })
	sw.write('Name', 'Qty', 'Price')!
	for i in 0 .. 2000 {
		sw.set_row('A${i + 2}', [
			StreamCell{ value: 'item ${i} & <co>' },
			styled(i, 0),
			styled(f64(i) * 1.25, money),
			formula_cell('B${i + 2}*C${i + 2}', money),
		], StreamRowOpts{})!
	}
	assert sw.rows_written() == 2001
	data := wb.to_bytes()!
	back := open_bytes(data, OpenOptions{})!
	ws := back.sheet('Sheet1')!
	assert ws.max_row() == 2001
	assert ws.get_value('A2')! == CellValue('item 0 & <co>')
	assert ws.get_value('A2001')! == CellValue('item 1999 & <co>')
	v := ws.get_value('C1001')!
	assert v.as_f64()? == 999.0 * 1.25
	assert ws.get_formula('D3')! == 'B3*C3'
	assert ws.col_width(1) == 20
	assert back.get_cell_value('Sheet1', 'C1001')! == '1,248.75'
}

fn test_stream_rows_must_ascend() {
	mut wb := new_workbook()
	mut sw := wb.new_stream_writer('Sheet1')!
	sw.write_row(5, ['a'])!
	sw.write_row(5, ['b']) or { return }
	assert false, 'a repeated row number must be rejected'
}

fn test_stream_with_other_sheet_features_and_repeat_saves() {
	mut wb := new_workbook()
	mut sw := wb.new_stream_writer('Sheet1')!
	sw.write('h1', 'h2')!
	sw.write(1, 2)!
	sw.write(3, 4)!
	mut ws := sw.sheet()
	ws.merge_cells('D1:E1')!
	ws.set_hyperlink('A1', 'https://example.org', false, '', '')!
	ws.add_data_validation(list_validation('B2:B3', ['x', 'y']))!
	first := wb.to_bytes()!
	// a second save of the same workbook must give a valid package again
	sw.write(5, 6)!
	second := wb.to_bytes()!
	assert first.len > 500 && second.len > 500
	b1 := open_bytes(first, OpenOptions{})!
	b2 := open_bytes(second, OpenOptions{})!
	assert b1.sheet('Sheet1')!.max_row() == 3
	assert b2.sheet('Sheet1')!.max_row() == 4
	assert b2.sheet('Sheet1')!.merged_ranges() == ['D1:E1']
	assert b2.sheet('Sheet1')!.hyperlinks.len == 1
}

fn test_stream_dates_and_empty_stream() {
	mut wb := new_workbook()
	wb.create_sheet('Empty')!
	mut sw := wb.new_stream_writer('Empty')!
	_ = sw
	mut s1 := wb.new_stream_writer('Sheet1')!
	s1.write(time.Time{ year: 2024, month: 2, day: 29, hour: 12 })!
	data := wb.to_bytes()!
	back := open_bytes(data, OpenOptions{})!
	assert back.sheet('Empty')!.max_row() == 0
	assert back.get_cell_value('Sheet1', 'A1')! == '2024-02-29 12:00:00'
}

fn test_large_stream_stays_small_in_memory_and_valid() {
	mut wb := new_workbook()
	mut sw := wb.new_stream_writer('Sheet1')!
	n := 200_000
	for i in 0 .. n {
		sw.write(i, 'row-${i % 977}', f64(i) / 7.0, i % 2 == 0)!
	}
	data := wb.to_bytes()!
	assert data.len > 1_000_000
	out := os.getenv('OPENVXL_TEST_OUT')
	if out != '' {
		os.write_file_array(os.join_path(out, 'stream_big.xlsx'), data)!
	}
	back := open_bytes(data, OpenOptions{})!
	ws := back.sheet('Sheet1')!
	assert ws.max_row() == n
	assert ws.get_value('B${n}')! == CellValue('row-${(n - 1) % 977}')
}

fn test_read_only_iterates_rows_lazily() {
	mut wb := new_workbook()
	mut sw := wb.new_stream_writer('Sheet1')!
	for i in 0 .. 5000 {
		sw.write(i, 'v${i}', f64(i) / 2.0)!
	}
	data := wb.to_bytes()!
	mut ro := open_read_only_bytes(data, OpenOptions{})!
	assert ro.sheet_names == ['Sheet1']
	mut it := ro.rows('Sheet1')!
	mut n := 0
	mut last_sum := 0.0
	for {
		row := it.next() or { break }
		n++
		vals := row.values()
		assert vals.len == 3
		assert row.index == n
		if n == 5000 {
			last_sum = (vals[2].as_f64() or { -1.0 })
			assert vals[1] == CellValue('v4999')
		}
	}
	assert it.error() == ''
	assert n == 5000
	assert last_sum == 4999.0 / 2.0
	ro.rows('Nope') or { return }
	assert false
}
