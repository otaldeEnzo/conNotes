use std::collections::HashMap;
use std::f64::consts::{E, PI};

use super::ast::{format_clean_float, AngleMode, Expr, MathConst};
use super::stats_discrete::gcd_u64;

/// Evaluates an AST expression numerically given variable bindings and angular mode.
pub fn eval_expr(
    expr: &Expr,
    vars: &HashMap<String, f64>,
    angle_mode: AngleMode,
) -> Result<f64, String> {
    match expr {
        Expr::Num(n) => Ok(*n),
        Expr::Const(MathConst::Pi) => Ok(PI),
        Expr::Const(MathConst::E) => Ok(E),
        Expr::Const(MathConst::Inf) => Ok(f64::INFINITY),
        Expr::Var(name) => vars
            .get(name)
            .copied()
            .ok_or_else(|| format!("Variavel nao ligada: {name}")),
        Expr::Neg(a) => Ok(-eval_expr(a, vars, angle_mode)?),
        Expr::Deg(a) => {
            let deg = eval_expr(a, vars, angle_mode)?;
            Ok(deg * PI / 180.0)
        }
        Expr::Add(a, b) => Ok(eval_expr(a, vars, angle_mode)? + eval_expr(b, vars, angle_mode)?),
        Expr::Sub(a, b) => Ok(eval_expr(a, vars, angle_mode)? - eval_expr(b, vars, angle_mode)?),
        Expr::Mul(a, b) => Ok(eval_expr(a, vars, angle_mode)? * eval_expr(b, vars, angle_mode)?),
        Expr::Div(a, b) => {
            let denom = eval_expr(b, vars, angle_mode)?;
            if denom.abs() < 1e-15 {
                Err("Divisao por zero".to_string())
            } else {
                Ok(eval_expr(a, vars, angle_mode)? / denom)
            }
        }
        Expr::Pow(a, b) => {
            let base = eval_expr(a, vars, angle_mode)?;
            let exp = eval_expr(b, vars, angle_mode)?;
            if base < 0.0 && (exp - exp.round()).abs() > 1e-12 {
                // Check rational odd-root like x^(1/3)
                if (1.0 / exp - (1.0 / exp).round()).abs() < 1e-10 {
                    let denom = (1.0 / exp).round() as i64;
                    if denom % 2 != 0 {
                        return Ok(-(-base).powf(exp));
                    }
                }
                return Err("Potencia real de base negativa".to_string());
            }
            let res = base.powf(exp);
            if res.is_nan() {
                Err("Resultado indefinido na potencia".to_string())
            } else {
                Ok(res)
            }
        }
        Expr::Func(name, args) => eval_func(name, args, vars, angle_mode),
        Expr::Equation(lhs, rhs) => {
            Ok(eval_expr(lhs, vars, angle_mode)? - eval_expr(rhs, vars, angle_mode)?)
        }
        Expr::Sum {
            expr,
            var,
            lower,
            upper,
        } => {
            let lo = eval_expr(lower, vars, angle_mode)?.round() as i64;
            let hi = eval_expr(upper, vars, angle_mode)?.round() as i64;
            if hi - lo > 100_000 {
                return Err("Intervalo de somatorio muito grande".to_string());
            }
            let mut local_vars = vars.clone();
            let mut acc = 0.0;
            for i in lo..=hi {
                local_vars.insert(var.clone(), i as f64);
                acc += eval_expr(expr, &local_vars, angle_mode)?;
            }
            Ok(acc)
        }
        Expr::Product {
            expr,
            var,
            lower,
            upper,
        } => {
            let lo = eval_expr(lower, vars, angle_mode)?.round() as i64;
            let hi = eval_expr(upper, vars, angle_mode)?.round() as i64;
            if hi - lo > 10_000 {
                return Err("Intervalo de produtorio muito grande".to_string());
            }
            let mut local_vars = vars.clone();
            let mut prod = 1.0;
            for i in lo..=hi {
                local_vars.insert(var.clone(), i as f64);
                prod *= eval_expr(expr, &local_vars, angle_mode)?;
            }
            Ok(prod)
        }
        Expr::Integral {
            expr,
            var,
            lower: Some(lo),
            upper: Some(hi),
        } => {
            let a = eval_expr(lo, vars, angle_mode)?;
            let b = eval_expr(hi, vars, angle_mode)?;
            integrate_numeric_simpson(expr, var, a, b, vars, angle_mode)
        }
        _ => Err("Expressao nao avaliavel numericamente".to_string()),
    }
}

fn eval_angle_arg(arg: &Expr, vars: &HashMap<String, f64>, angle_mode: AngleMode) -> Result<f64, String> {
    match arg {
        Expr::Deg(inner) => Ok(eval_expr(inner, vars, angle_mode)? * PI / 180.0),
        _ => {
            let val = eval_expr(arg, vars, angle_mode)?;
            match angle_mode {
                AngleMode::Rad => Ok(val),
                AngleMode::Deg => Ok(val * PI / 180.0),
            }
        }
    }
}

fn eval_func(
    name: &str,
    args: &[Expr],
    vars: &HashMap<String, f64>,
    angle_mode: AngleMode,
) -> Result<f64, String> {
    match name {
        "sin" if args.len() == 1 => Ok(eval_angle_arg(&args[0], vars, angle_mode)?.sin()),
        "cos" if args.len() == 1 => Ok(eval_angle_arg(&args[0], vars, angle_mode)?.cos()),
        "tan" if args.len() == 1 => {
            let rad = eval_angle_arg(&args[0], vars, angle_mode)?;
            let c = rad.cos();
            if c.abs() < 1e-13 {
                Err("Tangente indefinida".to_string())
            } else {
                Ok(rad.tan())
            }
        }
        "csc" if args.len() == 1 => {
            let s = eval_angle_arg(&args[0], vars, angle_mode)?.sin();
            if s.abs() < 1e-13 {
                Err("Cossecante indefinida".to_string())
            } else {
                Ok(1.0 / s)
            }
        }
        "sec" if args.len() == 1 => {
            let c = eval_angle_arg(&args[0], vars, angle_mode)?.cos();
            if c.abs() < 1e-13 {
                Err("Secante indefinida".to_string())
            } else {
                Ok(1.0 / c)
            }
        }
        "cot" if args.len() == 1 => {
            let rad = eval_angle_arg(&args[0], vars, angle_mode)?;
            let s = rad.sin();
            if s.abs() < 1e-13 {
                Err("Cotangente indefinida".to_string())
            } else {
                Ok(rad.cos() / s)
            }
        }
        "asin" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if !(-1.0..=1.0).contains(&v) {
                return Err("Dominio invalido para arcsin".to_string());
            }
            let r = v.asin();
            Ok(if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r })
        }
        "acos" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if !(-1.0..=1.0).contains(&v) {
                return Err("Dominio invalido para arccos".to_string());
            }
            let r = v.acos();
            Ok(if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r })
        }
        "atan" if args.len() == 1 => {
            let r = eval_expr(&args[0], vars, angle_mode)?.atan();
            Ok(if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r })
        }
        "sinh" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.sinh()),
        "cosh" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.cosh()),
        "tanh" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.tanh()),
        "asinh" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.asinh()),
        "acosh" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v < 1.0 {
                Err("Dominio invalido para acosh".to_string())
            } else {
                Ok(v.acosh())
            }
        }
        "atanh" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v <= -1.0 || v >= 1.0 {
                Err("Dominio invalido para atanh".to_string())
            } else {
                Ok(v.atanh())
            }
        }
        "acot" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            let r = if v.abs() < 1e-15 { PI * 0.5 } else { (1.0 / v).atan() };
            Ok(if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r })
        }
        "asec" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v.abs() < 1.0 {
                Err("Dominio invalido para arcsec".to_string())
            } else {
                let r = (1.0 / v).acos();
                Ok(if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r })
            }
        }
        "acsc" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v.abs() < 1.0 {
                Err("Dominio invalido para arccsc".to_string())
            } else {
                let r = (1.0 / v).asin();
                Ok(if angle_mode == AngleMode::Deg { r * 180.0 / PI } else { r })
            }
        }
        "ln" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v <= 0.0 {
                Err("Logaritmo de numero nao positivo".to_string())
            } else {
                Ok(v.ln())
            }
        }
        "log" => {
            if args.len() == 1 {
                let v = eval_expr(&args[0], vars, angle_mode)?;
                if v <= 0.0 {
                    Err("Logaritmo de numero nao positivo".to_string())
                } else {
                    Ok(v.log10())
                }
            } else if args.len() == 2 {
                let base = eval_expr(&args[0], vars, angle_mode)?;
                let v = eval_expr(&args[1], vars, angle_mode)?;
                if base <= 0.0 || (base - 1.0).abs() < 1e-12 || v <= 0.0 {
                    Err("Dominio invalido para logaritmo".to_string())
                } else {
                    Ok(v.log(base))
                }
            } else {
                Err("Numero invalido de argumentos para log".to_string())
            }
        }
        "log2" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v <= 0.0 {
                Err("Logaritmo de numero nao positivo".to_string())
            } else {
                Ok(v.log2())
            }
        }
        "log10" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v <= 0.0 {
                Err("Logaritmo de numero nao positivo".to_string())
            } else {
                Ok(v.log10())
            }
        }
        "exp" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.exp()),
        "cbrt" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.cbrt()),
        "sqrt" => {
            if args.len() == 1 {
                let v = eval_expr(&args[0], vars, angle_mode)?;
                if v < 0.0 {
                    Err("Raiz quadrada de numero negativo".to_string())
                } else {
                    Ok(v.sqrt())
                }
            } else if args.len() == 2 {
                let v = eval_expr(&args[0], vars, angle_mode)?;
                let n = eval_expr(&args[1], vars, angle_mode)?;
                if n.abs() < 1e-12 {
                    Err("Indice de raiz zero".to_string())
                } else if v < 0.0 && (n.round() as i64) % 2 != 0 && (n - n.round()).abs() < 1e-10 {
                    Ok(-(-v).powf(1.0 / n))
                } else if v < 0.0 {
                    Err("Raiz par de numero negativo".to_string())
                } else {
                    Ok(v.powf(1.0 / n))
                }
            } else {
                Err("Argumentos invalidos para sqrt".to_string())
            }
        }
        "abs" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.abs()),
        "floor" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.floor()),
        "ceil" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.ceil()),
        "round" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?.round()),
        "sgn" | "sign" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            Ok(if v > 0.0 { 1.0 } else if v < 0.0 { -1.0 } else { 0.0 })
        }
        "mod" if args.len() == 2 => {
            let a = eval_expr(&args[0], vars, angle_mode)?;
            let b = eval_expr(&args[1], vars, angle_mode)?;
            if b.abs() < 1e-12 {
                Err("Modulo por zero".to_string())
            } else {
                Ok(((a % b) + b.abs()) % b.abs())
            }
        }
        "binom" | "ncr" | "comb" if args.len() == 2 => {
            let n = eval_expr(&args[0], vars, angle_mode)?;
            let k = eval_expr(&args[1], vars, angle_mode)?;
            if n < 0.0 || k < 0.0 || (n - n.round()).abs() > 1e-9 || (k - k.round()).abs() > 1e-9 {
                return Err("Binomial exige inteiros nao negativos".to_string());
            }
            let ni = n.round() as u64;
            let ki = k.round() as u64;
            if ki > ni {
                return Ok(0.0);
            }
            let kk = ki.min(ni - ki);
            let mut res = 1.0_f64;
            for i in 1..=kk {
                res = res * ((ni - kk + i) as f64) / (i as f64);
            }
            Ok(res.round())
        }
        "perm" | "npr" if args.len() == 2 => {
            let n = eval_expr(&args[0], vars, angle_mode)?;
            let k = eval_expr(&args[1], vars, angle_mode)?;
            if n < 0.0 || k < 0.0 || (n - n.round()).abs() > 1e-9 || (k - k.round()).abs() > 1e-9 {
                return Err("Permutacao exige inteiros nao negativos".to_string());
            }
            let ni = n.round() as u64;
            let ki = k.round() as u64;
            if ki > ni {
                return Ok(0.0);
            }
            let mut res = 1.0_f64;
            for i in 0..ki {
                res *= (ni - i) as f64;
            }
            Ok(res)
        }
        "gcd" if args.len() == 2 => {
            let a = eval_expr(&args[0], vars, angle_mode)?.round().abs() as u64;
            let b = eval_expr(&args[1], vars, angle_mode)?.round().abs() as u64;
            Ok(gcd_u64(a, b) as f64)
        }
        "lcm" if args.len() == 2 => {
            let a = eval_expr(&args[0], vars, angle_mode)?.round().abs() as u64;
            let b = eval_expr(&args[1], vars, angle_mode)?.round().abs() as u64;
            let g = gcd_u64(a, b).max(1);
            Ok(((a / g) * b) as f64)
        }
        "min" if !args.is_empty() => {
            let mut m = f64::INFINITY;
            for a in args {
                m = m.min(eval_expr(a, vars, angle_mode)?);
            }
            Ok(m)
        }
        "max" if !args.is_empty() => {
            let mut m = f64::NEG_INFINITY;
            for a in args {
                m = m.max(eval_expr(a, vars, angle_mode)?);
            }
            Ok(m)
        }
        "factorial" if args.len() == 1 => {
            let v = eval_expr(&args[0], vars, angle_mode)?;
            if v < 0.0 || (v - v.round()).abs() > 1e-9 || v > 170.0 {
                Err("Fatorial valido apenas para inteiros 0..170".to_string())
            } else {
                let n = v.round() as u64;
                let mut prod = 1.0_f64;
                for i in 2..=n {
                    prod *= i as f64;
                }
                Ok(prod)
            }
        }
        "deg" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)? * PI / 180.0),
        "rad" if args.len() == 1 => Ok(eval_expr(&args[0], vars, angle_mode)?),
        _ => Err(format!("Funcao desconhecida ou argumentos invalidos: {name}")),
    }
}

/// Layer-2 numeric root finder: adaptive grid scan + Brent's method + Newton-Raphson refinement.
pub fn find_roots_numeric(expr: &Expr, var: &str, angle_mode: AngleMode) -> Vec<f64> {
    let f = |x: f64| -> Option<f64> {
        let mut vars = HashMap::new();
        vars.insert(var.to_string(), x);
        eval_expr(expr, &vars, angle_mode).ok().filter(|v| v.is_finite())
    };

    // Build multi-resolution grid: dense near origin and [-20, 20], medium in [-100, 100], broad in [-1000, 1000]
    let mut grid: Vec<f64> = Vec::with_capacity(3200);
    let mut x: f64 = -1000.0;
    while x < -100.0 {
        grid.push(x);
        x += 2.0;
    }
    x = -100.0;
    while x < -20.0 {
        grid.push(x);
        x += 0.25;
    }
    x = -20.0;
    while x <= 20.0 {
        grid.push(x);
        if x.abs() < 0.015 {
            for probe in [-1e-3, -1e-6, -1e-9, 0.0, 1e-9, 1e-6, 1e-3] {
                grid.push(probe);
            }
        }
        x += 0.025;
    }
    x = 20.25;
    while x <= 100.0 {
        grid.push(x);
        x += 0.25;
    }
    x = 102.0;
    while x <= 1000.0 {
        grid.push(x);
        x += 2.0;
    }
    grid.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    grid.dedup_by(|a, b| (*a - *b).abs() < 1e-11);

    let mut roots: Vec<f64> = Vec::new();
    let mut prev_x = grid[0];
    let mut prev_y = f(prev_x);

    for &curr_x in &grid[1..] {
        let curr_y = f(curr_x);
        if let (Some(y0), Some(y1)) = (prev_y, curr_y) {
            if y0.abs() < 1e-10 {
                push_unique_root(&mut roots, prev_x, &f);
            } else if y0 * y1 < 0.0 && y0.abs() < 1e4 && y1.abs() < 1e4 {
                if let Some(r) = brent_root(&f, prev_x, curr_x, 1e-11, 80) {
                    push_unique_root(&mut roots, r, &f);
                }
            } else if y0.abs() < 0.25 && y1.abs() < 0.25 {
                // Possible tangent root (even multiplicity) — refine via Newton-Raphson
                if let Some(r) = newton_root(&f, 0.5 * (prev_x + curr_x), 40) {
                    push_unique_root(&mut roots, r, &f);
                }
            }
        }
        prev_x = curr_x;
        prev_y = curr_y;
    }
    if prev_y.is_some_and(|y| y.abs() < 1e-10) {
        push_unique_root(&mut roots, prev_x, &f);
    }

    roots.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    roots
}

fn push_unique_root<F>(roots: &mut Vec<f64>, candidate: f64, f: &F)
where
    F: Fn(f64) -> Option<f64>,
{
    if !candidate.is_finite() {
        return;
    }
    if let Some(val) = f(candidate) {
        if val.abs() > 1e-5 {
            return;
        }
    } else {
        return;
    }
    let snapped = if candidate.abs() < 1e-10 {
        0.0
    } else if (candidate - candidate.round()).abs() < 1e-9 {
        candidate.round()
    } else {
        candidate
    };
    if !roots.iter().any(|&r| (r - snapped).abs() < 1e-6) {
        roots.push(snapped);
    }
}

fn brent_root<F>(f: &F, mut a: f64, mut b: f64, tol: f64, max_iter: usize) -> Option<f64>
where
    F: Fn(f64) -> Option<f64>,
{
    let mut fa = f(a)?;
    let mut fb = f(b)?;
    if fa * fb > 0.0 {
        return None;
    }
    let mut c = a;
    let mut fc = fa;
    let mut d = b - a;
    let mut e = d;

    for _ in 0..max_iter {
        if fb * fc > 0.0 {
            c = a;
            fc = fa;
            d = b - a;
            e = d;
        }
        if fc.abs() < fb.abs() {
            a = b;
            b = c;
            c = a;
            fa = fb;
            fb = fc;
            fc = fa;
        }
        let tol1 = 2.0 * f64::EPSILON * b.abs() + 0.5 * tol;
        let xm = 0.5 * (c - b);
        if xm.abs() <= tol1 || fb.abs() < 1e-13 {
            return Some(b);
        }
        if e.abs() >= tol1 && fa.abs() > fb.abs() {
            let s = fb / fa;
            let (p, q) = if (a - c).abs() < 1e-15 {
                let p = 2.0 * xm * s;
                let q = 1.0 - s;
                (p, q)
            } else {
                let q_r = fa / fc;
                let r = fb / fc;
                let p = s * (2.0 * xm * q_r * (q_r - r) - (b - a) * (r - 1.0));
                let q = (q_r - 1.0) * (r - 1.0) * (s - 1.0);
                (p, q)
            };
            let (p, q) = if p > 0.0 { (p, -q) } else { (-p, q) };
            let min1 = 3.0 * xm * q - (tol1 * q).abs();
            let min2 = (e * q).abs();
            if 2.0 * p < min1.min(min2) {
                e = d;
                d = p / q;
            } else {
                d = xm;
                e = d;
            }
        } else {
            d = xm;
            e = d;
        }
        a = b;
        fa = fb;
        b += if d.abs() > tol1 {
            d
        } else if xm >= 0.0 {
            tol1
        } else {
            -tol1
        };
        fb = f(b)?;
    }
    Some(b)
}

fn newton_root<F>(f: &F, mut x: f64, max_iter: usize) -> Option<f64>
where
    F: Fn(f64) -> Option<f64>,
{
    let h = 1e-6;
    for _ in 0..max_iter {
        let fx = f(x)?;
        if fx.abs() < 1e-10 {
            return Some(x);
        }
        let fp = (f(x + h)? - f(x - h)?) / (2.0 * h);
        if fp.abs() < 1e-12 {
            return None;
        }
        let next = x - fx / fp;
        if (next - x).abs() < 1e-11 {
            return Some(next);
        }
        x = next;
    }
    None
}

/// Adaptive Simpson's quadrature for definite and improper integrals with tolerance 1e-9.
pub fn integrate_numeric_simpson(
    expr: &Expr,
    var: &str,
    a: f64,
    b: f64,
    base_vars: &HashMap<String, f64>,
    angle_mode: AngleMode,
) -> Result<f64, String> {
    if (a.is_infinite() && b.is_infinite() && a == b) || (a.is_finite() && b.is_finite() && (a - b).abs() < 1e-14) {
        return Ok(0.0);
    }

    let eval_at = |x: f64| -> Result<f64, String> {
        let mut vars = base_vars.clone();
        vars.insert(var.to_string(), x);
        let val = eval_expr(expr, &vars, angle_mode)?;
        if val.is_finite() {
            Ok(val)
        } else {
            Err("Valor nao finito no integrando".to_string())
        }
    };

    // Improper integral transformations via change of variables
    if !a.is_finite() || !b.is_finite() {
        let sign = if b < a { -1.0 } else { 1.0 };
        let (lo, hi) = if b < a { (b, a) } else { (a, b) };
        let res = if lo.is_infinite() && hi.is_infinite() {
            // (-inf, +inf): x = tan(t), dx = sec^2(t) dt, t in (-pi/2, pi/2)
            let eps = 1e-6;
            integrate_fn(
                &|t| {
                    let c = t.cos();
                    if c.abs() < 1e-12 {
                        return Ok(0.0);
                    }
                    let y = eval_at(t.tan())?;
                    Ok(y / (c * c))
                },
                -PI * 0.5 + eps,
                PI * 0.5 - eps,
            )?
        } else if hi.is_infinite() {
            // [lo, +inf): x = lo + t/(1-t), dx = 1/(1-t)^2 dt, t in [0, 1)
            integrate_fn(
                &|t| {
                    let denom = 1.0 - t;
                    if denom.abs() < 1e-12 {
                        return Ok(0.0);
                    }
                    let y = eval_at(lo + t / denom)?;
                    Ok(y / (denom * denom))
                },
                0.0,
                1.0 - 1e-6,
            )?
        } else {
            // (-inf, hi]: x = hi - t/(1-t), dx = -1/(1-t)^2 dt
            integrate_fn(
                &|t| {
                    let denom = 1.0 - t;
                    if denom.abs() < 1e-12 {
                        return Ok(0.0);
                    }
                    let y = eval_at(hi - t / denom)?;
                    Ok(y / (denom * denom))
                },
                0.0,
                1.0 - 1e-6,
            )?
        };
        return Ok(sign * res);
    }

    let sign = if b < a { -1.0 } else { 1.0 };
    let (mut lo, mut hi) = if b < a { (b, a) } else { (a, b) };
    // Handle integrable endpoint singularities by slight interior pullback
    if eval_at(lo).is_err() {
        lo += ((hi - lo) * 1e-9).max(1e-10);
    }
    if eval_at(hi).is_err() {
        hi -= ((hi - lo) * 1e-9).max(1e-10);
    }
    if lo >= hi {
        return Err("Intervalo de integracao fora do dominio".to_string());
    }

    let res = integrate_fn(&eval_at, lo, hi)?;
    Ok(sign * res)
}

fn integrate_fn<F>(f: &F, lo: f64, hi: f64) -> Result<f64, String>
where
    F: Fn(f64) -> Result<f64, String>,
{
    let fa = f(lo)?;
    let fb = f(hi)?;
    let mid = 0.5 * (lo + hi);
    let fmid = f(mid)?;
    let whole = (hi - lo) * (fa + 4.0 * fmid + fb) / 6.0;
    adaptive_simpson_rec(f, lo, hi, fa, fb, fmid, whole, 1e-9, 18)
}

fn adaptive_simpson_rec<F>(
    f: &F,
    a: f64,
    b: f64,
    fa: f64,
    fb: f64,
    fmid: f64,
    whole: f64,
    tol: f64,
    depth: u8,
) -> Result<f64, String>
where
    F: Fn(f64) -> Result<f64, String>,
{
    let mid = 0.5 * (a + b);
    let lmid = 0.5 * (a + mid);
    let rmid = 0.5 * (mid + b);
    let fl = f(lmid)?;
    let fr = f(rmid)?;
    let left = (mid - a) * (fa + 4.0 * fl + fmid) / 6.0;
    let right = (b - mid) * (fmid + 4.0 * fr + fb) / 6.0;
    let delta = left + right - whole;
    if depth == 0 || delta.abs() <= 15.0 * tol {
        Ok(left + right + delta / 15.0)
    } else {
        let lval = adaptive_simpson_rec(f, a, mid, fa, fmid, fl, left, 0.5 * tol, depth - 1)?;
        let rval = adaptive_simpson_rec(f, mid, b, fmid, fb, fr, right, 0.5 * tol, depth - 1)?;
        Ok(lval + rval)
    }
}

pub fn format_number(v: f64) -> String {
    format_clean_float(v)
}
