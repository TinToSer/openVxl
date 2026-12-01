module openvxl

// ChartType selects the kind of chart and its grouping.
pub enum ChartType {
	col
	col_stacked
	col_percent_stacked
	bar
	bar_stacked
	bar_percent_stacked
	line
	line_stacked
	line_percent_stacked
	area
	area_stacked
	area_percent_stacked
	pie
	pie_of_pie
	bar_of_pie
	doughnut
	radar
	radar_filled
	scatter
	scatter_smooth
	scatter_smooth_no_markers
	scatter_lines
	scatter_lines_no_markers
	bubble
	col_3d
	bar_3d
	line_3d
	area_3d
	pie_3d
	stock_hlc
	stock_ohlc
	surface
	surface_3d
}

pub struct ChartFont {
pub mut:
	name   string
	size   f64
	bold   bool
	italic bool
	color  string // "RRGGBB"
}

pub struct ChartLine {
pub mut:
	color string // "RRGGBB"
	width f64    // points
	dash  string // solid, dash, dot, dashDot, ...
	none  bool   // no line at all
}

pub struct ChartMarker {
pub mut:
	symbol     string // circle, dash, diamond, dot, none, plus, square, star, triangle, x, auto
	size       int
	fill_color string
	line_color string
}

pub struct DataLabels {
pub mut:
	enabled         bool
	show_value      bool = true
	show_percent    bool
	show_category   bool
	show_series     bool
	show_legend_key bool
	position        string // ctr, inEnd, inBase, outEnd, t, b, l, r, bestFit
	separator       string
	number_format   string
	font            ChartFont
}

pub struct ChartSeries {
pub mut:
	name               string // literal text or a cell reference ("Sheet1!$B$1")
	categories         string // category / X range ("Sheet1!$A$2:$A$6")
	values             string // value / Y range
	sizes              string // bubble sizes range
	fill_color         string
	line               ChartLine
	marker             ChartMarker
	labels             DataLabels
	smooth             bool
	invert_if_negative bool
	point_colors       []string // per data point colours (pie/doughnut)
	trendline          string   // "", linear, exp, log, poly, movingAvg, power
	secondary          bool     // plot on the secondary axis
}

pub struct ChartAxis {
pub mut:
	title           string
	has_min         bool
	min             f64
	has_max         bool
	max             f64
	major_unit      f64
	minor_unit      f64
	reverse         bool
	hidden          bool
	major_gridlines bool // gridlines on a category axis; value axes show them unless no_gridlines
	no_gridlines    bool // remove the default major gridlines of a value axis
	minor_gridlines bool
	number_format   string
	log_base        f64
	tick_label_pos  string // nextTo, high, low, none
	label_rotation  int
	font            ChartFont
	line            ChartLine
	crosses         string // autoZero, min, max
	title_font      ChartFont
}

pub struct Chart {
pub mut:
	cell              string // anchor cell (top left)
	typ               ChartType
	series            []ChartSeries
	title             string
	title_font        ChartFont
	title_overlay     bool
	show_legend       bool   = true
	legend_position   string = 'r' // r, l, t, b, tr
	legend_font       ChartFont
	x_axis            ChartAxis
	y_axis            ChartAxis
	x2_axis           ChartAxis // secondary category/X axis (for combo / secondary series)
	y2_axis           ChartAxis // secondary value/Y axis
	width             int = 480 // pixels
	height            int = 288
	offset_x          int
	offset_y          int
	style             int = 2
	gap_width         int = -1
	overlap           int
	hole_size         int    = 75 // doughnut
	vary_colors       bool   = true
	show_blanks_as    string = 'gap' // gap, span, zero
	rounded_corners   bool
	plot_area_fill    string
	chart_area_fill   string
	chart_area_border bool = true
	data_labels       DataLabels // applied to every series without its own
	combo             []Chart    // optional second chart type sharing the plot area (col + line combos)
	name              string
	alt_text          string
	first_slice_angle int
	bubble_scale      int = 100
	show_data_table   bool
	id                int // assigned on save
}

// ---------------------------------------------------------------- pictures

pub struct Picture {
pub mut:
	cell        string // top-left anchor cell
	data        []u8
	ext         string // png, jpeg, gif, bmp, tiff, svg, emf, wmf
	name        string
	alt_text    string
	title       string
	offset_x    int // pixels from the cell corner
	offset_y    int
	scale_x     f64 = 1.0
	scale_y     f64 = 1.0
	width       int // pixels; 0 = native size * scale
	height      int
	lock_aspect bool = true
	positioning string // "" / twoCell (move and size), oneCell (move only), absolute
	hyperlink   string
	print       bool = true
	locked      bool = true
	id          int // assigned on save
}
