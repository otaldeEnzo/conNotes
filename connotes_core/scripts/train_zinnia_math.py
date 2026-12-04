#!/usr/bin/env python3
"""
Trains an offline Zinnia SVM model (`math_crohme.model`) for conNotes STEM & alphanumeric HWR.
Supports synthetic stroke augmentation out-of-the-box and optional CROHME InkML ingestion.
"""

import argparse
import math
import os
import random
import shutil
import subprocess
import sys
from pathlib import Path
from typing import List, Tuple

Stroke = List[Tuple[float, float]]

# Canonical normalized prototypes in [0..1000] x [0..1000] space
PROTOTYPES: dict[str, List[List[Stroke]]] = {
    "0": [
        [[(500, 150), (250, 300), (200, 500), (250, 750), (500, 850), (750, 750), (800, 500), (750, 300), (500, 150)]],
    ],
    "1": [
        [[(500, 150), (500, 850)]],
        [[(350, 300), (500, 150), (500, 850)]],
        [[(350, 300), (500, 150), (500, 850)], [(320, 850), (680, 850)]],
    ],
    "2": [
        [[(250, 300), (450, 150), (700, 220), (720, 420), (250, 850), (780, 850)]],
    ],
    "3": [
        [[(250, 220), (550, 150), (720, 300), (450, 480), (740, 620), (620, 850), (250, 800)]],
    ],
    "4": [
        [[(620, 150), (220, 620), (800, 620)], [(620, 150), (620, 850)]],
        [[(250, 150), (250, 580), (780, 580)], [(650, 150), (650, 850)]],
    ],
    "5": [
        [[(720, 150), (280, 150), (260, 460), (600, 440), (760, 620), (620, 850), (250, 800)]],
        [[(280, 150), (260, 460), (600, 440), (760, 620), (620, 850), (250, 800)], [(280, 150), (740, 150)]],
    ],
    "6": [
        [[(650, 150), (350, 350), (240, 620), (350, 840), (650, 840), (740, 640), (550, 500), (260, 600)]],
    ],
    "7": [
        [[(220, 160), (760, 160), (380, 850)]],
        [[(220, 160), (760, 160), (380, 850)], [(360, 500), (640, 500)]],
    ],
    "8": [
        [[(500, 480), (280, 340), (320, 180), (500, 150), (680, 180), (720, 340), (500, 480), (260, 640), (320, 840), (500, 860), (680, 840), (740, 640), (500, 480)]],
    ],
    "9": [
        [[(720, 350), (580, 160), (340, 180), (260, 360), (380, 500), (680, 460), (720, 350), (660, 850)]],
    ],
    "x": [
        [[(220, 250), (780, 780)], [(780, 250), (220, 780)]],
        [[(250, 260), (480, 500), (250, 760)], [(750, 260), (520, 500), (750, 760)]],
        # 1-stroke cursive/continuous 'x' variants
        [[(220, 250), (780, 780), (780, 250), (220, 780)]],
        [[(250, 260), (480, 520), (250, 760), (520, 520), (750, 260), (520, 520), (750, 760)]],
    ],
    "y": [
        [[(240, 240), (500, 560)], [(760, 240), (320, 900)]],
        [[(240, 240), (420, 560), (720, 240), (680, 820), (350, 920)]],
    ],
    "z": [
        [[(240, 240), (760, 240), (240, 780), (760, 780)]],
    ],
    "a": [
        [[(680, 320), (420, 280), (240, 450), (260, 720), (480, 780), (680, 620), (680, 320), (720, 780)]],
    ],
    "b": [
        [[(260, 140), (260, 820), (540, 820), (740, 660), (700, 460), (480, 420), (260, 520)]],
    ],
    "c": [
        [[(720, 320), (480, 240), (260, 400), (260, 660), (480, 800), (720, 720)]],
    ],
    "d": [
        [[(680, 460), (460, 380), (260, 520), (280, 760), (500, 820), (680, 660), (680, 140), (700, 820)]],
        [[(680, 460), (460, 380), (260, 520), (280, 760), (500, 820), (680, 660)], [(680, 140), (680, 820)]],
    ],
    "e": [
        [[(260, 540), (720, 500), (680, 300), (460, 240), (260, 420), (280, 720), (520, 800), (740, 720)]],
    ],
    "f": [
        [[(700, 200), (520, 140), (420, 260), (420, 860)], [(240, 460), (660, 460)]],
    ],
    "g": [
        [[(680, 360), (460, 280), (260, 420), (280, 640), (520, 680), (680, 520), (680, 840), (440, 940), (260, 840)]],
    ],
    "h": [
        [[(260, 140), (260, 820)], [(260, 520), (480, 380), (700, 460), (720, 820)]],
    ],
    "i": [
        [[(500, 340), (500, 820)], [(480, 160), (520, 180)]],
    ],
    "k": [
        [[(260, 140), (260, 820)], [(700, 320), (280, 560), (720, 820)]],
    ],
    "m": [
        [[(180, 800), (180, 340), (380, 340), (480, 800), (520, 340), (740, 340), (800, 800)]],
    ],
    "n": [
        [[(260, 800), (260, 340), (520, 320), (720, 440), (740, 800)]],
    ],
    "p": [
        [[(260, 320), (260, 920)], [(260, 360), (540, 300), (740, 440), (680, 640), (260, 660)]],
    ],
    "r": [
        [[(280, 800), (280, 320), (440, 460), (720, 320)]],
    ],
    "s": [
        [[(700, 280), (440, 240), (280, 380), (520, 520), (720, 660), (520, 800), (260, 760)]],
    ],
    "t": [
        [[(480, 140), (480, 820), (660, 820)], [(240, 360), (720, 360)]],
    ],
    "u": [
        [[(260, 300), (280, 740), (500, 800), (720, 700), (720, 300)]],
    ],
    "v": [
        [[(240, 300), (500, 800), (760, 300)]],
    ],
    "w": [
        [[(160, 300), (320, 800), (500, 440), (680, 800), (840, 300)]],
    ],
    "+": [
        [[(500, 200), (500, 800)], [(200, 500), (800, 500)]],
    ],
    "-": [
        [[(180, 500), (820, 500)]],
    ],
    "=": [
        [[(180, 380), (820, 380)], [(180, 620), (820, 620)]],
    ],
    "(": [
        [[(640, 120), (420, 320), (360, 500), (420, 680), (640, 880)]],
    ],
    ")": [
        [[(360, 120), (580, 320), (640, 500), (580, 680), (360, 880)]],
    ],
    "[": [
        [[(640, 120), (360, 120), (360, 880), (640, 880)]],
    ],
    "]": [
        [[(360, 120), (640, 120), (640, 880), (360, 880)]],
    ],
    "sqrt": [
        [[(140, 580), (300, 840), (480, 180), (880, 180)]],
        [[(140, 580), (300, 840), (480, 180)], [(480, 180), (880, 180)]],
    ],
    "int": [
        [[(660, 140), (560, 100), (500, 240), (500, 760), (440, 900), (340, 860)]],
    ],
    "sum": [
        [[(760, 180), (240, 180), (520, 500), (240, 820), (760, 820)]],
    ],
    "pi": [
        [[(180, 320), (820, 320)], [(360, 320), (340, 800)], [(640, 320), (660, 800)]],
    ],
}


def augment_sample(strokes: List[Stroke], rng: random.Random) -> List[Stroke]:
    angle = rng.uniform(-0.14, 0.14)
    sx = rng.uniform(0.82, 1.18)
    sy = rng.uniform(0.82, 1.18)
    tx = rng.uniform(-55.0, 55.0)
    ty = rng.uniform(-55.0, 55.0)
    ca, sa = math.cos(angle), math.sin(angle)

    out: List[Stroke] = []
    for s in strokes:
        pts: Stroke = []
        for x, y in s:
            nx = (x - 500.0) * sx
            ny = (y - 500.0) * sy
            rx = nx * ca - ny * sa + 500.0 + tx + rng.gauss(0.0, 9.0)
            ry = nx * sa + ny * ca + 500.0 + ty + rng.gauss(0.0, 9.0)
            pts.append((max(10.0, min(990.0, rx)), max(10.0, min(990.0, ry))))
        out.append(pts)
    return out


def to_sexp(label: str, strokes: List[Stroke]) -> str:
    stroke_strs = []
    for s in strokes:
        pts = "".join(f"({int(round(x))} {int(round(y))})" for x, y in s)
        stroke_strs.append(f"({pts})")
    return f"(character (value {label})(width 1000)(height 1000)(strokes {''.join(stroke_strs)}))"


def build_zinnia_learn(zinnia_dir: Path, build_dir: Path) -> Path:
    exe_path = build_dir / ("zinnia_learn.exe" if os.name == "nt" else "zinnia_learn")
    if exe_path.exists():
        return exe_path

    build_dir.mkdir(parents=True, exist_ok=True)
    cli_cpp = build_dir / "zinnia_train_cli.cpp"
    cli_cpp.write_text(
        '#include <fstream>\n'
        '#include <iostream>\n'
        '#include <memory>\n'
        '#include <string>\n'
        '#include "zinnia.h"\n'
        'int main(int argc, char** argv) {\n'
        '  if (argc < 3) { std::cerr << "Usage: zinnia_learn <train.s> <out.model>\\n"; return 1; }\n'
        '  std::unique_ptr<zinnia::Trainer> trainer(zinnia::Trainer::create());\n'
        '  std::unique_ptr<zinnia::Character> ch(zinnia::Character::create());\n'
        '  std::ifstream ifs(argv[1]);\n'
        '  std::string line;\n'
        '  while (std::getline(ifs, line)) {\n'
        '    if (!line.empty() && ch->parse(line.c_str())) { trainer->add(*ch); }\n'
        '  }\n'
        '  if (!trainer->train(argv[2])) {\n'
        '    std::cerr << "Train failed: " << trainer->what() << "\\n"; return 1;\n'
        '  }\n'
        '  return 0;\n'
        '}\n',
        encoding="utf-8",
    )

    src_files = [
        cli_cpp,
        zinnia_dir / "trainer.cpp",
        zinnia_dir / "svm.cpp",
        zinnia_dir / "recognizer.cpp",
        zinnia_dir / "character.cpp",
        zinnia_dir / "sexp.cpp",
        zinnia_dir / "feature.cpp",
    ]

    if shutil.which("g++"):
        cmd = [
            "g++",
            "-O2",
            "-std=c++14",
            f"-I{zinnia_dir}",
            *[str(f) for f in src_files],
            "-o",
            str(exe_path),
        ]
        subprocess.run(cmd, check=True)
        return exe_path

    if os.name == "nt":
        vswhere = Path(r"C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe")
        if vswhere.exists():
            vs_path = subprocess.check_output(
                [str(vswhere), "-products", "*", "-latest", "-property", "installationPath"],
                text=True,
            ).strip()
            vcvars = Path(vs_path) / "VC" / "Auxiliary" / "Build" / "vcvars64.bat"
            if vcvars.exists():
                sources_str = " ".join(f'"{f}"' for f in src_files)
                bat_file = build_dir / "build_zinnia.bat"
                bat_file.write_text(
                    f'@echo off\r\n'
                    f'call "{vcvars}"\r\n'
                    f'cl /nologo /O2 /EHsc /std:c++14 /D_HAS_AUTO_PTR_ETC=1 '
                    f'/DDLL_EXPORT= /DVERSION=\\"0.06\\" /DNOMINMAX /FIwindows.h '
                    f'/I"{zinnia_dir}" {sources_str} /Fe:"{exe_path}"\r\n',
                    encoding="utf-8",
                )
                subprocess.run([str(bat_file)], cwd=str(build_dir), check=True)
                return exe_path

    raise RuntimeError(
        "C++ compiler (g++ or MSVC) not found. Install MinGW/g++ or Visual Studio Build Tools."
    )


def normalize_to_square(strokes: List[Stroke]) -> List[Stroke]:
    xs = [x for s in strokes for x, _ in s]
    ys = [y for s in strokes for _, y in s]
    if not xs or not ys:
        return strokes
    min_x, max_x = min(xs), max(xs)
    min_y, max_y = min(ys), max(ys)
    w = max(max_x - min_x, 1e-3)
    h = max(max_y - min_y, 1e-3)
    scale = 800.0 / max(w, h)
    ox = 100.0 + (800.0 - w * scale) * 0.5
    oy = 100.0 + (800.0 - h * scale) * 0.5
    return [[(ox + (x - min_x) * scale, oy + (y - min_y) * scale) for x, y in s] for s in strokes]


def load_inkml_samples(inkml_dir: Path, max_per_label: int = 120) -> List[str]:
    """Parses CROHME .inkml files and extracts normalized Zinnia S-expression samples."""
    import xml.etree.ElementTree as ET

    label_map = {r"\int": "int", r"\sum": "sum", r"\sqrt": "sqrt", r"\pi": "pi"}
    allowed = set(PROTOTYPES.keys())
    counts: dict[str, int] = {}
    samples: List[str] = []

    for path in inkml_dir.rglob("*.inkml"):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        ns = ""
        if root.tag.startswith("{"):
            ns = root.tag.split("}")[0] + "}"

        traces: dict[str, Stroke] = {}
        for tr in root.findall(f"{ns}trace"):
            tid = tr.attrib.get("id", "")
            pts: Stroke = []
            for pair in (tr.text or "").strip().split(","):
                parts = pair.strip().split()
                if len(parts) >= 2:
                    try:
                        pts.append((float(parts[0]), float(parts[1])))
                    except ValueError:
                        pass
            if pts:
                traces[tid] = pts

        for tg in root.findall(f".//{ns}traceGroup"):
            ann = tg.find(f"{ns}annotation[@type='truth']")
            if ann is None or not ann.text:
                continue
            raw_label = ann.text.strip()
            label = label_map.get(raw_label, raw_label)
            if label not in allowed or counts.get(label, 0) >= max_per_label:
                continue
            group_strokes: List[Stroke] = []
            for tv in tg.findall(f"{ns}traceView"):
                ref = tv.attrib.get("traceDataRef", "")
                if ref in traces:
                    group_strokes.append(traces[ref])
            if group_strokes:
                norm = normalize_to_square(group_strokes)
                samples.append(to_sexp(label, norm))
                counts[label] = counts.get(label, 0) + 1

    return samples


def main() -> int:
    parser = argparse.ArgumentParser(description="Train Zinnia math_crohme.model")
    parser.add_argument("--samples-per-variant", type=int, default=30)
    parser.add_argument("--inkml-dir", type=Path, default=None, help="Optional CROHME .inkml directory")
    parser.add_argument(
        "--output",
        type=Path,
        default=Path("app/assets/models/math_crohme.model"),
    )
    args = parser.parse_args()

    repo_root = Path(__file__).resolve().parents[2]
    zinnia_dir = repo_root / "connotes_core" / "third_party" / "zinnia" / "zinnia"
    build_dir = repo_root / "connotes_core" / "target" / "zinnia_tools"
    train_file = build_dir / "math_train.s"
    out_model = (repo_root / args.output) if not args.output.is_absolute() else args.output
    out_model.parent.mkdir(parents=True, exist_ok=True)

    rng = random.Random(42)
    lines: List[str] = []
    for label, variants in PROTOTYPES.items():
        for variant in variants:
            for _ in range(args.samples_per_variant):
                aug = augment_sample(variant, rng)
                lines.append(to_sexp(label, aug))

    if args.inkml_dir is not None and args.inkml_dir.exists():
        inkml_lines = load_inkml_samples(args.inkml_dir)
        lines.extend(inkml_lines)
        print(f"Loaded {len(inkml_lines)} real CROHME InkML samples from {args.inkml_dir}")

    build_dir.mkdir(parents=True, exist_ok=True)
    train_file.write_text("\n".join(lines), encoding="utf-8")
    print(f"Generated {len(lines)} training samples at {train_file}")

    exe = build_zinnia_learn(zinnia_dir, build_dir)
    print(f"Running {exe} -> {out_model}")
    subprocess.run([str(exe), str(train_file), str(out_model)], check=True)
    print(f"Model saved successfully: {out_model} ({out_model.stat().st_size} bytes)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
