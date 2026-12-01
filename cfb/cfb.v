// Package cfb reads and writes Microsoft Compound File Binary (OLE2) containers
// as specified in MS-CFB.  Password protected OOXML workbooks are CFB files that
// hold the encrypted package in a stream.
module cfb

const sig = [u8(0xd0), 0xcf, 0x11, 0xe0, 0xa1, 0xb1, 0x1a, 0xe1]
const end_of_chain = u32(0xfffffffe)
const free_sect = u32(0xffffffff)
const fat_sect = u32(0xfffffffd)
const difat_sect = u32(0xfffffffc)
const no_stream = u32(0xffffffff)
const mini_cutoff = 4096

fn le16(b []u8, o int) int {
	return int(b[o]) + int(b[o + 1]) * 256
}

fn le32(b []u8, o int) u32 {
	return u32(b[o]) | (u32(b[o + 1]) << 8) | (u32(b[o + 2]) << 16) | (u32(b[o + 3]) << 24)
}

fn put32(mut b []u8, v u32) {
	b << u8(v & 0xff)
	b << u8((v >> 8) & 0xff)
	b << u8((v >> 16) & 0xff)
	b << u8(v >> 24)
}

fn put16(mut b []u8, v int) {
	b << u8(v & 0xff)
	b << u8((v >> 8) & 0xff)
}

// is_cfb reports whether data starts with the compound file signature.
pub fn is_cfb(data []u8) bool {
	if data.len < 8 {
		return false
	}
	for i in 0 .. 8 {
		if data[i] != sig[i] {
			return false
		}
	}
	return true
}

// ---------------------------------------------------------------- reader

struct DirEntry {
mut:
	name  string
	typ   u8 // 1 storage, 2 stream, 5 root
	left  u32
	right u32
	child u32
	start u32
	size  u64
}

// File holds every stream of a container, keyed by its '/'-separated path.
pub struct File {
pub mut:
	streams map[string][]u8
	order   []string // stream paths in directory order
}

// stream returns a stream by path (e.g. "EncryptionInfo").
pub fn (f &File) stream(path string) ?[]u8 {
	return f.streams[path] or { return none }
}

fn utf16le_name(b []u8, off int, n_bytes int) string {
	mut runes := []rune{}
	mut i := 0
	for i + 1 < n_bytes - 1 {
		runes << rune(le16(b, off + i))
		i += 2
	}
	return runes.string()
}

// read parses a compound file into its streams.
pub fn read(data []u8) !File {
	if !is_cfb(data) || data.len < 512 {
		return error('cfb: not a compound file')
	}
	major := le16(data, 26)
	sector_shift := le16(data, 30)
	if (major != 3 && major != 4) || (sector_shift != 9 && sector_shift != 12) {
		return error('cfb: unsupported compound file version')
	}
	ssz := 1 << sector_shift
	mini_ssz := 1 << le16(data, 32)
	n_fat := int(le32(data, 44))
	first_dir := le32(data, 48)
	cutoff := int(le32(data, 56))
	first_mini_fat := le32(data, 60)
	first_difat := le32(data, 68)
	n_difat := int(le32(data, 72))

	sector := fn [data, ssz] (id u32) ![]u8 {
		off := (int(id) + 1) * ssz
		if off < 0 || off + ssz > data.len {
			return error('cfb: sector ${id} is out of range')
		}
		return data[off..off + ssz]
	}

	// FAT sector ids: 109 in the header, the rest through the DIFAT chain
	mut fat_ids := []u32{}
	for i in 0 .. 109 {
		id := le32(data, 76 + i * 4)
		if id != free_sect && fat_ids.len < n_fat {
			fat_ids << id
		}
	}
	mut next_difat := first_difat
	for _ in 0 .. n_difat {
		if next_difat == end_of_chain || next_difat == free_sect {
			break
		}
		sec := sector(next_difat)!
		for i in 0 .. ssz / 4 - 1 {
			id := le32(sec, i * 4)
			if id != free_sect && fat_ids.len < n_fat {
				fat_ids << id
			}
		}
		next_difat = le32(sec, ssz - 4)
	}
	mut fat := []u32{cap: fat_ids.len * ssz / 4}
	for id in fat_ids {
		sec := sector(id)!
		for i in 0 .. ssz / 4 {
			fat << le32(sec, i * 4)
		}
	}
	chain := fn [fat, sector] (start u32) ![]u8 {
		mut out := []u8{}
		mut cur := start
		mut guard := 0
		for cur != end_of_chain && cur != free_sect {
			if int(cur) >= fat.len || guard > fat.len {
				return error('cfb: corrupt sector chain')
			}
			out << sector(cur)!
			cur = fat[int(cur)]
			guard++
		}
		return out
	}

	// directory
	dir_bytes := chain(first_dir)!
	mut entries := []DirEntry{}
	for i in 0 .. dir_bytes.len / 128 {
		o := i * 128
		name_len := le16(dir_bytes, o + 64)
		entries << DirEntry{
			name:  if name_len >= 2 { utf16le_name(dir_bytes, o, name_len) } else { '' }
			typ:   dir_bytes[o + 66]
			left:  le32(dir_bytes, o + 68)
			right: le32(dir_bytes, o + 72)
			child: le32(dir_bytes, o + 76)
			start: le32(dir_bytes, o + 116)
			size:  u64(le32(dir_bytes, o + 120)) | (u64(le32(dir_bytes, o + 124)) << 32)
		}
	}
	if entries.len == 0 || entries[0].typ != 5 {
		return error('cfb: missing root entry')
	}
	// mini stream + mini FAT
	mini_stream := chain(entries[0].start) or { []u8{} }
	mut mini_fat := []u32{}
	if first_mini_fat != end_of_chain && first_mini_fat != free_sect {
		mb := chain(first_mini_fat)!
		for i in 0 .. mb.len / 4 {
			mini_fat << le32(mb, i * 4)
		}
	}
	read_stream := fn [chain, mini_stream, mini_fat, mini_ssz, cutoff] (e DirEntry) ![]u8 {
		if e.size == 0 {
			return []u8{}
		}
		if int(e.size) < cutoff {
			mut out := []u8{}
			mut cur := e.start
			mut guard := 0
			for cur != end_of_chain && cur != free_sect {
				if int(cur) >= mini_fat.len || guard > mini_fat.len {
					return error('cfb: corrupt mini sector chain')
				}
				off := int(cur) * mini_ssz
				if off + mini_ssz > mini_stream.len {
					return error('cfb: mini sector out of range')
				}
				out << mini_stream[off..off + mini_ssz]
				cur = mini_fat[int(cur)]
				guard++
			}
			return out[..int(e.size)].clone()
		}
		full := chain(e.start)!
		if int(e.size) > full.len {
			return error('cfb: stream is shorter than its declared size')
		}
		return full[..int(e.size)].clone()
	}
	mut f := File{}
	// walk the red-black tree of each storage in order
	walk(entries, entries[0].child, '', read_stream, mut f, 0)!
	return f
}

fn walk(entries []DirEntry, sid u32, prefix string, read_stream fn (DirEntry) ![]u8, mut f File, depth int) ! {
	if sid == no_stream || int(sid) >= entries.len || depth > 64 {
		return
	}
	e := entries[int(sid)]
	walk(entries, e.left, prefix, read_stream, mut f, depth + 1)!
	path := if prefix == '' { e.name } else { prefix + '/' + e.name }
	if e.typ == 2 {
		f.streams[path] = read_stream(e)!
		f.order << path
	} else if e.typ == 1 {
		walk(entries, e.child, path, read_stream, mut f, depth + 1)!
	}
	walk(entries, e.right, prefix, read_stream, mut f, depth + 1)!
}

// ---------------------------------------------------------------- writer

// Node describes an entry to write: a storage with children or a stream with data.
pub struct Node {
pub:
	name     string
	is_dir   bool
	data     []u8
	children []Node
}

// stream creates a stream node.
pub fn stream(name string, data []u8) Node {
	return Node{
		name: name
		data: data
	}
}

// storage creates a storage (directory) node.
pub fn storage(name string, children []Node) Node {
	return Node{
		name:     name
		is_dir:   true
		children: children
	}
}

struct WEntry {
mut:
	name  string
	typ   u8
	left  u32 = no_stream
	right u32 = no_stream
	child u32 = no_stream
	color u8 // 0 red, 1 black
	start u32 = end_of_chain
	size  u64
	data  []u8
}

fn name_less(a string, b string) bool {
	// CFB orders names by length first, then by upper-cased UTF-16 code units
	ar := a.runes()
	br := b.runes()
	if ar.len != br.len {
		return ar.len < br.len
	}
	return a.to_upper() < b.to_upper()
}

// build_tree appends the children of a storage as a balanced red-black tree.
fn build_tree(mut entries []WEntry, nodes []Node) u32 {
	if nodes.len == 0 {
		return no_stream
	}
	mut sorted := nodes.clone()
	sorted.sort_with_compare(fn (a &Node, b &Node) int {
		if name_less(a.name, b.name) {
			return -1
		}
		if name_less(b.name, a.name) {
			return 1
		}
		return 0
	})
	return place(mut entries, sorted, 0, sorted.len - 1, 0, max_depth(sorted.len))
}

fn max_depth(n int) int {
	mut d := 0
	mut c := 1
	for c < n + 1 {
		c *= 2
		d++
	}
	return d // number of levels of a complete tree holding n nodes
}

fn place(mut entries []WEntry, sorted []Node, lo int, hi int, depth int, levels int) u32 {
	if lo > hi {
		return no_stream
	}
	mid := (lo + hi) / 2
	n := sorted[mid]
	idx := entries.len
	entries << WEntry{
		name: n.name
		typ:  if n.is_dir { u8(1) } else { u8(2) }
		data: n.data
		size: u64(n.data.len)
	}
	// nodes on the last, possibly incomplete level are red; every other node is black
	entries[idx].color = if depth == levels - 1 && !is_perfect(sorted.len) { u8(0) } else { u8(1) }
	l := place(mut entries, sorted, lo, mid - 1, depth + 1, levels)
	r := place(mut entries, sorted, mid + 1, hi, depth + 1, levels)
	entries[idx].left = l
	entries[idx].right = r
	if n.is_dir {
		child := build_tree(mut entries, n.children)
		entries[idx].child = child
	}
	return u32(idx)
}

fn is_perfect(n int) bool {
	mut c := 1
	for c < n + 1 {
		c *= 2
	}
	return c == n + 1
}

// write assembles a version 3 compound file (512-byte sectors).
pub fn write(root_children []Node) []u8 {
	mut entries := [
		WEntry{
			name: 'Root Entry'
			typ:  5
		},
	]
	root_child := build_tree(mut entries, root_children)
	entries[0].child = root_child
	entries[0].color = 1
	ssz := 512
	mini_ssz := 64
	// split streams into the mini stream and regular sectors
	mut mini_stream := []u8{}
	mut mini_fat := []u32{}
	mut big := []int{}
	for i in 1 .. entries.len {
		e := entries[i]
		if e.typ != 2 || e.size == 0 {
			continue
		}
		if int(e.size) < mini_cutoff {
			entries[i].start = u32(mini_stream.len / mini_ssz)
			n := (e.data.len + mini_ssz - 1) / mini_ssz
			for k in 0 .. n {
				mini_fat << if k == n - 1 {
					end_of_chain
				} else {
					u32(mini_stream.len / mini_ssz + k + 1)
				}
			}
			mini_stream << e.data
			for mini_stream.len % mini_ssz != 0 {
				mini_stream << u8(0)
			}
		} else {
			big << i
		}
	}
	entries[0].size = u64(mini_stream.len)
	// sector plan
	dir_sectors := (entries.len * 128 + ssz - 1) / ssz
	mini_fat_sectors := (mini_fat.len * 4 + ssz - 1) / ssz
	mini_stream_sectors := (mini_stream.len + ssz - 1) / ssz
	mut data_sectors := 0
	for i in big {
		data_sectors += (entries[i].data.len + ssz - 1) / ssz
	}
	used := dir_sectors + mini_fat_sectors + mini_stream_sectors + data_sectors
	// number of FAT (and DIFAT) sectors needed to describe `used` plus themselves
	mut n_fat := 1
	mut n_difat := 0
	for {
		n_difat = if n_fat > 109 { (n_fat - 109 + 126) / 127 } else { 0 }
		if n_fat * (ssz / 4) >= used + n_fat + n_difat {
			break
		}
		n_fat++
	}
	total := used + n_fat + n_difat
	mut fat := []u32{len: n_fat * (ssz / 4), init: free_sect}
	mut next := 0
	// directory
	first_dir := u32(next)
	for k in 0 .. dir_sectors {
		fat[next + k] = if k == dir_sectors - 1 { end_of_chain } else { u32(next + k + 1) }
	}
	next += dir_sectors
	// mini fat
	first_mini_fat := if mini_fat_sectors > 0 { u32(next) } else { end_of_chain }
	for k in 0 .. mini_fat_sectors {
		fat[next + k] = if k == mini_fat_sectors - 1 { end_of_chain } else { u32(next + k + 1) }
	}
	next += mini_fat_sectors
	// mini stream container
	if mini_stream_sectors > 0 {
		entries[0].start = u32(next)
		for k in 0 .. mini_stream_sectors {
			fat[next + k] = if k == mini_stream_sectors - 1 {
				end_of_chain
			} else {
				u32(next + k + 1)
			}
		}
		next += mini_stream_sectors
	}
	// regular streams
	for i in big {
		n := (entries[i].data.len + ssz - 1) / ssz
		entries[i].start = u32(next)
		for k in 0 .. n {
			fat[next + k] = if k == n - 1 { end_of_chain } else { u32(next + k + 1) }
		}
		next += n
	}
	// FAT sectors then DIFAT sectors describe themselves
	first_fat := next
	for k in 0 .. n_fat {
		fat[next + k] = fat_sect
	}
	next += n_fat
	first_difat_sector := next
	for k in 0 .. n_difat {
		fat[next + k] = difat_sect
	}
	next += n_difat
	_ = total
	// ---- header
	mut out := []u8{cap: (next + 1) * ssz}
	out << sig
	for _ in 0 .. 16 {
		out << u8(0)
	}
	put16(mut out, 0x3e) // minor version
	put16(mut out, 3) // major version
	put16(mut out, 0xfffe)
	put16(mut out, 9) // sector shift
	put16(mut out, 6) // mini sector shift
	for _ in 0 .. 6 {
		out << u8(0)
	}
	put32(mut out, 0) // number of directory sectors (0 for v3)
	put32(mut out, u32(n_fat))
	put32(mut out, first_dir)
	put32(mut out, 0) // transaction signature
	put32(mut out, u32(mini_cutoff))
	put32(mut out, first_mini_fat)
	put32(mut out, u32(mini_fat_sectors))
	put32(mut out, if n_difat > 0 { u32(first_difat_sector) } else { end_of_chain })
	put32(mut out, u32(n_difat))
	for i in 0 .. 109 {
		put32(mut out, if i < n_fat { u32(first_fat + i) } else { free_sect })
	}
	// ---- sectors in plan order
	mut dir_bytes := []u8{}
	for e in entries {
		mut rec := []u8{len: 128}
		runes := e.name.runes()
		for i, r in runes {
			rec[i * 2] = u8(int(r) & 0xff)
			rec[i * 2 + 1] = u8((int(r) >> 8) & 0xff)
		}
		nl := (runes.len + 1) * 2
		rec[64] = u8(nl & 0xff)
		rec[65] = u8(nl >> 8)
		rec[66] = e.typ
		rec[67] = e.color
		set32(mut rec, 68, e.left)
		set32(mut rec, 72, e.right)
		set32(mut rec, 76, e.child)
		set32(mut rec, 116, if e.typ == 1 { u32(0) } else { e.start })
		set32(mut rec, 120, u32(e.size & 0xffffffff))
		set32(mut rec, 124, u32(e.size >> 32))
		dir_bytes << rec
	}
	for dir_bytes.len % ssz != 0 {
		// unused directory slots must be marked "no stream"
		mut rec := []u8{len: 128}
		set32(mut rec, 68, no_stream)
		set32(mut rec, 72, no_stream)
		set32(mut rec, 76, no_stream)
		dir_bytes << rec
	}
	out << dir_bytes
	mut mf := []u8{}
	for v in mini_fat {
		put32(mut mf, v)
	}
	for mf.len % ssz != 0 {
		put32(mut mf, free_sect)
	}
	out << mf
	out << mini_stream
	for out.len % ssz != 0 {
		out << u8(0)
	}
	for i in big {
		out << entries[i].data
		for out.len % ssz != 0 {
			out << u8(0)
		}
	}
	for v in fat {
		put32(mut out, v)
	}
	// DIFAT sectors: FAT sector ids beyond the 109 stored in the header
	mut fi := 109
	for k in 0 .. n_difat {
		for _ in 0 .. 127 {
			put32(mut out, if fi < n_fat { u32(first_fat + fi) } else { free_sect })
			fi++
		}
		put32(mut out,
			if k == n_difat - 1 { end_of_chain } else { u32(first_difat_sector + k + 1) })
	}
	return out
}

fn set32(mut b []u8, o int, v u32) {
	b[o] = u8(v & 0xff)
	b[o + 1] = u8((v >> 8) & 0xff)
	b[o + 2] = u8((v >> 16) & 0xff)
	b[o + 3] = u8(v >> 24)
}
