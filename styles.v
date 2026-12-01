module openvxl

import openvxl.xml
import openvxl.numfmt
import openvxl.xdate

// ---------------------------------------------------------------- colors

// Color is an ARGB, theme or indexed colour with an optional tint.
pub struct Color {
pub mut:
	rgb     string // "FFRRGGBB" (upper case); empty when unset
	theme   int = -1
	indexed int = -1
	auto    bool
	tint    f64
}

pub fn (c Color) is_set() bool {
	return c.rgb != '' || c.theme >= 0 || c.indexed >= 0 || c.auto
}

// rgb builds a colour from "RRGGBB", "#RRGGBB" or "AARRGGBB".
pub fn rgb(hex string) Color {
	mut h := hex.trim_left('#').to_upper()
	if h.len == 6 {
		h = 'FF' + h
	}
	return Color{
		rgb: h
	}
}

// theme_color references a theme colour slot (0..11) with a tint (-1..1).
pub fn theme_color(index int, tint f64) Color {
	return Color{
		theme: index
		tint:  tint
	}
}

// indexed_color references the legacy 64 colour palette.
pub fn indexed_color(index int) Color {
	return Color{
		indexed: index
	}
}

fn color_attrs(c Color) []string {
	mut a := []string{}
	if c.auto {
		a << ['auto', '1']
	}
	if c.rgb != '' {
		a << ['rgb', c.rgb]
	}
	if c.indexed >= 0 {
		a << ['indexed', '${c.indexed}']
	}
	if c.theme >= 0 {
		a << ['theme', '${c.theme}']
	}
	if c.tint != 0 {
		a << ['tint', num_to_str(c.tint)]
	}
	return a
}

fn write_color(mut w xml.Writer, tag string, c Color) {
	if !c.is_set() {
		return
	}
	w.empty(tag, ...color_attrs(c))
}

fn parse_color(n xml.Node) Color {
	mut c := Color{}
	if n.has_attr('rgb') {
		c.rgb = n.attr('rgb').to_upper()
	}
	if n.has_attr('theme') {
		c.theme = n.attr('theme').int()
	}
	if n.has_attr('indexed') {
		c.indexed = n.attr('indexed').int()
	}
	if n.has_attr('auto') {
		c.auto = attr_bool(n.attr('auto'))
	}
	if n.has_attr('tint') {
		c.tint = n.attr('tint').f64()
	}
	return c
}

fn attr_bool(s string) bool {
	return s == '1' || s == 'true' || s == 'TRUE'
}

// bool_child interprets <b/> / <b val="0"/> style elements.
fn bool_child(n xml.Node, name string) bool {
	c := n.child(name) or { return false }
	if !c.has_attr('val') {
		return true
	}
	return attr_bool(c.attr('val'))
}

// ---------------------------------------------------------------- font

pub struct Font {
pub mut:
	name       string
	size       f64
	bold       bool
	italic     bool
	underline  string // "", "single", "double", "singleAccounting", "doubleAccounting"
	strike     bool
	color      Color
	vert_align string // "", "superscript", "subscript"
	family     int
	charset    int
	scheme     string // "", "major", "minor"
	outline    bool
	shadow     bool
	condense   bool
	extend     bool
}

fn write_font(mut w xml.Writer, f Font) {
	w.start('font')
	if f.bold {
		w.empty('b')
	}
	if f.italic {
		w.empty('i')
	}
	if f.strike {
		w.empty('strike')
	}
	if f.condense {
		w.empty('condense')
	}
	if f.extend {
		w.empty('extend')
	}
	if f.outline {
		w.empty('outline')
	}
	if f.shadow {
		w.empty('shadow')
	}
	if f.underline != '' {
		if f.underline == 'single' {
			w.empty('u')
		} else {
			w.empty('u', 'val', f.underline)
		}
	}
	if f.vert_align != '' {
		w.empty('vertAlign', 'val', f.vert_align)
	}
	if f.size > 0 {
		w.empty('sz', 'val', num_to_str(f.size))
	}
	write_color(mut w, 'color', f.color)
	if f.name != '' {
		w.empty('name', 'val', f.name)
	}
	if f.family > 0 {
		w.empty('family', 'val', '${f.family}')
	}
	if f.charset > 0 {
		w.empty('charset', 'val', '${f.charset}')
	}
	if f.scheme != '' {
		w.empty('scheme', 'val', f.scheme)
	}
	w.end()
}

fn parse_font(n xml.Node) Font {
	mut f := Font{}
	f.bold = bool_child(n, 'b')
	f.italic = bool_child(n, 'i')
	f.strike = bool_child(n, 'strike')
	f.condense = bool_child(n, 'condense')
	f.extend = bool_child(n, 'extend')
	f.outline = bool_child(n, 'outline')
	f.shadow = bool_child(n, 'shadow')
	if u := n.child('u') {
		f.underline = if u.has_attr('val') { u.attr('val') } else { 'single' }
		if f.underline == 'none' {
			f.underline = ''
		}
	}
	if c := n.child('vertAlign') {
		f.vert_align = c.attr('val')
	}
	if c := n.child('sz') {
		f.size = c.attr('val').f64()
	}
	if c := n.child('color') {
		f.color = parse_color(c)
	}
	if c := n.child('name') {
		f.name = c.attr('val')
	}
	if c := n.child('family') {
		f.family = c.attr('val').int()
	}
	if c := n.child('charset') {
		f.charset = c.attr('val').int()
	}
	if c := n.child('scheme') {
		f.scheme = c.attr('val')
	}
	return f
}

// ---------------------------------------------------------------- fill

pub struct GradientStop {
pub mut:
	position f64
	color    Color
}

pub struct Fill {
pub mut:
	pattern_type string // "", "none", "solid", "gray125", "darkGray", ...
	fg           Color
	bg           Color
	// gradient
	gradient_type string // "", "linear", "path"
	degree        f64
	left          f64
	right         f64
	top           f64
	bottom        f64
	stops         []GradientStop
}

// solid_fill is shorthand for a solid colour fill ("FF0000", "#FF0000", ...).
pub fn solid_fill(hex string) Fill {
	return Fill{
		pattern_type: 'solid'
		fg:           rgb(hex)
	}
}

pub fn (f Fill) is_gradient() bool {
	return f.gradient_type != '' || f.stops.len > 0
}

fn write_fill(mut w xml.Writer, f Fill) {
	w.start('fill')
	if f.is_gradient() {
		mut a := []string{}
		if f.gradient_type != '' && f.gradient_type != 'linear' {
			a << ['type', f.gradient_type]
		}
		if f.degree != 0 {
			a << ['degree', num_to_str(f.degree)]
		}
		if f.left != 0 {
			a << ['left', num_to_str(f.left)]
		}
		if f.right != 0 {
			a << ['right', num_to_str(f.right)]
		}
		if f.top != 0 {
			a << ['top', num_to_str(f.top)]
		}
		if f.bottom != 0 {
			a << ['bottom', num_to_str(f.bottom)]
		}
		w.start('gradientFill', ...a)
		for s in f.stops {
			w.start('stop', 'position', num_to_str(s.position))
			write_color(mut w, 'color', s.color)
			w.end()
		}
		w.end()
	} else {
		pt := if f.pattern_type == '' { 'none' } else { f.pattern_type }
		if f.fg.is_set() || f.bg.is_set() {
			w.start('patternFill', 'patternType', pt)
			write_color(mut w, 'fgColor', f.fg)
			write_color(mut w, 'bgColor', f.bg)
			w.end()
		} else {
			w.empty('patternFill', 'patternType', pt)
		}
	}
	w.end()
}

fn parse_fill(n xml.Node) Fill {
	mut f := Fill{}
	if p := n.child('patternFill') {
		f.pattern_type = p.attr('patternType')
		if c := p.child('fgColor') {
			f.fg = parse_color(c)
		}
		if c := p.child('bgColor') {
			f.bg = parse_color(c)
		}
	} else if g := n.child('gradientFill') {
		f.gradient_type = if g.attr('type') == '' { 'linear' } else { g.attr('type') }
		f.degree = g.attr('degree').f64()
		f.left = g.attr('left').f64()
		f.right = g.attr('right').f64()
		f.top = g.attr('top').f64()
		f.bottom = g.attr('bottom').f64()
		for s in g.all('stop') {
			mut st := GradientStop{
				position: s.attr('position').f64()
			}
			if c := s.child('color') {
				st.color = parse_color(c)
			}
			f.stops << st
		}
	}
	return f
}

// ---------------------------------------------------------------- border

pub struct Side {
pub mut:
	style string // "", "thin", "medium", "thick", "dashed", "dotted", "double", "hair", ...
	color Color
}

// side is shorthand for Side{style: s, color: rgb(hex)}.
pub fn side(style string, hex string) Side {
	return Side{
		style: style
		color: if hex == '' { Color{} } else { rgb(hex) }
	}
}

pub struct Border {
pub mut:
	left          Side
	right         Side
	top           Side
	bottom        Side
	diagonal      Side
	vertical      Side
	horizontal    Side
	diagonal_up   bool
	diagonal_down bool
	outline       bool = true
}

// box_border is a border with the same side on all four edges.
pub fn box_border(style string, hex string) Border {
	s := side(style, hex)
	return Border{
		left:   s
		right:  s
		top:    s
		bottom: s
	}
}

fn write_side(mut w xml.Writer, tag string, s Side) {
	if s.style == '' {
		w.empty(tag)
		return
	}
	w.start(tag, 'style', s.style)
	if s.color.is_set() {
		write_color(mut w, 'color', s.color)
	} else {
		w.empty('color', 'auto', '1')
	}
	w.end()
}

fn write_border(mut w xml.Writer, b Border, dxf bool) {
	mut a := []string{}
	if b.diagonal_up {
		a << ['diagonalUp', '1']
	}
	if b.diagonal_down {
		a << ['diagonalDown', '1']
	}
	if !b.outline {
		a << ['outline', '0']
	}
	w.start('border', ...a)
	if !dxf || b.left.style != '' {
		write_side(mut w, 'left', b.left)
	}
	if !dxf || b.right.style != '' {
		write_side(mut w, 'right', b.right)
	}
	if !dxf || b.top.style != '' {
		write_side(mut w, 'top', b.top)
	}
	if !dxf || b.bottom.style != '' {
		write_side(mut w, 'bottom', b.bottom)
	}
	if !dxf || b.diagonal.style != '' {
		write_side(mut w, 'diagonal', b.diagonal)
	}
	if b.vertical.style != '' {
		write_side(mut w, 'vertical', b.vertical)
	}
	if b.horizontal.style != '' {
		write_side(mut w, 'horizontal', b.horizontal)
	}
	w.end()
}

fn parse_side(n xml.Node, name string, alt string) Side {
	c := n.child(name) or { n.child(alt) or { return Side{} } }
	mut s := Side{
		style: c.attr('style')
	}
	if col := c.child('color') {
		s.color = parse_color(col)
	}
	return s
}

fn parse_border(n xml.Node) Border {
	mut b := Border{}
	b.diagonal_up = attr_bool(n.attr('diagonalUp'))
	b.diagonal_down = attr_bool(n.attr('diagonalDown'))
	b.outline = if n.has_attr('outline') { attr_bool(n.attr('outline')) } else { true }
	b.left = parse_side(n, 'left', 'start')
	b.right = parse_side(n, 'right', 'end')
	b.top = parse_side(n, 'top', 'top')
	b.bottom = parse_side(n, 'bottom', 'bottom')
	b.diagonal = parse_side(n, 'diagonal', 'diagonal')
	b.vertical = parse_side(n, 'vertical', 'vertical')
	b.horizontal = parse_side(n, 'horizontal', 'horizontal')
	return b
}

// ---------------------------------------------------------------- alignment & protection

pub struct Alignment {
pub mut:
	horizontal        string // general, left, center, right, fill, justify, centerContinuous, distributed
	vertical          string // top, center, bottom, justify, distributed
	wrap_text         bool
	shrink_to_fit     bool
	indent            int
	relative_indent   int
	text_rotation     int
	reading_order     int
	justify_last_line bool
}

fn (a Alignment) is_default() bool {
	return a.horizontal == '' && a.vertical == '' && !a.wrap_text && !a.shrink_to_fit
		&& a.indent == 0 && a.relative_indent == 0 && a.text_rotation == 0 && a.reading_order == 0
		&& !a.justify_last_line
}

fn write_alignment(mut w xml.Writer, a Alignment) {
	if a.is_default() {
		return
	}
	mut at := []string{}
	if a.horizontal != '' {
		at << ['horizontal', a.horizontal]
	}
	if a.vertical != '' {
		at << ['vertical', a.vertical]
	}
	if a.text_rotation != 0 {
		at << ['textRotation', '${a.text_rotation}']
	}
	if a.wrap_text {
		at << ['wrapText', '1']
	}
	if a.indent != 0 {
		at << ['indent', '${a.indent}']
	}
	if a.relative_indent != 0 {
		at << ['relativeIndent', '${a.relative_indent}']
	}
	if a.justify_last_line {
		at << ['justifyLastLine', '1']
	}
	if a.shrink_to_fit {
		at << ['shrinkToFit', '1']
	}
	if a.reading_order != 0 {
		at << ['readingOrder', '${a.reading_order}']
	}
	w.empty('alignment', ...at)
}

fn parse_alignment(n xml.Node) Alignment {
	return Alignment{
		horizontal:        n.attr('horizontal')
		vertical:          n.attr('vertical')
		wrap_text:         attr_bool(n.attr('wrapText'))
		shrink_to_fit:     attr_bool(n.attr('shrinkToFit'))
		indent:            n.attr('indent').int()
		relative_indent:   n.attr('relativeIndent').int()
		text_rotation:     n.attr('textRotation').int()
		reading_order:     n.attr('readingOrder').int()
		justify_last_line: attr_bool(n.attr('justifyLastLine'))
	}
}

pub struct Protection {
pub mut:
	locked bool = true
	hidden bool
}

fn (p Protection) is_default() bool {
	return p.locked && !p.hidden
}

fn write_protection(mut w xml.Writer, p Protection) {
	if p.is_default() {
		return
	}
	w.empty('protection', 'locked', if p.locked { '1' } else { '0' }, 'hidden', if p.hidden {
		'1'
	} else {
		'0'
	})
}

fn parse_protection(n xml.Node) Protection {
	return Protection{
		locked: if n.has_attr('locked') { attr_bool(n.attr('locked')) } else { true }
		hidden: attr_bool(n.attr('hidden'))
	}
}

// ---------------------------------------------------------------- Style (high level)

// Style is the high level description of a cell format.  Zero-valued parts
// are "default"; register one with Workbook.new_style / StyleSheet.register.
pub struct Style {
pub mut:
	font         Font
	fill         Fill
	border       Border
	alignment    Alignment
	protection   Protection
	num_fmt      string // number format code ("" or "General" for the default)
	named_style  string // name of a cell style ("" = Normal)
	quote_prefix bool
}

// ---------------------------------------------------------------- Xf (raw)

struct Xf {
mut:
	num_fmt_id       int
	font_id          int
	fill_id          int
	border_id        int
	xf_id            int
	alignment        Alignment
	protection       Protection
	has_alignment    bool
	has_protection   bool
	apply_number_fmt bool
	apply_font       bool
	apply_fill       bool
	apply_border     bool
	apply_alignment  bool
	apply_protection bool
	quote_prefix     bool
	pivot_button     bool
}

// NamedStyle is an entry of <cellStyles>.
pub struct NamedStyle {
pub mut:
	name       string
	xf_id      int // index into cell_style_xfs
	builtin_id int = -1
	custom     bool
	hidden     bool
	i_level    int = -1
}

// Dxf is a differential format used by conditional formats and table styles.
pub struct Dxf {
pub mut:
	font        Font
	has_font    bool
	fill        Fill
	has_fill    bool
	border      Border
	has_border  bool
	num_fmt     string
	num_fmt_id  int
	has_num_fmt bool
	alignment   Alignment
	has_align   bool
	protection  Protection
	has_prot    bool
}

// to_dxf converts the non-default parts of a Style into a differential format.
pub fn (s Style) to_dxf() Dxf {
	mut d := Dxf{}
	f := s.font
	if f.name != '' || f.size != 0 || f.bold || f.italic || f.underline != '' || f.strike
		|| f.color.is_set() || f.vert_align != '' {
		d.font = f
		d.has_font = true
	}
	if s.fill.pattern_type != '' || s.fill.fg.is_set() || s.fill.bg.is_set() || s.fill.is_gradient() {
		d.fill = s.fill
		d.has_fill = true
	}
	b := s.border
	if b.left.style != '' || b.right.style != '' || b.top.style != '' || b.bottom.style != ''
		|| b.diagonal.style != '' {
		d.border = b
		d.has_border = true
	}
	if s.num_fmt != '' && s.num_fmt != 'General' {
		d.num_fmt = s.num_fmt
		d.has_num_fmt = true
	}
	if !s.alignment.is_default() {
		d.alignment = s.alignment
		d.has_align = true
	}
	if !s.protection.is_default() {
		d.protection = s.protection
		d.has_prot = true
	}
	return d
}

// ---------------------------------------------------------------- StyleSheet

@[heap]
pub struct StyleSheet {
pub mut:
	fonts          []Font
	fills          []Fill
	borders        []Border
	num_fmts       map[int]string // custom formats by id
	cell_style_xfs []Xf
	cell_xfs       []Xf
	named_styles   []NamedStyle
	dxfs           []Dxf
	table_styles   string // raw <tableStyles .../> element
	indexed_colors []string
	mru_colors     []Color
	raw_ext        string // raw <extLst> content preserved verbatim
mut:
	font_idx           map[string]int
	fill_idx           map[string]int
	border_idx         map[string]int
	xf_idx             map[string]int
	fmt_idx            map[string]int // code -> custom id
	dxf_idx            map[string]int
	next_fmt           int = 164
	default_font_cache Font
}

fn font_key(f Font) string {
	mut w := xml.new_writer()
	write_font(mut w, f)
	return w.str()
}

fn fill_key(f Fill) string {
	mut w := xml.new_writer()
	write_fill(mut w, f)
	return w.str()
}

fn border_key(b Border) string {
	mut w := xml.new_writer()
	write_border(mut w, b, false)
	return w.str()
}

fn xf_key(x Xf) string {
	mut w := xml.new_writer()
	write_alignment(mut w, x.alignment)
	write_protection(mut w, x.protection)
	return '${x.num_fmt_id}|${x.font_id}|${x.fill_id}|${x.border_id}|${x.xf_id}|${x.quote_prefix}|${w.str()}'
}

// new_stylesheet creates the minimal default stylesheet Excel expects.
pub fn new_stylesheet() &StyleSheet {
	mut ss := &StyleSheet{}
	ss.fonts << Font{
		name:   'Calibri'
		size:   11
		color:  theme_color(1, 0)
		family: 2
		scheme: 'minor'
	}
	ss.fills << Fill{
		pattern_type: 'none'
	}
	ss.fills << Fill{
		pattern_type: 'gray125'
	}
	ss.borders << Border{}
	ss.cell_style_xfs << Xf{}
	ss.cell_xfs << Xf{}
	ss.named_styles << NamedStyle{
		name:       'Normal'
		builtin_id: 0
	}
	ss.table_styles = '<tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>'
	ss.reindex()
	return ss
}

// reindex rebuilds the de-duplication maps from the current tables.
pub fn (mut ss StyleSheet) reindex() {
	ss.font_idx = map[string]int{}
	ss.fill_idx = map[string]int{}
	ss.border_idx = map[string]int{}
	ss.xf_idx = map[string]int{}
	ss.fmt_idx = map[string]int{}
	ss.dxf_idx = map[string]int{}
	for i, f in ss.fonts {
		k := font_key(f)
		if k !in ss.font_idx {
			ss.font_idx[k] = i
		}
	}
	for i, f in ss.fills {
		k := fill_key(f)
		if k !in ss.fill_idx {
			ss.fill_idx[k] = i
		}
	}
	for i, b in ss.borders {
		k := border_key(b)
		if k !in ss.border_idx {
			ss.border_idx[k] = i
		}
	}
	for i, x in ss.cell_xfs {
		k := xf_key(x)
		if k !in ss.xf_idx {
			ss.xf_idx[k] = i
		}
	}
	for id, code in ss.num_fmts {
		if code !in ss.fmt_idx {
			ss.fmt_idx[code] = id
		}
		if id >= ss.next_fmt {
			ss.next_fmt = id + 1
		}
	}
	if ss.fonts.len > 0 {
		ss.default_font_cache = ss.fonts[0]
	}
}

fn (ss &StyleSheet) default_font() Font {
	if ss.fonts.len > 0 {
		return ss.fonts[0]
	}
	return Font{
		name: 'Calibri'
		size: 11
	}
}

// font_id registers a font and returns its index.
pub fn (mut ss StyleSheet) font_id(f Font) int {
	mut ff := f
	d := ss.default_font()
	if ff.name == '' {
		ff.name = d.name
		if ff.family == 0 {
			ff.family = d.family
		}
		if ff.scheme == '' && f.name == '' {
			ff.scheme = d.scheme
		}
	}
	if ff.size == 0 {
		ff.size = d.size
	}
	if !ff.color.is_set() {
		ff.color = d.color
	}
	k := font_key(ff)
	if id := ss.font_idx[k] {
		return id
	}
	ss.fonts << ff
	ss.font_idx[k] = ss.fonts.len - 1
	return ss.fonts.len - 1
}

pub fn (mut ss StyleSheet) fill_id(f Fill) int {
	mut ff := f
	if ff.pattern_type == '' && !ff.is_gradient() {
		if ff.fg.is_set() || ff.bg.is_set() {
			ff.pattern_type = 'solid'
		} else {
			return 0
		}
	}
	k := fill_key(ff)
	if id := ss.fill_idx[k] {
		return id
	}
	ss.fills << ff
	ss.fill_idx[k] = ss.fills.len - 1
	return ss.fills.len - 1
}

pub fn (mut ss StyleSheet) border_id(b Border) int {
	k := border_key(b)
	if id := ss.border_idx[k] {
		return id
	}
	ss.borders << b
	ss.border_idx[k] = ss.borders.len - 1
	return ss.borders.len - 1
}

// num_fmt_id returns the id for a format code, registering a custom format
// when it is not one of the builtin ones.
pub fn (mut ss StyleSheet) num_fmt_id(code string) int {
	if code == '' || code == 'General' {
		return 0
	}
	if id := numfmt.builtin_id(code) {
		return id
	}
	if id := ss.fmt_idx[code] {
		return id
	}
	id := ss.next_fmt
	ss.next_fmt++
	ss.num_fmts[id] = code
	ss.fmt_idx[code] = id
	return id
}

// num_fmt_code returns the format code for an id (builtin or custom).
pub fn (ss &StyleSheet) num_fmt_code(id int) string {
	if c := ss.num_fmts[id] {
		return c
	}
	return numfmt.builtin_code(id) or { 'General' }
}

// register stores a Style and returns the cell xf index to put in Cell.style.
pub fn (mut ss StyleSheet) register(st Style) int {
	mut xf := Xf{}
	xf.font_id = ss.font_id(st.font)
	xf.fill_id = ss.fill_id(st.fill)
	xf.border_id = ss.border_id(st.border)
	xf.num_fmt_id = ss.num_fmt_id(st.num_fmt)
	xf.alignment = st.alignment
	xf.protection = st.protection
	if st.named_style != '' {
		for ns in ss.named_styles {
			if ns.name != st.named_style || ns.xf_id >= ss.cell_style_xfs.len {
				continue
			}
			xf.xf_id = ns.xf_id
			// parts the caller left at their defaults inherit the named style's look
			base := ss.cell_style_xfs[ns.xf_id]
			if font_key(st.font) == font_key(Font{}) {
				xf.font_id = base.font_id
			}
			if fill_key(st.fill) == fill_key(Fill{}) {
				xf.fill_id = base.fill_id
			}
			if border_key(st.border) == border_key(Border{}) {
				xf.border_id = base.border_id
			}
			if st.num_fmt == '' || st.num_fmt == 'General' {
				xf.num_fmt_id = base.num_fmt_id
			}
			if st.alignment.is_default() {
				xf.alignment = base.alignment
			}
			break
		}
	}
	xf.quote_prefix = st.quote_prefix
	xf.has_alignment = !st.alignment.is_default()
	xf.has_protection = !st.protection.is_default()
	xf.apply_number_fmt = xf.num_fmt_id != 0
	xf.apply_font = xf.font_id != 0
	xf.apply_fill = xf.fill_id != 0
	xf.apply_border = xf.border_id != 0
	xf.apply_alignment = xf.has_alignment
	xf.apply_protection = xf.has_protection
	k := xf_key(xf)
	if id := ss.xf_idx[k] {
		return id
	}
	ss.cell_xfs << xf
	ss.xf_idx[k] = ss.cell_xfs.len - 1
	return ss.cell_xfs.len - 1
}

// style_of decodes a cell xf index into a Style.
pub fn (ss &StyleSheet) style_of(xf_index int) Style {
	if xf_index < 0 || xf_index >= ss.cell_xfs.len {
		return Style{}
	}
	x := ss.cell_xfs[xf_index]
	mut s := Style{}
	if x.font_id >= 0 && x.font_id < ss.fonts.len {
		s.font = ss.fonts[x.font_id]
	}
	if x.fill_id >= 0 && x.fill_id < ss.fills.len {
		s.fill = ss.fills[x.fill_id]
	}
	if x.border_id >= 0 && x.border_id < ss.borders.len {
		s.border = ss.borders[x.border_id]
	}
	s.alignment = x.alignment
	s.protection = x.protection
	s.num_fmt = ss.num_fmt_code(x.num_fmt_id)
	s.quote_prefix = x.quote_prefix
	for ns in ss.named_styles {
		if ns.xf_id == x.xf_id && x.xf_id != 0 {
			s.named_style = ns.name
			break
		}
	}
	return s
}

// is_date_xf reports whether a cell xf displays dates/times.
pub fn (ss &StyleSheet) is_date_xf(xf_index int) bool {
	return xdate.is_date_format(ss.number_format(xf_index))
}

// number_format returns the number format code for a cell xf index.
pub fn (ss &StyleSheet) number_format(xf_index int) string {
	if xf_index < 0 || xf_index >= ss.cell_xfs.len {
		return 'General'
	}
	return ss.num_fmt_code(ss.cell_xfs[xf_index].num_fmt_id)
}

// dxf_id registers a differential format and returns its index.
pub fn (mut ss StyleSheet) dxf_id(dxf Dxf) int {
	mut d := dxf
	if d.has_num_fmt {
		d.num_fmt_id = ss.num_fmt_id(d.num_fmt)
	}
	mut w := xml.new_writer()
	write_dxf(mut w, d)
	k := w.str()
	if id := ss.dxf_idx[k] {
		return id
	}
	ss.dxfs << d
	ss.dxf_idx[k] = ss.dxfs.len - 1
	return ss.dxfs.len - 1
}

// ---------------------------------------------------------------- xml out

fn write_dxf(mut w xml.Writer, d Dxf) {
	w.start('dxf')
	if d.has_font {
		write_font(mut w, d.font)
	}
	if d.has_num_fmt {
		w.empty('numFmt', 'numFmtId', '${d.num_fmt_id}', 'formatCode', d.num_fmt)
	}
	if d.has_fill {
		if d.fill.is_gradient() {
			write_fill(mut w, d.fill)
		} else {
			// in a dxf a solid fill's colour lives in bgColor
			pt := if d.fill.pattern_type == '' { 'solid' } else { d.fill.pattern_type }
			w.start('fill')
			w.start('patternFill', 'patternType', pt)
			if pt == 'solid' {
				c := if d.fill.fg.is_set() { d.fill.fg } else { d.fill.bg }
				write_color(mut w, 'fgColor', c)
				write_color(mut w, 'bgColor', c)
			} else {
				write_color(mut w, 'fgColor', d.fill.fg)
				write_color(mut w, 'bgColor', d.fill.bg)
			}
			w.end()
			w.end()
		}
	}
	if d.has_align {
		write_alignment(mut w, d.alignment)
	}
	if d.has_border {
		write_border(mut w, d.border, true)
	}
	if d.has_prot {
		write_protection(mut w, d.protection)
	}
	w.end()
}

fn parse_dxf(n xml.Node) Dxf {
	mut d := Dxf{}
	if f := n.child('font') {
		d.font = parse_font(f)
		d.has_font = true
	}
	if nf := n.child('numFmt') {
		d.num_fmt = nf.attr('formatCode')
		d.num_fmt_id = nf.attr('numFmtId').int()
		d.has_num_fmt = true
	}
	if fl := n.child('fill') {
		d.fill = parse_fill(fl)
		// normalise: a solid dxf fill keeps its colour in fg for the model
		if d.fill.pattern_type == 'solid' && !d.fill.fg.is_set() {
			d.fill.fg = d.fill.bg
		} else if d.fill.pattern_type == '' && d.fill.bg.is_set() && !d.fill.fg.is_set() {
			d.fill.pattern_type = 'solid'
			d.fill.fg = d.fill.bg
		}
		d.has_fill = true
	}
	if a := n.child('alignment') {
		d.alignment = parse_alignment(a)
		d.has_align = true
	}
	if b := n.child('border') {
		d.border = parse_border(b)
		d.has_border = true
	}
	if p := n.child('protection') {
		d.protection = parse_protection(p)
		d.has_prot = true
	}
	return d
}

fn write_xf(mut w xml.Writer, x Xf, is_cell_xf bool) {
	mut a := ['numFmtId', '${x.num_fmt_id}', 'fontId', '${x.font_id}', 'fillId', '${x.fill_id}',
		'borderId', '${x.border_id}']
	if is_cell_xf {
		a << ['xfId', '${x.xf_id}']
	}
	if x.quote_prefix {
		a << ['quotePrefix', '1']
	}
	if x.pivot_button {
		a << ['pivotButton', '1']
	}
	if x.apply_number_fmt {
		a << ['applyNumberFormat', '1']
	}
	if x.apply_font {
		a << ['applyFont', '1']
	}
	if x.apply_fill {
		a << ['applyFill', '1']
	}
	if x.apply_border {
		a << ['applyBorder', '1']
	}
	if x.apply_alignment {
		a << ['applyAlignment', '1']
	}
	if x.apply_protection {
		a << ['applyProtection', '1']
	}
	if x.has_alignment || x.has_protection {
		w.start('xf', ...a)
		write_alignment(mut w, x.alignment)
		write_protection(mut w, x.protection)
		w.end()
	} else {
		w.empty('xf', ...a)
	}
}

fn parse_xf(n xml.Node) Xf {
	mut x := Xf{
		num_fmt_id:       n.attr('numFmtId').int()
		font_id:          n.attr('fontId').int()
		fill_id:          n.attr('fillId').int()
		border_id:        n.attr('borderId').int()
		xf_id:            n.attr('xfId').int()
		apply_number_fmt: attr_bool(n.attr('applyNumberFormat'))
		apply_font:       attr_bool(n.attr('applyFont'))
		apply_fill:       attr_bool(n.attr('applyFill'))
		apply_border:     attr_bool(n.attr('applyBorder'))
		apply_alignment:  attr_bool(n.attr('applyAlignment'))
		apply_protection: attr_bool(n.attr('applyProtection'))
		quote_prefix:     attr_bool(n.attr('quotePrefix'))
		pivot_button:     attr_bool(n.attr('pivotButton'))
	}
	if a := n.child('alignment') {
		x.alignment = parse_alignment(a)
		x.has_alignment = true
	}
	if p := n.child('protection') {
		x.protection = parse_protection(p)
		x.has_protection = true
	}
	return x
}

// to_xml serialises the stylesheet in schema order.
pub fn (ss &StyleSheet) to_xml() string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('styleSheet', 'xmlns', ns_main)
	if ss.num_fmts.len > 0 {
		w.start('numFmts', 'count', '${ss.num_fmts.len}')
		mut ids := ss.num_fmts.keys()
		ids.sort()
		for id in ids {
			w.empty('numFmt', 'numFmtId', '${id}', 'formatCode', ss.num_fmts[id])
		}
		w.end()
	}
	w.start('fonts', 'count', '${ss.fonts.len}')
	for f in ss.fonts {
		write_font(mut w, f)
	}
	w.end()
	w.start('fills', 'count', '${ss.fills.len}')
	for f in ss.fills {
		write_fill(mut w, f)
	}
	w.end()
	w.start('borders', 'count', '${ss.borders.len}')
	for b in ss.borders {
		write_border(mut w, b, false)
	}
	w.end()
	w.start('cellStyleXfs', 'count', '${ss.cell_style_xfs.len}')
	for x in ss.cell_style_xfs {
		write_xf(mut w, x, false)
	}
	w.end()
	w.start('cellXfs', 'count', '${ss.cell_xfs.len}')
	for x in ss.cell_xfs {
		write_xf(mut w, x, true)
	}
	w.end()
	w.start('cellStyles', 'count', '${ss.named_styles.len}')
	for ns in ss.named_styles {
		mut a := ['name', ns.name, 'xfId', '${ns.xf_id}']
		if ns.builtin_id >= 0 {
			a << ['builtinId', '${ns.builtin_id}']
		}
		if ns.i_level >= 0 {
			a << ['iLevel', '${ns.i_level}']
		}
		if ns.hidden {
			a << ['hidden', '1']
		}
		if ns.custom {
			a << ['customBuiltin', '1']
		}
		w.empty('cellStyle', ...a)
	}
	w.end()
	w.start('dxfs', 'count', '${ss.dxfs.len}')
	for d in ss.dxfs {
		write_dxf(mut w, d)
	}
	w.end()
	if ss.table_styles != '' {
		w.raw(ss.table_styles)
	}
	if ss.indexed_colors.len > 0 || ss.mru_colors.len > 0 {
		w.start('colors')
		if ss.indexed_colors.len > 0 {
			w.start('indexedColors')
			for c in ss.indexed_colors {
				w.empty('rgbColor', 'rgb', c)
			}
			w.end()
		}
		if ss.mru_colors.len > 0 {
			w.start('mruColors')
			for c in ss.mru_colors {
				write_color(mut w, 'color', c)
			}
			w.end()
		}
		w.end()
	}
	if ss.raw_ext != '' {
		w.raw(ss.raw_ext)
	}
	return w.str()
}

// parse_stylesheet reads styles.xml.
pub fn parse_stylesheet(data string) !&StyleSheet {
	root := xml.parse(data)!
	mut ss := &StyleSheet{}
	if nf := root.child('numFmts') {
		for n in nf.all('numFmt') {
			ss.num_fmts[n.attr('numFmtId').int()] = n.attr('formatCode')
		}
	}
	if fs := root.child('fonts') {
		for n in fs.all('font') {
			ss.fonts << parse_font(n)
		}
	}
	if fs := root.child('fills') {
		for n in fs.all('fill') {
			ss.fills << parse_fill(n)
		}
	}
	if bs := root.child('borders') {
		for n in bs.all('border') {
			ss.borders << parse_border(n)
		}
	}
	if xs := root.child('cellStyleXfs') {
		for n in xs.all('xf') {
			ss.cell_style_xfs << parse_xf(n)
		}
	}
	if xs := root.child('cellXfs') {
		for n in xs.all('xf') {
			ss.cell_xfs << parse_xf(n)
		}
	}
	if cs := root.child('cellStyles') {
		for n in cs.all('cellStyle') {
			ss.named_styles << NamedStyle{
				name:       n.attr('name')
				xf_id:      n.attr('xfId').int()
				builtin_id: if n.has_attr('builtinId') { n.attr('builtinId').int() } else { -1 }
				custom:     attr_bool(n.attr('customBuiltin'))
				hidden:     attr_bool(n.attr('hidden'))
				i_level:    if n.has_attr('iLevel') { n.attr('iLevel').int() } else { -1 }
			}
		}
	}
	if ds := root.child('dxfs') {
		for n in ds.all('dxf') {
			ss.dxfs << parse_dxf(n)
		}
	}
	// minimal guarantees so the rest of the library can index blindly
	if ss.fonts.len == 0 {
		ss.fonts << Font{
			name: 'Calibri'
			size: 11
		}
	}
	for ss.fills.len < 2 {
		ss.fills << if ss.fills.len == 0 {
			Fill{
				pattern_type: 'none'
			}
		} else {
			Fill{
				pattern_type: 'gray125'
			}
		}
	}
	if ss.borders.len == 0 {
		ss.borders << Border{}
	}
	if ss.cell_style_xfs.len == 0 {
		ss.cell_style_xfs << Xf{}
	}
	if ss.cell_xfs.len == 0 {
		ss.cell_xfs << Xf{}
	}
	if ss.named_styles.len == 0 {
		ss.named_styles << NamedStyle{
			name:       'Normal'
			builtin_id: 0
		}
	}
	if ts := root.child('tableStyles') {
		mut w := xml.new_writer()
		w.empty('tableStyles', ...flatten_attrs(ts.attrs))
		// table style definitions are kept verbatim only when present
		if ts.children.len > 0 {
			w = xml.new_writer()
			w.start('tableStyles', ...flatten_attrs(ts.attrs))
			for c in ts.children {
				write_node(mut w, c)
			}
			w.end()
		}
		ss.table_styles = w.str()
	} else {
		ss.table_styles = '<tableStyles count="0" defaultTableStyle="TableStyleMedium2" defaultPivotStyle="PivotStyleLight16"/>'
	}
	if cl := root.child('colors') {
		if ic := cl.child('indexedColors') {
			for c in ic.all('rgbColor') {
				ss.indexed_colors << c.attr('rgb')
			}
		}
		if mc := cl.child('mruColors') {
			for c in mc.all('color') {
				ss.mru_colors << parse_color(c)
			}
		}
	}
	if ex := root.child('extLst') {
		mut w := xml.new_writer()
		write_node(mut w, ex)
		ss.raw_ext = w.str()
	}
	ss.reindex()
	return ss
}

// flatten_attrs converts parsed attributes back to the writer's pair list.
fn flatten_attrs(attrs []xml.Attr) []string {
	mut out := []string{cap: attrs.len * 2}
	for a in attrs {
		out << if a.prefix != '' { '${a.prefix}:${a.name}' } else { a.name }
		out << a.value
	}
	return out
}

// write_node re-serialises a DOM node (used to preserve unknown markup).
fn write_node(mut w xml.Writer, n xml.Node) {
	name := if n.prefix != '' { '${n.prefix}:${n.name}' } else { n.name }
	if n.children.len == 0 && n.text == '' {
		w.empty(name, ...flatten_attrs(n.attrs))
		return
	}
	w.start(name, ...flatten_attrs(n.attrs))
	if n.text != '' {
		w.text(n.text)
	}
	for c in n.children {
		write_node(mut w, c)
	}
	w.end()
}

// write_node_ns re-serialises a DOM node and adds namespace declarations
// (flattened name/value pairs) to its top element when it lacks them.
fn write_node_ns(mut w xml.Writer, n xml.Node, ns []string) {
	mut top := n
	mut have := map[string]bool{}
	for a in top.attrs {
		have['${a.prefix}:${a.name}'] = true
	}
	mut i := 0
	for i + 1 < ns.len {
		key := ns[i]
		if key.starts_with('xmlns:') {
			nm := key[6..]
			if 'xmlns:${nm}' !in have {
				top.attrs << xml.Attr{
					name:   nm
					prefix: 'xmlns'
					value:  ns[i + 1]
				}
			}
		}
		i += 2
	}
	write_node(mut w, top)
}
