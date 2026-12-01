module zip

import os
import rand

fn sample_text(n int) []u8 {
	mut b := []u8{cap: n}
	for b.len < n {
		b << '<row r="${b.len}"><c r="A1" t="s"><v>${b.len % 97}</v></c></row>'.bytes()
	}
	return b[..n].clone()
}

fn test_memory_roundtrip() {
	mut w := new_writer()
	w.add_string('[Content_Types].xml', '<Types/>')!
	w.add('xl/worksheets/sheet1.xml', sample_text(100000))!
	mut rnd := []u8{}
	for _ in 0 .. 5000 {
		rnd << u8(rand.intn(256) or { 0 })
	}
	w.add('xl/media/image1.bin', rnd)!
	w.add_dir('xl/empty')!
	w.add_string('名前.txt', 'unicode name')!
	data := w.finish()!

	r := new_reader(data)!
	assert r.entries.len == 5
	assert r.has('xl/worksheets/sheet1.xml')
	assert r.read_string('[Content_Types].xml')! == '<Types/>'
	assert r.read('xl/worksheets/sheet1.xml')! == sample_text(100000)
	assert r.read('xl/media/image1.bin')! == rnd
	assert r.read_string('名前.txt')! == 'unicode name'
	assert r.find('XL/WORKSHEETS/SHEET1.XML') != none // case-insensitive fallback
	// the sheet is highly repetitive, so it must really have been deflated
	e := r.find('xl/worksheets/sheet1.xml') or { panic('missing') }
	assert e.method == method_deflate
	assert e.comp_size < e.size / 4
	// incompressible payload is stored
	e2 := r.find('xl/media/image1.bin') or { panic('missing') }
	assert e2.method == method_store
}

fn test_missing_and_corrupt() {
	mut w := new_writer()
	w.add('a.txt', sample_text(4000))!
	mut data := w.finish()!
	r := new_reader(data)!
	r.read('nope') or { assert err.msg().contains('not found') }
	// flip a byte inside the compressed payload -> CRC / inflate failure
	data[40] ^= 0xff
	r2 := new_reader(data)!
	r2.read('a.txt') or { return }
	assert false, 'corruption was not detected'
}

fn test_not_a_zip() {
	new_reader('this is definitely not a zip archive at all'.bytes()) or { return }
	assert false, 'expected an error'
}

fn test_file_writer() {
	path := os.join_path(os.vtmp_dir(), 'openvxl_zip_test.zip')
	defer { os.rm(path) or {} }
	mut w := new_file_writer(path)!
	w.add_string('one.txt', 'hello')!
	w.add('two.txt', sample_text(20000))!
	w.finish()!
	r := open_file(path)!
	assert r.read_string('one.txt')! == 'hello'
	assert r.read('two.txt')! == sample_text(20000)
}

// More than 65535 members forces the ZIP64 end-of-central-directory records.
fn test_zip64_entry_count() {
	mut w := new_writer()
	w.level = 0
	for i in 0 .. 70000 {
		w.add_with('f${i}', [u8(i & 0xff)], method_store)!
	}
	data := w.finish()!
	r := new_reader(data)!
	assert r.entries.len == 70000
	assert r.read('f69999')! == [u8(69999 & 0xff)]
	assert r.read('f12345')! == [u8(12345 & 0xff)]
}

fn test_write_for_external_validation() {
	// Written to a well-known temp path so scripts/validate can open it with Python/Go.
	out := os.getenv('OPENVXL_TEST_OUT')
	if out == '' {
		return
	}
	mut w := new_writer()
	w.add_string('hello.txt', 'hello world')!
	w.add('big.txt', sample_text(300000))!
	w.add_string('名前.txt', 'unicode')!
	w.save(os.join_path(out, 'v_zip.zip'))!
}

fn test_stream_entry_roundtrip() {
	mut w := new_writer()
	mut e := new_stream_entry(6)
	mut expected := []u8{}
	for i in 0 .. 500 {
		line := 'row ${i}: <c r="A${i}"><v>${i * 3}</v></c>\n'
		e.write_string(line)
		expected << line.bytes()
	}
	assert e.uncompressed_size() == u64(expected.len)
	w.add_stream('xl/worksheets/big.xml', mut e)!
	w.add_string('after.txt', 'still fine')!
	data := w.finish()!
	r := new_reader(data)!
	got := r.read('xl/worksheets/big.xml')! // read() verifies the CRC and the size
	assert got == expected
	assert r.read_string('after.txt')! == 'still fine'
	ent := r.find('xl/worksheets/big.xml') or { panic('missing') }
	assert ent.comp_size < ent.size / 2
}
