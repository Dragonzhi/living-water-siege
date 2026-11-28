#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""Scan the project's Chinese text and subset the bundled OFL fonts.

Why: the full Source Han / Noto CJK fonts are 10-20 MB.  A Web GameJam build
only needs the glyphs that actually appear in scripts, scenes, level JSON and
the custom HTML shell.  This script keeps the shipped fonts in the hundreds of
KB while staying reproducible.

Usage (from the project root):
    python tools/subset_fonts.py
    python tools/subset_fonts.py --skip-sans
    python tools/subset_fonts.py --sans-source "C:/Windows/Fonts/NotoSansSC-VF.ttf"
    python tools/subset_fonts.py --serif-source tools/font_sources/SourceHanSerifCN-SemiBold.otf

The default serif source is the full Source Han Serif CN SemiBold OTF placed in
tools/font_sources (ignored by Godot via .gdignore).  The default sans source is
the Windows variable Noto Sans SC.  Missing source files are skipped, so the
script is safe to run on a machine that only wants to rebuild one family.

Outputs are written into assets/fonts and must be re-imported by Godot:
    godot --headless --path . --import
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

try:
    from fontTools import subset
    from fontTools.ttLib import TTFont
    from fontTools.varLib.instancer import instantiateVariableFont
except ImportError:  # pragma: no cover - actionable message for the user
    sys.exit("fonttools is required: python -m pip install fonttools")

PROJECT_ROOT = Path(__file__).resolve().parent.parent
SCAN_DIRS = ("scripts", "scenes", "data", "web", "shaders")
TEXT_SUFFIXES = {".gd", ".tscn", ".tres", ".json", ".html", ".css", ".md", ".cfg"}

# Characters outside the scanned source that still need to render in a custom
# level imported through the in-game forge.  Keep this list small; arbitrary
# rare Hanzi fall back to the OS font when available.
EXTRA_TEXT = (
    "零一二三四五六七八九十百千万亿两〇"
    "·—…“”‘’《》〈〉「」『』、，。！？：；（）【】〔〕"
    "×÷←↑→↓↔▲▼◀▶★☆✓⚠"
    "　0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ"
    "abcdefghijklmnopqrstuvwxyz"
    "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~"
    "￥％＃＆＊＋－／＝"
)

SANS_NAME = "Living Water Sans"
SANS_PS_NAME = "LivingWaterSans-Regular"
SERIF_NAME = "Living Water Serif"
SERIF_PS_NAME = "LivingWaterSerif-SemiBold"


def collect_text() -> tuple[str, dict[str, int]]:
    chars: set[str] = set(EXTRA_TEXT)
    per_file: dict[str, int] = {}
    for folder in SCAN_DIRS:
        root = PROJECT_ROOT / folder
        if not root.exists():
            continue
        for path in root.rglob("*"):
            if not path.is_file() or path.suffix.lower() not in TEXT_SUFFIXES:
                continue
            try:
                text = path.read_text(encoding="utf-8", errors="ignore")
            except OSError:
                continue
            added = 0
            for ch in text:
                if ch not in chars:
                    chars.add(ch)
                    added += 1
            if added:
                per_file[str(path.relative_to(PROJECT_ROOT))] = added
    # Fonts need a stable order for reproducible output.
    return "".join(sorted(chars)), per_file


def rename_font(font: TTFont, family: str, style: str, ps_name: str,
                weight_class: int) -> None:
    """Rename the subset so OFL reserved names are not redistributed.

    Variable-font instancing leaves the default instance's "Thin" metadata in
    the name table, which makes Godot/FreeType report weight 100 even when the
    outlines were generated at 400.  Rewrite the family/style/PostScript and
    OS/2 weight together so hinting and fallback selection stay correct.
    """
    name_table = font["name"]
    for record in list(name_table.names):
        if record.nameID == 1:
            record.string = family
        elif record.nameID == 2:
            record.string = style
        elif record.nameID == 3:
            record.string = ps_name + " ; subset"
        elif record.nameID == 4:
            record.string = family + " " + style if style != "Regular" else family
        elif record.nameID == 6:
            record.string = ps_name
        elif record.nameID == 16:
            record.string = family
        elif record.nameID == 17:
            record.string = style
    font["name"] = name_table
    font["OS/2"].usWeightClass = weight_class
    # CFF/OTF keeps its own PostScript names outside the name table; rename
    # those too so the OFL reserved name is fully removed from the binary.
    if "CFF " in font:
        cff = font["CFF "].cff
        cff.fontNames = [ps_name]
        top = cff.topDictIndex[0]
        top.FullName = family + (" " + style if style != "Regular" else "")
        top.FamilyName = family
        top.Weight = style


def subset_font(source: Path, output: Path, text: str, weight: int | None = None,
                family: str = "", style: str = "Regular", ps_name: str = "") -> tuple[int, int]:
    print(f"[font] source: {source}")
    font = TTFont(str(source), fontNumber=0, recalcBBoxes=False, recalcTimestamp=False)
    if weight is not None and "fvar" in font:
        print(f"[font] instancing variable font at wght={weight}")
        font = instantiateVariableFont(font, {"wght": weight}, inplace=False, updateFontNames=False)

    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.name_legacy = True
    options.name_languages = ["*"]
    options.notdef_outline = True
    options.recommended_glyphs = True
    options.symbol_cmap = True
    options.legacy_cmap = True
    options.hinting = True
    options.desubroutinize = False
    options.drop_tables += ["DSIG"]

    subsetter = subset.Subsetter(options=options)
    subsetter.populate(text=text)
    subsetter.subset(font)
    if family:
        rename_font(font, family, style, ps_name, weight if weight is not None else 400)

    output.parent.mkdir(parents=True, exist_ok=True)
    font.save(str(output))
    font.close()
    size = output.stat().st_size
    glyphs = TTFont(str(output), lazy=True)["maxp"].numGlyphs
    print(f"[font] wrote {output.relative_to(PROJECT_ROOT)}  {size / 1024:.1f} KiB  {glyphs} glyphs")
    return size, glyphs


def report_missing(output: Path, text: str) -> int:
    font = TTFont(str(output), lazy=True)
    cmap = font.getBestCmap() or {}
    font.close()
    missing = sorted({ch for ch in text if ord(ch) not in cmap and not ch.isspace()})
    if missing:
        print(f"[font] WARNING {output.name}: {len(missing)} chars missing: {''.join(missing[:80])}")
    else:
        print(f"[font] {output.name}: all {len(set(text))} scanned chars covered")
    return len(missing)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sans-source", type=Path,
                        default=Path("C:/Windows/Fonts/NotoSansSC-VF.ttf"))
    parser.add_argument("--sans-output", type=Path,
                        default=PROJECT_ROOT / "assets/fonts/NotoSansSC-subset.ttf")
    parser.add_argument("--sans-weight", type=int, default=400)
    parser.add_argument("--serif-source", type=Path,
                        default=PROJECT_ROOT / "tools/font_sources/SourceHanSerifCN-SemiBold.otf")
    parser.add_argument("--serif-output", type=Path,
                        default=PROJECT_ROOT / "assets/fonts/LivingWaterSerif-subset.otf")
    parser.add_argument("--skip-sans", action="store_true")
    parser.add_argument("--skip-serif", action="store_true")
    args = parser.parse_args()

    text, per_file = collect_text()
    cjk = sum(1 for ch in text if "\u3400" <= ch <= "\u9fff")
    print(f"[scan] {len(text)} unique chars ({cjk} CJK) from {len(per_file)} files")
    for name, count in sorted(per_file.items(), key=lambda item: item[1], reverse=True)[:8]:
        print(f"       +{count:4d}  {name}")

    missing_total = 0
    if not args.skip_sans:
        source = args.sans_source if args.sans_source.is_absolute() else PROJECT_ROOT / args.sans_source
        if source.exists():
            sans_style = "Regular" if args.sans_weight == 400 else str(args.sans_weight)
            subset_font(
                source, args.sans_output, text, weight=args.sans_weight,
                family=SANS_NAME, style=sans_style,
                ps_name=SANS_PS_NAME if args.sans_weight == 400 else f"LivingWaterSans-{args.sans_weight}",
            )
            missing_total += report_missing(args.sans_output, text)
        else:
            print(f"[font] skip sans: source not found: {source}")
    if not args.skip_serif:
        source = args.serif_source if args.serif_source.is_absolute() else PROJECT_ROOT / args.serif_source
        if source.exists():
            subset_font(
                source, args.serif_output, text, weight=600,
                family=SERIF_NAME, style="SemiBold", ps_name=SERIF_PS_NAME,
            )
            missing_total += report_missing(args.serif_output, text)
        else:
            print(f"[font] skip serif: source not found: {source}")

    print("[font] done. Run: godot --headless --path . --import")
    return 1 if missing_total else 0


if __name__ == "__main__":
    raise SystemExit(main())
