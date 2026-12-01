module openvxl

// ImageInfo describes an image detected from its header bytes.
pub struct ImageInfo {
pub:
	ext    string // png, jpeg, gif, bmp, webp, svg, tiff
	width  int
	height int
}

fn be16(b []u8, o int) int {
	return int(b[o]) * 256 + int(b[o + 1])
}

fn be32(b []u8, o int) int {
	return int(b[o]) * 16777216 + int(b[o + 1]) * 65536 + int(b[o + 2]) * 256 + int(b[o + 3])
}

fn le16b(b []u8, o int) int {
	return int(b[o]) + int(b[o + 1]) * 256
}

fn le32b(b []u8, o int) int {
	return int(b[o]) + int(b[o + 1]) * 256 + int(b[o + 2]) * 65536 + int(b[o + 3]) * 16777216
}

// image_info detects the format and pixel size of an image without decoding it.
pub fn image_info(data []u8) !ImageInfo {
	if data.len >= 24 && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4e && data[3] == 0x47 {
		return ImageInfo{'png', be32(data, 16), be32(data, 20)}
	}
	if data.len >= 4 && data[0] == 0xff && data[1] == 0xd8 {
		mut i := 2
		for i + 9 < data.len {
			if data[i] != 0xff {
				i++
				continue
			}
			marker := data[i + 1]
			if marker == 0xff {
				i++
				continue
			}
			// standalone markers carry no length
			if marker == 0xd8 || marker == 0x01 || (marker >= 0xd0 && marker <= 0xd7) {
				i += 2
				continue
			}
			seg_len := be16(data, i + 2)
			// SOF0..SOF15 except DHT(c4), JPG(c8), DAC(cc)
			if marker >= 0xc0 && marker <= 0xcf && marker != 0xc4 && marker != 0xc8
				&& marker != 0xcc {
				return ImageInfo{'jpeg', be16(data, i + 7), be16(data, i + 5)}
			}
			i += 2 + seg_len
		}
		return error('openvxl: could not find the size of this JPEG')
	}
	if data.len >= 10 && data[0] == `G` && data[1] == `I` && data[2] == `F` {
		return ImageInfo{'gif', le16b(data, 6), le16b(data, 8)}
	}
	if data.len >= 26 && data[0] == `B` && data[1] == `M` {
		w := le32b(data, 18)
		mut h := le32b(data, 22)
		if h > 0x7fffffff {
			h = -(h - 0x100000000) // top-down bitmaps store a negative height
		}
		return ImageInfo{'bmp', w, h}
	}
	if data.len >= 30 && data[0] == `R` && data[1] == `I` && data[2] == `F` && data[3] == `F`
		&& data[8] == `W` && data[9] == `E` && data[10] == `B` && data[11] == `P` {
		kind := data[12..16].bytestr()
		if kind == 'VP8 ' && data.len >= 30 {
			return ImageInfo{'webp', le16b(data, 26) & 0x3fff, le16b(data, 28) & 0x3fff}
		}
		if kind == 'VP8L' && data.len >= 25 {
			b0 := int(data[21])
			b1 := int(data[22])
			b2 := int(data[23])
			b3 := int(data[24])
			w := 1 + (b1 & 0x3f) * 256 + b0
			h := 1 + (b3 & 0xf) * 1024 + b2 * 4 + ((b1 & 0xc0) / 64)
			return ImageInfo{'webp', w, h}
		}
		if kind == 'VP8X' && data.len >= 30 {
			w := 1 + int(data[24]) + int(data[25]) * 256 + int(data[26]) * 65536
			h := 1 + int(data[27]) + int(data[28]) * 256 + int(data[29]) * 65536
			return ImageInfo{'webp', w, h}
		}
	}
	if data.len >= 8 && ((data[0] == `I` && data[1] == `I` && data[2] == 42)
		|| (data[0] == `M` && data[1] == `M` && data[3] == 42)) {
		return tiff_info(data)
	}
	// SVG: look for <svg ... width= height= / viewBox=
	head := data[..if data.len > 2048 { 2048 } else { data.len }].bytestr()
	if head.contains('<svg') {
		mut w := 0
		mut h := 0
		i := head.index('<svg') or { 0 }
		tag := head[i..]
		w = svg_dim(tag, 'width')
		h = svg_dim(tag, 'height')
		if w == 0 || h == 0 {
			if vb := svg_attr(tag, 'viewBox') {
				parts := vb.replace(',', ' ').split(' ').filter(it != '')
				if parts.len == 4 {
					w = int(parts[2].f64())
					h = int(parts[3].f64())
				}
			}
		}
		if w == 0 {
			w = 100
		}
		if h == 0 {
			h = 100
		}
		return ImageInfo{'svg', w, h}
	}
	return error('openvxl: unrecognised image format (supported: png, jpeg, gif, bmp, webp, tiff, svg)')
}

fn tiff_info(data []u8) !ImageInfo {
	le := data[0] == `I`
	rd16 := fn [data, le] (o int) int {
		if o + 2 > data.len {
			return 0
		}
		return if le { le16b(data, o) } else { be16(data, o) }
	}
	rd32 := fn [data, le] (o int) int {
		if o + 4 > data.len {
			return 0
		}
		return if le { le32b(data, o) } else { be32(data, o) }
	}
	ifd := rd32(4)
	n := rd16(ifd)
	mut w := 0
	mut h := 0
	for i in 0 .. n {
		e := ifd + 2 + i * 12
		tag := rd16(e)
		typ := rd16(e + 2)
		val := if typ == 3 { rd16(e + 8) } else { rd32(e + 8) }
		if tag == 256 {
			w = val
		} else if tag == 257 {
			h = val
		}
	}
	if w == 0 || h == 0 {
		return error('openvxl: could not read TIFF dimensions')
	}
	return ImageInfo{'tiff', w, h}
}

fn svg_attr(tag string, name string) ?string {
	key := '${name}="'
	i := tag.index(key) or { return none }
	rest := tag[i + key.len..]
	j := rest.index('"') or { return none }
	return rest[..j]
}

fn svg_dim(tag string, name string) int {
	v := svg_attr(tag, name) or { return 0 }
	if v.ends_with('%') {
		return 0
	}
	mut digits := ''
	for c in v {
		if (c >= `0` && c <= `9`) || c == `.` {
			digits += c.ascii_str()
		} else {
			break
		}
	}
	return int(digits.f64())
}
