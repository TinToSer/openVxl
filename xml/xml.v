// Package xml is a small, fast, dependency-free XML toolkit tailored to
// OOXML: a pull (SAX-like) tokenizer for streaming huge worksheets, a tiny DOM
// for the small parts, and a writer with correct escaping.  Namespace
// prefixes are split off but matching is done on local names, which is how
// every real-world spreadsheet producer can be read regardless of the prefix
// it chose.
module xml

import strings

pub enum Kind {
	start
	end
	text
	cdata
	comment
	pi
	eof
}

pub struct Attr {
pub:
	name   string // local name
	prefix string
	value  string
}

pub struct Token {
pub mut:
	kind         Kind
	name         string // local name (elements)
	prefix       string
	attrs        []Attr
	text         string // text / cdata / comment / pi content
	self_closing bool
}

// attr returns the value of the attribute with the given local name ('' if absent).
pub fn (t &Token) attr(name string) string {
	for a in t.attrs {
		if a.name == name {
			return a.value
		}
	}
	return ''
}

// has_attr reports whether the attribute is present.
pub fn (t &Token) has_attr(name string) bool {
	for a in t.attrs {
		if a.name == name {
			return true
		}
	}
	return false
}

// ---------------------------------------------------------------- parser

pub struct Parser {
	s string
pub mut:
	// keep_whitespace emits whitespace-only text tokens (default: skipped).
	keep_whitespace bool
mut:
	pos            int
	pending_end    bool
	pending_name   string
	pending_prefix string
	depth          int
}

pub fn new_parser(s string) Parser {
	mut p := Parser{
		s: s
	}
	// UTF-8 byte order mark
	if s.len >= 3 && s[0] == 0xef && s[1] == 0xbb && s[2] == 0xbf {
		p.pos = 3
	}
	return p
}

pub fn new_parser_bytes(b []u8) Parser {
	return new_parser(b.bytestr())
}

@[inline]
fn is_space(c u8) bool {
	return c == ` ` || c == `\t` || c == `\n` || c == `\r`
}

@[inline]
fn is_name_end(c u8) bool {
	return is_space(c) || c == `=` || c == `>` || c == `/` || c == `<`
}

fn (p &Parser) err(msg string) IError {
	// compute a line number for friendlier diagnostics
	mut line := 1
	for i in 0 .. p.pos {
		if i < p.s.len && p.s[i] == `\n` {
			line++
		}
	}
	return error('xml: ${msg} (line ${line})')
}

fn split_name(full string) (string, string) {
	i := full.index_u8(`:`)
	if i < 0 {
		return '', full
	}
	return full[..i], full[i + 1..]
}

// next returns the next token; kind .eof marks the end of input.
pub fn (mut p Parser) next() !Token {
	if p.pending_end {
		p.pending_end = false
		p.depth--
		return Token{
			kind:   .end
			name:   p.pending_name
			prefix: p.pending_prefix
		}
	}
	for {
		if p.pos >= p.s.len {
			if p.depth > 0 {
				return p.err('unexpected end of document (${p.depth} unclosed elements)')
			}
			return Token{
				kind: .eof
			}
		}
		if p.s[p.pos] != `<` {
			start := p.pos
			idx := p.s.index_after_('<', p.pos)
			end := if idx < 0 { p.s.len } else { idx }
			p.pos = end
			raw := p.s[start..end]
			if !p.keep_whitespace && is_blank(raw) {
				continue
			}
			if p.depth == 0 && is_blank(raw) {
				continue
			}
			return Token{
				kind: .text
				text: unescape(raw)
			}
		}
		// markup
		if p.pos + 1 >= p.s.len {
			return p.err('dangling "<"')
		}
		c := p.s[p.pos + 1]
		if c == `?` {
			end := p.s.index_after_('?>', p.pos + 2)
			if end < 0 {
				return p.err('unterminated processing instruction')
			}
			tok := Token{
				kind: .pi
				text: p.s[p.pos + 2..end]
			}
			p.pos = end + 2
			return tok
		}
		if c == `!` {
			if p.s.len > p.pos + 3 && p.s[p.pos + 2] == `-` && p.s[p.pos + 3] == `-` {
				end := p.s.index_after_('-->', p.pos + 4)
				if end < 0 {
					return p.err('unterminated comment')
				}
				tok := Token{
					kind: .comment
					text: p.s[p.pos + 4..end]
				}
				p.pos = end + 3
				return tok
			}
			if p.s.len > p.pos + 8 && p.s[p.pos + 2..p.pos + 9] == '[CDATA[' {
				end := p.s.index_after_(']]>', p.pos + 9)
				if end < 0 {
					return p.err('unterminated CDATA section')
				}
				tok := Token{
					kind: .cdata
					text: p.s[p.pos + 9..end]
				}
				p.pos = end + 3
				return tok
			}
			// DOCTYPE and friends: skip, honouring one level of [...] subset
			mut i := p.pos + 2
			mut br := 0
			for i < p.s.len {
				ch := p.s[i]
				if ch == `[` {
					br++
				} else if ch == `]` {
					br--
				} else if ch == `>` && br <= 0 {
					break
				}
				i++
			}
			p.pos = i + 1
			continue
		}
		if c == `/` {
			mut i := p.pos + 2
			for i < p.s.len && p.s[i] != `>` {
				i++
			}
			if i >= p.s.len {
				return p.err('unterminated end tag')
			}
			full := p.s[p.pos + 2..i].trim_space()
			p.pos = i + 1
			p.depth--
			if p.depth < 0 {
				return p.err('unexpected end tag </${full}>')
			}
			pre, nm := split_name(full)
			return Token{
				kind:   .end
				name:   nm
				prefix: pre
			}
		}
		return p.start_tag()
	}
	return Token{
		kind: .eof
	}
}

@[direct_array_access]
fn (mut p Parser) start_tag() !Token {
	mut i := p.pos + 1
	ns := i
	for i < p.s.len && !is_name_end(p.s[i]) {
		i++
	}
	if i >= p.s.len {
		return p.err('unterminated start tag')
	}
	pre, name := split_name(p.s[ns..i])
	mut tok := Token{
		kind:   .start
		name:   name
		prefix: pre
	}
	for {
		for i < p.s.len && is_space(p.s[i]) {
			i++
		}
		if i >= p.s.len {
			return p.err('unterminated start tag <${name}')
		}
		ch := p.s[i]
		if ch == `>` {
			i++
			break
		}
		if ch == `/` {
			if i + 1 < p.s.len && p.s[i + 1] == `>` {
				tok.self_closing = true
				i += 2
				break
			}
			return p.err('stray "/" in tag <${name}>')
		}
		// attribute
		attr_start := i
		for i < p.s.len && !is_name_end(p.s[i]) {
			i++
		}
		if attr_start == i {
			return p.err('malformed attribute in <${name}>')
		}
		apre, aname := split_name(p.s[attr_start..i])
		for i < p.s.len && is_space(p.s[i]) {
			i++
		}
		if i >= p.s.len || p.s[i] != `=` {
			return p.err('attribute "${aname}" has no value')
		}
		i++
		for i < p.s.len && is_space(p.s[i]) {
			i++
		}
		if i >= p.s.len || (p.s[i] != `"` && p.s[i] != `'`) {
			return p.err('attribute "${aname}" value is not quoted')
		}
		q := p.s[i]
		i++
		vs := i
		for i < p.s.len && p.s[i] != q {
			i++
		}
		if i >= p.s.len {
			return p.err('unterminated attribute value')
		}
		val := unescape(p.s[vs..i])
		i++
		tok.attrs << Attr{
			name:   aname
			prefix: apre
			value:  val
		}
	}
	p.pos = i
	p.depth++
	if tok.self_closing {
		p.pending_end = true
		p.pending_name = name
		p.pending_prefix = pre
	}
	return tok
}

fn is_blank(s string) bool {
	for c in s {
		if !is_space(c) {
			return false
		}
	}
	return true
}

// skip consumes tokens until the element that was just opened is closed.
pub fn (mut p Parser) skip() ! {
	mut depth := 1
	for depth > 0 {
		t := p.next()!
		match t.kind {
			.start { depth++ }
			.end { depth-- }
			.eof { return error('xml: unexpected end of document while skipping') }
			else {}
		}
	}
}

// read_text collects the text content of the element that was just opened,
// consuming it through its end tag (child element text is included).
pub fn (mut p Parser) read_text() !string {
	mut sb := strings.new_builder(32)
	mut depth := 1
	for depth > 0 {
		t := p.next()!
		match t.kind {
			.start { depth++ }
			.end { depth-- }
			.text, .cdata { sb.write_string(t.text) }
			.eof { return error('xml: unexpected end of document') }
			else {}
		}
	}
	return sb.str()
}

// ---------------------------------------------------------------- entities

// unescape decodes the five predefined entities and numeric references.
pub fn unescape(s string) string {
	if !s.contains_u8(`&`) {
		return s
	}
	mut sb := strings.new_builder(s.len)
	mut i := 0
	for i < s.len {
		c := s[i]
		if c != `&` {
			sb.write_u8(c)
			i++
			continue
		}
		semi := s.index_after_(';', i)
		if semi < 0 || semi - i > 12 {
			sb.write_u8(c)
			i++
			continue
		}
		ent := s[i + 1..semi]
		mut handled := true
		match ent {
			'amp' {
				sb.write_u8(`&`)
			}
			'lt' {
				sb.write_u8(`<`)
			}
			'gt' {
				sb.write_u8(`>`)
			}
			'quot' {
				sb.write_u8(`"`)
			}
			'apos' {
				sb.write_u8(`'`)
			}
			else {
				if ent.len > 1 && ent[0] == `#` {
					mut cp := 0
					if ent[1] == `x` || ent[1] == `X` {
						for ch in ent[2..] {
							d := hex_val(ch)
							if d < 0 {
								handled = false
								break
							}
							cp = cp * 16 + d
						}
					} else {
						for ch in ent[1..] {
							if ch < `0` || ch > `9` {
								handled = false
								break
							}
							cp = cp * 10 + int(ch - `0`)
						}
					}
					if handled {
						write_rune(mut sb, cp)
					}
				} else {
					handled = false
				}
			}
		}

		if handled {
			i = semi + 1
		} else {
			sb.write_u8(c)
			i++
		}
	}
	return sb.str()
}

fn hex_val(c u8) int {
	if c >= `0` && c <= `9` {
		return int(c - `0`)
	}
	if c >= `a` && c <= `f` {
		return int(c - `a`) + 10
	}
	if c >= `A` && c <= `F` {
		return int(c - `A`) + 10
	}
	return -1
}

fn write_rune(mut sb strings.Builder, cp int) {
	if cp < 0 || cp > 0x10ffff || (cp >= 0xd800 && cp <= 0xdfff) {
		return
	}
	sb.write_rune(rune(cp))
}

// escape_text escapes character data.  Control characters that are not legal
// in XML 1.0 are written using the OOXML `_xHHHH_` convention.
pub fn escape_text(s string) string {
	mut need := false
	for c in s {
		if c == `&` || c == `<` || c == `>` || (c < 0x20 && c != `\t` && c != `\n` && c != `\r`) {
			need = true
			break
		}
	}
	if !need {
		return s
	}
	mut sb := strings.new_builder(s.len + 16)
	for c in s {
		match c {
			`&` {
				sb.write_string('&amp;')
			}
			`<` {
				sb.write_string('&lt;')
			}
			`>` {
				sb.write_string('&gt;')
			}
			else {
				if c < 0x20 && c != `\t` && c != `\n` && c != `\r` {
					sb.write_string('_x00${hex2(c)}_')
				} else {
					sb.write_u8(c)
				}
			}
		}
	}
	return sb.str()
}

fn hex2(c u8) string {
	digits := '0123456789ABCDEF'
	return digits[c >> 4].ascii_str() + digits[c & 0xf].ascii_str()
}

// escape_attr escapes an attribute value (always double quoted by the writer).
pub fn escape_attr(s string) string {
	mut need := false
	for c in s {
		if c == `&` || c == `<` || c == `>` || c == `"` || c < 0x20 {
			need = true
			break
		}
	}
	if !need {
		return s
	}
	mut sb := strings.new_builder(s.len + 16)
	for c in s {
		match c {
			`&` {
				sb.write_string('&amp;')
			}
			`<` {
				sb.write_string('&lt;')
			}
			`>` {
				sb.write_string('&gt;')
			}
			`"` {
				sb.write_string('&quot;')
			}
			`\n` {
				sb.write_string('&#10;')
			}
			`\r` {
				sb.write_string('&#13;')
			}
			`\t` {
				sb.write_string('&#9;')
			}
			else {
				if c < 0x20 {
					sb.write_string('_x00${hex2(c)}_')
				} else {
					sb.write_u8(c)
				}
			}
		}
	}
	return sb.str()
}

// ---------------------------------------------------------------- DOM

pub struct Node {
pub mut:
	name     string // local name
	prefix   string
	attrs    []Attr
	children []Node
	text     string // character data directly inside this element
}

// parse builds a DOM from a document and returns its root element.
pub fn parse(s string) !Node {
	mut p := new_parser(s)
	for {
		t := p.next()!
		match t.kind {
			.start {
				return build(mut p, t)!
			}
			.eof {
				return error('xml: document has no root element')
			}
			else {}
		}
	}
	return error('xml: document has no root element')
}

pub fn parse_bytes(b []u8) !Node {
	return parse(b.bytestr())
}

// read_node builds the DOM subtree of the element whose start token was just
// returned by next(); the parser is left after the element's end tag.
pub fn (mut p Parser) read_node(start Token) !Node {
	return build(mut p, start)
}

fn build(mut p Parser, start Token) !Node {
	mut n := Node{
		name:   start.name
		prefix: start.prefix
		attrs:  start.attrs
	}
	if start.self_closing {
		// consume the synthetic end token
		p.next()!
		return n
	}
	mut sb := strings.new_builder(0)
	for {
		t := p.next()!
		match t.kind {
			.start {
				n.children << build(mut p, t)!
			}
			.end {
				break
			}
			.text, .cdata {
				sb.write_string(t.text)
			}
			.eof {
				return error('xml: unexpected end of document inside <${n.name}>')
			}
			else {}
		}
	}
	n.text = sb.str()
	return n
}

// attr returns the attribute value by local name ('' if absent).
pub fn (n &Node) attr(name string) string {
	for a in n.attrs {
		if a.name == name {
			return a.value
		}
	}
	return ''
}

pub fn (n &Node) has_attr(name string) bool {
	for a in n.attrs {
		if a.name == name {
			return true
		}
	}
	return false
}

// attr_ns looks an attribute up by prefix and local name (e.g. "r", "id").
pub fn (n &Node) attr_ns(prefix string, name string) string {
	for a in n.attrs {
		if a.name == name && a.prefix == prefix {
			return a.value
		}
	}
	return ''
}

// child returns the first child element with the given local name.
pub fn (n &Node) child(name string) ?Node {
	for c in n.children {
		if c.name == name {
			return c
		}
	}
	return none
}

pub fn (n &Node) has_child(name string) bool {
	for c in n.children {
		if c.name == name {
			return true
		}
	}
	return false
}

// all returns every direct child element with the given local name.
pub fn (n &Node) all(name string) []Node {
	mut out := []Node{}
	for c in n.children {
		if c.name == name {
			out << c
		}
	}
	return out
}

// content returns all descendant text concatenated in document order.
pub fn (n &Node) content() string {
	if n.children.len == 0 {
		return n.text
	}
	mut sb := strings.new_builder(32)
	sb.write_string(n.text)
	for c in n.children {
		sb.write_string(c.content())
	}
	return sb.str()
}

// find returns the first descendant (depth first) with the given local name.
pub fn (n &Node) find(name string) ?Node {
	for c in n.children {
		if c.name == name {
			return c
		}
		if r := c.find(name) {
			return r
		}
	}
	return none
}

// ---------------------------------------------------------------- writer

pub struct Writer {
mut:
	sb         strings.Builder
	stack      []string
	tag_open   bool
	has_childs []bool
}

pub fn new_writer() Writer {
	return Writer{
		sb: strings.new_builder(4096)
	}
}

// declaration writes the standard OOXML XML declaration.
pub fn (mut w Writer) declaration() {
	w.sb.write_string('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
}

fn (mut w Writer) close_open() {
	if w.tag_open {
		w.sb.write_u8(`>`)
		w.tag_open = false
	}
}

fn (mut w Writer) write_attrs(attrs []string) {
	mut i := 0
	for i + 1 < attrs.len {
		w.sb.write_u8(` `)
		w.sb.write_string(attrs[i])
		w.sb.write_string('="')
		w.sb.write_string(escape_attr(attrs[i + 1]))
		w.sb.write_u8(`"`)
		i += 2
	}
}

// start opens an element; attrs are alternating names and values.
pub fn (mut w Writer) start(name string, attrs ...string) {
	w.close_open()
	w.sb.write_u8(`<`)
	w.sb.write_string(name)
	w.write_attrs(attrs)
	w.stack << name
	w.tag_open = true
}

// end closes the most recently opened element.
pub fn (mut w Writer) end() {
	if w.stack.len == 0 {
		return
	}
	name := w.stack.pop()
	if w.tag_open {
		w.sb.write_string('/>')
		w.tag_open = false
	} else {
		w.sb.write_string('</')
		w.sb.write_string(name)
		w.sb.write_u8(`>`)
	}
}

// empty writes a self-closing element.
pub fn (mut w Writer) empty(name string, attrs ...string) {
	w.close_open()
	w.sb.write_u8(`<`)
	w.sb.write_string(name)
	w.write_attrs(attrs)
	w.sb.write_string('/>')
}

// text writes escaped character data inside the open element.
pub fn (mut w Writer) text(s string) {
	w.close_open()
	w.sb.write_string(escape_text(s))
}

// elem writes <name attrs>text</name>.
pub fn (mut w Writer) elem(name string, text string, attrs ...string) {
	w.close_open()
	w.sb.write_u8(`<`)
	w.sb.write_string(name)
	w.write_attrs(attrs)
	w.sb.write_u8(`>`)
	w.sb.write_string(escape_text(text))
	w.sb.write_string('</')
	w.sb.write_string(name)
	w.sb.write_u8(`>`)
}

// raw appends pre-built markup verbatim.
pub fn (mut w Writer) raw(s string) {
	w.close_open()
	w.sb.write_string(s)
}

// end_all closes every open element.
pub fn (mut w Writer) end_all() {
	for w.stack.len > 0 {
		w.end()
	}
}

pub fn (mut w Writer) str() string {
	w.end_all()
	return w.sb.str()
}

pub fn (mut w Writer) bytes() []u8 {
	return w.str().bytes()
}
