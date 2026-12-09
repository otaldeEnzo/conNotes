//! Neuro-Symbolic & Topological CAS Reranker for ONNX Beam Search hypotheses.
//!
//! Combines neural log-probabilities with:
//! 1. Syntactic verification via `crate::cas::parser::parse_expression`
//! 2. Topological stroke features (`\int` vs `\oint`, inline integral baselines,
//!    flanking determinant/matrix vertical bars `|...|`).

use std::collections::HashSet;

#[derive(Clone, Debug)]
pub struct BeamCandidate {
    pub latex: String,
    pub avg_log_prob: f64,
    pub confidence: f32,
}

#[derive(Clone, Debug)]
pub struct RerankResult {
    pub best_latex: String,
    pub confidence: f32,
    pub alternatives: Vec<String>,
}

#[derive(Clone, Copy, Debug)]
struct StrokeBox {
    min_x: f32,
    min_y: f32,
    max_x: f32,
    max_y: f32,
    point_count: usize,
}

impl StrokeBox {
    fn from_stroke(pts: &[(f32, f32)]) -> Option<Self> {
        if pts.is_empty() {
            return None;
        }
        let mut min_x = f32::INFINITY;
        let mut min_y = f32::INFINITY;
        let mut max_x = f32::NEG_INFINITY;
        let mut max_y = f32::NEG_INFINITY;
        for &(x, y) in pts {
            min_x = min_x.min(x);
            min_y = min_y.min(y);
            max_x = max_x.max(x);
            max_y = max_y.max(y);
        }
        Some(Self {
            min_x,
            min_y,
            max_x,
            max_y,
            point_count: pts.len(),
        })
    }

    fn width(&self) -> f32 {
        (self.max_x - self.min_x).max(1.0)
    }

    fn height(&self) -> f32 {
        (self.max_y - self.min_y).max(1.0)
    }

    #[allow(dead_code)]
    fn cx(&self) -> f32 {
        0.5 * (self.min_x + self.max_x)
    }

    fn cy(&self) -> f32 {
        0.5 * (self.min_y + self.max_y)
    }
}

#[derive(Clone, Debug, Default)]
pub struct StrokeTopology {
    pub median_symbol_h: f32,
    /// Leftmost stroke is a single tall vertical integral-like stroke without a separate overlapping loop stroke.
    pub leftmost_single_stroke_integral: bool,
    /// Strokes to the right of a tall integral share a tight inline baseline (not true subscripts).
    pub integral_inline_baseline: bool,
    /// Leftmost and rightmost strokes are tall vertical bars enclosing >= 2 rows of inner symbols (`|...|`).
    pub flanking_vertical_bars_multiline: bool,
}

/// Estimates typographic median symbol height while filtering tall outliers (`\int`, `|...|`, `\sqrt`).
pub fn estimate_typographic_median_height(strokes: &[Vec<(f32, f32)>]) -> f32 {
    let mut heights: Vec<f32> = strokes
        .iter()
        .filter_map(|s| StrokeBox::from_stroke(s))
        .map(|b| b.height())
        .filter(|&h| h >= 2.0)
        .collect();
    if heights.is_empty() {
        return 24.0;
    }
    heights.sort_by(|a, b| a.total_cmp(b));
    let raw_med = heights[heights.len() / 2];
    let normal: Vec<f32> = heights
        .iter()
        .copied()
        .filter(|&h| h <= raw_med * 1.9 && h >= raw_med * 0.25)
        .collect();
    if normal.is_empty() {
        raw_med
    } else {
        normal[normal.len() / 2]
    }
}

pub fn analyze_stroke_topology(strokes: &[Vec<(f32, f32)>]) -> StrokeTopology {
    let boxes: Vec<StrokeBox> = strokes
        .iter()
        .filter_map(|s| StrokeBox::from_stroke(s))
        .collect();
    if boxes.is_empty() {
        return StrokeTopology::default();
    }

    let median_h = estimate_typographic_median_height(strokes);

    // Sort indices by left edge (min_x)
    let mut by_x: Vec<usize> = (0..boxes.len()).collect();
    by_x.sort_by(|&a, &b| boxes[a].min_x.total_cmp(&boxes[b].min_x));

    // 1. Check leftmost tall integral-like single stroke (no separate overlapping circle stroke)
    let first_idx = by_x[0];
    let first = boxes[first_idx];
    let is_tall_narrow = first.height() > median_h * 1.65 && first.width() < first.height() * 0.85;
    let has_overlapping_middle_stroke = boxes.iter().enumerate().any(|(idx, b)| {
        if idx == first_idx {
            return false;
        }
        let x_overlap = (first.max_x.min(b.max_x) - first.min_x.max(b.min_x)).max(0.0);
        let y_mid_band = b.cy() > first.min_y + first.height() * 0.22
            && b.cy() < first.max_y - first.height() * 0.22;
        x_overlap > b.width() * 0.35 && y_mid_band
    });
    let leftmost_single_stroke_integral =
        is_tall_narrow && !has_overlapping_middle_stroke && boxes.len() >= 2;

    // 2. Check if strokes after the tall integral lie on a tight inline baseline
    let mut integral_inline_baseline = false;
    if leftmost_single_stroke_integral && by_x.len() >= 3 {
        let rest: Vec<StrokeBox> = by_x[1..].iter().map(|&i| boxes[i]).collect();
        let short_rest: Vec<StrokeBox> = rest
            .iter()
            .copied()
            .filter(|b| b.height() <= first.height() * 0.72)
            .collect();
        if short_rest.len() >= 2 {
            let mut min_bot = f32::INFINITY;
            let mut max_bot = f32::NEG_INFINITY;
            for b in &short_rest {
                min_bot = min_bot.min(b.max_y);
                max_bot = max_bot.max(b.max_y);
            }
            if (max_bot - min_bot) <= median_h * 0.85 {
                integral_inline_baseline = true;
            }
        }
    }

    // 3. Check flanking tall vertical bars enclosing >= 2 horizontal rows (`|...|` determinant/vmatrix)
    let mut flanking_vertical_bars_multiline = false;
    if by_x.len() >= 4 {
        let left_bar = boxes[by_x[0]];
        let right_bar = boxes[*by_x.last().unwrap()];
        let left_is_bar =
            left_bar.height() > median_h * 1.9 && left_bar.width() < left_bar.height() * 0.28;
        let right_is_bar =
            right_bar.height() > median_h * 1.9 && right_bar.width() < right_bar.height() * 0.28;
        if left_is_bar && right_is_bar {
            let mut inner_ys: Vec<f32> = by_x[1..by_x.len() - 1]
                .iter()
                .map(|&i| boxes[i].cy())
                .collect();
            inner_ys.sort_by(|a, b| a.total_cmp(b));
            let mut row_clusters = 1usize;
            let mut prev_y = inner_ys[0];
            for &y in &inner_ys[1..] {
                if (y - prev_y) > median_h * 0.85 {
                    row_clusters += 1;
                    prev_y = y;
                }
            }
            if row_clusters >= 2 {
                flanking_vertical_bars_multiline = true;
            }
        }
    }

    let _ = first.point_count;
    StrokeTopology {
        median_symbol_h: median_h,
        leftmost_single_stroke_integral,
        integral_inline_baseline,
        flanking_vertical_bars_multiline,
    }
}

fn has_balanced_delimiters(s: &str) -> bool {
    let mut brace = 0i32;
    let mut paren = 0i32;
    let mut bracket = 0i32;
    let bytes = s.as_bytes();
    let mut i = 0;
    while i < bytes.len() {
        if bytes[i] == b'\\' {
            i += 2;
            continue;
        }
        match bytes[i] {
            b'{' => brace += 1,
            b'}' => {
                brace -= 1;
                if brace < 0 {
                    return false;
                }
            }
            b'(' => paren += 1,
            b')' => {
                paren -= 1;
                if paren < 0 {
                    return false;
                }
            }
            b'[' => bracket += 1,
            b']' => {
                bracket -= 1;
                if bracket < 0 {
                    return false;
                }
            }
            _ => {}
        }
        i += 1;
    }
    brace == 0 && paren == 0 && bracket == 0
}

fn contains_spurious_differential_subscript(latex: &str) -> bool {
    let compact = latex.replace(' ', "");
    compact.contains("d_{x}")
        || compact.contains("d_x")
        || compact.contains("d_{t}")
        || compact.contains("d_t")
        || compact.contains("d_{y}")
        || compact.contains("d_y")
        || compact.contains("d_{u}")
        || compact.contains("d_u")
}

/// Generates topologically repaired LaTeX variants when printed-math models misinterpret
/// cursive integrals (`\oint_{x} d_{x}` -> `\int x \, dx`) on single-stroke integrals.
fn generate_topological_repairs(latex: &str, topo: &StrokeTopology) -> Vec<String> {
    let mut repairs = Vec::new();
    let mut cur = latex.trim().to_string();
    if cur.is_empty() {
        return repairs;
    }

    if topo.leftmost_single_stroke_integral && cur.contains(r"\oint") {
        let fixed = cur.replace(r"\oint", r"\int");
        repairs.push(fixed.clone());
        cur = fixed;
    }

    if topo.integral_inline_baseline && cur.starts_with(r"\int") {
        let compact = cur.replace(' ', "");
        // Pattern 1: `\int_{x} d_{x}` / `\int_{x}d_{x}` / `\int_x d_x` -> `\int x \, dx`
        for var in ["x", "t", "y", "u", "z"] {
            let p1 = format!(r"\int_{{{var}}}d_{{{var}}}");
            let p2 = format!(r"\int_{var}d_{var}");
            let p3 = format!(r"\int_{{{var}}}d_{var}");
            let p4 = format!(r"\int_{var}d_{{{var}}}");
            if compact == p1 || compact == p2 || compact == p3 || compact == p4 {
                repairs.push(format!(r"\int {var} \, d{var}"));
            }
        }

        // Pattern 2: trailing `d_{x}` / `d_x` in an integral with inline baseline -> `dx`
        let mut inline_diff = cur.clone();
        for var in ["x", "t", "y", "u", "z"] {
            inline_diff = inline_diff
                .replace(&format!("d_{{{var}}}"), &format!("d{var}"))
                .replace(&format!("d_{var}"), &format!("d{var}"));
        }
        // Also unwrap a spurious `\int_{expr}` when there is no upper limit `^` and baseline is inline
        if !inline_diff.contains('^') {
            if let Some(rest) = inline_diff.strip_prefix(r"\int_{") {
                if let Some(close) = rest.find('}') {
                    let sub_inner = rest[..close].trim();
                    let after = rest[close + 1..].trim();
                    if !sub_inner.is_empty() && !after.is_empty() {
                        repairs.push(format!(r"\int {sub_inner} \, {after}"));
                    }
                }
            } else if let Some(rest) = inline_diff.strip_prefix(r"\int_") {
                let mut chars = rest.chars();
                if let Some(ch) = chars.next() {
                    let after = chars.as_str().trim();
                    if ch.is_ascii_alphanumeric() && !after.is_empty() {
                        repairs.push(format!(r"\int {ch} \, {after}"));
                    }
                }
            }
        }
        if inline_diff != cur {
            repairs.push(inline_diff);
        }
    }

    if let Some(matrix_fixed) = try_repair_multiline_matrix(&cur, topo) {
        repairs.push(matrix_fixed);
    }

    repairs
}

fn strip_row_delimiters(row: &str, env: &str) -> String {
    let mut s = row.trim();
    loop {
        let before = s;
        s = s.trim();
        match env {
            "vmatrix" => {
                for pat in [r"\left|", r"\right|", "|"] {
                    if let Some(rest) = s.strip_prefix(pat) {
                        s = rest.trim();
                    }
                    if let Some(rest) = s.strip_suffix(pat) {
                        s = rest.trim();
                    }
                }
            }
            "bmatrix" => {
                for pat in [r"\left[", "["] {
                    if let Some(rest) = s.strip_prefix(pat) {
                        s = rest.trim();
                    }
                }
                for pat in [r"\right]", "]"] {
                    if let Some(rest) = s.strip_suffix(pat) {
                        s = rest.trim();
                    }
                }
            }
            "pmatrix" => {
                for pat in [r"\left(", "("] {
                    if let Some(rest) = s.strip_prefix(pat) {
                        s = rest.trim();
                    }
                }
                for pat in [r"\right)", ")"] {
                    if let Some(rest) = s.strip_suffix(pat) {
                        s = rest.trim();
                    }
                }
            }
            _ => {}
        }
        if s == before {
            break;
        }
    }
    s.to_string()
}

fn split_top_level_char(s: &str, sep: char) -> Vec<String> {
    let mut out = Vec::new();
    let mut depth_brace = 0i32;
    let mut depth_paren = 0i32;
    let mut depth_bracket = 0i32;
    let mut start = 0usize;
    let mut escaped = false;
    for (idx, ch) in s.char_indices() {
        if escaped {
            escaped = false;
            continue;
        }
        if ch == '\\' {
            escaped = true;
            continue;
        }
        match ch {
            '{' => depth_brace += 1,
            '}' => depth_brace = (depth_brace - 1).max(0),
            '(' => depth_paren += 1,
            ')' => depth_paren = (depth_paren - 1).max(0),
            '[' => depth_bracket += 1,
            ']' => depth_bracket = (depth_bracket - 1).max(0),
            c if c == sep && depth_brace == 0 && depth_paren == 0 && depth_bracket == 0 => {
                let part = s[start..idx].trim();
                if !part.is_empty() {
                    out.push(part.to_string());
                }
                start = idx + ch.len_utf8();
            }
            _ => {}
        }
    }
    let tail = s[start..].trim();
    if !tail.is_empty() {
        out.push(tail.to_string());
    }
    out
}

/// Splits fused adjacent math atoms such as `y_{1}^{\prime}y_{2}^{\prime}` into
/// `["y_{1}^{\\prime}", "y_{2}^{\\prime}"]` when no explicit separator was emitted.
fn split_adjacent_latex_atoms(s: &str) -> Vec<String> {
    let bytes = s.as_bytes();
    let n = bytes.len();
    let mut out = Vec::new();
    let mut i = 0usize;

    let skip_ws = |idx: &mut usize| {
        while *idx < n && bytes[*idx].is_ascii_whitespace() {
            *idx += 1;
        }
    };

    let consume_group = |idx: &mut usize, open: u8, close: u8| {
        if *idx < n && bytes[*idx] == open {
            let mut depth = 0i32;
            while *idx < n {
                let b = bytes[*idx];
                if b == b'\\' && *idx + 1 < n {
                    *idx += 2;
                    continue;
                }
                if b == open {
                    depth += 1;
                } else if b == close {
                    depth -= 1;
                    if depth == 0 {
                        *idx += 1;
                        break;
                    }
                }
                *idx += 1;
            }
        }
    };

    let consume_atom = |idx: &mut usize| {
        if *idx >= n {
            return;
        }
        if bytes[*idx] == b'\\' {
            *idx += 1;
            while *idx < n && bytes[*idx].is_ascii_alphabetic() {
                *idx += 1;
            }
            while *idx < n && bytes[*idx] == b'{' {
                consume_group(idx, b'{', b'}');
            }
        } else if bytes[*idx] == b'{' {
            consume_group(idx, b'{', b'}');
        } else if bytes[*idx] == b'(' {
            consume_group(idx, b'(', b')');
        } else {
            *idx += 1;
        }
    };

    while i < n {
        skip_ws(&mut i);
        if i >= n {
            break;
        }
        let start = i;
        consume_atom(&mut i);
        loop {
            let mut probe = i;
            skip_ws(&mut probe);
            if probe < n && (bytes[probe] == b'_' || bytes[probe] == b'^') {
                i = probe + 1;
                skip_ws(&mut i);
                consume_atom(&mut i);
            } else {
                break;
            }
        }
        let token = s[start..i].trim();
        if !token.is_empty() {
            out.push(token.to_string());
        }
    }
    out
}

fn try_repair_multiline_matrix(cur: &str, topo: &StrokeTopology) -> Option<String> {
    if cur.contains(r"\begin{") || !cur.contains(r"\\") {
        return None;
    }

    let trimmed = cur.trim();
    let env = if topo.flanking_vertical_bars_multiline
        || trimmed.contains('|')
        || trimmed.contains(r"\left|")
        || trimmed.contains(r"\right|")
    {
        "vmatrix"
    } else if (trimmed.starts_with('[') || trimmed.starts_with(r"\left["))
        && (trimmed.ends_with(']') || trimmed.ends_with(r"\right]"))
    {
        "bmatrix"
    } else if (trimmed.starts_with('(') || trimmed.starts_with(r"\left("))
        && (trimmed.ends_with(')') || trimmed.ends_with(r"\right)"))
    {
        "pmatrix"
    } else {
        return None;
    };

    let stripped = strip_row_delimiters(trimmed, env);
    let raw_rows: Vec<&str> = stripped.split(r"\\").collect();
    if raw_rows.len() < 2 {
        return None;
    }

    let mut parsed_rows: Vec<Vec<String>> = Vec::with_capacity(raw_rows.len());
    for raw in raw_rows {
        let r = strip_row_delimiters(raw, env);
        if r.is_empty() {
            continue;
        }
        let cols = if r.contains('&') {
            split_top_level_char(&r, '&')
        } else {
            let comma_cols = split_top_level_char(&r, ',');
            if comma_cols.len() >= 2 {
                comma_cols
            } else {
                let space_cols = split_top_level_char(&r, ' ');
                if space_cols.len() >= 2 {
                    space_cols
                } else {
                    vec![r]
                }
            }
        };
        if !cols.is_empty() {
            parsed_rows.push(cols);
        }
    }

    if parsed_rows.len() < 2 {
        return None;
    }

    let max_cols = parsed_rows.iter().map(|r| r.len()).max().unwrap_or(1);
    if max_cols >= 2 {
        for row in &mut parsed_rows {
            if row.len() == 1 {
                let atoms = split_adjacent_latex_atoms(&row[0]);
                if atoms.len() == max_cols {
                    *row = atoms;
                }
            }
        }
    }

    let formatted_rows: Vec<String> = parsed_rows
        .into_iter()
        .map(|cols| cols.join(" & "))
        .collect();
    Some(format!(
        r"\begin{{{env}}} {} \end{{{env}}}",
        formatted_rows.join(r" \\ ")
    ))
}

fn score_candidate(cand: &BeamCandidate, topo: &StrokeTopology, is_repaired: bool) -> f64 {
    let latex = cand.latex.trim();
    if latex.is_empty() {
        return -1e6;
    }

    // Base score: neural average log-probability (typically in [-3.0, 0.0])
    let mut score = cand.avg_log_prob;
    if is_repaired {
        // Small prior discount so repairs only win when they genuinely fix topology/syntax
        score -= 0.15;
    }

    // 1. Delimiter balance check
    if !has_balanced_delimiters(latex) {
        score -= 2.5;
    }

    // 2. Real CAS parser syntax verification
    if crate::cas::parser::parse_expression(latex).is_ok() {
        score += 1.25;
    } else {
        score -= 1.25;
    }

    // 3. Topological consistency: `\oint` vs `\int`
    if topo.leftmost_single_stroke_integral && latex.contains(r"\oint") {
        score -= 1.4;
    }

    // 4. Topological consistency: inline integral baseline vs spurious subscripts
    if topo.integral_inline_baseline && latex.contains(r"\int") {
        if contains_spurious_differential_subscript(latex) {
            score -= 1.1;
        }
        if !latex.contains('^') && (latex.contains(r"\int_{") || latex.contains(r"\int_")) {
            score -= 0.75;
        }
        if latex.contains("dx") || latex.contains("dt") || latex.contains("dy") {
            score += 0.45;
        }
    }

    // 5. Topological consistency: determinant / matrix vertical bars `|...|`
    if topo.flanking_vertical_bars_multiline {
        if latex.contains(r"\begin{vmatrix}")
            || latex.contains(r"\begin{bmatrix}")
            || latex.contains(r"\begin{pmatrix}")
            || latex.contains(r"\begin{matrix}")
        {
            score += 1.5;
        } else if latex.starts_with('1') && latex.ends_with('1') && !latex.contains(r"\\") {
            score -= 1.2;
        }
    }

    score
}

/// Separates fused integral differentials (`\int xdx` -> `\int x \, dx`, `tdt` -> `t \, dt`)
/// so the CAS parser always recognizes the differential variable instead of multiplying by `d`.
pub fn normalize_fused_integral_differential(latex: &str) -> String {
    let trimmed = latex.trim();
    if !trimmed.contains(r"\int") && !trimmed.contains(r"\oint") {
        return trimmed.to_string();
    }
    for var in ['x', 't', 'y', 'u', 'z'] {
        let fused = format!("{var}d{var}");
        if let Some(prefix) = trimmed.strip_suffix(&fused) {
            let boundary_ok = prefix.is_empty()
                || prefix.ends_with(|c: char| !c.is_ascii_alphabetic());
            if boundary_ok {
                return format!("{prefix}{var} \\, d{var}");
            }
        }
    }
    trimmed.to_string()
}

/// Reranks ONNX Beam Search hypotheses using CAS parser validation and stroke topology.
pub fn rerank_beam_candidates(
    candidates: &[BeamCandidate],
    strokes: &[Vec<(f32, f32)>],
) -> RerankResult {
    if candidates.is_empty() {
        return RerankResult {
            best_latex: String::new(),
            confidence: 0.0,
            alternatives: Vec::new(),
        };
    }

    let topo = analyze_stroke_topology(strokes);
    let mut pool: Vec<(BeamCandidate, bool)> = Vec::with_capacity(candidates.len() * 2);
    let mut seen: HashSet<String> = HashSet::new();

    for c in candidates {
        let trimmed = normalize_fused_integral_differential(&c.latex);
        if !trimmed.is_empty() && seen.insert(trimmed.clone()) {
            pool.push((
                BeamCandidate {
                    latex: trimmed.clone(),
                    avg_log_prob: c.avg_log_prob,
                    confidence: c.confidence,
                },
                false,
            ));
        }
        for rep in generate_topological_repairs(&trimmed, &topo) {
            if !rep.is_empty() && seen.insert(rep.clone()) {
                pool.push((
                    BeamCandidate {
                        latex: rep,
                        avg_log_prob: c.avg_log_prob,
                        confidence: c.confidence,
                    },
                    true,
                ));
            }
        }
    }

    if pool.is_empty() {
        return RerankResult {
            best_latex: String::new(),
            confidence: 0.0,
            alternatives: Vec::new(),
        };
    }

    let mut scored: Vec<(f64, BeamCandidate)> = pool
        .into_iter()
        .map(|(c, is_rep)| {
            let s = score_candidate(&c, &topo, is_rep);
            (s, c)
        })
        .collect();
    scored.sort_by(|a, b| b.0.total_cmp(&a.0));

    let best = scored[0].1.clone();
    let alternatives: Vec<String> = scored
        .iter()
        .skip(1)
        .take(3)
        .map(|(_, c)| c.latex.clone())
        .collect();

    RerankResult {
        best_latex: best.latex,
        confidence: best.confidence,
        alternatives,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn integral_x_dx_strokes() -> Vec<Vec<(f32, f32)>> {
        vec![
            // Single tall looped `\int` stroke (x: 10..26, y: 0..160)
            vec![
                (24.0, 20.0),
                (18.0, 0.0),
                (14.0, 40.0),
                (14.0, 120.0),
                (12.0, 160.0),
                (18.0, 145.0),
            ],
            // `x` on main baseline (y: 95..135)
            vec![(40.0, 95.0), (65.0, 135.0)],
            vec![(65.0, 95.0), (40.0, 135.0)],
            // `d` on main baseline (y: 65..135)
            vec![
                (95.0, 105.0),
                (80.0, 118.0),
                (95.0, 134.0),
                (102.0, 65.0),
                (104.0, 135.0),
            ],
            // `x` on main baseline (y: 96..136)
            vec![(118.0, 96.0), (140.0, 136.0)],
        ]
    }

    #[test]
    fn reranker_fixes_spurious_oint_subscript_on_single_stroke_integral() {
        let strokes = integral_x_dx_strokes();
        let beams = vec![BeamCandidate {
            latex: r"\oint_{x} d_{x}".to_string(),
            avg_log_prob: -0.25,
            confidence: 0.78,
        }];
        let res = rerank_beam_candidates(&beams, &strokes);
        assert_eq!(res.best_latex, r"\int x \, dx");
    }

    #[test]
    fn reranker_prefers_cas_valid_beam_over_broken_syntax() {
        let strokes = vec![vec![(0.0, 20.0), (40.0, 60.0)]];
        let beams = vec![
            BeamCandidate {
                latex: r"\frac{x + 1}{".to_string(),
                avg_log_prob: -0.10,
                confidence: 0.90,
            },
            BeamCandidate {
                latex: r"\frac{x + 1}{2}".to_string(),
                avg_log_prob: -0.22,
                confidence: 0.80,
            },
        ];
        let res = rerank_beam_candidates(&beams, &strokes);
        assert_eq!(res.best_latex, r"\frac{x + 1}{2}");
    }

    #[test]
    fn reranker_prefers_vmatrix_when_flanking_bars_enclose_multiple_rows() {
        let strokes = vec![
            // Left vertical bar
            vec![(10.0, 0.0), (10.0, 200.0)],
            // Row 1
            vec![(40.0, 20.0), (60.0, 50.0)],
            vec![(90.0, 20.0), (110.0, 50.0)],
            // Row 2
            vec![(40.0, 120.0), (60.0, 150.0)],
            vec![(90.0, 120.0), (110.0, 150.0)],
            // Right vertical bar
            vec![(150.0, 0.0), (150.0, 200.0)],
        ];
        let beams = vec![
            BeamCandidate {
                latex: "1 2 3 4 5 1".to_string(),
                avg_log_prob: -0.15,
                confidence: 0.86,
            },
            BeamCandidate {
                latex: r"\begin{vmatrix} 2 & 3 \\ 4 & 5 \end{vmatrix}".to_string(),
                avg_log_prob: -0.35,
                confidence: 0.70,
            },
        ];
        let res = rerank_beam_candidates(&beams, &strokes);
        assert_eq!(
            res.best_latex,
            r"\begin{vmatrix} 2 & 3 \\ 4 & 5 \end{vmatrix}"
        );
    }

    #[test]
    fn normalizes_fused_integral_differentials_xdx_and_tdt() {
        assert_eq!(
            normalize_fused_integral_differential(r"\int xdx"),
            r"\int x \, dx"
        );
        assert_eq!(
            normalize_fused_integral_differential(r"\int_{-1}^{1} \frac{1}{(t^2+1)^{3/2}} tdt"),
            r"\int_{-1}^{1} \frac{1}{(t^2+1)^{3/2}} t \, dt"
        );
    }

    #[test]
    fn reranker_repairs_broken_wronskian_vmatrix_with_bars_and_fused_row() {
        let strokes = vec![
            // Left vertical bar
            vec![(10.0, 0.0), (10.0, 200.0)],
            // Row 1
            vec![(40.0, 20.0), (60.0, 50.0)],
            vec![(90.0, 20.0), (110.0, 50.0)],
            // Row 2
            vec![(40.0, 120.0), (60.0, 150.0)],
            vec![(90.0, 120.0), (110.0, 150.0)],
            // Right vertical bar
            vec![(150.0, 0.0), (150.0, 200.0)],
        ];
        let beams = vec![BeamCandidate {
            latex: r"|y_{1},y_{2}|\\ y_{1}^{\prime}y_{2}^{\prime}".to_string(),
            avg_log_prob: -0.20,
            confidence: 0.82,
        }];
        let res = rerank_beam_candidates(&beams, &strokes);
        assert_eq!(
            res.best_latex,
            r"\begin{vmatrix} y_{1} & y_{2} \\ y_{1}^{\prime} & y_{2}^{\prime} \end{vmatrix}"
        );
    }

    #[test]
    fn reranker_repairs_broken_pmatrix_and_bmatrix() {
        let beams_p = vec![BeamCandidate {
            latex: r"\left( a, b \\ c, d \right)".to_string(),
            avg_log_prob: -0.20,
            confidence: 0.82,
        }];
        let res_p = rerank_beam_candidates(&beams_p, &[]);
        assert_eq!(
            res_p.best_latex,
            r"\begin{pmatrix} a & b \\ c & d \end{pmatrix}"
        );

        let beams_b = vec![BeamCandidate {
            latex: r"[1, 2 \\ 3, 4]".to_string(),
            avg_log_prob: -0.20,
            confidence: 0.82,
        }];
        let res_b = rerank_beam_candidates(&beams_b, &[]);
        assert_eq!(
            res_b.best_latex,
            r"\begin{bmatrix} 1 & 2 \\ 3 & 4 \end{bmatrix}"
        );
    }
}
