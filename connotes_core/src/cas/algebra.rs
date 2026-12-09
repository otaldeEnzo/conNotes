use std::collections::HashMap;
use std::f64::consts::PI;

use super::ast::{format_clean_float, AngleMode, Expr, MathConst};
use super::calculus::{diff_once, integrate_indefinite};
use super::complex::{format_complex_string, poly_roots_complex, Complex64};
use super::numeric::{eval_expr, find_roots_numeric};
use super::stats_discrete::{format_prime_factors_expr, gcd_u64};
use super::steps::StepRecorder;

#[derive(Debug, Clone)]
pub struct SolveOutcome {
    pub latex: String,
    pub plain: String,
    pub numeric_value: Option<String>,
    pub used_numeric_fallback: bool,
}

/// Simplifies an expression to a clean canonical symbolic form.
pub fn simplify(expr: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Expr {
    let mut current = expr.clone();
    for _ in 0..8 {
        let next = simplify_once(&current, angle_mode);
        if next == current {
            break;
        }
        current = next;
    }
    if current != *expr {
        steps.push(
            "Simplificacao algebrica",
            current.to_latex(),
            "Reducao de constantes, termos semelhantes e identidades elementares",
        );
    }
    current
}

pub fn simplify_quiet(expr: &Expr, angle_mode: AngleMode) -> Expr {
    let mut current = expr.clone();
    for _ in 0..8 {
        let next = simplify_once(&current, angle_mode);
        if next == current {
            break;
        }
        current = next;
    }
    current
}

fn simplify_once(expr: &Expr, angle_mode: AngleMode) -> Expr {
    match expr {
        Expr::Num(_) | Expr::Const(_) | Expr::Var(_) => expr.clone(),
        Expr::Deg(inner) => Expr::Deg(Box::new(simplify_once(inner, angle_mode))),
        Expr::Neg(a) => {
            let sa = simplify_once(a, angle_mode);
            match sa {
                Expr::Num(n) => Expr::num(-n),
                Expr::Neg(inner) => *inner,
                _ => Expr::neg(sa),
            }
        }
        Expr::Add(_, _) | Expr::Sub(_, _) => {
            simplify_flattened_sum(expr, angle_mode)
        }
        Expr::Mul(_, _) => {
            simplify_flattened_mul(expr, angle_mode)
        }
        Expr::Div(a, b) => {
            let sa = simplify_once(a, angle_mode);
            let sb = simplify_once(b, angle_mode);
            match (&sa, &sb) {
                (Expr::Num(x), _) if x.abs() < 1e-12 => Expr::Num(0.0),
                (_, Expr::Num(y)) if (*y - 1.0).abs() < 1e-12 => sa,
                (_, Expr::Num(y)) if (*y + 1.0).abs() < 1e-12 => simplify_once(&Expr::neg(sa), angle_mode),
                (Expr::Num(x), Expr::Num(y)) if y.abs() > 1e-12 => {
                    if let Some(frac) = try_exact_rational_or_int(*x, *y) {
                        frac
                    } else {
                        Expr::num(x / y)
                    }
                }
                (x, y) if x == y => Expr::Num(1.0),
                (Expr::Pow(base, exp), den) if base.as_ref() == den => {
                    let new_exp = simplify_once(&Expr::sub((**exp).clone(), Expr::Num(1.0)), angle_mode);
                    Expr::pow((**base).clone(), new_exp)
                }
                (Expr::Mul(c, inner), den) if inner.as_ref() == den => (**c).clone(),
                (Expr::Mul(inner, c), den) if inner.as_ref() == den => (**c).clone(),
                _ => Expr::div(sa, sb),
            }
        }
        Expr::Pow(a, b) => {
            let sa = simplify_once(a, angle_mode);
            let sb = simplify_once(b, angle_mode);
            match (&sa, &sb) {
                (_, Expr::Num(e)) if e.abs() < 1e-12 => Expr::Num(1.0),
                (_, Expr::Num(e)) if (*e - 1.0).abs() < 1e-12 => sa,
                (Expr::Num(base), _) if base.abs() < 1e-12 => Expr::Num(0.0),
                (Expr::Num(base), _) if (*base - 1.0).abs() < 1e-12 => Expr::Num(1.0),
                (Expr::Num(base), Expr::Num(exp)) => Expr::num(base.powf(*exp)),
                // e^(ln(u)) -> u
                (Expr::Const(MathConst::E), Expr::Func(name, args))
                    if name == "ln" && args.len() == 1 =>
                {
                    args[0].clone()
                }
                // (sqrt(u))^2 -> u
                (Expr::Func(name, args), Expr::Num(e))
                    if name == "sqrt" && args.len() == 1 && (*e - 2.0).abs() < 1e-12 =>
                {
                    args[0].clone()
                }
                (Expr::Pow(inner_b, inner_e), outer_e) => Expr::pow(
                    (**inner_b).clone(),
                    simplify_once(&Expr::mul((**inner_e).clone(), outer_e.clone()), angle_mode),
                ),
                _ => Expr::pow(sa, sb),
            }
        }
        Expr::Func(name, args) => {
            let sargs: Vec<Expr> = args.iter().map(|a| simplify_once(a, angle_mode)).collect();
            if sargs.len() == 1 {
                if let Some(exact) = try_exact_func(name, &sargs[0], angle_mode) {
                    return exact;
                }
            } else if sargs.len() == 2 && name == "log" {
                if let Some(exact) = try_exact_log2_args(&sargs[0], &sargs[1]) {
                    return exact;
                }
            }
            Expr::Func(name.clone(), sargs)
        }
        Expr::Equation(lhs, rhs) => Expr::Equation(
            Box::new(simplify_once(lhs, angle_mode)),
            Box::new(simplify_once(rhs, angle_mode)),
        ),
        Expr::Inequality(lhs, op, rhs) => Expr::Inequality(
            Box::new(simplify_once(lhs, angle_mode)),
            *op,
            Box::new(simplify_once(rhs, angle_mode)),
        ),
        _ => expr.clone(),
    }
}

fn simplify_flattened_sum(expr: &Expr, angle_mode: AngleMode) -> Expr {
    let mut terms: Vec<(f64, Expr)> = Vec::new();
    let mut const_acc = 0.0_f64;
    let mut stack = vec![(1.0_f64, expr.clone())];
    while let Some((sign, node)) = stack.pop() {
        match node {
            Expr::Add(a, b) => {
                stack.push((sign, *b));
                stack.push((sign, *a));
            }
            Expr::Sub(a, b) => {
                stack.push((-sign, *b));
                stack.push((sign, *a));
            }
            Expr::Neg(a) => {
                stack.push((-sign, *a));
            }
            other => {
                let s = simplify_once(&other, angle_mode);
                match s {
                    Expr::Num(n) => {
                        const_acc += sign * n;
                    }
                    Expr::Add(a, b) => {
                        stack.push((sign, *b));
                        stack.push((sign, *a));
                    }
                    Expr::Sub(a, b) => {
                        stack.push((-sign, *b));
                        stack.push((sign, *a));
                    }
                    other_s => {
                        let (c, base) = split_coeff_term(&other_s);
                        let eff_c = sign * c;
                        if let Some(existing) = terms.iter_mut().find(|(_, b)| *b == base) {
                            existing.0 += eff_c;
                        } else {
                            terms.push((eff_c, base));
                        }
                    }
                }
            }
        }
    }

    // Check sin^2(u) + cos^2(u) -> 1 identity
    let mut i = 0;
    while i < terms.len() {
        let mut merged = false;
        if let Expr::Pow(b1, e1) = &terms[i].1 {
            if matches!(e1.as_ref(), Expr::Num(n) if (*n - 2.0).abs() < 1e-12) {
                if let Expr::Func(fn1, args1) = b1.as_ref() {
                    if (fn1 == "sin" || fn1 == "cos") && args1.len() == 1 {
                        let pair_name = if fn1 == "sin" { "cos" } else { "sin" };
                        let pair_base = Expr::pow(
                            Expr::Func(pair_name.to_string(), args1.clone()),
                            Expr::Num(2.0),
                        );
                        if let Some(j) = terms.iter().position(|(c2, b2)| {
                            *b2 == pair_base && (*c2 - terms[i].0).abs() < 1e-12
                        }) {
                            if j != i {
                                const_acc += terms[i].0;
                                terms[i].0 = 0.0;
                                terms[j].0 = 0.0;
                                merged = true;
                            }
                        }
                    }
                }
            }
        }
        if !merged {
            i += 1;
        }
    }

    let mut acc: Option<Expr> = None;
    for (coeff, base) in terms {
        if coeff.abs() < 1e-12 {
            continue;
        }
        let abs_c = coeff.abs();
        let term = if (abs_c - 1.0).abs() < 1e-12 {
            base
        } else {
            Expr::mul(Expr::num(abs_c), base)
        };
        acc = Some(match acc {
            None => {
                if coeff < 0.0 {
                    Expr::neg(term)
                } else {
                    term
                }
            }
            Some(prev) => {
                if coeff < 0.0 {
                    Expr::sub(prev, term)
                } else {
                    Expr::add(prev, term)
                }
            }
        });
    }

    if const_acc.abs() >= 1e-12 {
        acc = Some(match acc {
            None => Expr::num(const_acc),
            Some(prev) => {
                if const_acc < 0.0 {
                    Expr::sub(prev, Expr::num(-const_acc))
                } else {
                    Expr::add(prev, Expr::num(const_acc))
                }
            }
        });
    }

    acc.unwrap_or(Expr::Num(0.0))
}

fn simplify_flattened_mul(expr: &Expr, angle_mode: AngleMode) -> Expr {
    let mut num_coeff = 1.0_f64;
    let mut factors: Vec<(Expr, Expr)> = Vec::new(); // (base, exponent)
    let mut stack = vec![expr.clone()];

    while let Some(node) = stack.pop() {
        match node {
            Expr::Mul(a, b) => {
                stack.push(*b);
                stack.push(*a);
            }
            other => {
                let s = simplify_once(&other, angle_mode);
                match s {
                    Expr::Num(n) => {
                        if n.abs() < 1e-12 {
                            return Expr::Num(0.0);
                        }
                        num_coeff *= n;
                    }
                    Expr::Neg(inner) => {
                        num_coeff = -num_coeff;
                        stack.push(*inner);
                    }
                    Expr::Mul(a, b) => {
                        stack.push(*b);
                        stack.push(*a);
                    }
                    other_s => {
                        let (base, exp) = match other_s {
                            Expr::Pow(b, e) => (*b, *e),
                            b => (b, Expr::Num(1.0)),
                        };
                        if let Some(existing) = factors.iter_mut().find(|(b, _)| *b == base) {
                            existing.1 = simplify_once(
                                &Expr::add(existing.1.clone(), exp),
                                angle_mode,
                            );
                        } else {
                            factors.push((base, exp));
                        }
                    }
                }
            }
        }
    }

    if num_coeff.abs() < 1e-12 {
        return Expr::Num(0.0);
    }

    let mut non_const: Option<Expr> = None;
    for (base, exp) in factors {
        if matches!(&exp, Expr::Num(e) if e.abs() < 1e-12) {
            continue;
        }
        let factor = if matches!(&exp, Expr::Num(e) if (*e - 1.0).abs() < 1e-12) {
            base
        } else {
            Expr::pow(base, exp)
        };
        non_const = Some(match non_const {
            None => factor,
            Some(prev) => Expr::mul(prev, factor),
        });
    }

    match non_const {
        None => Expr::num(num_coeff),
        Some(body) => {
            if (num_coeff - 1.0).abs() < 1e-12 {
                body
            } else if (num_coeff + 1.0).abs() < 1e-12 {
                Expr::neg(body)
            } else {
                Expr::mul(Expr::num(num_coeff), body)
            }
        }
    }
}

fn try_exact_rational_or_int(num: f64, den: f64) -> Option<Expr> {
    if (num - num.round()).abs() < 1e-10 && (den - den.round()).abs() < 1e-10 {
        let mut a = num.round() as i64;
        let mut b = den.round() as i64;
        if b == 0 {
            return None;
        }
        if b < 0 {
            a = -a;
            b = -b;
        }
        let g = gcd_i64(a.abs(), b);
        a /= g;
        b /= g;
        if b == 1 {
            return Some(Expr::Num(a as f64));
        }
        return Some(Expr::div(Expr::Num(a as f64), Expr::Num(b as f64)));
    }
    None
}

fn gcd_i64(mut a: i64, mut b: i64) -> i64 {
    while b != 0 {
        let t = a % b;
        a = b;
        b = t;
    }
    a.max(1)
}

fn try_exact_log2_args(base: &Expr, arg: &Expr) -> Option<Expr> {
    if base == arg {
        return Some(Expr::Num(1.0));
    }
    if matches!(arg, Expr::Num(n) if (*n - 1.0).abs() < 1e-12) {
        return Some(Expr::Num(0.0));
    }
    if let Expr::Pow(pbase, pexp) = arg {
        if pbase.as_ref() == base {
            return Some((**pexp).clone());
        }
    }
    if let (Expr::Num(b), Expr::Num(v)) = (base, arg) {
        if *b > 1.0 && *v > 0.0 {
            let res = v.log(*b);
            if (res - res.round()).abs() < 1e-10 {
                return Some(Expr::Num(res.round()));
            }
        }
    }
    None
}

fn try_exact_func(name: &str, arg: &Expr, angle_mode: AngleMode) -> Option<Expr> {
    if name == "abs" {
        if let Expr::Num(n) = arg {
            return Some(Expr::Num(n.abs()));
        }
    }
    if name == "sqrt" {
        if let Expr::Num(n) = arg {
            if *n >= 0.0 {
                let r = n.sqrt();
                if (r - r.round()).abs() < 1e-10 {
                    return Some(Expr::Num(r.round()));
                }
                if (n - n.round()).abs() < 1e-10 && *n > 1.0 && *n <= 1_000_000.0 {
                    let ni = n.round() as u64;
                    let mut out_sq = 1u64;
                    let mut rem = ni;
                    let mut d = 2u64;
                    while d * d <= rem {
                        while rem % (d * d) == 0 {
                            rem /= d * d;
                            out_sq *= d;
                        }
                        d += 1;
                    }
                    if out_sq > 1 {
                        return Some(Expr::mul(
                            Expr::Num(out_sq as f64),
                            Expr::Func("sqrt".to_string(), vec![Expr::Num(rem as f64)]),
                        ));
                    }
                }
            }
        }
    }
    if name == "ln" {
        if matches!(arg, Expr::Const(MathConst::E)) {
            return Some(Expr::Num(1.0));
        }
        if matches!(arg, Expr::Num(n) if (*n - 1.0).abs() < 1e-12) {
            return Some(Expr::Num(0.0));
        }
        if let Expr::Pow(b, e) = arg {
            if matches!(b.as_ref(), Expr::Const(MathConst::E)) {
                return Some((**e).clone());
            }
        }
    }
    // Exact trigonometric values at notable angles (0, 30, 45, 60, 90, ...)
    let deg_opt = match arg {
        Expr::Deg(inner) => eval_expr(inner, &HashMap::new(), angle_mode).ok(),
        _ if angle_mode == AngleMode::Deg => {
            eval_expr(arg, &HashMap::new(), AngleMode::Deg).ok()
        }
        _ => {
            eval_expr(arg, &HashMap::new(), AngleMode::Rad)
                .ok()
                .map(|r| r * 180.0 / PI)
        }
    };
    if let Some(deg) = deg_opt {
        let norm = ((deg % 360.0) + 360.0) % 360.0;
        let close = |target: f64| (norm - target).abs() < 1e-8;
        let half = || Expr::div(Expr::Num(1.0), Expr::Num(2.0));
        let sqrt2_2 = || Expr::div(Expr::Func("sqrt".to_string(), vec![Expr::Num(2.0)]), Expr::Num(2.0));
        let sqrt3_2 = || Expr::div(Expr::Func("sqrt".to_string(), vec![Expr::Num(3.0)]), Expr::Num(2.0));
        let sqrt3_3 = || Expr::div(Expr::Func("sqrt".to_string(), vec![Expr::Num(3.0)]), Expr::Num(3.0));
        let sqrt3 = || Expr::Func("sqrt".to_string(), vec![Expr::Num(3.0)]);
        match name {
            "sin" => {
                if close(0.0) || close(180.0) {
                    return Some(Expr::Num(0.0));
                }
                if close(30.0) || close(150.0) {
                    return Some(half());
                }
                if close(210.0) || close(330.0) {
                    return Some(Expr::neg(half()));
                }
                if close(45.0) || close(135.0) {
                    return Some(sqrt2_2());
                }
                if close(225.0) || close(315.0) {
                    return Some(Expr::neg(sqrt2_2()));
                }
                if close(60.0) || close(120.0) {
                    return Some(sqrt3_2());
                }
                if close(240.0) || close(300.0) {
                    return Some(Expr::neg(sqrt3_2()));
                }
                if close(90.0) {
                    return Some(Expr::Num(1.0));
                }
                if close(270.0) {
                    return Some(Expr::Num(-1.0));
                }
            }
            "cos" => {
                if close(90.0) || close(270.0) {
                    return Some(Expr::Num(0.0));
                }
                if close(60.0) || close(300.0) {
                    return Some(half());
                }
                if close(120.0) || close(240.0) {
                    return Some(Expr::neg(half()));
                }
                if close(45.0) || close(315.0) {
                    return Some(sqrt2_2());
                }
                if close(135.0) || close(225.0) {
                    return Some(Expr::neg(sqrt2_2()));
                }
                if close(30.0) || close(330.0) {
                    return Some(sqrt3_2());
                }
                if close(150.0) || close(210.0) {
                    return Some(Expr::neg(sqrt3_2()));
                }
                if close(0.0) {
                    return Some(Expr::Num(1.0));
                }
                if close(180.0) {
                    return Some(Expr::Num(-1.0));
                }
            }
            "tan" => {
                if close(0.0) || close(180.0) {
                    return Some(Expr::Num(0.0));
                }
                if close(30.0) || close(210.0) {
                    return Some(sqrt3_3());
                }
                if close(150.0) || close(330.0) {
                    return Some(Expr::neg(sqrt3_3()));
                }
                if close(45.0) || close(225.0) {
                    return Some(Expr::Num(1.0));
                }
                if close(135.0) || close(315.0) {
                    return Some(Expr::Num(-1.0));
                }
                if close(60.0) || close(240.0) {
                    return Some(sqrt3());
                }
                if close(120.0) || close(300.0) {
                    return Some(Expr::neg(sqrt3()));
                }
            }
            _ => {}
        }
    }
    None
}

fn split_coeff_term(e: &Expr) -> (f64, Expr) {
    match e {
        Expr::Mul(a, b) => {
            if let Expr::Num(c) = a.as_ref() {
                (*c, (**b).clone())
            } else {
                (1.0, e.clone())
            }
        }
        Expr::Neg(inner) => {
            let (c, base) = split_coeff_term(inner);
            (-c, base)
        }
        _ => (1.0, e.clone()),
    }
}

/// Expands products over sums and positive integer powers `(a + b)^n`.
pub fn expand(expr: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Expr {
    let expanded = expand_rec(expr, angle_mode);
    let simplified = simplify_quiet(&expanded, angle_mode);
    if simplified != *expr {
        steps.push(
            "Expansao algebrica",
            simplified.to_latex(),
            "Distribuicao de multiplicacoes e potencias",
        );
    }
    simplified
}

fn expand_rec(expr: &Expr, angle_mode: AngleMode) -> Expr {
    match expr {
        Expr::Add(a, b) => Expr::add(expand_rec(a, angle_mode), expand_rec(b, angle_mode)),
        Expr::Sub(a, b) => Expr::sub(expand_rec(a, angle_mode), expand_rec(b, angle_mode)),
        Expr::Neg(a) => Expr::neg(expand_rec(a, angle_mode)),
        Expr::Mul(a, b) => {
            let ea = expand_rec(a, angle_mode);
            let eb = expand_rec(b, angle_mode);
            distribute_mul(&ea, &eb)
        }
        Expr::Pow(base, exp) => {
            let eb = expand_rec(base, angle_mode);
            if let Expr::Num(n) = exp.as_ref() {
                let ni = n.round() as i64;
                if *n >= 0.0 && (*n - ni as f64).abs() < 1e-10 && ni <= 8 {
                    if ni == 0 {
                        return Expr::Num(1.0);
                    }
                    let mut acc = eb.clone();
                    for _ in 1..ni {
                        acc = distribute_mul(&acc, &eb);
                    }
                    return acc;
                }
            }
            Expr::pow(eb, (**exp).clone())
        }
        _ => expr.clone(),
    }
}

fn distribute_mul(a: &Expr, b: &Expr) -> Expr {
    match (a, b) {
        (Expr::Add(x, y), other) => Expr::add(distribute_mul(x, other), distribute_mul(y, other)),
        (Expr::Sub(x, y), other) => Expr::sub(distribute_mul(x, other), distribute_mul(y, other)),
        (other, Expr::Add(x, y)) => Expr::add(distribute_mul(other, x), distribute_mul(other, y)),
        (other, Expr::Sub(x, y)) => Expr::sub(distribute_mul(other, x), distribute_mul(other, y)),
        _ => Expr::mul(a.clone(), b.clone()),
    }
}

/// Extracts polynomial coefficients `[c0, c1, c2, ...]` for `expr` in `var` if polynomial.
pub fn extract_poly_coeffs(expr: &Expr, var: &str, angle_mode: AngleMode) -> Option<Vec<f64>> {
    match expr {
        Expr::Num(n) => Some(vec![*n]),
        Expr::Const(_) => eval_expr(expr, &HashMap::new(), angle_mode)
            .ok()
            .map(|v| vec![v]),
        Expr::Var(v) => {
            if v == var {
                Some(vec![0.0, 1.0])
            } else {
                None
            }
        }
        Expr::Neg(a) => extract_poly_coeffs(a, var, angle_mode)
            .map(|cs| cs.into_iter().map(|c| -c).collect()),
        Expr::Add(a, b) => {
            let ca = extract_poly_coeffs(a, var, angle_mode)?;
            let cb = extract_poly_coeffs(b, var, angle_mode)?;
            Some(poly_add(&ca, &cb))
        }
        Expr::Sub(a, b) => {
            let ca = extract_poly_coeffs(a, var, angle_mode)?;
            let cb = extract_poly_coeffs(b, var, angle_mode)?;
            Some(poly_sub(&ca, &cb))
        }
        Expr::Mul(a, b) => {
            let ca = extract_poly_coeffs(a, var, angle_mode)?;
            let cb = extract_poly_coeffs(b, var, angle_mode)?;
            Some(poly_mul(&ca, &cb))
        }
        Expr::Div(a, b) => {
            if !b.contains_var(var) {
                let den = eval_expr(b, &HashMap::new(), angle_mode).ok()?;
                if den.abs() < 1e-12 {
                    return None;
                }
                let ca = extract_poly_coeffs(a, var, angle_mode)?;
                Some(ca.into_iter().map(|c| c / den).collect())
            } else {
                None
            }
        }
        Expr::Pow(base, exp) => {
            if !base.contains_var(var) && !exp.contains_var(var) {
                let v = eval_expr(expr, &HashMap::new(), angle_mode).ok()?;
                return Some(vec![v]);
            }
            let e_val = eval_expr(exp, &HashMap::new(), angle_mode).ok()?;
            let n = e_val.round() as i64;
            if n < 0 || (e_val - n as f64).abs() > 1e-10 || n > 8 {
                return None;
            }
            let base_c = extract_poly_coeffs(base, var, angle_mode)?;
            let mut acc = vec![1.0];
            for _ in 0..n {
                acc = poly_mul(&acc, &base_c);
            }
            Some(acc)
        }
        _ => {
            if !expr.contains_var(var) {
                eval_expr(expr, &HashMap::new(), angle_mode)
                    .ok()
                    .map(|v| vec![v])
            } else {
                None
            }
        }
    }
}

fn trim_poly(mut cs: Vec<f64>) -> Vec<f64> {
    while cs.len() > 1 && cs.last().is_some_and(|c| c.abs() < 1e-11) {
        cs.pop();
    }
    if cs.is_empty() {
        vec![0.0]
    } else {
        cs
    }
}

fn poly_add(a: &[f64], b: &[f64]) -> Vec<f64> {
    let n = a.len().max(b.len());
    let mut out = vec![0.0; n];
    for i in 0..n {
        out[i] = a.get(i).copied().unwrap_or(0.0) + b.get(i).copied().unwrap_or(0.0);
    }
    trim_poly(out)
}

fn poly_sub(a: &[f64], b: &[f64]) -> Vec<f64> {
    let n = a.len().max(b.len());
    let mut out = vec![0.0; n];
    for i in 0..n {
        out[i] = a.get(i).copied().unwrap_or(0.0) - b.get(i).copied().unwrap_or(0.0);
    }
    trim_poly(out)
}

fn poly_mul(a: &[f64], b: &[f64]) -> Vec<f64> {
    let mut out = vec![0.0; a.len() + b.len() - 1];
    for (i, &ca) in a.iter().enumerate() {
        for (j, &cb) in b.iter().enumerate() {
            out[i + j] += ca * cb;
        }
    }
    trim_poly(out)
}

pub fn factor(expr: &Expr, var: &str, angle_mode: AngleMode, steps: &mut StepRecorder) -> Expr {
    if let Expr::Num(n) = expr {
        if (*n - n.round()).abs() < 1e-9 && n.abs() >= 2.0 && n.abs() <= 1e12 {
            let factored = format_prime_factors_expr(n.round() as i64);
            steps.push(
                "Fatoracao em fatores primos",
                factored.to_latex(),
                "Decomposicao do numero inteiro em primos",
            );
            return factored;
        }
    }
    if let Some(coeffs) = extract_poly_coeffs(expr, var, angle_mode) {
        let mut work = trim_poly(coeffs);
        let deg = work.len() - 1;
        if deg >= 2 {
            let mut factors: Vec<Expr> = Vec::new();
            // Extract x^k factors
            let mut zero_mult = 0usize;
            while work.len() > 1 && work[0].abs() < 1e-10 {
                work.remove(0);
                zero_mult += 1;
            }
            if zero_mult == 1 {
                factors.push(Expr::Var(var.to_string()));
            } else if zero_mult > 1 {
                factors.push(Expr::pow(Expr::Var(var.to_string()), Expr::Num(zero_mult as f64)));
            }

            // Extract rational linear roots via Rational Root Theorem for deg >= 2
            while work.len() - 1 >= 2 {
                if let Some(r) = find_rational_root(&work) {
                    work = synthetic_divide(&work, r);
                    factors.push(linear_factor(var, r));
                } else {
                    break;
                }
            }

            // If residual is degree 2, try Bhaskara
            if work.len() - 1 == 2 {
                let c = work[0];
                let b = work[1];
                let a = work[2];
                let disc = b * b - 4.0 * a * c;
                if disc >= -1e-10 {
                    let sd = disc.max(0.0).sqrt();
                    let r1 = (-b - sd) / (2.0 * a);
                    let r2 = (-b + sd) / (2.0 * a);
                    factors.push(linear_factor(var, r1));
                    factors.push(linear_factor(var, r2));
                    work = vec![a];
                }
            }

            if !factors.is_empty() {
                if work.len() > 1 {
                    factors.push(poly_coeffs_to_expr(&work, var));
                } else if (work[0] - 1.0).abs() > 1e-9 {
                    factors.insert(0, Expr::num(work[0]));
                }
                let mut iter = factors.into_iter();
                let first = iter.next().unwrap();
                let factored = iter.fold(first, Expr::mul);
                steps.push(
                    "Fatoracao algebrica",
                    factored.to_latex(),
                    "Decomposicao em fatores lineares e/ou quadraticos irredutiveis",
                );
                return factored;
            }
        }
    }
    simplify(expr, angle_mode, steps)
}

fn poly_coeffs_to_expr(coeffs: &[f64], var: &str) -> Expr {
    let mut acc: Option<Expr> = None;
    for (deg, &c) in coeffs.iter().enumerate().rev() {
        if c.abs() < 1e-11 {
            continue;
        }
        let term = if deg == 0 {
            Expr::num(c)
        } else {
            let pow = if deg == 1 {
                Expr::Var(var.to_string())
            } else {
                Expr::pow(Expr::Var(var.to_string()), Expr::Num(deg as f64))
            };
            if (c - 1.0).abs() < 1e-11 {
                pow
            } else if (c + 1.0).abs() < 1e-11 {
                Expr::neg(pow)
            } else {
                Expr::mul(Expr::num(c), pow)
            }
        };
        acc = Some(match acc {
            None => term,
            Some(prev) => Expr::add(prev, term),
        });
    }
    simplify_quiet(&acc.unwrap_or(Expr::Num(0.0)), AngleMode::Rad)
}

fn find_rational_root(coeffs: &[f64]) -> Option<f64> {
    let int_coeffs: Option<Vec<i64>> = coeffs
        .iter()
        .map(|&c| {
            let r = c.round();
            if (c - r).abs() < 1e-7 && r.abs() < 1e9 {
                Some(r as i64)
            } else {
                None
            }
        })
        .collect();
    let cs = int_coeffs?;
    let a0 = cs.first()?.abs();
    let an = cs.last()?.abs();
    if a0 == 0 || an == 0 {
        return Some(0.0);
    }
    let p_divs = small_divisors(a0 as u64);
    let q_divs = small_divisors(an as u64);
    for p in p_divs {
        for &q in &q_divs {
            if gcd_u64(p, q) != 1 {
                continue;
            }
            for sign in [1.0_f64, -1.0_f64] {
                let x = sign * (p as f64) / (q as f64);
                let val = eval_horner(coeffs, x);
                if val.abs() < 1e-8 {
                    return Some(x);
                }
            }
        }
    }
    None
}

fn small_divisors(n: u64) -> Vec<u64> {
    let mut divs = Vec::new();
    let limit = (n as f64).sqrt() as u64 + 1;
    for d in 1..=limit.min(50_000) {
        if n % d == 0 {
            divs.push(d);
            if d != n / d {
                divs.push(n / d);
            }
        }
    }
    divs.sort_unstable();
    divs.truncate(64);
    divs
}

fn eval_horner(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0_f64;
    for &c in coeffs.iter().rev() {
        acc = acc * x + c;
    }
    acc
}

fn synthetic_divide(coeffs: &[f64], root: f64) -> Vec<f64> {
    let n = coeffs.len();
    if n <= 1 {
        return vec![0.0];
    }
    let mut q = vec![0.0; n - 1];
    q[n - 2] = coeffs[n - 1];
    for i in (0..(n - 2)).rev() {
        q[i] = coeffs[i + 1] + root * q[i + 1];
    }
    trim_poly(q)
}

fn linear_factor(var: &str, root: f64) -> Expr {
    if root.abs() < 1e-10 {
        Expr::Var(var.to_string())
    } else if root > 0.0 {
        Expr::sub(Expr::Var(var.to_string()), Expr::num(root))
    } else {
        Expr::add(Expr::Var(var.to_string()), Expr::num(-root))
    }
}

/// Solves `lhs = rhs` (or `expr = 0`) for `var`: polynomials (any deg), ODEs, rational, symbolic multivariable & numeric.
pub fn solve_equation(
    lhs: &Expr,
    rhs: &Expr,
    var: &str,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<SolveOutcome, String> {
    // 1. Handle simple 1st-order ODE `y' = f(x)` or `y' = k*y`
    if let Expr::Derivative { expr: inner_y, var: ind_var, order: 1 } = lhs {
        if let Expr::Var(y_name) = inner_y.as_ref() {
            if !rhs.contains_var(y_name) {
                let mut int_steps = StepRecorder::new();
                if let Some(prim) = integrate_indefinite(rhs, ind_var, angle_mode, &mut int_steps) {
                    let latex = format!("{y_name} = {} + C", prim.to_latex());
                    let plain = format!("{y_name} = {} + C", prim.to_plain());
                    steps.push(
                        "Equacao Diferencial Ordinaria separavel",
                        latex.clone(),
                        format!("Integrando ambos os lados em relacao a {ind_var}"),
                    );
                    return Ok(SolveOutcome {
                        latex,
                        plain,
                        numeric_value: None,
                        used_numeric_fallback: false,
                    });
                }
            } else if let Some(coeffs) = extract_poly_coeffs(rhs, y_name, angle_mode) {
                if coeffs.len() == 2 && coeffs[0].abs() < 1e-10 {
                    let k = coeffs[1];
                    let k_str = if (k - 1.0).abs() < 1e-10 {
                        String::new()
                    } else if (k + 1.0).abs() < 1e-10 {
                        "-".to_string()
                    } else {
                        format_clean_float(k)
                    };
                    let latex = format!("{y_name} = C e^{{{k_str}{ind_var}}}");
                    let plain = format!("{y_name} = C * exp({k_str}{ind_var})");
                    steps.push(
                        "EDO linear homogenea de 1a ordem",
                        latex.clone(),
                        "Separacao de variaveis dy/y = k dx",
                    );
                    return Ok(SolveOutcome {
                        latex,
                        plain,
                        numeric_value: None,
                        used_numeric_fallback: false,
                    });
                }
            }
        }
    }

    let diff_expr = simplify_quiet(&Expr::sub(lhs.clone(), rhs.clone()), angle_mode);
    steps.push(
        "Forma normalizada",
        format!("{} = 0", diff_expr.to_latex()),
        "Movendo todos os termos para o lado esquerdo da equacao",
    );

    if diff_expr.free_vars().is_empty() {
        if let Ok(val) =
            crate::cas::numeric::eval_expr(&diff_expr, &std::collections::HashMap::new(), angle_mode)
        {
            if val.abs() < 1e-9 {
                return Ok(SolveOutcome {
                    latex: r"\text{Identidade verdadeira } (0 = 0)".to_string(),
                    plain: "Identidade verdadeira (0 = 0)".to_string(),
                    numeric_value: None,
                    used_numeric_fallback: false,
                });
            }
            return Err(format!(
                "Igualdade falsa ({} = {})",
                lhs.to_latex(),
                rhs.to_latex()
            ));
        }
    }

    // 2. Univariate polynomial solver (any degree via Bhaskara + Rational Roots + Aberth-Ehrlich)
    if let Some(coeffs) = extract_poly_coeffs(&diff_expr, var, angle_mode) {
        return solve_univariate_poly(&coeffs, var, angle_mode, steps);
    }

    // 3. Multivariable symbolic isolation / symbolic linear & quadratic formulas
    let other_vars: Vec<String> = diff_expr
        .free_vars()
        .into_iter()
        .filter(|v| v != var)
        .collect();
    if !other_vars.is_empty() {
        if let Some(outcome) = try_solve_multivar_symbolic(lhs, rhs, &diff_expr, var, angle_mode, steps) {
            return Ok(outcome);
        }
    }

    // 4. Univariate rational equation: clear denominators containing `var`, solve, filter extraneous roots
    let mut denoms = Vec::new();
    collect_var_denominators(&diff_expr, var, &mut denoms);
    if !denoms.is_empty() {
        let mut cleared = diff_expr.clone();
        for d in &denoms {
            cleared = Expr::mul(cleared, d.clone());
        }
        let expanded_cleared = simplify_quiet(&expand_rec(&cleared, angle_mode), angle_mode);
        if let Some(poly_coeffs) = extract_poly_coeffs(&expanded_cleared, var, angle_mode) {
            if let Ok(poly_out) = solve_univariate_poly(&poly_coeffs, var, angle_mode, steps) {
                if let Some(nv) = &poly_out.numeric_value {
                    let valid_roots: Vec<f64> = nv
                        .split(',')
                        .filter_map(|s| s.trim().parse::<f64>().ok())
                        .filter(|&r| verify_root_exact(&diff_expr, &denoms, var, r, angle_mode))
                        .collect();
                    if valid_roots.is_empty() {
                        return Ok(SolveOutcome {
                            latex: r"\text{Sem solucao real } (\emptyset)".to_string(),
                            plain: "Sem solucao".to_string(),
                            numeric_value: None,
                            used_numeric_fallback: false,
                        });
                    }
                    let fmt: Vec<String> = valid_roots.iter().map(|&r| format_clean_float(r)).collect();
                    let latex = format_roots_latex(var, &fmt, false);
                    return Ok(SolveOutcome {
                        latex,
                        plain: format!("{var} = {}", fmt.join(", ")),
                        numeric_value: Some(fmt.join(", ")),
                        used_numeric_fallback: false,
                    });
                }
                return Ok(poly_out);
            }
        }
    }

    // 5. Simple & nested transcendental/radical/absolute isolation when univariate
    if let Some(outcome) = try_isolate_single_occurrence(lhs, rhs, var, angle_mode, steps) {
        return Ok(outcome);
    }
    if other_vars.is_empty() {
        if let Some((b1, b2_opt)) = isolate_var_recursive(lhs, rhs, var, angle_mode) {
            let empty = HashMap::new();
            let candidates = [Some(b1), b2_opt];
            let mut valid_vals = Vec::new();
            let mut had_any_eval = false;
            for cand_expr in candidates.into_iter().flatten() {
                let s_expr = simplify_quiet(&cand_expr, angle_mode);
                if let Ok(v) = eval_expr(&s_expr, &empty, angle_mode) {
                    had_any_eval = true;
                    if v.is_finite()
                        && verify_root_exact(&diff_expr, &denoms, var, v, angle_mode)
                        && !valid_vals.iter().any(|&old: &f64| (old - v).abs() < 1e-8)
                    {
                        valid_vals.push(v);
                    }
                }
            }
            if had_any_eval {
                if valid_vals.is_empty() {
                    steps.push(
                        "Verificacao de dominio",
                        r"\text{Sem solucao real } (\emptyset)".to_string(),
                        "Nenhuma raiz candidata satisfaz a equacao original",
                    );
                    return Ok(SolveOutcome {
                        latex: r"\text{Sem solucao real } (\emptyset)".to_string(),
                        plain: "Sem solucao".to_string(),
                        numeric_value: None,
                        used_numeric_fallback: false,
                    });
                }
                valid_vals.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
                let fmt: Vec<String> = valid_vals.iter().map(|&r| format_clean_float(r)).collect();
                let latex = format_roots_latex(var, &fmt, false);
                steps.push(
                    "Isolamento simbolico aninhado",
                    latex.clone(),
                    "Desfazendo operacoes e verificando o dominio da equacao original",
                );
                return Ok(SolveOutcome {
                    latex,
                    plain: format!("{var} = {}", fmt.join(", ")),
                    numeric_value: Some(fmt.join(", ")),
                    used_numeric_fallback: false,
                });
            }
        }
    }

    // 6. Layer-2 Numeric Root Finder Fallback across [-1000, 1000]
    let roots = find_roots_numeric(&diff_expr, var, angle_mode);
    if roots.is_empty() {
        if !other_vars.is_empty() {
            return Err(format!(
                "Equacao com multiplas variaveis ({}): isole uma variavel ou use uma forma linear/quadratica",
                diff_expr.free_vars().join(", ")
            ));
        }
        return Err(format!(
            "Nenhuma raiz real encontrada em [-1000, 1000] para {var}"
        ));
    }
    let formatted: Vec<String> = roots.iter().map(|&r| format_clean_float(r)).collect();
    let latex = format_roots_latex(var, &formatted, true);
    steps.push(
        "Solver numerico (Camada 2)",
        latex.clone(),
        "Varredura adaptativa [-1000, 1000] + metodo de Brent / Newton-Raphson",
    );
    Ok(SolveOutcome {
        latex,
        plain: format!("{var} ≈ {}", formatted.join(", ")),
        numeric_value: Some(formatted.join(", ")),
        used_numeric_fallback: true,
    })
}

fn solve_univariate_poly(
    coeffs: &[f64],
    var: &str,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<SolveOutcome, String> {
    let cs = trim_poly(coeffs.to_vec());
    let deg = cs.len() - 1;
    match deg {
        0 => {
            if cs[0].abs() < 1e-10 {
                steps.push(
                    "Identidade",
                    format!(r"{var} \in \mathbb{{R}}"),
                    "Equacao identicamente verdadeira para todo numero real",
                );
                Ok(SolveOutcome {
                    latex: format!(r"{var} \in \mathbb{{R}}"),
                    plain: format!("{var} in R"),
                    numeric_value: None,
                    used_numeric_fallback: false,
                })
            } else {
                steps.push(
                    "Contradicao",
                    r"\emptyset".to_string(),
                    "Nenhuma solucao real ou complexa satisfaz a igualdade",
                );
                Ok(SolveOutcome {
                    latex: r"\text{Sem solucao } (\emptyset)".to_string(),
                    plain: "Sem solucao".to_string(),
                    numeric_value: None,
                    used_numeric_fallback: false,
                })
            }
        }
        1 => {
            let b = cs[0];
            let a = cs[1];
            let root = -b / a;
            let exact_expr = simplify_quiet(&Expr::div(Expr::num(-b), Expr::num(a)), angle_mode);
            steps.push(
                "Isolamento linear",
                format!("{var} = {}", exact_expr.to_latex()),
                format!(
                    "Dividindo {} por {}",
                    format_clean_float(-b),
                    format_clean_float(a)
                ),
            );
            Ok(SolveOutcome {
                latex: format!("{var} = {}", exact_expr.to_latex()),
                plain: format!("{var} = {}", format_clean_float(root)),
                numeric_value: Some(format_clean_float(root)),
                used_numeric_fallback: false,
            })
        }
        2 => {
            let c = cs[0];
            let b = cs[1];
            let a = cs[2];
            let delta = b * b - 4.0 * a * c;
            steps.push(
                "Discriminante (Bhaskara)",
                format!(
                    r"\Delta = ({})^2 - 4 \cdot {} \cdot {} = {}",
                    format_clean_float(b),
                    format_clean_float(a),
                    format_clean_float(c),
                    format_clean_float(delta)
                ),
                "Calculo do discriminante para equacao quadratica",
            );
            if delta > 1e-10 {
                let sd = delta.sqrt();
                let r1 = (-b - sd) / (2.0 * a);
                let r2 = (-b + sd) / (2.0 * a);
                let s1 = format_clean_float(r1);
                let s2 = format_clean_float(r2);
                steps.push(
                    "Raizes reais distintas",
                    format!("{var}_1 = {s1}, \\quad {var}_2 = {s2}"),
                    "Aplicando x = (-b +- sqrt(Delta)) / (2a)",
                );
                Ok(SolveOutcome {
                    latex: format!("{var}_1 = {s1}, \\quad {var}_2 = {s2}"),
                    plain: format!("{var} = {s1}, {s2}"),
                    numeric_value: Some(format!("{s1}, {s2}")),
                    used_numeric_fallback: false,
                })
            } else if delta.abs() <= 1e-10 {
                let r = -b / (2.0 * a);
                let sr = format_clean_float(r);
                steps.push(
                    "Raiz real dupla",
                    format!("{var} = {sr}"),
                    "Discriminante nulo: unica raiz real de multiplicidade 2",
                );
                Ok(SolveOutcome {
                    latex: format!("{var} = {sr}"),
                    plain: format!("{var} = {sr}"),
                    numeric_value: Some(sr),
                    used_numeric_fallback: false,
                })
            } else {
                let real = -b / (2.0 * a);
                let imag = (-delta).sqrt() / (2.0 * a).abs();
                let r_str = format_clean_float(real);
                let i_str = format_clean_float(imag);
                let res_latex = if real.abs() < 1e-10 {
                    format!("{var} = \\pm {i_str}i")
                } else {
                    format!("{var} = {r_str} \\pm {i_str}i")
                };
                steps.push(
                    "Raizes complexas conjugadas",
                    res_latex.clone(),
                    "Discriminante negativo produz par complexo conjugado",
                );
                Ok(SolveOutcome {
                    latex: res_latex.clone(),
                    plain: res_latex,
                    numeric_value: None,
                    used_numeric_fallback: false,
                })
            }
        }
        _ => {
            // Degree >= 3: extract rational roots + Aberth-Ehrlich for all remaining real/complex roots
            let all_roots: Vec<Complex64> = poly_roots_complex(&cs);
            let mut real_strs = Vec::new();
            let mut all_strs = Vec::new();
            for r in &all_roots {
                let s = format_complex_string(*r);
                if r.im.abs() < 1e-7 {
                    real_strs.push(s.clone());
                }
                all_strs.push(s);
            }
            let latex = format_roots_latex(var, &all_strs, false);
            let plain = format!("{var} = {}", all_strs.join(", "));
            steps.push(
                format!("Solucao polinomial (grau {deg})"),
                latex.clone(),
                "Decomposicao de raizes reais e complexas via Aberth-Ehrlich",
            );
            Ok(SolveOutcome {
                latex,
                plain,
                numeric_value: if real_strs.is_empty() {
                    None
                } else {
                    Some(real_strs.join(", "))
                },
                used_numeric_fallback: false,
            })
        }
    }
}

fn try_solve_multivar_symbolic(
    lhs: &Expr,
    rhs: &Expr,
    diff_expr: &Expr,
    var: &str,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Option<SolveOutcome> {
    // A. Symbolic isolation if var appears once cleanly
    if let Some((target, branch_opt)) = isolate_var_recursive(lhs, rhs, var, angle_mode) {
        let simp = simplify_quiet(&target, angle_mode);
        let latex = match branch_opt {
            Some(ref alt) => {
                let s_alt = simplify_quiet(alt, angle_mode);
                format!("{var}_1 = {}, \\quad {var}_2 = {}", simp.to_latex(), s_alt.to_latex())
            }
            None => format!("{var} = {}", simp.to_latex()),
        };
        let plain = match branch_opt {
            Some(ref alt) => {
                let s_alt = simplify_quiet(alt, angle_mode);
                format!("{var} = {}, {}", simp.to_plain(), s_alt.to_plain())
            }
            None => format!("{var} = {}", simp.to_plain()),
        };
        steps.push(
            format!("Isolamento simbolico de {var}"),
            latex.clone(),
            "Aplicando operacoes inversas passo a passo preservando os demais parametros",
        );
        return Some(SolveOutcome {
            latex,
            plain,
            numeric_value: None,
            used_numeric_fallback: false,
        });
    }

    // B. Symbolic linearity in `var`: d(diff)/d(var) = A independent of `var`, B = diff|_{var=0}
    if let Ok(a_raw) = diff_once(diff_expr, var) {
        let a = simplify_quiet(&a_raw, angle_mode);
        if !a.contains_var(var) {
            let b = simplify_quiet(&diff_expr.substitute(var, &Expr::Num(0.0)), angle_mode);
            let sol = simplify_quiet(&Expr::div(Expr::neg(b), a), angle_mode);
            let latex = format!("{var} = {}", sol.to_latex());
            let plain = format!("{var} = {}", sol.to_plain());
            steps.push(
                format!("Resolucao linear simbolica em {var}"),
                latex.clone(),
                "Isolando os termos em funcao dos demais simbolos",
            );
            return Some(SolveOutcome {
                latex,
                plain,
                numeric_value: None,
                used_numeric_fallback: false,
            });
        }

        // C. Symbolic quadratic in `var`: d^2(diff)/d(var)^2 = 2A independent of `var`
        if let Ok(da_raw) = diff_once(&a, var) {
            let two_a = simplify_quiet(&da_raw, angle_mode);
            if !two_a.contains_var(var) {
                let a_coef = simplify_quiet(&Expr::div(two_a, Expr::Num(2.0)), angle_mode);
                let b_coef = simplify_quiet(&a.substitute(var, &Expr::Num(0.0)), angle_mode);
                let c_coef = simplify_quiet(&diff_expr.substitute(var, &Expr::Num(0.0)), angle_mode);
                let disc = simplify_quiet(
                    &Expr::sub(
                        Expr::pow(b_coef.clone(), Expr::Num(2.0)),
                        Expr::mul(Expr::Num(4.0), Expr::mul(a_coef.clone(), c_coef)),
                    ),
                    angle_mode,
                );
                let denom = simplify_quiet(&Expr::mul(Expr::Num(2.0), a_coef), angle_mode);
                let neg_b = simplify_quiet(&Expr::neg(b_coef), angle_mode);
                let latex = format!(
                    r"{var} = \frac{{{} \pm \sqrt{{{}}}}}{{{}}}",
                    neg_b.to_latex(),
                    disc.to_latex(),
                    denom.to_latex()
                );
                let plain = format!(
                    "{var} = ({} +- sqrt({})) / ({})",
                    neg_b.to_plain(),
                    disc.to_plain(),
                    denom.to_plain()
                );
                steps.push(
                    format!("Formula quadratica simbolica em {var}"),
                    latex.clone(),
                    "Aplicando Bhaskara mantendo os parametros simbolicos",
                );
                return Some(SolveOutcome {
                    latex,
                    plain,
                    numeric_value: None,
                    used_numeric_fallback: false,
                });
            }
        }
    }
    None
}

fn isolate_var_recursive(
    lhs: &Expr,
    rhs: &Expr,
    var: &str,
    angle_mode: AngleMode,
) -> Option<(Expr, Option<Expr>)> {
    if !lhs.contains_var(var) && rhs.contains_var(var) {
        return isolate_var_recursive(rhs, lhs, var, angle_mode);
    }
    if !lhs.contains_var(var) || rhs.contains_var(var) {
        return None;
    }
    if matches!(lhs, Expr::Var(v) if v == var) {
        return Some((rhs.clone(), None));
    }
    match lhs {
        Expr::Neg(a) => isolate_var_recursive(a, &Expr::neg(rhs.clone()), var, angle_mode),
        Expr::Add(a, b) if !b.contains_var(var) => {
            isolate_var_recursive(a, &Expr::sub(rhs.clone(), (**b).clone()), var, angle_mode)
        }
        Expr::Add(a, b) if !a.contains_var(var) => {
            isolate_var_recursive(b, &Expr::sub(rhs.clone(), (**a).clone()), var, angle_mode)
        }
        Expr::Sub(a, b) if !b.contains_var(var) => {
            isolate_var_recursive(a, &Expr::add(rhs.clone(), (**b).clone()), var, angle_mode)
        }
        Expr::Sub(a, b) if !a.contains_var(var) => {
            isolate_var_recursive(b, &Expr::sub((**a).clone(), rhs.clone()), var, angle_mode)
        }
        Expr::Mul(a, b) if !b.contains_var(var) => {
            isolate_var_recursive(a, &Expr::div(rhs.clone(), (**b).clone()), var, angle_mode)
        }
        Expr::Mul(a, b) if !a.contains_var(var) => {
            isolate_var_recursive(b, &Expr::div(rhs.clone(), (**a).clone()), var, angle_mode)
        }
        Expr::Div(a, b) if !b.contains_var(var) => {
            isolate_var_recursive(a, &Expr::mul(rhs.clone(), (**b).clone()), var, angle_mode)
        }
        Expr::Div(a, b) if !a.contains_var(var) => {
            isolate_var_recursive(b, &Expr::div((**a).clone(), rhs.clone()), var, angle_mode)
        }
        Expr::Pow(base, exp) if !base.contains_var(var) => {
            let target = if matches!(base.as_ref(), Expr::Const(MathConst::E)) {
                Expr::Func("ln".to_string(), vec![rhs.clone()])
            } else {
                Expr::div(
                    Expr::Func("ln".to_string(), vec![rhs.clone()]),
                    Expr::Func("ln".to_string(), vec![(**base).clone()]),
                )
            };
            isolate_var_recursive(exp, &target, var, angle_mode)
        }
        Expr::Pow(base, exp) if !exp.contains_var(var) => {
            if let Expr::Num(n) = exp.as_ref() {
                if (*n - 2.0).abs() < 1e-10 {
                    let sq = Expr::Func("sqrt".to_string(), vec![rhs.clone()]);
                    let (p1, _) = isolate_var_recursive(base, &sq, var, angle_mode)?;
                    let (p2, _) = isolate_var_recursive(base, &Expr::neg(sq), var, angle_mode)?;
                    return Some((p1, Some(p2)));
                }
            }
            let inv = Expr::pow(rhs.clone(), Expr::div(Expr::Num(1.0), (**exp).clone()));
            isolate_var_recursive(base, &inv, var, angle_mode)
        }
        Expr::Func(name, args) if args.len() == 1 => match name.as_str() {
            "sqrt" => {
                isolate_var_recursive(&args[0], &Expr::pow(rhs.clone(), Expr::Num(2.0)), var, angle_mode)
            }
            "exp" => {
                isolate_var_recursive(&args[0], &Expr::Func("ln".to_string(), vec![rhs.clone()]), var, angle_mode)
            }
            "ln" => isolate_var_recursive(
                &args[0],
                &Expr::pow(Expr::Const(MathConst::E), rhs.clone()),
                var,
                angle_mode,
            ),
            "abs" => {
                let (p1, _) = isolate_var_recursive(&args[0], rhs, var, angle_mode)?;
                let (p2, _) = isolate_var_recursive(&args[0], &Expr::neg(rhs.clone()), var, angle_mode)?;
                Some((p1, Some(p2)))
            }
            _ => None,
        },
        _ => None,
    }
}

fn collect_var_denominators(expr: &Expr, var: &str, out: &mut Vec<Expr>) {
    match expr {
        Expr::Div(a, b) => {
            if b.contains_var(var) {
                out.push((**b).clone());
            }
            collect_var_denominators(a, var, out);
            collect_var_denominators(b, var, out);
        }
        Expr::Neg(a) | Expr::Deg(a) => collect_var_denominators(a, var, out),
        Expr::Add(a, b) | Expr::Sub(a, b) | Expr::Mul(a, b) | Expr::Pow(a, b) => {
            collect_var_denominators(a, var, out);
            collect_var_denominators(b, var, out);
        }
        Expr::Func(_, args) => {
            for a in args {
                collect_var_denominators(a, var, out);
            }
        }
        _ => {}
    }
}

fn verify_root_exact(
    diff_expr: &Expr,
    denoms: &[Expr],
    var: &str,
    cand: f64,
    angle_mode: AngleMode,
) -> bool {
    let mut vars = HashMap::new();
    vars.insert(var.to_string(), cand);
    for d in denoms {
        if eval_expr(d, &vars, angle_mode).map_or(true, |v| v.abs() < 1e-8) {
            return false;
        }
    }
    eval_expr(diff_expr, &vars, angle_mode).is_ok_and(|v| v.abs() < 1e-5)
}

fn format_roots_latex(var: &str, vals: &[String], approx: bool) -> String {
    let op = if approx { r"\approx" } else { "=" };
    if vals.len() == 1 {
        format!("{var} {op} {}", vals[0])
    } else {
        vals.iter()
            .enumerate()
            .map(|(i, v)| format!("{var}_{{{}}} {op} {v}", i + 1))
            .collect::<Vec<_>>()
            .join(", \\quad ")
    }
}

fn try_isolate_single_occurrence(
    lhs: &Expr,
    rhs: &Expr,
    var: &str,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Option<SolveOutcome> {
    if rhs.contains_var(var) || !lhs.contains_var(var) {
        return None;
    }
    let rhs_val = eval_expr(rhs, &HashMap::new(), angle_mode).ok()?;

    // Handle `|a*x + b| = k` and general nested isolation with numeric RHS
    if let Expr::Func(name, args) = lhs {
        if args.len() == 1 && name == "abs" {
            if rhs_val < 0.0 {
                return Some(SolveOutcome {
                    latex: r"\text{Sem solucao } (\emptyset)".to_string(),
                    plain: "Sem solucao".to_string(),
                    numeric_value: None,
                    used_numeric_fallback: false,
                });
            }
            let diff_pos = simplify_quiet(&Expr::sub(args[0].clone(), Expr::num(rhs_val)), angle_mode);
            let diff_neg = simplify_quiet(&Expr::add(args[0].clone(), Expr::num(rhs_val)), angle_mode);
            let mut roots = Vec::new();
            for sub in [diff_pos, diff_neg] {
                if let Some(cs) = extract_poly_coeffs(&sub, var, angle_mode) {
                    if cs.len() == 2 && cs[1].abs() > 1e-12 {
                        let r = -cs[0] / cs[1];
                        if !roots.iter().any(|&old: &f64| (old - r).abs() < 1e-8) {
                            roots.push(r);
                        }
                    }
                }
            }
            if !roots.is_empty() {
                roots.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
                let fmt: Vec<String> = roots.iter().map(|&r| format_clean_float(r)).collect();
                let latex = format_roots_latex(var, &fmt, false);
                steps.push("Equacao modular", latex.clone(), "Resolvendo u = k e u = -k");
                return Some(SolveOutcome {
                    latex,
                    plain: format!("{var} = {}", fmt.join(", ")),
                    numeric_value: Some(fmt.join(", ")),
                    used_numeric_fallback: false,
                });
            }
        }
    }

    let (res_val, desc) = match lhs {
        Expr::Func(name, args) if args.len() == 1 && matches!(args[0], Expr::Var(ref v) if v == var) => {
            match name.as_str() {
                "exp" if rhs_val > 0.0 => (rhs_val.ln(), "Aplicando ln em ambos os lados"),
                "ln" => (rhs_val.exp(), "Aplicando exponencial em ambos os lados"),
                "sqrt" if rhs_val >= 0.0 => (rhs_val * rhs_val, "Elevando ambos os lados ao quadrado"),
                "sin" if (-1.0..=1.0).contains(&rhs_val) => {
                    let r = rhs_val.asin();
                    let val = if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r };
                    (val, "Aplicando arcsin (ramo principal)")
                }
                "cos" if (-1.0..=1.0).contains(&rhs_val) => {
                    let r = rhs_val.acos();
                    let val = if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r };
                    (val, "Aplicando arccos (ramo principal)")
                }
                "tan" => {
                    let r = rhs_val.atan();
                    let val = if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r };
                    (val, "Aplicando arctan (ramo principal)")
                }
                _ => return None,
            }
        }
        Expr::Pow(base, exp) if matches!(base.as_ref(), Expr::Const(MathConst::E)) && matches!(exp.as_ref(), Expr::Var(ref v) if v == var) && rhs_val > 0.0 => {
            (rhs_val.ln(), "Aplicando ln em ambos os lados")
        }
        _ => return None,
    };

    let s = format_clean_float(res_val);
    let latex = format!("{var} = {s}");
    steps.push("Isolamento simbolico", latex.clone(), desc);
    Some(SolveOutcome {
        latex,
        plain: format!("{var} = {s}"),
        numeric_value: Some(s),
        used_numeric_fallback: false,
    })
}
