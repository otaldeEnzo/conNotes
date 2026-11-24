use std::collections::HashMap;

use super::algebra::simplify_quiet;
use super::ast::{format_clean_float, AngleMode, Expr};
use super::calculus::diff_once;
use super::numeric::eval_expr;
use super::steps::StepRecorder;

#[derive(Debug, Clone)]
pub struct CasDiscreteResult {
    pub latex: String,
    pub plain: String,
    pub numeric_value: Option<String>,
}

/// Evaluates combinatorics, number theory, descriptive statistics, and Taylor expansions.
pub fn try_evaluate_stats_discrete(
    expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Option<Result<CasDiscreteResult, String>> {
    let Expr::Func(name, args) = expr else {
        return None;
    };
    match name.as_str() {
        "binom" | "ncr" | "comb" if args.len() == 2 => {
            Some(eval_binom(&args[0], &args[1], angle_mode, steps))
        }
        "perm" | "npr" if args.len() == 2 => {
            Some(eval_perm(&args[0], &args[1], angle_mode, steps))
        }
        "gcd" if !args.is_empty() => Some(eval_gcd_args(args, angle_mode, steps)),
        "lcm" if !args.is_empty() => Some(eval_lcm_args(args, angle_mode, steps)),
        "mod" if args.len() == 2 => Some(eval_mod(&args[0], &args[1], angle_mode, steps)),
        "factor_int" | "prime_factors" if args.len() == 1 => {
            Some(eval_prime_factorization(&args[0], angle_mode, steps))
        }
        "mean" if !args.is_empty() => Some(eval_mean(args, angle_mode, steps)),
        "median" if !args.is_empty() => Some(eval_median(args, angle_mode, steps)),
        "var" | "variance" | "variancia" if !args.is_empty() => {
            Some(eval_variance(args, angle_mode, false, steps))
        }
        "std" | "stdev" | "desvio" if !args.is_empty() => {
            Some(eval_variance(args, angle_mode, true, steps))
        }
        "taylor" if args.len() >= 2 && args.len() <= 4 => {
            Some(eval_taylor(args, angle_mode, steps))
        }
        _ => None,
    }
}

fn eval_binom(
    n_expr: &Expr,
    k_expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let n = eval_expr(n_expr, &HashMap::new(), angle_mode)?;
    let k = eval_expr(k_expr, &HashMap::new(), angle_mode)?;
    if n < 0.0 || k < 0.0 || (n - n.round()).abs() > 1e-9 || (k - k.round()).abs() > 1e-9 {
        return Err("Coeficiente binomial exige inteiros nao negativos".to_string());
    }
    let ni = n.round() as u64;
    let ki = k.round() as u64;
    let val = if ki > ni {
        0.0
    } else {
        let kk = ki.min(ni - ki);
        let mut res = 1.0_f64;
        for i in 1..=kk {
            res = res * ((ni - kk + i) as f64) / (i as f64);
        }
        res.round()
    };
    let s = format_clean_float(val);
    steps.push(
        "Combinacao binomial",
        format!(r"\binom{{{ni}}}{{{ki}}} = {s}"),
        r"Aplicando C(n, k) = \frac{n!}{k!(n-k)!}",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_perm(
    n_expr: &Expr,
    k_expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let n = eval_expr(n_expr, &HashMap::new(), angle_mode)?;
    let k = eval_expr(k_expr, &HashMap::new(), angle_mode)?;
    if n < 0.0 || k < 0.0 || (n - n.round()).abs() > 1e-9 || (k - k.round()).abs() > 1e-9 {
        return Err("Arranjo / permutacao exige inteiros nao negativos".to_string());
    }
    let ni = n.round() as u64;
    let ki = k.round() as u64;
    let val = if ki > ni {
        0.0
    } else {
        let mut res = 1.0_f64;
        for i in 0..ki {
            res *= (ni - i) as f64;
        }
        res
    };
    let s = format_clean_float(val);
    steps.push(
        "Arranjo simples",
        format!(r"A_{{{ni},{ki}}} = {s}"),
        r"Aplicando P(n, k) = \frac{n!}{(n-k)!}",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

pub fn gcd_u64(mut a: u64, mut b: u64) -> u64 {
    while b != 0 {
        let t = a % b;
        a = b;
        b = t;
    }
    a
}

fn eval_int_list(args: &[Expr], angle_mode: AngleMode) -> Result<Vec<u64>, String> {
    let mut out = Vec::new();
    for arg in args {
        match arg {
            Expr::Vector(items) => {
                for it in items {
                    let v = eval_expr(it, &HashMap::new(), angle_mode)?;
                    if (v - v.round()).abs() > 1e-9 {
                        return Err("Operacao exige numeros inteiros".to_string());
                    }
                    out.push(v.round().abs() as u64);
                }
            }
            other => {
                let v = eval_expr(other, &HashMap::new(), angle_mode)?;
                if (v - v.round()).abs() > 1e-9 {
                    return Err("Operacao exige numeros inteiros".to_string());
                }
                out.push(v.round().abs() as u64);
            }
        }
    }
    if out.is_empty() {
        return Err("Lista vazia de inteiros".to_string());
    }
    Ok(out)
}

fn eval_gcd_args(
    args: &[Expr],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let nums = eval_int_list(args, angle_mode)?;
    let g = nums.iter().copied().fold(0u64, gcd_u64);
    let s = g.to_string();
    steps.push(
        "Maximo Divisor Comum (MDC)",
        format!(r"\operatorname{{MDC}} = {s}"),
        "Algoritmo de Euclides",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_lcm_args(
    args: &[Expr],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let nums = eval_int_list(args, angle_mode)?;
    let mut lcm = nums[0];
    for &n in &nums[1..] {
        if lcm == 0 || n == 0 {
            lcm = 0;
        } else {
            lcm = (lcm / gcd_u64(lcm, n)).saturating_mul(n);
        }
    }
    let s = lcm.to_string();
    steps.push(
        "Minimo Multiplo Comum (MMC)",
        format!(r"\operatorname{{MMC}} = {s}"),
        r"Aplicando \operatorname{MMC}(a,b) = |ab| / \operatorname{MDC}(a,b)",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_mod(
    a_expr: &Expr,
    b_expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let a = eval_expr(a_expr, &HashMap::new(), angle_mode)?;
    let b = eval_expr(b_expr, &HashMap::new(), angle_mode)?;
    if b.abs() < 1e-12 {
        return Err("Modulo por zero indefinido".to_string());
    }
    let rem = ((a % b) + b.abs()) % b.abs();
    let s = format_clean_float(rem);
    steps.push(
        "Resto da divisao (Modulo)",
        format!(
            r"{} \bmod {} = {s}",
            format_clean_float(a),
            format_clean_float(b)
        ),
        "Aritmetica modular euclidiana",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

/// Factors an integer `>= 2` into `(prime, exponent)` pairs.
pub fn prime_factorization(mut n: u64) -> Vec<(u64, u32)> {
    let mut factors = Vec::new();
    let mut d = 2u64;
    while d * d <= n {
        if n % d == 0 {
            let mut cnt = 0u32;
            while n % d == 0 {
                n /= d;
                cnt += 1;
            }
            factors.push((d, cnt));
        }
        d += if d == 2 { 1 } else { 2 };
    }
    if n > 1 {
        factors.push((n, 1));
    }
    factors
}

pub fn format_prime_factors_expr(n: i64) -> Expr {
    if n.abs() < 2 {
        return Expr::Num(n as f64);
    }
    let sign = if n < 0 { -1.0 } else { 1.0 };
    let factors = prime_factorization(n.unsigned_abs());
    let mut iter = factors.into_iter().map(|(p, exp)| {
        if exp == 1 {
            Expr::Num(p as f64)
        } else {
            Expr::pow(Expr::Num(p as f64), Expr::Num(exp as f64))
        }
    });
    let first = iter.next().unwrap_or(Expr::Num(1.0));
    let prod = iter.fold(first, Expr::mul);
    if sign < 0.0 {
        Expr::neg(prod)
    } else {
        prod
    }
}

fn eval_prime_factorization(
    arg: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let val = eval_expr(arg, &HashMap::new(), angle_mode)?;
    if (val - val.round()).abs() > 1e-9 || val.abs() > 1e12 {
        return Err("Fatoracao inteira suporta inteiros ate 10^12".to_string());
    }
    let n = val.round() as i64;
    let expr = format_prime_factors_expr(n);
    let latex = expr.to_latex();
    let plain = expr.to_plain();
    steps.push(
        "Fatoracao em primos",
        format!("{n} = {latex}"),
        "Decomposicao em fatores primos pelo Teorema Fundamental da Aritmetica",
    );
    Ok(CasDiscreteResult {
        latex,
        plain,
        numeric_value: None,
    })
}

fn extract_number_list(args: &[Expr], angle_mode: AngleMode) -> Result<Vec<f64>, String> {
    let mut nums = Vec::new();
    for arg in args {
        match arg {
            Expr::Vector(items) => {
                for it in items {
                    nums.push(eval_expr(it, &HashMap::new(), angle_mode)?);
                }
            }
            other => nums.push(eval_expr(other, &HashMap::new(), angle_mode)?),
        }
    }
    if nums.is_empty() {
        return Err("Conjunto de dados vazio".to_string());
    }
    Ok(nums)
}

fn eval_mean(
    args: &[Expr],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let nums = extract_number_list(args, angle_mode)?;
    let sum: f64 = nums.iter().sum();
    let avg = sum / nums.len() as f64;
    let s = format_clean_float(avg);
    steps.push(
        "Media aritmetica",
        format!(r"\bar{{x}} = \frac{{{}}}{{{}}} = {s}", format_clean_float(sum), nums.len()),
        "Soma dos valores dividida pela quantidade de elementos",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_median(
    args: &[Expr],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let mut nums = extract_number_list(args, angle_mode)?;
    nums.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    let n = nums.len();
    let med = if n % 2 == 1 {
        nums[n / 2]
    } else {
        0.5 * (nums[n / 2 - 1] + nums[n / 2])
    };
    let s = format_clean_float(med);
    steps.push(
        "Mediana",
        format!(r"\operatorname{{Med}} = {s}"),
        "Valor central apos ordenacao dos dados",
    );
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_variance(
    args: &[Expr],
    angle_mode: AngleMode,
    as_std: bool,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let nums = extract_number_list(args, angle_mode)?;
    let n = nums.len() as f64;
    let mean = nums.iter().sum::<f64>() / n;
    let var = nums.iter().map(|&x| (x - mean).powi(2)).sum::<f64>() / n;
    let val = if as_std { var.sqrt() } else { var };
    let s = format_clean_float(val);
    let (title, latex_sym, desc) = if as_std {
        ("Desvio padrao populacional", format!(r"\sigma = {s}"), "Raiz quadrada da variancia populacional")
    } else {
        ("Variancia populacional", format!(r"\sigma^2 = {s}"), "Media dos desvios quadraticos")
    };
    steps.push(title, latex_sym, desc);
    Ok(CasDiscreteResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_taylor(
    args: &[Expr],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasDiscreteResult, String> {
    let f_expr = &args[0];
    let var = match &args[1] {
        Expr::Var(v) => v.as_str(),
        _ => return Err("Segundo argumento de taylor(...) deve ser a variavel".to_string()),
    };
    let a_expr = args.get(2).cloned().unwrap_or(Expr::Num(0.0));
    let order_raw = match args.get(3) {
        Some(o) => eval_expr(o, &HashMap::new(), angle_mode)?.round() as usize,
        None => 4,
    };
    let order = order_raw.clamp(1, 10);
    let a_val = eval_expr(&a_expr, &HashMap::new(), angle_mode)?;

    let mut vars = HashMap::new();
    vars.insert(var.to_string(), a_val);

    let mut current_deriv = f_expr.clone();
    let mut fact = 1.0_f64;
    let mut poly: Option<Expr> = None;

    for k in 0..=order {
        if k > 0 {
            fact *= k as f64;
            current_deriv = simplify_quiet(&diff_once(&current_deriv, var)?, angle_mode);
        }
        let deriv_at_a = eval_expr(&current_deriv, &vars, angle_mode)?;
        if !deriv_at_a.is_finite() {
            return Err(format!("Derivada de ordem {k} indefinida no ponto de expansao"));
        }
        let coeff = deriv_at_a / fact;
        if coeff.abs() < 1e-11 {
            continue;
        }
        let shifted = if a_val.abs() < 1e-12 {
            Expr::Var(var.to_string())
        } else if a_val > 0.0 {
            Expr::sub(Expr::Var(var.to_string()), Expr::num(a_val))
        } else {
            Expr::add(Expr::Var(var.to_string()), Expr::num(-a_val))
        };
        let term = if k == 0 {
            Expr::num(coeff)
        } else {
            let pow = if k == 1 {
                shifted
            } else {
                Expr::pow(shifted, Expr::Num(k as f64))
            };
            Expr::mul(Expr::num(coeff), pow)
        };
        poly = Some(match poly {
            None => term,
            Some(acc) => Expr::add(acc, term),
        });
    }

    let poly_expr = simplify_quiet(&poly.unwrap_or(Expr::Num(0.0)), angle_mode);
    let latex = poly_expr.to_latex();
    let plain = poly_expr.to_plain();
    steps.push(
        format!("Polinomio de Taylor (ordem {order})"),
        latex.clone(),
        format!(
            "Expansao em torno de {var} = {}",
            format_clean_float(a_val)
        ),
    );
    Ok(CasDiscreteResult {
        latex,
        plain,
        numeric_value: None,
    })
}
