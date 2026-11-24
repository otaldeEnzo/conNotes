use std::collections::HashMap;

use super::algebra::{simplify_quiet, solve_equation, SolveOutcome};
use super::ast::{format_clean_float, AngleMode, Expr, InequalityOp};
use super::numeric::{eval_expr, find_roots_numeric};
use super::steps::StepRecorder;

/// Solves a univariate inequality `lhs <op> rhs` into exact/numeric interval notation.
pub fn solve_inequality(
    lhs: &Expr,
    op: InequalityOp,
    rhs: &Expr,
    var: &str,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<SolveOutcome, String> {
    let diff = simplify_quiet(&Expr::sub(lhs.clone(), rhs.clone()), angle_mode);
    steps.push(
        "Forma normalizada da inequacao",
        format!("{} {} 0", diff.to_latex(), op.latex()),
        "Comparando f(x) = LHS - RHS com zero",
    );

    // Collect roots of f(x) = 0, poles of denominators, and domain boundaries of sqrt/ln/log
    let mut crit: Vec<f64> = Vec::new();
    let mut quiet_steps = StepRecorder::new();
    if let Ok(root_out) = solve_equation(&diff, &Expr::Num(0.0), var, angle_mode, &mut quiet_steps) {
        if let Some(nv) = root_out.numeric_value {
            for part in nv.split(',') {
                if let Ok(v) = part.trim().parse::<f64>() {
                    if v.is_finite() {
                        push_unique_point(&mut crit, v);
                    }
                }
            }
        }
    }
    for r in find_roots_numeric(&diff, var, angle_mode) {
        push_unique_point(&mut crit, r);
    }

    let mut aux_exprs = Vec::new();
    collect_boundary_exprs(&diff, &mut aux_exprs);
    for aux in aux_exprs {
        if aux.contains_var(var) {
            for r in find_roots_numeric(&aux, var, angle_mode) {
                push_unique_point(&mut crit, r);
            }
        }
    }

    crit.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));

    // Build open sample intervals and check sign at midpoint + validity at boundary points
    let mut segments: Vec<(Option<f64>, bool, Option<f64>, bool)> = Vec::new();
    let mut vars = HashMap::new();
    let eval_at = |x: f64| -> Option<f64> {
        let mut v = vars.clone();
        v.insert(var.to_string(), x);
        eval_expr(&diff, &v, angle_mode).ok().filter(|y| y.is_finite())
    };
    let satisfies = |y: f64, exact_zero_ok: bool| -> bool {
        if y.abs() < 1e-5 {
            exact_zero_ok
        } else {
            match op {
                InequalityOp::Lt | InequalityOp::Le => y < 0.0,
                InequalityOp::Gt | InequalityOp::Ge => y > 0.0,
            }
        }
    };

    if crit.is_empty() {
        let probe = eval_at(0.0)
            .or_else(|| eval_at(1.0))
            .or_else(|| eval_at(-1.0));
        if let Some(y) = probe {
            if satisfies(y, op.is_inclusive()) {
                return Ok(SolveOutcome {
                    latex: format!(r"{var} \in \mathbb{{R}}"),
                    plain: format!("{var} in R"),
                    numeric_value: None,
                    used_numeric_fallback: false,
                });
            }
        }
        return Ok(SolveOutcome {
            latex: r"\emptyset".to_string(),
            plain: "Sem solucao".to_string(),
            numeric_value: None,
            used_numeric_fallback: false,
        });
    }

    let k = crit.len();
    for i in 0..=k {
        let left_bound = if i == 0 { None } else { Some(crit[i - 1]) };
        let right_bound = if i == k { None } else { Some(crit[i]) };
        let test_x = match (left_bound, right_bound) {
            (None, Some(r)) => r - 1.0,
            (Some(l), None) => l + 1.0,
            (Some(l), Some(r)) => 0.5 * (l + r),
            (None, None) => 0.0,
        };
        if let Some(y) = eval_at(test_x) {
            if satisfies(y, op.is_inclusive()) {
                let left_inc = left_bound.is_some_and(|c| {
                    eval_at(c).is_some_and(|yc| satisfies(yc, op.is_inclusive()))
                });
                let right_inc = right_bound.is_some_and(|c| {
                    eval_at(c).is_some_and(|yc| satisfies(yc, op.is_inclusive()))
                });
                segments.push((left_bound, left_inc, right_bound, right_inc));
            }
        }
    }

    // Add isolated points where f(c) == 0 for <= / >= if neither adjacent open interval qualified
    if op.is_inclusive() {
        for &c in &crit {
            let covered = segments.iter().any(|&(l, li, r, ri)| {
                (l == Some(c) && li) || (r == Some(c) && ri)
            });
            if !covered && eval_at(c).is_some_and(|yc| yc.abs() < 1e-8) {
                segments.push((Some(c), true, Some(c), true));
            }
        }
    }

    if segments.is_empty() {
        steps.push(
            "Estudo de sinal",
            r"\emptyset".to_string(),
            "Nenhum intervalo satisfaz a desigualdade",
        );
        return Ok(SolveOutcome {
            latex: r"\text{Sem solucao } (\emptyset)".to_string(),
            plain: "Sem solucao".to_string(),
            numeric_value: None,
            used_numeric_fallback: false,
        });
    }

    // Merge adjacent intervals sharing a closed endpoint
    segments.sort_by(|a, b| {
        let la = a.0.unwrap_or(f64::NEG_INFINITY);
        let lb = b.0.unwrap_or(f64::NEG_INFINITY);
        la.partial_cmp(&lb).unwrap_or(std::cmp::Ordering::Equal)
    });
    let mut merged: Vec<(Option<f64>, bool, Option<f64>, bool)> = Vec::new();
    for seg in segments {
        if let Some(prev) = merged.last_mut() {
            if let (Some(pr), Some(cl)) = (prev.2, seg.0) {
                if (pr - cl).abs() < 1e-7 && (prev.3 || seg.1) {
                    prev.2 = seg.2;
                    prev.3 = seg.3;
                    continue;
                }
            }
        }
        merged.push(seg);
    }

    if merged.len() == 1 && merged[0].0.is_none() && merged[0].2.is_none() {
        return Ok(SolveOutcome {
            latex: format!(r"{var} \in \mathbb{{R}}"),
            plain: format!("{var} in R"),
            numeric_value: None,
            used_numeric_fallback: false,
        });
    }

    let formatted: Vec<String> = merged
        .iter()
        .map(|&(l, li, r, ri)| match (l, r) {
            (Some(lv), Some(rv)) if (lv - rv).abs() < 1e-8 => {
                format!(r"\{{{}\}}", format_clean_float(lv))
            }
            _ => {
                let lb = if li { "[" } else { "(" };
                let rb = if ri { "]" } else { ")" };
                let ls = l.map(format_clean_float).unwrap_or_else(|| r"-\infty".to_string());
                let rs = r.map(format_clean_float).unwrap_or_else(|| r"\infty".to_string());
                format!("{lb}{ls}, {rs}{rb}")
            }
        })
        .collect();

    let plain_segs: Vec<String> = merged
        .iter()
        .map(|&(l, li, r, ri)| match (l, r) {
            (Some(lv), Some(rv)) if (lv - rv).abs() < 1e-8 => {
                format!("{{{}}}", format_clean_float(lv))
            }
            _ => {
                let lb = if li { "[" } else { "(" };
                let rb = if ri { "]" } else { ")" };
                let ls = l.map(format_clean_float).unwrap_or_else(|| "-inf".to_string());
                let rs = r.map(format_clean_float).unwrap_or_else(|| "+inf".to_string());
                format!("{lb}{ls}, {rs}{rb}")
            }
        })
        .collect();

    let crit_str = crit
        .iter()
        .map(|&c| format_clean_float(c))
        .collect::<Vec<_>>()
        .join(", ");
    let res_latex = format!(r"{var} \in {}", formatted.join(r" \cup "));
    let res_plain = format!("{var} in {}", plain_segs.join(" U "));
    steps.push(
        "Estudo de sinal e intervalos",
        res_latex.clone(),
        format!("Pontos criticos analisados: {crit_str}"),
    );

    vars.clear();
    Ok(SolveOutcome {
        latex: res_latex,
        plain: res_plain,
        numeric_value: None,
        used_numeric_fallback: false,
    })
}

fn push_unique_point(pts: &mut Vec<f64>, cand: f64) {
    let snapped = if cand.abs() < 1e-10 { 0.0 } else { cand };
    if !pts.iter().any(|&p| (p - snapped).abs() < 1e-6) {
        pts.push(snapped);
    }
}

fn collect_boundary_exprs(expr: &Expr, out: &mut Vec<Expr>) {
    match expr {
        Expr::Div(num, den) => {
            out.push((**den).clone());
            collect_boundary_exprs(num, out);
            collect_boundary_exprs(den, out);
        }
        Expr::Func(name, args) => {
            if matches!(name.as_str(), "sqrt" | "ln" | "log" | "log2") {
                for a in args {
                    out.push(a.clone());
                }
            }
            for a in args {
                collect_boundary_exprs(a, out);
            }
        }
        Expr::Neg(a) | Expr::Deg(a) => collect_boundary_exprs(a, out),
        Expr::Add(a, b) | Expr::Sub(a, b) | Expr::Mul(a, b) | Expr::Pow(a, b) => {
            collect_boundary_exprs(a, out);
            collect_boundary_exprs(b, out);
        }
        _ => {}
    }
}
