use serde::{Deserialize, Serialize};

use super::stroke_recognizer::recognize_strokes;
use super::zinnia_sys;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TableCellHwrRequest {
    #[serde(default)]
    pub strokes: Vec<Vec<[f32; 2]>>,
    #[serde(default)]
    pub column_hint: Option<String>,
    #[serde(default = "default_cell_width")]
    pub cell_width: f32,
    #[serde(default = "default_cell_height")]
    pub cell_height: f32,
}

fn default_cell_width() -> f32 {
    120.0
}

fn default_cell_height() -> f32 {
    40.0
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct TableCellHwrResponse {
    pub text: String,
    pub candidates: Vec<String>,
    pub engine: String,
    pub used_fallback: bool,
    pub error: Option<String>,
}

/// Normaliza ambiguidades clássicas de OCR quando a coluna da tabela é tipada como numérica.
pub fn apply_column_filter(raw: &str, column_hint: Option<&str>) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    if column_hint != Some("numeric") {
        return trimmed.to_string();
    }

    let mut out = String::with_capacity(trimmed.len());
    for ch in trimmed.chars() {
        match ch {
            'O' | 'o' => out.push('0'),
            'l' | 'I' | '|' => out.push('1'),
            'S' | 's' => out.push('5'),
            'B' => out.push('8'),
            'Z' | 'z' => out.push('2'),
            ',' => out.push('.'),
            ' ' | '\t' | '\n' | '\r' => {}
            other => out.push(other),
        }
    }
    out
}

pub fn recognize_table_cell(req: &TableCellHwrRequest) -> TableCellHwrResponse {
    let non_empty: Vec<Vec<[f32; 2]>> = req
        .strokes
        .iter()
        .filter(|s| !s.is_empty())
        .cloned()
        .collect();

    if non_empty.is_empty() {
        return TableCellHwrResponse {
            text: String::new(),
            candidates: Vec::new(),
            engine: "empty".to_string(),
            used_fallback: false,
            error: Some("Nenhum traco fornecido.".to_string()),
        };
    }

    let hint = req.column_hint.as_deref();

    #[cfg(windows)]
    {
        if let Some(win_candidates) = super::windows_ink::recognize_strokes_winrt(&non_empty) {
            let filtered: Vec<String> = win_candidates
                .into_iter()
                .map(|c| apply_column_filter(&c, hint))
                .filter(|c| !c.is_empty())
                .collect();
            if let Some(best) = filtered.first().cloned() {
                return TableCellHwrResponse {
                    text: best,
                    candidates: filtered,
                    engine: "windows_winrt_ink".to_string(),
                    used_fallback: false,
                    error: None,
                };
            }
        }
    }

    // Fallback 1: Zinnia SVM em memória (quando modelo .model estiver carregado)
    if let Some(zinnia_hits) = zinnia_sys::classify_with_loaded_model(
        &non_empty,
        req.cell_width.max(32.0).round() as usize,
        req.cell_height.max(32.0).round() as usize,
        3,
    ) {
        let filtered: Vec<String> = zinnia_hits
            .into_iter()
            .map(|(label, _score)| apply_column_filter(&label, hint))
            .filter(|c| !c.is_empty())
            .collect();
        if let Some(best) = filtered.first().cloned() {
            return TableCellHwrResponse {
                text: best,
                candidates: filtered,
                engine: "zinnia_svm".to_string(),
                used_fallback: true,
                error: None,
            };
        }
    }

    // Fallback 2: Segmentador espacial + DRACULAE em Rust (suporta delayed strokes)
    let converted: Vec<Vec<(f32, f32)>> = non_empty
        .iter()
        .map(|s| s.iter().map(|p| (p[0], p[1])).collect())
        .collect();
    let fallback = super::recognize_formula_draculae(&converted);
    let clean = apply_column_filter(fallback.latex.trim(), hint);

    TableCellHwrResponse {
        text: clean.clone(),
        candidates: if clean.is_empty() {
            Vec::new()
        } else {
            vec![clean]
        },
        engine: "rust_draculae_fallback".to_string(),
        used_fallback: true,
        error: fallback.error,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_apply_column_filter_numeric_and_text() {
        assert_eq!(apply_column_filter("O,l S", Some("numeric")), "0.15");
        assert_eq!(apply_column_filter("  O,l S  ", Some("text")), "O,l S");
        assert_eq!(apply_column_filter("B2,5", Some("numeric")), "82.5");
    }

    #[test]
    fn test_empty_strokes_validation() {
        let resp = recognize_table_cell(&TableCellHwrRequest {
            strokes: Vec::new(),
            column_hint: Some("numeric".to_string()),
            cell_width: 100.0,
            cell_height: 36.0,
        });
        assert!(resp.text.is_empty());
        assert_eq!(resp.engine, "empty");
        assert!(resp.error.is_some());
    }
}
