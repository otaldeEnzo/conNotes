pub mod algebra;
pub mod ast;
pub mod calculus;
pub mod complex;
pub mod geometry;
pub mod inequality;
pub mod linalg;
pub mod numeric;
pub mod parser;
pub mod plot;
pub mod stats_discrete;
pub mod steps;

use std::collections::HashMap;

use serde::{Deserialize, Serialize};

use algebra::{expand, factor, simplify, solve_equation};
use ast::{AngleMode, CasOperation, Expr, LimitDir};
use calculus::{
    differentiate, evaluate_limit, evaluate_product, evaluate_sum, integrate_definite,
    integrate_indefinite,
};
use complex::{eval_complex, format_complex_string, is_complex_expression};
use geometry::try_evaluate_geometry;
use inequality::solve_inequality;
use linalg::try_evaluate_linalg;
use numeric::{eval_expr, format_number};
use parser::parse_expression;
use stats_discrete::try_evaluate_stats_discrete;
use steps::{CasStep, StepRecorder};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CasRequest {
    pub expression: String,
    #[serde(default)]
    pub operation: CasOperation,
    #[serde(default = "default_var")]
    pub variable: String,
    #[serde(default)]
    pub angle_mode: AngleMode,
}

fn default_var() -> String {
    "x".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CasResponse {
    pub success: bool,
    pub parsed_latex: String,
    pub result_latex: String,
    pub result_plain: String,
    pub numeric_value: Option<String>,
    pub resolved_operation: String,
    pub detected_degrees: bool,
    pub used_numeric_fallback: bool,
    #[serde(default)]
    pub detected_variables: Vec<String>,
    pub steps: Vec<CasStep>,
    pub error: Option<String>,
}

impl CasResponse {
    fn error_response(raw_expr: &str, err: impl Into<String>) -> Self {
        Self {
            success: false,
            parsed_latex: raw_expr.to_string(),
            result_latex: String::new(),
            result_plain: String::new(),
            numeric_value: None,
            resolved_operation: "error".to_string(),
            detected_degrees: raw_expr.contains('°') || raw_expr.contains(r"\circ"),
            used_numeric_fallback: false,
            detected_variables: Vec::new(),
            steps: Vec::new(),
            error: Some(err.into()),
        }
    }
}

/// Evaluates a CAS request (parsing LaTeX or plain math, auto-detecting intent, recording steps).
pub fn solve_cas_request(req: &CasRequest) -> CasResponse {
    let parsed = match parse_expression(&req.expression) {
        Ok(e) => e,
        Err(err) => return CasResponse::error_response(&req.expression, err),
    };

    let detected_degrees = parsed.contains_deg();
    let parsed_latex = parsed.to_latex();
    let detected_variables = parsed.free_vars();
    let mut steps = StepRecorder::new();

    let target_var = resolve_target_var(&parsed, &req.variable);
    let effective_op = resolve_operation(&parsed, req.operation);

    let outcome = match effective_op {
        CasOperation::Differentiate => {
            let (inner, var, order) = match &parsed {
                Expr::Derivative { expr, var, order } => (expr.as_ref(), var.as_str(), *order),
                other => (other, target_var.as_str(), 1),
            };
            match differentiate(inner, var, order, req.angle_mode, &mut steps) {
                Ok(res) => Ok(CasOutcome {
                    result_latex: res.to_latex(),
                    result_plain: res.to_plain(),
                    numeric_value: try_eval_const(&res, req.angle_mode),
                    resolved_operation: "differentiate".to_string(),
                    used_numeric_fallback: false,
                }),
                Err(e) => Err(e),
            }
        }
        CasOperation::Integrate => {
            let (inner, var, lower, upper) = match &parsed {
                Expr::Integral {
                    expr,
                    var,
                    lower,
                    upper,
                } => (expr.as_ref(), var.as_str(), lower.as_deref(), upper.as_deref()),
                other => (other, target_var.as_str(), None, None),
            };
            if let (Some(lo), Some(hi)) = (lower, upper) {
                match integrate_definite(inner, var, lo, hi, req.angle_mode, &mut steps) {
                    Ok((res, used_num)) => Ok(CasOutcome {
                        result_latex: res.to_latex(),
                        result_plain: res.to_plain(),
                        numeric_value: try_eval_const(&res, req.angle_mode),
                        resolved_operation: "integrate".to_string(),
                        used_numeric_fallback: used_num,
                    }),
                    Err(e) => Err(e),
                }
            } else {
                match integrate_indefinite(inner, var, req.angle_mode, &mut steps) {
                    Some(res) => Ok(CasOutcome {
                        result_latex: format!("{} + C", res.to_latex()),
                        result_plain: format!("{} + C", res.to_plain()),
                        numeric_value: None,
                        resolved_operation: "integrate".to_string(),
                        used_numeric_fallback: false,
                    }),
                    None => Err("Nao foi possivel encontrar primitiva elementar fechada; informe limites [a, b] para integracao numerica".to_string()),
                }
            }
        }
        CasOperation::Limit => {
            let (inner, var, target, dir) = match &parsed {
                Expr::Limit { expr, var, target, dir } => {
                    (expr.as_ref(), var.as_str(), target.as_ref(), *dir)
                }
                other => (other, target_var.as_str(), &Expr::Num(0.0), LimitDir::Both),
            };
            match evaluate_limit(inner, var, target, dir, req.angle_mode, &mut steps) {
                Ok((res, used_num)) => Ok(CasOutcome {
                    result_latex: res.to_latex(),
                    result_plain: res.to_plain(),
                    numeric_value: try_eval_const(&res, req.angle_mode),
                    resolved_operation: "limit".to_string(),
                    used_numeric_fallback: used_num,
                }),
                Err(e) => Err(e),
            }
        }
        CasOperation::Solve => match &parsed {
            Expr::System(_) => match try_evaluate_linalg(&parsed, req.angle_mode, &mut steps) {
                Some(Ok(lin)) => Ok(CasOutcome {
                    result_latex: lin.latex,
                    result_plain: lin.plain,
                    numeric_value: lin.numeric_value,
                    resolved_operation: "solve_system".to_string(),
                    used_numeric_fallback: false,
                }),
                Some(Err(e)) => Err(e),
                None => Err("Erro ao resolver sistema".to_string()),
            },
            Expr::Inequality(lhs, op, rhs) => {
                match solve_inequality(lhs, *op, rhs, &target_var, req.angle_mode, &mut steps) {
                    Ok(out) => Ok(CasOutcome {
                        result_latex: out.latex,
                        result_plain: out.plain,
                        numeric_value: out.numeric_value,
                        resolved_operation: "inequality".to_string(),
                        used_numeric_fallback: out.used_numeric_fallback,
                    }),
                    Err(e) => Err(e),
                }
            }
            Expr::Equation(lhs, rhs) => {
                match solve_equation(lhs, rhs, &target_var, req.angle_mode, &mut steps) {
                    Ok(out) => Ok(CasOutcome {
                        result_latex: out.latex,
                        result_plain: out.plain,
                        numeric_value: out.numeric_value,
                        resolved_operation: "solve".to_string(),
                        used_numeric_fallback: out.used_numeric_fallback,
                    }),
                    Err(e) => Err(e),
                }
            }
            other => match solve_equation(other, &Expr::Num(0.0), &target_var, req.angle_mode, &mut steps) {
                Ok(out) => Ok(CasOutcome {
                    result_latex: out.latex,
                    result_plain: out.plain,
                    numeric_value: out.numeric_value,
                    resolved_operation: "solve".to_string(),
                    used_numeric_fallback: out.used_numeric_fallback,
                }),
                Err(e) => Err(e),
            },
        },
        CasOperation::Factor => {
            let res = factor(&parsed, &target_var, req.angle_mode, &mut steps);
            Ok(CasOutcome {
                result_latex: res.to_latex(),
                result_plain: res.to_plain(),
                numeric_value: try_eval_const(&res, req.angle_mode),
                resolved_operation: "factor".to_string(),
                used_numeric_fallback: false,
            })
        }
        CasOperation::Expand => {
            let res = expand(&parsed, req.angle_mode, &mut steps);
            Ok(CasOutcome {
                result_latex: res.to_latex(),
                result_plain: res.to_plain(),
                numeric_value: try_eval_const(&res, req.angle_mode),
                resolved_operation: "expand".to_string(),
                used_numeric_fallback: false,
            })
        }
        CasOperation::Simplify | CasOperation::Evaluate | CasOperation::Auto => {
            evaluate_auto_or_simplify(&parsed, req.angle_mode, &mut steps)
        }
    };

    match outcome {
        Ok(ok) => {
            let final_vars = if ok.resolved_operation == "complex" {
                detected_variables.into_iter().filter(|v| v != "i").collect()
            } else {
                detected_variables
            };
            CasResponse {
                success: true,
                parsed_latex,
                result_latex: ok.result_latex,
                result_plain: ok.result_plain,
                numeric_value: ok.numeric_value,
                resolved_operation: ok.resolved_operation,
                detected_degrees,
                used_numeric_fallback: ok.used_numeric_fallback,
                detected_variables: final_vars,
                steps: steps.into_steps(),
                error: None,
            }
        }
        Err(err) => CasResponse {
            success: false,
            parsed_latex,
            result_latex: String::new(),
            result_plain: String::new(),
            numeric_value: None,
            resolved_operation: "error".to_string(),
            detected_degrees,
            used_numeric_fallback: false,
            detected_variables,
            steps: steps.into_steps(),
            error: Some(err),
        },
    }
}

struct CasOutcome {
    result_latex: String,
    result_plain: String,
    numeric_value: Option<String>,
    resolved_operation: String,
    used_numeric_fallback: bool,
}

fn evaluate_auto_or_simplify(
    parsed: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasOutcome, String> {
    if let Expr::Sum {
        expr,
        var,
        lower,
        upper,
    } = parsed
    {
        let res = evaluate_sum(expr, var, lower, upper, angle_mode, steps)?;
        return Ok(CasOutcome {
            result_latex: res.to_latex(),
            result_plain: res.to_plain(),
            numeric_value: try_eval_const(&res, angle_mode),
            resolved_operation: "sum".to_string(),
            used_numeric_fallback: false,
        });
    }

    if let Expr::Product {
        expr,
        var,
        lower,
        upper,
    } = parsed
    {
        let res = evaluate_product(expr, var, lower, upper, angle_mode, steps)?;
        return Ok(CasOutcome {
            result_latex: res.to_latex(),
            result_plain: res.to_plain(),
            numeric_value: try_eval_const(&res, angle_mode),
            resolved_operation: "product".to_string(),
            used_numeric_fallback: false,
        });
    }

    if let Some(disc_res) = try_evaluate_stats_discrete(parsed, angle_mode, steps) {
        let d = disc_res?;
        return Ok(CasOutcome {
            result_latex: d.latex,
            result_plain: d.plain,
            numeric_value: d.numeric_value,
            resolved_operation: "discrete_stats".to_string(),
            used_numeric_fallback: false,
        });
    }

    if let Some(geo_res) = try_evaluate_geometry(parsed, angle_mode, steps) {
        let g = geo_res?;
        return Ok(CasOutcome {
            result_latex: g.latex,
            result_plain: g.plain,
            numeric_value: g.numeric_value,
            resolved_operation: "geometry".to_string(),
            used_numeric_fallback: false,
        });
    }

    if let Some(lin_res) = try_evaluate_linalg(parsed, angle_mode, steps) {
        let l = lin_res?;
        return Ok(CasOutcome {
            result_latex: l.latex,
            result_plain: l.plain,
            numeric_value: l.numeric_value,
            resolved_operation: "linalg".to_string(),
            used_numeric_fallback: false,
        });
    }

    let free = parsed.free_vars();
    if is_complex_expression(parsed) && free.iter().all(|v| v == "i") {
        if let Ok(cval) = eval_complex(parsed, angle_mode) {
            let s = format_complex_string(cval);
            steps.push(
                "Aritmetica complexa",
                format!("{} = {s}", parsed.to_latex()),
                "Avaliacao no plano complexo C",
            );
            return Ok(CasOutcome {
                result_latex: s.clone(),
                result_plain: s.clone(),
                numeric_value: if cval.im.abs() < 1e-10 { Some(s) } else { None },
                resolved_operation: "complex".to_string(),
                used_numeric_fallback: false,
            });
        }
    }

    let simplified = simplify(parsed, angle_mode, steps);
    let numeric_value = try_eval_const(&simplified, angle_mode);
    if steps.is_empty() {
        if let Some(ref nv) = numeric_value {
            steps.push(
                "Avaliacao direta",
                format!("{} = {nv}", parsed.to_latex()),
                "Calculo numerico exato da expressao",
            );
        } else if simplified != *parsed {
            steps.push(
                "Simplificacao algebrica",
                format!("{} = {}", parsed.to_latex(), simplified.to_latex()),
                "Reducao simbolica da expressao",
            );
        }
    }

    // For constant expressions without variables, prefer clean exact fraction or evaluated value
    let (res_latex, res_plain) = if simplified.free_vars().is_empty() {
        let sim_latex = simplified.to_latex();
        if let Some(ref nv) = numeric_value {
            if matches!(simplified, Expr::Div(_, _) | Expr::Num(_)) {
                (sim_latex, simplified.to_plain())
            } else {
                (nv.clone(), nv.clone())
            }
        } else {
            (sim_latex, simplified.to_plain())
        }
    } else {
        (simplified.to_latex(), simplified.to_plain())
    };

    Ok(CasOutcome {
        result_latex: res_latex,
        result_plain: res_plain,
        numeric_value,
        resolved_operation: "simplify".to_string(),
        used_numeric_fallback: false,
    })
}

fn try_eval_const(expr: &Expr, angle_mode: AngleMode) -> Option<String> {
    if !expr.free_vars().is_empty() {
        return None;
    }
    eval_expr(expr, &HashMap::new(), angle_mode)
        .ok()
        .filter(|v| v.is_finite())
        .map(format_number)
}

fn resolve_target_var(expr: &Expr, requested: &str) -> String {
    let vars = expr.free_vars();
    if vars.iter().any(|v| v == requested) || vars.is_empty() {
        requested.to_string()
    } else {
        vars.into_iter().next().unwrap_or_else(|| requested.to_string())
    }
}

fn resolve_operation(expr: &Expr, requested: CasOperation) -> CasOperation {
    if requested != CasOperation::Auto {
        return requested;
    }
    match expr {
        Expr::Derivative { .. } => CasOperation::Differentiate,
        Expr::Integral { .. } => CasOperation::Integrate,
        Expr::Limit { .. } => CasOperation::Limit,
        Expr::Equation(_, _) | Expr::Inequality(_, _, _) | Expr::System(_) => CasOperation::Solve,
        _ => CasOperation::Auto,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn req(expression: &str) -> CasRequest {
        CasRequest {
            expression: expression.to_string(),
            operation: CasOperation::Auto,
            variable: "x".to_string(),
            angle_mode: AngleMode::Rad,
        }
    }

    #[test]
    fn test_quadratic_real_and_complex_roots() {
        let r1 = solve_cas_request(&req("x^2 - 5x + 6 = 0"));
        assert!(r1.success);
        assert!(r1.result_plain.contains("2") && r1.result_plain.contains("3"));
        assert!(!r1.steps.is_empty());

        let r2 = solve_cas_request(&req("x^2 + 1 = 0"));
        assert!(r2.success);
        assert!(r2.result_latex.contains("i"));
    }

    #[test]
    fn test_angle_mode_rad_deg_and_explicit_degree_symbol() {
        let rad = solve_cas_request(&req(r"\sin(\pi/2)"));
        assert!(rad.success);
        assert_eq!(rad.numeric_value.as_deref(), Some("1"));
        assert!(!rad.detected_degrees);

        let mut deg_req = req(r"\sin(30)");
        deg_req.angle_mode = AngleMode::Deg;
        let deg = solve_cas_request(&deg_req);
        assert!(deg.success);
        assert_eq!(deg.numeric_value.as_deref(), Some("0.5"));

        // Explicit degree marker overrides RAD mode
        let explicit = solve_cas_request(&req(r"\sin(30^\circ)"));
        assert!(explicit.success);
        assert!(explicit.detected_degrees);
        assert_eq!(explicit.numeric_value.as_deref(), Some("0.5"));
    }

    #[test]
    fn test_derivatives_integrals_and_limits() {
        let d = solve_cas_request(&req(r"\frac{d}{dx}(x^3 + \sin(2x))"));
        assert!(d.success);
        assert!(d.result_latex.contains("cos"));

        let i_indef = solve_cas_request(&req(r"\int x^2 \, dx"));
        assert!(i_indef.success);
        assert!(i_indef.result_latex.contains("+ C"));

        // Layer-2 numeric fallback for Gaussian integral e^(-x^2) on [0, 1] (~0.746824)
        let i_def = solve_cas_request(&req(r"\int_0^1 e^{-x^2} \, dx"));
        assert!(i_def.success);
        assert!(i_def.used_numeric_fallback);
        let val: f64 = i_def.numeric_value.unwrap().parse().unwrap();
        assert!((val - 0.746824).abs() < 1e-4);

        let lim = solve_cas_request(&req(r"\lim_{x \to 0} \frac{\sin(x)}{x}"));
        assert!(lim.success);
        assert_eq!(lim.numeric_value.as_deref(), Some("1"));
    }

    #[test]
    fn test_geometry_and_linalg() {
        let tri = solve_cas_request(&req("area_triangle_sides(3, 4, 5)"));
        assert!(tri.success);
        assert_eq!(tri.numeric_value.as_deref(), Some("6"));

        let dist = solve_cas_request(&req("dist(0, 0, 3, 4)"));
        assert!(dist.success);
        assert_eq!(dist.numeric_value.as_deref(), Some("5"));

        let law_c = solve_cas_request(&req("law_cosines(3, 4, 90°)"));
        assert!(law_c.success);
        assert!(law_c.detected_degrees);
        assert_eq!(law_c.numeric_value.as_deref(), Some("5"));

        let det = solve_cas_request(&req("det([[1, 2], [3, 4]])"));
        assert!(det.success);
        assert_eq!(det.numeric_value.as_deref(), Some("-2"));

        let sys = solve_cas_request(&req("2x + y = 5; x - y = 1"));
        assert!(sys.success);
        assert!(sys.result_plain.contains("x = 2") && sys.result_plain.contains("y = 1"));
    }

    #[test]
    fn test_regression_sqrt_equation_infinite_series_and_depth_guard() {
        // User test case 1: (x - 1)^2 - x = \sqrt{x}
        let eq = solve_cas_request(&req(r"(x - 1)^2 - x = \sqrt{x}"));
        assert!(eq.success, "expected solve success: {:?}", eq.error);
        assert!(eq.used_numeric_fallback);
        assert!(eq.result_plain.contains("0.198") && eq.result_plain.contains("3.246"), "got {}", eq.result_plain);

        // User test case 2: (b) \sum_{n=1}^{\infty} \frac{sen^2 n}{2^n}
        let ser = solve_cas_request(&req(r"(b) \sum_{n=1}^{\infty} \frac{sen^2 n}{2^n}"));
        assert!(ser.success, "expected series success: {:?}", ser.error);
        let sval: f64 = ser.numeric_value.unwrap().parse().unwrap();
        assert!((sval - 0.637465).abs() < 1e-3, "got {sval}");

        // Security hardening: deep recursion guard (100 nested parens)
        let nested = format!("{}x{}", "(".repeat(100), ")".repeat(100));
        let dos = solve_cas_request(&req(&nested));
        assert!(!dos.success);
        assert!(dos.error.unwrap_or_default().contains("Profundidade"));
    }

    #[test]
    fn test_poly_deg3_deg4_factor_rational_and_abs() {
        let cub = solve_cas_request(&req("x^3 - 6x^2 + 11x - 6 = 0"));
        assert!(cub.success, "{:?}", cub.error);
        let p = &cub.result_plain;
        assert!(p.contains("1") && p.contains("2") && p.contains("3"), "got {p}");

        let quart = solve_cas_request(&req("x^4 - 1 = 0"));
        assert!(quart.success, "{:?}", quart.error);
        assert!(quart.result_plain.contains("1") && quart.result_plain.contains("-1"));
        assert!(quart.result_plain.contains("i"));

        let mut fac_req = req("x^3 - 1");
        fac_req.operation = CasOperation::Factor;
        let fac_poly = solve_cas_request(&fac_req);
        assert!(fac_poly.success);
        assert!(fac_poly.result_plain.contains("x - 1"));

        let mut fac_int_req = req("360");
        fac_int_req.operation = CasOperation::Factor;
        let fac_int = solve_cas_request(&fac_int_req);
        assert!(fac_int.success);
        assert!(fac_int.result_latex.contains("2^{3}") && fac_int.result_latex.contains("3^{2}"));

        let rat = solve_cas_request(&req(r"\frac{1}{x} + \frac{1}{x+1} = \frac{5}{6}"));
        assert!(rat.success, "{:?}", rat.error);
        assert!(rat.result_plain.contains("2"), "got {}", rat.result_plain);

        let abs_eq = solve_cas_request(&req("|2x - 3| = 7"));
        assert!(abs_eq.success, "{:?}", abs_eq.error);
        assert!(abs_eq.result_plain.contains("5") && abs_eq.result_plain.contains("-2"));
    }

    #[test]
    fn test_multivar_symbolic_inequality_and_complex() {
        let multivar = solve_cas_request(&req("2x + 3y = 6"));
        assert!(multivar.success, "{:?}", multivar.error);
        assert!(multivar.result_plain.contains("y"), "got {}", multivar.result_plain);
        assert!(multivar.detected_variables.contains(&"x".to_string()));
        assert!(multivar.detected_variables.contains(&"y".to_string()));

        let ineq1 = solve_cas_request(&req("x^2 - 5x + 6 > 0"));
        assert!(ineq1.success, "{:?}", ineq1.error);
        assert!(ineq1.result_plain.contains("(-inf, 2)") && ineq1.result_plain.contains("(3, +inf)"), "got {}", ineq1.result_plain);

        let ineq2 = solve_cas_request(&req("2x - 4 <= 6"));
        assert!(ineq2.success, "{:?}", ineq2.error);
        assert!(ineq2.result_plain.contains("(-inf, 5]"), "got {}", ineq2.result_plain);

        let c1 = solve_cas_request(&req("(2 + 3i) * (4 - i)"));
        assert!(c1.success, "{:?}", c1.error);
        assert_eq!(c1.result_plain, "11 + 10i");

        let c2 = solve_cas_request(&req(r"\frac{1+i}{1-i}"));
        assert!(c2.success, "{:?}", c2.error);
        assert_eq!(c2.result_plain, "i");

        let c3 = solve_cas_request(&req(r"e^{i \pi} + 1"));
        assert!(c3.success, "{:?}", c3.error);
        assert_eq!(c3.result_plain, "0");

        let c4 = solve_cas_request(&req(r"\sqrt{-9}"));
        assert!(c4.success, "{:?}", c4.error);
        assert_eq!(c4.result_plain, "3i");
    }

    #[test]
    fn test_advanced_calculus_subscripts_logb_and_ode() {
        let logb = solve_cas_request(&req(r"\log_2(8)"));
        assert!(logb.success, "{:?}", logb.error);
        assert_eq!(logb.numeric_value.as_deref(), Some("3"));

        let dlog = solve_cas_request(&req(r"\frac{d}{dx}(\log_2(x))"));
        assert!(dlog.success, "{:?}", dlog.error);
        assert!(dlog.result_plain.contains("ln(2)"), "got {}", dlog.result_plain);

        let sub = solve_cas_request(&req(r"P_{\mathrm{fd}} + 2 P_{\mathrm{fd}}"));
        assert!(sub.success, "{:?}", sub.error);
        assert!(sub.result_latex.contains("3"), "got {}", sub.result_latex);

        let asin_pow = solve_cas_request(&req(r"\sin^{-1}(0.5)"));
        assert!(asin_pow.success, "{:?}", asin_pow.error);
        let val: f64 = asin_pow.numeric_value.unwrap().parse().unwrap();
        assert!((val - std::f64::consts::FRAC_PI_6).abs() < 1e-4);

        let u_sub = solve_cas_request(&req(r"\int 2x e^{x^2} \, dx"));
        assert!(u_sub.success, "{:?}", u_sub.error);
        assert!(u_sub.result_latex.contains("e^{") && u_sub.result_latex.contains("+ C"));

        let diff_num = solve_cas_request(&req(r"\int \frac{dx}{x}"));
        assert!(diff_num.success, "{:?}", diff_num.error);
        assert!(diff_num.result_plain.contains("ln(abs(x))"));

        let parts2 = solve_cas_request(&req(r"\int x^2 e^x \, dx"));
        assert!(parts2.success, "{:?}", parts2.error);
        assert!(parts2.result_latex.contains("e^{x}"));

        let improper = solve_cas_request(&req(r"\int_0^{\infty} e^{-x} \, dx"));
        assert!(improper.success, "{:?}", improper.error);
        let imp_v: f64 = improper.numeric_value.unwrap().parse().unwrap();
        assert!((imp_v - 1.0).abs() < 1e-4, "got {imp_v}");

        let lim_r = solve_cas_request(&req(r"\lim_{x \to 0^+} \frac{1}{x}"));
        assert!(lim_r.success, "{:?}", lim_r.error);
        assert!(lim_r.result_latex.contains(r"\infty"));

        let basel = solve_cas_request(&req(r"\sum_{n=1}^{\infty} \frac{1}{n^2}"));
        assert!(basel.success, "{:?}", basel.error);
        let bval: f64 = basel.numeric_value.unwrap().parse().unwrap();
        assert!((bval - (std::f64::consts::PI * std::f64::consts::PI / 6.0)).abs() < 1e-3, "got {bval}");

        let prod = solve_cas_request(&req(r"\prod_{k=1}^{5} k"));
        assert!(prod.success, "{:?}", prod.error);
        assert_eq!(prod.numeric_value.as_deref(), Some("120"));

        let ode = solve_cas_request(&req("y' = 2x"));
        assert!(ode.success, "{:?}", ode.error);
        assert!(ode.result_plain.contains("x^2") && ode.result_plain.contains("+ C"));
    }

    #[test]
    fn test_advanced_linalg_taylor_and_stats_discrete() {
        let tay = solve_cas_request(&req("taylor(sin(x), x, 0, 5)"));
        assert!(tay.success, "{:?}", tay.error);
        assert!(tay.result_plain.contains("x") && tay.result_plain.contains("x^3"));

        let rk = solve_cas_request(&req("rank([[1, 2], [2, 4]])"));
        assert!(rk.success, "{:?}", rk.error);
        assert_eq!(rk.numeric_value.as_deref(), Some("1"));

        let rr = solve_cas_request(&req("rref([[1, 2], [3, 4]])"));
        assert!(rr.success, "{:?}", rr.error);
        assert!(rr.result_plain.contains("[1, 0]") && rr.result_plain.contains("[0, 1]"));

        let eig3 = solve_cas_request(&req("eig([[2, 0, 0], [0, 3, 0], [0, 0, 5]])"));
        assert!(eig3.success, "{:?}", eig3.error);
        assert!(
            eig3.result_plain.contains("2")
                && eig3.result_plain.contains("3")
                && eig3.result_plain.contains("5"),
            "got {}",
            eig3.result_plain
        );

        let nlsys = solve_cas_request(&req("x^2 + y^2 = 25; x + y = 7"));
        assert!(nlsys.success, "{:?}", nlsys.error);
        assert!(nlsys.result_plain.contains("3") && nlsys.result_plain.contains("4"));

        let smat = solve_cas_request(&req("2 * [[1, 2], [3, 4]]"));
        assert!(smat.success, "{:?}", smat.error);
        assert!(smat.result_plain.contains("[2, 4]") && smat.result_plain.contains("[6, 8]"));

        let mut ang_req = req("angle([1, 0], [0, 1])");
        ang_req.angle_mode = AngleMode::Deg;
        let ang = solve_cas_request(&ang_req);
        assert!(ang.success, "{:?}", ang.error);
        assert_eq!(ang.numeric_value.as_deref(), Some("90"));

        let bin = solve_cas_request(&req(r"\binom{10}{3}"));
        assert!(bin.success, "{:?}", bin.error);
        assert_eq!(bin.numeric_value.as_deref(), Some("120"));

        let g = solve_cas_request(&req("gcd(48, 18)"));
        assert!(g.success, "{:?}", g.error);
        assert_eq!(g.numeric_value.as_deref(), Some("6"));

        let m = solve_cas_request(&req("mean(2, 4, 6, 8)"));
        assert!(m.success, "{:?}", m.error);
        assert_eq!(m.numeric_value.as_deref(), Some("5"));

        let sd = solve_cas_request(&req("std(2, 4, 4, 4, 5, 5, 7, 9)"));
        assert!(sd.success, "{:?}", sd.error);
        assert_eq!(sd.numeric_value.as_deref(), Some("2"));
    }

    #[test]
    fn test_nested_isolation_extraneous_filter_and_pix2text_latex() {
        let exp_eq = solve_cas_request(&req("2^{x+1} = 16"));
        assert!(exp_eq.success, "{:?}", exp_eq.error);
        assert_eq!(exp_eq.numeric_value.as_deref(), Some("3"));

        let rad_eq = solve_cas_request(&req(r"\sqrt{3x + 1} = 5"));
        assert!(rad_eq.success, "{:?}", rad_eq.error);
        assert_eq!(rad_eq.numeric_value.as_deref(), Some("8"));

        let ln_eq = solve_cas_request(&req(r"3 \ln(2x - 1) + 4 = 10"));
        assert!(ln_eq.success, "{:?}", ln_eq.error);
        let ln_v: f64 = ln_eq.numeric_value.unwrap().parse().unwrap();
        assert!((ln_v - 0.5 * (std::f64::consts::E.powi(2) + 1.0)).abs() < 1e-4);

        let no_sol = solve_cas_request(&req(r"\sqrt{x} = -2"));
        assert!(no_sol.success, "{:?}", no_sol.error);
        assert!(no_sol.result_plain.contains("Sem solucao"));

        // Spaced OCR output emitted by Pix2Text-MFR-1.5
        let spaced_eq = solve_cas_request(&req(r"( x - 1 ) ^ { 2 } - x = \sqrt { x }"));
        assert!(spaced_eq.success, "{:?}", spaced_eq.error);
        assert!(spaced_eq.result_plain.contains("0.198"));

        let spaced_int = solve_cas_request(&req(r"\int x d x"));
        assert!(spaced_int.success, "{:?}", spaced_int.error);
        assert!(spaced_int.result_plain.contains("x^2") && spaced_int.result_plain.contains("+ C"));

        let vert_ineq = solve_cas_request(&req(r"( x - 3 ) - \vert \frac { 1 } { x } \vert > 0"));
        assert!(vert_ineq.success, "{:?}", vert_ineq.error);
        assert!(vert_ineq.result_plain.contains("(3.302"), "got {}", vert_ineq.result_plain);
    }

    #[test]
    fn test_matrix_bars_det_bracket_grouping_and_ocr_cleanup() {
        let det3 = solve_cas_request(&req(
            r"\left|\begin{matrix} 2 & 3 & 4 \\ 5 & 6 & 7 \\ 8 & 9 & 10 \end{matrix}\right|.",
        ));
        assert!(det3.success, "{:?}", det3.error);
        assert_eq!(det3.numeric_value.as_deref(), Some("0"));
        assert!(!det3.steps.is_empty());

        let vmat = solve_cas_request(&req(r"\begin{vmatrix} 1 & 2 \\ 3 & 4 \end{vmatrix}"));
        assert!(vmat.success, "{:?}", vmat.error);
        assert_eq!(vmat.numeric_value.as_deref(), Some("-2"));
        assert!(!vmat.steps.is_empty());

        // Integral with algebraic square-bracket grouping and implicit multiplication:
        // int_{-1}^{1} (t^3 + 1)(6t^2 + 3t^3) dt = 4 + 6/7? Wait: (6t^5 + 3t^6 + 6t^2 + 3t^3)
        // odd terms vanish on [-1, 1], even terms: 2 * (3/7 + 6/3) = 2 * (3/7 + 2) = 34/7 = 4.857142857
        let int_bracket = solve_cas_request(&req(
            r"\int_{-1}^{1} (t^3 + 1)[6t^2 + 3t^3]\,\text{d}t",
        ));
        assert!(int_bracket.success, "{:?}", int_bracket.error);
        let val: f64 = int_bracket
            .numeric_value
            .as_deref()
            .unwrap()
            .parse()
            .unwrap();
        assert!((val - 34.0 / 7.0).abs() < 1e-4, "got {val}");
        assert!(!int_bracket.steps.is_empty());

        let tg_fused = solve_cas_request(&req(r"\frac{x^8 \cos x - x^7 \sin x}{tgx}"));
        assert!(tg_fused.success, "{:?}", tg_fused.error);
        assert!(
            tg_fused.parsed_latex.contains(r"\tan"),
            "expected tan in {}",
            tg_fused.parsed_latex
        );
        assert!(
            !tg_fused.detected_variables.contains(&"t".to_string())
                && !tg_fused.detected_variables.contains(&"g".to_string()),
            "unexpected vars {:?}",
            tg_fused.detected_variables
        );
    }
}
