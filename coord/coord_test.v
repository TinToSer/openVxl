module coord

fn test_column_conversion_roundtrip() {
	assert column_name_to_number('A')! == 1
	assert column_name_to_number('z')! == 26
	assert column_name_to_number('AA')! == 27
	assert column_name_to_number('XFD')! == 16384
	assert column_number_to_name(1)! == 'A'
	assert column_number_to_name(702)! == 'ZZ'
	assert column_number_to_name(703)! == 'AAA'
	assert column_number_to_name(16384)! == 'XFD'
	for n in 1 .. 16385 {
		assert column_name_to_number(column_number_to_name(n)!)! == n
	}
	column_name_to_number('XFE') or {
		assert true
		return
	}
	assert false
}

fn test_column_errors() {
	for bad in ['', 'A1', '1', 'ABCD', '$A'] {
		column_name_to_number(bad) or { continue }
		assert false, 'accepted ${bad}'
	}
	column_number_to_name(0) or { assert true }
	column_number_to_name(16385) or { assert true }
}

fn test_cell_refs() {
	c := parse_cell_ref('$B$7')!
	assert c.col == 2 && c.row == 7 && c.col_abs && c.row_abs
	assert c.str() == '$B$7'
	d := parse_cell_ref('c3')!
	assert d.col == 3 && !d.col_abs && d.str() == 'C3'
	e := parse_cell_ref('A$10')!
	assert !e.col_abs && e.row_abs && e.str() == 'A$10'
	for bad in ['', 'A', '1', 'A0', 'A1048577', 'A1B', '$', 'A$', '1A'] {
		parse_cell_ref(bad) or { continue }
		assert false, 'accepted ${bad}'
	}
	col, row := cell_name_to_coordinates('AB12')!
	assert col == 28 && row == 12
	assert coordinates_to_cell_name(28, 12)! == 'AB12'
	assert coordinates_to_cell_name(28, 12, true)! == '$AB$12'
	n, r := split_cell_name('XFD1048576')!
	assert n == 'XFD' && r == 1048576
}

fn test_ranges() {
	r := parse_range('A1:C5')!
	c1, r1, c2, r2 := r.bounds()
	assert c1 == 1 && r1 == 1 && c2 == 3 && r2 == 5
	assert r.cols() == 3 && r.rows() == 5 && r.size() == 15
	assert r.str() == 'A1:C5'
	assert parse_range('C5:A1')!.str() == 'A1:C5' // normalised
	assert parse_range('$A$1:$C$5')!.str() == 'A1:C5'
	assert parse_range('B2')!.str() == 'B2'
	assert parse_range('B2')!.is_single()
	assert parse_range('A:C')!.str() == 'A:C'
	assert parse_range('2:7')!.str() == '2:7'
	assert r.abs_str() == '$A$1:$C$5'
	assert r.contains(2, 3) && !r.contains(4, 3)
	assert r.contains_cell('C5') && !r.contains_cell('D5')
	assert !r.contains_cell('not a cell')
}

fn test_range_algebra() {
	a := parse_range('A1:C3')!
	b := parse_range('B2:E5')!
	ix := a.intersection(b) or { panic('expected an intersection') }
	assert ix.str() == 'B2:C3'
	assert a.union(b).str() == 'A1:E5'
	assert !a.is_disjoint(b)
	c := parse_range('F1:G2')!
	assert a.is_disjoint(c)
	assert a.intersection(c) == none
	assert parse_range('B2:C2')!.is_subset_of(a)
	assert a.shift(2, 3)!.str() == 'C4:E6'
	a.shift(-1, 0) or { assert true }
	assert a.expand(1, 1, 0, 0).str() == 'A1:D4'
	assert a.shrink(1, 1, 0, 0).str() == 'A1:B2'
	assert a.shrink(10, 10, 0, 0).str() == 'A1' // never collapses below a cell
	cells := parse_range('A1:B2')!.cells()!
	assert cells == [[1, 1]!, [2, 1]!, [1, 2]!, [2, 2]!]
	parse_range('A:XFD')!.cells() or { assert true }
}

fn test_multi_range() {
	m := parse_multi_range('A1:B2  D4 F:F')!
	assert m.ranges.len == 3
	assert m.str() == 'A1:B2 D4 F:F'
	assert m.contains(1, 1) && m.contains(4, 4) && m.contains(6, 999) && !m.contains(3, 3)
}

fn test_sheet_refs() {
	assert quote_sheet_name('Sheet1') == 'Sheet1'
	assert quote_sheet_name('My Sheet') == "'My Sheet'"
	assert quote_sheet_name("O'Brien") == "'O''Brien'"
	assert quote_sheet_name('A1') == "'A1'" // would be read as a cell
	assert quote_sheet_name('2024') == "'2024'"
	assert quote_sheet_name('Q&A') == "'Q&A'"
	assert unquote_sheet_name("'O''Brien'") == "O'Brien"
	s, rest, has := split_sheet_ref("'My Sheet'!A1:B2")
	assert has && s == 'My Sheet' && rest == 'A1:B2'
	s2, rest2, has2 := split_sheet_ref('Sheet1!$A$1')
	assert has2 && s2 == 'Sheet1' && rest2 == '$A$1'
	_, rest3, has3 := split_sheet_ref('A1:B2')
	assert !has3 && rest3 == 'A1:B2'
	s4, rest4, _ := split_sheet_ref("'a!b'!C3")
	assert s4 == 'a!b' && rest4 == 'C3'
	assert join_sheet_ref('My Sheet', 'A1') == "'My Sheet'!A1"
}

fn test_units() {
	assert pixels_to_emu(100) == 952500
	assert emu_to_pixels(952500) == 100
	assert cm_to_emu(1) == 360000
	assert inch_to_emu(1) == 914400
	assert col_width_to_pixels(8.43) == 65 // Excel's default column is 64px (+1 rounding)
	assert col_width_to_pixels(0) == 0
	assert row_height_to_pixels(15) == 20 // default row height 15pt = 20px
	assert pixels_to_col_width(col_width_to_pixels(20.0)) >= 19.9
}
