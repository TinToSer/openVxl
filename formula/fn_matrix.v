module formula

import math

// ---------------------------------------------------------------- Matrix & Linear Algebra

fn array_to_matrix(a Array) !([][]f64) {
	mut mat := [][]f64{len: a.rows}
	for r in 0 .. a.rows {
		mut row := []f64{len: a.cols}
		for c in 0 .. a.cols {
			v := a.get(r, c)
			match v {
				f64 { row[c] = v }
				FErr { return error(v.kind.text()) }
				else { return error('#VALUE!') }
			}
		}
		mat[r] = row
	}
	return mat
}

fn fn_mmult(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	b := ev.range_array(args[1])!
	if a.cols != b.rows {
		return error('#VALUE!')
	}
	ma := array_to_matrix(a)!
	mb := array_to_matrix(b)!
	mut out := new_array(a.rows, b.cols)
	for i in 0 .. a.rows {
		for j in 0 .. b.cols {
			mut sum := 0.0
			for k in 0 .. a.cols {
				sum += ma[i][k] * mb[k][j]
			}
			out.set(i, j, fin(sum))
		}
	}
	return out
}

fn fn_mdeterm(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	if a.rows != a.cols {
		return error('#VALUE!')
	}
	n := a.rows
	mut m := array_to_matrix(a)!
	mut det := 1.0
	for col in 0 .. n {
		// Partial pivoting
		mut pivot := col
		mut max_val := math.abs(m[col][col])
		for row in col + 1 .. n {
			av := math.abs(m[row][col])
			if av > max_val {
				max_val = av
				pivot = row
			}
		}
		if max_val < 1e-15 {
			return Value(f64(0))
		}
		if pivot != col {
			m[col], m[pivot] = m[pivot], m[col]
			det = -det
		}
		det *= m[col][col]
		for row in col + 1 .. n {
			factor := m[row][col] / m[col][col]
			for k in col + 1 .. n {
				m[row][k] -= factor * m[col][k]
			}
		}
	}
	return fin(det)
}

fn fn_minverse(mut ev Evaluator, args []Expr) !Value {
	a := ev.range_array(args[0])!
	if a.rows != a.cols {
		return error('#VALUE!')
	}
	n := a.rows
	m := array_to_matrix(a)!
	// Augmented matrix [M | I]
	mut aug := [][]f64{len: n}
	for i in 0 .. n {
		mut row := []f64{len: 2 * n}
		for j in 0 .. n {
			row[j] = m[i][j]
		}
		row[n + i] = 1.0
		aug[i] = row
	}
	// Gauss-Jordan elimination with partial pivoting
	for col in 0 .. n {
		mut pivot := col
		mut max_val := math.abs(aug[col][col])
		for row in col + 1 .. n {
			av := math.abs(aug[row][col])
			if av > max_val {
				max_val = av
				pivot = row
			}
		}
		if max_val < 1e-15 {
			return error('#NUM!')
		}
		if pivot != col {
			aug[col], aug[pivot] = aug[pivot], aug[col]
		}
		div := aug[col][col]
		for j in 0 .. 2 * n {
			aug[col][j] /= div
		}
		for row in 0 .. n {
			if row == col {
				continue
			}
			factor := aug[row][col]
			if factor != 0 {
				for j in 0 .. 2 * n {
					aug[row][j] -= factor * aug[col][j]
				}
			}
		}
	}
	mut out := new_array(n, n)
	for i in 0 .. n {
		for j in 0 .. n {
			out.set(i, j, fin(aug[i][n + j]))
		}
	}
	return out
}

fn fn_munit(mut ev Evaluator, args []Expr) !Value {
	n := int(math.floor(ev.num(args[0])!))
	if n <= 0 {
		return error('#VALUE!')
	}
	mut out := new_array(n, n)
	for i in 0 .. n {
		for j in 0 .. n {
			out.set(i, j, if i == j { f64(1) } else { f64(0) })
		}
	}
	return out
}

fn reg_matrix(mut m map[string]FnSpec) {
	reg(mut m, 'MMULT', 2, 2, fn_mmult)
	reg(mut m, 'MDETERM', 1, 1, fn_mdeterm)
	reg(mut m, 'MINVERSE', 1, 1, fn_minverse)
	reg(mut m, 'MUNIT', 1, 1, fn_munit)
}
