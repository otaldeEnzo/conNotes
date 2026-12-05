//! Online Stroke-Transformer ONNX Engine (Phase 4 — Dual-Stream Neuro-CAS).
//!
//! Operates directly on resampled kinematic vector stroke features
//! `(dx, dy, sin_theta, cos_theta, kappa, pen_up)` without 2D rasterization,
//! targeting < 40 ms CPU latency and ~15-25 MB INT8 model footprint.

use std::path::Path;

use crate::hwr::onnx_backend::HwrOutput;

pub const ONLINE_FEATURE_DIM: usize = 6;
pub const MAX_ONLINE_POINTS: usize = 384;

/// Checks whether a directory contains a valid Online Stroke-Transformer ONNX bundle.
pub fn is_online_model_available(model_dir: Option<&str>) -> bool {
    let Some(dir) = model_dir else {
        return false;
    };
    let base = Path::new(dir);
    let enc = base.join("online_encoder.onnx");
    let dec = base.join("online_decoder.onnx");
    let tok = base.join("tokenizer.json");
    is_non_empty(&enc) && is_non_empty(&dec) && is_non_empty(&tok)
}

fn is_non_empty(path: &Path) -> bool {
    std::fs::metadata(path).map(|m| m.len() > 256).unwrap_or(false)
}

/// Resamples strokes equidistantly by arc length and extracts 6-channel kinematic features:
/// `[dx, dy, sin(theta), cos(theta), kappa, pen_up]`, normalized to unit expression height.
/// Matches `connotes_core/scripts/train_online_hmer_onnx.py` bit-for-bit.
pub fn extract_kinematic_features(
    strokes: &[Vec<(f32, f32)>],
    max_points: usize,
) -> (Vec<f32>, usize) {
    let mut min_x = f32::INFINITY;
    let mut min_y = f32::INFINITY;
    let mut max_x = f32::NEG_INFINITY;
    let mut max_y = f32::NEG_INFINITY;
    let mut total_len = 0.0_f32;

    for s in strokes {
        for (idx, &(x, y)) in s.iter().enumerate() {
            min_x = min_x.min(x);
            min_y = min_y.min(y);
            max_x = max_x.max(x);
            max_y = max_y.max(y);
            if idx > 0 {
                let (px, py) = s[idx - 1];
                total_len += ((x - px).powi(2) + (y - py).powi(2)).sqrt();
            }
        }
    }

    if !min_x.is_finite() || max_points == 0 {
        return (Vec::new(), 0);
    }

    let h = (max_y - min_y).max((max_x - min_x) * 0.2).max(1.0);
    let scale = 1.0 / h;
    let cx = 0.5 * (min_x + max_x);
    let cy = 0.5 * (min_y + max_y);

    // Target resampling step so total sequence fits cleanly within `max_points`
    let target_step = (total_len / (max_points as f32 * 0.85).max(1.0)).max(h * 0.035);

    // Collect resampled normalized points `(x, y, pen_up)`
    let mut pts: Vec<(f32, f32, f32)> = Vec::with_capacity(max_points.min(512));
    for s in strokes {
        if s.is_empty() {
            continue;
        }
        let mut resampled: Vec<(f32, f32)> = Vec::new();
        resampled.push(s[0]);
        let mut acc = 0.0_f32;
        for w in s.windows(2) {
            let (x0, y0) = w[0];
            let (x1, y1) = w[1];
            let seg = ((x1 - x0).powi(2) + (y1 - y0).powi(2)).sqrt();
            if seg < 1e-4 {
                continue;
            }
            let mut d = target_step - acc;
            while d <= seg {
                let t = (d / seg).clamp(0.0, 1.0);
                resampled.push((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t));
                d += target_step;
            }
            acc = seg - (d - target_step);
        }
        if let Some(&last) = s.last() {
            if let Some(&prev) = resampled.last() {
                if ((last.0 - prev.0).powi(2) + (last.1 - prev.1).powi(2)).sqrt() > 1e-3 {
                    resampled.push(last);
                }
            }
        }

        let n = resampled.len();
        for (i, &(x, y)) in resampled.iter().enumerate() {
            if pts.len() >= max_points {
                break;
            }
            let nx = (x - cx) * scale;
            let ny = (y - cy) * scale;
            let pen_up = if i + 1 == n { 1.0_f32 } else { 0.0_f32 };
            pts.push((nx, ny, pen_up));
        }
        if pts.len() >= max_points {
            break;
        }
    }

    let seq_len = pts.len();
    if seq_len == 0 {
        return (Vec::new(), 0);
    }

    let mut features = Vec::with_capacity(seq_len * ONLINE_FEATURE_DIM);
    let mut prev_theta = 0.0_f32;

    for i in 0..seq_len {
        let (x, y, pen_up) = pts[i];
        let (dx, dy) = if i == 0 {
            (0.0_f32, 0.0_f32)
        } else {
            (x - pts[i - 1].0, y - pts[i - 1].1)
        };
        let norm = (dx * dx + dy * dy).sqrt();
        let (sin_t, cos_t, theta) = if norm > 1e-5 {
            (dy / norm, dx / norm, dy.atan2(dx))
        } else {
            (0.0_f32, 1.0_f32, prev_theta)
        };
        let mut dtheta = theta - prev_theta;
        while dtheta > std::f32::consts::PI {
            dtheta -= 2.0 * std::f32::consts::PI;
        }
        while dtheta < -std::f32::consts::PI {
            dtheta += 2.0 * std::f32::consts::PI;
        }
        let kappa = if i == 0 || (i > 0 && pts[i - 1].2 > 0.5) {
            0.0_f32
        } else {
            (dtheta / std::f32::consts::PI).clamp(-1.0, 1.0)
        };
        prev_theta = theta;

        features.push(dx.clamp(-4.0, 4.0));
        features.push(dy.clamp(-4.0, 4.0));
        features.push(sin_t);
        features.push(cos_t);
        features.push(kappa);
        features.push(pen_up);
    }

    (features, seq_len)
}

#[cfg(feature = "hwr-onnx")]
mod ort_online_impl {
    use super::*;
    use crate::hwr::cas_reranker::{rerank_beam_candidates, BeamCandidate};
    use ort::session::Session;
    use ort::value::Tensor;
    use std::path::PathBuf;
    use std::sync::{Mutex, OnceLock};

    const ONLINE_MAX_TOKENS: usize = 128;
    const ONLINE_BEAM_WIDTH: usize = 4;
    const ONLINE_BEAM_MARGIN: f64 = 2.2;

    struct CachedOnlineModel {
        model_dir: PathBuf,
        encoder: Session,
        decoder: Session,
        id_to_token: Vec<String>,
        bos_id: i64,
        eos_id: i64,
        skip_special_max_id: i64,
    }

    static ONLINE_CACHE: OnceLock<Mutex<Option<CachedOnlineModel>>> = OnceLock::new();

    fn load_vocab(tok_path: &Path) -> Result<(Vec<String>, i64, i64, i64), String> {
        let raw = std::fs::read_to_string(tok_path)
            .map_err(|e| format!("Falha ao ler tokenizer.json online: {e}"))?;
        let json: serde_json::Value = serde_json::from_str(&raw)
            .map_err(|e| format!("tokenizer.json online invalido: {e}"))?;
        let vocab_obj = json["vocab"]
            .as_object()
            .or_else(|| json["model"]["vocab"].as_object())
            .ok_or_else(|| "Campo vocab ausente no tokenizer.json online".to_string())?;
        let max_id = vocab_obj
            .values()
            .filter_map(|v| v.as_u64())
            .max()
            .unwrap_or(0) as usize;
        let mut id_to_token = vec![String::new(); max_id + 1];
        for (tok, id_v) in vocab_obj {
            if let Some(id) = id_v.as_u64() {
                if (id as usize) < id_to_token.len() {
                    id_to_token[id as usize] = tok.clone();
                }
            }
        }
        let bos_id = json["bos_token_id"].as_i64().unwrap_or(1);
        let eos_id = json["eos_token_id"].as_i64().unwrap_or(2);
        let skip_max = json["skip_special_max_id"].as_i64().unwrap_or(3);
        Ok((id_to_token, bos_id, eos_id, skip_max))
    }

    fn get_or_load_online_model(
        model_dir: &str,
    ) -> Result<std::sync::MutexGuard<'static, Option<CachedOnlineModel>>, String> {
        let env = crate::hwr::onnx_backend::ensure_ort_initialized()?;
        let mutex = ONLINE_CACHE.get_or_init(|| Mutex::new(None));
        let mut guard = mutex
            .lock()
            .map_err(|_| "Lock do cache Online HMER corrompido".to_string())?;

        let req_path = PathBuf::from(model_dir);
        if guard.as_ref().is_some_and(|m| m.model_dir == req_path) {
            return Ok(guard);
        }

        let enc_path = req_path.join("online_encoder.onnx");
        let dec_path = req_path.join("online_decoder.onnx");
        let tok_path = req_path.join("tokenizer.json");

        let (id_to_token, bos_id, eos_id, skip_special_max_id) = load_vocab(&tok_path)?;
        let encoder = Session::builder(env)
            .map_err(|e| format!("Online encoder builder: {e}"))?
            .with_intra_threads(4)
            .map_err(|e| format!("Online encoder threads: {e}"))?
            .commit_from_file(&enc_path)
            .map_err(|e| format!("Erro ao carregar online_encoder.onnx: {e}"))?;

        let decoder = Session::builder(env)
            .map_err(|e| format!("Online decoder builder: {e}"))?
            .with_intra_threads(4)
            .map_err(|e| format!("Online decoder threads: {e}"))?
            .commit_from_file(&dec_path)
            .map_err(|e| format!("Erro ao carregar online_decoder.onnx: {e}"))?;

        *guard = Some(CachedOnlineModel {
            model_dir: req_path,
            encoder,
            decoder,
            id_to_token,
            bos_id,
            eos_id,
            skip_special_max_id,
        });
        Ok(guard)
    }

    fn top_k_lp(logits: &[f32], k: usize) -> Vec<(usize, f64)> {
        if logits.is_empty() || k == 0 {
            return Vec::new();
        }
        let mut max_v = f32::NEG_INFINITY;
        for &v in logits {
            if v.is_finite() && v > max_v {
                max_v = v;
            }
        }
        if !max_v.is_finite() {
            return vec![(0, -10.0)];
        }
        let mut sum_exp = 0.0_f64;
        for &v in logits {
            if v.is_finite() {
                sum_exp += ((v - max_v) as f64).exp();
            }
        }
        let log_z = if sum_exp > 0.0 { sum_exp.ln() } else { 0.0 };
        let mut top: Vec<(usize, f32)> = Vec::with_capacity(k + 1);
        for (i, &v) in logits.iter().enumerate() {
            if !v.is_finite() {
                continue;
            }
            if top.len() < k || v > top.last().unwrap().1 {
                top.push((i, v));
                top.sort_by(|a, b| b.1.total_cmp(&a.1));
                if top.len() > k {
                    top.pop();
                }
            }
        }
        top.into_iter()
            .map(|(i, v)| (i, ((v - max_v) as f64) - log_z))
            .collect()
    }

    pub fn recognize_online_with_ort(
        model_dir: &str,
        strokes: &[Vec<(f32, f32)>],
    ) -> Result<HwrOutput, String> {
        let (features, seq_len) = extract_kinematic_features(strokes, MAX_ONLINE_POINTS);
        if seq_len == 0 {
            return Ok(HwrOutput {
                latex: String::new(),
                confidence: 0.0,
                detected_degrees: false,
                detected_geometry: None,
                engine: "rust_ort_online_hmer".to_string(),
                alternatives: Vec::new(),
                error: None,
            });
        }

        let mut guard = get_or_load_online_model(model_dir)?;
        let model = guard
            .as_mut()
            .ok_or_else(|| "Modelo Online HMER nao carregado".to_string())?;

        let feat_tensor = Tensor::from_array(([1usize, seq_len, ONLINE_FEATURE_DIM], features))
            .map_err(|e| format!("Shape stroke_features: {e}"))?;

        let enc_tensor = {
            let enc_out = model
                .encoder
                .run(ort::inputs!["stroke_features" => feat_tensor])
                .map_err(|e| format!("Falha no online_encoder.onnx: {e}"))?;
            let (shape, slice) = enc_out[0]
                .try_extract_tensor::<f32>()
                .map_err(|e| format!("Saida online_encoder invalida: {e}"))?;
            let dims: Vec<usize> = shape.iter().map(|&d| d.max(0) as usize).collect();
            Tensor::from_array((dims, slice.to_vec()))
                .map_err(|e| format!("Tensor encoder_hidden_states: {e}"))?
        };

        #[derive(Clone)]
        struct OnlineBeam {
            tokens: Vec<i64>,
            log_prob_sum: f64,
            prob_count: usize,
            repeat_run: usize,
        }

        let mut active = vec![OnlineBeam {
            tokens: vec![model.bos_id],
            log_prob_sum: 0.0,
            prob_count: 0,
            repeat_run: 0,
        }];
        let mut finished: Vec<OnlineBeam> = Vec::with_capacity(ONLINE_BEAM_WIDTH);

        for _ in 0..ONLINE_MAX_TOKENS {
            if active.is_empty() {
                break;
            }
            let mut next_cands = Vec::with_capacity(active.len() * ONLINE_BEAM_WIDTH);
            for beam in &active {
                let t_len = beam.tokens.len();
                let ids_tensor = Tensor::from_array(([1usize, t_len], beam.tokens.clone()))
                    .map_err(|e| format!("Shape input_ids online: {e}"))?;
                let dec_out = model
                    .decoder
                    .run(ort::inputs![
                        "input_ids" => ids_tensor,
                        "encoder_hidden_states" => &enc_tensor
                    ])
                    .map_err(|e| format!("Falha no online_decoder.onnx: {e}"))?;
                let (shape, slice) = dec_out[0]
                    .try_extract_tensor::<f32>()
                    .map_err(|e| format!("Logits online invalidos: {e}"))?;
                let vocab_size = shape[shape.len() - 1] as usize;
                let step_logits = &slice[(t_len - 1) * vocab_size..t_len * vocab_size];
                let top_k = top_k_lp(step_logits, ONLINE_BEAM_WIDTH);
                let best_lp = top_k.first().map(|&(_, lp)| lp).unwrap_or(-10.0);

                for (rank, &(tok_idx, lp)) in top_k.iter().enumerate() {
                    if rank > 0 && lp < best_lp - ONLINE_BEAM_MARGIN {
                        break;
                    }
                    let next_id = tok_idx as i64;
                    if next_id == model.eos_id {
                        finished.push(beam.clone());
                        continue;
                    }
                    let repeat_run = if beam.tokens.last().copied() == Some(next_id) {
                        beam.repeat_run + 1
                    } else {
                        0
                    };
                    if repeat_run >= 12 {
                        finished.push(beam.clone());
                        continue;
                    }
                    let mut next_toks = beam.tokens.clone();
                    next_toks.push(next_id);
                    next_cands.push(OnlineBeam {
                        tokens: next_toks,
                        log_prob_sum: beam.log_prob_sum + lp,
                        prob_count: beam.prob_count + 1,
                        repeat_run,
                    });
                }
            }
            next_cands.sort_by(|a, b| {
                let sa = a.log_prob_sum / (a.prob_count.max(1) as f64);
                let sb = b.log_prob_sum / (b.prob_count.max(1) as f64);
                sb.total_cmp(&sa)
            });
            next_cands.truncate(ONLINE_BEAM_WIDTH);
            active = next_cands;
            if finished.len() >= ONLINE_BEAM_WIDTH {
                break;
            }
        }

        let mut all = finished;
        all.extend(active);
        let candidates: Vec<BeamCandidate> = all
            .into_iter()
            .filter_map(|b| {
                let avg_lp = if b.prob_count > 0 {
                    b.log_prob_sum / b.prob_count as f64
                } else {
                    -10.0
                };
                let parts: Vec<&str> = b.tokens[1..]
                    .iter()
                    .filter(|&&id| id > model.skip_special_max_id)
                    .filter_map(|&id| model.id_to_token.get(id as usize).map(|s| s.as_str()))
                    .filter(|s| !s.is_empty())
                    .collect();
                let latex = parts.join(" ").replace("  ", " ").trim().to_string();
                if latex.is_empty() {
                    None
                } else {
                    Some(BeamCandidate {
                        latex,
                        avg_log_prob: avg_lp,
                        confidence: (avg_lp.exp() as f32).clamp(0.0, 1.0),
                    })
                }
            })
            .collect();

        let reranked = rerank_beam_candidates(&candidates, strokes);
        let detected_degrees =
            reranked.best_latex.contains(r"\circ") || reranked.best_latex.contains('°');

        Ok(HwrOutput {
            latex: reranked.best_latex,
            confidence: reranked.confidence,
            detected_degrees,
            detected_geometry: None,
            engine: "rust_ort_online_hmer".to_string(),
            alternatives: reranked.alternatives,
            error: None,
        })
    }
}

#[cfg(feature = "hwr-onnx")]
pub use ort_online_impl::recognize_online_with_ort;

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn extracts_six_channel_kinematic_features_with_pen_up_markers() {
        let strokes = vec![
            vec![(0.0, 0.0), (50.0, 0.0), (100.0, 0.0)],
            vec![(50.0, -50.0), (50.0, 50.0)],
        ];
        let (feats, seq_len) = extract_kinematic_features(&strokes, 128);
        assert!(seq_len >= 4);
        assert_eq!(feats.len(), seq_len * ONLINE_FEATURE_DIM);
        // At least 2 pen_up markers (one at end of each stroke)
        let pen_ups = (0..seq_len)
            .filter(|&i| feats[i * ONLINE_FEATURE_DIM + 5] > 0.5)
            .count();
        assert_eq!(pen_ups, 2);
        // All features finite
        assert!(feats.iter().all(|v| v.is_finite()));
    }

    #[test]
    fn empty_strokes_yield_zero_features() {
        let (feats, seq_len) = extract_kinematic_features(&[], 128);
        assert_eq!(seq_len, 0);
        assert!(feats.is_empty());
    }
}
