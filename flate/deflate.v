module flate

const window_size = 32768
const wmask = window_size - 1
const hash_bits = 15
const hash_size = 1 << hash_bits
const min_match = 3
const max_match = 258
const block_tokens = 1 << 15

struct LevelConfig {
	good  int
	lazy  int
	nice  int
	chain int
	slow  bool
}

// mirrors zlib's configuration_table
const level_table = [
	LevelConfig{0, 0, 0, 0, false},
	LevelConfig{4, 4, 8, 4, false},
	LevelConfig{4, 5, 16, 8, false},
	LevelConfig{4, 6, 32, 32, false},
	LevelConfig{4, 4, 16, 16, true},
	LevelConfig{8, 16, 32, 32, true},
	LevelConfig{8, 16, 128, 128, true},
	LevelConfig{8, 32, 128, 256, true},
	LevelConfig{32, 128, 258, 1024, true},
	LevelConfig{32, 258, 258, 4096, true},
]

struct BitWriter {
mut:
	out    []u8
	bitbuf u64
	bitcnt int
}

@[inline]
fn (mut w BitWriter) put(v int, n int) {
	w.bitbuf |= u64(v) << u32(w.bitcnt)
	w.bitcnt += n
	for w.bitcnt >= 8 {
		w.out << u8(w.bitbuf & 0xff)
		w.bitbuf >>= 8
		w.bitcnt -= 8
	}
}

fn (mut w BitWriter) align() {
	if w.bitcnt > 0 {
		w.out << u8(w.bitbuf & 0xff)
		w.bitbuf = 0
		w.bitcnt = 0
	}
}

// Code is a canonical huffman code in "write order" (already bit reversed).
struct Code {
mut:
	lens  []u8
	codes []int
}

fn make_code(lens []u8) Code {
	mut count := [16]int{}
	for l in lens {
		count[int(l)]++
	}
	count[0] = 0
	mut next := [16]int{}
	mut c := 0
	for b in 1 .. max_bits + 1 {
		c = (c + count[b - 1]) * 2
		next[b] = c
	}
	mut codes := []int{len: lens.len}
	for s in 0 .. lens.len {
		l := int(lens[s])
		if l != 0 {
			codes[s] = reverse_bits(next[l], l)
			next[l]++
		}
	}
	return Code{
		lens:  lens
		codes: codes
	}
}

// huff_lengths builds length-limited huffman code lengths from frequencies.
fn huff_lengths(freq []int, limit int) []u8 {
	n := freq.len
	mut lens := []u8{len: n}
	mut keys := []i64{}
	for i in 0 .. n {
		if freq[i] > 0 {
			keys << (i64(freq[i]) * 4096 + i64(i))
		}
	}
	m := keys.len
	if m == 0 {
		return lens
	}
	if m == 1 {
		lens[int(keys[0] & 0xfff)] = 1
		return lens
	}
	keys.sort()
	mut weight := []i64{len: 2 * m - 1}
	mut parent := []int{len: 2 * m - 1}
	for i in 0 .. m {
		weight[i] = keys[i] >> 12
	}
	mut li := 0
	mut ii := m
	mut next_internal := m
	for _ in 0 .. m - 1 {
		mut picked := [0, 0]
		for k in 0 .. 2 {
			if li < m && (ii >= next_internal || weight[li] <= weight[ii]) {
				picked[k] = li
				li++
			} else {
				picked[k] = ii
				ii++
			}
		}
		weight[next_internal] = weight[picked[0]] + weight[picked[1]]
		parent[picked[0]] = next_internal
		parent[picked[1]] = next_internal
		next_internal++
	}
	mut depth := []int{len: 2 * m - 1}
	for node := 2 * m - 3; node >= 0; node-- {
		depth[node] = depth[parent[node]] + 1
	}
	mut bl_count := []int{len: limit + 2}
	mut overflow := 0
	for i in 0 .. m {
		mut d := depth[i]
		if d > limit {
			d = limit
			overflow++
		}
		bl_count[d]++
	}
	for overflow > 0 {
		mut bits := limit - 1
		for bl_count[bits] == 0 {
			bits--
		}
		bl_count[bits]--
		bl_count[bits + 1] += 2
		bl_count[limit]--
		overflow -= 2
	}
	// least frequent symbols (sorted first) receive the longest codes
	mut idx := 0
	for bits := limit; bits >= 1; bits-- {
		for _ in 0 .. bl_count[bits] {
			lens[int(keys[idx] & 0xfff)] = u8(bits)
			idx++
		}
	}
	return lens
}

// token layout: literal = byte value; match = 1<<31 | (len-3)<<16 | (dist-1)
const match_flag = u32(1) << 31

fn length_symbol(length int) (int, int, int) {
	// returns symbol index (0..28), extra bit count, extra value
	mut i := 28
	for length < len_base[i] {
		i--
	}
	return i, len_extra[i], length - len_base[i]
}

fn dist_symbol(dist int) (int, int, int) {
	mut i := 29
	for dist < dist_base[i] {
		i--
	}
	return i, dist_extra[i], dist - dist_base[i]
}

// Compressor is an incremental DEFLATE encoder: feed it chunks with write()
// and collect the compressed bytes it returns; call finish() at the end.
// Memory use is bounded by the 32 KiB window plus the current block.
pub struct Compressor {
	cfg LevelConfig
mut:
	w               BitWriter
	data            []u8 // sliding buffer; data[0] is absolute position `base`
	base            int
	head            []int
	prev            []int
	tokens          []u32
	block_start     int // absolute position where the current block's raw bytes begin
	raw_end         int // absolute end of the bytes covered by tokens
	proc            int // absolute position of the next byte the matcher will examine
	match_available bool
	prev_len        int = 2
	prev_dist       int
	level           int
	finished        bool
}

// new_compressor creates a streaming encoder.  level 0 stores, 1..9 compress.
pub fn new_compressor(level int) Compressor {
	lvl := if level < 0 {
		6
	} else if level > 9 {
		9
	} else {
		level
	}
	mut c := Compressor{
		cfg:   level_table[lvl]
		level: lvl
	}
	if lvl > 0 {
		c.head = []int{len: hash_size}
		c.prev = []int{len: window_size}
	}
	return c
}

@[inline]
fn (d &Compressor) hash3(pos int) int {
	i := pos - d.base
	v := (u32(d.data[i]) << 16) | (u32(d.data[i + 1]) << 8) | u32(d.data[i + 2])
	return int((v * u32(2654435761)) >> u32(32 - hash_bits))
}

@[inline]
fn (mut d Compressor) insert(pos int) int {
	if pos + 2 >= d.base + d.data.len {
		return 0
	}
	h := d.hash3(pos)
	cand := d.head[h]
	d.prev[pos & wmask] = cand
	d.head[h] = pos + 1
	return cand
}

@[direct_array_access]
fn (d &Compressor) longest_match(pos int, cand_in int, prev_len int) (int, int) {
	mut best_len := prev_len
	mut best_dist := 0
	mut chain := d.cfg.chain
	if prev_len >= d.cfg.good {
		chain >>= 2
	}
	avail := d.base + d.data.len - pos
	max_len := if avail < max_match { avail } else { max_match }
	if max_len < min_match {
		return 0, 0
	}
	pi := pos - d.base
	mut cand := cand_in
	for cand != 0 && chain > 0 {
		cpos := cand - 1
		dist := pos - cpos
		if dist <= 0 || dist > window_size {
			break
		}
		ci := cpos - d.base
		if ci < 0 {
			break
		}
		if best_len < max_len && d.data[ci + best_len] == d.data[pi + best_len] {
			mut l := 0
			for l < max_len && d.data[ci + l] == d.data[pi + l] {
				l++
			}
			if l > best_len {
				best_len = l
				best_dist = dist
				if l >= d.cfg.nice || l >= max_len {
					break
				}
			}
		}
		next := d.prev[cpos & wmask]
		if next == 0 || next - 1 >= cpos {
			break
		}
		cand = next
		chain--
	}
	if best_dist == 0 {
		return 0, 0
	}
	return best_len, best_dist
}

fn (mut d Compressor) emit_literal(pos int) {
	d.tokens << u32(d.data[pos - d.base])
	d.raw_end = pos + 1
	if d.tokens.len >= block_tokens {
		d.flush_block(false)
	}
}

fn (mut d Compressor) emit_match(pos int, length int, dist int) {
	d.tokens << (match_flag | (u32(length - min_match) << 16) | u32(dist - 1))
	d.raw_end = pos + length
	if d.tokens.len >= block_tokens {
		d.flush_block(false)
	}
}

fn (mut d Compressor) write_stored(final bool) {
	mut start := d.block_start
	end := d.raw_end
	if start == end {
		// empty stored block (only used for an empty final block)
		d.w.put(if final { 1 } else { 0 }, 1)
		d.w.put(0, 2)
		d.w.align()
		d.w.out << [u8(0), 0, 0xff, 0xff]
		return
	}
	for start < end {
		mut n := end - start
		if n > 65535 {
			n = 65535
		}
		is_last := final && start + n == end
		d.w.put(if is_last { 1 } else { 0 }, 1)
		d.w.put(0, 2)
		d.w.align()
		d.w.out << u8(n & 0xff)
		d.w.out << u8(n >> 8)
		d.w.out << u8(~n & 0xff)
		d.w.out << u8((~n >> 8) & 0xff)
		d.w.out << d.data[start - d.base..start - d.base + n]
		start += n
	}
}

fn fixed_codes() (Code, Code) {
	ll, dl := fixed_lengths()
	return make_code(ll), make_code(dl)
}

fn (mut d Compressor) flush_block(final bool) {
	if d.tokens.len == 0 && !final {
		return
	}
	// symbol frequencies
	mut lf := []int{len: 286}
	mut df := []int{len: 30}
	mut extra_bits := 0
	for t in d.tokens {
		if t & match_flag == 0 {
			lf[int(t)]++
		} else {
			length := int((t >> 16) & 0xff) + min_match
			dist := int(t & 0xffff) + 1
			ls, le, _ := length_symbol(length)
			ds, de, _ := dist_symbol(dist)
			lf[257 + ls]++
			df[ds]++
			extra_bits += le + de
		}
	}
	lf[256] = 1
	raw_len := d.raw_end - d.block_start

	// ---- fixed cost
	fl, fd := fixed_codes()
	mut fixed_cost := 3 + extra_bits
	for i in 0 .. 286 {
		fixed_cost += lf[i] * int(fl.lens[i])
	}
	for i in 0 .. 30 {
		fixed_cost += df[i] * int(fd.lens[i])
	}

	// ---- dynamic cost
	lens_l := huff_lengths(lf, max_bits)
	mut df2 := df.clone()
	mut any_dist := false
	for x in df2 {
		if x > 0 {
			any_dist = true
			break
		}
	}
	if !any_dist {
		df2[0] = 1
	}
	lens_d := huff_lengths(df2, max_bits)
	mut hlit := 286
	for hlit > 257 && lens_l[hlit - 1] == 0 {
		hlit--
	}
	mut hdist := 30
	for hdist > 1 && lens_d[hdist - 1] == 0 {
		hdist--
	}
	mut all := []u8{cap: hlit + hdist}
	all << lens_l[..hlit]
	all << lens_d[..hdist]
	// run-length encode the code lengths: pairs of (symbol, extra value)
	mut rle_sym := []int{}
	mut rle_val := []int{}
	mut i := 0
	for i < all.len {
		l := all[i]
		mut run := 1
		for i + run < all.len && all[i + run] == l {
			run++
		}
		if l == 0 {
			mut r := run
			for r >= 11 {
				t := if r > 138 { 138 } else { r }
				rle_sym << 18
				rle_val << (t - 11)
				r -= t
			}
			if r >= 3 {
				rle_sym << 17
				rle_val << (r - 3)
				r = 0
			}
			for _ in 0 .. r {
				rle_sym << 0
				rle_val << 0
			}
		} else {
			rle_sym << int(l)
			rle_val << 0
			mut r := run - 1
			for r >= 3 {
				t := if r > 6 { 6 } else { r }
				rle_sym << 16
				rle_val << (t - 3)
				r -= t
			}
			for _ in 0 .. r {
				rle_sym << int(l)
				rle_val << 0
			}
		}
		i += run
	}
	mut cf := []int{len: 19}
	for s in rle_sym {
		cf[s]++
	}
	lens_c := huff_lengths(cf, 7)
	mut hclen := 19
	for hclen > 4 && lens_c[clen_order[hclen - 1]] == 0 {
		hclen--
	}
	mut dyn_cost := 3 + 14 + 3 * hclen + extra_bits
	for k in 0 .. rle_sym.len {
		dyn_cost += int(lens_c[rle_sym[k]])
		dyn_cost += match rle_sym[k] {
			16 { 2 }
			17 { 3 }
			18 { 7 }
			else { 0 }
		}
	}
	for s in 0 .. 286 {
		dyn_cost += lf[s] * int(lens_l[s])
	}
	for s in 0 .. 30 {
		dyn_cost += df2[s] * int(lens_d[s])
	}
	stored_cost := 8 * raw_len + 40 * ((raw_len + 65534) / 65535) + 7
	if raw_len > 0 && stored_cost < fixed_cost && stored_cost < dyn_cost {
		d.write_stored(final)
	} else {
		mut lcode := fl
		mut dcode := fd
		if dyn_cost < fixed_cost {
			lcode = make_code(lens_l)
			dcode = make_code(lens_d)
			d.w.put(if final { 1 } else { 0 }, 1)
			d.w.put(2, 2)
			d.w.put(hlit - 257, 5)
			d.w.put(hdist - 1, 5)
			d.w.put(hclen - 4, 4)
			for k in 0 .. hclen {
				d.w.put(int(lens_c[clen_order[k]]), 3)
			}
			ccode := make_code(lens_c)
			for k in 0 .. rle_sym.len {
				s := rle_sym[k]
				d.w.put(ccode.codes[s], int(ccode.lens[s]))
				match s {
					16 { d.w.put(rle_val[k], 2) }
					17 { d.w.put(rle_val[k], 3) }
					18 { d.w.put(rle_val[k], 7) }
					else {}
				}
			}
		} else {
			d.w.put(if final { 1 } else { 0 }, 1)
			d.w.put(1, 2)
		}
		for t in d.tokens {
			if t & match_flag == 0 {
				s := int(t)
				d.w.put(lcode.codes[s], int(lcode.lens[s]))
			} else {
				length := int((t >> 16) & 0xff) + min_match
				dist := int(t & 0xffff) + 1
				ls, le, lv := length_symbol(length)
				ds, de, dv := dist_symbol(dist)
				d.w.put(lcode.codes[257 + ls], int(lcode.lens[257 + ls]))
				if le > 0 {
					d.w.put(lv, le)
				}
				d.w.put(dcode.codes[ds], int(dcode.lens[ds]))
				if de > 0 {
					d.w.put(dv, de)
				}
			}
		}
		d.w.put(lcode.codes[256], int(lcode.lens[256]))
	}
	d.tokens.clear()
	d.block_start = d.raw_end
}

// process runs the matcher over the buffered input.  Unless `final`, it stops
// early enough to always have a full match length of look-ahead.
fn (mut d Compressor) process(final bool) {
	end := d.base + d.data.len
	limit := if final { end } else { end - (max_match + min_match + 1) }
	if limit <= d.proc {
		if final {
			d.finish_lazy()
		}
		return
	}
	if d.cfg.slow {
		d.run_lazy(limit)
	} else {
		d.run_greedy(limit)
	}
	if final {
		d.finish_lazy()
	}
}

fn (mut d Compressor) run_greedy(limit int) {
	mut pos := d.proc
	for pos < limit {
		cand := d.insert(pos)
		mut l := 0
		mut dist := 0
		if cand != 0 {
			l, dist = d.longest_match(pos, cand, min_match - 1)
		}
		if l >= min_match {
			d.emit_match(pos, l, dist)
			end := pos + l
			if l <= d.cfg.lazy {
				for p := pos + 1; p < end; p++ {
					d.insert(p)
				}
			}
			pos = end
		} else {
			d.emit_literal(pos)
			pos++
		}
	}
	d.proc = pos
}

fn (mut d Compressor) run_lazy(limit int) {
	mut pos := d.proc
	for pos < limit {
		mut cur_len := min_match - 1
		mut cur_dist := 0
		cand := d.insert(pos)
		if cand != 0 && d.prev_len < d.cfg.lazy {
			l, dist := d.longest_match(pos, cand, d.prev_len)
			if l >= min_match {
				cur_len = l
				cur_dist = dist
				if cur_len == min_match && cur_dist > 4096 {
					cur_len = min_match - 1
				}
			}
		}
		if d.prev_len >= min_match && cur_len <= d.prev_len {
			d.emit_match(pos - 1, d.prev_len, d.prev_dist)
			end := pos - 1 + d.prev_len
			for p := pos + 1; p < end; p++ {
				d.insert(p)
			}
			pos = end
			d.match_available = false
			d.prev_len = min_match - 1
			continue
		}
		if d.match_available {
			d.emit_literal(pos - 1)
		}
		d.match_available = true
		d.prev_len = cur_len
		d.prev_dist = cur_dist
		pos++
	}
	d.proc = pos
}

// finish_lazy flushes the literal a lazy match was still holding back.
fn (mut d Compressor) finish_lazy() {
	if d.match_available {
		d.emit_literal(d.base + d.data.len - 1)
		d.match_available = false
	}
}

// trim drops buffered bytes that can no longer be referenced.
fn (mut d Compressor) trim() {
	mut keep_from := d.proc - window_size
	if d.block_start < keep_from {
		keep_from = d.block_start
	}
	if keep_from - d.base < (1 << 20) {
		return
	}
	cut := keep_from - d.base
	d.data = d.data[cut..].clone()
	d.base += cut
}

// drain returns the compressed bytes produced so far.
fn (mut d Compressor) drain() []u8 {
	out := d.w.out.clone()
	d.w.out.clear()
	return out
}

// write feeds more input and returns whatever compressed output is ready.
pub fn (mut c Compressor) write(chunk []u8) []u8 {
	if c.finished || chunk.len == 0 {
		return []u8{}
	}
	if c.level == 0 {
		c.write_raw_stored(chunk)
		return c.drain()
	}
	c.data << chunk
	c.process(false)
	c.trim()
	return c.drain()
}

fn (mut d Compressor) write_raw_stored(chunk []u8) {
	mut start := 0
	for start < chunk.len {
		mut n := chunk.len - start
		if n > 65535 {
			n = 65535
		}
		d.w.put(0, 1)
		d.w.put(0, 2)
		d.w.align()
		d.w.out << u8(n & 0xff)
		d.w.out << u8(n >> 8)
		d.w.out << u8(~n & 0xff)
		d.w.out << u8((~n >> 8) & 0xff)
		d.w.out << chunk[start..start + n]
		start += n
	}
}

// sync ends the current block and byte-aligns the output with an empty stored
// block, without marking the stream final.  Everything produced so far can then
// be followed by an independently compressed (final) stream; more data may also
// be written afterwards.
pub fn (mut c Compressor) sync() []u8 {
	if c.finished {
		return []u8{}
	}
	if c.level > 0 {
		c.process(true)
		c.flush_block(false)
	}
	c.w.put(0, 1)
	c.w.put(0, 2)
	c.w.align()
	c.w.out << [u8(0), 0, 0xff, 0xff]
	return c.drain()
}

// finish flushes the final block and returns the remaining output.
pub fn (mut c Compressor) finish() []u8 {
	if c.finished {
		return []u8{}
	}
	c.finished = true
	if c.level == 0 {
		// empty final stored block
		c.w.put(1, 1)
		c.w.put(0, 2)
		c.w.align()
		c.w.out << [u8(0), 0, 0xff, 0xff]
		return c.drain()
	}
	c.process(true)
	c.flush_block(true)
	c.w.align()
	return c.drain()
}

// deflate compresses data into a raw RFC 1951 stream.  level is 0 (store)
// to 9 (best); 6 is the usual default.
pub fn deflate(data []u8, level int) []u8 {
	mut c := new_compressor(level)
	mut out := c.write(data)
	out << c.finish()
	return out
}
