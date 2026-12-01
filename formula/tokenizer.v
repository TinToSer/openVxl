// Package formula tokenizes, translates, parses and evaluates spreadsheet
// formulas.  The tokenizer and translator are ports of openpyxl's
// (itself derived from Eric Bachtal's JavaScript tokenizer); the parser,
// evaluator and function library follow the behaviour of excelize's calc
// engine.
module formula

pub enum TokenType {
	literal
	operand
	func
	array
	paren
	sep
	op_pre
	op_in
	op_post
	wspace
}

pub enum TokenSub {
	none
	text
	number
	logical
	error
	range
	open
	close
	arg
	row
}

pub struct Token {
pub mut:
	value string
	typ   TokenType
	sub   TokenSub
}

pub fn (t Token) str() string {
	return '${t.typ} ${t.sub} ${t.value}'
}

const error_codes = ['#NULL!', '#DIV/0!', '#VALUE!', '#REF!', '#NAME?', '#NUM!', '#N/A',
	'#GETTING_DATA', '#SPILL!', '#CALC!']

struct Tokenizer {
	f string
mut:
	off   int
	token []u8
	items []Token
	stack []Token
}

// is_number_literal reports whether s is a plain decimal literal.
pub fn is_number_literal(s string) bool {
	if s.len == 0 {
		return false
	}
	mut i := 0
	mut digits := 0
	mut dot := false
	for i < s.len {
		c := s[i]
		if c >= `0` && c <= `9` {
			digits++
		} else if c == `.` && !dot {
			dot = true
		} else {
			break
		}
		i++
	}
	if digits == 0 {
		return false
	}
	if i == s.len {
		return true
	}
	if s[i] != `e` && s[i] != `E` {
		return false
	}
	i++
	if i < s.len && (s[i] == `+` || s[i] == `-`) {
		i++
	}
	mut ed := 0
	for i < s.len && s[i] >= `0` && s[i] <= `9` {
		ed++
		i++
	}
	return ed > 0 && i == s.len
}

fn make_operand(value string) Token {
	mut sub := TokenSub.range
	if value.starts_with('"') {
		sub = .text
	} else if value.starts_with('#') {
		sub = .error
	} else if value == 'TRUE' || value == 'FALSE' {
		sub = .logical
	} else if is_number_literal(value) {
		sub = .number
	}
	return Token{value, .operand, sub}
}

fn make_subexp(value string) Token {
	typ := match value[value.len - 1] {
		`{`, `}` {
			TokenType.array
		}
		`(`, `)` {
			if value.len == 1 { TokenType.paren } else { TokenType.func }
		}
		else {
			TokenType.func
		}
	}

	sub := if value[value.len - 1] == `)` || value[value.len - 1] == `}` {
		TokenSub.close
	} else {
		TokenSub.open
	}
	return Token{value, typ, sub}
}

fn (t Token) closer() Token {
	if t.typ == .array {
		return Token{'}', .array, .close}
	}
	return Token{')', t.typ, .close}
}

fn (mut z Tokenizer) err(msg string) IError {
	return error('formula: ${msg} in "${z.f}"')
}

fn (mut z Tokenizer) save_token() {
	if z.token.len > 0 {
		z.items << make_operand(z.token.bytestr())
		z.token.clear()
	}
}

fn (z &Tokenizer) assert_empty(can_follow string) ! {
	if z.token.len > 0 && !can_follow.contains_u8(z.token[z.token.len - 1]) {
		return error('formula: unexpected character at position ${z.off} in "${z.f}"')
	}
}

fn (mut z Tokenizer) parse_string() !int {
	z.assert_empty(':')!
	delim := z.f[z.off]
	mut i := z.off + 1
	for {
		if i >= z.f.len {
			kind := if delim == `"` { 'string' } else { 'link' }
			return z.err('reached end of formula while parsing ${kind}')
		}
		if z.f[i] == delim {
			if i + 1 < z.f.len && z.f[i + 1] == delim {
				i += 2
				continue
			}
			break
		}
		i++
	}
	text := z.f[z.off..i + 1]
	if delim == `"` {
		z.items << make_operand(text)
	} else {
		z.token << text.bytes()
	}
	return text.len
}

fn (mut z Tokenizer) parse_brackets() !int {
	mut depth := 0
	mut i := z.off
	for i < z.f.len {
		if z.f[i] == `[` {
			depth++
		} else if z.f[i] == `]` {
			depth--
			if depth == 0 {
				z.token << z.f[z.off..i + 1].bytes()
				return i + 1 - z.off
			}
		}
		i++
	}
	return z.err("encountered unmatched '['")
}

fn (mut z Tokenizer) parse_error() !int {
	z.assert_empty('!')!
	rest := z.f[z.off..]
	for code in error_codes {
		if rest.starts_with(code) {
			z.items << make_operand(z.token.bytestr() + code)
			z.token.clear()
			return code.len
		}
	}
	return z.err('invalid error code at position ${z.off}')
}

fn (mut z Tokenizer) parse_whitespace() int {
	mut i := z.off
	for i < z.f.len && (z.f[i] == ` ` || z.f[i] == `\n`) {
		i++
	}
	// keep the entire run so the formula renders back unchanged
	z.items << Token{z.f[z.off..i], .wspace, .none}
	return i - z.off
}

fn (mut z Tokenizer) parse_operator() int {
	if z.off + 1 < z.f.len {
		two := z.f[z.off..z.off + 2]
		if two == '>=' || two == '<=' || two == '<>' {
			z.items << Token{two, .op_in, .none}
			return 2
		}
	}
	c := z.f[z.off]
	mut tok := Token{}
	if c == `%` {
		tok = Token{'%', .op_post, .none}
	} else if c == `*` || c == `/` || c == `^` || c == `&` || c == `=` || c == `>` || c == `<` {
		tok = Token{c.ascii_str(), .op_in, .none}
	} else if z.items.len == 0 {
		tok = Token{c.ascii_str(), .op_pre, .none}
	} else {
		mut prev := Token{}
		mut found := false
		for i := z.items.len - 1; i >= 0; i-- {
			if z.items[i].typ != .wspace {
				prev = z.items[i]
				found = true
				break
			}
		}
		is_infix := found && (prev.sub == .close || prev.typ == .op_post || prev.typ == .operand)
		tok = Token{c.ascii_str(), if is_infix { TokenType.op_in } else { TokenType.op_pre }, .none}
	}
	z.items << tok
	return 1
}

fn (mut z Tokenizer) parse_opener() !int {
	c := z.f[z.off]
	mut tok := Token{}
	if c == `{` {
		z.assert_empty('')!
		tok = make_subexp('{')
	} else if z.token.len > 0 {
		tok = make_subexp(z.token.bytestr() + '(')
		z.token.clear()
	} else {
		tok = make_subexp('(')
	}
	z.items << tok
	z.stack << tok
	return 1
}

fn (mut z Tokenizer) parse_closer() !int {
	if z.stack.len == 0 {
		return z.err('unmatched closing bracket')
	}
	opener := z.stack.pop()
	tok := opener.closer()
	if tok.value != z.f[z.off].ascii_str() {
		return z.err('mismatched ( and { pair')
	}
	z.items << tok
	return 1
}

fn (mut z Tokenizer) parse_separator() int {
	c := z.f[z.off]
	if c == `;` {
		z.items << Token{';', .sep, .row}
	} else if z.stack.len == 0 || z.stack[z.stack.len - 1].typ == .paren {
		z.items << Token{',', .op_in, .none} // range union operator
	} else {
		z.items << Token{',', .sep, .arg}
	}
	return 1
}

// check_scientific consumes the sign of an exponent such as 1E+5.
fn (mut z Tokenizer) check_scientific() bool {
	c := z.f[z.off]
	if (c == `+` || c == `-`) && z.token.len >= 2 {
		t := z.token
		last := t[t.len - 1]
		if last != `e` && last != `E` {
			return false
		}
		// pattern: [1-9](\.[0-9]+)?[Ee]
		if t[0] < `1` || t[0] > `9` {
			return false
		}
		mut ok := true
		if t.len > 2 {
			if t[1] != `.` || t.len < 4 {
				ok = false
			} else {
				for k in 2 .. t.len - 1 {
					if t[k] < `0` || t[k] > `9` {
						ok = false
					}
				}
			}
		}
		if ok {
			z.token << c
			z.off++
			return true
		}
	}
	return false
}

// tokenize splits a formula into tokens.  Formulas that do not start with
// "=" yield a single literal token.
pub fn tokenize(src string) ![]Token {
	if src.len == 0 {
		return []Token{}
	}
	mut z := Tokenizer{
		f: src
	}
	if src[0] != `=` {
		return [Token{src, .literal, .none}]
	}
	z.off = 1
	token_enders := ',;}) +-*/^&=><%'
	for z.off < src.len {
		if z.check_scientific() {
			continue
		}
		c := src[z.off]
		if token_enders.contains_u8(c) {
			z.save_token()
		}
		match c {
			`"`, `'` {
				z.off += z.parse_string()!
			}
			`[` {
				z.off += z.parse_brackets()!
			}
			`#` {
				z.off += z.parse_error()!
			}
			` `, `\n` {
				z.off += z.parse_whitespace()
			}
			`+`, `-`, `*`, `/`, `^`, `&`, `=`, `>`, `<`, `%` {
				z.off += z.parse_operator()
			}
			`{`, `(` {
				z.off += z.parse_opener()!
			}
			`)`, `}` {
				z.off += z.parse_closer()!
			}
			`;`, `,` {
				z.off += z.parse_separator()
			}
			else {
				z.token << c
				z.off++
			}
		}
	}
	z.save_token()
	if z.stack.len > 0 {
		return error('formula: unclosed bracket in "${src}"')
	}
	return z.items
}

// render converts tokens back to a formula string.
pub fn render(tokens []Token) string {
	if tokens.len == 0 {
		return ''
	}
	if tokens[0].typ == .literal {
		return tokens[0].value
	}
	mut sb := []u8{cap: 64}
	sb << `=`
	for t in tokens {
		sb << t.value.bytes()
	}
	return sb.bytestr()
}
