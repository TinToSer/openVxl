module formula

import math
import strings
import openvxl.numfmt

fn fn_concat(mut ev Evaluator, args []Expr) !Value {
	mut sb := strings.new_builder(32)
	for a in args {
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				if x is FErr {
					return error(x.kind.text())
				}
				sb.write_string(to_text(x))
			}
		} else {
			if v is FErr {
				return error(v.kind.text())
			}
			sb.write_string(to_text(v))
		}
	}
	return sb.str()
}

fn fn_concatenate(mut ev Evaluator, args []Expr) !Value {
	mut sb := strings.new_builder(32)
	for a in args {
		sb.write_string(ev.text(a)!)
	}
	return sb.str()
}

fn fn_textjoin(mut ev Evaluator, args []Expr) !Value {
	delim := ev.text(args[0])!
	ignore_empty := ev.boolean(args[1])!
	mut parts := []string{}
	for a in args[2..] {
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				if x is FErr {
					return error(x.kind.text())
				}
				s := to_text(x)
				if s == '' && ignore_empty {
					continue
				}
				parts << s
			}
		} else {
			if v is FErr {
				return error(v.kind.text())
			}
			s := to_text(v)
			if s == '' && ignore_empty {
				continue
			}
			parts << s
		}
	}
	return parts.join(delim)
}

fn fn_len(mut ev Evaluator, args []Expr) !Value {
	return f64(ev.text(args[0])!.runes().len)
}

fn fn_lenb(mut ev Evaluator, args []Expr) !Value {
	return f64(ev.text(args[0])!.len)
}

fn fn_left(mut ev Evaluator, args []Expr) !Value {
	r := ev.text(args[0])!.runes()
	n := int(ev.opt_num(args, 1, 1)!)
	if n < 0 {
		return error('#VALUE!')
	}
	end := if n > r.len { r.len } else { n }
	return r[..end].string()
}

fn fn_right(mut ev Evaluator, args []Expr) !Value {
	r := ev.text(args[0])!.runes()
	n := int(ev.opt_num(args, 1, 1)!)
	if n < 0 {
		return error('#VALUE!')
	}
	from := if n > r.len { 0 } else { r.len - n }
	return r[from..].string()
}

fn fn_mid(mut ev Evaluator, args []Expr) !Value {
	r := ev.text(args[0])!.runes()
	start := int(ev.num(args[1])!)
	n := int(ev.num(args[2])!)
	if start < 1 || n < 0 {
		return error('#VALUE!')
	}
	if start > r.len {
		return ''
	}
	end := if start - 1 + n > r.len { r.len } else { start - 1 + n }
	return r[start - 1..end].string()
}

fn fn_lower(mut ev Evaluator, args []Expr) !Value {
	return ev.text(args[0])!.to_lower()
}

fn fn_upper(mut ev Evaluator, args []Expr) !Value {
	return ev.text(args[0])!.to_upper()
}

fn fn_proper(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	mut out := strings.new_builder(s.len)
	mut start := true
	for c in s.runes() {
		is_letter := c.str().to_lower() != c.str().to_upper()
		if is_letter {
			out.write_string(if start { c.str().to_upper() } else { c.str().to_lower() })
			start = false
		} else {
			out.write_string(c.str())
			start = true
		}
	}
	return out.str()
}

fn fn_trim(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	parts := s.split(' ').filter(it != '')
	return parts.join(' ')
}

fn fn_clean(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	mut out := []u8{cap: s.len}
	for c in s {
		if c >= 32 || c == 0x80 {
			out << c
		}
	}
	return out.bytestr()
}

fn fn_exact(mut ev Evaluator, args []Expr) !Value {
	return ev.text(args[0])! == ev.text(args[1])!
}

fn fn_rept(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	n := int(ev.num(args[1])!)
	if n < 0 {
		return error('#VALUE!')
	}
	if s.len * n > 32767 {
		return error('#VALUE!')
	}
	return s.repeat(n)
}

fn fn_char(mut ev Evaluator, args []Expr) !Value {
	n := int(ev.num(args[0])!)
	if n < 1 || n > 255 {
		return error('#VALUE!')
	}
	return rune(n).str()
}

fn fn_code(mut ev Evaluator, args []Expr) !Value {
	r := ev.text(args[0])!.runes()
	if r.len == 0 {
		return error('#VALUE!')
	}
	return f64(r[0])
}

fn fn_unichar(mut ev Evaluator, args []Expr) !Value {
	n := int(ev.num(args[0])!)
	if n < 1 || n > 0x10ffff {
		return error('#VALUE!')
	}
	return rune(n).str()
}

fn fn_find(mut ev Evaluator, args []Expr) !Value {
	needle := ev.text(args[0])!.runes()
	hay := ev.text(args[1])!.runes()
	start := int(ev.opt_num(args, 2, 1)!)
	if start < 1 || start > hay.len + 1 {
		return error('#VALUE!')
	}
	if needle.len == 0 {
		return f64(start)
	}
	for i in start - 1 .. hay.len - needle.len + 1 {
		if hay[i..i + needle.len] == needle {
			return f64(i + 1)
		}
	}
	return error('#VALUE!')
}

fn fn_search(mut ev Evaluator, args []Expr) !Value {
	pat := ev.text(args[0])!
	hay := ev.text(args[1])!.runes()
	start := int(ev.opt_num(args, 2, 1)!)
	if start < 1 || start > hay.len + 1 {
		return error('#VALUE!')
	}
	if pat.len == 0 {
		return f64(start)
	}
	for i in start - 1 .. hay.len {
		// try every window length; wildcard patterns may match variable lengths
		for j in i + 1 .. hay.len + 1 {
			if wildcard_match(pat, hay[i..j].string()) {
				return f64(i + 1)
			}
		}
	}
	return error('#VALUE!')
}

fn fn_substitute(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	old := ev.text(args[1])!
	new_ := ev.text(args[2])!
	if old == '' {
		return s
	}
	if args.len > 3 && args[3] !is Missing {
		inst := int(ev.num(args[3])!)
		if inst < 1 {
			return error('#VALUE!')
		}
		mut count := 0
		mut from := 0
		for {
			idx := s.index_after_(old, from)
			if idx < 0 {
				return s
			}
			count++
			if count == inst {
				return s[..idx] + new_ + s[idx + old.len..]
			}
			from = idx + old.len
		}
	}
	return s.replace(old, new_)
}

fn fn_replace(mut ev Evaluator, args []Expr) !Value {
	r := ev.text(args[0])!.runes()
	start := int(ev.num(args[1])!)
	n := int(ev.num(args[2])!)
	rep := ev.text(args[3])!
	if start < 1 || n < 0 {
		return error('#VALUE!')
	}
	s0 := if start - 1 > r.len { r.len } else { start - 1 }
	e0 := if s0 + n > r.len { r.len } else { s0 + n }
	return r[..s0].string() + rep + r[e0..].string()
}

fn fn_text(mut ev Evaluator, args []Expr) !Value {
	v := ev.val(args[0])!
	code := ev.text(args[1])!
	match v {
		f64 {
			return ev.fmt.format_f64(v, code)
		}
		bool {
			return if v { 'TRUE' } else { 'FALSE' }
		}
		string {
			if n := parse_number_text(v) {
				return ev.fmt.format_f64(n, code)
			}
			return ev.fmt.format_text(v, code)
		}
		else {
			return ev.fmt.format_f64(0, code)
		}
	}
}

fn fn_value(mut ev Evaluator, args []Expr) !Value {
	v := ev.val(args[0])!
	if v is f64 {
		return v
	}
	if v is string {
		if n := parse_number_text(v) {
			return n
		}
		// dates and times given as text
		if d := parse_date_text(v) {
			return d
		}
		return error('#VALUE!')
	}
	return to_num(v)!
}

fn fn_numbervalue(mut ev Evaluator, args []Expr) !Value {
	mut s := ev.text(args[0])!
	dec := ev.opt_text(args, 1, '.')!
	grp := ev.opt_text(args, 2, ',')!
	if grp != '' {
		s = s.replace(grp, '')
	}
	if dec != '.' && dec != '' {
		s = s.replace(dec, '.')
	}
	s = s.replace(' ', '')
	if s == '' {
		return Value(f64(0))
	}
	return parse_number_text(s) or { return error('#VALUE!') }
}

fn group_thousands(int_part string) string {
	mut out := ''
	mut n := 0
	for i := int_part.len - 1; i >= 0; i-- {
		if n > 0 && n % 3 == 0 {
			out = ',' + out
		}
		out = int_part[i].ascii_str() + out
		n++
	}
	return out
}

fn fixed_text(n f64, decimals int, commas bool) string {
	r := xl_round(n, decimals)
	neg := r < 0
	mut dec := decimals
	if dec < 0 {
		dec = 0
	}
	code := if commas { '#,##0' } else { '0' } + if dec > 0 { '.' + '0'.repeat(dec) } else { '' }
	s := numfmt.format_f64(math.abs(r), code)
	return if neg { '-' + s } else { s }
}

fn fn_fixed(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	d := int(ev.opt_num(args, 1, 2)!)
	no_commas := ev.opt_bool(args, 2, false)!
	return fixed_text(n, d, !no_commas)
}

fn fn_dollar(mut ev Evaluator, args []Expr) !Value {
	n := ev.num(args[0])!
	d := int(ev.opt_num(args, 1, 2)!)
	s := fixed_text(math.abs(xl_round(n, d)), d, true)
	if xl_round(n, d) < 0 {
		return '(\$${s})'
	}
	return '\$${s}'
}

fn fn_textbefore(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	d := ev.text(args[1])!
	inst := int(ev.opt_num(args, 2, 1)!)
	if d == '' || inst == 0 {
		return if inst > 0 { Value('') } else { Value(s) }
	}
	if inst > 0 {
		mut from := 0
		mut idx := -1
		for _ in 0 .. inst {
			idx = s.index_after_(d, from)
			if idx < 0 {
				return error('#N/A')
			}
			from = idx + d.len
		}
		return s[..idx]
	}
	mut end := s.len
	mut idx := -1
	for _ in 0 .. -inst {
		idx = s[..end].last_index(d) or { return error('#N/A') }
		end = idx
	}
	return s[..idx]
}

fn fn_textafter(mut ev Evaluator, args []Expr) !Value {
	s := ev.text(args[0])!
	d := ev.text(args[1])!
	inst := int(ev.opt_num(args, 2, 1)!)
	if d == '' || inst == 0 {
		return if inst > 0 { Value(s) } else { Value('') }
	}
	if inst > 0 {
		mut from := 0
		mut idx := -1
		for _ in 0 .. inst {
			idx = s.index_after_(d, from)
			if idx < 0 {
				return error('#N/A')
			}
			from = idx + d.len
		}
		return s[idx + d.len..]
	}
	mut end := s.len
	mut idx := -1
	for _ in 0 .. -inst {
		idx = s[..end].last_index(d) or { return error('#N/A') }
		end = idx
	}
	return s[idx + d.len..]
}

fn reg_text(mut m map[string]FnSpec) {
	reg(mut m, 'CONCAT', 1, -1, fn_concat)
	reg(mut m, 'CONCATENATE', 1, -1, fn_concatenate)
	reg(mut m, 'TEXTJOIN', 3, -1, fn_textjoin)
	reg(mut m, 'LEN', 1, 1, fn_len)
	reg(mut m, 'LENB', 1, 1, fn_lenb)
	reg(mut m, 'LEFT', 1, 2, fn_left)
	reg(mut m, 'RIGHT', 1, 2, fn_right)
	reg(mut m, 'MID', 3, 3, fn_mid)
	reg(mut m, 'LOWER', 1, 1, fn_lower)
	reg(mut m, 'UPPER', 1, 1, fn_upper)
	reg(mut m, 'PROPER', 1, 1, fn_proper)
	reg(mut m, 'TRIM', 1, 1, fn_trim)
	reg(mut m, 'CLEAN', 1, 1, fn_clean)
	reg(mut m, 'EXACT', 2, 2, fn_exact)
	reg(mut m, 'REPT', 2, 2, fn_rept)
	reg(mut m, 'CHAR', 1, 1, fn_char)
	reg(mut m, 'CODE', 1, 1, fn_code)
	reg(mut m, 'UNICHAR', 1, 1, fn_unichar)
	reg(mut m, 'UNICODE', 1, 1, fn_code)
	reg(mut m, 'FIND', 2, 3, fn_find)
	reg(mut m, 'SEARCH', 2, 3, fn_search)
	reg(mut m, 'SUBSTITUTE', 3, 4, fn_substitute)
	reg(mut m, 'REPLACE', 4, 4, fn_replace)
	reg(mut m, 'TEXT', 2, 2, fn_text)
	reg(mut m, 'VALUE', 1, 1, fn_value)
	reg(mut m, 'NUMBERVALUE', 1, 3, fn_numbervalue)
	reg(mut m, 'FIXED', 1, 3, fn_fixed)
	reg(mut m, 'DOLLAR', 1, 2, fn_dollar)
	reg(mut m, 'TEXTBEFORE', 2, 4, fn_textbefore)
	reg(mut m, 'TEXTAFTER', 2, 4, fn_textafter)
}
