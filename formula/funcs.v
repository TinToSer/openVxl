module formula

fn reg(mut m map[string]FnSpec, name string, min int, max int, f FnImpl) {
	m[name] = FnSpec{
		f:   f
		min: min
		max: max
	}
}

// build_functions assembles the function table.
fn build_functions() map[string]FnSpec {
	mut m := map[string]FnSpec{}
	reg_math(mut m)
	reg_stat(mut m)
	reg_logic(mut m)
	reg_text(mut m)
	reg_lookup(mut m)
	reg_date(mut m)
	reg_info(mut m)
	reg_fin(mut m)
	reg_modern(mut m)
	reg_matrix(mut m)
	reg_db(mut m)
	reg_dist(mut m)
	reg_eng(mut m)
	reg_fin_ext(mut m)
	return m
}

// function_names lists every supported function (sorted).
pub fn function_names() []string {
	mut names := build_functions().keys()
	names.sort()
	return names
}

// range_array evaluates an argument that must be a range or array.
fn (mut ev Evaluator) range_array(e Expr) !Array {
	v := ev.eval(e)
	match v {
		FErr {
			return error(v.kind.text())
		}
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

// ref_arg evaluates an argument that must be a reference.
fn (mut ev Evaluator) ref_arg(e Expr) !RangeRef {
	v := ev.eval(e)
	if v is RangeRef {
		return v
	}
	if v is FErr {
		return error(v.kind.text())
	}
	return error('#VALUE!')
}
