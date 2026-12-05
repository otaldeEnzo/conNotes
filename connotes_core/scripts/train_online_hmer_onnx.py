#!/usr/bin/env python3
"""
Phase 4 — Online Stroke-Transformer HMER Training & ONNX INT8 Export Pipeline for conNotes.

Trains a compact 1D Conformer/Transformer Encoder-Decoder directly on 6-channel
kinematic vector stroke features `(dx, dy, sin_theta, cos_theta, kappa, pen_up)`
parsed from CROHME 2023 / MathWriting+ `.inkml` files, then exports:
  - `online_encoder.onnx` (INT8 dynamically quantized)
  - `online_decoder.onnx` (INT8 dynamically quantized)
  - `tokenizer.json`
  - `model_profile.json`

Usage:
  pip install torch onnx onnxruntime numpy
  python connotes_core/scripts/train_online_hmer_onnx.py --inkml-dir app/crohme --epochs 40
  python connotes_core/scripts/train_online_hmer_onnx.py --smoke-test
"""

from __future__ import annotations

import argparse
import json
import math
import os
import re
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
from typing import Dict, List, Sequence, Tuple

import numpy as np

FEATURE_DIM = 6
MAX_POINTS = 384
PAD_ID = 0
BOS_ID = 1
EOS_ID = 2
UNK_ID = 3

Stroke = List[Tuple[float, float]]
LATEX_TOKEN_RE = re.compile(r"\\[a-zA-Z]+|\\[^a-zA-Z\s]|[^\s]")


def tokenize_latex(expr: str) -> List[str]:
    """Splits a LaTeX math expression into clean atomic tokens (`\\int`, `\\frac`, `{`, `x`, ...)."""
    cleaned = expr.strip().strip("$").strip()
    return LATEX_TOKEN_RE.findall(cleaned)


def extract_kinematic_features(
    strokes: Sequence[Stroke],
    max_points: int = MAX_POINTS,
) -> np.ndarray:
    """
    Equidistant arc-length resampling + 6-channel kinematic features:
      [dx, dy, sin(theta), cos(theta), kappa, pen_up]
    Matches `connotes_core/src/hwr/online_stroke_onnx.rs::extract_kinematic_features` bit-for-bit.
    """
    min_x = float("inf")
    min_y = float("inf")
    max_x = float("-inf")
    max_y = float("-inf")
    total_len = 0.0

    for s in strokes:
        for idx, (x, y) in enumerate(s):
            if x < min_x:
                min_x = x
            if y < min_y:
                min_y = y
            if x > max_x:
                max_x = x
            if y > max_y:
                max_y = y
            if idx > 0:
                px, py = s[idx - 1]
                total_len += math.hypot(x - px, y - py)

    if not math.isfinite(min_x) or max_points <= 0:
        return np.zeros((1, FEATURE_DIM), dtype=np.float32)

    h = max(max_y - min_y, (max_x - min_x) * 0.2, 1.0)
    scale = 1.0 / h
    cx = 0.5 * (min_x + max_x)
    cy = 0.5 * (min_y + max_y)
    target_step = max(total_len / max(max_points * 0.85, 1.0), h * 0.035)

    pts: List[Tuple[float, float, float]] = []
    for s in strokes:
        if not s:
            continue
        resampled: List[Tuple[float, float]] = [s[0]]
        acc = 0.0
        for i in range(1, len(s)):
            x0, y0 = s[i - 1]
            x1, y1 = s[i]
            seg = math.hypot(x1 - x0, y1 - y0)
            if seg < 1e-4:
                continue
            d = target_step - acc
            while d <= seg:
                t = max(0.0, min(1.0, d / seg))
                resampled.append((x0 + (x1 - x0) * t, y0 + (y1 - y0) * t))
                d += target_step
            acc = seg - (d - target_step)

        if math.hypot(s[-1][0] - resampled[-1][0], s[-1][1] - resampled[-1][1]) > 1e-3:
            resampled.append(s[-1])

        n = len(resampled)
        for i, (x, y) in enumerate(resampled):
            if len(pts) >= max_points:
                break
            nx = (x - cx) * scale
            ny = (y - cy) * scale
            pen_up = 1.0 if i + 1 == n else 0.0
            pts.append((nx, ny, pen_up))
        if len(pts) >= max_points:
            break

    seq_len = len(pts)
    if seq_len == 0:
        return np.zeros((1, FEATURE_DIM), dtype=np.float32)

    feats = np.zeros((seq_len, FEATURE_DIM), dtype=np.float32)
    prev_theta = 0.0
    for i, (x, y, pen_up) in enumerate(pts):
        if i == 0:
            dx, dy = 0.0, 0.0
        else:
            dx = x - pts[i - 1][0]
            dy = y - pts[i - 1][1]
        norm = math.hypot(dx, dy)
        if norm > 1e-5:
            sin_t = dy / norm
            cos_t = dx / norm
            theta = math.atan2(dy, dx)
        else:
            sin_t, cos_t, theta = 0.0, 1.0, prev_theta

        dtheta = theta - prev_theta
        while dtheta > math.pi:
            dtheta -= 2.0 * math.pi
        while dtheta < -math.pi:
            dtheta += 2.0 * math.pi
        if i == 0 or pts[i - 1][2] > 0.5:
            kappa = 0.0
        else:
            kappa = max(-1.0, min(1.0, dtheta / math.pi))
        prev_theta = theta

        feats[i, 0] = max(-4.0, min(4.0, dx))
        feats[i, 1] = max(-4.0, min(4.0, dy))
        feats[i, 2] = sin_t
        feats[i, 3] = cos_t
        feats[i, 4] = kappa
        feats[i, 5] = pen_up

    return feats


def parse_inkml_expression(path: Path) -> Tuple[List[Stroke], str] | None:
    """Parses a full CROHME / MathWriting+ `.inkml` file into `(strokes, latex_truth)`."""
    try:
        root = ET.parse(path).getroot()
    except ET.ParseError:
        return None
    ns = root.tag.split("}")[0] + "}" if root.tag.startswith("{") else ""

    truth = ""
    for ann in root.findall(f"{ns}annotation"):
        t = (ann.attrib.get("type") or "").lower()
        if t in ("truth", "normalizedlabel", "label") and ann.text and ann.text.strip():
            truth = ann.text.strip()
            if t == "truth":
                break
    if not truth:
        return None

    strokes: List[Stroke] = []
    for tr in root.findall(f"{ns}trace"):
        pts: Stroke = []
        for pair in (tr.text or "").strip().split(","):
            parts = pair.strip().split()
            if len(parts) >= 2:
                try:
                    pts.append((float(parts[0]), float(parts[1])))
                except ValueError:
                    pass
        if pts:
            strokes.append(pts)
    if not strokes:
        return None
    return strokes, truth


def default_output_dir() -> Path:
    if os.name == "nt":
        appdata = os.environ.get("APPDATA")
        if appdata:
            return (
                Path(appdata)
                / "com.connotes"
                / "connotes_app"
                / "models"
                / "math_hwr_online_stroke"
            )
    return Path("connotes_core/target/online_hmer_model")


def build_vocab(token_lists: Sequence[Sequence[str]], min_freq: int = 2) -> Dict[str, int]:
    freq: Dict[str, int] = {}
    for toks in token_lists:
        for t in toks:
            freq[t] = freq.get(t, 0) + 1
    vocab: Dict[str, int] = {"<pad>": PAD_ID, "<bos>": BOS_ID, "<eos>": EOS_ID, "<unk>": UNK_ID}
    for tok, count in sorted(freq.items(), key=lambda kv: (-kv[1], kv[0])):
        if count >= min_freq and tok not in vocab:
            vocab[tok] = len(vocab)
    return vocab


def generate_smoke_samples(count: int = 32) -> List[Tuple[np.ndarray, List[str]]]:
    """Synthetic smoke-test samples to verify train -> ONNX export -> INT8 quantize end-to-end."""
    samples: List[Tuple[np.ndarray, List[str]]] = []
    templates = [
        ([[(0.0, 0.0), (40.0, 40.0)], [(40.0, 0.0), (0.0, 40.0)]], ["x"]),
        ([[(0.0, 20.0), (40.0, 20.0)], [(20.0, 0.0), (20.0, 40.0)]], ["+"]),
        (
            [
                [(10.0, 0.0), (5.0, 60.0), (0.0, 120.0)],
                [(30.0, 60.0), (55.0, 90.0)],
                [(55.0, 60.0), (30.0, 90.0)],
            ],
            [r"\int", "x", "d", "x"],
        ),
    ]
    for i in range(count):
        strokes, toks = templates[i % len(templates)]
        feats = extract_kinematic_features(strokes)
        samples.append((feats, toks))
    return samples


def train_and_export(args: argparse.Namespace) -> int:
    try:
        import torch
        import torch.nn as nn
        from torch.utils.data import DataLoader, Dataset
    except ImportError:
        print(
            "PyTorch nao instalado. Instale com:\n"
            "  pip install torch onnx onnxruntime numpy",
            file=sys.stderr,
        )
        return 1

    class SinusoidalPositionalEncoding(nn.Module):
        def __init__(self, d_model: int, max_len: int = 1024):
            super().__init__()
            pe = torch.zeros(max_len, d_model)
            pos = torch.arange(0, max_len, dtype=torch.float32).unsqueeze(1)
            div = torch.exp(torch.arange(0, d_model, 2, dtype=torch.float32) * (-math.log(10000.0) / d_model))
            pe[:, 0::2] = torch.sin(pos * div)
            pe[:, 1::2] = torch.cos(pos * div)
            self.register_buffer("pe", pe.unsqueeze(0), persistent=False)

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            return x + self.pe[:, : x.size(1), :]

    class OnlineStrokeEncoder(nn.Module):
        """2x stride-2 Conv1d subsampling stem + 4-layer Transformer Encoder."""

        def __init__(self, d_model: int = 256, nhead: int = 8, num_layers: int = 4):
            super().__init__()
            self.stem = nn.Sequential(
                nn.Conv1d(FEATURE_DIM, d_model // 2, kernel_size=5, stride=2, padding=2),
                nn.GELU(),
                nn.Conv1d(d_model // 2, d_model, kernel_size=3, stride=2, padding=1),
                nn.GELU(),
            )
            self.pos = SinusoidalPositionalEncoding(d_model)
            layer = nn.TransformerEncoderLayer(
                d_model=d_model,
                nhead=nhead,
                dim_feedforward=d_model * 3,
                dropout=0.1,
                activation="gelu",
                batch_first=True,
                norm_first=True,
            )
            self.encoder = nn.TransformerEncoder(layer, num_layers=num_layers)
            self.norm = nn.LayerNorm(d_model)

        def forward(self, stroke_features: torch.Tensor) -> torch.Tensor:
            # stroke_features: [B, T, 6] -> Conv1d [B, 6, T] -> [B, T', D]
            x = self.stem(stroke_features.transpose(1, 2)).transpose(1, 2)
            x = self.pos(x)
            return self.norm(self.encoder(x))

    class OnlineLatexDecoder(nn.Module):
        """Autoregressive 4-layer Transformer Decoder with causal mask."""

        def __init__(self, vocab_size: int, d_model: int = 256, nhead: int = 8, num_layers: int = 4):
            super().__init__()
            self.emb = nn.Embedding(vocab_size, d_model, padding_idx=PAD_ID)
            self.pos = SinusoidalPositionalEncoding(d_model)
            layer = nn.TransformerDecoderLayer(
                d_model=d_model,
                nhead=nhead,
                dim_feedforward=d_model * 3,
                dropout=0.1,
                activation="gelu",
                batch_first=True,
                norm_first=True,
            )
            self.decoder = nn.TransformerDecoder(layer, num_layers=num_layers)
            self.norm = nn.LayerNorm(d_model)
            self.lm_head = nn.Linear(d_model, vocab_size)

        def forward(
            self,
            input_ids: torch.Tensor,
            encoder_hidden_states: torch.Tensor,
        ) -> torch.Tensor:
            t_len = input_ids.size(1)
            causal = torch.triu(
                torch.ones((t_len, t_len), device=input_ids.device, dtype=torch.bool),
                diagonal=1,
            )
            tgt = self.pos(self.emb(input_ids))
            dec = self.decoder(tgt, encoder_hidden_states, tgt_mask=causal)
            return self.lm_head(self.norm(dec))

    class StrokeDataset(Dataset):
        def __init__(self, items: List[Tuple[np.ndarray, List[int]]]):
            self.items = items

        def __len__(self) -> int:
            return len(self.items)

        def __getitem__(self, idx: int):
            return self.items[idx]

    def collate_fn(batch):
        max_s = max(x[0].shape[0] for x in batch)
        # Ensure minimum length 4 for 2x stride-2 Conv1d stem
        max_s = max(max_s, 4)
        max_t = max(len(x[1]) for x in batch)
        bsz = len(batch)
        feats = torch.zeros((bsz, max_s, FEATURE_DIM), dtype=torch.float32)
        toks = torch.full((bsz, max_t), PAD_ID, dtype=torch.long)
        for i, (f, t) in enumerate(batch):
            feats[i, : f.shape[0], :] = torch.from_numpy(f)
            toks[i, : len(t)] = torch.tensor(t, dtype=torch.long)
        return feats, toks

    raw_samples: List[Tuple[np.ndarray, List[str]]] = []
    if args.smoke_test:
        raw_samples = generate_smoke_samples(32)
    else:
        inkml_dir = Path(args.inkml_dir)
        if not inkml_dir.exists():
            print(f"Diretorio InkML nao encontrado: {inkml_dir}", file=sys.stderr)
            return 1
        for idx, p in enumerate(inkml_dir.rglob("*.inkml")):
            if args.max_samples > 0 and len(raw_samples) >= args.max_samples:
                break
            parsed = parse_inkml_expression(p)
            if parsed is None:
                continue
            strokes, truth = parsed
            toks = tokenize_latex(truth)
            if not toks or len(toks) > 120:
                continue
            feats = extract_kinematic_features(strokes, MAX_POINTS)
            if feats.shape[0] >= 4:
                raw_samples.append((feats, toks))
            if (idx + 1) % 5000 == 0:
                print(f"Lidos {idx + 1} arquivos .inkml ({len(raw_samples)} validos)...")

    if not raw_samples:
        print("Nenhuma amostra valida encontrada.", file=sys.stderr)
        return 1

    vocab = build_vocab([t for _, t in raw_samples], min_freq=1 if args.smoke_test else 2)
    encoded_items: List[Tuple[np.ndarray, List[int]]] = []
    for feats, toks in raw_samples:
        ids = [BOS_ID] + [vocab.get(t, UNK_ID) for t in toks] + [EOS_ID]
        encoded_items.append((feats, ids))

    print(f"Dataset pronto: {len(encoded_items)} amostras, vocabulario={len(vocab)} tokens.")

    device = torch.device("cuda" if torch.cuda.is_available() and not args.cpu else "cpu")
    encoder = OnlineStrokeEncoder(d_model=args.d_model, nhead=args.nhead, num_layers=args.layers).to(device)
    decoder = OnlineLatexDecoder(
        vocab_size=len(vocab),
        d_model=args.d_model,
        nhead=args.nhead,
        num_layers=args.layers,
    ).to(device)

    loader = DataLoader(StrokeDataset(encoded_items), batch_size=args.batch_size, shuffle=True, collate_fn=collate_fn)
    optimizer = torch.optim.AdamW(
        list(encoder.parameters()) + list(decoder.parameters()),
        lr=args.lr,
        weight_decay=1e-2,
    )
    criterion = nn.CrossEntropyLoss(ignore_index=PAD_ID)

    epochs = 2 if args.smoke_test else args.epochs
    for epoch in range(1, epochs + 1):
        encoder.train()
        decoder.train()
        total_loss = 0.0
        for feats, toks in loader:
            feats = feats.to(device)
            toks = toks.to(device)
            tgt_in = toks[:, :-1]
            tgt_out = toks[:, 1:]

            optimizer.zero_grad()
            mem = encoder(feats)
            logits = decoder(tgt_in, mem)
            loss = criterion(logits.reshape(-1, logits.size(-1)), tgt_out.reshape(-1))
            loss.backward()
            torch.nn.utils.clip_grad_norm_(list(encoder.parameters()) + list(decoder.parameters()), 1.0)
            optimizer.step()
            total_loss += float(loss.item())
        print(f"Epoch {epoch}/{epochs} | loss={total_loss / max(len(loader), 1):.4f}")

    # Export ONNX (FP32 -> Dynamic INT8 Quantization)
    out_dir = Path(args.output_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    encoder.eval().cpu()
    decoder.eval().cpu()

    enc_fp32 = out_dir / "online_encoder_fp32.onnx"
    dec_fp32 = out_dir / "online_decoder_fp32.onnx"
    enc_final = out_dir / "online_encoder.onnx"
    dec_final = out_dir / "online_decoder.onnx"

    dummy_feats = torch.randn(1, 32, FEATURE_DIM, dtype=torch.float32)
    with torch.no_grad():
        dummy_mem = encoder(dummy_feats)
    dummy_ids = torch.tensor([[BOS_ID, 4]], dtype=torch.long)

    torch.onnx.export(
        encoder,
        (dummy_feats,),
        str(enc_fp32),
        input_names=["stroke_features"],
        output_names=["encoder_hidden_states"],
        dynamic_axes={
            "stroke_features": {0: "batch", 1: "seq_len"},
            "encoder_hidden_states": {0: "batch", 1: "enc_len"},
        },
        opset_version=17,
    )
    torch.onnx.export(
        decoder,
        (dummy_ids, dummy_mem),
        str(dec_fp32),
        input_names=["input_ids", "encoder_hidden_states"],
        output_names=["logits"],
        dynamic_axes={
            "input_ids": {0: "batch", 1: "tgt_len"},
            "encoder_hidden_states": {0: "batch", 1: "enc_len"},
            "logits": {0: "batch", 1: "tgt_len"},
        },
        opset_version=17,
    )

    # Apply dynamic INT8 quantization if onnxruntime is installed
    try:
        from onnxruntime.quantization import QuantType, quantize_dynamic

        quantize_dynamic(str(enc_fp32), str(enc_final), weight_type=QuantType.QInt8)
        quantize_dynamic(str(dec_fp32), str(dec_final), weight_type=QuantType.QInt8)
        enc_fp32.unlink(missing_ok=True)
        dec_fp32.unlink(missing_ok=True)
        quantized = True
    except ImportError:
        enc_fp32.replace(enc_final)
        dec_fp32.replace(dec_final)
        quantized = False

    (out_dir / "tokenizer.json").write_text(
        json.dumps(
            {
                "bos_token_id": BOS_ID,
                "eos_token_id": EOS_ID,
                "pad_token_id": PAD_ID,
                "skip_special_max_id": UNK_ID,
                "vocab": vocab,
            },
            ensure_ascii=False,
            indent=2,
        ),
        encoding="utf-8",
    )
    (out_dir / "model_profile.json").write_text(
        json.dumps(
            {
                "profile": "online_stroke_transformer",
                "feature_dim": FEATURE_DIM,
                "d_model": args.d_model,
                "quantized_int8": quantized,
            },
            indent=2,
        ),
        encoding="utf-8",
    )

    total_mb = (enc_final.stat().st_size + dec_final.stat().st_size) / (1024 * 1024)
    print(f"Modelo Online HMER exportado em {out_dir} ({total_mb:.1f} MB, INT8={quantized})")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description="Train & export Online Stroke-Transformer ONNX (Phase 4)")
    parser.add_argument("--inkml-dir", type=Path, default=Path("app/crohme"))
    parser.add_argument("--output-dir", type=Path, default=default_output_dir())
    parser.add_argument("--epochs", type=int, default=40)
    parser.add_argument("--batch-size", type=int, default=32)
    parser.add_argument("--lr", type=float, default=3e-4)
    parser.add_argument("--d-model", type=int, default=256)
    parser.add_argument("--nhead", type=int, default=8)
    parser.add_argument("--layers", type=int, default=4)
    parser.add_argument("--max-samples", type=int, default=0, help="0 = use all .inkml files")
    parser.add_argument("--cpu", action="store_true")
    parser.add_argument("--smoke-test", action="store_true")
    args = parser.parse_args()
    return train_and_export(args)


if __name__ == "__main__":
    raise SystemExit(main())
