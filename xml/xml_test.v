module xml

import time

const sample = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<x:workbook xmlns:x="urn:main" xmlns:r="urn:rel">
  <!-- a comment -->
  <x:sheets>
    <x:sheet name="Q&amp;A &lt;1&gt;" sheetId="1" r:id="rId1"/>
    <x:sheet name=\'It&apos;s\' sheetId="2" r:id="rId2"></x:sheet>
  </x:sheets>
  <x:t xml:space="preserve">  keep &#65;&#x42;&#67; spaces  </x:t>
  <x:cd><![CDATA[<raw> & stuff]]></x:cd>
</x:workbook>'

fn test_dom_basics() {
	root := parse(sample)!
	assert root.name == 'workbook'
	assert root.prefix == 'x'
	sheets := root.child('sheets') or { panic('no sheets') }
	list := sheets.all('sheet')
	assert list.len == 2
	assert list[0].attr('name') == 'Q&A <1>'
	assert list[1].attr('name') == "It's"
	assert list[0].attr('id') == 'rId1' // matched by local name
	assert list[0].attr_ns('r', 'id') == 'rId1'
	assert list[1].attr('sheetId') == '2'
	t := root.child('t') or { panic('no t') }
	assert t.content() == '  keep ABC spaces  ' // whitespace preserved inside text elements
	cd := root.child('cd') or { panic('no cd') }
	assert cd.content() == '<raw> & stuff'
	assert root.find('sheet') != none
	assert root.child('missing') == none
}

fn test_pull_parser_events() {
	mut p := new_parser('<a x="1"><b/><c>hi</c></a>')
	mut seq := []string{}
	for {
		t := p.next()!
		match t.kind {
			.start { seq << '<${t.name}${if t.self_closing { '/' } else { '' }}' }
			.end { seq << '>${t.name}' }
			.text { seq << 'T:${t.text}' }
			.eof { break }
			else {}
		}
	}
	assert seq == ['<a', '<b/', '>b', '<c', 'T:hi', '>c', '>a']
}

fn test_skip_and_read_text() {
	mut p :=
		new_parser('<r><skipme><deep>1</deep><deep>2</deep></skipme><keep>ab<i>cd</i>ef</keep></r>')
	mut got := ''
	for {
		t := p.next()!
		if t.kind == .eof {
			break
		}
		if t.kind == .start && t.name == 'skipme' {
			p.skip()!
		} else if t.kind == .start && t.name == 'keep' {
			got = p.read_text()!
		}
	}
	assert got == 'abcdef'
}

fn test_escape_roundtrip() {
	nasty := 'a<b>&"\'c'
	assert unescape(escape_text(nasty)) == nasty
	assert unescape(escape_attr(nasty)) == nasty
	assert escape_text('x\x01y') == 'x_x0001_y' // illegal XML control char -> OOXML escape
	assert escape_attr('l1\nl2') == 'l1&#10;l2'
	assert unescape('&#128512;') == '😀'
	assert unescape('&bogus; & &#xZZ;') == '&bogus; & &#xZZ;' // never panics on junk
}

fn test_writer_output_parses_back() {
	mut w := new_writer()
	w.declaration()
	w.start('root', 'xmlns', 'urn:test', 'v', 'a"b')
	w.empty('leaf', 'k', '<>')
	w.start('p')
	w.text('1 < 2 & 3')
	w.end()
	w.elem('e', 'text', 'id', '7')
	w.start('open')
	s := w.str() // auto-closes <open> and <root>
	assert s.starts_with('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
	n := parse(s)!
	assert n.attr('v') == 'a"b'
	leaf := n.child('leaf') or { panic('leaf') }
	assert leaf.attr('k') == '<>'
	pn := n.child('p') or { panic('p') }
	assert pn.content() == '1 < 2 & 3'
	en := n.child('e') or { panic('e') }
	assert en.attr('id') == '7'
	assert n.has_child('open')
}

fn test_errors_not_panics() {
	for bad in ['<a>', '<a><b></a>x', '<a x=1/>', '<a x="1', '<!-- never closed', '', '<',
		'<a><![CDATA[x</a>'] {
		mut ok := true
		parse(bad) or { ok = false }
		// '<a><b></a>x' is tolerated by the lenient DOM builder; everything else must be an error
		if bad != '<a><b></a>x' {
			assert !ok, 'should have rejected: ${bad}'
		}
	}
}

fn test_bom_and_doctype() {
	n := parse('\xef\xbb\xbf<?xml version="1.0"?><!DOCTYPE r [<!ENTITY e "x">]><r a="1"/>')!
	assert n.name == 'r' && n.attr('a') == '1'
}

fn test_parser_throughput() {
	mut sb := []string{cap: 200000}
	sb << '<sheetData>'
	for i in 0 .. 100000 {
		sb << '<row r="${i + 1}"><c r="A${i + 1}" s="1" t="n"><v>${i}.5</v></c><c r="B${i + 1}" t="s"><v>${i % 50}</v></c></row>'
	}
	sb << '</sheetData>'
	doc := sb.join('')
	sw := time.new_stopwatch()
	mut p := new_parser(doc)
	mut cells := 0
	for {
		t := p.next()!
		if t.kind == .eof {
			break
		}
		if t.kind == .start && t.name == 'c' {
			cells++
		}
	}
	ms := sw.elapsed().milliseconds()
	assert cells == 200000
	println('xml: parsed ${doc.len / 1024} KiB / ${cells} cells in ${ms} ms')
	assert ms < 3000
}
