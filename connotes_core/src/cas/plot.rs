use std::collections::HashMap;

use serde::{Deserialize, Serialize};
use serde_json::{json, Value};

use super::ast::{AngleMode, Expr};
use super::numeric::eval_expr;
use super::parser::parse_expression;

const MAX_EXPLICIT_STEPS: usize = 10_000;
const MAX_IMPLICIT_GRID: usize = 256;
const MAX_SURFACE_GRID: usize = 160;
const MAX_VFIELD_2D_GRID: usize = 64;
const MAX_VFIELD_3D_GRID: usize = 24;
const MAX_ABS_VALUE: f64 = 1e12;

// ---------------------------------------------------------------------------
// Piecewise & Plottable Expression Engine
// ---------------------------------------------------------------------------

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum CmpOp {
    Lt,
    Le,
    Gt,
    Ge,
    Eq,
    Ne,
}

#[derive(Debug, Clone)]
enum CondNode {
    Always,
    Or(Vec<CondNode>),
    And(Vec<CondNode>),
    Chain {
        operands: Vec<Expr>,
        ops: Vec<CmpOp>,
    },
}

#[derive(Debug, Clone)]
struct PiecewiseBranch {
    cond: CondNode,
    expr: Expr,
}

#[derive(Debug, Clone)]
enum PlotExpr {
    Single(Expr),
    Piecewise(Vec<PiecewiseBranch>),
}

impl PlotExpr {
    fn parse(raw: &str) -> Result<Self, String> {
        let trimmed = raw.trim();
        if trimmed.is_empty() {
            return Err("Expressao vazia".to_string());
        }

        if let Some(branches) = try_parse_piecewise(trimmed)? {
            return Ok(Self::Piecewise(branches));
        }

        let expr = parse_expression(trimmed)?;
        Ok(Self::Single(expr))
    }

    fn eval(&self, vars: &HashMap<String, f64>, angle_mode: AngleMode) -> Option<f64> {
        let val = match self {
            Self::Single(expr) => eval_expr(expr, vars, angle_mode).ok()?,
            Self::Piecewise(branches) => {
                let mut matched = None;
                for branch in branches {
                    if eval_cond(&branch.cond, vars, angle_mode) {
                        matched = Some(eval_expr(&branch.expr, vars, angle_mode).ok()?);
                        break;
                    }
                }
                matched?
            }
        };
        if val.is_finite() && val.abs() <= MAX_ABS_VALUE {
            Some(val)
        } else {
            None
        }
    }
}

/// Strips common LHS assignments such as `y = ...`, `f(x) = ...`, `z = ...`, `r = ...`
/// while preserving piecewise `{...}` and implicit equations when not stripped.
fn strip_explicit_lhs<'a>(raw: &'a str, prefixes: &[&str]) -> &'a str {
    let trimmed = raw.trim();
    if trimmed.starts_with('{') && trimmed.ends_with('}') {
        return trimmed;
    }
    if let Some(eq_idx) = trimmed.find('=') {
        // Ignore `<=`, `>=`, `==`, `!=`
        let bytes = trimmed.as_bytes();
        let prev = if eq_idx > 0 { bytes[eq_idx - 1] } else { b' ' };
        let next = if eq_idx + 1 < bytes.len() {
            bytes[eq_idx + 1]
        } else {
            b' '
        };
        if prev != b'<' && prev != b'>' && prev != b'!' && prev != b'=' && next != b'=' {
            let lhs: String = trimmed[..eq_idx]
                .chars()
                .filter(|c| !c.is_whitespace())
                .collect::<String>()
                .to_lowercase();
            if prefixes.iter().any(|p| lhs == *p) {
                return trimmed[eq_idx + 1..].trim();
            }
        }
    }
    trimmed
}

fn try_parse_piecewise(trimmed: &str) -> Result<Option<Vec<PiecewiseBranch>>, String> {
    if !(trimmed.starts_with('{') && trimmed.ends_with('}')) {
        return Ok(None);
    }
    let inner = &trimmed[1..trimmed.len() - 1];
    // Verify the opening `{` matches the closing `}` (not `{a}{b}`).
    let mut depth = 0i32;
    for (idx, ch) in trimmed.char_indices() {
        match ch {
            '{' => depth += 1,
            '}' => {
                depth -= 1;
                if depth == 0 && idx + ch.len_utf8() < trimmed.len() {
                    return Ok(None);
                }
            }
            _ => {}
        }
    }

    let parts = split_top_level(inner, &[',', ';']);
    let has_colon = parts.iter().any(|p| find_top_level_colon(p).is_some());
    if !has_colon {
        return Ok(None);
    }

    let mut branches = Vec::with_capacity(parts.len());
    for part in parts {
        let p = part.trim();
        if p.is_empty() {
            continue;
        }
        if let Some(colon_idx) = find_top_level_colon(p) {
            let cond_str = p[..colon_idx].trim();
            let expr_str = p[colon_idx + 1..].trim();
            let cond = parse_condition(cond_str)?;
            let expr = parse_expression(expr_str)?;
            branches.push(PiecewiseBranch { cond, expr });
        } else {
            let expr = parse_expression(p)?;
            branches.push(PiecewiseBranch {
                cond: CondNode::Always,
                expr,
            });
        }
    }

    if branches.is_empty() {
        return Err("Expressao por partes vazia".to_string());
    }
    Ok(Some(branches))
}

fn split_top_level<'a>(s: &'a str, seps: &[char]) -> Vec<&'a str> {
    let mut res = Vec::new();
    let mut depth_paren = 0i32;
    let mut depth_brace = 0i32;
    let mut depth_bracket = 0i32;
    let mut start = 0usize;

    for (idx, ch) in s.char_indices() {
        match ch {
            '(' => depth_paren += 1,
            ')' => depth_paren -= 1,
            '{' => depth_brace += 1,
            '}' => depth_brace -= 1,
            '[' => depth_bracket += 1,
            ']' => depth_bracket -= 1,
            c if depth_paren == 0 && depth_brace == 0 && depth_bracket == 0 && seps.contains(&c) => {
                res.push(&s[start..idx]);
                start = idx + c.len_utf8();
            }
            _ => {}
        }
    }
    res.push(&s[start..]);
    res
}

fn find_top_level_colon(s: &str) -> Option<usize> {
    let mut depth_paren = 0i32;
    let mut depth_brace = 0i32;
    let mut depth_bracket = 0i32;
    for (idx, ch) in s.char_indices() {
        match ch {
            '(' => depth_paren += 1,
            ')' => depth_paren -= 1,
            '{' => depth_brace += 1,
            '}' => depth_brace -= 1,
            '[' => depth_bracket += 1,
            ']' => depth_bracket -= 1,
            ':' if depth_paren == 0 && depth_brace == 0 && depth_bracket == 0 => return Some(idx),
            _ => {}
        }
    }
    None
}

fn parse_condition(raw: &str) -> Result<CondNode, String> {
    let trimmed = raw.trim();
    let lower = trimmed.to_lowercase();
    if trimmed.is_empty()
        || lower == "else"
        || lower == "otherwise"
        || lower == "default"
        || lower == "true"
    {
        return Ok(CondNode::Always);
    }

    // Normalize LaTeX inequalities & logical connectors.
    let normalized = trimmed
        .replace(r"\leq", "<=")
        .replace(r"\le", "<=")
        .replace(r"\geq", ">=")
        .replace(r"\ge", ">=")
        .replace(r"\neq", "!=")
        .replace(r"\ne", "!=")
        .replace('≤', "<=")
        .replace('≥', ">=")
        .replace('≠', "!=");

    let or_parts = split_keyword_top_level(&normalized, &["||", " or "]);
    if or_parts.len() > 1 {
        let mut nodes = Vec::with_capacity(or_parts.len());
        for part in or_parts {
            nodes.push(parse_condition(part)?);
        }
        return Ok(CondNode::Or(nodes));
    }

    let and_parts = split_keyword_top_level(&normalized, &["&&", " and "]);
    if and_parts.len() > 1 {
        let mut nodes = Vec::with_capacity(and_parts.len());
        for part in and_parts {
            nodes.push(parse_condition(part)?);
        }
        return Ok(CondNode::And(nodes));
    }

    parse_comparison_chain(&normalized)
}

fn split_keyword_top_level<'a>(s: &'a str, keywords: &[&str]) -> Vec<&'a str> {
    let mut parts = Vec::new();
    let bytes = s.as_bytes();
    let mut depth = 0i32;
    let mut start = 0usize;
    let mut i = 0usize;

    while i < bytes.len() {
        let b = bytes[i];
        match b {
            b'(' | b'{' | b'[' => {
                depth += 1;
                i += 1;
            }
            b')' | b'}' | b']' => {
                depth -= 1;
                i += 1;
            }
            _ if depth == 0 => {
                let rest = &s[i..];
                let rest_lower = rest.to_ascii_lowercase();
                let mut matched_len = None;
                for kw in keywords {
                    if rest_lower.starts_with(kw) {
                        matched_len = Some(kw.len());
                        break;
                    }
                }
                if let Some(len) = matched_len {
                    parts.push(&s[start..i]);
                    i += len;
                    start = i;
                } else {
                    i += rest.chars().next().map_or(1, |c| c.len_utf8());
                }
            }
            _ => {
                i += s[i..].chars().next().map_or(1, |c| c.len_utf8());
            }
        }
    }
    parts.push(&s[start..]);
    parts
}

fn parse_comparison_chain(s: &str) -> Result<CondNode, String> {
    let mut operands = Vec::new();
    let mut ops = Vec::new();
    let mut depth = 0i32;
    let mut start = 0usize;
    let bytes = s.as_bytes();
    let mut i = 0usize;

    while i < bytes.len() {
        match bytes[i] {
            b'(' | b'{' | b'[' => {
                depth += 1;
                i += 1;
            }
            b')' | b'}' | b']' => {
                depth -= 1;
                i += 1;
            }
            _ if depth == 0 => {
                let rest = &s[i..];
                let op_match = if rest.starts_with("<=") {
                    Some((CmpOp::Le, 2))
                } else if rest.starts_with(">=") {
                    Some((CmpOp::Ge, 2))
                } else if rest.starts_with("==") {
                    Some((CmpOp::Eq, 2))
                } else if rest.starts_with("!=") {
                    Some((CmpOp::Ne, 2))
                } else if rest.starts_with('<') {
                    Some((CmpOp::Lt, 1))
                } else if rest.starts_with('>') {
                    Some((CmpOp::Gt, 1))
                } else if rest.starts_with('=') {
                    Some((CmpOp::Eq, 1))
                } else {
                    None
                };

                if let Some((op, len)) = op_match {
                    let lhs_str = s[start..i].trim();
                    if lhs_str.is_empty() {
                        return Err(format!("Condicao invalida: {s}"));
                    }
                    operands.push(parse_expression(lhs_str)?);
                    ops.push(op);
                    i += len;
                    start = i;
                } else {
                    i += rest.chars().next().map_or(1, |c| c.len_utf8());
                }
            }
            _ => {
                i += s[i..].chars().next().map_or(1, |c| c.len_utf8());
            }
        }
    }

    let tail = s[start..].trim();
    if ops.is_empty() || tail.is_empty() {
        return Err(format!("Condicao invalida: {s}"));
    }
    operands.push(parse_expression(tail)?);
    Ok(CondNode::Chain { operands, ops })
}

fn eval_cond(cond: &CondNode, vars: &HashMap<String, f64>, angle_mode: AngleMode) -> bool {
    match cond {
        CondNode::Always => true,
        CondNode::Or(nodes) => nodes.iter().any(|n| eval_cond(n, vars, angle_mode)),
        CondNode::And(nodes) => nodes.iter().all(|n| eval_cond(n, vars, angle_mode)),
        CondNode::Chain { operands, ops } => {
            let mut vals = Vec::with_capacity(operands.len());
            for expr in operands {
                match eval_expr(expr, vars, angle_mode) {
                    Ok(v) if v.is_finite() => vals.push(v),
                    _ => return false,
                }
            }
            const EPS: f64 = 1e-12;
            for (idx, op) in ops.iter().enumerate() {
                let a = vals[idx];
                let b = vals[idx + 1];
                let ok = match op {
                    CmpOp::Lt => a < b,
                    CmpOp::Le => a <= b + EPS,
                    CmpOp::Gt => a > b,
                    CmpOp::Ge => a + EPS >= b,
                    CmpOp::Eq => (a - b).abs() <= EPS,
                    CmpOp::Ne => (a - b).abs() > EPS,
                };
                if !ok {
                    return false;
                }
            }
            true
        }
    }
}

// ---------------------------------------------------------------------------
// Public Entrypoint: plot_json
// ---------------------------------------------------------------------------

pub fn plot_json(req_json: &str) -> String {
    let val: Value = match serde_json::from_str(req_json) {
        Ok(v) => v,
        Err(e) => {
            return json!({
                "ok": false,
                "error": format!("JSON invalido para plotador: {e}"),
            })
            .to_string();
        }
    };

    let op = match val.get("op").and_then(|v| v.as_str()) {
        Some(s) => s.to_owned(),
        None => {
            return json!({
                "ok": false,
                "error": "Campo obrigatorio 'op' ausente.",
            })
            .to_string();
        }
    };

    let result = match op.as_str() {
        "explicit_2d" => handle_explicit_2d(val),
        "parametric_2d" => handle_parametric_2d(val),
        "polar_2d" => handle_polar_2d(val),
        "implicit_2d" => handle_implicit_2d(val),
        "vector_field_2d" => handle_vector_field_2d(val),
        "surface_3d" => handle_surface_3d(val),
        "parametric_3d" => handle_parametric_3d(val),
        "vector_field_3d" => handle_vector_field_3d(val),
        "regression" => handle_regression(val),
        other => Err(format!("Operacao de plotagem desconhecida: '{other}'")),
    };

    match result {
        Ok(v) => v.to_string(),
        Err(err) => json!({
            "ok": false,
            "op": op,
            "error": err,
        })
        .to_string(),
    }
}

// ---------------------------------------------------------------------------
// 1. explicit_2d
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct Explicit2dReq {
    expr: String,
    #[serde(default = "default_x_var")]
    var: String,
    x_min: f64,
    x_max: f64,
    #[serde(default = "default_400")]
    steps: usize,
    y_min: Option<f64>,
    y_max: Option<f64>,
    inspect_x: Option<f64>,
    int_a: Option<f64>,
    int_b: Option<f64>,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

#[derive(Debug, Serialize)]
struct ExtremumPoint {
    x: f64,
    y: f64,
    kind: &'static str,
}

fn handle_explicit_2d(val: Value) -> Result<Value, String> {
    let req: Explicit2dReq =
        serde_json::from_value(val).map_err(|e| format!("Parametros explicit_2d invalidos: {e}"))?;
    validate_range(req.x_min, req.x_max, "x")?;

    let cleaned = strip_explicit_lhs(&req.expr, &["y", "f(x)", "g(x)", "h(x)"]);
    let plot_expr = PlotExpr::parse(cleaned)?;
    let steps = req.steps.clamp(2, MAX_EXPLICIT_STEPS);
    let dx = (req.x_max - req.x_min) / (steps - 1) as f64;

    let mut vars = req.params.clone();
    let mut raw_samples: Vec<(f64, Option<f64>)> = Vec::with_capacity(steps);
    let mut finite_ys: Vec<f64> = Vec::with_capacity(steps);

    for i in 0..steps {
        let x = req.x_min + dx * i as f64;
        vars.insert(req.var.clone(), x);
        let y = plot_expr.eval(&vars, req.angle_mode);
        if let Some(yv) = y {
            finite_ys.push(yv);
        }
        raw_samples.push((x, y));
    }

    // Estimate vertical scale for discontinuity / asymptote break detection.
    let y_span = match (req.y_min, req.y_max) {
        (Some(lo), Some(hi)) if hi > lo => (hi - lo).max(1e-6),
        _ => estimate_robust_span(&mut finite_ys),
    };
    let jump_threshold = (y_span * 4.0).max(10.0);

    let mut points: Vec<Option<f64>> = Vec::with_capacity(steps * 2 + 16);
    let mut breaks: Vec<bool> = vec![false; steps];

    for i in 0..steps {
        let (x, y) = raw_samples[i];
        if i > 0 {
            if let (Some(prev_y), Some(curr_y)) = (raw_samples[i - 1].1, y) {
                let prev_x = raw_samples[i - 1].0;
                let dy = (curr_y - prev_y).abs();
                let mut is_discont = dy > jump_threshold;
                if !is_discont && prev_y * curr_y < 0.0 && dy > y_span * 1.5 {
                    let mid_x = 0.5 * (prev_x + x);
                    vars.insert(req.var.clone(), mid_x);
                    match plot_expr.eval(&vars, req.angle_mode) {
                        None => is_discont = true,
                        Some(mid_y) => {
                            let max_end = prev_y.abs().max(curr_y.abs());
                            if mid_y.abs() > max_end * 1.5 {
                                is_discont = true;
                            }
                        }
                    }
                }
                if is_discont {
                    breaks[i] = true;
                    points.push(Some(0.5 * (prev_x + x)));
                    points.push(None);
                }
            } else {
                breaks[i] = true;
            }
        }
        points.push(Some(x));
        points.push(y);
    }

    // Approximate roots via sign-change + bisection.
    let mut roots: Vec<f64> = Vec::new();
    let root_dedup_tol = 1e-4 * (req.x_max - req.x_min).max(1.0);
    for i in 0..steps {
        let (x, y_opt) = raw_samples[i];
        if let Some(y) = y_opt {
            if y.abs() < 1e-10 {
                push_unique_root(&mut roots, x, root_dedup_tol);
            }
        }
        if i > 0 && !breaks[i] {
            if let (Some(y0), Some(y1)) = (raw_samples[i - 1].1, y_opt) {
                if y0 * y1 < 0.0 {
                    let x0 = raw_samples[i - 1].0;
                    if let Some(r) = refine_root_bisection(
                        &plot_expr,
                        &req.var,
                        &mut vars,
                        req.angle_mode,
                        x0,
                        x,
                        y0,
                        y1,
                    ) {
                        push_unique_root(&mut roots, r, root_dedup_tol);
                    }
                }
            }
        }
    }

    // Approximate local extrema via discrete sign change of slope + golden-section refinement.
    let mut extrema: Vec<ExtremumPoint> = Vec::new();
    for i in 1..steps.saturating_sub(1) {
        if breaks[i] || breaks[i + 1] {
            continue;
        }
        if let (Some(y0), Some(y1), Some(y2)) =
            (raw_samples[i - 1].1, raw_samples[i].1, raw_samples[i + 1].1)
        {
            let x0 = raw_samples[i - 1].0;
            let x2 = raw_samples[i + 1].0;
            if y1 > y0 && y1 > y2 {
                let (ex, ey) = golden_section_extremum(
                    &plot_expr,
                    &req.var,
                    &mut vars,
                    req.angle_mode,
                    x0,
                    x2,
                    true,
                )
                .unwrap_or((raw_samples[i].0, y1));
                extrema.push(ExtremumPoint {
                    x: ex,
                    y: ey,
                    kind: "max",
                });
            } else if y1 < y0 && y1 < y2 {
                let (ex, ey) = golden_section_extremum(
                    &plot_expr,
                    &req.var,
                    &mut vars,
                    req.angle_mode,
                    x0,
                    x2,
                    false,
                )
                .unwrap_or((raw_samples[i].0, y1));
                extrema.push(ExtremumPoint {
                    x: ex,
                    y: ey,
                    kind: "min",
                });
            }
        }
    }

    // Optional inspect_x (y, f'(x), f''(x)).
    let inspect = req.inspect_x.map(|ix| {
        vars.insert(req.var.clone(), ix);
        let y = plot_expr.eval(&vars, req.angle_mode);
        let h1 = 1e-5 * ix.abs().max(1.0);
        vars.insert(req.var.clone(), ix + h1);
        let yp = plot_expr.eval(&vars, req.angle_mode);
        vars.insert(req.var.clone(), ix - h1);
        let ym = plot_expr.eval(&vars, req.angle_mode);
        let dy = match (yp, ym) {
            (Some(a), Some(b)) => {
                let d = (a - b) / (2.0 * h1);
                if d.is_finite() { Some(d) } else { None }
            }
            _ => None,
        };

        let h2 = 1e-4 * ix.abs().max(1.0);
        vars.insert(req.var.clone(), ix + h2);
        let yp2 = plot_expr.eval(&vars, req.angle_mode);
        vars.insert(req.var.clone(), ix - h2);
        let ym2 = plot_expr.eval(&vars, req.angle_mode);
        let d2y = match (yp2, y, ym2) {
            (Some(a), Some(c), Some(b)) => {
                let d2 = (a - 2.0 * c + b) / (h2 * h2);
                if d2.is_finite() { Some(d2) } else { None }
            }
            _ => None,
        };

        json!({
            "x": ix,
            "y": y,
            "dy": dy,
            "d2y": d2y,
        })
    });

    // Optional definite integral via composite Simpson's rule.
    let integral = match (req.int_a, req.int_b) {
        (Some(a), Some(b)) if a.is_finite() && b.is_finite() => {
            let val = simpson_integral(&plot_expr, &req.var, &mut vars, req.angle_mode, a, b, 200);
            Some(json!({
                "a": a,
                "b": b,
                "value": val,
            }))
        }
        _ => None,
    };

    Ok(json!({
        "ok": true,
        "op": "explicit_2d",
        "points": points,
        "roots": roots,
        "extrema": extrema,
        "inspect": inspect,
        "integral": integral,
    }))
}

fn estimate_robust_span(vals: &mut [f64]) -> f64 {
    if vals.len() < 4 {
        return 10.0;
    }
    vals.sort_by(|a, b| a.total_cmp(b));
    let lo = vals[vals.len() / 10];
    let hi = vals[vals.len() - 1 - vals.len() / 10];
    (hi - lo).abs().clamp(1.0, 1e6)
}

fn push_unique_root(roots: &mut Vec<f64>, candidate: f64, tol: f64) {
    if !candidate.is_finite() {
        return;
    }
    if roots.iter().all(|&r| (r - candidate).abs() > tol) {
        let cleaned = if candidate.abs() < 1e-12 { 0.0 } else { candidate };
        roots.push(cleaned);
    }
}

#[allow(clippy::too_many_arguments)]
fn refine_root_bisection(
    expr: &PlotExpr,
    var: &str,
    vars: &mut HashMap<String, f64>,
    angle_mode: AngleMode,
    mut a: f64,
    mut b: f64,
    mut fa: f64,
    fb: f64,
) -> Option<f64> {
    if fa * fb > 0.0 {
        return None;
    }
    for _ in 0..32 {
        let mid = 0.5 * (a + b);
        vars.insert(var.to_string(), mid);
        let fm = expr.eval(vars, angle_mode)?;
        if fm.abs() < 1e-12 {
            return Some(mid);
        }
        if fa * fm <= 0.0 {
            b = mid;
        } else {
            a = mid;
            fa = fm;
        }
    }
    let root = 0.5 * (a + b);
    vars.insert(var.to_string(), root);
    let fr = expr.eval(vars, angle_mode)?;
    if fr.abs() < 1e-3 {
        Some(root)
    } else {
        None
    }
}

fn golden_section_extremum(
    expr: &PlotExpr,
    var: &str,
    vars: &mut HashMap<String, f64>,
    angle_mode: AngleMode,
    mut a: f64,
    mut b: f64,
    maximize: bool,
) -> Option<(f64, f64)> {
    const INV_PHI: f64 = 0.618_033_988_749_894_9;
    let mut c = b - INV_PHI * (b - a);
    let mut d = a + INV_PHI * (b - a);
    vars.insert(var.to_string(), c);
    let mut fc = expr.eval(vars, angle_mode)?;
    vars.insert(var.to_string(), d);
    let mut fd = expr.eval(vars, angle_mode)?;

    for _ in 0..24 {
        let take_left = if maximize { fc > fd } else { fc < fd };
        if take_left {
            b = d;
            d = c;
            fd = fc;
            c = b - INV_PHI * (b - a);
            vars.insert(var.to_string(), c);
            fc = expr.eval(vars, angle_mode)?;
        } else {
            a = c;
            c = d;
            fc = fd;
            d = a + INV_PHI * (b - a);
            vars.insert(var.to_string(), d);
            fd = expr.eval(vars, angle_mode)?;
        }
    }
    let x = 0.5 * (a + b);
    vars.insert(var.to_string(), x);
    let y = expr.eval(vars, angle_mode)?;
    Some((x, y))
}

fn simpson_integral(
    expr: &PlotExpr,
    var: &str,
    vars: &mut HashMap<String, f64>,
    angle_mode: AngleMode,
    a: f64,
    b: f64,
    n_even: usize,
) -> Option<f64> {
    if (b - a).abs() < 1e-15 {
        return Some(0.0);
    }
    let n = if n_even % 2 == 0 { n_even } else { n_even + 1 }.max(2);
    let h = (b - a) / n as f64;
    let mut sum = 0.0;
    for i in 0..=n {
        let x = a + h * i as f64;
        vars.insert(var.to_string(), x);
        let y = expr.eval(vars, angle_mode)?;
        let weight = if i == 0 || i == n {
            1.0
        } else if i % 2 == 1 {
            4.0
        } else {
            2.0
        };
        sum += weight * y;
    }
    let res = sum * h / 3.0;
    if res.is_finite() { Some(res) } else { None }
}

// ---------------------------------------------------------------------------
// 2. parametric_2d
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct Parametric2dReq {
    x_expr: String,
    y_expr: String,
    #[serde(default = "default_t_var")]
    var: String,
    t_min: f64,
    t_max: f64,
    #[serde(default = "default_400")]
    steps: usize,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_parametric_2d(val: Value) -> Result<Value, String> {
    let req: Parametric2dReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros parametric_2d invalidos: {e}"))?;
    validate_range(req.t_min, req.t_max, "t")?;

    let x_expr = PlotExpr::parse(strip_explicit_lhs(&req.x_expr, &["x", "x(t)"]))?;
    let y_expr = PlotExpr::parse(strip_explicit_lhs(&req.y_expr, &["y", "y(t)"]))?;
    let steps = req.steps.clamp(2, MAX_EXPLICIT_STEPS);
    let dt = (req.t_max - req.t_min) / (steps - 1) as f64;

    let mut vars = req.params.clone();
    let mut points: Vec<Option<f64>> = Vec::with_capacity(steps * 2);

    for i in 0..steps {
        let t = req.t_min + dt * i as f64;
        vars.insert(req.var.clone(), t);
        match (
            x_expr.eval(&vars, req.angle_mode),
            y_expr.eval(&vars, req.angle_mode),
        ) {
            (Some(x), Some(y)) => {
                points.push(Some(x));
                points.push(Some(y));
            }
            _ => {
                points.push(None);
                points.push(None);
            }
        }
    }

    Ok(json!({
        "ok": true,
        "op": "parametric_2d",
        "points": points,
    }))
}

// ---------------------------------------------------------------------------
// 3. polar_2d
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct Polar2dReq {
    expr: String,
    #[serde(default = "default_theta_var")]
    var: String,
    theta_min: f64,
    theta_max: f64,
    #[serde(default = "default_400")]
    steps: usize,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_polar_2d(val: Value) -> Result<Value, String> {
    let req: Polar2dReq =
        serde_json::from_value(val).map_err(|e| format!("Parametros polar_2d invalidos: {e}"))?;
    validate_range(req.theta_min, req.theta_max, "theta")?;

    let cleaned = strip_explicit_lhs(&req.expr, &["r", "r(theta)", "r(t)", "r(θ)"]);
    let r_expr = PlotExpr::parse(cleaned)?;
    let steps = req.steps.clamp(2, MAX_EXPLICIT_STEPS);
    let dtheta = (req.theta_max - req.theta_min) / (steps - 1) as f64;

    let mut vars = req.params.clone();
    let has_t_param = req.params.contains_key("t");
    let mut points: Vec<Option<f64>> = Vec::with_capacity(steps * 2);

    for i in 0..steps {
        let theta = req.theta_min + dtheta * i as f64;
        vars.insert(req.var.clone(), theta);
        vars.insert("theta".to_string(), theta);
        vars.insert("θ".to_string(), theta);
        if !has_t_param {
            vars.insert("t".to_string(), theta);
        }

        if let Some(r) = r_expr.eval(&vars, req.angle_mode) {
            let rad = match req.angle_mode {
                AngleMode::Rad => theta,
                AngleMode::Deg => theta.to_radians(),
            };
            let x = r * rad.cos();
            let y = r * rad.sin();
            if x.is_finite() && y.is_finite() {
                points.push(Some(x));
                points.push(Some(y));
            } else {
                points.push(None);
                points.push(None);
            }
        } else {
            points.push(None);
            points.push(None);
        }
    }

    Ok(json!({
        "ok": true,
        "op": "polar_2d",
        "points": points,
    }))
}

// ---------------------------------------------------------------------------
// 4. implicit_2d (Marching Squares)
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct Implicit2dReq {
    expr: String,
    x_min: f64,
    x_max: f64,
    y_min: f64,
    y_max: f64,
    #[serde(default = "default_64")]
    nx: usize,
    #[serde(default = "default_64")]
    ny: usize,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_implicit_2d(val: Value) -> Result<Value, String> {
    let req: Implicit2dReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros implicit_2d invalidos: {e}"))?;
    validate_range(req.x_min, req.x_max, "x")?;
    validate_range(req.y_min, req.y_max, "y")?;

    let expr = PlotExpr::parse(&req.expr)?;
    let nx = req.nx.clamp(4, MAX_IMPLICIT_GRID);
    let ny = req.ny.clamp(4, MAX_IMPLICIT_GRID);

    let cols = nx + 1;
    let rows = ny + 1;
    let dx = (req.x_max - req.x_min) / nx as f64;
    let dy = (req.y_max - req.y_min) / ny as f64;

    let mut vars = req.params.clone();
    let mut grid = vec![None; cols * rows];

    for iy in 0..rows {
        let y = req.y_min + dy * iy as f64;
        vars.insert("y".to_string(), y);
        for ix in 0..cols {
            let x = req.x_min + dx * ix as f64;
            vars.insert("x".to_string(), x);
            grid[iy * cols + ix] = expr.eval(&vars, req.angle_mode);
        }
    }

    let segments = marching_squares(
        &grid,
        cols,
        rows,
        req.x_min,
        req.x_max,
        req.y_min,
        req.y_max,
        0.0,
    );

    Ok(json!({
        "ok": true,
        "op": "implicit_2d",
        "segment_count": segments.len() / 4,
        "segments": segments,
    }))
}

#[allow(clippy::too_many_arguments)]
fn marching_squares(
    grid: &[Option<f64>],
    cols: usize,
    rows: usize,
    x_min: f64,
    x_max: f64,
    y_min: f64,
    y_max: f64,
    iso_level: f64,
) -> Vec<f64> {
    if cols < 2 || rows < 2 {
        return Vec::new();
    }
    let dx = (x_max - x_min) / (cols - 1) as f64;
    let dy = (y_max - y_min) / (rows - 1) as f64;
    let mut segments = Vec::new();

    for iy in 0..(rows - 1) {
        let y0 = y_min + dy * iy as f64;
        let y1 = y0 + dy;
        for ix in 0..(cols - 1) {
            let v00 = match grid[iy * cols + ix] {
                Some(v) => v - iso_level,
                None => continue,
            };
            let v10 = match grid[iy * cols + ix + 1] {
                Some(v) => v - iso_level,
                None => continue,
            };
            let v11 = match grid[(iy + 1) * cols + ix + 1] {
                Some(v) => v - iso_level,
                None => continue,
            };
            let v01 = match grid[(iy + 1) * cols + ix] {
                Some(v) => v - iso_level,
                None => continue,
            };

            let x0 = x_min + dx * ix as f64;
            let x1 = x0 + dx;

            let mut mask = 0u8;
            if v00 >= 0.0 {
                mask |= 1;
            }
            if v10 >= 0.0 {
                mask |= 2;
            }
            if v11 >= 0.0 {
                mask |= 4;
            }
            if v01 >= 0.0 {
                mask |= 8;
            }
            if mask == 0 || mask == 15 {
                continue;
            }

            let interp = |a: f64, b: f64, va: f64, vb: f64| -> f64 {
                let denom = vb - va;
                if denom.abs() < 1e-15 {
                    0.5 * (a + b)
                } else {
                    let t = (-va / denom).clamp(0.0, 1.0);
                    a + t * (b - a)
                }
            };

            // Edge indices: 0 = bottom, 1 = right, 2 = top, 3 = left
            let edge_pt = |edge: u8| -> (f64, f64) {
                match edge {
                    0 => (interp(x0, x1, v00, v10), y0),
                    1 => (x1, interp(y0, y1, v10, v11)),
                    2 => (interp(x0, x1, v01, v11), y1),
                    _ => (x0, interp(y0, y1, v00, v01)),
                }
            };

            let emit = |segs: &mut Vec<f64>, e1: u8, e2: u8| {
                let (ax, ay) = edge_pt(e1);
                let (bx, by) = edge_pt(e2);
                segs.push(ax);
                segs.push(ay);
                segs.push(bx);
                segs.push(by);
            };

            match mask {
                1 | 14 => emit(&mut segments, 3, 0),
                2 | 13 => emit(&mut segments, 0, 1),
                3 | 12 => emit(&mut segments, 3, 1),
                4 | 11 => emit(&mut segments, 1, 2),
                6 | 9 => emit(&mut segments, 0, 2),
                7 | 8 => emit(&mut segments, 3, 2),
                5 => {
                    let center = 0.25 * (v00 + v10 + v11 + v01);
                    if center >= 0.0 {
                        emit(&mut segments, 3, 2);
                        emit(&mut segments, 0, 1);
                    } else {
                        emit(&mut segments, 3, 0);
                        emit(&mut segments, 1, 2);
                    }
                }
                10 => {
                    let center = 0.25 * (v00 + v10 + v11 + v01);
                    if center >= 0.0 {
                        emit(&mut segments, 3, 0);
                        emit(&mut segments, 1, 2);
                    } else {
                        emit(&mut segments, 3, 2);
                        emit(&mut segments, 0, 1);
                    }
                }
                _ => {}
            }
        }
    }

    segments
}

// ---------------------------------------------------------------------------
// 5. vector_field_2d
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct VectorField2dReq {
    p_expr: String,
    q_expr: String,
    x_min: f64,
    x_max: f64,
    y_min: f64,
    y_max: f64,
    #[serde(default = "default_16")]
    nx: usize,
    #[serde(default = "default_16")]
    ny: usize,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_vector_field_2d(val: Value) -> Result<Value, String> {
    let req: VectorField2dReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros vector_field_2d invalidos: {e}"))?;
    validate_range(req.x_min, req.x_max, "x")?;
    validate_range(req.y_min, req.y_max, "y")?;

    let p_expr = PlotExpr::parse(&req.p_expr)?;
    let q_expr = PlotExpr::parse(&req.q_expr)?;
    let nx = req.nx.clamp(2, MAX_VFIELD_2D_GRID);
    let ny = req.ny.clamp(2, MAX_VFIELD_2D_GRID);
    let dx = (req.x_max - req.x_min) / (nx - 1) as f64;
    let dy = (req.y_max - req.y_min) / (ny - 1) as f64;

    let mut vars = req.params.clone();
    let mut vectors: Vec<f64> = Vec::with_capacity(nx * ny * 5);
    let mut max_mag = 0.0f64;

    for iy in 0..ny {
        let y = req.y_min + dy * iy as f64;
        vars.insert("y".to_string(), y);
        for ix in 0..nx {
            let x = req.x_min + dx * ix as f64;
            vars.insert("x".to_string(), x);
            if let (Some(vx), Some(vy)) = (
                p_expr.eval(&vars, req.angle_mode),
                q_expr.eval(&vars, req.angle_mode),
            ) {
                let mag = (vx * vx + vy * vy).sqrt();
                if mag.is_finite() {
                    if mag > max_mag {
                        max_mag = mag;
                    }
                    vectors.push(x);
                    vectors.push(y);
                    vectors.push(vx);
                    vectors.push(vy);
                    vectors.push(mag);
                }
            }
        }
    }

    Ok(json!({
        "ok": true,
        "op": "vector_field_2d",
        "count": vectors.len() / 5,
        "max_mag": max_mag,
        "vectors": vectors,
    }))
}

// ---------------------------------------------------------------------------
// 6. surface_3d
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct Surface3dReq {
    expr: String,
    x_min: f64,
    x_max: f64,
    y_min: f64,
    y_max: f64,
    #[serde(default = "default_40")]
    nx: usize,
    #[serde(default = "default_40")]
    ny: usize,
    #[serde(default = "default_8")]
    contour_levels: usize,
    inspect_x: Option<f64>,
    inspect_y: Option<f64>,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_surface_3d(val: Value) -> Result<Value, String> {
    let req: Surface3dReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros surface_3d invalidos: {e}"))?;
    validate_range(req.x_min, req.x_max, "x")?;
    validate_range(req.y_min, req.y_max, "y")?;

    let cleaned = strip_explicit_lhs(&req.expr, &["z", "f(x,y)", "g(x,y)"]);
    let expr = PlotExpr::parse(cleaned)?;
    let nx = req.nx.clamp(2, MAX_SURFACE_GRID);
    let ny = req.ny.clamp(2, MAX_SURFACE_GRID);
    let dx = (req.x_max - req.x_min) / (nx - 1) as f64;
    let dy = (req.y_max - req.y_min) / (ny - 1) as f64;

    let mut vars = req.params.clone();
    let mut grid: Vec<Option<f64>> = Vec::with_capacity(nx * ny);
    let mut z_min = f64::INFINITY;
    let mut z_max = f64::NEG_INFINITY;

    for iy in 0..ny {
        let y = req.y_min + dy * iy as f64;
        vars.insert("y".to_string(), y);
        for ix in 0..nx {
            let x = req.x_min + dx * ix as f64;
            vars.insert("x".to_string(), x);
            let z = expr.eval(&vars, req.angle_mode);
            if let Some(zv) = z {
                if zv < z_min {
                    z_min = zv;
                }
                if zv > z_max {
                    z_max = zv;
                }
            }
            grid.push(z);
        }
    }

    let (z_min_out, z_max_out) = if z_min.is_finite() && z_max.is_finite() {
        (Some(z_min), Some(z_max))
    } else {
        (None, None)
    };

    // Contours at evenly distributed iso-levels between z_min and z_max.
    let mut contours = Vec::new();
    let level_count = req.contour_levels.min(32);
    if level_count > 0 && z_min.is_finite() && z_max.is_finite() && (z_max - z_min) > 1e-12 {
        for k in 1..=level_count {
            let t = k as f64 / (level_count + 1) as f64;
            let level = z_min + t * (z_max - z_min);
            let segs = marching_squares(
                &grid,
                nx,
                ny,
                req.x_min,
                req.x_max,
                req.y_min,
                req.y_max,
                level,
            );
            if !segs.is_empty() {
                contours.push(json!({
                    "level": level,
                    "segments": segs,
                }));
            }
        }
    }

    // Optional tangent plane & normal at (inspect_x, inspect_y).
    let tangent_plane = match (req.inspect_x, req.inspect_y) {
        (Some(ix), Some(iy)) if ix.is_finite() && iy.is_finite() => {
            vars.insert("x".to_string(), ix);
            vars.insert("y".to_string(), iy);
            let z = expr.eval(&vars, req.angle_mode);

            let hx = 1e-5 * ix.abs().max(1.0);
            let hy = 1e-5 * iy.abs().max(1.0);

            vars.insert("x".to_string(), ix + hx);
            vars.insert("y".to_string(), iy);
            let z_xp = expr.eval(&vars, req.angle_mode);
            vars.insert("x".to_string(), ix - hx);
            let z_xm = expr.eval(&vars, req.angle_mode);

            vars.insert("x".to_string(), ix);
            vars.insert("y".to_string(), iy + hy);
            let z_yp = expr.eval(&vars, req.angle_mode);
            vars.insert("y".to_string(), iy - hy);
            let z_ym = expr.eval(&vars, req.angle_mode);

            let dz_dx = match (z_xp, z_xm) {
                (Some(a), Some(b)) => Some((a - b) / (2.0 * hx)),
                _ => None,
            };
            let dz_dy = match (z_yp, z_ym) {
                (Some(a), Some(b)) => Some((a - b) / (2.0 * hy)),
                _ => None,
            };
            let normal = match (dz_dx, dz_dy) {
                (Some(fx), Some(fy)) => {
                    let norm = (fx * fx + fy * fy + 1.0).sqrt();
                    Some([-fx / norm, -fy / norm, 1.0 / norm])
                }
                _ => None,
            };

            Some(json!({
                "x": ix,
                "y": iy,
                "z": z,
                "dz_dx": dz_dx,
                "dz_dy": dz_dy,
                "normal": normal,
            }))
        }
        _ => None,
    };

    Ok(json!({
        "ok": true,
        "op": "surface_3d",
        "nx": nx,
        "ny": ny,
        "x_min": req.x_min,
        "x_max": req.x_max,
        "y_min": req.y_min,
        "y_max": req.y_max,
        "z_min": z_min_out,
        "z_max": z_max_out,
        "grid": grid,
        "contours": contours,
        "tangent_plane": tangent_plane,
    }))
}

// ---------------------------------------------------------------------------
// 7. parametric_3d (curve or surface)
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct Parametric3dReq {
    mode: Option<String>,
    x_expr: String,
    y_expr: String,
    z_expr: String,
    // Curve fields
    #[serde(default = "default_t_var")]
    var: String,
    t_min: Option<f64>,
    t_max: Option<f64>,
    #[serde(default = "default_300")]
    steps: usize,
    // Surface fields
    #[serde(default = "default_u_var")]
    u_var: String,
    #[serde(default = "default_v_var")]
    v_var: String,
    u_min: Option<f64>,
    u_max: Option<f64>,
    v_min: Option<f64>,
    v_max: Option<f64>,
    #[serde(default = "default_32")]
    nu: usize,
    #[serde(default = "default_32")]
    nv: usize,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_parametric_3d(val: Value) -> Result<Value, String> {
    let req: Parametric3dReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros parametric_3d invalidos: {e}"))?;

    let is_surface = match req.mode.as_deref() {
        Some("surface") => true,
        Some("curve") => false,
        Some(other) => return Err(format!("Modo parametric_3d desconhecido: '{other}'")),
        None => req.u_min.is_some() && req.v_min.is_some(),
    };

    let x_expr = PlotExpr::parse(strip_explicit_lhs(&req.x_expr, &["x", "x(t)", "x(u,v)"]))?;
    let y_expr = PlotExpr::parse(strip_explicit_lhs(&req.y_expr, &["y", "y(t)", "y(u,v)"]))?;
    let z_expr = PlotExpr::parse(strip_explicit_lhs(&req.z_expr, &["z", "z(t)", "z(u,v)"]))?;

    let mut vars = req.params.clone();

    if is_surface {
        let u_min = req.u_min.ok_or("Campo 'u_min' obrigatorio para surface")?;
        let u_max = req.u_max.ok_or("Campo 'u_max' obrigatorio para surface")?;
        let v_min = req.v_min.ok_or("Campo 'v_min' obrigatorio para surface")?;
        let v_max = req.v_max.ok_or("Campo 'v_max' obrigatorio para surface")?;
        validate_range(u_min, u_max, "u")?;
        validate_range(v_min, v_max, "v")?;

        let nu = req.nu.clamp(2, MAX_SURFACE_GRID);
        let nv = req.nv.clamp(2, MAX_SURFACE_GRID);
        let du = (u_max - u_min) / (nu - 1) as f64;
        let dv = (v_max - v_min) / (nv - 1) as f64;

        let mut points: Vec<Option<f64>> = Vec::with_capacity(nu * nv * 3);
        for iv in 0..nv {
            let v = v_min + dv * iv as f64;
            vars.insert(req.v_var.clone(), v);
            for iu in 0..nu {
                let u = u_min + du * iu as f64;
                vars.insert(req.u_var.clone(), u);
                match (
                    x_expr.eval(&vars, req.angle_mode),
                    y_expr.eval(&vars, req.angle_mode),
                    z_expr.eval(&vars, req.angle_mode),
                ) {
                    (Some(x), Some(y), Some(z)) => {
                        points.push(Some(x));
                        points.push(Some(y));
                        points.push(Some(z));
                    }
                    _ => {
                        points.push(None);
                        points.push(None);
                        points.push(None);
                    }
                }
            }
        }

        Ok(json!({
            "ok": true,
            "op": "parametric_3d",
            "mode": "surface",
            "nu": nu,
            "nv": nv,
            "points": points,
        }))
    } else {
        let t_min = req.t_min.ok_or("Campo 't_min' obrigatorio para curve")?;
        let t_max = req.t_max.ok_or("Campo 't_max' obrigatorio para curve")?;
        validate_range(t_min, t_max, "t")?;

        let steps = req.steps.clamp(2, MAX_EXPLICIT_STEPS);
        let dt = (t_max - t_min) / (steps - 1) as f64;
        let mut points: Vec<Option<f64>> = Vec::with_capacity(steps * 3);

        for i in 0..steps {
            let t = t_min + dt * i as f64;
            vars.insert(req.var.clone(), t);
            match (
                x_expr.eval(&vars, req.angle_mode),
                y_expr.eval(&vars, req.angle_mode),
                z_expr.eval(&vars, req.angle_mode),
            ) {
                (Some(x), Some(y), Some(z)) => {
                    points.push(Some(x));
                    points.push(Some(y));
                    points.push(Some(z));
                }
                _ => {
                    points.push(None);
                    points.push(None);
                    points.push(None);
                }
            }
        }

        Ok(json!({
            "ok": true,
            "op": "parametric_3d",
            "mode": "curve",
            "points": points,
        }))
    }
}

// ---------------------------------------------------------------------------
// 8. vector_field_3d
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct VectorField3dReq {
    p_expr: String,
    q_expr: String,
    r_expr: String,
    x_min: f64,
    x_max: f64,
    y_min: f64,
    y_max: f64,
    z_min: f64,
    z_max: f64,
    #[serde(default = "default_6")]
    nx: usize,
    #[serde(default = "default_6")]
    ny: usize,
    #[serde(default = "default_6")]
    nz: usize,
    #[serde(default)]
    angle_mode: AngleMode,
    #[serde(default)]
    params: HashMap<String, f64>,
}

fn handle_vector_field_3d(val: Value) -> Result<Value, String> {
    let req: VectorField3dReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros vector_field_3d invalidos: {e}"))?;
    validate_range(req.x_min, req.x_max, "x")?;
    validate_range(req.y_min, req.y_max, "y")?;
    validate_range(req.z_min, req.z_max, "z")?;

    let p_expr = PlotExpr::parse(&req.p_expr)?;
    let q_expr = PlotExpr::parse(&req.q_expr)?;
    let r_expr = PlotExpr::parse(&req.r_expr)?;

    let nx = req.nx.clamp(2, MAX_VFIELD_3D_GRID);
    let ny = req.ny.clamp(2, MAX_VFIELD_3D_GRID);
    let nz = req.nz.clamp(2, MAX_VFIELD_3D_GRID);

    let dx = (req.x_max - req.x_min) / (nx - 1) as f64;
    let dy = (req.y_max - req.y_min) / (ny - 1) as f64;
    let dz = (req.z_max - req.z_min) / (nz - 1) as f64;

    let mut vars = req.params.clone();
    let mut vectors: Vec<f64> = Vec::with_capacity(nx * ny * nz * 7);
    let mut max_mag = 0.0f64;

    for iz in 0..nz {
        let z = req.z_min + dz * iz as f64;
        vars.insert("z".to_string(), z);
        for iy in 0..ny {
            let y = req.y_min + dy * iy as f64;
            vars.insert("y".to_string(), y);
            for ix in 0..nx {
                let x = req.x_min + dx * ix as f64;
                vars.insert("x".to_string(), x);
                if let (Some(vx), Some(vy), Some(vz)) = (
                    p_expr.eval(&vars, req.angle_mode),
                    q_expr.eval(&vars, req.angle_mode),
                    r_expr.eval(&vars, req.angle_mode),
                ) {
                    let mag = (vx * vx + vy * vy + vz * vz).sqrt();
                    if mag.is_finite() {
                        if mag > max_mag {
                            max_mag = mag;
                        }
                        vectors.push(x);
                        vectors.push(y);
                        vectors.push(z);
                        vectors.push(vx);
                        vectors.push(vy);
                        vectors.push(vz);
                        vectors.push(mag);
                    }
                }
            }
        }
    }

    Ok(json!({
        "ok": true,
        "op": "vector_field_3d",
        "count": vectors.len() / 7,
        "max_mag": max_mag,
        "vectors": vectors,
    }))
}

// ---------------------------------------------------------------------------
// 9. regression (linear / polynomial least-squares)
// ---------------------------------------------------------------------------

#[derive(Debug, Deserialize)]
struct RegressionReq {
    points: Vec<[f64; 2]>,
    #[serde(default = "default_1")]
    degree: usize,
}

fn handle_regression(val: Value) -> Result<Value, String> {
    let req: RegressionReq = serde_json::from_value(val)
        .map_err(|e| format!("Parametros regression invalidos: {e}"))?;

    let pts: Vec<[f64; 2]> = req
        .points
        .into_iter()
        .filter(|p| p[0].is_finite() && p[1].is_finite())
        .collect();

    if pts.len() < 2 {
        return Err("Sao necessarios pelo menos 2 pontos validos para regressao.".to_string());
    }

    let degree = req.degree.clamp(1, 8).min(pts.len() - 1);
    let m = degree + 1;
    let n = pts.len();

    // Center & scale x for numerical stability: u = (x - mean_x) / scale.
    let mean_x = pts.iter().map(|p| p[0]).sum::<f64>() / n as f64;
    let max_dev = pts
        .iter()
        .map(|p| (p[0] - mean_x).abs())
        .fold(0.0f64, f64::max);
    let scale = if max_dev > 1e-12 { max_dev } else { 1.0 };

    // Build normal equations (A^T A) c = A^T y in scaled basis u.
    let mut ata = vec![vec![0.0f64; m]; m];
    let mut aty = vec![0.0f64; m];
    let mut pow_u = vec![1.0f64; 2 * degree + 1];

    for &[x, y] in &pts {
        let u = (x - mean_x) / scale;
        pow_u[0] = 1.0;
        for k in 1..pow_u.len() {
            pow_u[k] = pow_u[k - 1] * u;
        }
        for r in 0..m {
            aty[r] += pow_u[r] * y;
            for c in 0..m {
                ata[r][c] += pow_u[r + c];
            }
        }
    }

    let coeffs_u = solve_linear_system_f64(ata, aty)?;
    let coefficients = unscale_polynomial(&coeffs_u, mean_x, scale);

    // Compute R^2 and MSE.
    let mean_y = pts.iter().map(|p| p[1]).sum::<f64>() / n as f64;
    let mut ss_res = 0.0;
    let mut ss_tot = 0.0;
    for &[x, y] in &pts {
        let pred = eval_poly(&coefficients, x);
        let err = y - pred;
        ss_res += err * err;
        let dev = y - mean_y;
        ss_tot += dev * dev;
    }
    let mse = ss_res / n as f64;
    let r2 = if ss_tot.abs() < 1e-15 {
        if ss_res < 1e-15 { 1.0 } else { 0.0 }
    } else {
        (1.0 - ss_res / ss_tot).clamp(-1.0, 1.0)
    };

    let expr = format_poly_expr(&coefficients);

    Ok(json!({
        "ok": true,
        "op": "regression",
        "degree": degree,
        "coefficients": coefficients,
        "r2": r2,
        "mse": mse,
        "expr": expr,
    }))
}

fn solve_linear_system_f64(mut a: Vec<Vec<f64>>, mut b: Vec<f64>) -> Result<Vec<f64>, String> {
    let n = b.len();
    for col in 0..n {
        let mut pivot_row = col;
        let mut pivot_abs = a[col][col].abs();
        for row in (col + 1)..n {
            let v = a[row][col].abs();
            if v > pivot_abs {
                pivot_abs = v;
                pivot_row = row;
            }
        }
        if pivot_abs < 1e-14 {
            return Err("Sistema de regressao singular (pontos colineares ou duplicados).".to_string());
        }
        if pivot_row != col {
            a.swap(col, pivot_row);
            b.swap(col, pivot_row);
        }
        let pivot = a[col][col];
        for row in (col + 1)..n {
            let factor = a[row][col] / pivot;
            if factor.abs() > 0.0 {
                for k in col..n {
                    a[row][k] -= factor * a[col][k];
                }
                b[row] -= factor * b[col];
            }
        }
    }

    let mut x = vec![0.0f64; n];
    for row in (0..n).rev() {
        let mut sum = b[row];
        for k in (row + 1)..n {
            sum -= a[row][k] * x[k];
        }
        x[row] = sum / a[row][row];
    }
    Ok(x)
}

/// Converts polynomial `sum_k coeffs_u[k] * ((x - mean) / scale)^k` back to standard basis `sum_j c_j * x^j`.
fn unscale_polynomial(coeffs_u: &[f64], mean: f64, scale: f64) -> Vec<f64> {
    let m = coeffs_u.len();
    let mut out = vec![0.0f64; m];
    // Maintain basis_poly(x) = ((x - mean) / scale)^k
    let mut basis = vec![0.0f64; m];
    basis[0] = 1.0;

    for (k, &ck) in coeffs_u.iter().enumerate() {
        for j in 0..=k {
            out[j] += ck * basis[j];
        }
        if k + 1 < m {
            // Multiply basis by (x - mean) / scale
            let mut next = vec![0.0f64; m];
            for j in 0..=k {
                next[j] += basis[j] * (-mean / scale);
                next[j + 1] += basis[j] * (1.0 / scale);
            }
            basis = next;
        }
    }
    out
}

fn eval_poly(coeffs: &[f64], x: f64) -> f64 {
    let mut acc = 0.0;
    for &c in coeffs.iter().rev() {
        acc = acc * x + c;
    }
    acc
}

fn format_poly_expr(coeffs: &[f64]) -> String {
    let mut terms = Vec::new();
    for (deg, &c) in coeffs.iter().enumerate().rev() {
        if c.abs() < 1e-12 {
            continue;
        }
        let abs_c = format!("{:.6}", c.abs())
            .trim_end_matches('0')
            .trim_end_matches('.')
            .to_string();
        let sign = if c < 0.0 { "-" } else { "+" };
        let body = match deg {
            0 => abs_c,
            1 => format!("{abs_c}*x"),
            d => format!("{abs_c}*x^{d}"),
        };
        if terms.is_empty() {
            if c < 0.0 {
                terms.push(format!("-{body}"));
            } else {
                terms.push(body);
            }
        } else {
            terms.push(format!(" {sign} {body}"));
        }
    }
    if terms.is_empty() {
        "0".to_string()
    } else {
        terms.concat()
    }
}

// ---------------------------------------------------------------------------
// Helpers & Defaults
// ---------------------------------------------------------------------------

fn validate_range(min: f64, max: f64, name: &str) -> Result<(), String> {
    if !min.is_finite() || !max.is_finite() {
        return Err(format!("Limites de '{name}' devem ser finitos."));
    }
    if max <= min {
        return Err(format!(
            "Intervalo invalido para '{name}': max ({max}) deve ser maior que min ({min})."
        ));
    }
    Ok(())
}

fn default_x_var() -> String {
    "x".to_string()
}

fn default_t_var() -> String {
    "t".to_string()
}

fn default_theta_var() -> String {
    "theta".to_string()
}

fn default_u_var() -> String {
    "u".to_string()
}

fn default_v_var() -> String {
    "v".to_string()
}

fn default_400() -> usize {
    400
}

fn default_300() -> usize {
    300
}

fn default_64() -> usize {
    64
}

fn default_40() -> usize {
    40
}

fn default_32() -> usize {
    32
}

fn default_16() -> usize {
    16
}

fn default_8() -> usize {
    8
}

fn default_6() -> usize {
    6
}

fn default_1() -> usize {
    1
}
