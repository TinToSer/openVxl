module formula

import math
import time
import openvxl.coord
import openvxl.xdate
import openvxl.numfmt

// Context connects the evaluator to the workbook that owns the cells.
pub interface Context {
mut:
	// cell returns the (possibly calculated) value of one cell.
	cell(sheet string, row int, col int) Value
	// used_range returns the highest used row and column of a sheet.
	used_range(sheet string) (int, int)
	sheet_exists(name string) bool
	// resolve_name returns the formula text or reference a defined name /
	// structured reference stands for.
	resolve_name(name string, sheet string) ?string
}

pub type FnImpl = fn (mut ev Evaluator, args []Expr) !Value

pub struct FnSpec {
pub:
	f   FnImpl @[required]
	min int
	max int // -1 = unlimited
}

pub struct Evaluator {
pub mut:
	ctx   Context
	sheet string
	row   int
	col   int
	epoch xdate.Epoch
	fmt   numfmt.Formatter
	// now overrides the clock (Excel serial); 0 means "use the real time"
	now            f64
	funcs          map[string]FnSpec
	sheet_names    []string // tab order of workbook sheets (for 3-D refs, SHEET/SHEETS)
	formula_lookup ?fn (string, int, int) string // returns cell formula without '=' (for FORMULATEXT/ISFORMULA)
mut:
	depth  int
	locals []map[string]Value // lexical scope stack for LET / LAMBDA
}

pub fn new_evaluator(ctx Context) Evaluator {
	mut ev := Evaluator{
		ctx:   ctx
		funcs: build_functions()
		fmt:   numfmt.new_formatter(.windows1900)
	}
	return ev
}

// register adds or overrides a formula function on this evaluator (for custom UDFs).
pub fn (mut ev Evaluator) register(name string, min int, max int, f FnImpl) {
	ev.funcs[name.to_upper()] = FnSpec{
		f:   f
		min: min
		max: max
	}
}

// calc parses and evaluates a formula in the context of a cell, returning a scalar
// (arrays are reduced to their first element; use calc_array to keep them).
pub fn (mut ev Evaluator) calc(src string, sheet string, row int, col int) Value {
	ev.sheet = sheet
	ev.row = row
	ev.col = col
	ev.fmt.epoch = ev.epoch
	e := parse(src) or { return FErr{.name} }
	return ev.scalar(ev.eval(e))
}

// calc_array is like calc but returns array results whole.
pub fn (mut ev Evaluator) calc_array(src string, sheet string, row int, col int) Value {
	ev.sheet = sheet
	ev.row = row
	ev.col = col
	ev.fmt.epoch = ev.epoch
	e := parse(src) or { return FErr{.name} }
	v := ev.eval(e)
	if v is RangeRef {
		return ev.materialize(v)
	}
	return v
}

// ---------------------------------------------------------------- evaluation

pub fn (mut ev Evaluator) eval(e Expr) Value {
	match e {
		NumLit {
			return e.v
		}
		StrLit {
			return e.s
		}
		BoolLit {
			return e.b
		}
		ErrLit {
			return FErr{e.kind}
		}
		Missing {
			return Blank{}
		}
		RefExpr {
			sheet := if e.has_sheet { e.sheet } else { ev.sheet }
			if !ev.ctx.sheet_exists(sheet) {
				return FErr{.ref}
			}
			return RangeRef{
				sheet: sheet
				r:     e.r
			}
		}
		Ref3DExpr {
			return ev.eval_3d(e)
		}
		NameExpr {
			return ev.eval_name(e)
		}
		Invoke {
			return ev.eval_invoke(e)
		}
		Unary {
			v := ev.deref(ev.eval(e.e))
			return ev.map_unary(v, e.op)
		}
		Postfix {
			v := ev.deref(ev.eval(e.e))
			return ev.map_postfix(v)
		}
		Binary {
			l := ev.eval(e.l)
			r := ev.eval(e.r)
			return ev.binary(e.op, l, r)
		}
		Call {
			return ev.call(e)
		}
		ArrayLit {
			rows := e.rows.len
			mut cols := 0
			for r in e.rows {
				if r.len > cols {
					cols = r.len
				}
			}
			mut a := new_array(rows, cols)
			for i, r in e.rows {
				for j, x in r {
					a.set(i, j, ev.scalar(ev.eval(x)))
				}
			}
			return a
		}
	}
}

fn (mut ev Evaluator) lookup_local(name string) ?Value {
	key := name.to_lower()
	for i := ev.locals.len - 1; i >= 0; i-- {
		if v := ev.locals[i][key] {
			return v
		}
	}
	return none
}

fn (ev &Evaluator) capture_locals() map[string]Value {
	mut out := map[string]Value{}
	for frame in ev.locals {
		for k, v in frame {
			out[k] = v
		}
	}
	return out
}

fn (mut ev Evaluator) eval_3d(e Ref3DExpr) Value {
	if ev.sheet_names.len == 0 {
		return FErr{.ref}
	}
	f_lo := e.first_sheet.to_lower()
	l_lo := e.last_sheet.to_lower()
	mut i0 := -1
	mut i1 := -1
	for i, s in ev.sheet_names {
		if s.to_lower() == f_lo {
			i0 = i
		}
		if s.to_lower() == l_lo {
			i1 = i
		}
	}
	if i0 < 0 || i1 < 0 {
		return FErr{.ref}
	}
	if i0 > i1 {
		i0, i1 = i1, i0
	}
	mut vals := []Value{}
	for si in i0 .. i1 + 1 {
		arr := ev.materialize(RangeRef{
			sheet: ev.sheet_names[si]
			r:     e.r
		})
		vals << arr.data
	}
	mut out := new_array(vals.len, 1)
	for i, v in vals {
		out.data[i] = v
	}
	return out
}

fn (mut ev Evaluator) eval_name(e NameExpr) Value {
	if ev.depth > 40 {
		return FErr{.name}
	}
	if e.sheet == '' {
		if v := ev.lookup_local(e.name) {
			return v
		}
	}
	text := ev.ctx.resolve_name(e.name, if e.sheet != '' { e.sheet } else { ev.sheet }) or {
		return FErr{.name}
	}
	ev.depth++
	defer {
		ev.depth--
	}
	parsed := parse(text) or { return FErr{.name} }
	return ev.eval(parsed)
}

fn (mut ev Evaluator) eval_invoke(inv Invoke) Value {
	callee := ev.eval(inv.callee)
	if callee is FErr {
		return callee
	}
	if callee is LambdaVal {
		mut arg_vals := []Value{cap: inv.args.len}
		for a in inv.args {
			if a is Missing {
				arg_vals << Value(Omitted{})
			} else {
				arg_vals << ev.eval(a)
			}
		}
		return ev.invoke_lambda(callee, arg_vals)
	}
	return FErr{.value}
}

pub fn (mut ev Evaluator) invoke_lambda(lam LambdaVal, arg_vals []Value) Value {
	if arg_vals.len > lam.params.len {
		return FErr{.value}
	}
	if ev.depth > 200 {
		return FErr{.num}
	}
	mut frame := lam.captured.clone()
	for i, pname in lam.params {
		if i < arg_vals.len {
			frame[pname.to_lower()] = arg_vals[i]
		} else {
			frame[pname.to_lower()] = Value(Omitted{})
		}
	}
	ev.locals << frame
	ev.depth++
	defer {
		ev.depth--
		ev.locals.delete_last()
	}
	return ev.eval(lam.body)
}

fn (mut ev Evaluator) call(c Call) Value {
	// Check local LET/LAMBDA bindings first (allows calling a LAMBDA bound by LET)
	if local_v := ev.lookup_local(c.name) {
		if local_v is LambdaVal {
			mut arg_vals := []Value{cap: c.args.len}
			for a in c.args {
				if a is Missing {
					arg_vals << Value(Omitted{})
				} else {
					arg_vals << ev.eval(a)
				}
			}
			return ev.invoke_lambda(local_v, arg_vals)
		}
	}
	if spec := ev.funcs[c.name] {
		if c.args.len < spec.min || (spec.max >= 0 && c.args.len > spec.max) {
			return FErr{.value}
		}
		if ev.depth > 200 {
			return FErr{.value}
		}
		ev.depth++
		defer {
			ev.depth--
		}
		f := spec.f
		res := f(mut ev, c.args) or { return err_from(err) }
		return res
	}
	// Check workbook defined names for named LAMBDAs
	if text := ev.ctx.resolve_name(c.name, ev.sheet) {
		if parsed := parse(text) {
			v := ev.eval(parsed)
			if v is LambdaVal {
				mut arg_vals := []Value{cap: c.args.len}
				for a in c.args {
					if a is Missing {
						arg_vals << Value(Omitted{})
					} else {
						arg_vals << ev.eval(a)
					}
				}
				return ev.invoke_lambda(v, arg_vals)
			}
		}
	}
	return FErr{.name}
}

// ---------------------------------------------------------------- references

// materialize reads a reference into an Array (whole rows/columns are clipped
// to the used area of the sheet).
pub fn (mut ev Evaluator) materialize(rr RangeRef) Array {
	mut r := rr.r
	max_r, max_c := ev.ctx.used_range(rr.sheet)
	if r.max_row > max_r && r.is_whole_columns() {
		r.max_row = if max_r < r.min_row { r.min_row } else { max_r }
	} else if r.max_row > max_r + 0 && r.rows() > 100000 {
		r.max_row = if max_r < r.min_row { r.min_row } else { max_r }
	}
	if r.max_col > max_c && r.is_whole_rows() {
		r.max_col = if max_c < r.min_col { r.min_col } else { max_c }
	}
	mut a := new_array(r.rows(), r.cols())
	for i in 0 .. r.rows() {
		for j in 0 .. r.cols() {
			a.set(i, j, ev.ctx.cell(rr.sheet, r.min_row + i, r.min_col + j))
		}
	}
	return a
}

// deref turns a reference into a value: a single cell yields its content, a
// larger range yields an Array.
pub fn (mut ev Evaluator) deref(v Value) Value {
	if v is RangeRef {
		if v.r.is_single() {
			return ev.ctx.cell(v.sheet, v.r.min_row, v.r.min_col)
		}
		return ev.materialize(v)
	}
	return v
}

// scalar reduces anything to one value using implicit intersection, falling
// back to the top-left element.
pub fn (mut ev Evaluator) scalar(v Value) Value {
	match v {
		RangeRef {
			if v.r.is_single() {
				return ev.ctx.cell(v.sheet, v.r.min_row, v.r.min_col)
			}
			if v.r.cols() == 1 && ev.row >= v.r.min_row && ev.row <= v.r.max_row
				&& v.sheet == ev.sheet {
				return ev.ctx.cell(v.sheet, ev.row, v.r.min_col)
			}
			if v.r.rows() == 1 && ev.col >= v.r.min_col && ev.col <= v.r.max_col
				&& v.sheet == ev.sheet {
				return ev.ctx.cell(v.sheet, v.r.min_row, ev.col)
			}
			return ev.ctx.cell(v.sheet, v.r.min_row, v.r.min_col)
		}
		Array {
			return first_of(v)
		}
		else {
			return v
		}
	}
}

// array_of converts any value into an Array (scalars become 1x1).
pub fn (mut ev Evaluator) array_of(v Value) Array {
	match v {
		RangeRef {
			return ev.materialize(v)
		}
		Array {
			return v
		}
		else {
			mut a := new_array(1, 1)
			a.set(0, 0, v)
			return a
		}
	}
}

// flat returns every value of a reference / array in row-major order.
pub fn (mut ev Evaluator) flat(v Value) []Value {
	match v {
		RangeRef {
			return ev.materialize(v).data
		}
		Array {
			return v.data
		}
		else {
			return [v]
		}
	}
}

fn is_multi(v Value) bool {
	return match v {
		Array { true }
		RangeRef { !v.r.is_single() }
		else { false }
	}
}

// ---------------------------------------------------------------- operators

fn (mut ev Evaluator) map_unary(v Value, op u8) Value {
	if v is Array {
		mut out := new_array(v.rows, v.cols)
		for i, x in v.data {
			out.data[i] = ev.map_unary(x, op)
		}
		return out
	}
	if v is FErr {
		return v
	}
	n := to_num(v) or { return err_from(err) }
	mut r := n
	if op == `-` {
		r = 0.0 - n
	}
	return r
}

fn (mut ev Evaluator) map_postfix(v Value) Value {
	if v is Array {
		mut out := new_array(v.rows, v.cols)
		for i, x in v.data {
			out.data[i] = ev.map_postfix(x)
		}
		return out
	}
	if v is FErr {
		return v
	}
	n := to_num(v) or { return err_from(err) }
	return n / 100.0
}

pub fn (mut ev Evaluator) binary(op string, l_in Value, r_in Value) Value {
	if op == ',' {
		// union of references: flatten both sides into a column
		mut vals := ev.flat(l_in)
		vals << ev.flat(r_in)
		mut a := new_array(vals.len, 1)
		for i, x in vals {
			a.data[i] = x
		}
		return a
	}
	l := ev.deref(l_in)
	r := ev.deref(r_in)
	if l is Array || r is Array {
		la := ev.array_of(l)
		ra := ev.array_of(r)
		rows := if la.rows > ra.rows { la.rows } else { ra.rows }
		cols := if la.cols > ra.cols { la.cols } else { ra.cols }
		mut out := new_array(rows, cols)
		for i in 0 .. rows {
			for j in 0 .. cols {
				li := if la.rows == 1 { 0 } else { i }
				lj := if la.cols == 1 { 0 } else { j }
				ri := if ra.rows == 1 { 0 } else { i }
				rj := if ra.cols == 1 { 0 } else { j }
				if li >= la.rows || lj >= la.cols || ri >= ra.rows || rj >= ra.cols {
					out.set(i, j, FErr{.na})
				} else {
					out.set(i, j, scalar_binop(op, la.get(li, lj), ra.get(ri, rj)))
				}
			}
		}
		return out
	}
	return scalar_binop(op, l, r)
}

fn fin(f f64) Value {
	if math.is_nan(f) || math.is_inf(f, 0) {
		return FErr{.num}
	}
	return f
}

fn scalar_binop(op string, a Value, b Value) Value {
	if a is FErr {
		return a
	}
	if b is FErr {
		return b
	}
	match op {
		'+', '-', '*', '/', '^' {
			x := to_num(a) or { return err_from(err) }
			y := to_num(b) or { return err_from(err) }
			match op {
				'+' {
					return fin(x + y)
				}
				'-' {
					return fin(x - y)
				}
				'*' {
					return fin(x * y)
				}
				'/' {
					if y == 0 {
						return FErr{.div0}
					}
					return fin(x / y)
				}
				else {
					if x == 0 && y == 0 {
						return FErr{.num}
					}
					if x == 0 && y < 0 {
						return FErr{.div0}
					}
					if x < 0 && y != math.floor(y) {
						return FErr{.num}
					}
					return fin(math.pow(x, y))
				}
			}
		}
		'&' {
			return to_text(a) + to_text(b)
		}
		'=' {
			return compare(a, b) == 0
		}
		'<>' {
			return compare(a, b) != 0
		}
		'<' {
			return compare(a, b) < 0
		}
		'>' {
			return compare(a, b) > 0
		}
		'<=' {
			return compare(a, b) <= 0
		}
		'>=' {
			return compare(a, b) >= 0
		}
		else {
			return FErr{.value}
		}
	}
}

// ---------------------------------------------------------------- argument helpers

// val evaluates an argument to a scalar, propagating errors as IError.
pub fn (mut ev Evaluator) val(e Expr) !Value {
	v := ev.scalar(ev.eval(e))
	if v is FErr {
		return error(v.kind.text())
	}
	return v
}

pub fn (mut ev Evaluator) num(e Expr) !f64 {
	return to_num(ev.val(e)!)
}

pub fn (mut ev Evaluator) int_(e Expr) !int {
	n := ev.num(e)!
	return int(math.floor(n))
}

pub fn (mut ev Evaluator) text(e Expr) !string {
	return to_text(ev.val(e)!)
}

pub fn (mut ev Evaluator) boolean(e Expr) !bool {
	return to_bool(ev.val(e)!)
}

// opt_num returns arg i as a number or `def` when it is missing/omitted.
pub fn (mut ev Evaluator) opt_num(args []Expr, i int, def f64) !f64 {
	if i >= args.len || args[i] is Missing {
		return def
	}
	return ev.num(args[i])
}

pub fn (mut ev Evaluator) opt_bool(args []Expr, i int, def bool) !bool {
	if i >= args.len || args[i] is Missing {
		return def
	}
	return ev.boolean(args[i])
}

pub fn (mut ev Evaluator) opt_text(args []Expr, i int, def string) !string {
	if i >= args.len || args[i] is Missing {
		return def
	}
	return ev.text(args[i])
}

// numbers gathers numeric values the way SUM/AVERAGE/MAX do: numbers inside
// references and arrays count, text and logicals inside them are ignored;
// direct scalar arguments are coerced.  Errors propagate.
pub fn (mut ev Evaluator) numbers(args []Expr) ![]f64 {
	mut out := []f64{}
	for a in args {
		if a is Missing {
			continue
		}
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				match x {
					f64 { out << x }
					FErr { return error(x.kind.text()) }
					else {}
				}
			}
		} else {
			if v is FErr {
				return error(v.kind.text())
			}
			out << to_num(v)!
		}
	}
	return out
}

// numbers_a is like numbers but counts logicals and text in ranges
// (AVERAGEA / MAXA / MINA semantics: text = 0, TRUE = 1).
pub fn (mut ev Evaluator) numbers_a(args []Expr) ![]f64 {
	mut out := []f64{}
	for a in args {
		v := ev.eval(a)
		if v is RangeRef || v is Array {
			for x in ev.flat(v) {
				match x {
					f64 { out << x }
					bool { out << if x { 1.0 } else { 0.0 } }
					string { out << 0.0 }
					FErr { return error(x.kind.text()) }
					else {}
				}
			}
		} else {
			if v is FErr {
				return error(v.kind.text())
			}
			out << to_num(v)!
		}
	}
	return out
}

// ---------------------------------------------------------------- clock

pub fn (mut ev Evaluator) now_serial() f64 {
	if ev.now != 0 {
		return ev.now
	}
	t := time.now()
	return xdate.to_serial(xdate.from_time(t), ev.epoch)
}

pub fn max_rc() (int, int) {
	return coord.max_rows, coord.max_cols
}
