use std::f32::consts::PI;

use super::onnx_backend::HwrOutput;

#[derive(Debug, Clone, Copy)]
struct BBox {
    min_x: f32,
    min_y: f32,
    max_x: f32,
    max_y: f32,
}

impl BBox {
    fn width(&self) -> f32 {
        (self.max_x - self.min_x).max(1.0)
    }
    fn height(&self) -> f32 {
        (self.max_y - self.min_y).max(1.0)
    }
    fn cx(&self) -> f32 {
        0.5 * (self.min_x + self.max_x)
    }
    fn cy(&self) -> f32 {
        0.5 * (self.min_y + self.max_y)
    }
    fn union(&self, other: &BBox) -> BBox {
        BBox {
            min_x: self.min_x.min(other.min_x),
            min_y: self.min_y.min(other.min_y),
            max_x: self.max_x.max(other.max_x),
            max_y: self.max_y.max(other.max_y),
        }
    }
    fn contains_center(&self, other: &BBox) -> bool {
        let cx = other.cx();
        let cy = other.cy();
        cx >= self.min_x && cx <= self.max_x && cy >= self.min_y && cy <= self.max_y
    }
}

#[derive(Debug, Clone)]
struct StrokeFeatures {
    points: Vec<(f32, f32)>,
    bbox: BBox,
    is_dot: bool,
    is_horizontal_bar: bool,
    is_vertical_bar: bool,
    is_closed_loop: bool,
    corner_count: usize,
}

#[derive(Debug, Clone)]
struct GlyphCandidate {
    bbox: BBox,
    symbol: String,
    is_degree_loop: bool,
    is_fraction_bar: bool,
    is_radical: bool,
}

/// Tier-A pure-Rust online stroke + spatial math recognizer (zero C++ deps, cross-platform).
pub fn recognize_strokes(raw_strokes: &[Vec<(f32, f32)>]) -> HwrOutput {
    let features: Vec<StrokeFeatures> = raw_strokes
        .iter()
        .filter(|s| !s.is_empty())
        .map(|s| extract_features(s))
        .collect();

    if features.is_empty() {
        return HwrOutput {
            latex: String::new(),
            confidence: 0.0,
            detected_degrees: false,
            detected_geometry: None,
            engine: "rust_stroke_tier_a".to_string(),
            alternatives: Vec::new(),
            error: None,
        };
    }

    // Detect closed geometric triangle in the selection
    let detected_geometry = features
        .iter()
        .find(|f| f.is_closed_loop && f.corner_count == 3 && f.bbox.width() > 35.0 && f.bbox.height() > 35.0)
        .map(|_| "triangle".to_string());

    // Filter out large geometric shapes before symbol parsing if smaller math glyphs exist
    let math_indices: Vec<usize> = if detected_geometry.is_some() && features.len() > 1 {
        features
            .iter()
            .enumerate()
            .filter(|(_, f)| !(f.is_closed_loop && f.corner_count == 3 && f.bbox.width() > 45.0))
            .map(|(i, _)| i)
            .collect()
    } else {
        (0..features.len()).collect()
    };

    let median_h = compute_median_height(&features, &math_indices);
    let candidates = build_glyph_candidates(&features, &math_indices, median_h);

    let (latex, detected_degrees) = assemble_spatial_latex(&candidates, median_h);
    let confidence = if latex.is_empty() { 0.15 } else { 0.72 };

    HwrOutput {
        latex,
        confidence,
        detected_degrees,
        detected_geometry,
        engine: "rust_stroke_tier_a".to_string(),
        alternatives: Vec::new(),
        error: None,
    }
}

fn extract_features(pts: &[(f32, f32)]) -> StrokeFeatures {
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
    let bbox = BBox {
        min_x,
        min_y,
        max_x,
        max_y,
    };

    let mut length = 0.0_f32;
    for w in pts.windows(2) {
        let dx = w[1].0 - w[0].0;
        let dy = w[1].1 - w[0].1;
        length += (dx * dx + dy * dy).sqrt();
    }

    let first = pts[0];
    let last = pts[pts.len() - 1];
    let end_dist = ((last.0 - first.0).powi(2) + (last.1 - first.1).powi(2)).sqrt();
    let diag = (bbox.width().powi(2) + bbox.height().powi(2)).sqrt().max(1.0);
    let closed_ratio = end_dist / diag;

    let is_dot = bbox.width() < 10.0 && bbox.height() < 10.0 && length < 22.0;
    let is_horizontal_bar =
        !is_dot && bbox.width() > bbox.height() * 2.3 && end_dist > bbox.width() * 0.65;
    let is_vertical_bar =
        !is_dot && bbox.height() > bbox.width() * 2.2 && end_dist > bbox.height() * 0.65;
    let is_closed_loop = !is_dot && closed_ratio < 0.36 && length > diag * 1.8;

    let corner_count = count_sharp_corners(pts);

    StrokeFeatures {
        points: pts.to_vec(),
        bbox,
        is_dot,
        is_horizontal_bar,
        is_vertical_bar,
        is_closed_loop,
        corner_count,
    }
}

fn count_sharp_corners(pts: &[(f32, f32)]) -> usize {
    if pts.len() < 5 {
        return 0;
    }
    let step = (pts.len() / 16).max(1);
    let sampled: Vec<(f32, f32)> = pts.iter().step_by(step).copied().collect();
    if sampled.len() < 4 {
        return 0;
    }
    let mut corners = 0;
    for i in 1..sampled.len() - 1 {
        let v1 = (sampled[i].0 - sampled[i - 1].0, sampled[i].1 - sampled[i - 1].1);
        let v2 = (sampled[i + 1].0 - sampled[i].0, sampled[i + 1].1 - sampled[i].1);
        let n1 = (v1.0 * v1.0 + v1.1 * v1.1).sqrt();
        let n2 = (v2.0 * v2.0 + v2.1 * v2.1).sqrt();
        if n1 > 2.0 && n2 > 2.0 {
            let cos_a = ((v1.0 * v2.0 + v1.1 * v2.1) / (n1 * n2)).clamp(-1.0, 1.0);
            let angle = cos_a.acos();
            if angle > 0.72 && angle < PI - 0.15 {
                corners += 1;
            }
        }
    }
    corners
}

fn compute_median_height(features: &[StrokeFeatures], indices: &[usize]) -> f32 {
    let mut heights: Vec<f32> = indices
        .iter()
        .map(|&i| features[i].bbox.height())
        .filter(|&h| h >= 8.0)
        .collect();
    if heights.is_empty() {
        return 32.0;
    }
    heights.sort_by(|a, b| a.partial_cmp(b).unwrap_or(std::cmp::Ordering::Equal));
    heights[heights.len() / 2].max(16.0)
}

fn build_glyph_candidates(
    features: &[StrokeFeatures],
    indices: &[usize],
    median_h: f32,
) -> Vec<GlyphCandidate> {
    let mut used = vec![false; features.len()];
    let mut candidates = Vec::new();

    // Sort indices left-to-right
    let mut ordered = indices.to_vec();
    ordered.sort_by(|&a, &b| {
        features[a]
            .bbox
            .min_x
            .partial_cmp(&features[b].bbox.min_x)
            .unwrap_or(std::cmp::Ordering::Equal)
    });

    for idx_pos in 0..ordered.len() {
        let i = ordered[idx_pos];
        if used[i] {
            continue;
        }
        let fi = &features[i];

        // Check for 2-stroke glyphs (`=`, `+`, `x`, `\pi`, `4`, `5`)
        let mut partner: Option<(usize, &str)> = None;
        for &j in ordered.iter().skip(idx_pos + 1) {
            if used[j] {
                continue;
            }
            let fj = &features[j];
            if fj.bbox.min_x > fi.bbox.max_x + median_h * 0.45 {
                break;
            }
            if let Some(sym) = match_two_stroke_pair(fi, fj, median_h) {
                partner = Some((j, sym));
                break;
            }
        }

        if let Some((j, sym)) = partner {
            used[i] = true;
            used[j] = true;
            candidates.push(GlyphCandidate {
                bbox: fi.bbox.union(&features[j].bbox),
                symbol: sym.to_string(),
                is_degree_loop: false,
                is_fraction_bar: false,
                is_radical: false,
            });
            continue;
        }

        used[i] = true;
        candidates.push(classify_single_stroke(fi, median_h));
    }

    candidates.sort_by(|a, b| {
        a.bbox
            .min_x
            .partial_cmp(&b.bbox.min_x)
            .unwrap_or(std::cmp::Ordering::Equal)
    });
    candidates
}

fn match_two_stroke_pair(a: &StrokeFeatures, b: &StrokeFeatures, median_h: f32) -> Option<&'static str> {
    let x_overlap = (a.bbox.max_x.min(b.bbox.max_x) - a.bbox.min_x.max(b.bbox.min_x))
        / a.bbox.width().min(b.bbox.width()).max(1.0);
    let y_overlap = (a.bbox.max_y.min(b.bbox.max_y) - a.bbox.min_y.max(b.bbox.min_y))
        / a.bbox.height().min(b.bbox.height()).max(1.0);

    // `=` : two stacked horizontal bars with strong X overlap and small vertical gap
    if a.is_horizontal_bar
        && b.is_horizontal_bar
        && x_overlap > 0.45
        && (a.bbox.cy() - b.bbox.cy()).abs() < median_h * 0.9
    {
        return Some("=");
    }

    // `+` : one horizontal bar and one vertical bar intersecting
    if (a.is_horizontal_bar && b.is_vertical_bar) || (a.is_vertical_bar && b.is_horizontal_bar) {
        let (h, v) = if a.is_horizontal_bar { (a, b) } else { (b, a) };
        let pad = (median_h * 0.15).max(4.0);
        if v.bbox.cx() >= h.bbox.min_x - pad
            && v.bbox.cx() <= h.bbox.max_x + pad
            && h.bbox.cy() >= v.bbox.min_y - pad
            && h.bbox.cy() <= v.bbox.max_y + pad
        {
            return Some("+");
        }
    }

    // `x` : two crossing diagonal strokes
    if !a.is_horizontal_bar
        && !a.is_vertical_bar
        && !b.is_horizontal_bar
        && !b.is_vertical_bar
        && !a.is_closed_loop
        && !b.is_closed_loop
        && x_overlap > 0.3
        && y_overlap > 0.3
        && strokes_cross_opposite_diagonals(a, b)
    {
        return Some("x");
    }

    None
}

fn strokes_cross_opposite_diagonals(a: &StrokeFeatures, b: &StrokeFeatures) -> bool {
    let da = (
        a.points.last().unwrap().0 - a.points[0].0,
        a.points.last().unwrap().1 - a.points[0].1,
    );
    let db = (
        b.points.last().unwrap().0 - b.points[0].0,
        b.points.last().unwrap().1 - b.points[0].1,
    );
    (da.0 * da.1) * (db.0 * db.1) < 0.0
}

fn classify_single_stroke(f: &StrokeFeatures, median_h: f32) -> GlyphCandidate {
    if f.is_dot {
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: ".".to_string(),
            is_degree_loop: false,
            is_fraction_bar: false,
            is_radical: false,
        };
    }

    if f.is_horizontal_bar {
        let is_frac = f.bbox.width() > median_h * 1.35;
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: "-".to_string(),
            is_degree_loop: false,
            is_fraction_bar: is_frac,
            is_radical: false,
        };
    }

    if f.is_vertical_bar {
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: "1".to_string(),
            is_degree_loop: false,
            is_fraction_bar: false,
            is_radical: false,
        };
    }

    // Small closed circular loop -> likely `°` (evaluated spatially against neighbor) or `0`
    if f.is_closed_loop {
        let small = f.bbox.height() < median_h * 0.58 && f.bbox.width() < median_h * 0.58;
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: if small { "°".to_string() } else { "0".to_string() },
            is_degree_loop: small,
            is_fraction_bar: false,
            is_radical: false,
        };
    }

    // Check integral sign: tall slender S-curve
    if f.bbox.height() > median_h * 1.45 && f.bbox.width() < f.bbox.height() * 0.5 {
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: r"\int".to_string(),
            is_degree_loop: false,
            is_fraction_bar: false,
            is_radical: false,
        };
    }

    // Check square root radical: wide top horizontal tail + left V notch
    if is_radical_shape(f) {
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: r"\sqrt".to_string(),
            is_degree_loop: false,
            is_fraction_bar: false,
            is_radical: true,
        };
    }

    // Fallback single-stroke symbol classification by geometry
    let first = f.points[0];
    let last = f.points[f.points.len() - 1];
    let aspect = f.bbox.width() / f.bbox.height();
    let mid_x = f.bbox.cx();

    // Parentheses
    if aspect < 0.52 {
        let mid_pt = f.points[f.points.len() / 2];
        if mid_pt.0 < first.0 && mid_pt.0 < last.0 {
            return GlyphCandidate {
                bbox: f.bbox,
                symbol: "(".to_string(),
                is_degree_loop: false,
                is_fraction_bar: false,
                is_radical: false,
            };
        }
        if mid_pt.0 > first.0 && mid_pt.0 > last.0 {
            return GlyphCandidate {
                bbox: f.bbox,
                symbol: ")".to_string(),
                is_degree_loop: false,
                is_fraction_bar: false,
                is_radical: false,
            };
        }
    }

    // '2' tends to start top-left, curve right, end bottom-right with a horizontal base
    if first.1 < f.bbox.cy() && last.1 > f.bbox.cy() && last.0 > mid_x && f.corner_count >= 1 {
        return GlyphCandidate {
            bbox: f.bbox,
            symbol: "2".to_string(),
            is_degree_loop: false,
            is_fraction_bar: false,
            is_radical: false,
        };
    }

    // Default fallback variable
    GlyphCandidate {
        bbox: f.bbox,
        symbol: "x".to_string(),
        is_degree_loop: false,
        is_fraction_bar: false,
        is_radical: false,
    }
}

fn is_radical_shape(f: &StrokeFeatures) -> bool {
    if f.points.len() < 4 || f.bbox.width() <= f.bbox.height() * 0.9 {
        return false;
    }
    let last = f.points[f.points.len() - 1];
    let first = f.points[0];
    // Starts mid-left, drops to bottom-left, rises to top-middle, finishes top-right
    first.0 < f.bbox.cx() && last.0 > f.bbox.max_x - f.bbox.width() * 0.15 && last.1 < f.bbox.cy()
}

fn assemble_spatial_latex(candidates: &[GlyphCandidate], median_h: f32) -> (String, bool) {
    if candidates.is_empty() {
        return (String::new(), false);
    }

    let mut consumed = vec![false; candidates.len()];
    let mut detected_degrees = false;
    let mut pieces: Vec<(f32, String)> = Vec::new();

    // 1. Handle wide fraction bars
    for (idx, cand) in candidates.iter().enumerate() {
        if consumed[idx] || !cand.is_fraction_bar {
            continue;
        }
        let mut above = Vec::new();
        let mut below = Vec::new();
        for (j, other) in candidates.iter().enumerate() {
            if j == idx || consumed[j] {
                continue;
            }
            let cx = other.bbox.cx();
            if cx >= cand.bbox.min_x - 8.0 && cx <= cand.bbox.max_x + 8.0 {
                if other.bbox.max_y <= cand.bbox.cy() + 4.0 {
                    above.push(j);
                } else if other.bbox.min_y >= cand.bbox.cy() - 4.0 {
                    below.push(j);
                }
            }
        }
        if !above.is_empty() && !below.is_empty() {
            consumed[idx] = true;
            for &a in &above {
                consumed[a] = true;
            }
            for &b in &below {
                consumed[b] = true;
            }
            let num_cands: Vec<GlyphCandidate> = above.iter().map(|&i| candidates[i].clone()).collect();
            let den_cands: Vec<GlyphCandidate> = below.iter().map(|&i| candidates[i].clone()).collect();
            let (num_tex, d1) = assemble_spatial_latex(&num_cands, median_h);
            let (den_tex, d2) = assemble_spatial_latex(&den_cands, median_h);
            detected_degrees |= d1 || d2;
            pieces.push((cand.bbox.min_x, format!(r"\frac{{{num_tex}}}{{{den_tex}}}")));
        }
    }

    // 2. Handle radical enclosures
    for (idx, cand) in candidates.iter().enumerate() {
        if consumed[idx] || !cand.is_radical {
            continue;
        }
        let mut inner = Vec::new();
        for (j, other) in candidates.iter().enumerate() {
            if j == idx || consumed[j] {
                continue;
            }
            if cand.bbox.contains_center(&other.bbox) {
                inner.push(j);
            }
        }
        consumed[idx] = true;
        for &i_in in &inner {
            consumed[i_in] = true;
        }
        let inner_cands: Vec<GlyphCandidate> = inner.iter().map(|&i| candidates[i].clone()).collect();
        let (inner_tex, d_in) = assemble_spatial_latex(&inner_cands, median_h);
        detected_degrees |= d_in;
        pieces.push((cand.bbox.min_x, format!(r"\sqrt{{{inner_tex}}}")));
    }

    // 3. Emit remaining linear glyphs with superscript & degree detection
    let mut prev_bbox: Option<BBox> = None;
    for (idx, cand) in candidates.iter().enumerate() {
        if consumed[idx] {
            continue;
        }
        let is_upper_right = prev_bbox.is_some_and(|pb| {
            cand.bbox.cy() < pb.min_y + pb.height() * 0.42
                && cand.bbox.height() < pb.height() * 0.65
        });

        if cand.is_degree_loop && (is_upper_right || prev_bbox.is_some()) {
            detected_degrees = true;
            pieces.push((cand.bbox.min_x, r"^\circ".to_string()));
        } else if is_upper_right && cand.symbol != "=" && cand.symbol != "+" && cand.symbol != "-" {
            pieces.push((cand.bbox.min_x, format!("^{{{}}}", cand.symbol)));
        } else {
            pieces.push((cand.bbox.min_x, cand.symbol.clone()));
            prev_bbox = Some(cand.bbox);
        }
    }

    pieces.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));
    let tokens: Vec<String> = pieces.into_iter().map(|(_, t)| t).collect();
    let mut out = String::new();
    for (idx, tok) in tokens.iter().enumerate() {
        if tok == "." {
            let prev_digit = idx > 0 && tokens[idx - 1].chars().all(|c| c.is_ascii_digit());
            let next_digit = idx + 1 < tokens.len() && tokens[idx + 1].chars().all(|c| c.is_ascii_digit());
            if !prev_digit || !next_digit {
                continue;
            }
        }
        if tok == "=" || tok == "+" || tok == "-" {
            out.push(' ');
            out.push_str(tok);
            out.push(' ');
        } else {
            out.push_str(tok);
        }
    }
    let cleaned = out.split_whitespace().collect::<Vec<_>>().join(" ");
    (cleaned, detected_degrees)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn closed_circle(cx: f32, cy: f32, r: f32) -> Vec<(f32, f32)> {
        (0..=20)
            .map(|i| {
                let a = (i as f32) * 2.0 * PI / 20.0;
                (cx + r * a.cos(), cy + r * a.sin())
            })
            .collect()
    }

    #[test]
    fn test_recognize_plus_and_equals() {
        let strokes = vec![
            // '1'
            vec![(10.0, 20.0), (10.0, 60.0)],
            // '+'
            vec![(30.0, 40.0), (50.0, 40.0)],
            vec![(40.0, 28.0), (40.0, 52.0)],
            // '1'
            vec![(70.0, 20.0), (70.0, 60.0)],
            // '='
            vec![(90.0, 35.0), (115.0, 35.0)],
            vec![(90.0, 48.0), (115.0, 48.0)],
        ];
        let out = recognize_strokes(&strokes);
        assert!(out.latex.contains("1 + 1 ="), "got {}", out.latex);
        assert!(!out.detected_degrees);
    }

    #[test]
    fn test_recognize_degree_symbol_on_upper_right() {
        let strokes = vec![
            // Digit '1'
            vec![(20.0, 30.0), (20.0, 80.0)],
            // Digit '0'
            closed_circle(42.0, 55.0, 22.0),
            // Small degree circle in upper-right
            closed_circle(70.0, 30.0, 5.5),
        ];
        let out = recognize_strokes(&strokes);
        assert!(out.detected_degrees, "expected degree detection, got {:?}", out);
        assert!(out.latex.contains(r"^\circ"), "got {}", out.latex);
    }

    #[test]
    fn test_recognize_fraction_bar() {
        let strokes = vec![
            // Numerator '1' above bar
            vec![(50.0, 10.0), (50.0, 35.0)],
            // Wide horizontal fraction bar
            vec![(20.0, 48.0), (85.0, 48.0)],
            // Denominator '0' below bar
            closed_circle(50.0, 72.0, 14.0),
        ];
        let out = recognize_strokes(&strokes);
        assert!(out.latex.contains(r"\frac{1}{0}"), "got {}", out.latex);
    }
}
