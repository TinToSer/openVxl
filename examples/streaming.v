// streaming: write a large sheet with constant memory, then read it back lazily.
//
//   v -path "@vlib|@vmodules|D:/Work" run examples/streaming.v
module main

import time
import openvxl

fn run() ! {
	n := 100_000
	mut wb := openvxl.new_workbook()
	mut sw := wb.new_stream_writer('Sheet1')!

	// configure the sheet before the first row
	mut sheet := sw.sheet()
	sheet.set_col_width('A:A', 12)!
	sheet.freeze_panes('A2')!
	price := wb.new_style(openvxl.Style{
		num_fmt: '#,##0.00'
	})

	t := time.new_stopwatch()
	sw.write('id', 'name', 'price', 'in stock')!
	for i in 1 .. n + 1 {
		sw.set_row('A${i + 1}', [
			openvxl.StreamCell{
				value: i
			},
			openvxl.StreamCell{
				value: 'item ${i}'
			},
			openvxl.styled(f64(i) * 0.37, price),
			openvxl.StreamCell{
				value: i % 3 == 0
			},
		], openvxl.StreamRowOpts{})!
	}
	wb.save('streaming.xlsx')!
	println('wrote ${n} rows in ${t.elapsed().milliseconds()} ms')

	// read-only mode never builds the whole cell model
	t2 := time.new_stopwatch()
	mut ro := openvxl.open_read_only('streaming.xlsx')!
	mut it := ro.rows('Sheet1')!
	mut rows := 0
	mut total := 0.0
	for {
		row := it.next() or { break }
		rows++
		if rows > 1 {
			total += row.get(3).as_f64() or { 0.0 }
		}
	}
	if it.error() != '' {
		return error(it.error())
	}
	println('read ${rows} rows in ${t2.elapsed().milliseconds()} ms, sum of price = ${total:.2f}')
}

fn main() {
	run() or {
		eprintln('error: ${err}')
		exit(1)
	}
}
