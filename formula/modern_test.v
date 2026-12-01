module formula

import math
import openvxl.coord

struct ModCtx {
mut:
	cells map[string]Value
	names map[string]string
}

fn (mut c ModCtx) cell(sheet string, row int, col int) Value {
	return c.cells['${sheet}!${row},${col}'] or { Blank{} }
}

fn (mut c ModCtx) used_range(sheet string) (int, int) {
	mut mr := 0
	mut mc := 0
	for k, _ in c.cells {
		if !k.starts_with(sheet + '!') {
			continue
		}
		rc := k.all_after('!').split(',')
		if rc[0].int() > mr {
			mr = rc[0].int()
		}
		if rc[1].int() > mc {
			mc = rc[1].int()
		}
	}
	return mr, mc
}

fn (mut c ModCtx) sheet_exists(name string) bool {
	return name == 'Sheet1'
}

fn (mut c ModCtx) resolve_name(name string, _ string) ?string {
	return c.names[name.to_lower()] or { return none }
}

fn (mut c ModCtx) put(ref string, v Value) {
	r := coord.parse_cell_ref(ref) or { panic(err) }
	c.cells['Sheet1!${r.row},${r.col}'] = v
}

fn eval_any(src string) Value {
	mut ctx := &ModCtx{}
	mut ev := new_evaluator(ctx)
	ev.now = 45000.5
	return ev.calc(src, 'Sheet1', 10, 10)
}

fn approx(a f64, b f64, tol f64) bool {
	return math.abs(a - b) <= tol
}

fn eval_num(src string) f64 {
	v := eval_any(src)
	assert v is f64, '${src} -> expected f64, got ${v}'
	return v as f64
}

fn eval_str(src string) string {
	v := eval_any(src)
	assert v is string, '${src} -> expected string, got ${v}'
	return v as string
}

fn eval_arr(src string) Array {
	mut ctx := &ModCtx{}
	mut ev := new_evaluator(ctx)
	ev.now = 45000.5
	v := ev.calc_array(src, 'Sheet1', 10, 10)
	assert v is Array, '${src} -> expected Array, got ${v}'
	return v as Array
}

fn test_function_count() {
	names := function_names()
	assert names.len >= 390, 'expected >= 390 functions, got ${names.len}'
}

fn test_let_lambda_higher_order() {
	assert approx(eval_num('LET(x, 5, y, x*2, x + y)'), 15, 1e-9)
	assert approx(eval_num('LAMBDA(x, y, x*y + 1)(6, 7)'), 43, 1e-9)
	assert approx(eval_num('LET(sq, LAMBDA(n, n*n), sq(9))'), 81, 1e-9)
	// Optional parameter with ISOMITTED
	assert approx(eval_num('LAMBDA(a, b, IF(ISOMITTED(b), a*10, a+b))(4)'), 40, 1e-9)
	assert approx(eval_num('LAMBDA(a, b, IF(ISOMITTED(b), a*10, a+b))(4, 3)'), 7, 1e-9)
	// MAP, REDUCE, SCAN, BYROW, BYCOL, MAKEARRAY
	m := eval_arr('MAP({1,2,3}, LAMBDA(x, x*10))')
	assert m.rows == 1 && m.cols == 3
	assert approx(m.get(0, 2) as f64, 30, 1e-9)

	assert approx(eval_num('REDUCE(0, {1,2,3,4}, LAMBDA(acc, v, acc + v))'), 10, 1e-9)

	sc := eval_arr('SCAN(0, {1,2,3}, LAMBDA(acc, v, acc + v))')
	assert approx(sc.get(0, 0) as f64, 1, 1e-9)
	assert approx(sc.get(0, 1) as f64, 3, 1e-9)
	assert approx(sc.get(0, 2) as f64, 6, 1e-9)

	br := eval_arr('BYROW({1,2;3,4}, LAMBDA(r, SUM(r)))')
	assert br.rows == 2 && br.cols == 1
	assert approx(br.get(0, 0) as f64, 3, 1e-9)
	assert approx(br.get(1, 0) as f64, 7, 1e-9)

	bc := eval_arr('BYCOL({1,2;3,4}, LAMBDA(c, SUM(c)))')
	assert bc.rows == 1 && bc.cols == 2
	assert approx(bc.get(0, 0) as f64, 4, 1e-9)
	assert approx(bc.get(0, 1) as f64, 6, 1e-9)

	ma := eval_arr('MAKEARRAY(2, 3, LAMBDA(r, c, r*10 + c))')
	assert ma.rows == 2 && ma.cols == 3
	assert approx(ma.get(1, 2) as f64, 23, 1e-9)
}

fn test_dynamic_array_shaping() {
	sb := eval_arr('SORTBY({10;20;30}, {3;1;2})')
	assert approx(sb.get(0, 0) as f64, 20, 1e-9)
	assert approx(sb.get(1, 0) as f64, 30, 1e-9)
	assert approx(sb.get(2, 0) as f64, 10, 1e-9)

	vs := eval_arr('VSTACK({1,2},{3,4})')
	assert vs.rows == 2 && vs.cols == 2
	assert approx(vs.get(1, 1) as f64, 4, 1e-9)

	hs := eval_arr('HSTACK({1;2},{3;4})')
	assert hs.rows == 2 && hs.cols == 2
	assert approx(hs.get(0, 1) as f64, 3, 1e-9)

	tc := eval_arr('TOCOL({1,2;3,4})')
	assert tc.rows == 4 && tc.cols == 1
	assert approx(tc.get(2, 0) as f64, 3, 1e-9)

	tr := eval_arr('TOROW({1,2;3,4})')
	assert tr.rows == 1 && tr.cols == 4

	wr := eval_arr('WRAPROWS({1,2,3,4,5}, 2, 0)')
	assert wr.rows == 3 && wr.cols == 2
	assert approx(wr.get(2, 1) as f64, 0, 1e-9)

	wc := eval_arr('WRAPCOLS({1,2,3,4,5}, 2, 0)')
	assert wc.rows == 2 && wc.cols == 3
	assert approx(wc.get(1, 2) as f64, 0, 1e-9)

	tk := eval_arr('TAKE({1,2,3;4,5,6;7,8,9}, 2, -2)')
	assert tk.rows == 2 && tk.cols == 2
	assert approx(tk.get(0, 0) as f64, 2, 1e-9)
	assert approx(tk.get(1, 1) as f64, 6, 1e-9)

	dr := eval_arr('DROP({1,2,3;4,5,6;7,8,9}, 1, 1)')
	assert dr.rows == 2 && dr.cols == 2
	assert approx(dr.get(0, 0) as f64, 5, 1e-9)

	cr := eval_arr('CHOOSEROWS({1,2;3,4;5,6}, 3, 1)')
	assert approx(cr.get(0, 0) as f64, 5, 1e-9)
	assert approx(cr.get(1, 1) as f64, 2, 1e-9)

	cc := eval_arr('CHOOSECOLS({1,2,3;4,5,6}, -1, 1)')
	assert approx(cc.get(0, 0) as f64, 3, 1e-9)
	assert approx(cc.get(1, 1) as f64, 4, 1e-9)

	ex := eval_arr('EXPAND({1,2}, 2, 3, 9)')
	assert ex.rows == 2 && ex.cols == 3
	assert approx(ex.get(1, 2) as f64, 9, 1e-9)

	ts := eval_arr('TEXTSPLIT("a,b;c,d", ",", ";")')
	assert ts.rows == 2 && ts.cols == 2
	assert (ts.get(0, 1) as string) == 'b'
	assert (ts.get(1, 0) as string) == 'c'

	assert eval_str('VALUETOTEXT("hi", 1)') == '"hi"'
	assert eval_str('ARRAYTOTEXT({1,2;3,4}, 1)') == '{1,2;3,4}'

	ra := eval_arr('RANDARRAY(2, 3, 10, 20, TRUE)')
	assert ra.rows == 2 && ra.cols == 3
	for v in ra.data {
		fv := v as f64
		assert fv >= 10 && fv <= 20 && fv == math.floor(fv)
	}
}

fn test_regex_and_url() {
	v1 := eval_any('REGEXMATCH("Order-12345", "[0-9]+")')
	assert v1 is bool && (v1 as bool) == true
	v2 := eval_any('REGEXMATCH("hello", "[0-9]+")')
	assert v2 is bool && (v2 as bool) == false
	assert eval_str('REGEXEXTRACT("Order-12345-end", "[0-9]+")') == '12345'
	assert eval_str('REGEXREPLACE("a1b2c3", "[0-9]", "X")') == 'aXbXcX'
	assert eval_str('REGEXREPLACE("a1b2c3", "[0-9]", "X", 2)') == 'a1bXc3'
	assert eval_str('ENCODEURL("a b+c")') == 'a%20b%2Bc'
}

fn test_matrix_functions() {
	// [[1,2],[3,4]] * [[2,0],[1,2]] = [[4,4],[10,8]]
	mm := eval_arr('MMULT({1,2;3,4}, {2,0;1,2})')
	assert mm.rows == 2 && mm.cols == 2
	assert approx(mm.get(0, 0) as f64, 4, 1e-9)
	assert approx(mm.get(0, 1) as f64, 4, 1e-9)
	assert approx(mm.get(1, 0) as f64, 10, 1e-9)
	assert approx(mm.get(1, 1) as f64, 8, 1e-9)

	assert approx(eval_num('MDETERM({1,2;3,4})'), -2.0, 1e-9)

	inv := eval_arr('MINVERSE({4,7;2,6})')
	assert approx(inv.get(0, 0) as f64, 0.6, 1e-9)
	assert approx(inv.get(0, 1) as f64, -0.7, 1e-9)
	assert approx(inv.get(1, 0) as f64, -0.2, 1e-9)
	assert approx(inv.get(1, 1) as f64, 0.4, 1e-9)

	mu := eval_arr('MUNIT(3)')
	assert mu.rows == 3 && mu.cols == 3
	assert approx(mu.get(1, 1) as f64, 1, 1e-9)
	assert approx(mu.get(0, 2) as f64, 0, 1e-9)
}

fn test_database_functions() {
	mut ctx := &ModCtx{}
	// Database A1:C5
	ctx.put('A1', 'Tree')
	ctx.put('B1', 'Height')
	ctx.put('C1', 'Yield')
	ctx.put('A2', 'Apple')
	ctx.put('B2', 18.0)
	ctx.put('C2', 14.0)
	ctx.put('A3', 'Pear')
	ctx.put('B3', 12.0)
	ctx.put('C3', 10.0)
	ctx.put('A4', 'Apple')
	ctx.put('B4', 14.0)
	ctx.put('C4', 10.0)
	ctx.put('A5', 'Cherry')
	ctx.put('B5', 13.0)
	ctx.put('C5', 9.0)
	// Criteria E1:F2: Tree = Apple AND Height > 15
	ctx.put('E1', 'Tree')
	ctx.put('F1', 'Height')
	ctx.put('E2', 'Apple')
	ctx.put('F2', '>15')
	// Second criteria E4:E5: Tree = Apple
	ctx.put('E4', 'Tree')
	ctx.put('E5', 'Apple')

	mut ev := new_evaluator(ctx)
	assert approx(ev.calc('DSUM(A1:C5, "Yield", E4:E5)', 'Sheet1', 1, 1) as f64, 24.0, 1e-9)
	assert approx(ev.calc('DAVERAGE(A1:C5, "Height", E4:E5)', 'Sheet1', 1, 1) as f64, 16.0, 1e-9)
	assert approx(ev.calc('DCOUNT(A1:C5, "Yield", E4:E5)', 'Sheet1', 1, 1) as f64, 2.0, 1e-9)
	assert approx(ev.calc('DMAX(A1:C5, 2, E4:E5)', 'Sheet1', 1, 1) as f64, 18.0, 1e-9)
	assert approx(ev.calc('DMIN(A1:C5, 2, E4:E5)', 'Sheet1', 1, 1) as f64, 14.0, 1e-9)
	assert approx(ev.calc('DPRODUCT(A1:C5, "Yield", E4:E5)', 'Sheet1', 1, 1) as f64, 140.0, 1e-9)
	assert approx(ev.calc('DGET(A1:C5, "Yield", E1:F2)', 'Sheet1', 1, 1) as f64, 14.0, 1e-9)
}

fn test_statistical_distributions() {
	assert approx(eval_num('GAMMA(5)'), 24.0, 1e-9)
	assert approx(eval_num('GAMMALN(4)'), math.log(6.0), 1e-9)
	assert approx(eval_num('GAMMA.DIST(10, 9, 2, TRUE)'), 0.0680936347, 1e-6)
	assert approx(eval_num('GAMMA.INV(0.0680936347, 9, 2)'), 10.0, 1e-4)
	assert approx(eval_num('BETA.DIST(2, 8, 10, TRUE, 1, 3)'), 0.685470581, 1e-6)
	assert approx(eval_num('BETA.INV(0.685470581, 8, 10, 1, 3)'), 2.0, 1e-4)
	assert approx(eval_num('T.DIST(1.96, 60, TRUE)'), 0.9726875, 1e-5)
	assert approx(eval_num('T.DIST.2T(1.96, 60)'), 0.054625, 1e-4)
	assert approx(eval_num('T.INV.2T(0.05, 10)'), 2.22813885, 1e-5)
	assert approx(eval_num('CHISQ.DIST(18.307, 10, TRUE)'), 0.95, 1e-4)
	assert approx(eval_num('CHISQ.INV.RT(0.05, 10)'), 18.307038, 1e-4)
	assert approx(eval_num('F.DIST(15.20686, 6, 4, TRUE)'), 0.99, 1e-4)
	assert approx(eval_num('F.INV.RT(0.01, 6, 4)'), 15.20686, 1e-3)
	assert approx(eval_num('WEIBULL.DIST(105, 20, 100, TRUE)'), 0.929581, 1e-4)
	assert approx(eval_num('LOGNORM.DIST(4, 3.5, 1.2, TRUE)'), 0.0390835557, 1e-5)
	assert approx(eval_num('LOGNORM.INV(0.0390835557, 3.5, 1.2)'), 4.0, 1e-3)
	assert approx(eval_num('BINOM.INV(6, 0.5, 0.75)'), 4.0, 1e-9)
	assert approx(eval_num('CONFIDENCE.NORM(0.05, 2.5, 50)'), 0.6929519, 1e-5)
	assert approx(eval_num('FISHER(0.75)'), 0.97295507, 1e-6)
	assert approx(eval_num('FISHERINV(0.97295507)'), 0.75, 1e-6)
	assert approx(eval_num('PERMUTATIONA(3, 2)'), 9.0, 1e-9)
	assert approx(eval_num('COMBINA(4, 3)'), 20.0, 1e-9)
	assert approx(eval_num('PHI(0)'), 0.39894228, 1e-6)
	assert approx(eval_num('GAUSS(2)'), 0.47724987, 1e-6)
	assert approx(eval_num('TRIMMEAN({4,5,6,7,2,3,4,5,1,2,3}, 0.2)'), 3.77777778, 1e-6)
	assert approx(eval_num('AGGREGATE(9, 6, {10, 20, #DIV/0!, 30})'), 60.0, 1e-9)

	lin := eval_arr('LINEST({3,5,7,9}, {1,2,3,4})')
	assert approx(lin.get(0, 0) as f64, 2.0, 1e-9)
	assert approx(lin.get(0, 1) as f64, 1.0, 1e-9)

	freq := eval_arr('FREQUENCY({79,85,78,85,50,81,95,88,97}, {70,79,89})')
	assert freq.rows == 4 && freq.cols == 1
	assert approx(freq.get(0, 0) as f64, 1, 1e-9)
	assert approx(freq.get(1, 0) as f64, 2, 1e-9)
	assert approx(freq.get(2, 0) as f64, 4, 1e-9)
	assert approx(freq.get(3, 0) as f64, 2, 1e-9)
}

fn test_engineering_and_financial_ext() {
	assert eval_str('COMPLEX(3, 4)') == '3+4i'
	assert approx(eval_num('IMREAL("3+4i")'), 3.0, 1e-9)
	assert approx(eval_num('IMAGINARY("3+4i")'), 4.0, 1e-9)
	assert approx(eval_num('IMABS("3+4i")'), 5.0, 1e-9)
	assert eval_str('IMCONJUGATE("3+4i")') == '3-4i'
	assert eval_str('IMSUM("3+4i", "5-3i")') == '8+i'
	assert eval_str('IMPRODUCT("3+4i", "5-3i")') == '27+11i'
	assert eval_str('IMDIV("-238+240i", "10+24i")') == '5+12i'
	assert eval_str('IMSQRT("3+4i")') == '2+i'

	assert approx(eval_num('ERF(0.745)'), 0.70792892, 1e-6)
	assert approx(eval_num('ERFC(1)'), 0.15729921, 1e-6)
	assert eval_str('BIN2HEX("11111011", 4)') == '00FB'
	assert eval_str('HEX2BIN("F", 8)') == '00001111'
	assert eval_str('OCT2HEX("100", 4)') == '0040'

	// CONVERT across domains + SI prefixes
	assert approx(eval_num('CONVERT(100, "C", "F")'), 212.0, 1e-9)
	assert approx(eval_num('CONVERT(1, "km", "m")'), 1000.0, 1e-9)
	assert approx(eval_num('CONVERT(1, "lbm", "kg")'), 0.45359237, 1e-7)
	assert approx(eval_num('CONVERT(1, "Kibyte", "byte")'), 1024.0, 1e-9)

	// Extended financial
	assert approx(eval_num('FVSCHEDULE(1, {0.09, 0.11, 0.1})'), 1.33089, 1e-5)
	assert approx(eval_num('PDURATION(0.025, 2000, 2200)'), 3.8598, 1e-3)
	assert approx(eval_num('RRI(8, 10000, 11000)'), 0.011985, 1e-5)
	assert approx(eval_num('DOLLARDE(1.02, 16)'), 1.125, 1e-9)
	assert approx(eval_num('DOLLARFR(1.125, 16)'), 1.02, 1e-9)
	assert approx(eval_num('VDB(2400, 300, 10, 0, 1)'), 480.0, 1e-6)
}
