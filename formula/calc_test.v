module formula

import math
import openvxl.coord

// MapCtx is a tiny in-memory workbook used to test the engine.
struct MapCtx {
mut:
	cells map[string]Value
	names map[string]string
}

fn (mut c MapCtx) cell(sheet string, row int, col int) Value {
	return c.cells['${sheet}!${row},${col}'] or { Blank{} }
}

fn (mut c MapCtx) used_range(sheet string) (int, int) {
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

fn (mut c MapCtx) sheet_exists(name string) bool {
	return name == 'Sheet1' || name == 'Data' || name == 'My Sheet'
}

fn (mut c MapCtx) resolve_name(name string, sheet string) ?string {
	return c.names[name.to_lower()] or { return none }
}

fn (mut c MapCtx) put(ref string, v Value) {
	r := coord.parse_cell_ref(ref) or { panic(err) }
	c.cells['Sheet1!${r.row},${r.col}'] = v
}

fn fixture() &MapCtx {
	mut c := &MapCtx{}
	for i, v in [10.0, 20, 30, 40, 50] {
		c.put('A${i + 1}', v)
	}
	for i, v in ['apple', 'banana', 'avocado', 'cherry', 'apricot'] {
		c.put('B${i + 1}', v)
	}
	for i in 0 .. 5 {
		c.put('C${i + 1}', f64(i + 1))
	}
	c.put('D1', true)
	c.put('E1', 'text')
	c.put('F1', 'x')
	c.put('F2', 5.0)
	c.put('G1', 'Key')
	c.put('G2', 'k1')
	c.put('G3', 'k2')
	c.put('G4', 'k3')
	c.put('H1', 'Val')
	c.put('H2', 100.0)
	c.put('H3', 200.0)
	c.put('H4', 300.0)
	c.names['rate'] = 'Sheet1!$C$2'
	c.names['pair'] = 'Sheet1!$A$1:$A$3'
	return c
}

fn run(src string) Value {
	mut ctx := fixture()
	mut ev := new_evaluator(ctx)
	ev.now = 45000.5
	return ev.calc(src, 'Sheet1', 10, 10)
}

// Fails collects every failed expectation of a test so one run reports them all.
struct Fails {
mut:
	msgs []string
}

fn (mut f Fails) eq(src string, want f64) {
	v := run(src)
	if v is f64 {
		if math.abs(v - want) >= 1e-6 * (1 + math.abs(want)) {
			f.msgs << '${src} = ${v}, want ${want}'
		}
	} else {
		f.msgs << '${src} -> expected a number, got ${v}'
	}
}

fn (mut f Fails) eqs(src string, want string) {
	v := run(src)
	if v is string {
		if v != want {
			f.msgs << '${src} = "${v}", want "${want}"'
		}
	} else {
		f.msgs << '${src} -> expected text, got ${v}'
	}
}

fn (mut f Fails) is_error(src string, kind ErrKind) {
	v := run(src)
	if v is FErr {
		if v.kind != kind {
			f.msgs << '${src}: error ${v.kind.text()}, want ${kind.text()}'
		}
	} else {
		f.msgs << '${src}: expected ${kind.text()}, got ${v}'
	}
}

fn (mut f Fails) truth(src string, want bool) {
	v := run(src)
	if v is bool {
		if v != want {
			f.msgs << '${src} = ${v}, want ${want}'
		}
	} else {
		f.msgs << '${src}: expected a boolean, got ${v}'
	}
}

fn (f &Fails) done() {
	assert f.msgs.len == 0, '\n' + f.msgs.join('\n')
}

fn test_operators_and_precedence() {
	mut f := Fails{}
	f.eq('1+2*3', 7)
	f.eq('(1+2)*3', 9)
	f.eq('2^3^2', 64) // left associative in Excel
	f.eq('-2^2', 4) // unary minus binds tighter than ^
	f.eq('10/4', 2.5)
	f.eq('5%', 0.05)
	f.eq('200*5%', 10)
	f.eq('-A1+A2', 10)
	f.eq('"5"+1', 6)
	f.eq('TRUE+1', 2)
	f.eq('2^-1', 0.5)
	f.eqs('"a"&"b"&1', 'ab1')
	f.eqs('1/3&""', '0.333333333333333')
	f.truth('1=1', true)
	f.truth('"a"="A"', true)
	f.truth('"a"<"B"', true)
	f.truth('1<"a"', true) // numbers sort before text
	f.truth('"a"<TRUE', true) // text sorts before logical
	f.truth('A1<>A2', true)
	f.truth('A1>=10', true)
	f.is_error('1/0', .div0)
	f.is_error('"a"+1', .value)
	f.is_error('0^0', .num)
	f.is_error('(-8)^(1/3)', .num)
	f.done()
}

fn test_references_names_and_arrays() {
	mut f := Fails{}
	f.eq('SUM(A1:A5)', 150)
	f.eq('SUM(A1:A5, 1, "2", TRUE)', 154) // direct text/bools coerce; ranges ignore text
	f.eq('SUM(B1:B5)', 0)
	f.eq('SUM(Sheet1!A1:A2)', 30)
	f.eq('SUM(rate)', 2)
	f.eq('SUM(pair)', 60)
	f.eq('rate*10', 20)
	f.eq('SUM(A:A)', 150)
	f.eq('SUM(1:1)', 11) // A1 + C1
	f.eq('SUM({1,2;3,4})', 10)
	f.eq('SUMPRODUCT({1,2,3},{4,5,6})', 32)
	f.eq('SUMPRODUCT((A1:A5>25)*(C1:C5))', 12)
	f.eq('SUM(A1:A3*2)', 120)
	f.eq('COUNT({1,"a",3})', 2)
	f.is_error('Nope!A1', .ref)
	f.is_error('undefined_name', .name)
	f.is_error('NOSUCHFUNC(1)', .name)
	f.eq('ROWS(A1:A5)', 5)
	f.eq('COLUMNS(A1:C1)', 3)
	f.eq('ROW()', 10)
	f.eq('COLUMN()', 10)
	f.eq('ROW(C7)', 7)
	f.eq('SUM(OFFSET(A1,1,0,2,1))', 50)
	f.eq('SUM(INDIRECT("A1:A2"))', 30)
	f.eqs('ADDRESS(5,3)', '\$C\$5')
	f.eqs('ADDRESS(5,3,4)', 'C5')
	f.eqs('ADDRESS(1,1,1,TRUE,"My Sheet")', "'My Sheet'!\$A\$1")
	f.done()
}

fn test_math_functions() {
	mut f := Fails{}
	f.eq('ROUND(2.5,0)', 3)
	f.eq('ROUND(-2.5,0)', -3)
	f.eq('ROUND(2.675,2)', 2.68)
	f.eq('ROUND(1234.5678,-2)', 1200)
	f.eq('ROUNDDOWN(-1.99,0)', -1)
	f.eq('ROUNDUP(1.01,0)', 2)
	f.eq('ROUNDUP(-1.01,0)', -2)
	f.eq('TRUNC(8.9)', 8)
	f.eq('TRUNC(-8.9)', -8)
	f.eq('INT(-1.5)', -2)
	f.eq('MOD(-3,2)', 1)
	f.eq('MOD(3,-2)', -1)
	f.eq('MOD(10,3)', 1)
	f.eq('POWER(2,10)', 1024)
	f.eq('SQRT(16)', 4)
	f.eq('ABS(-7.5)', 7.5)
	f.eq('SIGN(-3)', -1)
	f.eq('CEILING(2.5,1)', 3)
	f.eq('FLOOR(2.5,1)', 2)
	f.eq('CEILING(-2.5,-2)', -4)
	f.eq('MROUND(10,3)', 9)
	f.eq('EVEN(3)', 4)
	f.eq('ODD(2)', 3)
	f.eq('EVEN(-1)', -2)
	f.eq('FACT(5)', 120)
	f.eq('COMBIN(5,2)', 10)
	f.eq('PERMUT(5,2)', 20)
	f.eq('GCD(12,18)', 6)
	f.eq('LCM(4,6)', 12)
	f.eq('QUOTIENT(7,2)', 3)
	f.eq('LN(EXP(2))', 2)
	f.eq('LOG(8,2)', 3)
	f.eq('LOG10(1000)', 3)
	f.eq('SIN(0)', 0)
	f.eq('COS(0)', 1)
	f.eq('DEGREES(PI())', 180)
	f.eq('ATAN2(1,1)', math.pi / 4)
	f.eq('SUMSQ(3,4)', 25)
	f.eq('PRODUCT(2,3,4)', 24)
	f.eq('SUMIF(A1:A5,">25")', 120)
	f.eq('SUMIF(B1:B5,"a*",A1:A5)', 90)
	f.eq('SUMIFS(A1:A5,B1:B5,"a*",C1:C5,">1")', 80)
	f.eq('SUBTOTAL(9,A1:A5)', 150)
	f.eqs('ROMAN(1994)', 'MCMXCIV')
	f.eq('ARABIC("MCMXCIV")', 1994)
	f.eqs('BASE(255,16)', 'FF')
	f.eq('DECIMAL("FF",16)', 255)
	f.eq('BITAND(12,10)', 8)
	f.eq('BITOR(12,10)', 14)
	f.eq('BITXOR(12,10)', 6)
	f.eqs('DEC2BIN(10)', '1010')
	f.eqs('DEC2HEX(255)', 'FF')
	f.eq('HEX2DEC("FF")', 255)
	f.eq('BIN2DEC("1010")', 10)
	f.is_error('SQRT(-1)', .num)
	f.is_error('LN(0)', .num)
	f.is_error('MOD(1,0)', .div0)
	f.done()
}

fn test_logical_and_info() {
	mut f := Fails{}
	f.eq('IF(A1>5,1,2)', 1)
	f.eq('IF(A1>50,1,2)', 2)
	f.truth('IF(FALSE,1)', false)
	f.eq('IF(1,,5)', 0) // omitted branch yields 0
	f.eq('IFERROR(1/0,99)', 99)
	f.eq('IFERROR(5,99)', 5)
	f.eq('IFNA(NA(),7)', 7)
	f.is_error('IFNA(1/0,7)', .div0)
	f.eq('IFS(A1>100,1,A1>5,2,TRUE,3)', 2)
	f.done()
}

fn test_logical_bools() {
	mut f := Fails{}
	f.truth('AND(TRUE,1,A1>5)', true)
	f.truth('AND(TRUE,FALSE)', false)
	f.truth('OR(FALSE,0,A1>50)', false)
	f.truth('OR(FALSE,A1>5)', true)
	f.truth('NOT(FALSE)', true)
	f.truth('XOR(TRUE,TRUE,TRUE)', true)
	f.truth('ISBLANK(Z99)', true)
	f.truth('ISBLANK(A1)', false)
	f.truth('ISNUMBER(A1)', true)
	f.truth('ISNUMBER("1")', false)
	f.truth('ISTEXT(B1)', true)
	f.truth('ISLOGICAL(D1)', true)
	f.truth('ISERROR(1/0)', true)
	f.truth('ISERR(NA())', false)
	f.truth('ISNA(NA())', true)
	f.truth('ISEVEN(4)', true)
	f.truth('ISODD(4)', false)
	f.truth('ISREF(A1)', true)
	f.truth('ISREF(5)', false)
	f.eq('N(TRUE)', 1)
	f.eq('N("x")', 0)
	f.eq('TYPE(A1)', 1)
	f.eq('TYPE(B1)', 2)
	f.eq('TYPE(D1)', 4)
	f.eq('TYPE(A1:A2)', 64)
	f.eq('ERROR.TYPE(1/0)', 2)
	f.eqs('SWITCH(2,1,"a",2,"b","z")', 'b')
	f.eqs('SWITCH(9,1,"a",2,"b","z")', 'z')
	f.eqs('CHOOSE(2,"x","y","z")', 'y')
	f.done()
}

fn test_text_functions() {
	mut f := Fails{}
	f.eqs('LEFT("hello",2)', 'he')
	f.eqs('RIGHT("hello",3)', 'llo')
	f.eqs('MID("hello",2,3)', 'ell')
	f.eqs('LEFT("hello")', 'h')
	f.eq('LEN("héllo")', 5)
	f.eqs('UPPER("abc")&LOWER("DEF")', 'ABCdef')
	f.eqs('PROPER("hello wORLD-foo bar")', 'Hello World-Foo Bar')
	f.eqs('TRIM("  a   b  ")', 'a b')
	f.eqs('REPT("ab",3)', 'ababab')
	f.eqs('SUBSTITUTE("a-b-c","-","+")', 'a+b+c')
	f.eqs('SUBSTITUTE("a-b-c","-","+",2)', 'a-b+c')
	f.eqs('REPLACE("abcdef",2,3,"X")', 'aXef')
	f.eq('FIND("l","hello")', 3)
	f.eq('FIND("l","hello",4)', 4)
	f.eq('SEARCH("L*O","hello")', 3)
	f.eq('SEARCH("?e","hello")', 1)
	f.is_error('FIND("z","hello")', .value)
	f.is_error('FIND("L","hello")', .value) // case sensitive
	f.eqs('CONCAT("a",B1,1)', 'aapple1')
	f.eqs('CONCATENATE("a","b")', 'ab')
	f.eqs('TEXTJOIN(",",TRUE,"a","","b")', 'a,b')
	f.eqs('TEXTJOIN("-",FALSE,"a","","b")', 'a--b')
	f.eqs('TEXTJOIN("/",TRUE,B1:B3)', 'apple/banana/avocado')
	f.eqs('TEXT(1234.5,"#,##0.00")', '1,234.50')
	f.eqs('TEXT(0.256,"0.0%")', '25.6%')
	f.eqs('TEXT(45351,"yyyy-mm-dd")', '2024-02-29')
	f.eqs('TEXT(45351,"dddd")', 'Thursday')
	f.eqs('TEXT(5,"000")', '005')
	f.eqs('FIXED(1234.567,1)', '1,234.6')
	f.eqs('FIXED(1234.567,0,TRUE)', '1235')
	f.eqs('DOLLAR(1234.5)', '\$1,234.50')
	f.eqs('DOLLAR(-5,0)', '(\$5)')
	f.eq('VALUE("1,234.5")', 1234.5)
	f.eq('VALUE("50%")', 0.5)
	f.eq('VALUE("2024-02-29")', 45351)
	f.eq('NUMBERVALUE("1.234,5",",",".")', 1234.5)
	f.eq('CODE("A")', 65)
	f.eqs('CHAR(66)', 'B')
	f.eqs('UNICHAR(9731)', '☃')
	f.truth('EXACT("a","A")', false)
	f.truth('EXACT("a","a")', true)
	f.eqs('T("x")', 'x')
	f.eqs('T(5)', '')
	f.eqs('TEXTBEFORE("a-b-c","-")', 'a')
	f.eqs('TEXTAFTER("a-b-c","-")', 'b-c')
	f.eqs('TEXTAFTER("a-b-c","-",2)', 'c')
	f.eqs('TEXTBEFORE("a-b-c","-",-1)', 'a-b')
	f.eqs('CLEAN("a" & CHAR(7) & "b")', 'ab')
	f.done()
}

fn test_lookup_functions() {
	mut f := Fails{}
	f.eqs('VLOOKUP("k2",G2:H4,1,FALSE)', 'k2')
	f.eq('VLOOKUP("k2",G2:H4,2,FALSE)', 200)
	f.eq('VLOOKUP("k3",G2:H4,2,0)', 300)
	f.is_error('VLOOKUP("zz",G2:H4,2,FALSE)', .na)
	f.is_error('VLOOKUP("k1",G2:H4,3,FALSE)', .ref)
	f.eq('VLOOKUP(25,A1:C5,3)', 2) // approximate: largest value <= 25 is 20
	f.is_error('VLOOKUP(5,A1:C5,3)', .na)
	f.eq('HLOOKUP("Val",G1:H4,2,FALSE)', 100)
	f.eq('MATCH(30,A1:A5,0)', 3)
	f.eq('MATCH(35,A1:A5,1)', 3)
	f.eq('MATCH("b*",B1:B5,0)', 2)
	f.is_error('MATCH(99,A1:A5,0)', .na)
	f.eq('INDEX(A1:A5,3)', 30)
	f.eq('INDEX(A1:C5,2,3)', 2)
	f.eq('SUM(INDEX(A1:C5,0,3))', 15)
	f.eq('SUM(INDEX(A1:C5,2,0))', 20 + 2)
	f.eq('INDEX(A1:A5,MATCH(40,A1:A5,0))', 40)
	f.eq('XLOOKUP("k2",G2:G4,H2:H4)', 200)
	f.eq('XLOOKUP("zz",G2:G4,H2:H4,-1)', -1)
	f.eq('XLOOKUP(25,A1:A5,C1:C5,0,-1)', 2)
	f.eq('XLOOKUP(25,A1:A5,C1:C5,0,1)', 3)
	f.eq('XMATCH(30,A1:A5)', 3)
	f.eq('LOOKUP(35,A1:A5,C1:C5)', 3)
	f.eq('SUM(TRANSPOSE(A1:A3))', 60)
	f.eq('ROWS(TRANSPOSE(A1:C1))', 3)
	f.eq('SUM(SEQUENCE(4))', 10)
	f.eq('INDEX(SORT(A1:A5,1,-1),1)', 50)
	f.eq('ROWS(UNIQUE({1;1;2;3;3}))', 3)
	f.eq('ROWS(FILTER(A1:A5,A1:A5>25))', 3)
	f.done()
}

fn test_statistics() {
	mut f := Fails{}
	f.eq('AVERAGE(A1:A5)', 30)
	f.eq('AVERAGE(A1:A5,B1:B5)', 30) // text in ranges is ignored
	f.eq('AVERAGEA(1,TRUE)', 1)
	f.eq('AVERAGEA({1,"x",TRUE})', 2.0 / 3.0)
	f.eq('COUNT(A1:A5,B1:B5)', 5)
	f.eq('COUNTA(A1:F1)', 6)
	f.eq('COUNTBLANK(A1:A5)', 0)
	f.eq('COUNTIF(A1:A5,">25")', 3)
	f.eq('COUNTIF(B1:B5,"a*")', 3)
	f.eq('COUNTIF(B1:B5,"banana")', 1)
	f.eq('COUNTIF(A1:A5,30)', 1)
	f.eq('COUNTIF(A1:A5,"<>30")', 4)
	f.eq('COUNTIFS(A1:A5,">15",B1:B5,"a*")', 2)
	f.eq('AVERAGEIF(A1:A5,">25")', 40)
	f.eq('MAX(A1:A5)', 50)
	f.eq('MIN(A1:A5)', 10)
	f.eq('MAXIFS(A1:A5,C1:C5,"<4")', 30)
	f.eq('MINIFS(A1:A5,C1:C5,">2")', 30)
	f.eq('MEDIAN(1,2,3,4)', 2.5)
	f.eq('MEDIAN(A1:A5)', 30)
	f.eq('MODE(1,2,2,3)', 2)
	f.is_error('MODE(1,2,3)', .na)
	f.eq('LARGE(A1:A5,2)', 40)
	f.eq('SMALL(A1:A5,2)', 20)
	f.eq('RANK(30,A1:A5)', 3)
	f.eq('RANK(30,A1:A5,1)', 3)
	f.eq('PERCENTILE({1,2,3,4},0.3)', 1.9)
	f.eq('QUARTILE({1,2,3,4,5,6,7,8},1)', 2.75)
	f.eq('PERCENTILE.EXC({1,2,3,4},0.3)', 1.5)
	f.eq('STDEV.S({2,4,4,4,5,5,7,9})', 2.138089935)
	f.eq('STDEV.P({2,4,4,4,5,5,7,9})', 2)
	f.eq('VAR.P({2,4,4,4,5,5,7,9})', 4)
	f.eq('VAR({1,2,3,4})', 1.6666666667)
	f.eq('SLOPE({2,4,6},{1,2,3})', 2)
	f.eq('INTERCEPT({2,4,6},{1,2,3})', 0)
	f.eq('FORECAST(4,{2,4,6},{1,2,3})', 8)
	f.eq('CORREL({1,2,3},{2,4,6})', 1)
	f.eq('RSQ({1,2,3},{2,4,7})', 0.9868421)
	f.eq('COVARIANCE.P({1,2,3},{2,4,6})', 4.0 / 3.0)
	f.eq('GEOMEAN(2,8)', 4)
	f.eq('HARMEAN(2,2)', 2)
	f.eq('AVEDEV({1,2,3})', 2.0 / 3.0)
	f.eq('DEVSQ({1,2,3})', 2)
	f.eq('NORM.S.DIST(1.96,TRUE)', 0.9750021)
	f.eq('NORM.S.DIST(0,FALSE)', 0.3989423)
	f.eq('NORM.S.INV(0.975)', 1.959964)
	f.eq('NORM.DIST(42,40,1.5,TRUE)', 0.9087888)
	f.eq('NORM.INV(0.9087888,40,1.5)', 42)
	f.eq('STANDARDIZE(42,40,1.5)', 1.3333333)
	f.eq('POISSON.DIST(2,5,FALSE)', 0.0842242)
	f.eq('POISSON.DIST(2,5,TRUE)', 0.1246520)
	f.eq('BINOM.DIST(6,10,0.5,FALSE)', 0.2050781)
	f.eq('EXPON.DIST(0.2,10,TRUE)', 0.8646647)
	f.done()
}

fn test_dates() {
	mut f := Fails{}
	f.eq('DATE(2024,2,29)', 45351)
	f.eq('DATE(2024,14,1)', 45689) // month overflow rolls the year
	f.eq('DATE(2024,1,0)', 45291) // day 0 = last day of previous month
	f.eq('YEAR(45351)', 2024)
	f.eq('MONTH(45351)', 2)
	f.eq('DAY(45351)', 29)
	f.eq('WEEKDAY(45351)', 5) // Thursday
	f.eq('WEEKDAY(45351,2)', 4)
	f.eq('WEEKDAY(45351,3)', 3)
	f.eq('HOUR(0.75)', 18)
	f.eq('MINUTE(0.5+1/1440*7)', 7)
	f.eq('SECOND(1/86400*30)', 30)
	f.eq('TIME(18,30,0)', 0.7708333333)
	f.eq('EDATE(DATE(2024,1,31),1)', 45351)
	f.eq('EDATE(DATE(2024,3,31),-1)', 45351)
	f.eq('EOMONTH(DATE(2024,1,15),0)', 45322)
	f.eq('EOMONTH(DATE(2024,1,15),1)', 45351)
	f.eq('DAYS(DATE(2024,3,1),DATE(2024,2,1))', 29)
	f.eq('DAYS360(DATE(2024,1,31),DATE(2024,3,31))', 60)
	f.eq('DATEDIF(DATE(2020,1,1),DATE(2024,3,15),"Y")', 4)
	f.eq('DATEDIF(DATE(2020,1,1),DATE(2024,3,15),"M")', 50)
	f.eq('DATEDIF(DATE(2020,1,1),DATE(2024,3,15),"YM")', 2)
	f.eq('DATEDIF(DATE(2020,1,1),DATE(2024,3,15),"MD")', 14)
	f.eq('NETWORKDAYS(DATE(2024,1,1),DATE(2024,1,31))', 23)
	f.eq('NETWORKDAYS(DATE(2024,1,1),DATE(2024,1,31),DATE(2024,1,15))', 22)
	f.eq('WORKDAY(DATE(2024,1,1),10)', 45306)
	f.eq('WEEKNUM(DATE(2024,1,1))', 1)
	f.eq('WEEKNUM(DATE(2024,12,30),21)', 1)
	f.eq('ISOWEEKNUM(DATE(2021,1,3))', 53)
	f.eq('ISOWEEKNUM(DATE(2024,2,29))', 9)
	f.eq('YEARFRAC(DATE(2024,1,1),DATE(2024,7,1))', 0.5)
	f.eq('DATEVALUE("2024-02-29")', 45351)
	f.eq('DATEVALUE("2/29/2024")', 45351)
	f.eq('DATEVALUE("29-Feb-2024")', 45351)
	f.eq('TIMEVALUE("6:30 PM")', 0.7708333333)
	f.eq('TODAY()', 45000)
	f.eq('NOW()', 45000.5)
	f.done()
}

fn test_financial_docs_examples() {
	mut f := Fails{}
	// worked examples from Microsoft's function documentation
	f.eq('PMT(0.08/12,10,10000)', -1037.032089)
	f.eq('PMT(0.05/12,360,200000)', -1073.643246)
	f.eq('FV(0.06/12,10,-200,-500,1)', 2581.403374)
	f.eq('PV(0.08/12,20*12,500,0,0)', -59777.14585)
	f.eq('NPER(0.12/12,-100,-1000,10000,1)', 59.67386567)
	f.eq('RATE(48,-200,8000)', 0.0077014725)
	f.eq('IPMT(0.1/12,1,36,8000)', -66.66666667)
	f.eq('PPMT(0.1/12,1,24,2000)', -75.62318600)
	f.eq('NPV(0.1,-10000,3000,4200,6800)', 1188.4434)
	f.eq('IRR({-70000,12000,15000,18000,21000,26000})', 0.0866309)
	f.eq('IRR({-70000,12000,15000,18000,21000},-0.1)', -0.0212448)
	f.eq('IRR({-100,50,60},0.1)', 0.06394102980498528)
	f.eq('SLN(30000,7500,10)', 2250)
	f.eq('SYD(30000,7500,10,1)', 4090.909091)
	f.eq('DDB(2400,300,3650,1)', 1.315068)
	f.eq('DB(1000000,100000,6,1,7)', 186083.3333)
	f.eq('EFFECT(0.0525,4)', 0.0535427)
	f.eq('NOMINAL(0.0535427,4)', 0.0525)
	f.eq('MIRR({-120000,39000,30000,21000,37000,46000},0.1,0.12)', 0.126094)
	f.eq('CUMIPMT(0.09/12,30*12,125000,1,1,0)', -937.5)
	f.done()
}

fn test_array_formula_results_keep_shape() {
	mut ctx := fixture()
	mut ev := new_evaluator(ctx)
	v := ev.calc_array('A1:A3*2', 'Sheet1', 1, 1)
	assert v is Array
	if v is Array {
		assert v.rows == 3 && v.cols == 1
		assert v.data[2] == Value(f64(60))
	}
	t := ev.calc_array('TRANSPOSE(A1:C1)', 'Sheet1', 1, 1)
	if t is Array {
		assert t.rows == 3 && t.cols == 1
	}
}

fn test_function_table_is_broad() {
	names := function_names()
	assert names.len >= 230, 'only ${names.len} functions registered'
	for must in ['SUM', 'VLOOKUP', 'XLOOKUP', 'IFERROR', 'TEXTJOIN', 'SUMIFS', 'COUNTIFS', 'INDEX',
		'MATCH', 'PMT', 'NETWORKDAYS', 'STDEV.S', 'NORM.DIST', 'EOMONTH', 'SORT', 'FILTER'] {
		assert must in names, '${must} missing'
	}
}

fn test_garbage_formulas_never_panic() {
	for f in ['', '=', '(', ')', 'SUM(', 'SUM(1,', '1+', '+', '*3', 'A1:', ':A1', '"unterminated',
		'{1,2', '1 2', 'SUM(A1:A5', 'IF(,,)', 'A1:B2:C3', '#REF!+1', 'LEFT()', 'INDEX()', '1/0/0',
		'SUM((((1))))', 'ROW(1)', 'OFFSET(A1,-5,0)', 'INDIRECT("")', 'DATE(1,1,1)', '1E400',
		'"a"*"b"'] {
		_ = run(f)
	}
}
