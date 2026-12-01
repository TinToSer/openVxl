module openvxl

import openvxl.coord

// col_letters converts a column number to its letters: 1 -> "A", 28 -> "AB".
pub fn col_letters(col int) string {
	return coord.col_name(col)
}

// col_number converts column letters to a number: "AB" -> 28.
pub fn col_number(letters string) !int {
	return coord.column_name_to_number(letters)
}

// cell_ref builds an A1 reference from 1-based column and row numbers.
pub fn cell_ref(col int, row int) string {
	return coord.cell_name(col, row)
}

// split_ref parses "B7" into (column, row) numbers.
pub fn split_ref(ref string) !(int, int) {
	return coord.cell_name_to_coordinates(ref)
}
