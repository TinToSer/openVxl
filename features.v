module openvxl

import openvxl.coord

// This file defines the data model of every worksheet-level feature.  XML
// (de)serialisation lives in sheet_write.v / sheet_read.v.

pub enum SheetState {
	visible
	hidden
	very_hidden
}

pub fn (s SheetState) attr() string {
	return match s {
		.visible { '' }
		.hidden { 'hidden' }
		.very_hidden { 'veryHidden' }
	}
}

// ---------------------------------------------------------------- dimensions

// ColDim describes a run of columns [min, max] (1-based, inclusive).
pub struct ColDim {
pub mut:
	min           int
	max           int
	width         f64
	custom_width  bool
	hidden        bool
	style         int
	outline_level int
	collapsed     bool
	best_fit      bool
}

fn (a ColDim) same_format(b ColDim) bool {
	return a.width == b.width && a.custom_width == b.custom_width && a.hidden == b.hidden
		&& a.style == b.style && a.outline_level == b.outline_level && a.collapsed == b.collapsed
		&& a.best_fit == b.best_fit
}

@[heap]
pub struct Row {
pub mut:
	cells         []Cell
	height        f64
	custom_height bool
	hidden        bool
	outline_level int
	collapsed     bool
	style         int
	custom_format bool
	thick_top     bool
	thick_bottom  bool
}

// ---------------------------------------------------------------- views

pub struct Pane {
pub mut:
	x_split       f64
	y_split       f64
	top_left_cell string
	active_pane   string // bottomRight, topRight, bottomLeft, topLeft
	state         string // frozen, split, frozenSplit
}

pub struct Selection {
pub mut:
	pane           string
	active_cell    string
	sqref          string
	active_cell_id int
}

pub struct SheetView {
pub mut:
	show_grid_lines      bool = true
	show_row_col_headers bool = true
	show_zeros           bool = true
	show_outline_symbols bool = true
	show_ruler           bool = true
	show_formulas        bool
	right_to_left        bool
	tab_selected         bool
	zoom_scale           int = 100
	zoom_scale_normal    int
	view                 string // normal, pageBreakPreview, pageLayout
	top_left_cell        string
	color_id             int
	has_pane             bool
	pane                 Pane
	selections           []Selection
}

pub struct SheetProps {
pub mut:
	tab_color            Color
	code_name            string
	filter_mode          bool
	fit_to_page          bool
	summary_below        bool = true
	summary_right        bool = true
	auto_page_breaks     bool = true
	apply_styles         bool
	show_outline_symbols bool = true
}

pub struct SheetFormat {
pub mut:
	default_col_width  f64
	default_row_height f64
	base_col_width     int
	custom_height      bool
	zero_height        bool
	thick_top          bool
	thick_bottom       bool
	outline_level_row  int
	outline_level_col  int
}

// ---------------------------------------------------------------- page layout

pub struct PageMargins {
pub mut:
	left   f64 = 0.7
	right  f64 = 0.7
	top    f64 = 0.75
	bottom f64 = 0.75
	header f64 = 0.3
	footer f64 = 0.3
}

pub struct PageSetup {
pub mut:
	orientation           string // portrait, landscape
	paper_size            int
	scale                 int
	fit_to_width          int = -1
	fit_to_height         int = -1
	first_page_number     int
	use_first_page_number bool
	horizontal_dpi        int
	vertical_dpi          int
	black_and_white       bool
	draft                 bool
	cell_comments         string
	errors                string
	page_order            string
	has                   bool // anything set at all
}

pub struct PrintOptions {
pub mut:
	grid_lines          bool
	headings            bool
	horizontal_centered bool
	vertical_centered   bool
}

pub struct HeaderFooter {
pub mut:
	odd_header         string
	odd_footer         string
	even_header        string
	even_footer        string
	first_header       string
	first_footer       string
	different_odd_even bool
	different_first    bool
	scale_with_doc     bool = true
	align_with_margins bool = true
}

pub fn (h HeaderFooter) is_empty() bool {
	return h.odd_header == '' && h.odd_footer == '' && h.even_header == '' && h.even_footer == ''
		&& h.first_header == '' && h.first_footer == ''
}

pub struct PageBreak {
pub mut:
	id  int
	min int
	max int
	man bool = true
	pt  bool
}

// ---------------------------------------------------------------- protection

// SheetProtection describes sheet protection.  The permission fields mean
// "users may": e.g. format_cells = true lets people format cells on a
// protected sheet.  Everything is prohibited by default except selecting cells.
pub struct SheetProtection {
pub mut:
	enabled               bool
	password              string // legacy 16-bit hash as 4 hex digits
	algorithm_name        string
	hash_value            string
	salt_value            string
	spin_count            int
	objects               bool // protect drawing objects
	scenarios             bool
	format_cells          bool
	format_columns        bool
	format_rows           bool
	insert_columns        bool
	insert_rows           bool
	insert_hyperlinks     bool
	delete_columns        bool
	delete_rows           bool
	select_locked_cells   bool = true
	sort                  bool
	auto_filter           bool
	pivot_tables          bool
	select_unlocked_cells bool = true
}

pub struct WorkbookProtection {
pub mut:
	lock_structure bool
	lock_windows   bool
	lock_revision  bool
	password       string
	algorithm_name string
	hash_value     string
	salt_value     string
	spin_count     int
}

// ---------------------------------------------------------------- links, comments

pub struct Hyperlink {
pub mut:
	ref      string // cell or range
	target   string // external URL / file / mailto
	location string // internal location, e.g. "Sheet2!A1"
	display  string
	tooltip  string
}

pub struct Comment {
pub mut:
	ref      string
	author   string
	text     string
	rich     RichText
	has_rich bool
	width    int = 200
	height   int = 100
	visible  bool
}

// ---------------------------------------------------------------- data validation

pub struct DataValidation {
pub mut:
	sqref         string
	typ           string // whole, decimal, list, date, time, textLength, custom
	operator      string // between, notBetween, equal, notEqual, greaterThan, lessThan, ...
	formula1      string
	formula2      string
	allow_blank   bool
	show_input    bool = true
	show_error    bool = true
	show_dropdown bool = true // false hides the in-cell arrow
	error_style   string // stop, warning, information
	error_title   string
	error         string
	prompt_title  string
	prompt        string
}

// list_validation builds a drop-down list validation for a range.
pub fn list_validation(sqref string, items []string) DataValidation {
	return DataValidation{
		sqref:       sqref
		typ:         'list'
		formula1:    '"' + items.join(',') + '"'
		allow_blank: true
	}
}

// range_list_validation builds a drop-down fed from a cell range ("Sheet2!$A$1:$A$9").
pub fn range_list_validation(sqref string, source string) DataValidation {
	return DataValidation{
		sqref:       sqref
		typ:         'list'
		formula1:    source
		allow_blank: true
	}
}

// ---------------------------------------------------------------- conditional formatting

pub struct CfValue {
pub mut:
	typ   string // num, percent, max, min, formula, percentile
	value string
}

pub struct ColorScale {
pub mut:
	values []CfValue
	colors []Color
}

pub struct DataBar {
pub mut:
	min        CfValue
	max        CfValue
	color      Color
	show_value bool = true
	min_length int  = 10
	max_length int  = 90
}

pub struct IconSet {
pub mut:
	name       string // 3Arrows, 3TrafficLights1, 4Rating, 5Quarters ...
	values     []CfValue
	show_value bool = true
	reverse    bool
	percent    bool = true
}

pub struct CfRule {
pub mut:
	typ           string // cellIs, expression, colorScale, dataBar, iconSet, top10, aboveAverage, containsText, ...
	priority      int
	operator      string
	formulas      []string
	text          string
	rank          int
	percent       bool
	bottom        bool
	above_average bool = true
	equal_average bool
	std_dev       int
	time_period   string
	stop_if_true  bool
	has_dxf       bool
	dxf_id        int
	style         Style // convenience: converted to a dxf when saving
	has_style     bool
	color_scale   ColorScale
	data_bar      DataBar
	icon_set      IconSet
}

pub struct ConditionalFormat {
pub mut:
	sqref string
	rules []CfRule
}

// ---------------------------------------------------------------- tables, filters

pub struct TableColumn {
pub mut:
	name               string
	totals_function    string // sum, average, count, ...
	totals_label       string
	calculated_formula string
}

pub struct Table {
pub mut:
	name                string
	display_name        string
	ref                 string
	style_name          string = 'TableStyleMedium9'
	show_first_column   bool
	show_last_column    bool
	show_row_stripes    bool = true
	show_column_stripes bool
	show_header_row     bool = true
	totals_row          bool
	columns             []TableColumn
	has_autofilter      bool = true
	id                  int
}

pub struct FilterColumn {
pub mut:
	col_id        int
	values        []string // exact match filter
	include_blank bool
	custom_op1    string // equal, greaterThan, ...
	custom_val1   string
	custom_op2    string
	custom_val2   string
	custom_and    bool
	top10         bool
	top10_value   f64
	top10_bottom  bool
	top10_percent bool
}

pub struct AutoFilter {
pub mut:
	ref     string
	columns []FilterColumn
}

// ---------------------------------------------------------------- sparklines

pub struct Sparkline {
pub mut:
	location string // cell the sparkline is drawn in
	range    string // data source range
}

pub struct SparklineGroup {
pub mut:
	typ                    string // line, column, stacked
	sparklines             []Sparkline
	line_weight            f64
	markers                bool
	high                   bool
	low                    bool
	first                  bool
	last                   bool
	negative               bool
	display_x_axis         bool
	series_color           Color
	negative_color         Color
	marker_color           Color
	high_color             Color
	low_color              Color
	first_color            Color
	last_color             Color
	display_empty_cells_as string
	right_to_left          bool
	min_axis               string
	max_axis               string
	date_axis              bool
}

// ---------------------------------------------------------------- defined names

pub struct DefinedName {
pub mut:
	name        string
	value       string // refers-to formula, e.g. "Sheet1!$A$1:$B$2"
	local_sheet int = -1 // sheet index for sheet scoped names
	hidden      bool
	comment     string
}

// ---------------------------------------------------------------- misc

pub struct WorkbookView {
pub mut:
	active_tab             int
	first_sheet            int
	show_horizontal_scroll bool = true
	show_vertical_scroll   bool = true
	show_sheet_tabs        bool = true
	tab_ratio              int  = 600
	x_window               int
	y_window               int
	window_width           int = 28800
	window_height          int = 12300
	minimized              bool
	visibility             string
}

pub struct CalcProps {
pub mut:
	calc_id                int  = 191029
	full_calc_on_load      bool = true
	calc_mode              string // auto, manual, autoNoTable
	iterate                bool
	iterate_count          int
	iterate_delta          f64
	precision_as_displayed bool
	ref_mode               string
}

pub struct DocProps {
pub mut:
	// core properties
	title            string
	subject          string
	creator          string = 'openVxl'
	keywords         string
	description      string
	last_modified_by string
	category         string
	content_status   string
	language         string
	identifier       string
	version          string
	revision         string
	created          string // W3CDTF
	modified         string
	// extended (app) properties
	application        string = 'Microsoft Excel'
	app_version        string = '16.0300'
	company            string
	manager            string
	doc_security       int
	scale_crop         bool
	links_up_to_date   bool
	shared_doc         bool
	hyperlinks_changed bool
}

pub struct CustomProp {
pub mut:
	name  string
	value CellValue
}

// IgnoredError suppresses Excel's green error-indicator triangles on a range.
pub struct IgnoredError {
pub mut:
	sqref                  string
	eval_error             bool
	two_digit_text_year    bool
	number_stored_as_text  bool
	formula                bool
	formula_range          bool
	unlocked_formula       bool
	empty_cell_ref         bool
	list_data_validation   bool
	calculated_column      bool
}

// ProtectedRange defines an "Allow Users to Edit Ranges" region on a protected sheet.
pub struct ProtectedRange {
pub mut:
	name     string
	sqref    string
	password string // optional plaintext (hashed on save) or 4-hex legacy hash
}

// helper used across files
fn range_key(r coord.Range) string {
	return r.str()
}
