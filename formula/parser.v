module formula

import openvxl.coord

pub struct NumLit {
pub:
	v f64
}

pub struct StrLit {
pub:
	s string
}

pub struct BoolLit {
pub:
	b bool
}

pub struct ErrLit {
pub:
	kind ErrKind
}

// RefExpr is a cell, range, whole column or whole row reference.
pub struct RefExpr {
pub:
	sheet     string
	has_sheet bool
	r         coord.Range
}

// Ref3DExpr is a 3-D reference spanning sheets, e.g. Sheet1:Sheet3!A1:B5.
pub struct Ref3DExpr {
pub:
	first_sheet string
	last_sheet  string
	r           coord.Range
}

// Invoke calls a computed value (such as LAMBDA(x, x*2)(5)).
pub struct Invoke {
pub:
	callee Expr
	args   []Expr
}

// NameExpr is a defined name or a structured table reference.
pub struct NameExpr {
pub:
	name  string
	sheet string
}

pub struct Unary {
pub:
	op u8
	e  Expr
}

pub struct Postfix {
pub:
	e Expr
}

pub struct Binary {
pub:
	op string
	l  Expr
	r  Expr
}

pub struct Call {
pub:
	name string
	args []Expr
}

pub struct ArrayLit {
pub:
	rows [][]Expr
}

// Missing stands for an omitted argument, as in IF(A1,,2).
pub struct Missing {}

pub type Expr = ArrayLit
	| Binary
	| BoolLit
	| Call
	| ErrLit
	| Invoke
	| Missing
	| NameExpr
	| NumLit
	| Postfix
	| Ref3DExpr
	| RefExpr
	| StrLit
	| Unary

struct Parser {
	toks []Token
mut:
	pos int
}

fn (p &Parser) peek() ?Token {
	if p.pos < p.toks.len {
		return p.toks[p.pos]
	}
	return none
}

fn (mut p Parser) skip_ws() {
	for p.pos < p.toks.len && p.toks[p.pos].typ == .wspace {
		p.pos++
	}
}

// ---------------------------------------------------------------- references

// parse_reference interprets an operand token as a reference.
pub fn parse_reference(text string) ?RefExpr {
	mut sheet := ''
	mut has_sheet := false
	mut rest := text
	// sheet prefix: find the last '!' outside quotes
	mut in_q := false
	mut bang := -1
	for i, c in text {
		if c == `'` {
			in_q = !in_q
		} else if c == `!` && !in_q {
			bang = i
		}
	}
	if bang >= 0 {
		sheet = coord.unquote_sheet_name(text[..bang])
		has_sheet = true
		rest = text[bang + 1..]
	}
	if rest.len == 0 {
		return none
	}
	r := coord.parse_range(rest) or { return none }
	// reject names that merely look like ranges ("A1B", handled by parse_range) and
	// whole-column forms with a single side such as "A:"
	return RefExpr{
		sheet:     sheet
		has_sheet: has_sheet
		r:         r
	}
}

// ---------------------------------------------------------------- parser

fn prec_of(op string) int {
	return match op {
		'=', '<>', '<', '>', '<=', '>=' { 1 }
		'&' { 2 }
		'+', '-' { 3 }
		'*', '/' { 4 }
		'^' { 5 }
		else { 0 }
	}
}

// parse converts a formula (with or without the leading '=') into an AST.
pub fn parse(src string) !Expr {
	text := if src.starts_with('=') { src } else { '=' + src }
	toks := tokenize(text)!
	mut p := Parser{
		toks: toks
	}
	e := p.parse_expr(1)!
	p.skip_ws()
	if p.pos < p.toks.len {
		return error('formula: unexpected "${p.toks[p.pos].value}" in "${src}"')
	}
	return e
}

fn (mut p Parser) parse_expr(min_prec int) !Expr {
	mut left := p.parse_unary()!
	for {
		p.skip_ws()
		t := p.peek() or { break }
		if t.typ != .op_in {
			break
		}
		prec := prec_of(t.value)
		if prec == 0 {
			// union operator "," inside parentheses is handled by the caller
			break
		}
		if prec < min_prec {
			break
		}
		p.pos++
		// ^ is left associative in Excel
		right := p.parse_expr(prec + 1)!
		left = Binary{
			op: t.value
			l:  left
			r:  right
		}
	}
	return left
}

fn (mut p Parser) parse_unary() !Expr {
	p.skip_ws()
	t := p.peek() or { return error('formula: unexpected end of formula') }
	if t.typ == .op_pre {
		p.pos++
		e := p.parse_unary()!
		return Unary{
			op: t.value[0]
			e:  e
		}
	}
	mut e := p.parse_primary()!
	for {
		p.skip_ws()
		n := p.peek() or { break }
		if n.typ == .op_post {
			p.pos++
			e = Postfix{
				e: e
			}
		} else if n.typ == .paren && n.sub == .open {
			// direct invocation of a callable expression, e.g. LAMBDA(x, x*2)(5)
			p.pos++
			mut args := []Expr{}
			p.skip_ws()
			if nx := p.peek() {
				if nx.typ == .paren && nx.sub == .close {
					p.pos++
					e = Invoke{
						callee: e
						args:   args
					}
					continue
				}
			}
			for {
				p.skip_ws()
				a := p.peek() or { return error('formula: missing ")" in invocation') }
				if (a.typ == .sep && a.sub == .arg) || (a.typ == .op_in && a.value == ',') {
					args << Expr(Missing{})
					p.pos++
					continue
				}
				if a.typ == .paren && a.sub == .close {
					args << Expr(Missing{})
					p.pos++
					break
				}
				args << p.parse_expr(1)!
				p.skip_ws()
				d := p.peek() or { return error('formula: missing ")" in invocation') }
				p.pos++
				if d.typ == .paren && d.sub == .close {
					break
				}
				if (d.typ == .sep && d.sub == .arg) || (d.typ == .op_in && d.value == ',') {
					p.skip_ws()
					if f := p.peek() {
						if f.typ == .paren && f.sub == .close {
							args << Expr(Missing{})
							p.pos++
							break
						}
					}
					continue
				}
				return error('formula: unexpected "${d.value}" in invocation')
			}
			e = Invoke{
				callee: e
				args:   args
			}
		} else {
			break
		}
	}
	return e
}

fn (mut p Parser) parse_primary() !Expr {
	p.skip_ws()
	t := p.peek() or { return error('formula: unexpected end of formula') }
	p.pos++
	match t.typ {
		.operand {
			return operand_expr(t)
		}
		.paren {
			if t.sub != .open {
				return error('formula: unexpected ")"')
			}
			e := p.parse_union()!
			p.skip_ws()
			c := p.peek() or { return error('formula: missing ")"') }
			if c.typ != .paren || c.sub != .close {
				return error('formula: expected ")" but found "${c.value}"')
			}
			p.pos++
			return e
		}
		.func {
			if t.sub != .open {
				return error('formula: unexpected ")"')
			}
			mut name := t.value[..t.value.len - 1]
			for prefix in ['_xlfn.', '_xlws.', '_xludf.'] {
				for name.to_lower().starts_with(prefix) {
					name = name[prefix.len..]
				}
			}
			mut args := []Expr{}
			p.skip_ws()
			nx := p.peek() or { return error('formula: missing ")" after ${name}(') }
			if nx.typ == .func && nx.sub == .close {
				p.pos++
				return Call{
					name: name.to_upper()
					args: args
				}
			}
			for {
				p.skip_ws()
				a := p.peek() or { return error('formula: missing ")" in ${name}()') }
				if a.typ == .sep && a.sub == .arg {
					args << Expr(Missing{})
					p.pos++
					continue
				}
				if a.typ == .func && a.sub == .close {
					args << Expr(Missing{})
					p.pos++
					break
				}
				args << p.parse_union()!
				p.skip_ws()
				d := p.peek() or { return error('formula: missing ")" in ${name}()') }
				p.pos++
				if d.typ == .func && d.sub == .close {
					break
				}
				if d.typ == .sep && d.sub == .arg {
					// trailing comma means one more empty argument
					p.skip_ws()
					if f := p.peek() {
						if f.typ == .func && f.sub == .close {
							args << Expr(Missing{})
							p.pos++
							break
						}
					}
					continue
				}
				return error('formula: unexpected "${d.value}" in ${name}()')
			}
			return Call{
				name: name.to_upper()
				args: args
			}
		}
		.array {
			if t.sub != .open {
				return error('formula: unexpected "}"')
			}
			mut rows := [][]Expr{}
			mut cur := []Expr{}
			for {
				p.skip_ws()
				a := p.peek() or { return error('formula: missing "}"') }
				if a.typ == .array && a.sub == .close {
					p.pos++
					rows << cur
					break
				}
				if a.typ == .sep {
					p.pos++
					if a.sub == .row {
						rows << cur
						cur = []Expr{}
					}
					continue
				}
				cur << p.parse_expr(1)!
			}
			return ArrayLit{
				rows: rows
			}
		}
		else {
			return error('formula: unexpected "${t.value}"')
		}
	}
}

// parse_union handles the "," union operator that may appear inside parentheses.
fn (mut p Parser) parse_union() !Expr {
	mut e := p.parse_expr(1)!
	for {
		p.skip_ws()
		t := p.peek() or { break }
		if t.typ == .op_in && t.value == ',' {
			p.pos++
			r := p.parse_expr(1)!
			e = Binary{
				op: ','
				l:  e
				r:  r
			}
		} else {
			break
		}
	}
	return e
}

fn operand_expr(t Token) Expr {
	v := t.value
	match t.sub {
		.number {
			return NumLit{v.f64()}
		}
		.text {
			return StrLit{v[1..v.len - 1].replace('""', '"')}
		}
		.logical {
			return BoolLit{v == 'TRUE'}
		}
		.error {
			if k := parse_err_text(v) {
				return ErrLit{k}
			}
			return ErrLit{.name}
		}
		else {}
	}

	// TRUE / FALSE in other cases, e.g. lower case
	u := v.to_upper()
	if u == 'TRUE' || u == 'FALSE' {
		return BoolLit{u == 'TRUE'}
	}
	if r := parse_reference(v) {
		if r.has_sheet && r.sheet.contains(':') {
			parts := r.sheet.split(':')
			if parts.len == 2 && parts[0].len > 0 && parts[1].len > 0 {
				return Ref3DExpr{
					first_sheet: parts[0]
					last_sheet:  parts[1]
					r:           r.r
				}
			}
		}
		return r
	}
	// sheet scoped names: Sheet1!Name
	mut sheet := ''
	mut name := v
	if i := v.last_index('!') {
		sheet = coord.unquote_sheet_name(v[..i])
		name = v[i + 1..]
	}
	return NameExpr{
		name:  name
		sheet: sheet
	}
}
