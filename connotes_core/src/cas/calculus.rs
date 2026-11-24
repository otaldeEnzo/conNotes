use std::collections::HashMap;

use super::algebra::{expand, extract_poly_coeffs, simplify_quiet};
use super::ast::{format_clean_float, AngleMode, Expr, LimitDir, MathConst};
use super::numeric::{eval_expr, integrate_numeric_simpson};
use super::steps::StepRecorder;

/// Symbolically differentiates `expr` with respect to `var` up to `order`.
pub fn differentiate(
    expr: &Expr,
    var: &str,
    order: u32,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<Expr, String> {
    let mut current = expr.clone();
    let effective_order = order.clamp(1, 6);
    for step_idx in 1..=effective_order {
        let raw_deriv = diff_once(&current, var)?;
        current = simplify_quiet(&raw_deriv, angle_mode);
        let title = if effective_order == 1 {
            "Derivacao simbolica".to_string()
        } else {
            format!("Derivada de ordem {step_idx}")
        };
        steps.push(
            title,
            current.to_latex(),
            format!("Aplicando regras de derivacao em relacao a {var}"),
        );
    }
    Ok(current)
}

pub fn diff_once(expr: &Expr, var: &str) -> Result<Expr, String> {
    match expr {
        Expr::Num(_) | Expr::Const(_) => Ok(Expr::Num(0.0)),
        Expr::Var(v) => Ok(if v == var {
            Expr::Num(1.0)
        } else {
            Expr::Num(0.0)
        }),
        Expr::Neg(a) => Ok(Expr::neg(diff_once(a, var)?)),
        Expr::Deg(a) => diff_once(a, var),
        Expr::Add(a, b) => Ok(Expr::add(diff_once(a, var)?, diff_once(b, var)?)),
        Expr::Sub(a, b) => Ok(Expr::sub(diff_once(a, var)?, diff_once(b, var)?)),
        Expr::Mul(a, b) => {
            // Product rule: (fg)' = f'g + fg'
            let da = diff_once(a, var)?;
            let db = diff_once(b, var)?;
            Ok(Expr::add(
                Expr::mul(da, (**b).clone()),
                Expr::mul((**a).clone(), db),
            ))
        }
        Expr::Div(a, b) => {
            // Quotient rule: (f/g)' = (f'g - fg') / g^2
            if !b.contains_var(var) {
                return Ok(Expr::div(diff_once(a, var)?, (**b).clone()));
            }
            let da = diff_once(a, var)?;
            let db = diff_once(b, var)?;
            Ok(Expr::div(
                Expr::sub(
                    Expr::mul(da, (**b).clone()),
                    Expr::mul((**a).clone(), db),
                ),
                Expr::pow((**b).clone(), Expr::Num(2.0)),
            ))
        }
        Expr::Pow(base, exp) => {
            let base_has = base.contains_var(var);
            let exp_has = exp.contains_var(var);
            if !base_has && !exp_has {
                Ok(Expr::Num(0.0))
            } else if base_has && !exp_has {
                // Power + chain rule: n * f^(n-1) * f'
                let df = diff_once(base, var)?;
                let new_exp = Expr::sub((**exp).clone(), Expr::Num(1.0));
                Ok(Expr::mul(
                    Expr::mul((**exp).clone(), Expr::pow((**base).clone(), new_exp)),
                    df,
                ))
            } else if !base_has && exp_has {
                // Exponential rule: a^g * ln(a) * g'
                let dg = diff_once(exp, var)?;
                if matches!(base.as_ref(), Expr::Const(MathConst::E)) {
                    Ok(Expr::mul(expr.clone(), dg))
                } else {
                    Ok(Expr::mul(
                        Expr::mul(expr.clone(), Expr::Func("ln".to_string(), vec![(**base).clone()])),
                        dg,
                    ))
                }
            } else {
                // Generalized power: (f^g)' = f^g * (g' * ln(f) + g * f'/f)
                let df = diff_once(base, var)?;
                let dg = diff_once(exp, var)?;
                let term1 = Expr::mul(dg, Expr::Func("ln".to_string(), vec![(**base).clone()]));
                let term2 = Expr::mul((**exp).clone(), Expr::div(df, (**base).clone()));
                Ok(Expr::mul(expr.clone(), Expr::add(term1, term2)))
            }
        }
        Expr::Func(name, args) if args.len() == 1 => {
            let u = &args[0];
            let du = diff_once(u, var)?;
            let outer = match name.as_str() {
                "sin" => Expr::Func("cos".to_string(), vec![u.clone()]),
                "cos" => Expr::neg(Expr::Func("sin".to_string(), vec![u.clone()])),
                "tan" => Expr::div(
                    Expr::Num(1.0),
                    Expr::pow(Expr::Func("cos".to_string(), vec![u.clone()]), Expr::Num(2.0)),
                ),
                "sec" => Expr::mul(
                    Expr::Func("sec".to_string(), vec![u.clone()]),
                    Expr::Func("tan".to_string(), vec![u.clone()]),
                ),
                "csc" => Expr::neg(Expr::mul(
                    Expr::Func("csc".to_string(), vec![u.clone()]),
                    Expr::Func("cot".to_string(), vec![u.clone()]),
                )),
                "cot" => Expr::neg(Expr::div(
                    Expr::Num(1.0),
                    Expr::pow(Expr::Func("sin".to_string(), vec![u.clone()]), Expr::Num(2.0)),
                )),
                "asin" => Expr::div(
                    Expr::Num(1.0),
                    Expr::Func(
                        "sqrt".to_string(),
                        vec![Expr::sub(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0)))],
                    ),
                ),
                "acos" => Expr::neg(Expr::div(
                    Expr::Num(1.0),
                    Expr::Func(
                        "sqrt".to_string(),
                        vec![Expr::sub(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0)))],
                    ),
                )),
                "atan" => Expr::div(
                    Expr::Num(1.0),
                    Expr::add(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0))),
                ),
                "sinh" => Expr::Func("cosh".to_string(), vec![u.clone()]),
                "cosh" => Expr::Func("sinh".to_string(), vec![u.clone()]),
                "tanh" => Expr::div(
                    Expr::Num(1.0),
                    Expr::pow(Expr::Func("cosh".to_string(), vec![u.clone()]), Expr::Num(2.0)),
                ),
                "asinh" => Expr::div(
                    Expr::Num(1.0),
                    Expr::Func(
                        "sqrt".to_string(),
                        vec![Expr::add(Expr::pow(u.clone(), Expr::Num(2.0)), Expr::Num(1.0))],
                    ),
                ),
                "acosh" => Expr::div(
                    Expr::Num(1.0),
                    Expr::Func(
                        "sqrt".to_string(),
                        vec![Expr::sub(Expr::pow(u.clone(), Expr::Num(2.0)), Expr::Num(1.0))],
                    ),
                ),
                "atanh" => Expr::div(
                    Expr::Num(1.0),
                    Expr::sub(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0))),
                ),
                "acot" => Expr::neg(Expr::div(
                    Expr::Num(1.0),
                    Expr::add(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0))),
                )),
                "asec" => Expr::div(
                    Expr::Num(1.0),
                    Expr::mul(
                        Expr::Func("abs".to_string(), vec![u.clone()]),
                        Expr::Func(
                            "sqrt".to_string(),
                            vec![Expr::sub(Expr::pow(u.clone(), Expr::Num(2.0)), Expr::Num(1.0))],
                        ),
                    ),
                ),
                "acsc" => Expr::neg(Expr::div(
                    Expr::Num(1.0),
                    Expr::mul(
                        Expr::Func("abs".to_string(), vec![u.clone()]),
                        Expr::Func(
                            "sqrt".to_string(),
                            vec![Expr::sub(Expr::pow(u.clone(), Expr::Num(2.0)), Expr::Num(1.0))],
                        ),
                    ),
                )),
                "exp" => Expr::Func("exp".to_string(), vec![u.clone()]),
                "ln" => Expr::div(Expr::Num(1.0), u.clone()),
                "log2" => Expr::div(
                    Expr::Num(1.0),
                    Expr::mul(u.clone(), Expr::Func("ln".to_string(), vec![Expr::Num(2.0)])),
                ),
                "log" | "log10" => Expr::div(
                    Expr::Num(1.0),
                    Expr::mul(u.clone(), Expr::Func("ln".to_string(), vec![Expr::Num(10.0)])),
                ),
                "sqrt" => Expr::div(
                    Expr::Num(1.0),
                    Expr::mul(Expr::Num(2.0), Expr::Func("sqrt".to_string(), vec![u.clone()])),
                ),
                "cbrt" => Expr::div(
                    Expr::Num(1.0),
                    Expr::mul(
                        Expr::Num(3.0),
                        Expr::pow(u.clone(), Expr::div(Expr::Num(2.0), Expr::Num(3.0))),
                    ),
                ),
                "abs" => Expr::div(u.clone(), Expr::Func("abs".to_string(), vec![u.clone()])),
                _ => return Err(format!("Derivada nao suportada para funcao '{name}'")),
            };
            Ok(Expr::mul(outer, du))
        }
        Expr::Func(name, args) if name == "log" && args.len() == 2 && !args[0].contains_var(var) => {
            let du = diff_once(&args[1], var)?;
            Ok(Expr::div(
                du,
                Expr::mul(
                    args[1].clone(),
                    Expr::Func("ln".to_string(), vec![args[0].clone()]),
                ),
            ))
        }
        _ => Err("Expressao nao derivavel simbolicamente".to_string()),
    }
}

/// Computes an indefinite antiderivative symbolically when elementary rules apply.
pub fn integrate_indefinite(
    expr: &Expr,
    var: &str,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Option<Expr> {
    let simplified = simplify_quiet(expr, angle_mode);
    let res = integrate_rec(&simplified, var, angle_mode).or_else(|| {
        let mut dummy = StepRecorder::new();
        let expanded = expand(&simplified, angle_mode, &mut dummy);
        if expanded != simplified {
            integrate_rec(&expanded, var, angle_mode)
        } else {
            None
        }
    })?;
    let clean = simplify_quiet(&res, angle_mode);
    steps.push(
        "Primitiva simbolica",
        format!("{} + C", clean.to_latex()),
        format!("Integracao simbolica em relacao a {var}"),
    );
    Some(clean)
}

fn integrate_rec(expr: &Expr, var: &str, angle_mode: AngleMode) -> Option<Expr> {
    if !expr.contains_var(var) {
        return Some(Expr::mul(expr.clone(), Expr::Var(var.to_string())));
    }

    match expr {
        Expr::Var(v) if v == var => Some(Expr::div(
            Expr::pow(Expr::Var(var.to_string()), Expr::Num(2.0)),
            Expr::Num(2.0),
        )),
        Expr::Neg(a) => Some(Expr::neg(integrate_rec(a, var, angle_mode)?)),
        Expr::Add(a, b) => Some(Expr::add(
            integrate_rec(a, var, angle_mode)?,
            integrate_rec(b, var, angle_mode)?,
        )),
        Expr::Sub(a, b) => Some(Expr::sub(
            integrate_rec(a, var, angle_mode)?,
            integrate_rec(b, var, angle_mode)?,
        )),
        Expr::Mul(a, b) => {
            if !a.contains_var(var) {
                return Some(Expr::mul(
                    (**a).clone(),
                    integrate_rec(b, var, angle_mode)?,
                ));
            }
            if !b.contains_var(var) {
                return Some(Expr::mul(
                    (**b).clone(),
                    integrate_rec(a, var, angle_mode)?,
                ));
            }
            if let Some(res) = try_by_parts(a, b, var, angle_mode) {
                return Some(res);
            }
            if let Some(res) = try_by_parts(b, a, var, angle_mode) {
                return Some(res);
            }
            if let Some(res) = try_u_substitution(expr, var, angle_mode) {
                return Some(res);
            }
            None
        }
        Expr::Div(a, b) => {
            if !b.contains_var(var) {
                return Some(Expr::div(
                    integrate_rec(a, var, angle_mode)?,
                    (**b).clone(),
                ));
            }
            if !a.contains_var(var) && matches!(b.as_ref(), Expr::Var(v) if v == var) {
                return Some(Expr::mul(
                    (**a).clone(),
                    Expr::Func(
                        "ln".to_string(),
                        vec![Expr::Func("abs".to_string(), vec![Expr::Var(var.to_string())])],
                    ),
                ));
            }
            // Linear denominator: k / (ax + b) -> (k/a) ln|ax + b|
            if !a.contains_var(var) {
                if let Some((slope, _)) = extract_linear(b, var, angle_mode) {
                    return Some(Expr::div(
                        Expr::mul(
                            (**a).clone(),
                            Expr::Func(
                                "ln".to_string(),
                                vec![Expr::Func("abs".to_string(), vec![(**b).clone()])],
                            ),
                        ),
                        Expr::num(slope),
                    ));
                }
            }
            if let Some(res) = try_arctan_or_partial_frac(a, b, var, angle_mode) {
                return Some(res);
            }
            if let Some(res) = try_u_substitution(expr, var, angle_mode) {
                return Some(res);
            }
            None
        }
        Expr::Pow(base, exp) => {
            // sec^2(ax+b) or csc^2(ax+b) or (1/cos^2(u)) handled here too
            if matches!(exp.as_ref(), Expr::Num(n) if (*n - 2.0).abs() < 1e-10) {
                if let Expr::Func(fn_name, fargs) = base.as_ref() {
                    if fargs.len() == 1 {
                        if let Some((a, _)) = extract_linear(&fargs[0], var, angle_mode) {
                            if fn_name == "sec" {
                                return Some(Expr::div(
                                    Expr::Func("tan".to_string(), vec![fargs[0].clone()]),
                                    Expr::num(a),
                                ));
                            } else if fn_name == "csc" {
                                return Some(Expr::neg(Expr::div(
                                    Expr::Func("cot".to_string(), vec![fargs[0].clone()]),
                                    Expr::num(a),
                                )));
                            }
                        }
                    }
                }
            }

            if matches!(base.as_ref(), Expr::Var(v) if v == var) && !exp.contains_var(var) {
                if let Ok(n) = eval_expr(exp, &HashMap::new(), angle_mode) {
                    if (n + 1.0).abs() < 1e-10 {
                        return Some(Expr::Func(
                            "ln".to_string(),
                            vec![Expr::Func("abs".to_string(), vec![Expr::Var(var.to_string())])],
                        ));
                    }
                    let new_exp = Expr::num(n + 1.0);
                    return Some(Expr::div(
                        Expr::pow(Expr::Var(var.to_string()), new_exp.clone()),
                        new_exp,
                    ));
                }
            }
            // Linear substitution: (a*x + b)^n
            if let Some((a, _b)) = extract_linear(base, var, angle_mode) {
                if !exp.contains_var(var) {
                    if let Ok(n) = eval_expr(exp, &HashMap::new(), angle_mode) {
                        if (n + 1.0).abs() < 1e-10 {
                            return Some(Expr::div(
                                Expr::Func(
                                    "ln".to_string(),
                                    vec![Expr::Func("abs".to_string(), vec![(**base).clone()])],
                                ),
                                Expr::num(a),
                            ));
                        }
                        let np1 = Expr::num(n + 1.0);
                        return Some(Expr::div(
                            Expr::pow((**base).clone(), np1.clone()),
                            Expr::mul(Expr::num(a), np1),
                        ));
                    }
                }
            }
            // e^(a*x + b)
            if matches!(base.as_ref(), Expr::Const(MathConst::E)) {
                if let Some((a, _)) = extract_linear(exp, var, angle_mode) {
                    return Some(Expr::div(expr.clone(), Expr::num(a)));
                }
            }
            // k^(a*x + b)
            if !base.contains_var(var) {
                if let Some((a, _)) = extract_linear(exp, var, angle_mode) {
                    return Some(Expr::div(
                        expr.clone(),
                        Expr::mul(
                            Expr::num(a),
                            Expr::Func("ln".to_string(), vec![(**base).clone()]),
                        ),
                    ));
                }
            }
            None
        }
        Expr::Func(name, args) if args.len() == 1 => {
            let u = &args[0];
            if matches!(u, Expr::Var(v) if v == var) {
                match name.as_str() {
                    "ln" => {
                        return Some(Expr::sub(
                            Expr::mul(u.clone(), Expr::Func("ln".to_string(), vec![u.clone()])),
                            u.clone(),
                        ));
                    }
                    "atan" => {
                        return Some(Expr::sub(
                            Expr::mul(u.clone(), Expr::Func("atan".to_string(), vec![u.clone()])),
                            Expr::mul(
                                Expr::div(Expr::Num(1.0), Expr::Num(2.0)),
                                Expr::Func(
                                    "ln".to_string(),
                                    vec![Expr::add(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0)))],
                                ),
                            ),
                        ));
                    }
                    "asin" => {
                        return Some(Expr::add(
                            Expr::mul(u.clone(), Expr::Func("asin".to_string(), vec![u.clone()])),
                            Expr::Func(
                                "sqrt".to_string(),
                                vec![Expr::sub(Expr::Num(1.0), Expr::pow(u.clone(), Expr::Num(2.0)))],
                            ),
                        ));
                    }
                    _ => {}
                }
            }
            if let Some((a, _)) = extract_linear(u, var, angle_mode) {
                let inner = match name.as_str() {
                    "sin" => Expr::neg(Expr::Func("cos".to_string(), vec![u.clone()])),
                    "cos" => Expr::Func("sin".to_string(), vec![u.clone()]),
                    "tan" => Expr::neg(Expr::Func(
                        "ln".to_string(),
                        vec![Expr::Func(
                            "abs".to_string(),
                            vec![Expr::Func("cos".to_string(), vec![u.clone()])],
                        )],
                    )),
                    "cot" => Expr::Func(
                        "ln".to_string(),
                        vec![Expr::Func(
                            "abs".to_string(),
                            vec![Expr::Func("sin".to_string(), vec![u.clone()])],
                        )],
                    ),
                    "sinh" => Expr::Func("cosh".to_string(), vec![u.clone()]),
                    "cosh" => Expr::Func("sinh".to_string(), vec![u.clone()]),
                    "tanh" => Expr::Func(
                        "ln".to_string(),
                        vec![Expr::Func("cosh".to_string(), vec![u.clone()])],
                    ),
                    "exp" => Expr::Func("exp".to_string(), vec![u.clone()]),
                    "sqrt" => Expr::mul(
                        Expr::div(Expr::Num(2.0), Expr::Num(3.0)),
                        Expr::pow(u.clone(), Expr::div(Expr::Num(3.0), Expr::Num(2.0))),
                    ),
                    _ => return None,
                };
                return Some(Expr::div(inner, Expr::num(a)));
            }
            None
        }
        _ => None,
    }
}

fn try_u_substitution(expr: &Expr, var: &str, angle_mode: AngleMode) -> Option<Expr> {
    let mut candidates: Vec<(Expr, Expr)> = Vec::new(); // (u_expr, template_in_u)
    let dummy_u = "__u_sub__";
    collect_u_candidates(expr, var, dummy_u, &mut candidates);

    let probes = [0.73_f64, 1.37, 2.11];
    for (u_expr, f_in_u) in candidates {
        if !u_expr.contains_var(var) {
            continue;
        }
        let Ok(du) = diff_once(&u_expr, var) else {
            continue;
        };
        if !matches!(du, Expr::Num(0.0)) {
            // Numerically verify if `expr / (f_in_u(u(x)) * du(x)) == const` across 3 probes
            let reconstructed = Expr::mul(f_in_u.substitute(dummy_u, &u_expr), du);
            let mut ratios = Vec::new();
            for &px in &probes {
                let mut vars = HashMap::new();
                vars.insert(var.to_string(), px);
                if let (Ok(v_orig), Ok(v_rec)) = (
                    eval_expr(expr, &vars, angle_mode),
                    eval_expr(&reconstructed, &vars, angle_mode),
                ) {
                    if v_orig.is_finite() && v_rec.is_finite() && v_rec.abs() > 1e-10 {
                        ratios.push(v_orig / v_rec);
                    }
                }
            }
            if ratios.len() == probes.len()
                && ratios.iter().all(|&r| (r - ratios[0]).abs() < 1e-7)
                && ratios[0].abs() > 1e-12
            {
                if let Some(prim_u) = integrate_rec(&f_in_u, dummy_u, angle_mode) {
                    let k = ratios[0];
                    let res = prim_u.substitute(dummy_u, &u_expr);
                    return Some(simplify_quiet(&Expr::mul(Expr::num(k), res), angle_mode));
                }
            }
        }
    }
    None
}

fn collect_u_candidates(expr: &Expr, var: &str, u_name: &str, out: &mut Vec<(Expr, Expr)>) {
    match expr {
        Expr::Mul(a, b) => {
            collect_u_factor(a, var, u_name, out);
            collect_u_factor(b, var, u_name, out);
        }
        Expr::Div(num, den) => {
            if den.contains_var(var) {
                // `c / u` -> `1/u`
                out.push((
                    (**den).clone(),
                    Expr::div(Expr::Num(1.0), Expr::Var(u_name.to_string())),
                ));
                if let Expr::Pow(b, exp) = den.as_ref() {
                    if !exp.contains_var(var) {
                        out.push((
                            (**b).clone(),
                            Expr::pow(Expr::Var(u_name.to_string()), Expr::neg((**exp).clone())),
                        ));
                    }
                }
                if let Expr::Func(fn_name, args) = den.as_ref() {
                    if args.len() == 1 && fn_name == "sqrt" {
                        out.push((
                            args[0].clone(),
                            Expr::pow(
                                Expr::Var(u_name.to_string()),
                                Expr::neg(Expr::div(Expr::Num(1.0), Expr::Num(2.0))),
                            ),
                        ));
                    }
                }
            }
            collect_u_factor(num, var, u_name, out);
        }
        _ => {}
    }
}

fn collect_u_factor(factor: &Expr, var: &str, u_name: &str, out: &mut Vec<(Expr, Expr)>) {
    let u_var = Expr::Var(u_name.to_string());
    match factor {
        Expr::Func(name, args) if args.len() == 1 && args[0].contains_var(var) => {
            out.push((args[0].clone(), Expr::Func(name.clone(), vec![u_var.clone()])));
            out.push((factor.clone(), u_var));
        }
        Expr::Pow(base, exp) => {
            if matches!(base.as_ref(), Expr::Const(MathConst::E)) && exp.contains_var(var) {
                out.push(((**exp).clone(), Expr::pow(Expr::Const(MathConst::E), u_var)));
            } else if base.contains_var(var) && !exp.contains_var(var) {
                out.push(((**base).clone(), Expr::pow(u_var, (**exp).clone())));
            }
        }
        Expr::Mul(a, b) => {
            collect_u_factor(a, var, u_name, out);
            collect_u_factor(b, var, u_name, out);
        }
        _ => {}
    }
}

fn try_by_parts(poly: &Expr, other: &Expr, var: &str, angle_mode: AngleMode) -> Option<Expr> {
    // Handle `x^n * f(ax)` for n = 1, 2, 3 via tabular integration by parts,
    // and `x^n * ln(x)` and `e^(ax) * sin/cos(bx)`.
    let deg_opt = if matches!(poly, Expr::Var(v) if v == var) {
        Some(1usize)
    } else if let Expr::Pow(b, e) = poly {
        if matches!(b.as_ref(), Expr::Var(v) if v == var) {
            if let Expr::Num(n) = e.as_ref() {
                let ni = n.round() as usize;
                if *n >= 1.0 && (*n - ni as f64).abs() < 1e-10 && ni <= 3 {
                    Some(ni)
                } else {
                    None
                }
            } else {
                None
            }
        } else {
            None
        }
    } else {
        None
    };

    if let Some(n) = deg_opt {
        if let Expr::Func(fn_name, args) = other {
            if args.len() == 1 && fn_name == "ln" && matches!(&args[0], Expr::Var(v) if v == var) {
                // int x^n ln(x) dx = x^(n+1)/(n+1) * ln(x) - x^(n+1)/(n+1)^2
                let np1 = (n + 1) as f64;
                let x_np1 = Expr::pow(Expr::Var(var.to_string()), Expr::Num(np1));
                return Some(Expr::sub(
                    Expr::mul(Expr::div(x_np1.clone(), Expr::Num(np1)), other.clone()),
                    Expr::div(x_np1, Expr::Num(np1 * np1)),
                ));
            }
        }

        // Tabular integration for u = x^n and dv = exp(ax), sin(ax), cos(ax)
        let mut u = poly.clone();
        let mut v_curr = other.clone();
        let mut acc: Option<Expr> = None;
        for step in 0..=n {
            let v_next = integrate_rec(&v_curr, var, angle_mode)?;
            let term = Expr::mul(u.clone(), v_next.clone());
            acc = Some(match acc {
                None => term,
                Some(prev) => {
                    if step % 2 == 0 {
                        Expr::add(prev, term)
                    } else {
                        Expr::sub(prev, term)
                    }
                }
            });
            if step == n {
                return acc;
            }
            u = simplify_quiet(&diff_once(&u, var).ok()?, angle_mode);
            v_curr = v_next;
        }
    }

    // Handle `e^(ax) * sin(bx)` and `e^(ax) * cos(bx)`
    if let Expr::Pow(eb, ee) = poly {
        if matches!(eb.as_ref(), Expr::Const(MathConst::E)) {
            if let Some((a, _)) = extract_linear(ee, var, angle_mode) {
                if let Expr::Func(fn_name, fargs) = other {
                    if fargs.len() == 1 && (fn_name == "sin" || fn_name == "cos") {
                        if let Some((b, _)) = extract_linear(&fargs[0], var, angle_mode) {
                            let denom = Expr::num(a * a + b * b);
                            let inner = if fn_name == "sin" {
                                Expr::sub(
                                    Expr::mul(Expr::num(a), Expr::Func("sin".to_string(), fargs.clone())),
                                    Expr::mul(Expr::num(b), Expr::Func("cos".to_string(), fargs.clone())),
                                )
                            } else {
                                Expr::add(
                                    Expr::mul(Expr::num(a), Expr::Func("cos".to_string(), fargs.clone())),
                                    Expr::mul(Expr::num(b), Expr::Func("sin".to_string(), fargs.clone())),
                                )
                            };
                            return Some(Expr::div(Expr::mul(poly.clone(), inner), denom));
                        }
                    }
                }
            }
        }
    }

    None
}

fn try_arctan_or_partial_frac(
    num: &Expr,
    den: &Expr,
    var: &str,
    angle_mode: AngleMode,
) -> Option<Expr> {
    if !num.contains_var(var) {
        let k = eval_expr(num, &HashMap::new(), angle_mode).ok()?;
        // Handle c / x^n
        if let Expr::Pow(base, exp) = den {
            if matches!(base.as_ref(), Expr::Var(v) if v == var) && !exp.contains_var(var) {
                let n = eval_expr(exp, &HashMap::new(), angle_mode).ok()?;
                return integrate_rec(
                    &Expr::mul(Expr::num(k), Expr::pow(Expr::Var(var.to_string()), Expr::num(-n))),
                    var,
                    angle_mode,
                );
            }
        }
        // Handle k / sqrt(a^2 - x^2) -> k arcsin(x / a)
        if let Expr::Func(name, args) = den {
            if name == "sqrt" && args.len() == 1 {
                if let Some(cs) = extract_poly_coeffs(&args[0], var, angle_mode) {
                    if cs.len() == 3 && cs[1].abs() < 1e-10 && cs[0] > 0.0 && (cs[2] + 1.0).abs() < 1e-10 {
                        let a = cs[0].sqrt();
                        return Some(Expr::mul(
                            Expr::num(k),
                            Expr::Func(
                                "asin".to_string(),
                                vec![Expr::div(Expr::Var(var.to_string()), Expr::num(a))],
                            ),
                        ));
                    }
                }
            }
        }
    }

    // Handle `(px + q) / (ax^2 + bx + c)` via partial fractions or complete-the-square
    let num_cs = extract_poly_coeffs(num, var, angle_mode)?;
    let den_cs = extract_poly_coeffs(den, var, angle_mode)?;
    if num_cs.len() <= 2 && den_cs.len() == 3 {
        let p = if num_cs.len() == 2 { num_cs[1] } else { 0.0 };
        let q = num_cs[0];
        let a = den_cs[2];
        let b = den_cs[1];
        let c = den_cs[0];
        let disc = b * b - 4.0 * a * c;
        if disc > 1e-8 {
            // Two distinct real roots r1, r2: A/(x-r1) + B/(x-r2)
            let sd = disc.sqrt();
            let r1 = (-b - sd) / (2.0 * a);
            let r2 = (-b + sd) / (2.0 * a);
            let coeff_a = (p * r1 + q) / (a * (r1 - r2));
            let coeff_b = (p * r2 + q) / (a * (r2 - r1));
            let f1 = Expr::sub(Expr::Var(var.to_string()), Expr::num(r1));
            let f2 = Expr::sub(Expr::Var(var.to_string()), Expr::num(r2));
            let t1 = Expr::mul(
                Expr::num(coeff_a),
                Expr::Func("ln".to_string(), vec![Expr::Func("abs".to_string(), vec![f1])]),
            );
            let t2 = Expr::mul(
                Expr::num(coeff_b),
                Expr::Func("ln".to_string(), vec![Expr::Func("abs".to_string(), vec![f2])]),
            );
            return Some(simplify_quiet(&Expr::add(t1, t2), angle_mode));
        } else if disc < -1e-8 && b.abs() < 1e-10 && c > 0.0 && (a - 1.0).abs() < 1e-10 && p.abs() < 1e-10 {
            let root_c = c.sqrt();
            return Some(Expr::mul(
                Expr::num(q / root_c),
                Expr::Func(
                    "atan".to_string(),
                    vec![Expr::div(Expr::Var(var.to_string()), Expr::num(root_c))],
                ),
            ));
        }
    }
    None
}

fn extract_linear(expr: &Expr, var: &str, angle_mode: AngleMode) -> Option<(f64, f64)> {
    let coeffs = super::algebra::extract_poly_coeffs(expr, var, angle_mode)?;
    if coeffs.len() == 2 && coeffs[1].abs() > 1e-12 {
        Some((coeffs[1], coeffs[0]))
    } else {
        None
    }
}

/// Evaluates a definite integral using FTC first, falling back to Layer-2 Adaptive Simpson quadrature.
pub fn integrate_definite(
    expr: &Expr,
    var: &str,
    lower: &Expr,
    upper: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<(Expr, bool), String> {
    let a = eval_expr(lower, &HashMap::new(), angle_mode)?;
    let b = eval_expr(upper, &HashMap::new(), angle_mode)?;

    if let Some(antideriv) = integrate_indefinite(expr, var, angle_mode, steps) {
        let mut va = HashMap::new();
        va.insert(var.to_string(), a);
        let mut vb = HashMap::new();
        vb.insert(var.to_string(), b);
        if let (Ok(fa), Ok(fb)) = (
            eval_expr(&antideriv, &va, angle_mode),
            eval_expr(&antideriv, &vb, angle_mode),
        ) {
            let val = fb - fa;
            steps.push(
                "Teorema Fundamental do Calculo",
                format!(
                    "F({}) - F({}) = {} - {} = {}",
                    format_clean_float(b),
                    format_clean_float(a),
                    format_clean_float(fb),
                    format_clean_float(fa),
                    format_clean_float(val)
                ),
                "Avaliando a primitiva nos limites superior e inferior",
            );
            return Ok((Expr::num(val), false));
        }
    }

    // Layer-2 Numeric Simpson Fallback
    let val = integrate_numeric_simpson(expr, var, a, b, &HashMap::new(), angle_mode)?;
    steps.push(
        "Quadratura numerica adaptativa (Camada 2)",
        format!(
            r"\int_{{{}}}^{{{}}} {} \, d{var} \approx {}",
            lower.to_latex(),
            upper.to_latex(),
            expr.to_latex(),
            format_clean_float(val)
        ),
        "Sem primitiva elementar fechada; calculado por Simpson adaptativo (tol 1e-9)",
    );
    Ok((Expr::num(val), true))
}

/// Evaluates limits symbolically via direct substitution + L'Hopital (0/0 and inf/inf), with directional numeric fallback.
pub fn evaluate_limit(
    expr: &Expr,
    var: &str,
    target: &Expr,
    dir: LimitDir,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<(Expr, bool), String> {
    let is_pos_inf = matches!(target, Expr::Const(MathConst::Inf));
    let is_neg_inf = matches!(target, Expr::Neg(inner) if matches!(inner.as_ref(), Expr::Const(MathConst::Inf)));

    if is_pos_inf || is_neg_inf {
        let sign = if is_pos_inf { 1.0 } else { -1.0 };
        let mut vars = HashMap::new();
        vars.insert(var.to_string(), sign * 1e5);
        let v1 = eval_expr(expr, &vars, angle_mode)?;
        vars.insert(var.to_string(), sign * 1e6);
        let v2 = eval_expr(expr, &vars, angle_mode)?;
        let res = if v2.abs() > 1e8 && v2.abs() > v1.abs() * 2.0 {
            if v2 > 0.0 {
                Expr::Const(MathConst::Inf)
            } else {
                Expr::neg(Expr::Const(MathConst::Inf))
            }
        } else {
            Expr::num(v2)
        };
        steps.push(
            "Comportamento assintotico no infinito",
            format!(
                r"\lim_{{{var} \to {}}} {} = {}",
                target.to_latex(),
                expr.to_latex(),
                res.to_latex()
            ),
            "Avaliacao assintotica para valores de grande magnitude",
        );
        return Ok((res, true));
    }

    let t_val = eval_expr(target, &HashMap::new(), angle_mode)?;
    let mut vars = HashMap::new();
    vars.insert(var.to_string(), t_val);

    // 1. Direct substitution
    if let Ok(direct) = eval_expr(expr, &vars, angle_mode) {
        if direct.is_finite() {
            steps.push(
                "Substituicao direta",
                format!(
                    r"\left.{}\right|_{{{var}={}}} = {}",
                    expr.to_latex(),
                    target.to_latex(),
                    format_clean_float(direct)
                ),
                "Funcao continua no ponto limite",
            );
            return Ok((Expr::num(direct), false));
        }
    }

    // 2. Indeterminate form 0/0 or inf/inf -> L'Hopital up to 4 times
    if let Expr::Div(num, den) = expr {
        let mut n = (**num).clone();
        let mut d = (**den).clone();
        for iter in 1..=4 {
            let n_near = eval_limit_probe(&n, var, t_val, angle_mode);
            let d_near = eval_limit_probe(&d, var, t_val, angle_mode);
            let is_zero_zero = n_near.is_some_and(|v| v.abs() < 1e-3)
                && d_near.is_some_and(|v| v.abs() < 1e-3);
            let is_inf_inf = n_near.is_some_and(|v| v.abs() > 1e4)
                && d_near.is_some_and(|v| v.abs() > 1e4);
            if is_zero_zero || is_inf_inf {
                if let (Ok(dn), Ok(dd)) = (diff_once(&n, var), diff_once(&d, var)) {
                    n = simplify_quiet(&dn, angle_mode);
                    d = simplify_quiet(&dd, angle_mode);
                    steps.push(
                        format!("Regra de L'Hopital ({iter})"),
                        format!(
                            r"\lim_{{{var} \to {}}} \frac{{{}}}{{{}}}",
                            target.to_latex(),
                            n.to_latex(),
                            d.to_latex()
                        ),
                        "Indeterminacao: derivando numerador e denominador",
                    );
                    if let (Ok(nv), Ok(dv)) = (
                        eval_expr(&n, &vars, angle_mode),
                        eval_expr(&d, &vars, angle_mode),
                    ) {
                        if dv.abs() > 1e-10 {
                            return Ok((Expr::num(nv / dv), false));
                        }
                    }
                    continue;
                }
            }
            break;
        }
    }

    // 3. Layer-2 Directional Numeric Probe
    let eps1 = 1e-5;
    let eps2 = 1e-6;
    let probe = |offset: f64| -> Result<f64, String> {
        let mut lv = HashMap::new();
        lv.insert(var.to_string(), t_val + offset);
        eval_expr(expr, &lv, angle_mode)
    };

    match dir {
        LimitDir::Left => {
            let v1 = probe(-eps1)?;
            let v2 = probe(-eps2)?;
            if v2.abs() > 1e5 && v2.abs() > v1.abs() * 5.0 {
                let res = if v2 > 0.0 {
                    Expr::Const(MathConst::Inf)
                } else {
                    Expr::neg(Expr::Const(MathConst::Inf))
                };
                return Ok((res, true));
            }
            steps.push(
                "Limite lateral a esquerda (Camada 2)",
                format!(r"\approx {}", format_clean_float(v2)),
                "Aproximacao pela esquerda",
            );
            Ok((Expr::num(v2), true))
        }
        LimitDir::Right => {
            let v1 = probe(eps1)?;
            let v2 = probe(eps2)?;
            if v2.abs() > 1e5 && v2.abs() > v1.abs() * 5.0 {
                let res = if v2 > 0.0 {
                    Expr::Const(MathConst::Inf)
                } else {
                    Expr::neg(Expr::Const(MathConst::Inf))
                };
                return Ok((res, true));
            }
            steps.push(
                "Limite lateral a direita (Camada 2)",
                format!(r"\approx {}", format_clean_float(v2)),
                "Aproximacao pela direita",
            );
            Ok((Expr::num(v2), true))
        }
        LimitDir::Both => {
            let lval = probe(-eps2)?;
            let rval = probe(eps2)?;
            if (lval - rval).abs() < 1e-3 {
                let avg = 0.5 * (lval + rval);
                steps.push(
                    "Aproximacao bilateral (Camada 2)",
                    format!(r"\approx {}", format_clean_float(avg)),
                    "Media dos limites laterais a esquerda e a direita",
                );
                Ok((Expr::num(avg), true))
            } else {
                Err("Limites laterais divergem: o limite nao existe".to_string())
            }
        }
    }
}

fn eval_limit_probe(expr: &Expr, var: &str, t_val: f64, angle_mode: AngleMode) -> Option<f64> {
    let mut vars = HashMap::new();
    vars.insert(var.to_string(), t_val);
    if let Ok(v) = eval_expr(expr, &vars, angle_mode) {
        if v.is_finite() {
            return Some(v);
        }
    }
    vars.insert(var.to_string(), t_val + 1e-6);
    eval_expr(expr, &vars, angle_mode).ok().filter(|v| v.is_finite())
}

pub fn evaluate_sum(
    expr: &Expr,
    var: &str,
    lower: &Expr,
    upper: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<Expr, String> {
    if matches!(upper, Expr::Const(MathConst::Inf)) {
        let start_val = eval_expr(lower, &HashMap::new(), angle_mode)?.round() as i64;
        let mut vars = HashMap::new();
        let mut acc = 0.0_f64;
        let mut partials = Vec::new();
        let mut small_streak = 0usize;
        let mut last_term = 0.0_f64;
        for i in start_val..(start_val + 4000) {
            vars.insert(var.to_string(), i as f64);
            let term = eval_expr(expr, &vars, angle_mode)?;
            if !term.is_finite() {
                return Err("Termo nao finito na serie infinita".to_string());
            }
            acc += term;
            partials.push(acc);
            last_term = term;
            if term.abs() < 1e-9 {
                small_streak += 1;
                if small_streak >= 10 {
                    steps.push(
                        "Serie infinita convergente (soma parcial)",
                        format!(
                            r"\sum_{{{var}={}}}^{{\infty}} {} \approx {}",
                            lower.to_latex(),
                            expr.to_latex(),
                            format_clean_float(acc)
                        ),
                        format!("Convergencia numerica atingida apos {} termos", i - start_val + 1),
                    );
                    return Ok(Expr::num(acc));
                }
            } else {
                small_streak = 0;
            }
        }
        // Apply Richardson extrapolation S(N) and Aitken acceleration for slow monotonic series (like 1/n^2)
        if last_term.abs() < 1e-3 && partials.len() >= 4000 {
            let s_n = partials[partials.len() - 1];
            let s_half = partials[partials.len() / 2 - 1];
            let accelerated = 2.0 * s_n - s_half;
            let val = if (s_n - s_half).abs() < 0.05 { accelerated } else { s_n };
            steps.push(
                "Serie infinita convergente (Extrapolacao de Richardson)",
                format!(
                    r"\sum_{{{var}={}}}^{{\infty}} {} \approx {}",
                    lower.to_latex(),
                    expr.to_latex(),
                    format_clean_float(val)
                ),
                "Convergencia acelerada sobre 4000 termos parciais",
            );
            return Ok(Expr::num(val));
        }
        return Err(format!(
            "Serie nao convergiu rapidamente ou diverge (ultimo termo ≈ {})",
            format_clean_float(last_term)
        ));
    }

    let sum_expr = Expr::Sum {
        expr: Box::new(expr.clone()),
        var: var.to_string(),
        lower: Box::new(lower.clone()),
        upper: Box::new(upper.clone()),
    };
    let val = eval_expr(&sum_expr, &HashMap::new(), angle_mode)?;
    steps.push(
        "Avaliacao de somatorio",
        format!(
            r"\sum_{{{var}={}}}^{{{}}} {} = {}",
            lower.to_latex(),
            upper.to_latex(),
            expr.to_latex(),
            format_clean_float(val)
        ),
        "Somando todos os termos no intervalo especificado",
    );
    Ok(Expr::num(val))
}

pub fn evaluate_product(
    expr: &Expr,
    var: &str,
    lower: &Expr,
    upper: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<Expr, String> {
    let prod_expr = Expr::Product {
        expr: Box::new(expr.clone()),
        var: var.to_string(),
        lower: Box::new(lower.clone()),
        upper: Box::new(upper.clone()),
    };
    let val = eval_expr(&prod_expr, &HashMap::new(), angle_mode)?;
    steps.push(
        "Avaliacao de produtorio",
        format!(
            r"\prod_{{{var}={}}}^{{{}}} {} = {}",
            lower.to_latex(),
            upper.to_latex(),
            expr.to_latex(),
            format_clean_float(val)
        ),
        "Multiplicando todos os fatores no intervalo especificado",
    );
    Ok(Expr::num(val))
}
