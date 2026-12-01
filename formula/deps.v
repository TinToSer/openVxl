module formula

import openvxl.coord

// CellDep describes a single cell or range dependency found in a formula.
pub struct CellDep {
pub:
	sheet     string // empty means same sheet as the formula cell
	end_sheet string // non-empty for 3-D sheet references
	range     coord.Range
}

// dependencies parses `src` and returns every direct cell/range reference and
// defined-name reference inside it.
pub fn dependencies(src string) !([]CellDep, []string) {
	e := parse(src)!
	mut deps := []CellDep{}
	mut names := []string{}
	collect_deps(e, mut deps, mut names)
	return deps, names
}

fn collect_deps(e Expr, mut deps []CellDep, mut names []string) {
	match e {
		RefExpr {
			deps << CellDep{
				sheet: if e.has_sheet { e.sheet } else { '' }
				range: e.r
			}
		}
		Ref3DExpr {
			deps << CellDep{
				sheet:     e.first_sheet
				end_sheet: e.last_sheet
				range:     e.r
			}
		}
		NameExpr {
			if e.name !in names {
				names << e.name
			}
		}
		Unary {
			collect_deps(e.e, mut deps, mut names)
		}
		Postfix {
			collect_deps(e.e, mut deps, mut names)
		}
		Binary {
			collect_deps(e.l, mut deps, mut names)
			collect_deps(e.r, mut deps, mut names)
		}
		Call {
			for a in e.args {
				collect_deps(a, mut deps, mut names)
			}
		}
		Invoke {
			collect_deps(e.callee, mut deps, mut names)
			for a in e.args {
				collect_deps(a, mut deps, mut names)
			}
		}
		ArrayLit {
			for row in e.rows {
				for cell in row {
					collect_deps(cell, mut deps, mut names)
				}
			}
		}
		else {}
	}
}
