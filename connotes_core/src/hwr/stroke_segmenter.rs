use std::f32::consts::PI;

use rstar::{RTree, RTreeObject, AABB};
use serde::{Deserialize, Serialize};

use super::zinnia_sys;

/// Axis-aligned bounding box for strokes and segmented symbols.
#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
pub struct BBox {
    pub min_x: f32,
    pub min_y: f32,
    pub max_x: f32,
    pub max_y: f32,
}

impl BBox {
    pub fn from_points(pts: &[(f32, f32)]) -> Self {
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
        if !min_x.is_finite() {
            return Self {
                min_x: 0.0,
                min_y: 0.0,
                max_x: 1.0,
                max_y: 1.0,
            };
        }
        Self {
            min_x,
            min_y,
            max_x,
            max_y,
        }
    }

    pub fn width(&self) -> f32 {
        (self.max_x - self.min_x).max(1.0)
    }

    pub fn height(&self) -> f32 {
        (self.max_y - self.min_y).max(1.0)
    }

    pub fn cx(&self) -> f32 {
        0.5 * (self.min_x + self.max_x)
    }

    pub fn cy(&self) -> f32 {
        0.5 * (self.min_y + self.max_y)
    }

    pub fn union(&self, other: &BBox) -> BBox {
        BBox {
            min_x: self.min_x.min(other.min_x),
            min_y: self.min_y.min(other.min_y),
            max_x: self.max_x.max(other.max_x),
            max_y: self.max_y.max(other.max_y),
        }
    }

    pub fn expanded(&self, pad_x: f32, pad_y: f32) -> BBox {
        BBox {
            min_x: self.min_x - pad_x,
            min_y: self.min_y - pad_y,
            max_x: self.max_x + pad_x,
            max_y: self.max_y + pad_y,
        }
    }

    pub fn x_overlap_ratio(&self, other: &BBox) -> f32 {
        let overlap = (self.max_x.min(other.max_x) - self.min_x.max(other.min_x)).max(0.0);
        let min_w = self.width().min(other.width()).max(1.0);
        overlap / min_w
    }

    pub fn y_overlap_ratio(&self, other: &BBox) -> f32 {
        let overlap = (self.max_y.min(other.max_y) - self.min_y.max(other.min_y)).max(0.0);
        let min_h = self.height().min(other.height()).max(1.0);
        overlap / min_h
    }

    pub fn intersects(&self, other: &BBox) -> bool {
        self.min_x <= other.max_x
            && self.max_x >= other.min_x
            && self.min_y <= other.max_y
            && self.max_y >= other.min_y
    }

    pub fn contains_center(&self, other: &BBox) -> bool {
        let cx = other.cx();
        let cy = other.cy();
        cx >= self.min_x && cx <= self.max_x && cy >= self.min_y && cy <= self.max_y
    }

    pub fn to_aabb(&self) -> AABB<[f32; 2]> {
        AABB::from_corners([self.min_x, self.min_y], [self.max_x, self.max_y])
    }
}

/// Semantic class of a segmented symbol used by the DRACULAE 2D parser.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SymbolClass {
    Digit,
    Letter,
    Operator,
    Relation,
    FractionBar,
    Radical,
    BigOp,
    OpenDelim,
    CloseDelim,
    Dot,
    Degree,
}

/// A segmented symbol group with its original stroke indices and top-K candidates.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SegmentedSymbol {
    pub symbol: String,
    pub class: SymbolClass,
    pub bbox: BBox,
    pub stroke_ids: Vec<usize>,
    pub confidence: f32,
    pub top_k: Vec<(String, f32)>,
}

/// Pre-extracted geometric descriptors for a single raw stroke.
#[derive(Debug, Clone)]
pub struct StrokeDescriptor {
    pub stroke_id: usize,
    pub points: Vec<(f32, f32)>,
    pub bbox: BBox,
    pub path_len: f32,
    pub is_dot: bool,
    pub is_horizontal_bar: bool,
    pub is_vertical_bar: bool,
    pub is_closed_loop: bool,
    pub is_radical_check: bool,
    pub corner_count: usize,
}

#[derive(Debug, Clone, Copy)]
struct IndexedStroke {
    idx: usize,
    bbox: BBox,
}

impl RTreeObject for IndexedStroke {
    type Envelope = AABB<[f32; 2]>;

    fn envelope(&self) -> Self::Envelope {
        self.bbox.to_aabb()
    }
}

/// Extracts geometric primitives from raw strokes.
pub fn extract_descriptors(raw_strokes: &[Vec<(f32, f32)>]) -> Vec<StrokeDescriptor> {
    raw_strokes
        .iter()
        .enumerate()
        .filter(|(_, pts)| !pts.is_empty())
        .map(|(stroke_id, pts)| {
            let bbox = BBox::from_points(pts);
            let w = bbox.width();
            let h = bbox.height();
            let mut path_len = 0.0f32;
            for pair in pts.windows(2) {
                path_len += (pair[1].0 - pair[0].0).hypot(pair[1].1 - pair[0].1);
            }
            let first = pts[0];
            let last = *pts.last().unwrap_or(&first);
            let end_dist = (last.0 - first.0).hypot(last.1 - first.1);
            let diag = w.hypot(h).max(1.0);

            let is_dot = w < 10.0 && h < 10.0 && path_len < 24.0;
            let is_horizontal_bar = !is_dot && w >= 12.0 && (w / h) >= 2.6;
            let is_vertical_bar = !is_dot && h >= 14.0 && (h / w) >= 2.5;
            let is_closed_loop = !is_dot && pts.len() >= 6 && end_dist < diag * 0.38 && path_len > diag * 1.8;
            let corner_count = count_sharp_corners(pts);
            let is_radical_check = detect_radical_stroke(pts, &bbox, is_dot, is_horizontal_bar);

            StrokeDescriptor {
                stroke_id,
                points: pts.clone(),
                bbox,
                path_len,
                is_dot,
                is_horizontal_bar,
                is_vertical_bar,
                is_closed_loop,
                is_radical_check,
                corner_count,
            }
        })
        .collect()
}

/// Computes median stroke height (ignoring dots and thin horizontal bars) for scale invariance.
pub fn compute_median_height(descs: &[StrokeDescriptor]) -> f32 {
    let mut heights: Vec<f32> = descs
        .iter()
        .filter(|d| !d.is_dot && !d.is_horizontal_bar)
        .map(|d| d.bbox.height())
        .collect();
    if heights.is_empty() {
        heights = descs.iter().map(|d| d.bbox.height()).collect();
    }
    if heights.is_empty() {
        return 36.0;
    }
    heights.sort_by(|a, b| a.total_cmp(b));
    heights[heights.len() / 2].max(16.0)
}

/// Segments raw strokes into classified symbols using R-Tree spatial queries.
/// Supports delayed strokes (e.g. returning later to complete `=`, cross `t`, dot `i`, or cap `\sqrt`).
pub fn segment_and_classify(raw_strokes: &[Vec<(f32, f32)>]) -> (Vec<SegmentedSymbol>, f32) {
    let descs = extract_descriptors(raw_strokes);
    if descs.is_empty() {
        return (Vec::new(), 36.0);
    }

    let median_h = compute_median_height(&descs);
    let tree: RTree<IndexedStroke> = RTree::bulk_load(
        descs
            .iter()
            .enumerate()
            .map(|(idx, d)| IndexedStroke { idx, bbox: d.bbox })
            .collect(),
    );

    // Union-Find over descriptor indices to group spatially related strokes regardless of time order.
    let n = descs.len();
    let mut parent: Vec<usize> = (0..n).collect();

    fn find(parent: &mut [usize], mut x: usize) -> usize {
        while parent[x] != x {
            parent[x] = parent[parent[x]];
            x = parent[x];
        }
        x
    }

    fn union(parent: &mut [usize], a: usize, b: usize) {
        let ra = find(parent, a);
        let rb = find(parent, b);
        if ra != rb {
            parent[rb] = ra;
        }
    }

    let search_pad_x = (median_h * 0.45).max(12.0);
    let search_pad_y = (median_h * 0.65).max(16.0);

    for i in 0..n {
        let a = &descs[i];
        let query_box = a.bbox.expanded(search_pad_x, search_pad_y).to_aabb();
        for neighbor in tree.locate_in_envelope_intersecting(&query_box) {
            let j = neighbor.idx;
            if j <= i {
                continue;
            }
            let b = &descs[j];

            if should_merge_strokes(a, b, median_h) {
                union(&mut parent, i, j);
            }
        }
    }

    // Collect connected components
    let mut groups: std::collections::BTreeMap<usize, Vec<usize>> = std::collections::BTreeMap::new();
    for i in 0..n {
        let root = find(&mut parent, i);
        groups.entry(root).or_default().push(i);
    }

    // Build SegmentedSymbol for each cluster
    let mut symbols: Vec<SegmentedSymbol> = Vec::with_capacity(groups.len());
    for indices in groups.values() {
        let mut bbox = descs[indices[0]].bbox;
        let mut stroke_ids = Vec::with_capacity(indices.len());
        for &idx in indices {
            bbox = bbox.union(&descs[idx].bbox);
            stroke_ids.push(descs[idx].stroke_id);
        }
        stroke_ids.sort_unstable();

        let sym = classify_group(&descs, indices, bbox, stroke_ids, median_h);
        symbols.push(sym);
    }

    // Post-pass: upgrade long horizontal `-` into `FractionBar` when symbols exist above AND below it.
    let snapshot: Vec<BBox> = symbols.iter().map(|s| s.bbox).collect();
    for (idx, sym) in symbols.iter_mut().enumerate() {
        if sym.symbol == "-" && sym.bbox.width() >= median_h * 0.55 {
            let mut has_above = false;
            let mut has_below = false;
            for (other_idx, ob) in snapshot.iter().enumerate() {
                if other_idx == idx {
                    continue;
                }
                let cx = ob.cx();
                if cx >= sym.bbox.min_x - median_h * 0.25 && cx <= sym.bbox.max_x + median_h * 0.25 {
                    if ob.cy() < sym.bbox.min_y {
                        has_above = true;
                    } else if ob.cy() > sym.bbox.max_y {
                        has_below = true;
                    }
                }
            }
            if has_above && has_below {
                sym.class = SymbolClass::FractionBar;
            }
        }
    }

    // Sort left-to-right for deterministic downstream processing
    symbols.sort_by(|a, b| a.bbox.min_x.total_cmp(&b.bbox.min_x));
    (symbols, median_h)
}

/// Decides whether two strokes belong to the same symbol (temporal-order independent).
fn should_merge_strokes(a: &StrokeDescriptor, b: &StrokeDescriptor, median_h: f32) -> bool {
    // 1. Direct polyline segment intersection (e.g. +, x, t, 4, 5, *)
    if polylines_intersect(&a.points, &b.points, (median_h * 0.08).max(2.5)) {
        // Avoid merging a radical sign with symbols drawn inside it
        if a.is_radical_check || b.is_radical_check {
            // Only merge a late horizontal roof bar touching the top of a radical check
            return is_radical_roof_pair(a, b, median_h);
        }
        return true;
    }

    // 2. Delayed `=` (two stacked horizontal bars with strong X overlap and small vertical gap)
    if a.is_horizontal_bar && b.is_horizontal_bar {
        let x_ov = a.bbox.x_overlap_ratio(&b.bbox);
        let dy = (a.bbox.cy() - b.bbox.cy()).abs();
        let max_w = a.bbox.width().max(b.bbox.width());
        let min_w = a.bbox.width().min(b.bbox.width());
        if x_ov >= 0.45 && (min_w / max_w) >= 0.45 && dy > 2.0 && dy <= median_h * 0.65 {
            return true;
        }
    }

    // 3. Delayed dot over vertical stem (`i` / `j`)
    if (a.is_dot && b.is_vertical_bar) || (b.is_dot && a.is_vertical_bar) {
        let (dot, stem) = if a.is_dot { (a, b) } else { (b, a) };
        let dx = (dot.bbox.cx() - stem.bbox.cx()).abs();
        let dy = stem.bbox.min_y - dot.bbox.max_y;
        if dx <= (stem.bbox.width() + median_h * 0.25) && dy >= -4.0 && dy <= median_h * 0.6 {
            return true;
        }
    }

    // 4. Delayed horizontal roof bar completing a radical sign (`\sqrt`)
    if is_radical_roof_pair(a, b, median_h) {
        return true;
    }

    // 5. Delayed horizontal crossbar near top/middle of a vertical stem (`t`, `7`, `5`)
    if (a.is_horizontal_bar && b.is_vertical_bar) || (b.is_horizontal_bar && a.is_vertical_bar) {
        let (bar, stem) = if a.is_horizontal_bar { (a, b) } else { (b, a) };
        let bar_near_stem_x =
            bar.bbox.min_x <= stem.bbox.max_x + 4.0 && bar.bbox.max_x >= stem.bbox.min_x - 4.0;
        let bar_near_stem_y =
            bar.bbox.cy() >= stem.bbox.min_y - 4.0 && bar.bbox.cy() <= stem.bbox.max_y + 2.0;
        if bar_near_stem_x && bar_near_stem_y && bar.bbox.width() <= median_h * 1.1 {
            return true;
        }
    }

    false
}

fn is_radical_roof_pair(a: &StrokeDescriptor, b: &StrokeDescriptor, median_h: f32) -> bool {
    let (rad, bar) = if a.is_radical_check && b.is_horizontal_bar {
        (a, b)
    } else if b.is_radical_check && a.is_horizontal_bar {
        (b, a)
    } else {
        return false;
    };
    // Roof bar starts near the top-right peak of the radical check mark
    let dx = (bar.bbox.min_x - rad.bbox.max_x).abs();
    let dy = (bar.bbox.cy() - rad.bbox.min_y).abs();
    dx <= median_h * 0.45 && dy <= median_h * 0.35
}

fn classify_group(
    descs: &[StrokeDescriptor],
    indices: &[usize],
    bbox: BBox,
    stroke_ids: Vec<usize>,
    median_h: f32,
) -> SegmentedSymbol {
    // 1. Try Zinnia SVM top-K if a model is loaded in memory
    // Normalize coordinates proportionally into a 1000x1000 square with 10% padding
    // so thin symbols (`1`, `\int`, `(`, `)`) preserve their aspect ratio.
    let w = bbox.width().max(1.0);
    let h = bbox.height().max(1.0);
    let scale = 800.0 / w.max(h);
    let ox = 100.0 + (800.0 - w * scale) * 0.5;
    let oy = 100.0 + (800.0 - h * scale) * 0.5;
    let cluster_strokes: Vec<Vec<[f32; 2]>> = indices
        .iter()
        .map(|&i| {
            descs[i]
                .points
                .iter()
                .map(|&(x, y)| [ox + (x - bbox.min_x) * scale, oy + (y - bbox.min_y) * scale])
                .collect()
        })
        .collect();
    if let Some(top_k) = zinnia_sys::classify_with_loaded_model(&cluster_strokes, 1000, 1000, 5) {
        if let Some((best_sym, best_score)) = top_k.first() {
            let mut sym_str = normalize_math_symbol(best_sym);
            // Geometric guard: a single very tall stroke without a crossbar classified as `f` is `\int`
            if indices.len() == 1 && sym_str == "f" && bbox.height() > median_h * 1.8 {
                sym_str = r"\int".to_string();
            }
            let class = infer_symbol_class(&sym_str, &bbox, median_h);
            return SegmentedSymbol {
                symbol: sym_str,
                class,
                bbox,
                stroke_ids,
                confidence: sigmoid_score(*best_score),
                top_k,
            };
        }
    }

    // 2. Deterministic geometric pre-filter & fallback classifier
    let (symbol, class, confidence) = classify_group_geometric(descs, indices, &bbox, median_h);
    let top_k = vec![(symbol.clone(), confidence)];
    SegmentedSymbol {
        symbol,
        class,
        bbox,
        stroke_ids,
        confidence,
        top_k,
    }
}

fn classify_group_geometric(
    descs: &[StrokeDescriptor],
    indices: &[usize],
    bbox: &BBox,
    median_h: f32,
) -> (String, SymbolClass, f32) {
    if indices.len() == 1 {
        let d = &descs[indices[0]];
        if d.is_dot {
            return (".".to_string(), SymbolClass::Dot, 0.90);
        }
        if d.is_radical_check {
            return (r"\sqrt".to_string(), SymbolClass::Radical, 0.90);
        }
        if d.is_horizontal_bar {
            return ("-".to_string(), SymbolClass::Operator, 0.92);
        }
        if d.is_vertical_bar {
            // Tall S-like integral vs `1`
            if is_integral_like(&d.points, bbox, median_h) {
                return (r"\int".to_string(), SymbolClass::BigOp, 0.85);
            }
            return ("1".to_string(), SymbolClass::Digit, 0.82);
        }
        if d.is_closed_loop {
            if bbox.height() < median_h * 0.42 && bbox.width() < median_h * 0.42 {
                return (r"\circ".to_string(), SymbolClass::Degree, 0.85);
            }
            return ("0".to_string(), SymbolClass::Digit, 0.84);
        }

        // Open / close delimiters `(` `)` `[` `]`
        if let Some((delim, cls)) = detect_delimiter(&d.points, bbox) {
            return (delim, cls, 0.84);
        }

        // Sigma `\sum` (3 sharp corners zig-zag)
        if is_sigma_like(&d.points, bbox, d.corner_count) {
            return (r"\sum".to_string(), SymbolClass::BigOp, 0.82);
        }

        // Simple single-stroke digit/variable fallback
        return classify_single_stroke_shape(&d.points, bbox, d.corner_count);
    }

    if indices.len() == 2 {
        let a = &descs[indices[0]];
        let b = &descs[indices[1]];

        // Radical check + roof bar -> `\sqrt`
        if a.is_radical_check || b.is_radical_check {
            return (r"\sqrt".to_string(), SymbolClass::Radical, 0.92);
        }

        // Two stacked horizontal bars -> `=`
        if a.is_horizontal_bar && b.is_horizontal_bar {
            return ("=".to_string(), SymbolClass::Relation, 0.94);
        }

        // Dot + vertical bar -> `i`
        if (a.is_dot && b.is_vertical_bar) || (b.is_dot && a.is_vertical_bar) {
            return ("i".to_string(), SymbolClass::Letter, 0.90);
        }

        // Horizontal + vertical crossing -> `+` or `t`
        if (a.is_horizontal_bar && b.is_vertical_bar) || (b.is_horizontal_bar && a.is_vertical_bar) {
            let (bar, stem) = if a.is_horizontal_bar { (a, b) } else { (b, a) };
            let rel_y = (bar.bbox.cy() - stem.bbox.min_y) / stem.bbox.height();
            if rel_y < 0.36 {
                return ("t".to_string(), SymbolClass::Letter, 0.82);
            }
            return ("+".to_string(), SymbolClass::Operator, 0.90);
        }

        // Two diagonal crossing strokes -> `x`
        if is_cross_x(&a.points, &b.points) {
            return ("x".to_string(), SymbolClass::Letter, 0.86);
        }
    }

    // Default multi-stroke fallback
    ("x".to_string(), SymbolClass::Letter, 0.55)
}

fn detect_radical_stroke(pts: &[(f32, f32)], bbox: &BBox, is_dot: bool, is_hbar: bool) -> bool {
    if is_dot || is_hbar || pts.len() < 3 || bbox.width() < 14.0 || bbox.height() < 14.0 {
        return false;
    }
    // Radical: goes down-right to a valley near bottom-left, then sharply up-right to top peak,
    // optionally followed by a long horizontal roof bar to the right.
    let mut min_y_idx = 0usize;
    let mut max_y_idx = 0usize;
    for (i, &(_, y)) in pts.iter().enumerate() {
        if y < pts[min_y_idx].1 {
            min_y_idx = i;
        }
        if y > pts[max_y_idx].1 {
            max_y_idx = i;
        }
    }
    let valley = pts[max_y_idx];
    let peak = pts[min_y_idx];
    let last = *pts.last().unwrap();

    // Valley occurs before the top peak, and peak is to the right of valley
    let has_v_hook = max_y_idx > 0
        && max_y_idx < min_y_idx
        && peak.0 > valley.0
        && (valley.1 - peak.1) > bbox.height() * 0.65;

    // Either ends with a horizontal roof bar to the right of the peak, or is a steep check mark
    let has_roof = last.0 > peak.0 + bbox.width() * 0.25
        && (last.1 - peak.1).abs() < bbox.height() * 0.28;
    let is_check_only = min_y_idx >= pts.len() - 2 && (valley.0 - bbox.min_x) < bbox.width() * 0.65;

    has_v_hook && (has_roof || is_check_only)
}

fn is_integral_like(pts: &[(f32, f32)], bbox: &BBox, median_h: f32) -> bool {
    if pts.len() < 6 || bbox.height() < median_h * 1.35 {
        return false;
    }
    // Integral is tall, narrow, with slight curvature at top and bottom (not dead straight)
    let first = pts[0];
    let last = *pts.last().unwrap();
    let straight_dist = (last.0 - first.0).hypot(last.1 - first.1).max(1.0);
    let mut path_len = 0.0f32;
    for w in pts.windows(2) {
        path_len += (w[1].0 - w[0].0).hypot(w[1].1 - w[0].1);
    }
    let ratio = path_len / straight_dist;
    (bbox.height() / bbox.width()) >= 2.2 && ratio > 1.07
}

fn is_sigma_like(pts: &[(f32, f32)], bbox: &BBox, corners: usize) -> bool {
    if pts.len() < 5 || corners < 3 || bbox.height() < 20.0 {
        return false;
    }
    let first = pts[0];
    let last = *pts.last().unwrap();
    // Starts top-right, ends bottom-right
    first.0 > bbox.cx()
        && first.1 < bbox.min_y + bbox.height() * 0.3
        && last.0 > bbox.cx()
        && last.1 > bbox.max_y - bbox.height() * 0.3
}

fn detect_delimiter(pts: &[(f32, f32)], bbox: &BBox) -> Option<(String, SymbolClass)> {
    if pts.len() < 4 || bbox.height() / bbox.width() < 1.8 {
        return None;
    }
    let first = pts[0];
    let last = *pts.last().unwrap();
    let mid = pts[pts.len() / 2];

    let spans_vertically = (last.1 - first.1).abs() > bbox.height() * 0.72;
    if !spans_vertically {
        return None;
    }

    let avg_end_x = 0.5 * (first.0 + last.0);
    let bulge = mid.0 - avg_end_x;
    if bulge.abs() < bbox.width() * 0.25 {
        return None;
    }

    let sharp = count_sharp_corners(pts) >= 2;
    if bulge < 0.0 {
        Some((if sharp { "[".into() } else { "(".into() }, SymbolClass::OpenDelim))
    } else {
        Some((if sharp { "]".into() } else { ")".into() }, SymbolClass::CloseDelim))
    }
}

fn classify_single_stroke_shape(
    pts: &[(f32, f32)],
    bbox: &BBox,
    corners: usize,
) -> (String, SymbolClass, f32) {
    let first = pts[0];
    let last = *pts.last().unwrap();
    let dx = last.0 - first.0;
    let dy = last.1 - first.1;

    // Diagonal slash `/`
    if corners == 0 && dx.abs() > 8.0 && dy.abs() > 10.0 && (dx * dy) < 0.0 {
        return ("/".to_string(), SymbolClass::Operator, 0.76);
    }

    // `2`: starts top-left, ends bottom-right with a bottom horizontal tail
    if first.1 < bbox.cy() && last.1 > bbox.cy() && last.0 > bbox.cx() && corners >= 1 {
        return ("2".to_string(), SymbolClass::Digit, 0.68);
    }

    // `a` / `x` generic fallback
    ("x".to_string(), SymbolClass::Letter, 0.55)
}

fn is_cross_x(a: &[(f32, f32)], b: &[(f32, f32)]) -> bool {
    if a.len() < 2 || b.len() < 2 {
        return false;
    }
    let da = (a.last().unwrap().0 - a[0].0, a.last().unwrap().1 - a[0].1);
    let db = (b.last().unwrap().0 - b[0].0, b.last().unwrap().1 - b[0].1);
    let ang_a = da.1.atan2(da.0).abs();
    let ang_b = db.1.atan2(db.0).abs();
    let diag_a = ang_a > 0.25 && ang_a < (PI - 0.25);
    let diag_b = ang_b > 0.25 && ang_b < (PI - 0.25);
    diag_a && diag_b && (da.0 * da.1) * (db.0 * db.1) < 0.0
}

fn count_sharp_corners(pts: &[(f32, f32)]) -> usize {
    if pts.len() < 3 {
        return 0;
    }
    let mut corners = 0usize;
    let step = (pts.len() / 12).max(1);
    let mut i = step;
    while i + step < pts.len() {
        let p0 = pts[i - step];
        let p1 = pts[i];
        let p2 = pts[i + step];
        let v1 = (p1.0 - p0.0, p1.1 - p0.1);
        let v2 = (p2.0 - p1.0, p2.1 - p1.1);
        let l1 = v1.0.hypot(v1.1);
        let l2 = v2.0.hypot(v2.1);
        if l1 > 2.0 && l2 > 2.0 {
            let cos_a = ((v1.0 * v2.0 + v1.1 * v2.1) / (l1 * l2)).clamp(-1.0, 1.0);
            if cos_a.acos() > 1.05 {
                corners += 1;
                i += step;
            }
        }
        i += step;
    }
    corners
}

fn polylines_intersect(a: &[(f32, f32)], b: &[(f32, f32)], tol: f32) -> bool {
    let tol_sq = tol * tol;
    for sa in a.windows(2) {
        for sb in b.windows(2) {
            if segments_intersect(sa[0], sa[1], sb[0], sb[1])
                || point_to_segment_dist_sq(sa[0], sb[0], sb[1]) <= tol_sq
                || point_to_segment_dist_sq(sa[1], sb[0], sb[1]) <= tol_sq
            {
                return true;
            }
        }
    }
    false
}

fn segments_intersect(p1: (f32, f32), p2: (f32, f32), p3: (f32, f32), p4: (f32, f32)) -> bool {
    fn orient(a: (f32, f32), b: (f32, f32), c: (f32, f32)) -> f32 {
        (b.0 - a.0) * (c.1 - a.1) - (b.1 - a.1) * (c.0 - a.0)
    }
    let d1 = orient(p3, p4, p1);
    let d2 = orient(p3, p4, p2);
    let d3 = orient(p1, p2, p3);
    let d4 = orient(p1, p2, p4);
    ((d1 > 0.0 && d2 < 0.0) || (d1 < 0.0 && d2 > 0.0))
        && ((d3 > 0.0 && d4 < 0.0) || (d3 < 0.0 && d4 > 0.0))
}

fn point_to_segment_dist_sq(p: (f32, f32), a: (f32, f32), b: (f32, f32)) -> f32 {
    let vx = b.0 - a.0;
    let vy = b.1 - a.1;
    let wx = p.0 - a.0;
    let wy = p.1 - a.1;
    let len_sq = vx * vx + vy * vy;
    if len_sq <= 1e-6 {
        return wx * wx + wy * wy;
    }
    let t = ((wx * vx + wy * vy) / len_sq).clamp(0.0, 1.0);
    let proj_x = a.0 + t * vx;
    let proj_y = a.1 + t * vy;
    let dx = p.0 - proj_x;
    let dy = p.1 - proj_y;
    dx * dx + dy * dy
}

fn normalize_math_symbol(raw: &str) -> String {
    match raw.trim() {
        "sqrt" | "√" => r"\sqrt".to_string(),
        "int" | "∫" => r"\int".to_string(),
        "sum" | "∑" => r"\sum".to_string(),
        "pi" | "π" => r"\pi".to_string(),
        "alpha" | "α" => r"\alpha".to_string(),
        "beta" | "β" => r"\beta".to_string(),
        "theta" | "θ" => r"\theta".to_string(),
        "±" => r"\pm".to_string(),
        "×" => r"\times".to_string(),
        "÷" => r"\div".to_string(),
        other => other.to_string(),
    }
}

fn infer_symbol_class(sym: &str, bbox: &BBox, median_h: f32) -> SymbolClass {
    match sym {
        r"\sqrt" => SymbolClass::Radical,
        r"\int" | r"\sum" | r"\prod" => SymbolClass::BigOp,
        "(" | "[" | "{" => SymbolClass::OpenDelim,
        ")" | "]" | "}" => SymbolClass::CloseDelim,
        "=" | "<" | ">" | r"\leq" | r"\geq" | r"\neq" => SymbolClass::Relation,
        "+" | "-" | "*" | "/" | r"\times" | r"\div" | r"\pm" => SymbolClass::Operator,
        "." | r"\cdot" => SymbolClass::Dot,
        r"\circ" | "°" => SymbolClass::Degree,
        s if s.len() == 1 && s.chars().all(|c| c.is_ascii_digit()) => SymbolClass::Digit,
        _ if bbox.height() < median_h * 0.35 && sym == "o" => SymbolClass::Degree,
        _ => SymbolClass::Letter,
    }
}

fn sigmoid_score(score: f32) -> f32 {
    1.0 / (1.0 + (-score).exp())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_delayed_equals_stroke_merges_regardless_of_time_order() {
        // Stroke 0: first bar of `=` at x=[10..34], y=20
        // Stroke 1: digit `1` at x=[50..52], y=[10..38]
        // Stroke 2: operator `-` at x=[70..90], y=24
        // Stroke 3: digit `1` at x=[105..107], y=[10..38]
        // Stroke 4 (DELAYED): second bar of `=` at x=[10..34], y=28
        let strokes = vec![
            vec![(10.0, 20.0), (34.0, 20.0)],
            vec![(51.0, 10.0), (51.0, 38.0)],
            vec![(70.0, 24.0), (90.0, 24.0)],
            vec![(106.0, 10.0), (106.0, 38.0)],
            vec![(11.0, 28.0), (33.0, 28.0)],
        ];
        let (symbols, _) = segment_and_classify(&strokes);
        assert_eq!(symbols[0].symbol, "=");
        assert_eq!(symbols[0].stroke_ids, vec![0, 4]);
    }

    #[test]
    fn test_delayed_dot_on_i_and_crossbar_on_t() {
        // Stroke 0: vertical stem of `i` at x=20, y=[20..48]
        // Stroke 1: vertical stem of `t` at x=60, y=[12..48]
        // Stroke 2 (DELAYED): dot of `i` at x=20, y=12
        // Stroke 3 (DELAYED): crossbar of `t` at x=[50..70], y=20
        let strokes = vec![
            vec![(20.0, 20.0), (20.0, 48.0)],
            vec![(60.0, 12.0), (60.0, 48.0)],
            vec![(19.0, 11.0), (21.0, 13.0)],
            vec![(50.0, 20.0), (70.0, 20.0)],
        ];
        let (symbols, _) = segment_and_classify(&strokes);
        assert_eq!(symbols.len(), 2);
        assert_eq!(symbols[0].symbol, "i");
        assert_eq!(symbols[0].stroke_ids, vec![0, 2]);
        assert_eq!(symbols[1].symbol, "t");
        assert_eq!(symbols[1].stroke_ids, vec![1, 3]);
    }

    #[test]
    fn test_delayed_radical_roof_merges_with_check() {
        // Stroke 0: check mark of `\sqrt`
        // Stroke 1: digit `1` inside radical
        // Stroke 2 (DELAYED): horizontal roof bar over `1`
        let strokes = vec![
            vec![(10.0, 35.0), (18.0, 50.0), (28.0, 10.0)],
            vec![(45.0, 22.0), (45.0, 48.0)],
            vec![(28.0, 10.0), (70.0, 10.0)],
        ];
        let (symbols, _) = segment_and_classify(&strokes);
        assert!(symbols.iter().any(|s| s.symbol == r"\sqrt" && s.stroke_ids == vec![0, 2]));
    }
}
