// report: a styled report with a table, validation, conditional formatting,
// charts, a sparkline and print settings.
//
//   v -path "@vlib|@vmodules|D:/Work" run examples/report.v
module main

import openvxl

fn run() ! {
	mut wb := openvxl.new_workbook()
	mut ws := wb.sheet('Sheet1')!
	ws.name = 'Report'
	wb.props.title = 'Quarterly report'
	wb.props.creator = 'openVxl example'

	months := ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun']
	north := [120, 135, 150, 142, 160, 171]
	south := [90, 96, 101, 120, 118, 130]
	ws.set_row_at('A1', ['Month', 'North', 'South', 'Total'])!
	for i, m in months {
		r := i + 2
		ws.set_value('A${r}', m)!
		ws.set_value('B${r}', north[i])!
		ws.set_value('C${r}', south[i])!
		ws.set_formula('D${r}', 'B${r}+C${r}')!
	}

	// an Excel table with banded rows
	ws.add_table(openvxl.Table{
		ref:        'A1:D7'
		name:       'Quarterly'
		style_name: 'TableStyleMedium2'
	})!

	// a drop-down list for entering a region
	ws.set_value('F1', 'Region:')!
	ws.add_data_validation(openvxl.list_validation('G1', ['North', 'South', 'Both']))!
	ws.set_value('G1', 'Both')!

	// conditional formatting: highlight big totals and add data bars
	ws.add_conditional_format('D2:D7', [
		openvxl.cf_cell_is('greaterThan', ['270'], openvxl.Style{
			font: openvxl.Font{
				bold:  true
				color: openvxl.rgb('9C0006')
			}
			fill: openvxl.solid_fill('FFC7CE')
		}),
	])!
	ws.add_conditional_format('B2:B7', [openvxl.cf_data_bar('5B9BD5')])!

	// a sparkline beside the table
	ws.add_sparkline(openvxl.SparklineGroup{
		typ:        'line'
		markers:    true
		sparklines: [openvxl.Sparkline{
			location: 'E2'
			range:    'Report!B2:B7'
		}]
	})!

	// charts reference ranges by their sheet-qualified address
	ws.add_chart(openvxl.Chart{
		cell:   'A10'
		typ:    .col
		title:  'Revenue by region'
		series: [
			openvxl.ChartSeries{
				name:       'Report!\$B\$1'
				categories: 'Report!\$A\$2:\$A\$7'
				values:     'Report!\$B\$2:\$B\$7'
				fill_color: '4472C4'
			},
			openvxl.ChartSeries{
				name:       'Report!\$C\$1'
				categories: 'Report!\$A\$2:\$A\$7'
				values:     'Report!\$C\$2:\$C\$7'
				fill_color: 'ED7D31'
			},
		]
		y_axis: openvxl.ChartAxis{
			title: 'Units'
		}
	})!
	ws.add_chart(openvxl.Chart{
		cell:   'J10'
		typ:    .line
		title:  'Total trend'
		series: [
			openvxl.ChartSeries{
				name:       'Report!\$D\$1'
				categories: 'Report!\$A\$2:\$A\$7'
				values:     'Report!\$D\$2:\$D\$7'
				marker:     openvxl.ChartMarker{
					symbol: 'circle'
					size:   7
				}
			},
		]
	})!

	// printing
	ws.set_page_setup('landscape', 9, 0)
	ws.set_print_area('A1:H30')
	ws.set_header_footer('&C&BQuarterly report', '&CPage &P of &N')
	ws.set_col_width('A:D', 11)!

	wb.calculate()!
	wb.save('report.xlsx')!
	println('saved report.xlsx')
}

fn main() {
	run() or {
		eprintln('error: ${err}')
		exit(1)
	}
}
