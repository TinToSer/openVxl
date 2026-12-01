module openvxl

import os
import encoding.hex

const test_png_hex = '89504e470d0a1a0a0000000d49484452000000140000000a08020000003b37e9b10000001649444154789c63f8dfc34036225fe7a8e69e91a21900884234a897d78d8b0000000049454e44ae426082'

fn test_image_info() {
	png := hex.decode(test_png_hex)!
	info := image_info(png)!
	assert info.ext == 'png' && info.width == 20 && info.height == 10
	// GIF: header + logical screen size 7x5
	mut gif := 'GIF89a'.bytes()
	gif << [u8(7), 0, 5, 0, 0, 0, 0]
	g := image_info(gif)!
	assert g.ext == 'gif' && g.width == 7 && g.height == 5
	// BMP 3x2
	mut bmp := []u8{len: 30}
	bmp[0] = `B`
	bmp[1] = `M`
	bmp[18] = 3
	bmp[22] = 2
	b := image_info(bmp)!
	assert b.ext == 'bmp' && b.width == 3 && b.height == 2
	// JPEG: SOI, APP0 stub, SOF0 with 40x30
	jpg := [u8(0xff), 0xd8, 0xff, 0xe0, 0, 4, 0, 0, 0xff, 0xc0, 0, 11, 8, 0, 30, 0, 40, 3, 1, 0x22,
		0]
	j := image_info(jpg)!
	assert j.ext == 'jpeg' && j.width == 40 && j.height == 30
	svg := image_info('<svg xmlns="x" width="64" height="32"></svg>'.bytes())!
	assert svg.ext == 'svg' && svg.width == 64 && svg.height == 32
	image_info('not an image at all'.bytes()) or { return }
	assert false
}

fn build_drawing_demo() !&Workbook {
	mut wb := new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.set_row_at('A1', ['Month', 'North', 'South', 'Total'])!
	months := ['Jan', 'Feb', 'Mar', 'Apr', 'May']
	for i, m in months {
		r := i + 2
		ws.set_value('A${r}', m)!
		ws.set_value('B${r}', 10 + i * 3)!
		ws.set_value('C${r}', 20 - i * 2)!
		ws.set_formula('D${r}', 'B${r}+C${r}')!
	}
	ws.set_col_width('A:D', 12)!
	png := hex.decode(test_png_hex)!
	ws.add_picture(Picture{
		cell:     'F1'
		data:     png
		name:     'orange'
		alt_text: 'an orange box'
		width:    80
		height:   40
	})!
	series := [
		ChartSeries{
			name:       'Sheet1!$B$1'
			categories: 'Sheet1!$A$2:$A$6'
			values:     'Sheet1!$B$2:$B$6'
			fill_color: '4472C4'
		},
		ChartSeries{
			name:       'Sheet1!$C$1'
			categories: 'Sheet1!$A$2:$A$6'
			values:     'Sheet1!$C$2:$C$6'
			fill_color: 'ED7D31'
		},
	]
	ws.add_chart(Chart{
		cell:        'F8'
		typ:         .col
		series:      series
		title:       'Sales by month'
		x_axis:      ChartAxis{
			title: 'Month'
		}
		y_axis:      ChartAxis{
			title:         'Units'
			number_format: '0'
		}
		data_labels: DataLabels{
			enabled: true
		}
	})!
	ws.add_chart(Chart{
		cell:   'M8'
		typ:    .bar_stacked
		series: series
		title:  'Stacked bars'
	})!
	ws.add_chart(Chart{
		cell:   'F26'
		typ:    .line
		series: [
			ChartSeries{
				name:       'Sheet1!$D$1'
				categories: 'Sheet1!$A$2:$A$6'
				values:     'Sheet1!$D$2:$D$6'
				line:       ChartLine{
					color: '00B050'
					width: 2.5
				}
				marker:     ChartMarker{
					symbol: 'circle'
					size:   7
				}
				smooth:     true
			},
		]
		title:  'Totals'
	})!
	ws.add_chart(Chart{
		cell:        'M26'
		typ:         .pie
		series:      [
			ChartSeries{
				name:         'Sheet1!$B$1'
				categories:   'Sheet1!$A$2:$A$6'
				values:       'Sheet1!$B$2:$B$6'
				point_colors: ['FF0000', '00FF00', '0000FF', 'FFFF00', 'FF00FF']
			},
		]
		title:       'Pie'
		data_labels: DataLabels{
			enabled:      true
			show_percent: true
			show_value:   false
		}
	})!
	ws.add_chart(Chart{
		cell:   'F44'
		typ:    .scatter
		series: [
			ChartSeries{
				name:       'xy'
				categories: 'Sheet1!$B$2:$B$6'
				values:     'Sheet1!$C$2:$C$6'
				marker:     ChartMarker{
					symbol: 'diamond'
					size:   9
				}
				trendline:  'linear'
			},
		]
		title:  'Scatter with trend'
	})!
	// combo: columns + a line on the secondary axis
	ws.add_chart(Chart{
		cell:   'M44'
		typ:    .col
		series: [series[0]]
		title:  'Combo'
		combo:  [
			Chart{
				typ:    .line
				series: [
					ChartSeries{
						name:       'Sheet1!$D$1'
						categories: 'Sheet1!$A$2:$A$6'
						values:     'Sheet1!$D$2:$D$6'
						secondary:  true
					},
				]
			},
		]
	})!
	return wb
}

fn test_drawing_demo_builds_and_reloads() {
	mut wb := build_drawing_demo()!
	data := wb.to_bytes()!
	out := os.getenv('OPENVXL_TEST_OUT')
	if out != '' {
		os.write_file_array(os.join_path(out, 'drawing.xlsx'), data)!
	}
	mut back := open_bytes(data, OpenOptions{})!
	ws := back.sheet('Sheet1')!
	assert ws.preserved_drawing != ''
	// the chart and image parts survive a load -> save cycle untouched
	mut charts := 0
	mut images := 0
	for name, _ in back.parts {
		if name.starts_with('xl/charts/chart') && name.ends_with('.xml') {
			charts++
		}
		if name.starts_with('xl/media/') {
			images++
		}
	}
	assert charts == 6, 'expected 6 chart parts, got ${charts}'
	assert images == 1
	again := back.to_bytes()!
	assert again.len > 1000
}

fn test_adding_to_an_existing_drawing_does_not_duplicate() {
	mut wb := build_drawing_demo()!
	data := wb.to_bytes()!
	mut back := open_bytes(data, OpenOptions{})!
	mut ws := back.sheet('Sheet1')!
	png := hex.decode(test_png_hex)!
	ws.add_picture(Picture{
		cell: 'A20'
		data: png
	})!
	first := back.to_bytes()!
	second := back.to_bytes()! // saving twice must give an equivalent package
	assert first.len > 1000
	diff := if second.len > first.len { second.len - first.len } else { first.len - second.len }
	assert diff < 64
}
