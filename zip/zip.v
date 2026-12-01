// Package zip is a pure V ZIP archive reader/writer (PKWARE APPNOTE 6.3
// subset: stored + deflate, UTF-8 names, ZIP64).  It is what openvxl uses to
// open and create .xlsx packages and has no dependency on any C library.
module zip

import os
import time
import hash.crc32
import openvxl.flate

const sig_local = u32(0x04034b50)
const sig_central = u32(0x02014b50)
const sig_eocd = u32(0x06054b50)
const sig_eocd64 = u32(0x06064b50)
const sig_loc64 = u32(0x07064b50)

pub const method_store = u16(0)
pub const method_deflate = u16(8)

// Entry describes one member of an archive.
pub struct Entry {
pub mut:
	name      string
	method    u16
	flags     u16
	crc       u32
	comp_size u64
	size      u64
	offset    u64 // offset of the local file header
	dos_time  u16
	dos_date  u16
}

// is_dir reports whether the entry is a directory marker.
pub fn (e &Entry) is_dir() bool {
	return e.name.ends_with('/')
}

// modified returns the entry timestamp (local time as stored in the archive).
pub fn (e &Entry) modified() time.Time {
	return time.new(time.Time{
		year:   int((e.dos_date >> 9) & 0x7f) + 1980
		month:  int((e.dos_date >> 5) & 0xf)
		day:    int(e.dos_date & 0x1f)
		hour:   int((e.dos_time >> 11) & 0x1f)
		minute: int((e.dos_time >> 5) & 0x3f)
		second: int(e.dos_time & 0x1f) * 2
	})
}

fn le16(b []u8, o int) u16 {
	return u16(b[o]) | (u16(b[o + 1]) << 8)
}

fn le32(b []u8, o int) u32 {
	return u32(b[o]) | (u32(b[o + 1]) << 8) | (u32(b[o + 2]) << 16) | (u32(b[o + 3]) << 24)
}

fn le64(b []u8, o int) u64 {
	return u64(le32(b, o)) | (u64(le32(b, o + 4)) << 32)
}

fn put16(mut b []u8, v u16) {
	b << u8(v & 0xff)
	b << u8(v >> 8)
}

fn put32(mut b []u8, v u32) {
	b << u8(v & 0xff)
	b << u8((v >> 8) & 0xff)
	b << u8((v >> 16) & 0xff)
	b << u8(v >> 24)
}

fn put64(mut b []u8, v u64) {
	put32(mut b, u32(v & 0xffffffff))
	put32(mut b, u32(v >> 32))
}

// ---------------------------------------------------------------- reader

// Reader gives random access to the members of an in-memory archive.
pub struct Reader {
pub:
	entries []Entry
	comment string
mut:
	data  []u8
	index map[string]int
}

// open_file reads and parses the archive at path.
pub fn open_file(path string) !Reader {
	data := os.read_bytes(path) or { return error('zip: cannot read ${path}: ${err}') }
	return new_reader(data)
}

// new_reader parses the central directory of an archive held in memory.
pub fn new_reader(data []u8) !Reader {
	if data.len < 22 {
		return error('zip: data too short to be an archive')
	}
	// locate the end of central directory record
	mut eocd := -1
	lowest := if data.len - 22 - 65535 > 0 { data.len - 22 - 65535 } else { 0 }
	for i := data.len - 22; i >= lowest; i-- {
		if data[i] == 0x50 && le32(data, i) == sig_eocd {
			comment_len := int(le16(data, i + 20))
			if i + 22 + comment_len <= data.len {
				eocd = i
				break
			}
		}
	}
	if eocd < 0 {
		return error('zip: end of central directory not found (not a zip file?)')
	}
	mut total := u64(le16(data, eocd + 10))
	mut cd_size := u64(le32(data, eocd + 12))
	mut cd_off := u64(le32(data, eocd + 16))
	comment_len := int(le16(data, eocd + 20))
	comment := data[eocd + 22..eocd + 22 + comment_len].bytestr()
	if total == 0xffff || cd_size == 0xffffffff || cd_off == 0xffffffff {
		if eocd >= 20 && le32(data, eocd - 20) == sig_loc64 {
			o64 := int(le64(data, eocd - 20 + 8))
			if o64 >= 0 && o64 + 56 <= data.len && le32(data, o64) == sig_eocd64 {
				total = le64(data, o64 + 32)
				cd_size = le64(data, o64 + 40)
				cd_off = le64(data, o64 + 48)
			}
		}
	}
	if cd_off + cd_size > u64(data.len) {
		return error('zip: central directory is out of bounds')
	}
	mut entries := []Entry{cap: int(total)}
	mut index := map[string]int{}
	mut p := int(cd_off)
	for _ in 0 .. int(total) {
		if p + 46 > data.len || le32(data, p) != sig_central {
			return error('zip: bad central directory entry')
		}
		mut e := Entry{
			flags:     le16(data, p + 8)
			method:    le16(data, p + 10)
			dos_time:  le16(data, p + 12)
			dos_date:  le16(data, p + 14)
			crc:       le32(data, p + 16)
			comp_size: u64(le32(data, p + 20))
			size:      u64(le32(data, p + 24))
			offset:    u64(le32(data, p + 42))
		}
		name_len := int(le16(data, p + 28))
		extra_len := int(le16(data, p + 30))
		cmt_len := int(le16(data, p + 32))
		if p + 46 + name_len + extra_len + cmt_len > data.len {
			return error('zip: truncated central directory entry')
		}
		e.name = data[p + 46..p + 46 + name_len].bytestr()
		// zip64 extended information
		mut x := p + 46 + name_len
		xend := x + extra_len
		for x + 4 <= xend {
			id := le16(data, x)
			sz := int(le16(data, x + 2))
			if id == 1 {
				mut q := x + 4
				if e.size == 0xffffffff && q + 8 <= xend {
					e.size = le64(data, q)
					q += 8
				}
				if e.comp_size == 0xffffffff && q + 8 <= xend {
					e.comp_size = le64(data, q)
					q += 8
				}
				if e.offset == 0xffffffff && q + 8 <= xend {
					e.offset = le64(data, q)
				}
			}
			x += 4 + sz
		}
		index[e.name] = entries.len
		entries << e
		p += 46 + name_len + extra_len + cmt_len
	}
	return Reader{
		entries: entries
		comment: comment
		data:    data
		index:   index
	}
}

// names lists every entry name in archive order.
pub fn (r &Reader) names() []string {
	mut out := []string{cap: r.entries.len}
	for e in r.entries {
		out << e.name
	}
	return out
}

// has reports whether an entry with exactly this name exists.
pub fn (r &Reader) has(name string) bool {
	return name in r.index
}

// find returns an entry by name; matching is case-sensitive first and then
// falls back to a case-insensitive comparison (some producers differ in case).
pub fn (r &Reader) find(name string) ?Entry {
	if i := r.index[name] {
		return r.entries[i]
	}
	lname := name.to_lower()
	for e in r.entries {
		if e.name.to_lower() == lname {
			return e
		}
	}
	return none
}

// read returns the decompressed bytes of an entry.
pub fn (r &Reader) read(name string) ![]u8 {
	e := r.find(name) or { return error('zip: entry "${name}" not found') }
	return r.read_entry(e)
}

// read_entry returns the decompressed bytes of e after verifying its CRC-32.
pub fn (r &Reader) read_entry(e Entry) ![]u8 {
	o := int(e.offset)
	if o < 0 || o + 30 > r.data.len || le32(r.data, o) != sig_local {
		return error('zip: bad local header for "${e.name}"')
	}
	start := o + 30 + int(le16(r.data, o + 26)) + int(le16(r.data, o + 28))
	end := start + int(e.comp_size)
	if start < 0 || end > r.data.len {
		return error('zip: entry "${e.name}" data is out of bounds')
	}
	if e.flags & 1 != 0 {
		return error('zip: entry "${e.name}" is encrypted (traditional zip encryption is unsupported)')
	}
	raw := r.data[start..end]
	mut out := []u8{}
	match e.method {
		method_store {
			out = raw.clone()
		}
		method_deflate {
			// cap at the declared size (+slack) so a lying header cannot blow memory
			out = flate.inflate_opt(raw, int(e.size), int(e.size) + 1)!
		}
		else {
			return error('zip: unsupported compression method ${e.method} for "${e.name}"')
		}
	}

	if u64(out.len) != e.size {
		return error('zip: size mismatch for "${e.name}" (${out.len} != ${e.size})')
	}
	if crc32.sum(out) != e.crc {
		return error('zip: CRC mismatch for "${e.name}"')
	}
	return out
}

// read_string is read() converted to a string.
pub fn (r &Reader) read_string(name string) !string {
	return r.read(name)!.bytestr()
}

// ---------------------------------------------------------------- writer

// Writer builds an archive.  By default it accumulates the archive in memory
// (`bytes()`); use `new_file_writer` to stream finished members to disk.
pub struct Writer {
pub mut:
	level    int = 6
	modified time.Time
mut:
	buf     []u8
	file    os.File
	to_file bool
	pos     u64
	entries []Entry
	zip64   []bool
	comment string
	closed  bool
}

// new_writer creates an in-memory archive writer.
pub fn new_writer() Writer {
	return Writer{
		modified: time.now()
	}
}

// new_file_writer creates a writer that appends members to the file at path.
pub fn new_file_writer(path string) !Writer {
	f := os.create(path) or { return error('zip: cannot create ${path}: ${err}') }
	return Writer{
		modified: time.now()
		file:     f
		to_file:  true
	}
}

fn (mut w Writer) emit(b []u8) ! {
	if w.to_file {
		w.file.write(b) or { return error('zip: write failed: ${err}') }
	} else {
		w.buf << b
	}
	w.pos += u64(b.len)
}

fn is_ascii(s string) bool {
	for c in s {
		if c >= 0x80 {
			return false
		}
	}
	return true
}

// add compresses and appends a member.
pub fn (mut w Writer) add(name string, data []u8) ! {
	w.add_with(name, data, method_deflate)!
}

// add_string appends a text member.
pub fn (mut w Writer) add_string(name string, text string) ! {
	w.add_with(name, text.bytes(), method_deflate)!
}

// add_with appends a member using an explicit method (`method_store` or
// `method_deflate`).  Deflated data that would not shrink is stored instead.
pub fn (mut w Writer) add_with(name string, data []u8, method u16) ! {
	if w.closed {
		return error('zip: writer already finished')
	}
	if name.len == 0 || name.len > 0xffff {
		return error('zip: invalid entry name')
	}
	crc := crc32.sum(data)
	mut m := method
	mut packed := []u8{}
	if m == method_deflate {
		if data.len < 24 || w.level == 0 {
			m = method_store
		} else {
			packed = flate.deflate(data, w.level)
			if packed.len >= data.len {
				m = method_store
			}
		}
	}
	if m == method_store {
		w.put_entry(name, m, crc, u64(data.len), data)!
	} else {
		w.put_entry(name, m, crc, u64(data.len), packed)!
	}
}

// put_entry writes one local header followed by its (already encoded) payload.
fn (mut w Writer) put_entry(name string, m u16, crc u32, size u64, payload []u8) ! {
	if w.closed {
		return error('zip: writer already finished')
	}
	if name.len == 0 || name.len > 0xffff {
		return error('zip: invalid entry name')
	}
	csize := u64(payload.len)
	big := size >= 0xffffffff || csize >= 0xffffffff
	mut flags := u16(0)
	if !is_ascii(name) {
		flags |= 0x0800
	}
	dt := u16(w.modified.hour * 2048 + w.modified.minute * 32 + w.modified.second / 2)
	dd := u16((w.modified.year - 1980) * 512 + w.modified.month * 32 + w.modified.day)
	e := Entry{
		name:      name
		method:    m
		flags:     flags
		crc:       crc
		comp_size: csize
		size:      size
		offset:    w.pos
		dos_time:  dt
		dos_date:  dd
	}
	mut h := []u8{cap: 30 + name.len + 20}
	put32(mut h, sig_local)
	put16(mut h, if big { u16(45) } else { u16(20) })
	put16(mut h, flags)
	put16(mut h, m)
	put16(mut h, dt)
	put16(mut h, dd)
	put32(mut h, crc)
	put32(mut h, if big { u32(0xffffffff) } else { u32(csize) })
	put32(mut h, if big { u32(0xffffffff) } else { u32(size) })
	put16(mut h, u16(name.len))
	put16(mut h, if big { u16(20) } else { u16(0) })
	h << name.bytes()
	if big {
		put16(mut h, 1)
		put16(mut h, 16)
		put64(mut h, size)
		put64(mut h, csize)
	}
	w.emit(h)!
	w.emit(payload)!
	w.entries << e
	w.zip64 << big
}

// add_precompressed appends a member whose raw DEFLATE stream, CRC-32 and
// uncompressed size are already known (see StreamEntry).
pub fn (mut w Writer) add_precompressed(name string, packed []u8, crc u32, size u64) ! {
	w.put_entry(name, method_deflate, crc, size, packed)!
}

// StreamEntry builds a deflated member incrementally: feed it data with
// write() while it is produced and hand it to Writer.add_stream() at the end.
// Only the compressed bytes are kept in memory.
pub struct StreamEntry {
mut:
	comp  flate.Compressor
	crc   u32
	size  u64
	out   []u8
	done  bool
	table []u32
}

fn crc_table() []u32 {
	mut t := []u32{len: 256}
	for i in 0 .. 256 {
		mut c := u32(i)
		for _ in 0 .. 8 {
			c = if c & 1 != 0 { u32(0xedb88320) ^ (c >> 1) } else { c >> 1 }
		}
		t[i] = c
	}
	return t
}

// crc_update continues a CRC-32 (start with 0) over more data.
@[direct_array_access]
fn crc_update(table []u32, crc u32, data []u8) u32 {
	mut c := ~crc
	for b in data {
		c = table[int((c ^ u32(b)) & 0xff)] ^ (c >> 8)
	}
	return ~c
}

pub fn new_stream_entry(level int) StreamEntry {
	return StreamEntry{
		comp:  flate.new_compressor(level)
		table: crc_table()
	}
}

pub fn (mut e StreamEntry) write(data []u8) {
	if e.done || data.len == 0 {
		return
	}
	e.crc = crc_update(e.table, e.crc, data)
	e.size += u64(data.len)
	e.out << e.comp.write(data)
}

pub fn (mut e StreamEntry) write_string(s string) {
	e.write(s.bytes())
}

// size is the number of uncompressed bytes written so far.
pub fn (e &StreamEntry) uncompressed_size() u64 {
	return e.size
}

pub fn (mut e StreamEntry) finish() {
	if !e.done {
		e.done = true
		e.out << e.comp.finish()
	}
}

// snapshot returns the member as it stands now followed by `tail`, without
// ending the stream: it can keep growing afterwards and be snapshotted again.
// The result is (raw deflate bytes, CRC-32, uncompressed size).
pub fn (mut e StreamEntry) snapshot(tail []u8) ([]u8, u32, u64) {
	e.out << e.comp.sync()
	mut packed := e.out.clone()
	level := 6
	packed << flate.deflate(tail, level)
	crc := crc_update(e.table, e.crc, tail)
	return packed, crc, e.size + u64(tail.len)
}

// add_stream finishes a StreamEntry and appends it as a member.
pub fn (mut w Writer) add_stream(name string, mut e StreamEntry) ! {
	e.finish()
	w.add_precompressed(name, e.out, e.crc, e.size)!
}

// add_dir appends a directory marker entry.
pub fn (mut w Writer) add_dir(name string) ! {
	n := if name.ends_with('/') { name } else { name + '/' }
	w.add_with(n, []u8{}, method_store)!
}

// set_comment sets the archive comment.
pub fn (mut w Writer) set_comment(c string) {
	w.comment = c
}

// finish writes the central directory.  For in-memory writers it returns
// the finished archive; for file writers it closes the file and returns an
// empty slice.
pub fn (mut w Writer) finish() ![]u8 {
	if w.closed {
		return error('zip: writer already finished')
	}
	w.closed = true
	cd_start := w.pos
	for i, e in w.entries {
		off64 := e.offset >= 0xffffffff
		big := w.zip64[i]
		mut extra := []u8{}
		if big || off64 {
			mut body := []u8{}
			if big {
				put64(mut body, e.size)
				put64(mut body, e.comp_size)
			}
			if off64 {
				put64(mut body, e.offset)
			}
			put16(mut extra, 1)
			put16(mut extra, u16(body.len))
			extra << body
		}
		mut c := []u8{cap: 46 + e.name.len + extra.len}
		put32(mut c, sig_central)
		put16(mut c, 45)
		put16(mut c, if big || off64 { u16(45) } else { u16(20) })
		put16(mut c, e.flags)
		put16(mut c, e.method)
		put16(mut c, e.dos_time)
		put16(mut c, e.dos_date)
		put32(mut c, e.crc)
		put32(mut c, if big { u32(0xffffffff) } else { u32(e.comp_size) })
		put32(mut c, if big { u32(0xffffffff) } else { u32(e.size) })
		put16(mut c, u16(e.name.len))
		put16(mut c, u16(extra.len))
		put16(mut c, 0)
		put16(mut c, 0)
		put16(mut c, 0)
		put32(mut c, if e.is_dir() { u32(0x10) } else { u32(0) })
		put32(mut c, if off64 { u32(0xffffffff) } else { u32(e.offset) })
		c << e.name.bytes()
		c << extra
		w.emit(c)!
	}
	cd_size := w.pos - cd_start
	n := w.entries.len
	mut tail := []u8{}
	need64 := n >= 0xffff || cd_start >= 0xffffffff || cd_size >= 0xffffffff
	if need64 {
		eocd64_off := w.pos
		put32(mut tail, sig_eocd64)
		put64(mut tail, 44)
		put16(mut tail, 45)
		put16(mut tail, 45)
		put32(mut tail, 0)
		put32(mut tail, 0)
		put64(mut tail, u64(n))
		put64(mut tail, u64(n))
		put64(mut tail, cd_size)
		put64(mut tail, cd_start)
		put32(mut tail, sig_loc64)
		put32(mut tail, 0)
		put64(mut tail, eocd64_off)
		put32(mut tail, 1)
	}
	put32(mut tail, sig_eocd)
	put16(mut tail, 0)
	put16(mut tail, 0)
	put16(mut tail, if need64 { u16(0xffff) } else { u16(n) })
	put16(mut tail, if need64 { u16(0xffff) } else { u16(n) })
	put32(mut tail, if need64 { u32(0xffffffff) } else { u32(cd_size) })
	put32(mut tail, if need64 { u32(0xffffffff) } else { u32(cd_start) })
	put16(mut tail, u16(w.comment.len))
	tail << w.comment.bytes()
	w.emit(tail)!
	if w.to_file {
		w.file.close()
		return []u8{}
	}
	return w.buf
}

// save finishes an in-memory archive and writes it to path.
pub fn (mut w Writer) save(path string) ! {
	if w.to_file {
		w.finish()!
		return
	}
	data := w.finish()!
	os.write_file_array(path, data) or { return error('zip: cannot write ${path}: ${err}') }
}
