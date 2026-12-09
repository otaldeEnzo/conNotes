use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use serde::{Deserialize, Serialize};

/// Result returned by any math handwriting recognition backend.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
pub struct HwrOutput {
    pub latex: String,
    pub confidence: f32,
    pub detected_degrees: bool,
    pub detected_geometry: Option<String>,
    pub engine: String,
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub alternatives: Vec<String>,
    #[serde(default)]
    pub error: Option<String>,
}

/// Probes a `path_provider` model directory for quantized ONNX Image-to-LaTeX assets.
pub struct OnnxModelProbe;

impl OnnxModelProbe {
    pub fn is_model_available(model_dir: Option<&str>) -> bool {
        let Some(dir) = model_dir else {
            return false;
        };
        let path = Path::new(dir);
        if !path.is_dir() {
            return false;
        }
        let enc = path.join("encoder.onnx");
        let dec = path.join("decoder.onnx");
        let tok = path.join("tokenizer.json");
        is_non_empty_file(&enc) && is_non_empty_file(&dec) && is_non_empty_file(&tok)
    }
}

fn is_non_empty_file(path: &Path) -> bool {
    path.is_file()
        && std::fs::metadata(path)
            .map(|m| m.len() > 1024)
            .unwrap_or(false)
}

#[cfg(feature = "hwr-onnx")]
mod ort_impl {
    use super::*;
    use ort::environment::Environment;
    use ort::session::Session;
    use ort::value::Tensor;
    use std::collections::HashMap;

    const MAX_DECODE_TOKENS: usize = 128;
    const BEAM_WIDTH: usize = 2;
    const BEAM_PRUNE_MARGIN: f64 = 1.1;

    #[derive(Clone, Copy, Debug, PartialEq, Eq)]
    pub(super) enum ModelKind {
        UniMerNetSmall,
        MathWritingTrOcr,
        TexTeller,
        Pix2TextMfr,
        TexifyLegacy,
    }

    #[derive(Clone, Copy, Debug)]
    pub(super) struct ModelProfile {
        kind: ModelKind,
        img_w: usize,
        img_h: usize,
        channels: usize,
        mean: [f32; 3],
        std: [f32; 3],
        decoder_start_id: i64,
        eos_id: i64,
        skip_special_max_id: i64,
        direct_resize: bool,
        engine_name: &'static str,
    }

    impl ModelProfile {
        pub(super) fn for_kind(kind: ModelKind) -> Self {
            match kind {
                ModelKind::UniMerNetSmall => Self {
                    kind,
                    img_w: 672,
                    img_h: 192,
                    channels: 3,
                    mean: [0.485, 0.456, 0.406],
                    std: [0.229, 0.224, 0.225],
                    decoder_start_id: 0,
                    eos_id: 2,
                    skip_special_max_id: 2,
                    direct_resize: false,
                    engine_name: "rust_ort_unimernet",
                },
                ModelKind::MathWritingTrOcr => Self {
                    kind,
                    img_w: 384,
                    img_h: 384,
                    channels: 3,
                    mean: [0.5, 0.5, 0.5],
                    std: [0.5, 0.5, 0.5],
                    decoder_start_id: 2,
                    eos_id: 2,
                    skip_special_max_id: 2,
                    direct_resize: false,
                    engine_name: "rust_ort_mathwriting",
                },
                ModelKind::TexTeller => Self {
                    kind,
                    img_w: 448,
                    img_h: 448,
                    channels: 1,
                    mean: [0.9545467, 0.9545467, 0.9545467],
                    std: [0.15394445, 0.15394445, 0.15394445],
                    decoder_start_id: 0,
                    eos_id: 2,
                    skip_special_max_id: 2,
                    direct_resize: false,
                    engine_name: "rust_ort_texteller",
                },
                ModelKind::Pix2TextMfr => Self {
                    kind,
                    img_w: 384,
                    img_h: 384,
                    channels: 3,
                    mean: [0.5, 0.5, 0.5],
                    std: [0.5, 0.5, 0.5],
                    decoder_start_id: 1,
                    eos_id: 2,
                    skip_special_max_id: 4,
                    direct_resize: false,
                    engine_name: "rust_ort_pix2text",
                },
                ModelKind::TexifyLegacy => Self {
                    kind,
                    img_w: 420,
                    img_h: 420,
                    channels: 3,
                    mean: [0.485, 0.456, 0.406],
                    std: [0.229, 0.224, 0.225],
                    decoder_start_id: 0,
                    eos_id: 2,
                    skip_special_max_id: 2,
                    direct_resize: false,
                    engine_name: "rust_ort_onnx",
                },
            }
        }

        fn detect(
            model_dir: &Path,
            vocab_len: usize,
            enc_h: Option<usize>,
            enc_w: Option<usize>,
            enc_c: Option<usize>,
        ) -> Self {
            let mut explicit_kind = None;
            let profile_path = model_dir.join("model_profile.json");
            if let Ok(raw) = std::fs::read_to_string(&profile_path) {
                if let Ok(v) = serde_json::from_str::<serde_json::Value>(&raw) {
                    explicit_kind = match v["profile"].as_str() {
                        Some("unimernet_small") => Some(ModelKind::UniMerNetSmall),
                        Some("mathwriting_trocr") => Some(ModelKind::MathWritingTrOcr),
                        Some("texteller") => Some(ModelKind::TexTeller),
                        Some("pix2text_mfr") => Some(ModelKind::Pix2TextMfr),
                        Some("texify_legacy") => Some(ModelKind::TexifyLegacy),
                        _ => None,
                    };
                }
            }

            let dir_lower = model_dir.to_string_lossy().to_lowercase();
            let kind = explicit_kind.unwrap_or_else(|| {
                if (enc_h == Some(192) && enc_w == Some(672)) || dir_lower.contains("unimernet") {
                    ModelKind::UniMerNetSmall
                } else if dir_lower.contains("texteller")
                    || (enc_c == Some(1) && enc_h == Some(448) && enc_w == Some(448))
                {
                    ModelKind::TexTeller
                } else if dir_lower.contains("mathwriting")
                    || dir_lower.contains("latex_finetuned")
                    || (vocab_len > 50_000 && enc_h == Some(384))
                {
                    ModelKind::MathWritingTrOcr
                } else if vocab_len <= 4000 {
                    ModelKind::Pix2TextMfr
                } else {
                    ModelKind::TexifyLegacy
                }
            });

            let mut profile = Self::for_kind(kind);
            if let Some(c) = enc_c.filter(|&c| c == 1 || c == 3) {
                profile.channels = c;
            }
            if let Some(h) = enc_h.filter(|&h| h >= 32) {
                profile.img_h = h;
            }
            if let Some(w) = enc_w.filter(|&w| w >= 32) {
                profile.img_w = w;
            }
            profile
        }
    }

    struct CachedOrtModel {
        model_dir: String,
        encoder: Session,
        decoder: Session,
        decoder_with_past: Option<Session>,
        id_to_token: HashMap<i64, String>,
        is_metaspace_tokenizer: bool,
        profile: ModelProfile,
        needs_encoder_attention_mask: bool,
        needs_use_cache_branch: bool,
    }

    static ORT_ENV: OnceLock<Result<Environment, String>> = OnceLock::new();
    static ORT_CACHE: OnceLock<Mutex<Option<CachedOrtModel>>> = OnceLock::new();

    fn get_ort_env() -> Result<&'static Environment, String> {
        let res = ORT_ENV.get_or_init(|| {
            let dylib = find_onnxruntime_dylib();
            if let Some(path) = dylib {
                ort::init_from(path.to_string_lossy().as_ref())
                    .map_err(|e| format!("Falha ao carregar onnxruntime em {:?}: {e}", path))?
                    .build()
                    .map_err(|e| format!("Falha ao inicializar onnxruntime: {e}"))
            } else {
                ort::init()
                    .build()
                    .map_err(|e| format!("Falha ao inicializar onnxruntime: {e}"))
            }
        });
        res.as_ref().map_err(|e| e.clone())
    }

    fn find_onnxruntime_dylib() -> Option<PathBuf> {
        let lib_name = if cfg!(target_os = "windows") {
            "onnxruntime.dll"
        } else if cfg!(target_os = "macos") {
            "libonnxruntime.dylib"
        } else {
            "libonnxruntime.so"
        };

        let mut candidates = Vec::new();
        if let Ok(exe) = std::env::current_exe() {
            if let Some(dir) = exe.parent() {
                candidates.push(dir.join(lib_name));
            }
        }
        candidates.push(PathBuf::from(format!("connotes_core/target/release/{lib_name}")));
        candidates.push(PathBuf::from(format!("connotes_core/target/debug/{lib_name}")));
        candidates.push(PathBuf::from(format!("../connotes_core/target/release/{lib_name}")));
        candidates.push(PathBuf::from(format!("../connotes_core/target/debug/{lib_name}")));
        candidates.push(PathBuf::from(format!("target/release/{lib_name}")));
        candidates.push(PathBuf::from(format!("target/debug/{lib_name}")));

        candidates.into_iter().find(|p| p.is_file())
    }

    fn extract_encoder_nchw(encoder: &Session) -> (Option<usize>, Option<usize>, Option<usize>) {
        if let Some(shape) = encoder
            .inputs()
            .first()
            .and_then(|inp| inp.dtype().tensor_shape())
        {
            if shape.len() == 4 {
                let c = (shape[1] > 0).then_some(shape[1] as usize);
                let h = (shape[2] > 0).then_some(shape[2] as usize);
                let w = (shape[3] > 0).then_some(shape[3] as usize);
                return (c, h, w);
            }
        }
        (None, None, None)
    }

    fn get_or_load_model(
        model_dir: &str,
    ) -> Result<std::sync::MutexGuard<'static, Option<CachedOrtModel>>, String> {
        let env = get_ort_env()?;
        let cache = ORT_CACHE.get_or_init(|| Mutex::new(None));
        let mut guard = cache
            .lock()
            .unwrap_or_else(|poisoned| poisoned.into_inner());

        let needs_load = guard
            .as_ref()
            .map(|c| c.model_dir != model_dir)
            .unwrap_or(true);

        if needs_load {
            let dir = Path::new(model_dir);
            let encoder_path = dir.join("encoder.onnx");
            let decoder_path = dir.join("decoder.onnx");
            let tokenizer_path = dir.join("tokenizer.json");

            let tok_raw = std::fs::read_to_string(&tokenizer_path)
                .map_err(|e| format!("Erro ao ler tokenizer.json: {e}"))?;
            let (id_to_token, is_metaspace_tokenizer) = parse_tokenizer_vocab(&tok_raw)?;

            let encoder = Session::builder(env)
                .map_err(|e| format!("Erro ORT builder: {e}"))?
                .with_intra_threads(4)
                .map_err(|e| format!("Erro ORT threads: {e}"))?
                .commit_from_file(&encoder_path)
                .map_err(|e| format!("Erro ao carregar encoder.onnx: {e}"))?;

            let (enc_c, enc_h, enc_w) = extract_encoder_nchw(&encoder);
            let profile = ModelProfile::detect(dir, id_to_token.len(), enc_h, enc_w, enc_c);

            let decoder = Session::builder(env)
                .map_err(|e| format!("Erro ORT builder: {e}"))?
                .with_intra_threads(4)
                .map_err(|e| format!("Erro ORT threads: {e}"))?
                .commit_from_file(&decoder_path)
                .map_err(|e| format!("Erro ao carregar decoder.onnx: {e}"))?;

            let decoder_past_path = dir.join("decoder_with_past.onnx");
            let decoder_with_past = if is_non_empty_file(&decoder_past_path) {
                Some(
                    Session::builder(env)
                        .map_err(|e| format!("Erro ORT builder: {e}"))?
                        .with_intra_threads(4)
                        .map_err(|e| format!("Erro ORT threads: {e}"))?
                        .commit_from_file(&decoder_past_path)
                        .map_err(|e| format!("Erro ao carregar decoder_with_past.onnx: {e}"))?,
                )
            } else {
                None
            };

            let needs_encoder_attention_mask = decoder
                .inputs()
                .iter()
                .any(|inp| inp.name() == "encoder_attention_mask");
            let needs_use_cache_branch = decoder
                .inputs()
                .iter()
                .any(|inp| inp.name() == "use_cache_branch");

            *guard = Some(CachedOrtModel {
                model_dir: model_dir.to_string(),
                encoder,
                decoder,
                decoder_with_past,
                id_to_token,
                is_metaspace_tokenizer,
                profile,
                needs_encoder_attention_mask,
                needs_use_cache_branch,
            });
        }

        Ok(guard)
    }

    pub fn ensure_ort_initialized() -> Result<&'static Environment, String> {
        get_ort_env()
    }

    pub fn recognize_with_ort(
        model_dir: &str,
        strokes: &[Vec<(f32, f32)>],
        rgba: Option<(&[u8], usize, usize)>,
    ) -> Result<HwrOutput, String> {
        let (profile, needs_mask, needs_cache_branch, enc_input_name) = {
            let guard = get_or_load_model(model_dir)?;
            let m = guard
                .as_ref()
                .ok_or_else(|| "Modelo ONNX nao carregado".to_string())?;
            let enc_in = m
                .encoder
                .inputs()
                .first()
                .map(|i| i.name().to_string())
                .unwrap_or_else(|| "pixel_values".to_string());
            (
                m.profile,
                m.needs_encoder_attention_mask,
                m.needs_use_cache_branch,
                enc_in,
            )
        };

        if let Some((bytes, w, h)) = rgba {
            let pixel_vec = preprocess_rgba_for_model(bytes, w, h, profile)?;
            let mut guard = get_or_load_model(model_dir)?;
            let model = guard
                .as_mut()
                .ok_or_else(|| "Modelo ONNX nao carregado".to_string())?;
            let beams = run_single_ort_inference(
                model,
                &enc_input_name,
                profile,
                needs_mask,
                needs_cache_branch,
                pixel_vec,
            )?;
            let reranked = crate::hwr::cas_reranker::rerank_beam_candidates(&beams, &[]);
            let latex = reranked.best_latex;
            let confidence = reranked.confidence;
            let detected_degrees = latex.contains(r"\circ") || latex.contains('°');
            return Ok(HwrOutput {
                latex,
                confidence,
                detected_degrees,
                detected_geometry: None,
                engine: profile.engine_name.to_string(),
                alternatives: reranked.alternatives,
                error: None,
            });
        }

        let split_plan = split_wide_strokes_into_chunks(strokes, profile);
        let mut guard = get_or_load_model(model_dir)?;
        let model = guard
            .as_mut()
            .ok_or_else(|| "Modelo ONNX nao carregado".to_string())?;

        let (latex, confidence, alternatives) = match split_plan {
            StrokeSplitPlan::Single => {
                let pixel_vec = rasterize_strokes_for_model(strokes, profile);
                let beams = run_single_ort_inference(
                    model,
                    &enc_input_name,
                    profile,
                    needs_mask,
                    needs_cache_branch,
                    pixel_vec,
                )?;
                let reranked = crate::hwr::cas_reranker::rerank_beam_candidates(&beams, strokes);
                (reranked.best_latex, reranked.confidence, reranked.alternatives)
            }
            StrokeSplitPlan::Equation(lhs_strokes, rhs_strokes) => {
                let lhs_px = rasterize_strokes_for_model(&lhs_strokes, profile);
                let rhs_px = rasterize_strokes_for_model(&rhs_strokes, profile);
                let lhs_beams = run_single_ort_inference(
                    model,
                    &enc_input_name,
                    profile,
                    needs_mask,
                    needs_cache_branch,
                    lhs_px,
                )?;
                let rhs_beams = run_single_ort_inference(
                    model,
                    &enc_input_name,
                    profile,
                    needs_mask,
                    needs_cache_branch,
                    rhs_px,
                )?;
                let lhs_res = crate::hwr::cas_reranker::rerank_beam_candidates(&lhs_beams, &lhs_strokes);
                let rhs_res = crate::hwr::cas_reranker::rerank_beam_candidates(&rhs_beams, &rhs_strokes);
                let lhs_tex = lhs_res.best_latex;
                let rhs_tex = rhs_res.best_latex;
                let combined = match (lhs_tex.is_empty(), rhs_tex.is_empty()) {
                    (false, false) => format!("{lhs_tex} = {rhs_tex}"),
                    (false, true) => lhs_tex.clone(),
                    (true, false) => rhs_tex.clone(),
                    (true, true) => String::new(),
                };
                let mut eq_alts = Vec::new();
                if !rhs_tex.is_empty() {
                    for alt_lhs in lhs_res.alternatives.iter().take(2) {
                        eq_alts.push(format!("{alt_lhs} = {rhs_tex}"));
                    }
                }
                if !lhs_tex.is_empty() {
                    for alt_rhs in rhs_res.alternatives.iter().take(1) {
                        eq_alts.push(format!("{lhs_tex} = {alt_rhs}"));
                    }
                }
                (
                    combined,
                    (0.5_f32 * (lhs_res.confidence + rhs_res.confidence)).clamp(0.0, 1.0),
                    eq_alts,
                )
            }
            StrokeSplitPlan::Chunks(chunks) => {
                let mut parts = Vec::with_capacity(chunks.len());
                let mut conf_sum = 0.0_f32;
                for chunk in &chunks {
                    let pixel_vec = rasterize_strokes_for_model(chunk, profile);
                    let beams = run_single_ort_inference(
                        model,
                        &enc_input_name,
                        profile,
                        needs_mask,
                        needs_cache_branch,
                        pixel_vec,
                    )?;
                    let reranked = crate::hwr::cas_reranker::rerank_beam_candidates(&beams, chunk);
                    if !reranked.best_latex.is_empty() {
                        parts.push(reranked.best_latex);
                        conf_sum += reranked.confidence;
                    }
                }
                let conf = if parts.is_empty() {
                    0.0
                } else {
                    (conf_sum / parts.len() as f32).clamp(0.0, 1.0)
                };
                (parts.join(" "), conf, Vec::new())
            }
        };
        let detected_degrees = latex.contains(r"\circ") || latex.contains('°');

        Ok(HwrOutput {
            latex,
            confidence,
            detected_degrees,
            detected_geometry: None,
            engine: profile.engine_name.to_string(),
            alternatives,
            error: None,
        })
    }

    fn finalize_beams(
        beams: Vec<(Vec<i64>, f64, usize)>,
        model: &CachedOrtModel,
        profile: ModelProfile,
    ) -> Vec<crate::hwr::cas_reranker::BeamCandidate> {
        let mut out = Vec::with_capacity(beams.len());
        let mut seen = std::collections::HashSet::new();
        for (token_ids, log_prob_sum, prob_count) in beams {
            let avg_lp = if prob_count > 0 {
                log_prob_sum / prob_count as f64
            } else {
                -10.0
            };
            let confidence = if prob_count > 0 {
                (avg_lp.exp() as f32).clamp(0.0, 1.0)
            } else {
                0.0
            };
            let raw_text = decode_bpe_tokens(
                &token_ids[1..],
                &model.id_to_token,
                profile.skip_special_max_id,
                model.is_metaspace_tokenizer,
            );
            let latex = sanitize_mfr_output(&raw_text, profile.kind);
            if !latex.is_empty() && seen.insert(latex.clone()) {
                out.push(crate::hwr::cas_reranker::BeamCandidate {
                    latex,
                    avg_log_prob: avg_lp,
                    confidence,
                });
            }
        }
        out
    }

    fn run_single_ort_inference(
        model: &mut CachedOrtModel,
        enc_input_name: &str,
        profile: ModelProfile,
        needs_mask: bool,
        needs_cache_branch: bool,
        pixel_vec: Vec<f32>,
    ) -> Result<Vec<crate::hwr::cas_reranker::BeamCandidate>, String> {
        let pixel_tensor = Tensor::from_array((
            [1usize, profile.channels, profile.img_h, profile.img_w],
            pixel_vec,
        ))
        .map_err(|e| format!("Erro ao criar tensor pixel_values: {e}"))?;

        // 1. Run encoder (`pixel_values` -> `last_hidden_state`) once and drop SessionOutputs before decoder borrow
        let (enc_seq_len, enc_tensor) = {
            let enc_outputs = model
                .encoder
                .run(ort::inputs![enc_input_name => pixel_tensor])
                .map_err(|e| format!("Falha no encoder ONNX: {e}"))?;

            let (enc_shape, enc_slice) = enc_outputs[0]
                .try_extract_tensor::<f32>()
                .map_err(|e| format!("Saida do encoder invalida: {e}"))?;
            let enc_dims: Vec<usize> = enc_shape.iter().map(|&d| d.max(0) as usize).collect();
            let seq = enc_dims.get(1).copied().unwrap_or(577).max(1);
            let tensor = Tensor::from_array((enc_dims, enc_slice.to_vec()))
                .map_err(|e| format!("Erro ao criar tensor encoder_hidden_states: {e}"))?;
            (seq, tensor)
        };

        let mask_tensor = if needs_mask {
            Some(
                Tensor::from_array(([1usize, enc_seq_len], vec![1i64; enc_seq_len]))
                    .map_err(|e| format!("Erro ao criar tensor encoder_attention_mask: {e}"))?,
            )
        } else {
            None
        };
        let cache_branch_tensor = if needs_cache_branch {
            Some(
                Tensor::from_array(([1usize], vec![false]))
                    .map_err(|e| format!("Erro ao criar tensor use_cache_branch: {e}"))?,
            )
        } else {
            None
        };

        // Resolve decoder input names dynamically across HF/UniMERNet/TrOCR exports
        let dec_ids_name = model
            .decoder
            .inputs()
            .iter()
            .find(|i| i.name() == "input_ids" || i.name() == "decoder_input_ids")
            .map(|i| i.name().to_string())
            .unwrap_or_else(|| "input_ids".to_string());
        let dec_enc_name = model
            .decoder
            .inputs()
            .iter()
            .find(|i| i.name() == "encoder_hidden_states" || i.name() == "encoder_outputs")
            .map(|i| i.name().to_string())
            .unwrap_or_else(|| "encoder_hidden_states".to_string());

        // 2. Dispatch KV-cached dual-session Beam Search vs stateless autoregressive Beam Search
        if model.decoder_with_past.is_some() {
            return run_kv_cached_decode(
                model,
                &enc_tensor,
                mask_tensor.as_ref(),
                profile,
                &dec_ids_name,
                &dec_enc_name,
            );
        }

        // Stateless autoregressive Beam Search (k = BEAM_WIDTH) with adaptive pruning and repeat guard
        #[derive(Clone)]
        struct StatelessBeam {
            tokens: Vec<i64>,
            log_prob_sum: f64,
            prob_count: usize,
            repeat_run: usize,
            finished: bool,
        }

        let mut active: Vec<StatelessBeam> = vec![StatelessBeam {
            tokens: vec![profile.decoder_start_id],
            log_prob_sum: 0.0,
            prob_count: 0,
            repeat_run: 0,
            finished: false,
        }];
        let mut finished: Vec<StatelessBeam> = Vec::with_capacity(BEAM_WIDTH);

        for _ in 0..MAX_DECODE_TOKENS {
            if active.is_empty() {
                break;
            }
            let mut next_candidates: Vec<StatelessBeam> =
                Vec::with_capacity(active.len() * BEAM_WIDTH);

            for beam in &active {
                let seq_len = beam.tokens.len();
                let ids_tensor = Tensor::from_array(([1usize, seq_len], beam.tokens.clone()))
                    .map_err(|e| format!("Shape input_ids: {e}"))?;

                let dec_outputs = match (&mask_tensor, &cache_branch_tensor) {
                    (Some(mask), Some(cb)) => model
                        .decoder
                        .run(ort::inputs![
                            dec_ids_name.as_str() => ids_tensor,
                            dec_enc_name.as_str() => &enc_tensor,
                            "encoder_attention_mask" => mask,
                            "use_cache_branch" => cb
                        ])
                        .map_err(|e| format!("Falha no decoder ONNX: {e}"))?,
                    (Some(mask), None) => model
                        .decoder
                        .run(ort::inputs![
                            dec_ids_name.as_str() => ids_tensor,
                            dec_enc_name.as_str() => &enc_tensor,
                            "encoder_attention_mask" => mask
                        ])
                        .map_err(|e| format!("Falha no decoder ONNX: {e}"))?,
                    (None, Some(cb)) => model
                        .decoder
                        .run(ort::inputs![
                            dec_ids_name.as_str() => ids_tensor,
                            dec_enc_name.as_str() => &enc_tensor,
                            "use_cache_branch" => cb
                        ])
                        .map_err(|e| format!("Falha no decoder ONNX: {e}"))?,
                    (None, None) => model
                        .decoder
                        .run(ort::inputs![
                            dec_ids_name.as_str() => ids_tensor,
                            dec_enc_name.as_str() => &enc_tensor
                        ])
                        .map_err(|e| format!("Falha no decoder ONNX: {e}"))?,
                };

                let (shape, slice) = dec_outputs[0]
                    .try_extract_tensor::<f32>()
                    .map_err(|e| format!("Saida logits invalida: {e}"))?;
                let vocab_size = shape[shape.len() - 1] as usize;
                let start = (seq_len - 1) * vocab_size;
                let step_logits = &slice[start..start + vocab_size];

                let top_k = top_k_log_probs(step_logits, BEAM_WIDTH);
                let best_lp = top_k.first().map(|&(_, lp)| lp).unwrap_or(-10.0);

                for (rank, &(tok_idx, lp)) in top_k.iter().enumerate() {
                    // Adaptive pruning: only branch beyond top-1 when genuinely uncertain
                    if rank > 0 && lp < best_lp - BEAM_PRUNE_MARGIN {
                        break;
                    }
                    let next_id = tok_idx as i64;
                    if next_id == profile.eos_id {
                        let mut done = beam.clone();
                        done.finished = true;
                        finished.push(done);
                        continue;
                    }
                    let prev_tok = beam.tokens.last().copied();
                    let repeat_run = if prev_tok == Some(next_id) {
                        beam.repeat_run + 1
                    } else {
                        0
                    };
                    if repeat_run >= 12 {
                        let mut done = beam.clone();
                        done.finished = true;
                        finished.push(done);
                        continue;
                    }
                    let mut next_tokens = beam.tokens.clone();
                    next_tokens.push(next_id);
                    next_candidates.push(StatelessBeam {
                        tokens: next_tokens,
                        log_prob_sum: beam.log_prob_sum + lp,
                        prob_count: beam.prob_count + 1,
                        repeat_run,
                        finished: false,
                    });
                }
            }

            next_candidates.sort_by(|a, b| {
                let sa = a.log_prob_sum / (a.prob_count.max(1) as f64);
                let sb = b.log_prob_sum / (b.prob_count.max(1) as f64);
                sb.total_cmp(&sa)
            });
            next_candidates.truncate(BEAM_WIDTH);
            active = next_candidates;

            if finished.len() >= BEAM_WIDTH {
                let worst_fin = finished
                    .iter()
                    .map(|b| b.log_prob_sum / (b.prob_count.max(1) as f64))
                    .fold(f64::INFINITY, f64::min);
                let best_act = active
                    .first()
                    .map(|b| b.log_prob_sum / (b.prob_count.max(1) as f64))
                    .unwrap_or(f64::NEG_INFINITY);
                if best_act < worst_fin - 0.5 {
                    break;
                }
            }
        }

        let mut all_beams = finished;
        all_beams.extend(active);
        all_beams.sort_by(|a, b| {
            let sa = a.log_prob_sum / (a.prob_count.max(1) as f64);
            let sb = b.log_prob_sum / (b.prob_count.max(1) as f64);
            sb.total_cmp(&sa)
        });
        let packed: Vec<(Vec<i64>, f64, usize)> = all_beams
            .into_iter()
            .map(|b| (b.tokens, b.log_prob_sum, b.prob_count))
            .collect();
        Ok(finalize_beams(packed, model, profile))
    }

    fn present_output_to_past_input(out_name: &str) -> String {
        if let Some(rest) = out_name.strip_prefix("present.") {
            format!("past_key_values.{rest}")
        } else if let Some(rest) = out_name.strip_prefix("present_") {
            format!("past_{rest}")
        } else {
            out_name.to_string()
        }
    }

    fn run_kv_cached_decode(
        model: &mut CachedOrtModel,
        enc_tensor: &ort::value::Tensor<f32>,
        mask_tensor: Option<&ort::value::Tensor<i64>>,
        profile: ModelProfile,
        dec_ids_name: &str,
        dec_enc_name: &str,
    ) -> Result<Vec<crate::hwr::cas_reranker::BeamCandidate>, String> {
        type KvSnapshot = HashMap<String, (Vec<usize>, Vec<f32>)>;

        #[derive(Clone)]
        struct KvBeam {
            tokens: Vec<i64>,
            log_prob_sum: f64,
            prob_count: usize,
            repeat_run: usize,
            kv: KvSnapshot,
        }

        let dec0_input_names: Vec<String> = model
            .decoder
            .inputs()
            .iter()
            .map(|i| i.name().to_string())
            .collect();
        let dec0_output_names: Vec<String> = model
            .decoder
            .outputs()
            .iter()
            .map(|o| o.name().to_string())
            .collect();

        let past_decoder = model
            .decoder_with_past
            .as_mut()
            .ok_or_else(|| "decoder_with_past ausente".to_string())?;
        let past_input_names: Vec<String> = past_decoder
            .inputs()
            .iter()
            .map(|i| i.name().to_string())
            .collect();
        let past_output_names: Vec<String> = past_decoder
            .outputs()
            .iter()
            .map(|o| o.name().to_string())
            .collect();

        let step0_ids = Tensor::from_array(([1usize, 1], vec![profile.decoder_start_id]))
            .map_err(|e| format!("Shape step0 input_ids: {e}"))?;
        let cache_false_tensor = Tensor::from_array(([1usize], vec![false]))
            .map_err(|e| format!("Shape use_cache_branch: {e}"))?;
        let cache_true_tensor = Tensor::from_array(([1usize], vec![true]))
            .map_err(|e| format!("Shape use_cache_branch: {e}"))?;

        let mut active: Vec<KvBeam> = Vec::with_capacity(BEAM_WIDTH);
        let mut finished: Vec<(Vec<i64>, f64, usize)> = Vec::with_capacity(BEAM_WIDTH);

        // Step 0: non-cached prompt step producing logits + initial KV states
        {
            let mut step0_inputs: Vec<(std::borrow::Cow<'_, str>, ort::session::SessionInputValue<'_>)> =
                Vec::with_capacity(dec0_input_names.len());
            for name in &dec0_input_names {
                if name == dec_ids_name {
                    step0_inputs.push((name.as_str().into(), (&step0_ids).into()));
                } else if name == dec_enc_name {
                    step0_inputs.push((name.as_str().into(), enc_tensor.into()));
                } else if name == "encoder_attention_mask" {
                    if let Some(mask) = mask_tensor {
                        step0_inputs.push((name.as_str().into(), mask.into()));
                    }
                } else if name == "use_cache_branch" {
                    step0_inputs.push((name.as_str().into(), (&cache_false_tensor).into()));
                } else {
                    return Err(format!("Entrada inesperada em step0 decoder: {name}"));
                }
            }

            let step0_out = model
                .decoder
                .run(step0_inputs)
                .map_err(|e| format!("Falha no step0 decoder ONNX: {e}"))?;

            let (shape, slice) = step0_out[0]
                .try_extract_tensor::<f32>()
                .map_err(|e| format!("Saida logits invalida em step0: {e}"))?;
            let vocab_size = shape[shape.len() - 1] as usize;
            let top_k = top_k_log_probs(&slice[..vocab_size], BEAM_WIDTH);
            let best_lp = top_k.first().map(|&(_, lp)| lp).unwrap_or(-10.0);

            let mut base_kv: KvSnapshot = HashMap::with_capacity(dec0_output_names.len());
            for k in 1..dec0_output_names.len() {
                let (kv_shape, kv_slice) = step0_out[k]
                    .try_extract_tensor::<f32>()
                    .map_err(|e| format!("Saida KV invalida em {}: {e}", dec0_output_names[k]))?;
                let dims: Vec<usize> = kv_shape.iter().map(|&d| d.max(0) as usize).collect();
                let key = present_output_to_past_input(&dec0_output_names[k]);
                base_kv.insert(key, (dims, kv_slice.to_vec()));
            }

            for (rank, &(tok_idx, lp)) in top_k.iter().enumerate() {
                if rank > 0 && lp < best_lp - BEAM_PRUNE_MARGIN {
                    break;
                }
                let next_id = tok_idx as i64;
                if next_id == profile.eos_id {
                    finished.push((vec![profile.decoder_start_id], 0.0, 0));
                } else {
                    active.push(KvBeam {
                        tokens: vec![profile.decoder_start_id, next_id],
                        log_prob_sum: lp,
                        prob_count: 1,
                        repeat_run: 0,
                        kv: base_kv.clone(),
                    });
                }
            }
        }

        // Steps 1..MAX_DECODE_TOKENS: KV-cached Beam Search
        for _ in 1..MAX_DECODE_TOKENS {
            if active.is_empty() {
                break;
            }
            let mut next_candidates: Vec<KvBeam> = Vec::with_capacity(active.len() * BEAM_WIDTH);

            for beam in &active {
                let current_id = *beam.tokens.last().unwrap_or(&profile.decoder_start_id);
                let ids_tensor = Tensor::from_array(([1usize, 1], vec![current_id]))
                    .map_err(|e| format!("Shape step input_ids: {e}"))?;

                let mut kv_tensors: HashMap<String, ort::value::Tensor<f32>> =
                    HashMap::with_capacity(beam.kv.len());
                for (k, (dims, data)) in &beam.kv {
                    let t = Tensor::from_array((dims.clone(), data.clone()))
                        .map_err(|e| format!("Erro tensor KV: {e}"))?;
                    kv_tensors.insert(k.clone(), t);
                }

                let mut step_inputs: Vec<(
                    std::borrow::Cow<'_, str>,
                    ort::session::SessionInputValue<'_>,
                )> = Vec::with_capacity(past_input_names.len());
                for name in &past_input_names {
                    if name == dec_ids_name {
                        step_inputs.push((name.as_str().into(), (&ids_tensor).into()));
                    } else if name == dec_enc_name {
                        step_inputs.push((name.as_str().into(), enc_tensor.into()));
                    } else if name == "encoder_attention_mask" {
                        if let Some(mask) = mask_tensor {
                            step_inputs.push((name.as_str().into(), mask.into()));
                        }
                    } else if name == "use_cache_branch" {
                        step_inputs.push((name.as_str().into(), (&cache_true_tensor).into()));
                    } else if let Some(cached) = kv_tensors.get(name) {
                        step_inputs.push((name.as_str().into(), cached.into()));
                    } else {
                        return Err(format!("Entrada KV ausente no decoder_with_past: {name}"));
                    }
                }

                let step_out = past_decoder
                    .run(step_inputs)
                    .map_err(|e| format!("Falha no decoder_with_past ONNX: {e}"))?;

                let (shape, slice) = step_out[0]
                    .try_extract_tensor::<f32>()
                    .map_err(|e| format!("Saida logits invalida em step: {e}"))?;
                let vocab_size = shape[shape.len() - 1] as usize;
                let top_k = top_k_log_probs(&slice[..vocab_size], BEAM_WIDTH);
                let best_lp = top_k.first().map(|&(_, lp)| lp).unwrap_or(-10.0);

                let mut next_kv = beam.kv.clone();
                for k in 1..past_output_names.len() {
                    let (kv_shape, kv_slice) =
                        step_out[k].try_extract_tensor::<f32>().map_err(|e| {
                            format!("Saida KV invalida em {}: {e}", past_output_names[k])
                        })?;
                    let dims: Vec<usize> = kv_shape.iter().map(|&d| d.max(0) as usize).collect();
                    let key = present_output_to_past_input(&past_output_names[k]);
                    next_kv.insert(key, (dims, kv_slice.to_vec()));
                }

                for (rank, &(tok_idx, lp)) in top_k.iter().enumerate() {
                    if rank > 0 && lp < best_lp - BEAM_PRUNE_MARGIN {
                        break;
                    }
                    let next_id = tok_idx as i64;
                    if next_id == profile.eos_id {
                        finished.push((beam.tokens.clone(), beam.log_prob_sum, beam.prob_count));
                        continue;
                    }
                    let repeat_run = if next_id == current_id {
                        beam.repeat_run + 1
                    } else {
                        0
                    };
                    if repeat_run >= 12 {
                        finished.push((beam.tokens.clone(), beam.log_prob_sum, beam.prob_count));
                        continue;
                    }
                    let mut next_tokens = beam.tokens.clone();
                    next_tokens.push(next_id);
                    next_candidates.push(KvBeam {
                        tokens: next_tokens,
                        log_prob_sum: beam.log_prob_sum + lp,
                        prob_count: beam.prob_count + 1,
                        repeat_run,
                        kv: next_kv.clone(),
                    });
                }
            }

            next_candidates.sort_by(|a, b| {
                let sa = a.log_prob_sum / (a.prob_count.max(1) as f64);
                let sb = b.log_prob_sum / (b.prob_count.max(1) as f64);
                sb.total_cmp(&sa)
            });
            next_candidates.truncate(BEAM_WIDTH);
            active = next_candidates;

            if finished.len() >= BEAM_WIDTH {
                let worst_fin = finished
                    .iter()
                    .map(|b| b.1 / (b.2.max(1) as f64))
                    .fold(f64::INFINITY, f64::min);
                let best_act = active
                    .first()
                    .map(|b| b.log_prob_sum / (b.prob_count.max(1) as f64))
                    .unwrap_or(f64::NEG_INFINITY);
                if best_act < worst_fin - 0.5 {
                    break;
                }
            }
        }

        for b in active {
            finished.push((b.tokens, b.log_prob_sum, b.prob_count));
        }
        finished.sort_by(|a, b| {
            let sa = a.1 / (a.2.max(1) as f64);
            let sb = b.1 / (b.2.max(1) as f64);
            sb.total_cmp(&sa)
        });
        Ok(finalize_beams(finished, model, profile))
    }

    pub(super) enum StrokeSplitPlan {
        Single,
        Equation(Vec<Vec<(f32, f32)>>, Vec<Vec<(f32, f32)>>),
        Chunks(Vec<Vec<Vec<(f32, f32)>>>),
    }

    fn stroke_bbox(s: &[(f32, f32)]) -> (f32, f32, f32, f32) {
        let mut x0 = f32::INFINITY;
        let mut y0 = f32::INFINITY;
        let mut x1 = f32::NEG_INFINITY;
        let mut y1 = f32::NEG_INFINITY;
        for &(x, y) in s {
            x0 = x0.min(x);
            y0 = y0.min(y);
            x1 = x1.max(x);
            y1 = y1.max(y);
        }
        (x0, y0, x1, y1)
    }

    fn is_equals_cluster(
        indices: &[usize],
        strokes: &[Vec<(f32, f32)>],
        min_y: f32,
        total_h: f32,
    ) -> bool {
        if indices.len() != 2 {
            return false;
        }
        let (ax0, ay0, ax1, ay1) = stroke_bbox(&strokes[indices[0]]);
        let (bx0, by0, bx1, by1) = stroke_bbox(&strokes[indices[1]]);
        let aw = (ax1 - ax0).max(1.0);
        let ah = (ay1 - ay0).max(1.0);
        let bw = (bx1 - bx0).max(1.0);
        let bh = (by1 - by0).max(1.0);

        // Both strokes must be short horizontal bars
        if aw < ah * 1.8 || bw < bh * 1.8 {
            return false;
        }
        if aw < total_h * 0.08 || bw < total_h * 0.08 || aw > total_h * 1.0 || bw > total_h * 1.0 {
            return false;
        }
        let width_ratio = aw.min(bw) / aw.max(bw);
        if width_ratio < 0.45 {
            return false;
        }

        // Strong horizontal overlap and moderate vertical separation
        let overlap = (ax1.min(bx1) - ax0.max(bx0)).max(0.0);
        if overlap < aw.min(bw) * 0.5 {
            return false;
        }
        let cy_a = 0.5 * (ay0 + ay1);
        let cy_b = 0.5 * (by0 + by1);
        let dy = (cy_a - cy_b).abs();
        if dy < total_h * 0.035 || dy > total_h * 0.42 {
            return false;
        }

        // Near vertical mid-band of equation (excludes stacked fraction exponents)
        let mid_y = 0.5 * (cy_a + cy_b);
        mid_y >= min_y + total_h * 0.18 && mid_y <= min_y + total_h * 0.82
    }

    /// Splits very wide equations safely: rectangular models keep `W/H <= 8.5` intact,
    /// square models keep `W/H <= 5.8` intact, require `>= 3` strokes on both sides of `=`
    /// (preventing isolated single-term RHS like `\sqrt{x}`), and split non-equations only at `W/H > 7.5`.
    pub(super) fn split_wide_strokes_into_chunks(
        strokes: &[Vec<(f32, f32)>],
        profile: ModelProfile,
    ) -> StrokeSplitPlan {
        if strokes.len() < 3 {
            return StrokeSplitPlan::Single;
        }
        let mut min_x = f32::INFINITY;
        let mut min_y = f32::INFINITY;
        let mut max_x = f32::NEG_INFINITY;
        let mut max_y = f32::NEG_INFINITY;
        let mut spans: Vec<(f32, f32, usize)> = Vec::with_capacity(strokes.len());

        for (idx, s) in strokes.iter().enumerate() {
            if s.is_empty() {
                continue;
            }
            let (sx0, sy0, sx1, sy1) = stroke_bbox(s);
            min_x = min_x.min(sx0);
            min_y = min_y.min(sy0);
            max_x = max_x.max(sx1);
            max_y = max_y.max(sy1);
            spans.push((sx0, sx1, idx));
        }

        if !min_x.is_finite() || spans.len() < 3 {
            return StrokeSplitPlan::Single;
        }
        let w = (max_x - min_x).max(1.0);
        let h = (max_y - min_y).max(1.0);
        let aspect = w / h;
        let is_rectangular = profile.img_w > profile.img_h;
        if is_rectangular {
            if aspect <= 8.5 {
                return StrokeSplitPlan::Single;
            }
        } else if aspect <= 3.2 {
            return StrokeSplitPlan::Single;
        }

        spans.sort_by(|a, b| a.0.partial_cmp(&b.0).unwrap_or(std::cmp::Ordering::Equal));

        // Merge horizontally overlapping strokes into atomic X-clusters (never cuts fraction bars or radicals)
        let mut clusters: Vec<(f32, f32, Vec<usize>)> = Vec::new();
        for (sx0, sx1, idx) in spans {
            if let Some(last) = clusters.last_mut() {
                if sx0 <= last.1 + 1.0 {
                    last.1 = last.1.max(sx1);
                    last.2.push(idx);
                    continue;
                }
            }
            clusters.push((sx0, sx1, vec![idx]));
        }

        if clusters.len() < 3 {
            return StrokeSplitPlan::Single;
        }

        // Priority 1: Split cleanly at a top-level `=` sign when both sides have substantial ink
        let center_x = min_x + 0.5 * w;
        let mut best_eq_cluster: Option<(usize, f32)> = None;
        for (ci, c) in clusters.iter().enumerate().skip(1).take(clusters.len() - 2) {
            if is_equals_cluster(&c.2, strokes, min_y, h) {
                let dist = (0.5 * (c.0 + c.1) - center_x).abs();
                if best_eq_cluster.map_or(true, |(_, d)| dist < d) {
                    best_eq_cluster = Some((ci, dist));
                }
            }
        }
        if let Some((eq_idx, _)) = best_eq_cluster {
            let mut lhs = Vec::new();
            for c in &clusters[..eq_idx] {
                for &si in &c.2 {
                    lhs.push(strokes[si].clone());
                }
            }
            let mut rhs = Vec::new();
            for c in &clusters[(eq_idx + 1)..] {
                for &si in &c.2 {
                    rhs.push(strokes[si].clone());
                }
            }
            if lhs.len() >= 3 && rhs.len() >= 3 {
                return StrokeSplitPlan::Equation(lhs, rhs);
            }
        }

        // Priority 2: For wide non-equations (square: W/H > 3.2, rectangular: W/H > 8.5),
        // split into 2..=4 balanced chunks at the widest horizontal gaps so each chunk stays <= ~2.6 W/H
        // and preserves small punctuation (`.`, `,`) inside 448x448 ViT patches.
        let non_eq_threshold = if is_rectangular { 8.5 } else { 3.2 };
        if aspect <= non_eq_threshold || clusters.len() < 6 {
            return StrokeSplitPlan::Single;
        }
        let target_chunk_aspect = if is_rectangular { 6.5 } else { 2.6 };
        let desired_chunks = ((aspect / target_chunk_aspect).ceil() as usize)
            .clamp(2, 4)
            .min(clusters.len() / 2);

        // Pick (desired_chunks - 1) split indices near target X positions, favoring wider gaps.
        let mut split_indices: Vec<usize> = Vec::with_capacity(desired_chunks - 1);
        let mut prev_split = 0usize;
        for k in 1..desired_chunks {
            let target_x = min_x + w * (k as f32 / desired_chunks as f32);
            let search_window = w * (0.35 / desired_chunks as f32);
            let min_i = prev_split + 1;
            let max_i = clusters.len().saturating_sub(desired_chunks - k);
            if min_i >= max_i {
                break;
            }
            let mut best_i: Option<usize> = None;
            let mut best_score = f32::NEG_INFINITY;
            for i in min_i..max_i {
                let gap = (clusters[i].0 - clusters[i - 1].1).max(0.0);
                let gap_mid = 0.5 * (clusters[i - 1].1 + clusters[i].0);
                let dist = (gap_mid - target_x).abs();
                // Prefer gaps close to target_x, with bonus for wider horizontal whitespace
                let score = gap * 1.8 - dist * if dist <= search_window { 0.6 } else { 1.4 };
                if score > best_score {
                    best_score = score;
                    best_i = Some(i);
                }
            }
            if let Some(idx) = best_i {
                split_indices.push(idx);
                prev_split = idx;
            }
        }

        if split_indices.is_empty() {
            return StrokeSplitPlan::Single;
        }

        let mut raw_chunks: Vec<Vec<Vec<(f32, f32)>>> = Vec::with_capacity(split_indices.len() + 1);
        let mut start = 0usize;
        for &end in &split_indices {
            let mut chunk = Vec::new();
            for c in &clusters[start..end] {
                for &si in &c.2 {
                    chunk.push(strokes[si].clone());
                }
            }
            raw_chunks.push(chunk);
            start = end;
        }
        let mut tail = Vec::new();
        for c in &clusters[start..] {
            for &si in &c.2 {
                tail.push(strokes[si].clone());
            }
        }
        raw_chunks.push(tail);

        // Merge any tiny chunk (< 3 strokes) into its neighbor so isolated symbols never break recognition.
        let mut merged: Vec<Vec<Vec<(f32, f32)>>> = Vec::with_capacity(raw_chunks.len());
        for chunk in raw_chunks {
            if chunk.len() < 3 {
                if let Some(last) = merged.last_mut() {
                    last.extend(chunk);
                    continue;
                }
            }
            merged.push(chunk);
        }
        if merged.len() >= 2 && merged[0].len() < 3 {
            let first = merged.remove(0);
            let mut combined = first;
            combined.extend(merged[0].drain(..));
            merged[0] = combined;
        }

        if merged.len() >= 2 && merged.iter().all(|c| c.len() >= 3) {
            return StrokeSplitPlan::Chunks(merged);
        }
        StrokeSplitPlan::Single
    }

    #[allow(dead_code)]
    fn argmax_and_softmax_prob(logits: &[f32]) -> (usize, f32) {
        let top = top_k_log_probs(logits, 1);
        if let Some(&(id, lp)) = top.first() {
            (id, lp.exp() as f32)
        } else {
            (0, 0.0)
        }
    }

    pub(super) fn top_k_log_probs(logits: &[f32], k: usize) -> Vec<(usize, f64)> {
        if logits.is_empty() || k == 0 {
            return Vec::new();
        }
        let mut max_val = f32::NEG_INFINITY;
        for &v in logits {
            if v.is_finite() && v > max_val {
                max_val = v;
            }
        }
        if !max_val.is_finite() {
            return vec![(0, -10.0)];
        }
        let mut sum_exp = 0.0_f64;
        for &v in logits {
            if v.is_finite() {
                sum_exp += ((v - max_val) as f64).exp();
            }
        }
        let log_z = if sum_exp > 0.0 { sum_exp.ln() } else { 0.0 };

        let mut top: Vec<(usize, f32)> = Vec::with_capacity(k + 1);
        for (idx, &v) in logits.iter().enumerate() {
            if !v.is_finite() {
                continue;
            }
            if top.len() < k || v > top.last().unwrap().1 {
                top.push((idx, v));
                top.sort_by(|a, b| b.1.total_cmp(&a.1));
                if top.len() > k {
                    top.pop();
                }
            }
        }
        top.into_iter()
            .map(|(idx, v)| (idx, ((v - max_val) as f64) - log_z))
            .collect()
    }

    fn parse_tokenizer_vocab(tok_raw: &str) -> Result<(HashMap<i64, String>, bool), String> {
        let tok_json: serde_json::Value = serde_json::from_str(tok_raw)
            .map_err(|e| format!("tokenizer.json invalido: {e}"))?;
        let mut id_to_token = HashMap::new();
        let mut seen_metaspace = tok_json["decoder"]["type"].as_str() == Some("Metaspace")
            || tok_json["pre_tokenizer"]["type"].as_str() == Some("Metaspace");
        let mut seen_gpt2_g = false;
        if let Some(vocab) = tok_json["model"]["vocab"].as_object() {
            for (k, v) in vocab {
                if let Some(id) = v.as_i64() {
                    if k.contains('\u{2581}') {
                        seen_metaspace = true;
                    }
                    if k.contains('\u{0120}') {
                        seen_gpt2_g = true;
                    }
                    id_to_token.insert(id, k.clone());
                }
            }
        }
        if let Some(added) = tok_json["added_tokens"].as_array() {
            for item in added {
                if let (Some(id), Some(content)) = (item["id"].as_i64(), item["content"].as_str()) {
                    id_to_token.insert(id, content.to_string());
                }
            }
        }
        Ok((id_to_token, seen_metaspace && !seen_gpt2_g))
    }

    fn decode_bpe_tokens(
        ids: &[i64],
        id_to_token: &HashMap<i64, String>,
        skip_special_max_id: i64,
        is_metaspace_tokenizer: bool,
    ) -> String {
        let mut joined = String::new();
        for &id in ids {
            if id <= skip_special_max_id {
                continue;
            }
            if let Some(tok) = id_to_token.get(&id) {
                if matches!(tok.as_str(), "<s>" | "</s>" | "<pad>" | "<unk>") {
                    continue;
                }
                joined.push_str(tok);
            }
        }
        if is_metaspace_tokenizer {
            return joined.replace('\u{2581}', " ").trim().to_string();
        }
        // GPT-2 / RoBERTa byte-level BPE mapping (Ġ -> space, Ċ -> newline, etc.)
        let byte_table = build_gpt2_unicode_to_byte();
        let mut bytes = Vec::with_capacity(joined.len());
        for ch in joined.chars() {
            if let Some(&b) = byte_table.get(&ch) {
                bytes.push(b);
            } else {
                let mut tmp = [0u8; 4];
                let s = ch.encode_utf8(&mut tmp);
                bytes.extend_from_slice(s.as_bytes());
            }
        }
        String::from_utf8_lossy(&bytes).to_string()
    }

    fn build_gpt2_unicode_to_byte() -> HashMap<char, u8> {
        let mut bs: Vec<u8> = (b'!'..=b'~').collect();
        bs.extend(0xA1u8..=0xACu8);
        bs.extend(0xAEu8..=0xFFu8);
        let mut cs: Vec<u32> = bs.iter().map(|&b| b as u32).collect();
        let mut n = 0u32;
        for b in 0u8..=255u8 {
            if !bs.contains(&b) {
                bs.push(b);
                cs.push(256 + n);
                n += 1;
            }
        }
        let mut map = HashMap::with_capacity(256);
        for (b, c) in bs.into_iter().zip(cs.into_iter()) {
            if let Some(ch) = char::from_u32(c) {
                map.insert(ch, b);
            }
        }
        map
    }

    fn sanitize_mfr_output(raw: &str, kind: ModelKind) -> String {
        let mut s = raw.trim().to_string();
        loop {
            let t = s.trim();
            if t.starts_with("$$") && t.ends_with("$$") && t.len() >= 4 {
                s = t[2..t.len() - 2].to_string();
            } else if t.starts_with('$') && t.ends_with('$') && t.len() >= 2 {
                s = t[1..t.len() - 1].to_string();
            } else if t.starts_with(r"\[") && t.ends_with(r"\]") && t.len() >= 4 {
                s = t[2..t.len() - 2].to_string();
            } else if t.starts_with(r"\(") && t.ends_with(r"\)") && t.len() >= 4 {
                s = t[2..t.len() - 2].to_string();
            } else {
                break;
            }
        }

        if matches!(
            kind,
            ModelKind::Pix2TextMfr | ModelKind::UniMerNetSmall | ModelKind::MathWritingTrOcr
        ) {
            s = s
                .replace(r"\.", ".")
                .replace(r"\,", " ")
                .replace(r"\;", " ")
                .replace(r"\:", " ")
                .replace(r"\!", "")
                .replace(r"\displaystyle", "")
                .replace(r"\textstyle", "")
                .replace(r"\limits", "")
                .replace(r"\left(", "(")
                .replace(r"\right)", ")")
                .replace(r"\left[", "[")
                .replace(r"\right]", "]")
                .replace(r"\left|", "|")
                .replace(r"\right|", "|")
                .replace(r"\left\vert", r"\vert")
                .replace(r"\right\vert", r"\vert")
                .replace(r"\left.", "")
                .replace(r"\right.", "")
                .replace(r"\text{ }", " ")
                .replace(r"\text{}", "")
                .replace(r"\mathrm{ }", " ")
                .replace(r"\mathrm{}", "");

            // Strip redundant leading `^{ ... }` or `_{ ... }` wrapper emitted by TrOCR
            for prefix in ["^{", "_{"] {
                if let Some(after) = s.trim_start().strip_prefix(prefix) {
                    if let Some(end_idx) = after.rfind('}') {
                        if after[end_idx + 1..].trim().is_empty() {
                            s = after[..end_idx].to_string();
                        }
                    }
                }
            }

            // Compact spaced superscripts/subscripts: `^ { 2 }` -> `^{2}`
            s = compact_brace_spaces(&s, '^');
            s = compact_brace_spaces(&s, '_');
        }

        s = s.trim().to_string();
        // Strip leading exercise labels such as "(a)", "(b)", "a)", "b)"
        for prefix_len in [3usize, 2usize] {
            if s.len() > prefix_len {
                let bytes = s.as_bytes();
                if prefix_len == 3
                    && bytes[0] == b'('
                    && bytes[1].is_ascii_alphabetic()
                    && bytes[2] == b')'
                {
                    s = s[3..].trim().to_string();
                    break;
                }
                if prefix_len == 2 && bytes[0].is_ascii_alphabetic() && bytes[1] == b')' {
                    s = s[2..].trim().to_string();
                    break;
                }
            }
        }
        s.split_whitespace().collect::<Vec<_>>().join(" ")
    }

    fn compact_brace_spaces(input: &str, op: char) -> String {
        let mut out = String::with_capacity(input.len());
        let chars: Vec<char> = input.chars().collect();
        let mut i = 0;
        while i < chars.len() {
            if chars[i] == op {
                out.push(op);
                let mut j = i + 1;
                while j < chars.len() && chars[j].is_whitespace() {
                    j += 1;
                }
                if j < chars.len() && chars[j] == '{' {
                    i = j;
                    continue;
                }
            }
            out.push(chars[i]);
            i += 1;
        }
        out
    }

    /// Anti-aliased point-to-segment capsule drawer onto white-paper grayscale canvas (`0.0` = black ink).
    fn draw_aa_capsule(
        buf: &mut [f32],
        buf_w: usize,
        buf_h: usize,
        p0: (f32, f32),
        p1: (f32, f32),
        radius: f32,
    ) {
        let vx = p1.0 - p0.0;
        let vy = p1.1 - p0.1;
        let len_sq = vx * vx + vy * vy;
        let margin = (radius + 1.5).ceil() as i32;

        let min_x = (p0.0.min(p1.0).floor() as i32 - margin).max(0);
        let max_x = (p0.0.max(p1.0).ceil() as i32 + margin).min(buf_w as i32 - 1);
        let min_y = (p0.1.min(p1.1).floor() as i32 - margin).max(0);
        let max_y = (p0.1.max(p1.1).ceil() as i32 + margin).min(buf_h as i32 - 1);

        for py in min_y..=max_y {
            for px in min_x..=max_x {
                let fx = px as f32;
                let fy = py as f32;
                let d = if len_sq < 1e-6 {
                    ((fx - p0.0).powi(2) + (fy - p0.1).powi(2)).sqrt()
                } else {
                    let t = (((fx - p0.0) * vx + (fy - p0.1) * vy) / len_sq).clamp(0.0, 1.0);
                    let cx = p0.0 + t * vx;
                    let cy = p0.1 + t * vy;
                    ((fx - cx).powi(2) + (fy - cy).powi(2)).sqrt()
                };
                let alpha = ((radius + 0.75 - d) / 1.5).clamp(0.0, 1.0);
                if alpha > 0.0 {
                    let idx = (py as usize) * buf_w + (px as usize);
                    buf[idx] = buf[idx].min(1.0 - alpha);
                }
            }
        }
    }

    fn resize_bilinear(src: &[f32], sw: usize, sh: usize, dw: usize, dh: usize) -> Vec<f32> {
        if sw == dw && sh == dh {
            return src.to_vec();
        }
        let mut dst = vec![1.0_f32; dw * dh];
        let x_ratio = if dw > 1 {
            (sw - 1) as f32 / (dw - 1) as f32
        } else {
            0.0
        };
        let y_ratio = if dh > 1 {
            (sh - 1) as f32 / (dh - 1) as f32
        } else {
            0.0
        };

        for dy in 0..dh {
            let fy = dy as f32 * y_ratio;
            let y0 = (fy.floor() as usize).min(sh.saturating_sub(1));
            let y1 = (y0 + 1).min(sh.saturating_sub(1));
            let wy = fy - y0 as f32;

            for dx in 0..dw {
                let fx = dx as f32 * x_ratio;
                let x0 = (fx.floor() as usize).min(sw.saturating_sub(1));
                let x1 = (x0 + 1).min(sw.saturating_sub(1));
                let wx = fx - x0 as f32;

                let v00 = src[y0 * sw + x0];
                let v10 = src[y0 * sw + x1];
                let v01 = src[y1 * sw + x0];
                let v11 = src[y1 * sw + x1];

                let top = v00 * (1.0 - wx) + v10 * wx;
                let bot = v01 * (1.0 - wx) + v11 * wx;
                dst[dy * dw + dx] = (top * (1.0 - wy) + bot * wy).clamp(0.0, 1.0);
            }
        }
        dst
    }

    /// Renders vector strokes with anti-aliased capsules and model-matched framing/resize.
    pub(super) fn rasterize_strokes_for_model(
        strokes: &[Vec<(f32, f32)>],
        profile: ModelProfile,
    ) -> Vec<f32> {
        let mut min_x = f32::INFINITY;
        let mut min_y = f32::INFINITY;
        let mut max_x = f32::NEG_INFINITY;
        let mut max_y = f32::NEG_INFINITY;
        for s in strokes {
            for &(x, y) in s {
                min_x = min_x.min(x);
                min_y = min_y.min(y);
                max_x = max_x.max(x);
                max_y = max_y.max(y);
            }
        }

        let target_w = profile.img_w;
        let target_h = profile.img_h;
        if !min_x.is_finite() {
            return gray_to_normalized_vec(&vec![1.0_f32; target_w * target_h], profile);
        }

        // Aspect-preserving canonical letterbox path onto clean white canvas
        // with adaptive brush radius calibrated to typographic median symbol height (`median_h`).
        let mut gray = vec![1.0_f32; target_w * target_h];
        let pad_x = (target_w as f32 * 0.07).max(12.0);
        let pad_y = (target_h as f32 * 0.09).max(12.0);
        let src_w = (max_x - min_x).max(1.0);
        let src_h = (max_y - min_y).max(1.0);
        let avail_w = (target_w as f32 - 2.0 * pad_x).max(1.0);
        let avail_h = (target_h as f32 - 2.0 * pad_y).max(1.0);
        let scale = (avail_w / src_w).min(avail_h / src_h);
        let off_x = (target_w as f32 - src_w * scale) * 0.5;
        let off_y = (target_h as f32 - src_h * scale) * 0.5;

        let median_h = crate::hwr::cas_reranker::estimate_typographic_median_height(strokes);
        let radius = (median_h * scale * 0.048).clamp(1.1, 2.8);

        for s in strokes {
            if s.is_empty() {
                continue;
            }
            let mut prev = ((s[0].0 - min_x) * scale + off_x, (s[0].1 - min_y) * scale + off_y);
            draw_aa_capsule(&mut gray, target_w, target_h, prev, prev, radius);
            for &(x, y) in &s[1..] {
                let curr = ((x - min_x) * scale + off_x, (y - min_y) * scale + off_y);
                draw_aa_capsule(&mut gray, target_w, target_h, prev, curr, radius);
                prev = curr;
            }
        }
        gray_to_normalized_vec(&gray, profile)
    }

    /// Converts RGBA crop (auto-inverting dark-theme backgrounds + auto-cropping ink) into [1, C, H, W].
    pub(super) fn preprocess_rgba_for_model(
        rgba: &[u8],
        width: usize,
        height: usize,
        profile: ModelProfile,
    ) -> Result<Vec<f32>, String> {
        if width == 0 || height == 0 || rgba.len() < width * height * 4 {
            return Err("Buffer RGBA invalido para HWR".to_string());
        }

        let mut src_lum = vec![1.0_f32; width * height];
        for i in 0..(width * height) {
            let r = rgba[i * 4] as f32 / 255.0;
            let g = rgba[i * 4 + 1] as f32 / 255.0;
            let b = rgba[i * 4 + 2] as f32 / 255.0;
            src_lum[i] = 0.299 * r + 0.587 * g + 0.114 * b;
        }

        // Detect dark theme from border pixels and invert so ink is black on white paper
        let mut border_sum = 0.0_f32;
        let mut border_cnt = 0usize;
        for x in 0..width {
            border_sum += src_lum[x] + src_lum[(height - 1) * width + x];
            border_cnt += 2;
        }
        if (border_sum / border_cnt.max(1) as f32) < 0.5 {
            for v in &mut src_lum {
                *v = 1.0 - *v;
            }
        }

        // Push faint grid lines / canvas tint to pure white while preserving anti-aliased ink
        let mut min_ix = width;
        let mut min_iy = height;
        let mut max_ix = 0usize;
        let mut max_iy = 0usize;
        for y in 0..height {
            for x in 0..width {
                let idx = y * width + x;
                let v = src_lum[idx];
                let clean = if v > 0.82 {
                    1.0
                } else if v < 0.30 {
                    0.0
                } else {
                    ((v - 0.30) / (0.82 - 0.30)).clamp(0.0, 1.0)
                };
                src_lum[idx] = clean;
                if clean < 0.78 {
                    min_ix = min_ix.min(x);
                    min_iy = min_iy.min(y);
                    max_ix = max_ix.max(x);
                    max_iy = max_iy.max(y);
                }
            }
        }

        let target_w = profile.img_w;
        let target_h = profile.img_h;
        if min_ix > max_ix || min_iy > max_iy {
            let resized = resize_bilinear(&src_lum, width, height, target_w, target_h);
            return Ok(gray_to_normalized_vec(&resized, profile));
        }

        // Tight crop around ink with ~8% white padding
        let crop_w = (max_ix - min_ix + 1) as f32;
        let crop_h = (max_iy - min_iy + 1) as f32;
        let pad_x = ((crop_w * 0.08).round() as usize).max(4);
        let pad_y = ((crop_h * 0.08).round() as usize).max(4);
        let x0 = min_ix.saturating_sub(pad_x);
        let y0 = min_iy.saturating_sub(pad_y);
        let x1 = (max_ix + 1 + pad_x).min(width);
        let y1 = (max_iy + 1 + pad_y).min(height);
        let cw = (x1 - x0).max(1);
        let ch = (y1 - y0).max(1);

        let mut cropped = vec![1.0_f32; cw * ch];
        for cy in 0..ch {
            let src_row = (y0 + cy) * width + x0;
            let dst_row = cy * cw;
            cropped[dst_row..dst_row + cw].copy_from_slice(&src_lum[src_row..src_row + cw]);
        }

        if profile.direct_resize {
            let resized = resize_bilinear(&cropped, cw, ch, target_w, target_h);
            return Ok(gray_to_normalized_vec(&resized, profile));
        }

        // Aspect-preserving letterbox into (target_w, target_h)
        let mut dst = vec![1.0_f32; target_w * target_h];
        let margin_x = ((target_w as f32) * 0.10).round() as usize;
        let margin_y = ((target_h as f32) * 0.10).round() as usize;
        let max_w = target_w.saturating_sub(2 * margin_x).max(1);
        let max_h = target_h.saturating_sub(2 * margin_y).max(1);
        let scale = (max_w as f32 / cw as f32).min(max_h as f32 / ch as f32);
        let new_w = ((cw as f32 * scale).round() as usize).clamp(1, max_w);
        let new_h = ((ch as f32 * scale).round() as usize).clamp(1, max_h);
        let resized = resize_bilinear(&cropped, cw, ch, new_w, new_h);
        let off_x = (target_w - new_w) / 2;
        let off_y = (target_h - new_h) / 2;
        for dy in 0..new_h {
            let dst_row = (off_y + dy) * target_w + off_x;
            let src_row = dy * new_w;
            dst[dst_row..dst_row + new_w].copy_from_slice(&resized[src_row..src_row + new_w]);
        }
        Ok(gray_to_normalized_vec(&dst, profile))
    }

    fn gray_to_normalized_vec(gray: &[f32], profile: ModelProfile) -> Vec<f32> {
        let plane = profile.img_w * profile.img_h;
        let ch = profile.channels.clamp(1, 3);
        let mut out = vec![0.0_f32; ch * plane];
        for c in 0..ch {
            let mean = profile.mean[c];
            let std = profile.std[c];
            let offset = c * plane;
            for i in 0..plane {
                out[offset + i] = (gray[i] - mean) / std;
            }
        }
        out
    }
}

#[cfg(feature = "hwr-onnx")]
pub use ort_impl::{ensure_ort_initialized, recognize_with_ort};

#[cfg(all(test, feature = "hwr-onnx"))]
mod tests {
    use super::*;

    #[test]
    #[ignore]
    fn test_ort_texify_real_inference() {
        let dir = r"C:\Users\Enzo\AppData\Roaming\com.connotes\connotes_app\models\math_hwr";
        if !OnnxModelProbe::is_model_available(Some(dir)) {
            println!("Texify model not downloaded; skipping");
            return;
        }
        let strokes = vec![
            vec![(20.0, 20.0), (20.0, 90.0)],
            vec![(45.0, 55.0), (85.0, 55.0)],
            vec![(65.0, 35.0), (65.0, 75.0)],
            vec![(110.0, 20.0), (110.0, 90.0)],
            vec![(135.0, 45.0), (170.0, 45.0)],
            vec![(135.0, 65.0), (170.0, 65.0)],
        ];
        let out = recognize_with_ort(dir, &strokes, None).expect("ORT inference should succeed");
        println!("ORT_TEXIFY_RESULT: engine={} latex={:?}", out.engine, out.latex);
        assert_eq!(out.engine, "rust_ort_onnx");
        assert!(!out.latex.is_empty());
    }

    #[test]
    #[ignore]
    fn test_ort_texteller_real_inference() {
        let dir = r"C:\Users\Enzo\AppData\Roaming\com.connotes\connotes_app\models\math_hwr_texteller_int8";
        if !OnnxModelProbe::is_model_available(Some(dir)) {
            println!("TexTeller INT8 model not downloaded; skipping");
            return;
        }
        let strokes = vec![
            vec![(20.0, 20.0), (20.0, 90.0)],
            vec![(50.0, 55.0), (90.0, 55.0)],
            vec![(70.0, 35.0), (70.0, 75.0)],
            vec![(115.0, 20.0), (115.0, 90.0)],
        ];
        let out = recognize_with_ort(dir, &strokes, None).expect("TexTeller ORT inference should succeed");
        println!("ORT_TEXTELLER_RESULT: engine={} conf={} latex={:?}", out.engine, out.confidence, out.latex);
        assert_eq!(out.engine, "rust_ort_texteller");
        assert!(!out.latex.is_empty());
    }

    #[test]
    #[ignore]
    fn test_ort_pix2text_real_inference() {
        let dir = r"C:\Users\Enzo\AppData\Roaming\com.connotes\connotes_app\models\math_hwr_p2t_1_5";
        if !OnnxModelProbe::is_model_available(Some(dir)) {
            println!("Pix2Text-MFR-1.5 model not downloaded; skipping");
            return;
        }
        // Synthetic drawn "1 + 1 ="
        let strokes = vec![
            vec![(20.0, 20.0), (20.0, 90.0)],
            vec![(50.0, 55.0), (90.0, 55.0)],
            vec![(70.0, 35.0), (70.0, 75.0)],
            vec![(115.0, 20.0), (115.0, 90.0)],
            vec![(140.0, 45.0), (175.0, 45.0)],
            vec![(140.0, 65.0), (175.0, 65.0)],
        ];
        let out = recognize_with_ort(dir, &strokes, None).expect("Pix2Text ORT inference should succeed");
        println!(
            "ORT_PIX2TEXT_RESULT: engine={} conf={:.3} latex={:?}",
            out.engine, out.confidence, out.latex
        );
        assert_eq!(out.engine, "rust_ort_pix2text");
        assert!(!out.latex.is_empty());
        assert!(out.confidence > 0.0);
    }

    #[test]
    fn test_split_wide_strokes_into_chunks() {
        let p2t = ort_impl::ModelProfile::for_kind(ort_impl::ModelKind::Pix2TextMfr);
        let unimernet = ort_impl::ModelProfile::for_kind(ort_impl::ModelKind::UniMerNetSmall);

        // Normal equation (W/H <= 5.8) stays intact as Single even on square models
        let medium = vec![
            vec![(0.0, 0.0), (20.0, 50.0)],
            vec![(100.0, 10.0), (140.0, 40.0)],
            vec![(200.0, 0.0), (220.0, 50.0)],
        ];
        assert!(matches!(
            ort_impl::split_wide_strokes_into_chunks(&medium, p2t),
            ort_impl::StrokeSplitPlan::Single
        ));

        // Wide equation (W/H = 7.0 > 5.8) with >=3 strokes on both sides of `=` splits on square model
        let wide_eq = vec![
            vec![(0.0, 0.0), (30.0, 60.0)],
            vec![(45.0, 0.0), (75.0, 60.0)],
            vec![(90.0, 0.0), (120.0, 60.0)],
            // `=` sign in vertical middle band
            vec![(200.0, 22.0), (235.0, 22.0)],
            vec![(200.0, 36.0), (235.0, 36.0)],
            vec![(300.0, 0.0), (330.0, 60.0)],
            vec![(345.0, 0.0), (375.0, 60.0)],
            vec![(390.0, 0.0), (420.0, 60.0)],
        ];
        match ort_impl::split_wide_strokes_into_chunks(&wide_eq, p2t) {
            ort_impl::StrokeSplitPlan::Equation(lhs, rhs) => {
                assert_eq!(lhs.len(), 3);
                assert_eq!(rhs.len(), 3);
            }
            _ => panic!("expected clean Equation split at `=` for wide square model input"),
        }

        // Rectangular model keeps W/H = 7.0 intact without splitting
        assert!(matches!(
            ort_impl::split_wide_strokes_into_chunks(&wide_eq, unimernet),
            ort_impl::StrokeSplitPlan::Single
        ));

        // Short RHS (< 3 strokes) prevents isolating a single radical like `= \sqrt{x}`
        let short_rhs_eq = vec![
            vec![(0.0, 0.0), (30.0, 60.0)],
            vec![(45.0, 0.0), (75.0, 60.0)],
            vec![(90.0, 0.0), (120.0, 60.0)],
            vec![(200.0, 22.0), (235.0, 22.0)],
            vec![(200.0, 36.0), (235.0, 36.0)],
            vec![(320.0, 0.0), (420.0, 60.0)],
        ];
        assert!(matches!(
            ort_impl::split_wide_strokes_into_chunks(&short_rhs_eq, p2t),
            ort_impl::StrokeSplitPlan::Single
        ));
    }

    #[test]
    fn test_rasterize_strokes_for_model_crispness() {
        let p2t = ort_impl::ModelProfile::for_kind(ort_impl::ModelKind::Pix2TextMfr);
        let strokes = vec![
            vec![(10.0, 20.0), (10.0, 120.0)],
            vec![(30.0, 70.0), (260.0, 70.0)],
        ];
        let tensor = ort_impl::rasterize_strokes_for_model(&strokes, p2t);
        assert_eq!(tensor.len(), 3 * 384 * 384);
        let plane = 384 * 384;
        // Background pixels should be white (normalized +1.0 for mean=0.5, std=0.5)
        let bg_count = tensor[..plane].iter().filter(|&&v| v > 0.9).count();
        // Ink pixels should be crisp (< 20% of canvas) and non-empty
        let ink_count = tensor[..plane].iter().filter(|&&v| v < 0.0).count();
        assert!(bg_count > plane * 70 / 100, "background should remain predominantly white");
        assert!(ink_count > 100 && ink_count < plane * 25 / 100, "ink should be crisp without blobbing: ink_count={ink_count}");
    }
}
