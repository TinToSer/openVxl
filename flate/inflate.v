// Package flate is a dependency-free, pure V implementation of RFC 1951
// (DEFLATE).  It provides a fast table driven decoder (`inflate`) and an
// LZ77 + dynamic Huffman encoder (`deflate`).  It is the compression layer
// underneath openvxl's ZIP/OOXML container support.
module flate

const max_bits = 15
const fast_bits = 10
const fast_mask = (1 << fast_bits) - 1

const len_base = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67,
	83, 99, 115, 131, 163, 195, 227, 258]
const len_extra = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5,
	5, 5, 0]
const dist_base = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
	1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
const dist_extra = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11,
	11, 12, 12, 13, 13]
const clen_order = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

// Huffman is a canonical Huffman decoding table.  `fast` resolves every code of
// up to `fast_bits` bits with a single lookup; longer codes fall back to a
// canonical bit-by-bit walk over `count`/`sym`.
struct Huffman {
mut:
	fast  []u16
	count [16]int
	sym   []u16
}

fn reverse_bits(code int, n int) int {
	mut c := code
	mut r := 0
	for _ in 0 .. n {
		r = r * 2 + (c & 1)
		c >>= 1
	}
	return r
}

fn build_huffman(lengths []u8) !Huffman {
	mut h := Huffman{
		fast: []u16{len: 1 << fast_bits}
		sym:  []u16{len: lengths.len}
	}
	for l in lengths {
		h.count[int(l)]++
	}
	h.count[0] = 0
	// check for an over-subscribed set of lengths
	mut left := 1
	for l in 1 .. max_bits + 1 {
		left <<= 1
		left -= h.count[l]
		if left < 0 {
			return error('flate: over-subscribed huffman code')
		}
	}
	mut offs := [16]int{}
	for l in 1 .. max_bits {
		offs[l + 1] = offs[l] + h.count[l]
	}
	mut next_code := [16]int{}
	mut code := 0
	for l in 1 .. max_bits + 1 {
		code = (code + h.count[l - 1]) * 2
		next_code[l] = code
	}
	for s in 0 .. lengths.len {
		l := int(lengths[s])
		if l == 0 {
			continue
		}
		h.sym[offs[l]] = u16(s)
		offs[l]++
		c := next_code[l]
		next_code[l]++
		if l <= fast_bits {
			rev := reverse_bits(c, l)
			entry := u16(s + l * 512)
			mut i := rev
			for i < (1 << fast_bits) {
				h.fast[i] = entry
				i += 1 << l
			}
		}
	}
	return h
}

struct Inflater {
	data []u8
mut:
	pos    int
	bitbuf u64
	bitcnt int
	out    []u8
	limit  int
}

@[inline]
fn (mut f Inflater) refill() {
	for f.bitcnt <= 56 && f.pos < f.data.len {
		f.bitbuf |= u64(f.data[f.pos]) << u32(f.bitcnt)
		f.pos++
		f.bitcnt += 8
	}
}

fn (mut f Inflater) bits(n int) !int {
	if n == 0 {
		return 0
	}
	if f.bitcnt < n {
		f.refill()
		if f.bitcnt < n {
			return error('flate: unexpected end of data')
		}
	}
	v := int(f.bitbuf & ((u64(1) << u32(n)) - 1))
	f.bitbuf >>= u32(n)
	f.bitcnt -= n
	return v
}

// decode reads one symbol using table h.  The caller must have refilled.
@[direct_array_access]
fn (mut f Inflater) decode(h &Huffman) !int {
	f.refill()
	e := int(h.fast[int(f.bitbuf) & fast_mask])
	if e != 0 {
		l := e >> 9
		if l > f.bitcnt {
			return error('flate: unexpected end of data')
		}
		f.bitbuf >>= u32(l)
		f.bitcnt -= l
		return e & 0x1ff
	}
	// slow canonical path
	mut code := 0
	mut first := 0
	mut index := 0
	mut buf := f.bitbuf
	for l in 1 .. max_bits + 1 {
		if l > f.bitcnt {
			return error('flate: unexpected end of data')
		}
		code |= int(buf & 1)
		buf >>= 1
		cnt := h.count[l]
		if code - cnt < first {
			f.bitbuf >>= u32(l)
			f.bitcnt -= l
			return int(h.sym[index + (code - first)])
		}
		index += cnt
		first += cnt
		first <<= 1
		code <<= 1
	}
	return error('flate: invalid huffman code')
}

@[direct_array_access]
fn (mut f Inflater) block(lit &Huffman, dist &Huffman) ! {
	for {
		sym := f.decode(lit)!
		if sym < 256 {
			f.out << u8(sym)
			continue
		}
		if sym == 256 {
			return
		}
		si := sym - 257
		if si >= 29 {
			return error('flate: invalid length symbol')
		}
		length := len_base[si] + f.bits(len_extra[si])!
		ds := f.decode(dist)!
		if ds >= 30 {
			return error('flate: invalid distance symbol')
		}
		distance := dist_base[ds] + f.bits(dist_extra[ds])!
		if distance > f.out.len {
			return error('flate: distance too far back')
		}
		if f.limit > 0 && f.out.len + length > f.limit {
			return error('flate: output exceeds size limit')
		}
		start := f.out.len - distance
		for i in 0 .. length {
			f.out << f.out[start + i]
		}
	}
}

fn fixed_lengths() ([]u8, []u8) {
	mut l := []u8{len: 288}
	for i in 0 .. 144 {
		l[i] = 8
	}
	for i in 144 .. 256 {
		l[i] = 9
	}
	for i in 256 .. 280 {
		l[i] = 7
	}
	for i in 280 .. 288 {
		l[i] = 8
	}
	mut d := []u8{len: 30, init: 5}
	return l, d
}

fn (mut f Inflater) dynamic_block() ! {
	nlen := f.bits(5)! + 257
	ndist := f.bits(5)! + 1
	ncode := f.bits(4)! + 4
	if nlen > 286 || ndist > 30 {
		return error('flate: bad dynamic block counts')
	}
	mut cl := []u8{len: 19}
	for i in 0 .. ncode {
		cl[clen_order[i]] = u8(f.bits(3)!)
	}
	ch := build_huffman(cl)!
	mut lens := []u8{len: nlen + ndist}
	mut idx := 0
	for idx < nlen + ndist {
		sym := f.decode(&ch)!
		if sym < 16 {
			lens[idx] = u8(sym)
			idx++
			continue
		}
		mut prev := u8(0)
		mut rep := 0
		if sym == 16 {
			if idx == 0 {
				return error('flate: repeat with no previous length')
			}
			prev = lens[idx - 1]
			rep = 3 + f.bits(2)!
		} else if sym == 17 {
			rep = 3 + f.bits(3)!
		} else {
			rep = 11 + f.bits(7)!
		}
		if idx + rep > nlen + ndist {
			return error('flate: code length repeat overflow')
		}
		for _ in 0 .. rep {
			lens[idx] = prev
			idx++
		}
	}
	if lens[256] == 0 {
		return error('flate: missing end-of-block code')
	}
	lh := build_huffman(lens[..nlen])!
	dh := build_huffman(lens[nlen..])!
	f.block(&lh, &dh)!
}

fn (mut f Inflater) stored_block() ! {
	// discard bits up to the next byte boundary
	drop := f.bitcnt % 8
	f.bitbuf >>= u32(drop)
	f.bitcnt -= drop
	// whole bytes still sitting in the bit buffer go back to the stream
	for f.bitcnt >= 8 {
		f.pos--
		f.bitcnt -= 8
	}
	f.bitbuf = 0
	f.bitcnt = 0
	if f.pos + 4 > f.data.len {
		return error('flate: truncated stored block header')
	}
	n := int(f.data[f.pos]) + int(f.data[f.pos + 1]) * 256
	nn := int(f.data[f.pos + 2]) + int(f.data[f.pos + 3]) * 256
	if n != (~nn & 0xffff) {
		return error('flate: stored block length mismatch')
	}
	f.pos += 4
	if f.pos + n > f.data.len {
		return error('flate: truncated stored block')
	}
	if f.limit > 0 && f.out.len + n > f.limit {
		return error('flate: output exceeds size limit')
	}
	f.out << f.data[f.pos..f.pos + n]
	f.pos += n
}

// inflate decompresses a raw DEFLATE stream (RFC 1951).
pub fn inflate(data []u8) ![]u8 {
	return inflate_opt(data, 0, 0)!
}

// inflate_opt decompresses a raw DEFLATE stream.  `size_hint` pre-allocates
// the output buffer, `max_size` (when > 0) caps the decompressed size so a
// hostile archive cannot exhaust memory.
pub fn inflate_opt(data []u8, size_hint int, max_size int) ![]u8 {
	mut f := Inflater{
		data:  data
		out:   []u8{cap: if size_hint > 0 { size_hint } else { data.len * 3 }}
		limit: max_size
	}
	for {
		last := f.bits(1)!
		typ := f.bits(2)!
		match typ {
			0 {
				f.stored_block()!
			}
			1 {
				ll, dl := fixed_lengths()
				lh := build_huffman(ll)!
				dh := build_huffman(dl)!
				f.block(&lh, &dh)!
			}
			2 {
				f.dynamic_block()!
			}
			else {
				return error('flate: invalid block type')
			}
		}

		if last == 1 {
			break
		}
	}
	return f.out
}
