module openvxl

import strings
import openvxl.xml

// ---------------------------------------------------------------- _xHHHH_ escapes

fn is_hex4(s string, at int) bool {
	if at + 4 > s.len {
		return false
	}
	for i in 0 .. 4 {
		c := s[at + i]
		if !((c >= `0` && c <= `9`) || (c >= `a` && c <= `f`) || (c >= `A` && c <= `F`)) {
			return false
		}
	}
	return true
}

// protect_x_escapes makes literal text that looks like an `_xHHHH_` escape
// survive a round trip by escaping its leading underscore as `_x005F_`.
fn protect_x_escapes(s string) string {
	if !s.contains('_x') {
		return s
	}
	mut sb := strings.new_builder(s.len + 8)
	mut i := 0
	for i < s.len {
		if s[i] == `_` && i + 6 < s.len && s[i + 1] == `x` && is_hex4(s, i + 2) && s[i + 6] == `_` {
			sb.write_string('_x005F_')
			i++
			continue
		}
		sb.write_u8(s[i])
		i++
	}
	return sb.str()
}

// decode_x_escapes turns `_xHHHH_` sequences (and surrogate pairs) into characters.
fn decode_x_escapes(s string) string {
	if !s.contains('_x') {
		return s
	}
	mut sb := strings.new_builder(s.len)
	mut i := 0
	for i < s.len {
		if s[i] == `_` && i + 6 < s.len && s[i + 1] == `x` && is_hex4(s, i + 2) && s[i + 6] == `_` {
			mut cp := int(hex_u16(s, i + 2))
			mut adv := 7
			if cp >= 0xd800 && cp <= 0xdbff && i + 13 < s.len && s[i + 7] == `_` && s[i + 8] == `x`
				&& is_hex4(s, i + 9) && s[i + 13] == `_` {
				lo := int(hex_u16(s, i + 9))
				if lo >= 0xdc00 && lo <= 0xdfff {
					cp = 0x10000 + ((cp - 0xd800) * 1024) + (lo - 0xdc00)
					adv = 14
				}
			}
			if cp != 0 && !(cp >= 0xd800 && cp <= 0xdfff) {
				sb.write_rune(rune(cp))
			}
			i += adv
			continue
		}
		sb.write_u8(s[i])
		i++
	}
	return sb.str()
}

fn hex_u16(s string, at int) u16 {
	mut v := u16(0)
	for i in 0 .. 4 {
		c := s[at + i]
		d := if c >= `0` && c <= `9` {
			u16(c - `0`)
		} else if c >= `a` && c <= `f` {
			u16(c - `a`) + 10
		} else {
			u16(c - `A`) + 10
		}
		v = v * 16 + d
	}
	return v
}

// escape_cell_text prepares text for a <t> element.
fn escape_cell_text(s string) string {
	return xml.escape_text(protect_x_escapes(s))
}

fn needs_preserve(s string) bool {
	if s.len == 0 {
		return false
	}
	return s[0] == ` ` || s[s.len - 1] == ` ` || s.contains('\n') || s.contains('\t')
		|| s.contains('  ')
}

fn write_t(mut sb strings.Builder, text string) {
	if needs_preserve(text) {
		sb.write_string('<t xml:space="preserve">')
	} else {
		sb.write_string('<t>')
	}
	sb.write_string(escape_cell_text(text))
	sb.write_string('</t>')
}

// ---------------------------------------------------------------- shared strings

struct SharedStrings {
mut:
	items []string // serialised <si>…</si> bodies
	index map[string]int
	total int
}

fn (mut s SharedStrings) add(text string) int {
	s.total++
	key := 's' + text
	if i := s.index[key] {
		return i
	}
	mut sb := strings.new_builder(text.len + 16)
	sb.write_string('<si>')
	write_t(mut sb, text)
	sb.write_string('</si>')
	s.items << sb.str()
	s.index[key] = s.items.len - 1
	return s.items.len - 1
}

fn write_rich_run(mut sb strings.Builder, r RichRun) {
	sb.write_string('<r>')
	if r.has_font {
		mut w := xml.new_writer()
		write_run_props(mut w, r.font)
		sb.write_string(w.str())
	}
	write_t(mut sb, r.text)
	sb.write_string('</r>')
}

// write_run_props writes <rPr> (note: different child order than <font>).
fn write_run_props(mut w xml.Writer, f Font) {
	w.start('rPr')
	if f.name != '' {
		w.empty('rFont', 'val', f.name)
	}
	if f.charset > 0 {
		w.empty('charset', 'val', '${f.charset}')
	}
	if f.family > 0 {
		w.empty('family', 'val', '${f.family}')
	}
	if f.bold {
		w.empty('b')
	}
	if f.italic {
		w.empty('i')
	}
	if f.strike {
		w.empty('strike')
	}
	if f.outline {
		w.empty('outline')
	}
	if f.shadow {
		w.empty('shadow')
	}
	if f.condense {
		w.empty('condense')
	}
	if f.extend {
		w.empty('extend')
	}
	write_color(mut w, 'color', f.color)
	if f.size > 0 {
		w.empty('sz', 'val', num_to_str(f.size))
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
	if f.scheme != '' {
		w.empty('scheme', 'val', f.scheme)
	}
	w.end()
}

fn (mut s SharedStrings) add_rich(r RichText) int {
	s.total++
	mut sb := strings.new_builder(64)
	sb.write_string('<si>')
	for run in r.runs {
		write_rich_run(mut sb, run)
	}
	sb.write_string('</si>')
	key := 'r' + sb.str()
	if i := s.index[key] {
		return i
	}
	s.items << key[1..]
	s.index[key] = s.items.len - 1
	return s.items.len - 1
}

fn (s &SharedStrings) to_xml() string {
	mut sb := strings.new_builder(s.items.len * 32 + 128)
	sb.write_string('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n')
	sb.write_string('<sst xmlns="${ns_main}" count="${s.total}" uniqueCount="${s.items.len}">')
	for it in s.items {
		sb.write_string(it)
	}
	sb.write_string('</sst>')
	return sb.str()
}

// ---------------------------------------------------------------- content types & rels

struct ContentTypes {
mut:
	defaults  map[string]string
	overrides map[string]string
}

fn new_content_types() ContentTypes {
	mut ct := ContentTypes{}
	ct.defaults['rels'] = ct_rels
	ct.defaults['xml'] = ct_xml
	return ct
}

fn (mut ct ContentTypes) add_override(part string, content_type string) {
	ct.overrides['/' + part.trim_left('/')] = content_type
}

fn (mut ct ContentTypes) add_default(ext string, content_type string) {
	ct.defaults[ext.to_lower()] = content_type
}

fn (ct &ContentTypes) to_xml() string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('Types', 'xmlns', ns_ct)
	mut dk := ct.defaults.keys()
	dk.sort()
	for k in dk {
		w.empty('Default', 'Extension', k, 'ContentType', ct.defaults[k])
	}
	mut ok := ct.overrides.keys()
	ok.sort()
	for k in ok {
		w.empty('Override', 'PartName', k, 'ContentType', ct.overrides[k])
	}
	return w.str()
}

fn image_content_type(ext string) string {
	return match ext.to_lower() {
		'png' { 'image/png' }
		'jpg', 'jpeg' { 'image/jpeg' }
		'gif' { 'image/gif' }
		'bmp' { 'image/bmp' }
		'tif', 'tiff' { 'image/tiff' }
		'svg' { 'image/svg+xml' }
		'emf' { 'image/x-emf' }
		'wmf' { 'image/x-wmf' }
		'ico' { 'image/x-icon' }
		'webp' { 'image/webp' }
		else { 'application/octet-stream' }
	}
}

// rels_xml serialises a relationship list.
fn rels_xml(rels []RawRel, base_part string) string {
	mut w := xml.new_writer()
	w.declaration()
	w.start('Relationships', 'xmlns', ns_rels)
	for r in rels {
		target := if r.external || r.part == '' {
			r.target
		} else {
			relative_target(base_part, r.part)
		}
		if r.external {
			w.empty('Relationship', 'Id', r.id, 'Type', r.typ, 'Target', target, 'TargetMode',
				'External')
		} else {
			w.empty('Relationship', 'Id', r.id, 'Type', r.typ, 'Target', target)
		}
	}
	return w.str()
}

// relative_target computes the Target of a relationship from the part that owns it.
fn relative_target(from_part string, to_part string) string {
	from_dir := from_part.all_before_last('/')
	from_parts := if from_part.contains('/') { from_dir.split('/') } else { []string{} }
	to_parts := to_part.split('/')
	mut common := 0
	for common < from_parts.len && common < to_parts.len - 1
		&& from_parts[common] == to_parts[common] {
		common++
	}
	mut out := []string{}
	for _ in common .. from_parts.len {
		out << '..'
	}
	for i in common .. to_parts.len {
		out << to_parts[i]
	}
	return out.join('/')
}

// resolve_target resolves a relationship Target against its owner part.
fn resolve_target(owner_part string, target string) string {
	if target.starts_with('/') {
		return target[1..]
	}
	mut parts := if owner_part.contains('/') {
		owner_part.all_before_last('/').split('/')
	} else {
		[]string{}
	}
	for seg in target.split('/') {
		if seg == '..' {
			if parts.len > 0 {
				parts.delete_last()
			}
		} else if seg != '.' && seg != '' {
			parts << seg
		}
	}
	return parts.join('/')
}

// rels_part_name returns the name of the .rels part belonging to a part.
fn rels_part_name(part string) string {
	if part.contains('/') {
		return part.all_before_last('/') + '/_rels/' + part.all_after_last('/') + '.rels'
	}
	return '_rels/' + part + '.rels'
}

// next_rid returns an unused relationship id for a list.
fn next_rid(rels []RawRel) string {
	mut used := map[string]bool{}
	for r in rels {
		used[r.id] = true
	}
	mut n := 1
	for 'rId${n}' in used {
		n++
	}
	return 'rId${n}'
}

// PartNamer hands out collision-free part names.
struct PartNamer {
mut:
	used map[string]bool
}

fn (mut p PartNamer) reserve(name string) {
	p.used[name] = true
}

fn (mut p PartNamer) next(dir string, base string, ext string) string {
	mut n := 1
	for {
		name := '${dir}/${base}${n}.${ext}'
		if name !in p.used {
			p.used[name] = true
			return name
		}
		n++
	}
	return ''
}
