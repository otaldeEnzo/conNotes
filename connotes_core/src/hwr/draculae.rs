use serde::{Deserialize, Serialize};

use super::stroke_segmenter::{BBox, SegmentedSymbol, SymbolClass};

/// Spatial relations in the DRACULAE Baseline Structure Tree (BST).
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub enum SpatialRel {
    Hor,
    Super,
    Subsc,
    Above,
    Below,
    ULimit,
    LLimit,
    Contains,
}

/// Maps each emitted LaTeX symbol/token back to the original ink stroke IDs.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct SymbolStrokeSpan {
    pub symbol: String,
    pub stroke_ids: Vec<usize>,
}

/// Node in the DRACULAE Baseline Structure Tree.
#[derive(Debug, Clone)]
pub struct BstNode {
    pub symbol: String,
    pub class: SymbolClass,
    pub bbox: BBox,
    pub stroke_ids: Vec<usize>,
    pub children: Vec<(SpatialRel, Vec<BstNode>)>,
    /// Optional 2D matrix rows (for `\begin{bmatrix}` / `\begin{pmatrix}`).
    pub matrix_rows: Option<Vec<Vec<Vec<BstNode>>>>,
}

/// Output of the DRACULAE 2D parser and LaTeX compiler.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DraculaeOutput {
    pub latex: String,
    pub confidence: f32,
    pub detected_degrees: bool,
    pub symbol_spans: Vec<SymbolStrokeSpan>,
}

/// Parses a set of segmented 2D symbols into a DRACULAE Baseline Structure Tree
/// and compiles it into LaTeX while preserving `symbol -> stroke_ids` mappings.
pub fn parse_and_compile(symbols: &[SegmentedSymbol], median_h: f32) -> DraculaeOutput {
    if symbols.is_empty() {
        return DraculaeOutput {
            latex: String::new(),
            confidence: 0.0,
            detected_degrees: false,
            symbol_spans: Vec::new(),
        };
    }

    let indices: Vec<usize> = (0..symbols.len()).collect();
    let baseline = parse_baseline(symbols, &indices, median_h);

    let mut latex = String::new();
    let mut spans = Vec::new();
    let mut detected_degrees = false;
    compile_sequence(&baseline, &mut latex, &mut spans, &mut detected_degrees);

    let avg_conf = symbols.iter().map(|s| s.confidence).sum::<f32>() / (symbols.len() as f32);
    DraculaeOutput {
        latex: latex.trim().to_string(),
        confidence: avg_conf.clamp(0.0, 1.0),
        detected_degrees,
        symbol_spans: spans,
    }
}

/// Recursively builds a horizontal baseline sequence (`HOR`) and attaches 2D sub-regions
/// (`ABOVE`, `BELOW`, `CONTAINS`, `ULIMIT`, `LLIMIT`, `SUPER`, `SUBSC`) and matrices.
fn parse_baseline(symbols: &[SegmentedSymbol], subset: &[usize], median_h: f32) -> Vec<BstNode> {
    if subset.is_empty() {
        return Vec::new();
    }

    // Sort active subset left-to-right by min_x
    let mut active: Vec<usize> = subset.to_vec();
    active.sort_by(|&a, &b| symbols[a].bbox.min_x.total_cmp(&symbols[b].bbox.min_x));

    let mut consumed = vec![false; symbols.len()];
    let mut nodes: Vec<BstNode> = Vec::new();

    for &idx in &active {
        if consumed[idx] {
            continue;
        }
        let sym = &symbols[idx];

        // 1. Bracketed 2D Matrix detection: `[ ... ]` or `( ... )` enclosing >= 2 rows
        if sym.class == SymbolClass::OpenDelim {
            if let Some((close_idx, inside, env_name)) =
                find_matrix_enclosure(symbols, &active, &consumed, idx, median_h)
            {
                consumed[idx] = true;
                consumed[close_idx] = true;
                for &i in &inside {
                    consumed[i] = true;
                }

                let rows = split_matrix_rows_and_cols(symbols, &inside, median_h);
                let mut stroke_ids = sym.stroke_ids.clone();
                stroke_ids.extend_from_slice(&symbols[close_idx].stroke_ids);
                stroke_ids.sort_unstable();

                nodes.push(BstNode {
                    symbol: env_name.to_string(),
                    class: SymbolClass::OpenDelim,
                    bbox: sym.bbox.union(&symbols[close_idx].bbox),
                    stroke_ids,
                    children: Vec::new(),
                    matrix_rows: Some(rows),
                });
                continue;
            }
        }

        // 2. Fraction Bar: partitions symbols horizontally spanning the bar into ABOVE and BELOW
        if sym.class == SymbolClass::FractionBar {
            let mut above = Vec::new();
            let mut below = Vec::new();
            let pad_x = median_h * 0.25;
            for &other in &active {
                if other == idx || consumed[other] {
                    continue;
                }
                let ob = symbols[other].bbox;
                let cx = ob.cx();
                if cx >= sym.bbox.min_x - pad_x && cx <= sym.bbox.max_x + pad_x {
                    if ob.cy() < sym.bbox.min_y {
                        above.push(other);
                    } else if ob.cy() > sym.bbox.max_y {
                        below.push(other);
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
                let above_nodes = parse_baseline(symbols, &above, median_h);
                let below_nodes = parse_baseline(symbols, &below, median_h);
                nodes.push(BstNode {
                    symbol: r"\frac".to_string(),
                    class: SymbolClass::FractionBar,
                    bbox: sym.bbox,
                    stroke_ids: sym.stroke_ids.clone(),
                    children: vec![
                        (SpatialRel::Above, above_nodes),
                        (SpatialRel::Below, below_nodes),
                    ],
                    matrix_rows: None,
                });
                continue;
            }
        }

        // 3. Radical `\sqrt`: collects symbols enclosed inside its bounding box (`CONTAINS`)
        if sym.class == SymbolClass::Radical {
            let mut inside = Vec::new();
            let expanded = sym.bbox.expanded(median_h * 0.15, median_h * 0.15);
            for &other in &active {
                if other == idx || consumed[other] {
                    continue;
                }
                let ob = symbols[other].bbox;
                if expanded.contains_center(&ob) && ob.cx() > sym.bbox.min_x + sym.bbox.width() * 0.12 {
                    inside.push(other);
                }
            }
            consumed[idx] = true;
            for &i in &inside {
                consumed[i] = true;
            }
            let inside_nodes = parse_baseline(symbols, &inside, median_h);
            nodes.push(BstNode {
                symbol: r"\sqrt".to_string(),
                class: SymbolClass::Radical,
                bbox: sym.bbox,
                stroke_ids: sym.stroke_ids.clone(),
                children: vec![(SpatialRel::Contains, inside_nodes)],
                matrix_rows: None,
            });
            continue;
        }

        // 4. Big Operator (`\int`, `\sum`, `\prod`): collects `ULIMIT` and `LLIMIT`
        if sym.class == SymbolClass::BigOp {
            let mut ulimit = Vec::new();
            let mut llimit = Vec::new();
            let lim_x_min = sym.bbox.min_x - median_h * 0.45;
            let lim_x_max = sym.bbox.max_x + median_h * 0.85;

            for &other in &active {
                if other == idx || consumed[other] {
                    continue;
                }
                let ob = symbols[other].bbox;
                let cx = ob.cx();
                if cx >= lim_x_min && cx <= lim_x_max && ob.height() <= sym.bbox.height() * 0.55 {
                    let near_top = ob.min_y <= sym.bbox.min_y + sym.bbox.height() * 0.14
                        && ob.cy() < sym.bbox.min_y + sym.bbox.height() * 0.28;
                    let near_bot = ob.max_y >= sym.bbox.max_y - sym.bbox.height() * 0.14
                        && ob.cy() > sym.bbox.max_y - sym.bbox.height() * 0.25;
                    if near_top {
                        ulimit.push(other);
                    } else if near_bot {
                        llimit.push(other);
                    }
                }
            }
            consumed[idx] = true;
            for &u in &ulimit {
                consumed[u] = true;
            }
            for &l in &llimit {
                consumed[l] = true;
            }

            let mut children = Vec::new();
            if !llimit.is_empty() {
                children.push((SpatialRel::LLimit, parse_baseline(symbols, &llimit, median_h)));
            }
            if !ulimit.is_empty() {
                children.push((SpatialRel::ULimit, parse_baseline(symbols, &ulimit, median_h)));
            }
            nodes.push(BstNode {
                symbol: sym.symbol.clone(),
                class: sym.class,
                bbox: sym.bbox,
                stroke_ids: sym.stroke_ids.clone(),
                children,
                matrix_rows: None,
            });
            continue;
        }

        // 5. Regular baseline symbol + attach immediate `SUPER` / `SUBSC` neighbors to its right
        if let Some(prev) = nodes.last_mut() {
            if can_attach_script(prev.class) {
                let rel = classify_script_relation(&prev.bbox, &sym.bbox, sym.class, median_h);
                if let Some(script_rel) = rel {
                    consumed[idx] = true;
                    // Collect any adjacent symbols belonging to the same script region
                    let mut script_group = vec![idx];
                    let mut group_box = sym.bbox;
                    for &next_idx in &active {
                        if consumed[next_idx] {
                            continue;
                        }
                        let nb = symbols[next_idx].bbox;
                        let close_x = nb.min_x >= group_box.min_x
                            && (nb.min_x - group_box.max_x) <= median_h * 0.65;
                        let same_band = (nb.cy() - group_box.cy()).abs() <= median_h * 0.45;
                        let still_script = classify_script_relation(
                            &prev.bbox,
                            &nb,
                            symbols[next_idx].class,
                            median_h,
                        ) == Some(script_rel);
                        if close_x && same_band && still_script {
                            consumed[next_idx] = true;
                            group_box = group_box.union(&nb);
                            script_group.push(next_idx);
                        }
                    }

                    let script_nodes = parse_baseline(symbols, &script_group, median_h * 0.75);
                    if let Some((_, existing)) = prev
                        .children
                        .iter_mut()
                        .find(|(r, _)| *r == script_rel)
                    {
                        existing.extend(script_nodes);
                    } else {
                        prev.children.push((script_rel, script_nodes));
                    }
                    continue;
                }
            }
        }

        consumed[idx] = true;
        nodes.push(BstNode {
            symbol: sym.symbol.clone(),
            class: sym.class,
            bbox: sym.bbox,
            stroke_ids: sym.stroke_ids.clone(),
            children: Vec::new(),
            matrix_rows: None,
        });
    }

    nodes
}

fn can_attach_script(class: SymbolClass) -> bool {
    matches!(
        class,
        SymbolClass::Digit
            | SymbolClass::Letter
            | SymbolClass::CloseDelim
            | SymbolClass::Radical
            | SymbolClass::BigOp
    )
}

fn classify_script_relation(
    base: &BBox,
    cand: &BBox,
    cand_class: SymbolClass,
    median_h: f32,
) -> Option<SpatialRel> {
    // Must be to the right of the base and reasonably close
    let dx = cand.min_x - base.max_x;
    if dx < -base.width() * 0.25 || dx > median_h * 1.15 {
        return None;
    }

    // Degree symbol in upper-right corner
    if cand_class == SymbolClass::Degree && cand.cy() < base.cy() {
        return Some(SpatialRel::Super);
    }

    // Operators/relations on the main line shouldn't become scripts unless clearly tiny
    if matches!(cand_class, SymbolClass::Operator | SymbolClass::Relation)
        && cand.height() > base.height() * 0.6
    {
        return None;
    }

    let base_top_thresh = base.min_y + base.height() * 0.34;
    let base_bot_thresh = base.max_y - base.height() * 0.24;

    if cand.cy() < base_top_thresh && cand.max_y < base.max_y - base.height() * 0.28 {
        return Some(SpatialRel::Super);
    }
    // True subscript must drop below the base's bottom line (prevents ascenders like `d x` becoming `d_{x}`)
    if cand.cy() > base_bot_thresh
        && cand.min_y > base.min_y + base.height() * 0.35
        && cand.max_y > base.max_y + base.height() * 0.12
    {
        return Some(SpatialRel::Subsc);
    }

    None
}

/// Checks if an `OpenDelim` (`[` or `(`) pairs with a matching `CloseDelim` and encloses >= 2 rows.
fn find_matrix_enclosure(
    symbols: &[SegmentedSymbol],
    active: &[usize],
    consumed: &[bool],
    open_idx: usize,
    median_h: f32,
) -> Option<(usize, Vec<usize>, &'static str)> {
    let open = &symbols[open_idx];
    let (target_close, env_name) = match open.symbol.as_str() {
        "[" => ("]", "bmatrix"),
        "(" => (")", "pmatrix"),
        _ => return None,
    };

    // Matrix delimiters are notably taller than a single line of text
    if open.bbox.height() < median_h * 1.45 {
        return None;
    }

    let close_idx = active.iter().copied().find(|&j| {
        j != open_idx
            && !consumed[j]
            && symbols[j].class == SymbolClass::CloseDelim
            && symbols[j].symbol == target_close
            && symbols[j].bbox.min_x > open.bbox.max_x
            && open.bbox.y_overlap_ratio(&symbols[j].bbox) >= 0.55
    })?;

    let close = &symbols[close_idx];
    let mut inside = Vec::new();
    for &k in active {
        if k == open_idx || k == close_idx || consumed[k] {
            continue;
        }
        let kb = symbols[k].bbox;
        if kb.cx() > open.bbox.max_x
            && kb.cx() < close.bbox.min_x
            && kb.cy() >= open.bbox.min_y - median_h * 0.2
            && kb.cy() <= open.bbox.max_y + median_h * 0.2
        {
            inside.push(k);
        }
    }

    if inside.len() < 2 {
        return None;
    }

    // Confirm at least 2 distinct vertical rows inside the brackets
    let mut ys: Vec<f32> = inside.iter().map(|&i| symbols[i].bbox.cy()).collect();
    ys.sort_by(|a, b| a.total_cmp(b));
    let mut row_breaks = 0usize;
    for w in ys.windows(2) {
        if (w[1] - w[0]) > median_h * 0.65 {
            row_breaks += 1;
        }
    }
    if row_breaks == 0 {
        return None;
    }

    Some((close_idx, inside, env_name))
}

fn split_matrix_rows_and_cols(
    symbols: &[SegmentedSymbol],
    inside: &[usize],
    median_h: f32,
) -> Vec<Vec<Vec<BstNode>>> {
    // 1. Cluster by Y center into rows
    let mut by_y = inside.to_vec();
    by_y.sort_by(|&a, &b| symbols[a].bbox.cy().total_cmp(&symbols[b].bbox.cy()));

    let mut row_clusters: Vec<Vec<usize>> = Vec::new();
    for idx in by_y {
        let cy = symbols[idx].bbox.cy();
        if let Some(last_row) = row_clusters.last_mut() {
            let avg_y: f32 =
                last_row.iter().map(|&i| symbols[i].bbox.cy()).sum::<f32>() / (last_row.len() as f32);
            if (cy - avg_y).abs() <= median_h * 0.65 {
                last_row.push(idx);
                continue;
            }
        }
        row_clusters.push(vec![idx]);
    }

    // 2. Within each row, split into column cells by horizontal gaps
    let mut result = Vec::with_capacity(row_clusters.len());
    for mut row in row_clusters {
        row.sort_by(|&a, &b| symbols[a].bbox.min_x.total_cmp(&symbols[b].bbox.min_x));
        let mut cols: Vec<Vec<usize>> = Vec::new();
        for idx in row {
            if let Some(last_col) = cols.last_mut() {
                let prev_max_x = last_col
                    .iter()
                    .map(|&i| symbols[i].bbox.max_x)
                    .fold(f32::NEG_INFINITY, f32::max);
                if (symbols[idx].bbox.min_x - prev_max_x) <= median_h * 0.55 {
                    last_col.push(idx);
                    continue;
                }
            }
            cols.push(vec![idx]);
        }

        let parsed_cols: Vec<Vec<BstNode>> = cols
            .iter()
            .map(|cell_indices| parse_baseline(symbols, cell_indices, median_h))
            .collect();
        result.push(parsed_cols);
    }

    result
}

fn compile_sequence(
    nodes: &[BstNode],
    out: &mut String,
    spans: &mut Vec<SymbolStrokeSpan>,
    detected_degrees: &mut bool,
) {
    for (idx, node) in nodes.iter().enumerate() {
        let is_spaced_op = matches!(node.class, SymbolClass::Operator | SymbolClass::Relation)
            && matches!(node.symbol.as_str(), "+" | "-" | "=" | "<" | ">" | r"\pm" | r"\times" | r"\div");
        if is_spaced_op && idx > 0 && !out.ends_with(' ') && !out.ends_with('{') {
            out.push(' ');
        }
        compile_node(node, out, spans, detected_degrees);
        if is_spaced_op && idx + 1 < nodes.len() && !out.ends_with(' ') {
            out.push(' ');
        }
    }
}

fn compile_node(
    node: &BstNode,
    out: &mut String,
    spans: &mut Vec<SymbolStrokeSpan>,
    detected_degrees: &mut bool,
) {
    // Matrix environment
    if let Some(rows) = &node.matrix_rows {
        out.push_str(&format!(r"\begin{{{}}}", node.symbol));
        spans.push(SymbolStrokeSpan {
            symbol: format!(r"\begin{{{}}}", node.symbol),
            stroke_ids: node.stroke_ids.clone(),
        });
        for (r_idx, row) in rows.iter().enumerate() {
            if r_idx > 0 {
                out.push_str(r" \\ ");
            }
            for (c_idx, cell) in row.iter().enumerate() {
                if c_idx > 0 {
                    out.push_str(" & ");
                }
                compile_sequence(cell, out, spans, detected_degrees);
            }
        }
        out.push_str(&format!(r"\end{{{}}}", node.symbol));
        return;
    }

    // Fraction
    if node.class == SymbolClass::FractionBar {
        let above = node
            .children
            .iter()
            .find(|(r, _)| *r == SpatialRel::Above)
            .map(|(_, c)| c.as_slice())
            .unwrap_or(&[]);
        let below = node
            .children
            .iter()
            .find(|(r, _)| *r == SpatialRel::Below)
            .map(|(_, c)| c.as_slice())
            .unwrap_or(&[]);
        out.push_str(r"\frac{");
        spans.push(SymbolStrokeSpan {
            symbol: r"\frac".to_string(),
            stroke_ids: node.stroke_ids.clone(),
        });
        compile_sequence(above, out, spans, detected_degrees);
        out.push_str("}{");
        compile_sequence(below, out, spans, detected_degrees);
        out.push('}');
        return;
    }

    // Radical
    if node.class == SymbolClass::Radical {
        let inside = node
            .children
            .iter()
            .find(|(r, _)| *r == SpatialRel::Contains)
            .map(|(_, c)| c.as_slice())
            .unwrap_or(&[]);
        out.push_str(r"\sqrt{");
        spans.push(SymbolStrokeSpan {
            symbol: r"\sqrt".to_string(),
            stroke_ids: node.stroke_ids.clone(),
        });
        compile_sequence(inside, out, spans, detected_degrees);
        out.push('}');
        return;
    }

    // Base symbol emission
    if node.class == SymbolClass::Degree || node.symbol == r"\circ" {
        *detected_degrees = true;
    }

    let needs_trailing_space = node.symbol.starts_with('\\') && node.class != SymbolClass::Degree;
    out.push_str(&node.symbol);
    spans.push(SymbolStrokeSpan {
        symbol: node.symbol.clone(),
        stroke_ids: node.stroke_ids.clone(),
    });

    // Lower limit / subscript first
    if let Some((_, sub)) = node
        .children
        .iter()
        .find(|(r, _)| *r == SpatialRel::LLimit || *r == SpatialRel::Subsc)
    {
        out.push_str("_{");
        compile_sequence(sub, out, spans, detected_degrees);
        out.push('}');
    }

    // Upper limit / superscript second
    if let Some((_, sup)) = node
        .children
        .iter()
        .find(|(r, _)| *r == SpatialRel::ULimit || *r == SpatialRel::Super)
    {
        out.push_str("^{");
        compile_sequence(sup, out, spans, detected_degrees);
        out.push('}');
    }

    if needs_trailing_space {
        out.push(' ');
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sym(s: &str, class: SymbolClass, min_x: f32, min_y: f32, max_x: f32, max_y: f32, ids: Vec<usize>) -> SegmentedSymbol {
        SegmentedSymbol {
            symbol: s.to_string(),
            class,
            bbox: BBox { min_x, min_y, max_x, max_y },
            stroke_ids: ids,
            confidence: 0.9,
            top_k: vec![(s.to_string(), 0.9)],
        }
    }

    #[test]
    fn test_draculae_fraction_and_stroke_spans() {
        let symbols = vec![
            sym("x", SymbolClass::Letter, 25.0, 10.0, 45.0, 35.0, vec![0, 1]),
            sym("-", SymbolClass::FractionBar, 10.0, 44.0, 60.0, 46.0, vec![2]),
            sym("2", SymbolClass::Digit, 25.0, 56.0, 45.0, 80.0, vec![3]),
        ];
        let out = parse_and_compile(&symbols, 30.0);
        assert_eq!(out.latex, r"\frac{x}{2}");
        assert_eq!(out.symbol_spans.len(), 3);
        assert_eq!(out.symbol_spans[0].stroke_ids, vec![2]); // \frac
        assert_eq!(out.symbol_spans[1].stroke_ids, vec![0, 1]); // x
        assert_eq!(out.symbol_spans[2].stroke_ids, vec![3]); // 2
    }

    #[test]
    fn test_draculae_superscript_and_subscript() {
        let symbols = vec![
            sym("x", SymbolClass::Letter, 10.0, 40.0, 34.0, 76.0, vec![0, 1]),
            sym("1", SymbolClass::Digit, 38.0, 66.0, 50.0, 84.0, vec![2]),
            sym("2", SymbolClass::Digit, 38.0, 26.0, 52.0, 44.0, vec![3]),
        ];
        let out = parse_and_compile(&symbols, 36.0);
        assert_eq!(out.latex, "x_{1}^{2}");
    }

    #[test]
    fn test_draculae_integral_with_limits() {
        let symbols = vec![
            sym(r"\int", SymbolClass::BigOp, 10.0, 10.0, 28.0, 90.0, vec![0]),
            sym("0", SymbolClass::Digit, 28.0, 78.0, 42.0, 98.0, vec![1]),
            sym("1", SymbolClass::Digit, 28.0, 2.0, 40.0, 22.0, vec![2]),
            sym("x", SymbolClass::Letter, 52.0, 36.0, 74.0, 66.0, vec![3, 4]),
        ];
        let out = parse_and_compile(&symbols, 30.0);
        assert_eq!(out.latex, r"\int_{0}^{1} x");
    }

    #[test]
    fn test_draculae_radical_contains() {
        let symbols = vec![
            sym(r"\sqrt", SymbolClass::Radical, 10.0, 10.0, 90.0, 60.0, vec![0]),
            sym("x", SymbolClass::Letter, 40.0, 24.0, 62.0, 54.0, vec![1, 2]),
        ];
        let out = parse_and_compile(&symbols, 30.0);
        assert_eq!(out.latex, r"\sqrt{x}");
    }

    #[test]
    fn test_draculae_2x2_bmatrix() {
        let symbols = vec![
            sym("[", SymbolClass::OpenDelim, 0.0, 0.0, 12.0, 100.0, vec![0]),
            sym("1", SymbolClass::Digit, 24.0, 10.0, 34.0, 36.0, vec![1]),
            sym("2", SymbolClass::Digit, 66.0, 10.0, 80.0, 36.0, vec![2]),
            sym("3", SymbolClass::Digit, 24.0, 62.0, 38.0, 88.0, vec![3]),
            sym("4", SymbolClass::Digit, 66.0, 62.0, 80.0, 88.0, vec![4]),
            sym("]", SymbolClass::CloseDelim, 92.0, 0.0, 104.0, 100.0, vec![5]),
        ];
        let out = parse_and_compile(&symbols, 28.0);
        assert_eq!(out.latex, r"\begin{bmatrix}1 & 2 \\ 3 & 4\end{bmatrix}");
    }
}
