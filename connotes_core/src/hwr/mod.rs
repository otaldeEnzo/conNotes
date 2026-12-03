pub mod cell_recognizer;
pub mod onnx_backend;
pub mod stroke_recognizer;
#[cfg(windows)]
pub mod windows_ink;
pub mod zinnia_sys;

use serde::{Deserialize, Serialize};

pub use cell_recognizer::{recognize_table_cell, TableCellHwrRequest, TableCellHwrResponse};
pub use onnx_backend::{HwrOutput, OnnxModelProbe};
use stroke_recognizer::recognize_strokes;

const MAX_STROKES: usize = 512;
const MAX_TOTAL_POINTS: usize = 50_000;
const MAX_IMAGE_DIM: u32 = 1024;

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HwrRequest {
    #[serde(default)]
    pub strokes: Vec<Vec<[f32; 2]>>,
    #[serde(default)]
    pub image_rgba_base64: Option<String>,
    #[serde(default)]
    pub image_width: Option<u32>,
    #[serde(default)]
    pub image_height: Option<u32>,
    #[serde(default)]
    pub model_dir: Option<String>,
}

/// Recognizes handwritten math strokes or cropped RGBA math regions into structured LaTeX.
pub fn recognize_region(req: &HwrRequest) -> HwrOutput {
    if req.strokes.len() > MAX_STROKES {
        return error_output("Limite de tracos excedido na selecao.");
    }
    let total_points: usize = req.strokes.iter().map(|s| s.len()).sum();
    if total_points > MAX_TOTAL_POINTS {
        return error_output("Limite de pontos excedido na selecao.");
    }

    let rgba_decoded = match (&req.image_rgba_base64, req.image_width, req.image_height) {
        (Some(b64), Some(w), Some(h)) => {
            if w == 0 || h == 0 || w > MAX_IMAGE_DIM || h > MAX_IMAGE_DIM {
                return error_output("Dimensao de imagem fora do limite permitido.");
            }
            match decode_base64(b64) {
                Ok(bytes) => Some((bytes, w as usize, h as usize)),
                Err(e) => return error_output(&e),
            }
        }
        _ => None,
    };

    let converted: Vec<Vec<(f32, f32)>> = req
        .strokes
        .iter()
        .map(|s| s.iter().map(|p| (p[0], p[1])).collect())
        .collect();

    if OnnxModelProbe::is_model_available(req.model_dir.as_deref()) {
        #[cfg(feature = "hwr-onnx")]
        if let Some(dir) = &req.model_dir {
            let rgba_ref = rgba_decoded
                .as_ref()
                .map(|(bytes, w, h)| (bytes.as_slice(), *w, *h));
            match onnx_backend::recognize_with_ort(dir, &converted, rgba_ref) {
                Ok(out) => return out,
                Err(internal_err) => {
                    eprintln!("[connotes_hwr] ORT error: {internal_err}");
                    return HwrOutput {
                        latex: String::new(),
                        confidence: 0.0,
                        detected_degrees: false,
                        detected_geometry: None,
                        engine: "rust_ort_onnx_error".to_string(),
                        error: Some(
                            "Nao foi possivel executar o modelo ONNX local. Voce pode digitar ou ajustar a expressao manualmente."
                                .to_string(),
                        ),
                    };
                }
            }
        }
    }

    if rgba_decoded.is_some() && converted.is_empty() {
        return HwrOutput {
            latex: String::new(),
            confidence: 0.0,
            detected_degrees: false,
            detected_geometry: None,
            engine: "onnx_required".to_string(),
            error: Some(
                "Baixe o modelo ONNX offline acima para ler equacoes em imagens e PDFs."
                    .to_string(),
            ),
        };
    }

    recognize_strokes(&converted)
}

fn error_output(msg: &str) -> HwrOutput {
    HwrOutput {
        latex: String::new(),
        confidence: 0.0,
        detected_degrees: false,
        detected_geometry: None,
        engine: "validation_error".to_string(),
        error: Some(msg.to_string()),
    }
}

fn decode_base64(input: &str) -> Result<Vec<u8>, String> {
    let mut out = Vec::with_capacity((input.len() * 3) / 4);
    let mut buf = 0u32;
    let mut bits = 0u8;
    for b in input.bytes() {
        if b.is_ascii_whitespace() || b == b'=' {
            continue;
        }
        let val = match b {
            b'A'..=b'Z' => b - b'A',
            b'a'..=b'z' => b - b'a' + 26,
            b'0'..=b'9' => b - b'0' + 52,
            b'+' => 62,
            b'/' => 63,
            _ => return Err("Base64 invalido".to_string()),
        };
        buf = (buf << 6) | (val as u32);
        bits += 6;
        if bits >= 8 {
            bits -= 8;
            out.push(((buf >> bits) & 0xFF) as u8);
        }
    }
    Ok(out)
}
