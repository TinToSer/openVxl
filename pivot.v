module openvxl

import openvxl.coord
import openvxl.xml
import openvxl.xdate

// PivotField configures a field placed in the rows, columns, filter or data
// area of a PivotTable.
pub struct PivotField {
pub mut:
	name         string // column header in the source data range
	subtotal     string // data area aggregation: sum, count, average, max, min, product, countNums, stdDev, stdDevp, var, varp
	display_name string // optional custom label for data field ("Sum of Sales")
	num_fmt      string // optional number format for data field
}

// PivotTable describes a pivot table created on a worksheet.
pub struct PivotTable {
pub mut:
	name                string
	data_range          string // e.g. "Sheet1!A1:E100" or "A1:E100" (same sheet)
	pivot_range         string // destination anchor or range on this sheet, e.g. "G2:J20" or "G2"
	rows                []PivotField
	columns             []PivotField
	filter              []PivotField
	data                []PivotField
	row_grand_totals    bool   = true
	col_grand_totals    bool   = true
	show_drill          bool   = true
	show_row_headers    bool   = true
	show_col_headers    bool   = true
	show_row_stripes    bool
	show_col_stripes    bool
	show_last_column    bool   = true
	use_auto_formatting bool   = true
	compact_data        bool   = true
	classic_layout      bool
	style_name          string = 'PivotStyleLight16'
}

// add_pivot_table creates a new PivotTable on this worksheet.
pub fn (mut ws Worksheet) add_pivot_table(pt PivotTable) ! {
	if pt.data_range == '' {
		return error('openvxl: pivot table needs a data_range')
	}
	if pt.pivot_range == '' {
		return error('openvxl: pivot table needs a pivot_range')
	}
	src_sheet, src_ref, has_sheet := coord.split_sheet_ref(pt.data_range)
	src_ws := ws.wb.sheet(if has_sheet { src_sheet } else { ws.name })!
	r := coord.parse_range(src_ref)!
	if r.rows() < 2 || r.cols() < 1 {
		return error('openvxl: pivot table data_range must have at least a header row and one data row')
	}
	coord.parse_range(pt.pivot_range)!
	// Verify all referenced fields exist in the source header row
	mut headers := []string{cap: r.cols()}
	for c in r.min_col .. r.max_col + 1 {
		v := src_ws.get(r.min_row, c)
		headers << v.str().to_lower()
	}
	for f in pt.rows {
		if f.name.to_lower() !in headers {
			return error('openvxl: pivot row field "${f.name}" not found in source headers')
		}
	}
	for f in pt.columns {
		if f.name.to_lower() !in headers {
			return error('openvxl: pivot column field "${f.name}" not found in source headers')
		}
	}
	for f in pt.filter {
		if f.name.to_lower() !in headers {
			return error('openvxl: pivot filter field "${f.name}" not found in source headers')
		}
	}
	for f in pt.data {
		if f.name.to_lower() !in headers {
			return error('openvxl: pivot data field "${f.name}" not found in source headers')
		}
	}
	mut copy := pt
	if copy.name == '' {
		copy.name = 'PivotTable${ws.pivot_tables.len + 1}'
	}
	if !has_sheet {
		copy.data_range = coord.join_sheet_ref(ws.name, r.str())
	}
	ws.pivot_tables << copy
}

struct PivotCacheRef {
	cache_id int
	rid      string
}

// write_pivot_tables emits all pivot table parts, caches and records for a sheet
// and appends workbook-level <pivotCaches> entries into `p.pivot_caches`.
fn (mut p Packager) write_pivot_tables(mut ws Worksheet, mut rels []RawRel, mut wb_rels []RawRel) ! {
	for pt in ws.pivot_tables {
		src_sheet, src_ref, _ := coord.split_sheet_ref(pt.data_range)
		src_ws := p.wb.sheet(src_sheet) or { p.wb.sheet(ws.name)! }
		r := coord.parse_range(src_ref)!
		loc_r := coord.parse_range(pt.pivot_range)!

		// Extract headers and unique shared items per field from source sheet
		n_cols := r.cols()
		n_records := r.rows() - 1
		mut headers := []string{cap: n_cols}
		mut field_items := [][]CellValue{len: n_cols, init: []CellValue{}}
		mut field_item_keys := []map[string]int{len: n_cols}
		mut field_is_num := []bool{len: n_cols, init: true}
		mut field_is_str := []bool{len: n_cols}
		mut field_min := []f64{len: n_cols}
		mut field_max := []f64{len: n_cols}
		mut field_has_num := []bool{len: n_cols}
		for ci in 0 .. n_cols {
			hv := src_ws.get(r.min_row, r.min_col + ci)
			headers << if hv is Empty { 'Column${ci + 1}' } else { hv.str() }
		}

		epoch := if p.wb.date1904 { xdate.Epoch.mac1904 } else { xdate.Epoch.windows1900 }
		mut records := [][]int{len: n_records}
		for ri in 0 .. n_records {
			mut rec := []int{len: n_cols, init: -1}
			for ci in 0 .. n_cols {
				val := src_ws.get(r.min_row + 1 + ri, r.min_col + ci)
				if val is Empty {
					continue
				}
				if val.kind() == .number {
					f := val.as_f64() or { 0.0 }
					if !field_has_num[ci] {
						field_min[ci] = f
						field_max[ci] = f
						field_has_num[ci] = true
					} else {
						if f < field_min[ci] {
							field_min[ci] = f
						}
						if f > field_max[ci] {
							field_max[ci] = f
						}
					}
					key := 'n:${num_to_str(f)}'
					if idx := field_item_keys[ci][key] {
						rec[ci] = idx
					} else {
						idx := field_items[ci].len
						field_items[ci] << CellValue(f)
						field_item_keys[ci][key] = idx
						rec[ci] = idx
					}
				} else {
					field_is_num[ci] = false
					field_is_str[ci] = true
					s := val.str()
					key := 's:${s}'
					if idx := field_item_keys[ci][key] {
						rec[ci] = idx
					} else {
						idx := field_items[ci].len
						field_items[ci] << CellValue(s)
						field_item_keys[ci][key] = idx
						rec[ci] = idx
					}
				}
			}
			records[ri] = rec
		}

		// Helper to resolve field name -> index
		find_field := fn [headers] (name string) int {
			lo := name.to_lower()
			for i, h in headers {
				if h.to_lower() == lo {
					return i
				}
			}
			return -1
		}

		// 1. pivotCacheRecordsN.xml
		rec_part := p.namer.next('xl/pivotCache', 'pivotCacheRecords', 'xml')
		mut rw := xml.new_writer()
		rw.declaration()
		rw.start('pivotCacheRecords', 'xmlns', ns_main, 'xmlns:r', ns_r, 'count', '${n_records}')
		for ri in 0 .. n_records {
			rw.start('r')
			for ci in 0 .. n_cols {
				val := src_ws.get(r.min_row + 1 + ri, r.min_col + ci)
				match val {
					Empty {
						rw.empty('m')
					}
					int {
						rw.empty('n', 'v', '${val}')
					}
					i64 {
						rw.empty('n', 'v', '${val}')
					}
					f64 {
						rw.empty('n', 'v', num_to_str(val))
					}
					bool {
						rw.empty('b', 'v', if val { '1' } else { '0' })
					}
					xdate.DateTime {
						rw.empty('n', 'v', num_to_str(xdate.to_serial(val, epoch)))
					}
					else {
						if records[ri][ci] >= 0 {
							rw.empty('x', 'v', '${records[ri][ci]}')
						} else {
							rw.empty('s', 'v', val.str())
						}
					}
				}
			}
			rw.end()
		}
		p.add_xml(rec_part, ct_pivot_cache_rec, rw.str())!

		// 2. pivotCacheDefinitionN.xml + rels
		def_part := p.namer.next('xl/pivotCache', 'pivotCacheDefinition', 'xml')
		def_rels := [
			RawRel{
				id:     'rId1'
				typ:    rel_pivot_records
				part:   rec_part
				target: rec_part
			},
		]
		p.add_xml(rels_part_name(def_part), '', rels_xml(def_rels, def_part))!

		mut dw := xml.new_writer()
		dw.declaration()
		dw.start('pivotCacheDefinition', 'xmlns', ns_main, 'xmlns:r', ns_r, 'r:id', 'rId1',
			'refreshOnLoad', '1', 'refreshedBy', 'openVxl', 'recordCount', '${n_records}')
		dw.start('cacheSource', 'type', 'worksheet')
		dw.empty('worksheetSource', 'ref', r.str(), 'sheet', src_ws.name)
		dw.end()
		dw.start('cacheFields', 'count', '${n_cols}')
		for ci in 0 .. n_cols {
			dw.start('cacheField', 'name', headers[ci], 'numFmtId', '0')
			mut sa := []string{}
			if field_has_num[ci] && !field_is_str[ci] {
				sa << ['containsSemiMixedTypes', '0', 'containsString', '0', 'containsNumber', '1',
					'minValue', num_to_str(field_min[ci]), 'maxValue', num_to_str(field_max[ci])]
				dw.empty('sharedItems', ...sa)
			} else {
				sa << ['count', '${field_items[ci].len}']
				dw.start('sharedItems', ...sa)
				for it in field_items[ci] {
					if it is f64 {
						dw.empty('n', 'v', num_to_str(it))
					} else {
						dw.empty('s', 'v', it.str())
					}
				}
				dw.end()
			}
			dw.end()
		}
		dw.end()
		p.add_xml(def_part, ct_pivot_cache_def, dw.str())!

		// Register cache in workbook.xml.rels and workbook <pivotCaches>
		cache_id := p.next_cache_id
		p.next_cache_id++
		wb_rid := next_rid(wb_rels)
		wb_rels << RawRel{
			id:     wb_rid
			typ:    rel_pivot_cache
			part:   def_part
			target: def_part
		}
		p.pivot_caches << PivotCacheRef{
			cache_id: cache_id
			rid:      wb_rid
		}

		// 3. pivotTableN.xml + rels
		pt_part := p.namer.next('xl/pivotTables', 'pivotTable', 'xml')
		pt_rels := [
			RawRel{
				id:     'rId1'
				typ:    rel_pivot_cache
				part:   def_part
				target: def_part
			},
		]
		p.add_xml(rels_part_name(pt_part), '', rels_xml(pt_rels, pt_part))!

		// Build lookup sets for field placement
		mut row_set := map[int]bool{}
		mut col_set := map[int]bool{}
		mut flt_set := map[int]bool{}
		mut dat_set := map[int]bool{}
		mut row_indices := []int{}
		mut col_indices := []int{}
		mut flt_indices := []int{}
		for f in pt.rows {
			fi := find_field(f.name)
			if fi >= 0 {
				row_set[fi] = true
				row_indices << fi
			}
		}
		for f in pt.columns {
			fi := find_field(f.name)
			if fi >= 0 {
				col_set[fi] = true
				col_indices << fi
			}
		}
		for f in pt.filter {
			fi := find_field(f.name)
			if fi >= 0 {
				flt_set[fi] = true
				flt_indices << fi
			}
		}
		for f in pt.data {
			fi := find_field(f.name)
			if fi >= 0 {
				dat_set[fi] = true
			}
		}

		mut tw := xml.new_writer()
		tw.declaration()
		mut pta := ['xmlns', ns_main, 'name', pt.name, 'cacheId', '${cache_id}', 'applyNumberFormats',
			'0', 'applyBorderFormats', '0', 'applyFontFormats', '0', 'applyPatternFormats', '0',
			'applyAlignmentFormats', '0', 'applyWidthHeightFormats', '1', 'dataCaption', 'Values',
			'useAutoFormatting', bool01(pt.use_auto_formatting), 'itemPrintTitles', '1',
			'outline', bool01(!pt.classic_layout), 'outlineData', bool01(!pt.classic_layout),
			'compact', bool01(!pt.classic_layout), 'compactData', bool01(pt.compact_data),
			'rowGrandTotals', bool01(pt.row_grand_totals), 'colGrandTotals',
			bool01(pt.col_grand_totals), 'showDrill', bool01(pt.show_drill)]
		if pt.classic_layout {
			pta << ['gridDropZones', '1']
		}
		tw.start('pivotTableDefinition', ...pta)
		first_data_row := if pt.columns.len > 0 { 2 } else { 1 }
		first_data_col := if pt.rows.len > 0 { 1 } else { 0 }
		tw.empty('location', 'ref', loc_r.str(), 'firstHeaderRow', '1', 'firstDataRow',
			'${first_data_row}', 'firstDataCol', '${first_data_col}')
		tw.start('pivotFields', 'count', '${n_cols}')
		for ci in 0 .. n_cols {
			mut fa := []string{}
			if ci in row_set {
				fa << ['axis', 'axisRow']
			} else if ci in col_set {
				fa << ['axis', 'axisCol']
			} else if ci in flt_set {
				fa << ['axis', 'axisPage']
			}
			if ci in dat_set {
				fa << ['dataField', '1']
			}
			fa << ['showAll', '0']
			if ci in row_set || ci in col_set || ci in flt_set {
				tw.start('pivotField', ...fa)
				tw.start('items', 'count', '${field_items[ci].len + 1}')
				for k in 0 .. field_items[ci].len {
					tw.empty('item', 'x', '${k}')
				}
				tw.empty('item', 't', 'default')
				tw.end()
				tw.end()
			} else {
				tw.empty('pivotField', ...fa)
			}
		}
		tw.end()
		if row_indices.len > 0 {
			tw.start('rowFields', 'count', '${row_indices.len}')
			for fi in row_indices {
				tw.empty('field', 'x', '${fi}')
			}
			tw.end()
		}
		if col_indices.len > 0 || pt.data.len > 1 {
			cnt := col_indices.len + if pt.data.len > 1 { 1 } else { 0 }
			tw.start('colFields', 'count', '${cnt}')
			for fi in col_indices {
				tw.empty('field', 'x', '${fi}')
			}
			if pt.data.len > 1 {
				tw.empty('field', 'x', '-2')
			}
			tw.end()
		}
		if flt_indices.len > 0 {
			tw.start('pageFields', 'count', '${flt_indices.len}')
			for fi in flt_indices {
				tw.empty('pageField', 'fld', '${fi}', 'hier', '-1')
			}
			tw.end()
		}
		if pt.data.len > 0 {
			tw.start('dataFields', 'count', '${pt.data.len}')
			for f in pt.data {
				fi := find_field(f.name)
				if fi < 0 {
					continue
				}
				sub := if f.subtotal != '' { f.subtotal } else { 'sum' }
				lbl := if f.display_name != '' {
					f.display_name
				} else {
					'${sub.title()} of ${f.name}'
				}
				mut dfa := ['name', lbl, 'fld', '${fi}']
				if sub != 'sum' {
					dfa << ['subtotal', sub]
				}
				if f.num_fmt != '' {
					nf_id := p.wb.styles.num_fmt_id(f.num_fmt)
					dfa << ['numFmtId', '${nf_id}']
				}
				tw.empty('dataField', ...dfa)
			}
			tw.end()
		}
		tw.empty('pivotTableStyleInfo', 'name', pt.style_name, 'showRowHeaders',
			bool01(pt.show_row_headers), 'showColHeaders', bool01(pt.show_col_headers),
			'showRowStripes', bool01(pt.show_row_stripes), 'showColStripes',
			bool01(pt.show_col_stripes), 'showLastColumn', bool01(pt.show_last_column))
		p.add_xml(pt_part, ct_pivot_table, tw.str())!

		// Link pivotTable from worksheet .rels
		pt_rid := next_rid(rels)
		rels << RawRel{
			id:     pt_rid
			typ:    rel_pivot_table
			part:   pt_part
			target: pt_part
		}
	}
}
