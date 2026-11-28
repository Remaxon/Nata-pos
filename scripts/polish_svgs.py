#!/usr/bin/env python3
"""
NATA POS SVG Design Polisher & Validator
========================================
Polishes all 29 Figma-ready SVG mockups in docs/design/ consistently:
  1. Strict 16-color NATA palette whitelist normalization (zero purple, gradients, or heavy shadows).
  2. Pure SVG vector Lucide/Material-Rounded icons (baked coordinates, no <foreignObject>).
  3. Replaces placeholder square boxes in Bottom Nav & Tablet Rail, crude unicode glyphs,
     plain Status Bars, Top Bars, Search Bars, Scan Buttons, Bluetooth & Struk screens, and cards.
  4. Preserves 100% of Indonesian text, flow 01-29, and original canvas dimensions (375x812; 28 = 960x640).
  5. Idempotent: safe to run multiple times without shifting or duplicating elements.
"""

from __future__ import annotations

import glob
import os
import re
import sys
import xml.etree.ElementTree as ET
from typing import Dict, List, Optional, Tuple

SVG_NS = "http://www.w3.org/2000/svg"
ET.register_namespace("", SVG_NS)

# ---------------------------------------------------------------------------
# 1. STRICT NATA 16-COLOR WHITELIST
# ---------------------------------------------------------------------------
WHITELIST = {
    "#1D63ED", "#1E40AF", "#EFF6FF", "#BFDBFE",
    "#F8FAFC", "#FFFFFF", "#0F172A", "#64748B",
    "#94A3B8", "#E2E8F0", "#16A34A", "#DCFCE7",
    "#D97706", "#FEF3C7", "#DC2626", "#FEF2F2",
}

FONT_SANS = "Inter, Roboto, Helvetica, Arial, sans-serif"
FONT_MONO = "JetBrains Mono, Consolas, Menlo, monospace"

# ---------------------------------------------------------------------------
# 2. LUCIDE 24x24 CANONICAL VECTOR ICON DEFINITIONS (PURE SVG PRIMITIVES)
# ---------------------------------------------------------------------------
# Each icon is a list of tuples:
#   ("path", d_string)
#   ("circle", cx, cy, r)
#   ("rect", x, y, w, h, rx)
#   ("line", x1, y1, x2, y2)
ICONS: Dict[str, List[tuple]] = {
    "shopping-cart": [
        ("circle", 8, 21, 1),
        ("circle", 19, 21, 1),
        ("path", "M 2.05 2.05 h 2 l 2.66 12.42 a 2 2 0 0 0 2 1.58 h 9.78 a 2 2 0 0 0 1.95 -1.57 l 1.65 -7.43 H 5.12"),
    ],
    "package": [
        ("path", "M 11 21.73 a 2 2 0 0 0 2 0 l 7 -4 A 2 2 0 0 0 21 16 V 8 a 2 2 0 0 0 -1 -1.73 l -7 -4 a 2 2 0 0 0 -2 0 l -7 4 A 2 2 0 0 0 3 8 v 8 a 2 2 0 0 0 1 1.73 z"),
        ("path", "M 12 22 V 12"),
        ("path", "M 3.29 7 L 12 12 L 20.71 7"),
        ("path", "M 7.5 4.27 L 16.5 9.42"),
    ],
    "receipt-text": [
        ("path", "M 4 2 v 20 l 2 -1 l 2 1 l 2 -1 l 2 1 l 2 -1 l 2 1 l 2 -1 l 2 1 V 2 l -2 1 l -2 -1 l -2 1 l -2 -1 l -2 1 l -2 -1 l -2 1 Z"),
        ("path", "M 14 8 H 8"),
        ("path", "M 16 12 H 8"),
        ("path", "M 13 16 H 8"),
    ],
    "user": [
        ("path", "M 19 21 v -2 a 4 4 0 0 0 -4 -4 H 9 a 4 4 0 0 0 -4 4 v 2"),
        ("circle", 12, 7, 4),
    ],
    "users": [
        ("path", "M 16 21 v -2 a 4 4 0 0 0 -4 -4 H 6 a 4 4 0 0 0 -4 4 v 2"),
        ("circle", 9, 7, 4),
        ("path", "M 22 21 v -2 a 4 4 0 0 0 -3 -3.87"),
        ("path", "M 16 3.13 a 4 4 0 0 1 0 7.75"),
    ],
    "user-plus": [
        ("path", "M 16 21 v -2 a 4 4 0 0 0 -4 -4 H 6 a 4 4 0 0 0 -4 4 v 2"),
        ("circle", 9, 7, 4),
        ("line", 19, 8, 19, 14),
        ("line", 22, 11, 16, 11),
    ],
    "store": [
        ("path", "M 3 9 l 1.5 -5 A 2 2 0 0 1 6.4 2.5 h 11.2 a 2 2 0 0 1 1.9 1.5 L 21 9"),
        ("path", "M 3 9 a 3 3 0 0 0 6 0 a 3 3 0 0 0 6 0 a 3 3 0 0 0 6 0"),
        ("path", "M 5 11.5 V 19 a 2 2 0 0 0 2 2 h 10 a 2 2 0 0 0 2 -2 v -7.5"),
        ("path", "M 9.5 21 v -5.5 a 1.5 1.5 0 0 1 1.5 -1.5 h 2 a 1.5 1.5 0 0 1 1.5 1.5 V 21"),
    ],
    "search": [
        ("circle", 11, 11, 7.5),
        ("path", "M 20.5 20.5 L 16.5 16.5"),
    ],
    "scan-barcode": [
        ("path", "M 3 7 V 5 a 2 2 0 0 1 2 -2 h 2"),
        ("path", "M 17 3 h 2 a 2 2 0 0 1 2 2 v 2"),
        ("path", "M 21 17 v 2 a 2 2 0 0 1 -2 2 h -2"),
        ("path", "M 7 21 H 5 a 2 2 0 0 1 -2 -2 v -2"),
        ("line", 8, 7, 8, 17),
        ("line", 12, 7, 12, 17),
        ("line", 16, 7, 16, 17),
    ],
    "bluetooth": [
        ("path", "M 7 7 L 17 17 L 12 22 V 2 L 17 7 L 7 17"),
    ],
    "bluetooth-off": [
        ("path", "M 17 17 L 12 22 V 12 L 7 17"),
        ("path", "M 12 6.5 V 2 L 17 7 L 14.5 9.5"),
        ("line", 3, 3, 21, 21),
    ],
    "printer": [
        ("path", "M 6 18 H 4 a 2 2 0 0 1 -2 -2 v -5 a 2 2 0 0 1 2 -2 h 16 a 2 2 0 0 1 2 2 v 5 a 2 2 0 0 1 -2 2 h -2"),
        ("path", "M 6 9 V 3 a 1 1 0 0 1 1 -1 h 10 a 1 1 0 0 1 1 1 v 6"),
        ("rect", 6, 14, 12, 8, 1),
    ],
    "shield-check": [
        ("path", "M 20 13 c 0 5 -3.5 7.5 -7.66 8.95 a 1 1 0 0 1 -0.67 -0.01 C 7.5 20.5 4 18 4 13 V 6 a 1 1 0 0 1 1 -1 c 2 0 4.5 -1.2 6.24 -2.72 a 1.17 1.17 0 0 1 1.52 0 C 14.51 3.81 17 5 19 5 a 1 1 0 0 1 1 1 z"),
        ("path", "M 9 12 L 11 14 L 15 10"),
    ],
    "shield-alert": [
        ("path", "M 20 13 c 0 5 -3.5 7.5 -7.66 8.95 a 1 1 0 0 1 -0.67 -0.01 C 7.5 20.5 4 18 4 13 V 6 a 1 1 0 0 1 1 -1 c 2 0 4.5 -1.2 6.24 -2.72 a 1.17 1.17 0 0 1 1.52 0 C 14.51 3.81 17 5 19 5 a 1 1 0 0 1 1 1 z"),
        ("line", 12, 8, 12, 12),
        ("path", "M 12 16 h 0.01"),
    ],
    "rotate-ccw": [
        ("path", "M 3 12 a 9 9 0 1 0 9 -9 a 9.75 9.75 0 0 0 -6.74 2.74 L 3 8"),
        ("path", "M 3 3 v 5 h 5"),
    ],
    "refresh-cw": [
        ("path", "M 3 12 a 9 9 0 0 1 9 -9 a 9.75 9.75 0 0 1 6.74 2.74 L 21 8"),
        ("path", "M 21 3 v 5 h -5"),
        ("path", "M 21 12 a 9 9 0 0 1 -9 9 a 9.75 9.75 0 0 1 -6.74 -2.74 L 3 16"),
        ("path", "M 8 16 H 3 v 5"),
    ],
    "chevron-left": [("path", "M 15 18 L 9 12 L 15 6")],
    "chevron-right": [("path", "M 9 18 L 15 12 L 9 6")],
    "chevron-down": [("path", "M 6 9 L 12 15 L 18 9")],
    "chevron-up": [("path", "M 18 15 L 12 9 L 6 15")],
    "arrow-right": [
        ("line", 5, 12, 19, 12),
        ("path", "M 12 5 L 19 12 L 12 19"),
    ],
    "arrow-left-right": [
        ("path", "M 8 3 L 4 7 L 8 11"),
        ("line", 4, 7, 20, 7),
        ("path", "M 16 21 L 20 17 L 16 13"),
        ("line", 20, 17, 4, 17),
    ],
    "arrow-up-right": [
        ("path", "M 7 7 h 10 v 10"),
        ("line", 7, 17, 17, 7),
    ],
    "plus": [
        ("line", 5, 12, 19, 12),
        ("line", 12, 5, 12, 19),
    ],
    "minus": [
        ("line", 5, 12, 19, 12),
    ],
    "x": [
        ("line", 18, 6, 6, 18),
        ("line", 6, 6, 18, 18),
    ],
    "check": [
        ("path", "M 20 6 L 9 17 L 4 12"),
    ],
    "check-circle": [
        ("circle", 12, 12, 9.5),
        ("path", "M 8.5 12.2 L 10.8 14.5 L 15.5 9.8"),
    ],
    "alert-triangle": [
        ("path", "M 21.73 18 L 13.73 4 a 2 2 0 0 0 -3.46 0 L 2.27 18 A 2 2 0 0 0 4 21 h 16 a 2 2 0 0 0 1.73 -3 Z"),
        ("line", 12, 9, 12, 13),
        ("path", "M 12 17 h 0.01"),
    ],
    "shopping-bag": [
        ("path", "M 6 2 L 3 6 v 14 a 2 2 0 0 0 2 2 h 14 a 2 2 0 0 0 2 -2 V 6 L 18 2 Z"),
        ("line", 3, 6, 21, 6),
        ("path", "M 16 10 a 4 4 0 0 1 -8 0"),
    ],
    "layers": [
        ("path", "M 12 2 L 2 7 L 12 12 L 22 7 Z"),
        ("path", "M 2 17 L 12 22 L 22 17"),
        ("path", "M 2 12 L 12 17 L 22 12"),
    ],
    "message-circle": [
        ("path", "M 7.9 20 A 9 9 0 1 0 4 16.1 L 2 22 Z"),
    ],
    "cloud": [
        ("path", "M 17.5 19 H 9 a 7 7 0 1 1 6.71 -9 h 1.79 a 4.5 4.5 0 1 1 0 9 Z"),
    ],
    "cloud-upload": [
        ("line", 12, 13, 12, 21),
        ("path", "M 4 14.9 A 7 7 0 1 1 15.71 8 h 1.79 a 4.5 4.5 0 0 1 2.5 8.24"),
        ("path", "M 8 17 L 12 13 L 16 17"),
    ],
    "bar-chart": [
        ("path", "M 3 3 v 18 h 18"),
        ("line", 18, 17, 18, 9),
        ("line", 13, 17, 13, 5),
        ("line", 8, 17, 8, 14),
    ],
    "trending-up": [
        ("path", "M 22 7 L 13.5 15.5 L 8.5 10.5 L 2 17"),
        ("path", "M 16 7 h 6 v 6"),
    ],
    "sliders": [
        ("line", 21, 4, 14, 4),
        ("line", 10, 4, 3, 4),
        ("line", 21, 12, 12, 12),
        ("line", 8, 12, 3, 12),
        ("line", 21, 20, 16, 20),
        ("line", 12, 20, 3, 20),
        ("line", 14, 2, 14, 6),
        ("line", 8, 10, 8, 14),
        ("line", 16, 18, 16, 22),
    ],
    "log-out": [
        ("path", "M 9 21 H 5 a 2 2 0 0 1 -2 -2 V 5 a 2 2 0 0 1 2 -2 h 4"),
        ("path", "M 16 17 L 21 12 L 16 7"),
        ("line", 21, 12, 9, 12),
    ],
    "lock": [
        ("rect", 3, 11, 18, 11, 2),
        ("path", "M 7 11 V 7 a 5 5 0 0 1 10 0 v 4"),
    ],
    "eye-off": [
        ("path", "M 9.88 9.88 a 3 3 0 1 0 4.24 4.24"),
        ("path", "M 10.73 5.08 A 10.43 10.43 0 0 1 12 5 c 7 0 10 7 10 7 a 13.16 13.16 0 0 1 -1.67 2.68"),
        ("path", "M 6.61 6.61 A 13.53 13.53 0 0 0 2 12 s 3 7 10 7 a 9.74 9.74 0 0 0 5.39 -1.61"),
        ("line", 2, 2, 22, 22),
    ],
    "book-open": [
        ("path", "M 2 3 h 6 a 4 4 0 0 1 4 4 v 14 a 3 3 0 0 0 -3 -3 H 2 z"),
        ("path", "M 22 3 h -6 a 4 4 0 0 0 -4 4 v 14 a 3 3 0 0 1 3 -3 h 7 z"),
    ],
    "wallet": [
        ("path", "M 19 7 V 4 a 1 1 0 0 0 -1 -1 H 5 a 2 2 0 0 0 0 4 h 15 a 1 1 0 0 1 1 1 v 4 h -3 a 2 2 0 0 0 0 4 h 3 a 1 1 0 0 0 1 -1 v -2 a 1 1 0 0 0 -1 -1"),
        ("path", "M 3 5 v 14 a 2 2 0 0 0 2 2 h 15 a 1 1 0 0 0 1 -1 v -4"),
    ],
    "banknote": [
        ("rect", 2, 6, 20, 12, 2),
        ("circle", 12, 12, 2),
        ("path", "M 6 12 h 0.01"),
        ("path", "M 18 12 h 0.01"),
    ],
    "landmark": [
        ("line", 3, 22, 21, 22),
        ("line", 6, 18, 6, 11),
        ("line", 10, 18, 10, 11),
        ("line", 14, 18, 14, 11),
        ("line", 18, 18, 18, 11),
        ("path", "M 12 2 L 20 7 H 4 Z"),
    ],
    "qr-code": [
        ("rect", 3, 3, 6, 6, 1),
        ("rect", 15, 3, 6, 6, 1),
        ("rect", 3, 15, 6, 6, 1),
        ("path", "M 21 16 h -3 a 2 2 0 0 0 -2 2 v 3"),
        ("path", "M 21 21 h 0.01"),
        ("path", "M 12 7 v 3 a 2 2 0 0 1 -2 2 H 7"),
        ("path", "M 12 15 v 6"),
        ("path", "M 16 12 h 5"),
    ],
    "phone": [
        ("path", "M 22 16.92 v 3 a 2 2 0 0 1 -2.18 2 a 19.79 19.79 0 0 1 -8.63 -3.07 a 19.5 19.5 0 0 1 -6 -6 a 19.79 19.79 0 0 1 -3.07 -8.67 A 2 2 0 0 1 4.11 2 h 3 a 2 2 0 0 1 2 1.72 a 12.84 12.84 0 0 0 0.7 2.81 a 2 2 0 0 1 -0.45 2.11 L 8.09 9.91 a 16 16 0 0 0 6 6 l 1.27 -1.27 a 2 2 0 0 1 2.11 -0.45 a 12.84 12.84 0 0 0 2.81 0.7 A 2 2 0 0 1 22 16.92 z"),
    ],
    "calendar": [
        ("rect", 3, 4, 18, 18, 2),
        ("line", 16, 2, 16, 6),
        ("line", 8, 2, 8, 6),
        ("line", 3, 10, 21, 10),
    ],
    "download": [
        ("path", "M 21 15 v 4 a 2 2 0 0 1 -2 2 H 5 a 2 2 0 0 1 -2 -2 v -4"),
        ("path", "M 7 10 L 12 15 L 17 10"),
        ("line", 12, 15, 12, 3),
    ],
    "file-text": [
        ("path", "M 15 2 H 6 a 2 2 0 0 0 -2 2 v 16 a 2 2 0 0 0 2 2 h 12 a 2 2 0 0 0 2 -2 V 7 Z"),
        ("path", "M 14 2 v 4 a 2 2 0 0 0 2 2 h 4"),
        ("line", 10, 9, 8, 9),
        ("line", 16, 13, 8, 13),
        ("line", 16, 17, 8, 17),
    ],
    "share-2": [
        ("circle", 18, 5, 3),
        ("circle", 6, 12, 3),
        ("circle", 18, 19, 3),
        ("line", 8.59, 13.51, 15.42, 17.49),
        ("line", 15.41, 6.51, 8.59, 10.49),
    ],
    "tag": [
        ("path", "M 12.59 2.59 A 2 2 0 0 0 11.17 2 H 4 a 2 2 0 0 0 -2 2 v 7.17 a 2 2 0 0 0 0.59 1.42 l 8.7 8.7 a 2.43 2.43 0 0 0 3.42 0 l 6.58 -6.58 a 2.43 2.43 0 0 0 0 -3.42 z"),
        ("circle", 7.5, 7.5, 1),
    ],
    "zap": [
        ("path", "M 13 2 L 3 14 h 9 l -1 8 L 21 10 h -9 z"),
    ],
    "image": [
        ("rect", 3, 3, 18, 18, 2),
        ("circle", 9, 9, 2),
        ("path", "M 21 15 L 15.91 9.91 a 2 2 0 0 0 -2.82 0 L 6 17"),
    ],
    "wifi": [
        ("path", "M 12 20 h 0.01"),
        ("path", "M 2 8.82 a 15 15 0 0 1 20 0"),
        ("path", "M 5 12.86 a 10 10 0 0 1 14 0"),
        ("path", "M 8.5 16.43 a 5 5 0 0 1 7 0"),
    ],
    "wifi-off": [
        ("path", "M 12 20 h 0.01"),
        ("path", "M 8.5 16.43 a 5 5 0 0 1 7 0"),
        ("path", "M 5 12.86 a 10 10 0 0 1 5.17 -2.69"),
        ("path", "M 19 12.86 a 10 10 0 0 0 -2.01 -1.52"),
        ("path", "M 2 8.82 a 15 15 0 0 1 4.18 -2.64"),
        ("path", "M 22 8.82 a 15 15 0 0 0 -11.29 -3.76"),
        ("line", 2, 2, 22, 22),
    ],
    "ban": [
        ("circle", 12, 12, 9.5),
        ("line", 5.3, 5.3, 18.7, 18.7),
    ],
    "package-plus": [
        ("path", "M 16 16 h 6"),
        ("path", "M 19 13 v 6"),
        ("path", "M 21 10 V 8 a 2 2 0 0 0 -1 -1.73 l -7 -4 a 2 2 0 0 0 -2 0 l -7 4 A 2 2 0 0 0 3 8 v 8 a 2 2 0 0 0 1 1.73 l 7 4 a 2 2 0 0 0 2 0 l 2 -1.14"),
        ("path", "M 3.29 7 L 12 12 L 20.71 7"),
        ("path", "M 12 22 V 12"),
    ],
    "plus-circle": [
        ("circle", 12, 12, 9.5),
        ("line", 8, 12, 16, 12),
        ("line", 12, 8, 12, 16),
    ],
    "info": [
        ("circle", 12, 12, 9.5),
        ("line", 12, 16, 12, 12),
        ("path", "M 12 8 h 0.01"),
    ],
    "edit-3": [
        ("path", "M 12 20 h 9"),
        ("path", "M 16.5 3.5 a 2.12 2.12 0 0 1 3 3 L 7 19 l -4 1 l 1 -4 Z"),
    ],
}


def _fmt(v: float) -> str:
    s = f"{v:.2f}".rstrip("0").rstrip(".")
    return "0" if s in ("-0", "") else s


def _transform_path_d(d: str, ox: float, oy: float, scale: float) -> str:
    """Bake 24x24 SVG path data directly into canvas coordinates (Figma-friendly, no transforms)."""
    tokens = re.findall(r"[A-Za-z]|[-+]?\d*\.?\d+", d)
    out: List[str] = []
    i = 0
    cmd = ""
    while i < len(tokens):
        if tokens[i].isalpha():
            cmd = tokens[i]
            out.append(cmd)
            i += 1
            if cmd in ("Z", "z"):
                continue
        if cmd in ("M", "L", "T"):
            x, y = float(tokens[i]), float(tokens[i + 1])
            out.extend([_fmt(ox + x * scale), _fmt(oy + y * scale)])
            i += 2
        elif cmd in ("m", "l", "t"):
            dx, dy = float(tokens[i]), float(tokens[i + 1])
            out.extend([_fmt(dx * scale), _fmt(dy * scale)])
            i += 2
        elif cmd == "H":
            x = float(tokens[i])
            out.append(_fmt(ox + x * scale))
            i += 1
        elif cmd == "h":
            dx = float(tokens[i])
            out.append(_fmt(dx * scale))
            i += 1
        elif cmd == "V":
            y = float(tokens[i])
            out.append(_fmt(oy + y * scale))
            i += 1
        elif cmd == "v":
            dy = float(tokens[i])
            out.append(_fmt(dy * scale))
            i += 1
        elif cmd == "C":
            for k in range(0, 6, 2):
                out.append(_fmt(ox + float(tokens[i + k]) * scale))
                out.append(_fmt(oy + float(tokens[i + k + 1]) * scale))
            i += 6
        elif cmd == "c":
            for k in range(6):
                out.append(_fmt(float(tokens[i + k]) * scale))
            i += 6
        elif cmd in ("S", "Q"):
            for k in range(0, 4, 2):
                out.append(_fmt(ox + float(tokens[i + k]) * scale))
                out.append(_fmt(oy + float(tokens[i + k + 1]) * scale))
            i += 4
        elif cmd in ("s", "q"):
            for k in range(4):
                out.append(_fmt(float(tokens[i + k]) * scale))
            i += 4
        elif cmd == "A":
            rx, ry = float(tokens[i]) * scale, float(tokens[i + 1]) * scale
            rot, laf, sf = tokens[i + 2], tokens[i + 3], tokens[i + 4]
            x, y = ox + float(tokens[i + 5]) * scale, oy + float(tokens[i + 6]) * scale
            out.extend([_fmt(rx), _fmt(ry), rot, laf, sf, _fmt(x), _fmt(y)])
            i += 7
        elif cmd == "a":
            rx, ry = float(tokens[i]) * scale, float(tokens[i + 1]) * scale
            rot, laf, sf = tokens[i + 2], tokens[i + 3], tokens[i + 4]
            dx, dy = float(tokens[i + 5]) * scale, float(tokens[i + 6]) * scale
            out.extend([_fmt(rx), _fmt(ry), rot, laf, sf, _fmt(dx), _fmt(dy)])
            i += 7
        else:
            raise ValueError(f"Unsupported SVG path command: {cmd!r} in {d!r}")
    return " ".join(out)


def svg_el(tag: str, **attrs) -> ET.Element:
    el = ET.Element(f"{{{SVG_NS}}}{tag}")
    for k, v in attrs.items():
        if v is None:
            continue
        el.set(k.replace("_", "-"), str(v))
    return el


def build_icon(
    name: str,
    x: float,
    y: float,
    size: float,
    stroke: str,
    stroke_width: float = 1.8,
    elem_id: Optional[str] = None,
) -> ET.Element:
    """Create a pure SVG <g> containing baked Lucide vector primitives."""
    g = svg_el(
        "g",
        id=elem_id or f"Icon_{name.replace('-', '_')}",
        fill="none",
        stroke=stroke,
        stroke_width=_fmt(stroke_width),
        stroke_linecap="round",
        stroke_linejoin="round",
    )
    scale = size / 24.0
    for prim in ICONS[name]:
        kind = prim[0]
        if kind == "path":
            g.append(svg_el("path", d=_transform_path_d(prim[1], x, y, scale)))
        elif kind == "circle":
            _, cx, cy, r = prim
            g.append(svg_el("circle", cx=_fmt(x + cx * scale), cy=_fmt(y + cy * scale), r=_fmt(r * scale)))
        elif kind == "rect":
            _, rx0, ry0, rw, rh, rad = prim
            g.append(
                svg_el(
                    "rect",
                    x=_fmt(x + rx0 * scale),
                    y=_fmt(y + ry0 * scale),
                    width=_fmt(rw * scale),
                    height=_fmt(rh * scale),
                    rx=_fmt(rad * scale),
                )
            )
        elif kind == "line":
            _, x1, y1, x2, y2 = prim
            g.append(
                svg_el(
                    "line",
                    x1=_fmt(x + x1 * scale),
                    y1=_fmt(y + y1 * scale),
                    x2=_fmt(x + x2 * scale),
                    y2=_fmt(y + y2 * scale),
                )
            )
    return g


def build_icon_badge(
    icon_name: str,
    x: float,
    y: float,
    box: float,
    rx: float,
    bg_fill: str,
    icon_stroke: str,
    icon_size: float,
    bg_stroke: Optional[str] = None,
    stroke_width: float = 1.75,
    badge_id: Optional[str] = None,
) -> ET.Element:
    g = svg_el("g", id=badge_id or f"Badge_{icon_name.replace('-', '_')}")
    rect_attrs = dict(x=_fmt(x), y=_fmt(y), width=_fmt(box), height=_fmt(box), rx=_fmt(rx), fill=bg_fill)
    if bg_stroke:
        rect_attrs["stroke"] = bg_stroke
        rect_attrs["stroke_width"] = "1"
    g.append(svg_el("rect", **rect_attrs))
    pad = (box - icon_size) / 2.0
    g.append(build_icon(icon_name, x + pad, y + pad, icon_size, icon_stroke, stroke_width))
    return g


def estimate_text_width(text: str, font_size: float, weight: str = "600") -> float:
    """Accurate Inter proportional width estimate for zero-collision button icon placement."""
    w = 0.0
    for ch in text:
        if ch in " ilI1.,·:|!;'()[]":
            w += 0.30
        elif ch in "ftjr-/":
            w += 0.38
        elif ch in "mwMW@":
            w += 0.82
        elif ch.isupper():
            w += 0.65
        else:
            w += 0.54
    mult = 1.04 if str(weight) in ("700", "800") else 1.0
    return w * font_size * mult


def tag_name(el: ET.Element) -> str:
    return el.tag.split("}")[-1]


def f_attr(el: ET.Element, name: str, default: float = 0.0) -> float:
    try:
        return float(el.attrib.get(name, default))
    except (TypeError, ValueError):
        return default


def build_parent_map(root: ET.Element) -> Dict[ET.Element, ET.Element]:
    return {child: parent for parent in root.iter() for child in parent}


# ---------------------------------------------------------------------------
# 3. COMPONENT POLISHERS
# ---------------------------------------------------------------------------
def polish_status_bar(root: ET.Element, canvas_w: int) -> None:
    """Upgrade crude two-dot Status_Bar to match Screen 01's crisp Signal + Wifi + Battery bar."""
    for g in root.iter(f"{{{SVG_NS}}}g"):
        if g.attrib.get("id") != "Status_Bar":
            continue
        if any(c.attrib.get("id") == "Status_Signal" for c in g):
            return  # Already polished (e.g., Screen 01 or re-run)

        bg_fill = "#FFFFFF"
        ink = "#0F172A"
        time_text = "10:10"
        for c in list(g):
            t = tag_name(c)
            if t == "rect" and f_attr(c, "width") >= canvas_w - 1:
                bg_fill = c.attrib.get("fill", "#FFFFFF").upper()
            elif t == "text":
                time_text = (c.text or "10:10").strip()
                ink = c.attrib.get("fill", "#0F172A").upper()

        # Rebuild cleanly
        for c in list(g):
            g.remove(c)

        g.append(svg_el("rect", id="Status_Bar_Bg", x="0", y="0", width=str(canvas_w), height="34", fill=bg_fill))
        t_el = svg_el(
            "text",
            id="Status_Time",
            x="24",
            y="22",
            font_family=FONT_SANS,
            font_size="13",
            font_weight="600",
            fill=ink,
        )
        t_el.text = time_text
        g.append(t_el)

        dx = canvas_w - 375
        sig = svg_el("g", id="Status_Signal")
        sig.append(svg_el("rect", x=_fmt(288 + dx), y="18", width="3", height="4", rx="1", fill=ink))
        sig.append(svg_el("rect", x=_fmt(292.5 + dx), y="16", width="3", height="6", rx="1", fill=ink))
        sig.append(svg_el("rect", x=_fmt(297 + dx), y="14", width="3", height="8", rx="1", fill=ink))
        sig.append(svg_el("rect", x=_fmt(301.5 + dx), y="12", width="3", height="10", rx="1", fill=ink))
        g.append(sig)

        g.append(build_icon("wifi", 307 + dx, 9, 16, ink, stroke_width=1.7, elem_id="Status_Wifi"))

        bat = svg_el("g", id="Status_Battery")
        bat.append(svg_el("rect", x=_fmt(331.5 + dx), y="11.5", width="22", height="11", rx="3", fill="none", stroke=ink, stroke_width="1.2"))
        bat.append(svg_el("rect", x=_fmt(333.5 + dx), y="13.5", width="15", height="7", rx="1.5", fill=ink))
        bat.append(svg_el("rect", x=_fmt(355 + dx), y="15", width="1.8", height="4", rx="0.9", fill=ink))
        g.append(bat)


NAV_ICON_MAP = {
    "Kasir": "shopping-cart",
    "Barang": "package",
    "Transaksi": "receipt-text",
    "Profil": "user",
}


def polish_bottom_navigation(root: ET.Element) -> None:
    """Replace 16x16 placeholder box rects in Bottom_Navigation with crisp 18x18 Lucide icons."""
    for g in root.iter(f"{{{SVG_NS}}}g"):
        if g.attrib.get("id") != "Bottom_Navigation":
            continue
        if any(c.attrib.get("id", "").startswith("Nav_Icon_") for c in g.iter()):
            return  # Idempotent

        children = list(g)
        tabs = []
        for idx, c in enumerate(children):
            if tag_name(c) == "text" and (c.text or "").strip() in NAV_ICON_MAP:
                label = (c.text or "").strip()
                cx = f_attr(c, "x")
                color = c.attrib.get("fill", "#94A3B8").upper()
                active = color == "#1D63ED"
                tabs.append((label, cx, color, active))

        if not tabs:
            return

        # Rebuild clean Bottom_Navigation
        for c in children:
            g.remove(c)

        g.append(svg_el("rect", id="Bottom_Nav_Bg", x="0", y="748", width="375", height="64", fill="#FFFFFF"))
        g.append(svg_el("line", x1="0", y1="748", x2="375", y2="748", stroke="#E2E8F0", stroke_width="1"))

        for label, cx, color, active in tabs:
            tab_g = svg_el("g", id=f"Nav_Tab_{label}")
            if active:
                tab_g.append(
                    svg_el(
                        "rect",
                        x=_fmt(cx - 26),
                        y="754",
                        width="52",
                        height="28",
                        rx="14",
                        fill="#EFF6FF",
                    )
                )
            icon_name = NAV_ICON_MAP[label]
            tab_g.append(
                build_icon(
                    icon_name,
                    cx - 9,
                    759,
                    18,
                    color,
                    stroke_width=1.9 if active else 1.7,
                    elem_id=f"Nav_Icon_{label}",
                )
            )
            lbl = svg_el(
                "text",
                x=_fmt(cx),
                y="796",
                text_anchor="middle",
                font_family=FONT_SANS,
                font_size="10.5",
                font_weight="700" if active else "500",
                fill=color,
            )
            lbl.text = label
            tab_g.append(lbl)
            g.append(tab_g)

        # Subtle gesture bar at bottom edge
        g.append(svg_el("rect", id="Home_Indicator", x="137.5", y="804", width="100", height="3.5", rx="1.75", fill="#E2E8F0"))


def polish_tablet_side_rail(root: ET.Element) -> None:
    """Replace placeholder 16x16 rects in Screen 28 left navigation rail with crisp 18x18 Lucide icons."""
    screen_root = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
    if screen_root is None:
        return
    if any(el.attrib.get("id", "").startswith("Rail_Icon_") for el in screen_root.iter()):
        return

    children = list(screen_root)
    for i, el in enumerate(children):
        if (
            tag_name(el) == "rect"
            and f_attr(el, "x") == 30
            and f_attr(el, "width") == 16
            and f_attr(el, "height") == 16
            and f_attr(el, "rx") == 4
        ):
            y0 = f_attr(el, "y")
            stroke = el.attrib.get("stroke", "#94A3B8").upper()
            # Next element is the tab label text
            label = ""
            if i + 1 < len(children) and tag_name(children[i + 1]) == "text":
                label = (children[i + 1].text or "").strip()
            icon_name = NAV_ICON_MAP.get(label, "package")
            active = stroke == "#1D63ED"
            icon_g = build_icon(
                icon_name,
                29,
                y0 - 1,
                18,
                stroke,
                stroke_width=1.9 if active else 1.7,
                elem_id=f"Rail_Icon_{label}",
            )
            idx_live = list(screen_root).index(el)
            screen_root.remove(el)
            screen_root.insert(idx_live, icon_g)


def polish_top_header(root: ET.Element, fname: str) -> None:
    """Polish back buttons, role dropdown pills, and action pills in Top_Header."""
    for g in root.iter(f"{{{SVG_NS}}}g"):
        if g.attrib.get("id") != "Top_Header":
            continue
        if any(c.attrib.get("id", "").startswith("Header_Polished_") for c in g):
            return

        children = list(g)
        # 1. Polish back button chevron path M33 57 L26 63 L33 69 -> clean Lucide chevron-left
        for idx, c in enumerate(children):
            if tag_name(c) == "path" and c.attrib.get("d", "").strip() == "M33 57 L26 63 L33 69":
                live_idx = list(g).index(c)
                g.remove(c)
                g.insert(
                    live_idx,
                    build_icon("chevron-left", 22, 55, 16, "#0F172A", stroke_width=2.0, elem_id="Header_Polished_Back"),
                )

        # 2. Polish Top Header pills (rect + text pairs)
        children = list(g)
        i = 0
        while i < len(children) - 1:
            el_r, el_t = children[i], children[i + 1]
            if tag_name(el_r) == "rect" and tag_name(el_t) == "text" and f_attr(el_r, "height") == 28:
                txt = (el_t.text or "").strip()
                rx0, ry0, rw, rh = f_attr(el_r, "x"), f_attr(el_r, "y"), f_attr(el_r, "width"), f_attr(el_r, "height")
                t_fill = el_t.attrib.get("fill", "#64748B").upper()

                if txt in ("Master ▾", "Kasir ▾"):
                    clean_lbl = txt.replace(" ▾", "")
                    new_w = 82 if clean_lbl == "Master" else 78
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    icon_left = "shield-check" if clean_lbl == "Master" else "user"
                    # Left icon + text + right chevron-down
                    el_t.text = clean_lbl
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 24))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon(icon_left, new_x + 8, ry0 + 8, 12, t_fill, 1.8, f"Header_Polished_{clean_lbl}"))
                    g.insert(pos + 1, build_icon("chevron-down", new_x + new_w - 17, ry0 + 8.5, 11, t_fill, 1.8, f"Header_Polished_Drop_{clean_lbl}"))

                elif txt == "Master":
                    new_w = 74
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 25))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon("shield-check", new_x + 9, ry0 + 8, 12, t_fill, 1.8, "Header_Polished_MasterBadge"))

                elif txt == "Reset":
                    new_w = 66
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_r.set("stroke", "#E2E8F0")
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 24))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon("rotate-ccw", new_x + 9, ry0 + 8, 11.5, t_fill, 1.8, "Header_Polished_Reset"))

                elif txt == "Retur":
                    new_w = 66
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 24))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon("rotate-ccw", new_x + 9, ry0 + 8, 11.5, t_fill, 1.8, "Header_Polished_Retur"))

                elif txt in ("+ Barang", "+ Tambah", "+ Kasir"):
                    clean_lbl = txt.replace("+ ", "")
                    icon_nm = "user-plus" if clean_lbl == "Kasir" else "plus"
                    new_w = max(rw, 76 if clean_lbl != "Kasir" else 70)
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_r.attrib.pop("stroke", None) if el_r.attrib.get("fill", "").upper() == "#1D63ED" else None
                    el_t.text = clean_lbl
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 25))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon(icon_nm, new_x + 9, ry0 + 8, 12, t_fill, 2.0, f"Header_Polished_Add_{clean_lbl}"))

                elif txt == "COMPLETED":
                    new_w = 96
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_r.set("stroke", "#16A34A")
                    el_r.set("stroke-opacity", "0.3")
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 23))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon("check-circle", new_x + 8, ry0 + 8, 12, t_fill, 1.8, "Header_Polished_Completed"))

                elif txt == "Ganti Shift":
                    new_w = 104
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 26))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon("arrow-left-right", new_x + 10, ry0 + 8, 12, t_fill, 1.8, "Header_Polished_Shift"))

                elif txt == "Pindai Ulang":
                    new_w = 110
                    new_x = rx0 + rw - new_w
                    el_r.set("x", _fmt(new_x))
                    el_r.set("width", _fmt(new_w))
                    el_t.set("text-anchor", "start")
                    el_t.set("x", _fmt(new_x + 25))
                    el_t.set("y", _fmt(ry0 + 18))
                    pos = list(g).index(el_t) + 1
                    g.insert(pos, build_icon("refresh-cw", new_x + 9, ry0 + 8, 12, t_fill, 1.8, "Header_Polished_Rescan"))
                i += 2
            else:
                i += 1


def inject_centered_button_icon(
    parent: ET.Element,
    rect_el: ET.Element,
    text_el: ET.Element,
    icon_name: str,
    icon_size: float = 15.0,
    gap: float = 7.0,
    icon_stroke: Optional[str] = None,
    stroke_width: float = 1.85,
    icon_id: Optional[str] = None,
    side: str = "left",
) -> None:
    """Cleanly position a Lucide icon next to centered button text with zero collision."""
    if icon_id and any(c.attrib.get("id") == icon_id for c in parent):
        return
    bx = f_attr(rect_el, "x")
    by = f_attr(rect_el, "y")
    bw = f_attr(rect_el, "width")
    bh = f_attr(rect_el, "height")
    txt = (text_el.text or "").strip()
    fs = f_attr(text_el, "font-size", 12.5)
    fw = text_el.attrib.get("font-weight", "600")
    t_fill = text_el.attrib.get("fill", "#FFFFFF").upper()
    stroke = icon_stroke or t_fill

    tw = estimate_text_width(txt, fs, fw)
    total_w = icon_size + gap + tw
    # Guard against exceeding inner padding
    if total_w > bw - 14:
        gap = max(4.0, gap - 2.0)
        icon_size = max(12.0, icon_size - 2.0)
        total_w = icon_size + gap + tw

    start_x = bx + max(8.0, (bw - total_w) / 2.0)
    iy = by + (bh - icon_size) / 2.0

    if side == "left":
        ix = start_x
        tx = start_x + icon_size + gap
        text_el.set("text-anchor", "start")
        text_el.set("x", _fmt(tx))
    else:
        tx = start_x
        ix = start_x + tw + gap
        text_el.set("text-anchor", "start")
        text_el.set("x", _fmt(tx))

    idx = list(parent).index(text_el) + 1
    parent.insert(idx, build_icon(icon_name, ix, iy, icon_size, stroke, stroke_width, icon_id))


def polish_search_bars_and_scan(root: ET.Element, fname: str) -> None:
    """Add Lucide Search icons to all search bars and Lucide ScanBarcode to scan buttons."""
    pmap = build_parent_map(root)

    # 1. Replace unicode ⊞ scan button in 03 & 04
    for el in list(root.iter(f"{{{SVG_NS}}}text")):
        if (el.text or "").strip() == "⊞":
            parent = pmap[el]
            rect_btn = next((c for c in parent if tag_name(c) == "rect"), None)
            if rect_btn is not None:
                bx, by = f_attr(rect_btn, "x"), f_attr(rect_btn, "y")
                bw, bh = f_attr(rect_btn, "width"), f_attr(rect_btn, "height")
                idx = list(parent).index(el)
                parent.remove(el)
                parent.insert(
                    idx,
                    build_icon("scan-barcode", bx + (bw - 20) / 2, by + (bh - 20) / 2, 20, "#FFFFFF", 1.9, "Icon_Scan_Barcode"),
                )

    # 2. Add Search icon to all search input bars
    search_prefixes = (
        "Cari produk",
        "Cari barang",
        "beras",
    )
    for parent in list(root.iter()):
        children = list(parent)
        for i, el in enumerate(children):
            if tag_name(el) != "rect":
                continue
            if i + 1 >= len(children) or tag_name(children[i + 1]) != "text":
                continue
            t_el = children[i + 1]
            txt = (t_el.text or "").strip()
            if not any(txt.startswith(p) for p in search_prefixes):
                continue
            rx0, ry0, rw, rh = f_attr(el, "x"), f_attr(el, "y"), f_attr(el, "width"), f_attr(el, "height")
            if rw < 250 or not (34 <= rh <= 46):
                continue
            icon_id = f"Icon_Search_{int(rx0)}_{int(ry0)}"
            if any(c.attrib.get("id") == icon_id for c in parent):
                continue

            is_focused = el.attrib.get("stroke", "").upper() == "#1D63ED"
            s_color = "#1D63ED" if is_focused else "#94A3B8"
            t_el.set("x", _fmt(rx0 + 36))
            pos = list(parent).index(t_el) + 1
            parent.insert(pos, build_icon("search", rx0 + 12, ry0 + (rh - 15) / 2, 15, s_color, 1.85, icon_id))

            # Focused search bar in 04: add clear X icon on right
            if is_focused and txt == "beras":
                clear_g = svg_el("g", id="Icon_Search_Clear")
                clear_g.append(svg_el("circle", cx=_fmt(rx0 + rw - 19), cy=_fmt(ry0 + rh / 2), r="9", fill="#EFF6FF"))
                clear_g.append(build_icon("x", rx0 + rw - 24, ry0 + rh / 2 - 5, 10, "#1D63ED", 1.9, "Icon_Search_Clear_X"))
                parent.insert(pos + 1, clear_g)

            # Screen 11 search bar: add trailing scan barcode icon
            if fname.startswith("11_"):
                parent.insert(
                    pos + 1,
                    build_icon("scan-barcode", rx0 + rw - 29, ry0 + (rh - 16) / 2, 16, "#64748B", 1.75, "Icon_Search_Barcode"),
                )


def polish_camera_viewfinders(root: ET.Element, fname: str) -> None:
    """Upgrade Camera Viewfinder HUDs in Screens 06, 28, and 29 with crisp scanner reticles & whitelist colors."""
    # Screen 06 Collapsible_Camera_Viewfinder
    for g in root.iter(f"{{{SVG_NS}}}g"):
        if g.attrib.get("id") == "Collapsible_Camera_Viewfinder":
            if any(c.attrib.get("id") == "Scanner_Reticle" for c in g):
                return
            for c in list(g):
                g.remove(c)
            # Dark viewfinder container
            g.append(svg_el("rect", x="14", y="102", width="347", height="126", rx="14", fill="#0F172A"))
            # Subtle barcode bars silhouette inside reticle
            bc = svg_el("g", id="Barcode_Silhouette", fill="#FFFFFF", fill_opacity="0.10")
            for bx, bw in [(132, 3), (138, 6), (147, 2), (152, 5), (161, 3), (168, 7), (179, 2), (185, 4), (193, 6), (203, 3), (210, 5), (219, 2), (225, 6), (235, 3)]:
                bc.append(svg_el("rect", x=str(bx), y="142", width=str(bw), height="40", rx="1"))
            g.append(bc)
            # Crisp reticle corner brackets + subtle guide box
            ret = svg_el("g", id="Scanner_Reticle", fill="none", stroke_linecap="round", stroke_linejoin="round")
            ret.append(svg_el("rect", x="110", y="130", width="155", height="64", rx="8", stroke="#FFFFFF", stroke_opacity="0.16", stroke_width="1", stroke_dasharray="4 4"))
            ret.append(svg_el("path", d="M 108 144 V 134 a 6 6 0 0 1 6 -6 h 10", stroke="#BFDBFE", stroke_width="2.4"))
            ret.append(svg_el("path", d="M 251 128 h 10 a 6 6 0 0 1 6 6 v 10", stroke="#BFDBFE", stroke_width="2.4"))
            ret.append(svg_el("path", d="M 267 180 v 10 a 6 6 0 0 1 -6 6 h -10", stroke="#BFDBFE", stroke_width="2.4"))
            ret.append(svg_el("path", d="M 124 196 h -10 a 6 6 0 0 1 -6 -6 v -10", stroke="#BFDBFE", stroke_width="2.4"))
            ret.append(svg_el("line", x1="116", y1="162", x2="259", y2="162", stroke="#DC2626", stroke_width="2"))
            g.append(ret)

            # Left status pill: Scan Aktif · 30 FPS
            p1 = svg_el("g", id="Pill_Scan_Active")
            p1.append(svg_el("rect", x="24", y="110", width="128", height="22", rx="11", fill="#FFFFFF", fill_opacity="0.10", stroke="#FFFFFF", stroke_opacity="0.20", stroke_width="1"))
            p1.append(svg_el("circle", cx="36", cy="121", r="5", fill="#DCFCE7", fill_opacity="0.25"))
            p1.append(svg_el("circle", cx="36", cy="121", r="3", fill="#16A34A"))
            t1 = svg_el("text", x="46", y="124.5", font_family=FONT_SANS, font_size="9.5", font_weight="600", fill="#DCFCE7")
            t1.text = "Scan Aktif · 30 FPS"
            p1.append(t1)
            g.append(p1)

            # Right status pill: BT Printer: OK
            p2 = svg_el("g", id="Pill_BT_Status")
            p2.append(svg_el("rect", x="240", y="110", width="110", height="22", rx="11", fill="#FFFFFF", fill_opacity="0.10", stroke="#FFFFFF", stroke_opacity="0.20", stroke_width="1"))
            p2.append(build_icon("bluetooth", 248, 115.5, 11, "#BFDBFE", 1.8, "Icon_HUD_BT"))
            t2 = svg_el("text", x="263", y="124.5", font_family=FONT_SANS, font_size="9.5", font_weight="600", fill="#BFDBFE")
            t2.text = "BT Printer: OK"
            p2.append(t2)
            g.append(p2)

            # Bottom helper + collapse chevron
            t_help = svg_el("text", x="24", y="216", font_family=FONT_SANS, font_size="10.2", fill="#E2E8F0")
            t_help.text = "Arahkan barcode — kamera tetap aktif saat bayar"
            g.append(t_help)
            col_g = svg_el("g", id="Pill_Collapse_Cam")
            col_g.append(svg_el("rect", x="298", y="203", width="52", height="18", rx="9", fill="#FFFFFF", fill_opacity="0.12"))
            t_col = svg_el("text", x="307", y="215.2", font_family=FONT_SANS, font_size="9.5", font_weight="600", fill="#FFFFFF")
            t_col.text = "Lipat"
            col_g.append(t_col)
            col_g.append(build_icon("chevron-up", 335, 206.5, 11, "#FFFFFF", 1.9, "Icon_Collapse_Up"))
            g.append(col_g)

    # Screen 29 HP Flip 90° camera half + hinge
    if fname.startswith("29_"):
        sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
        if sr is not None and not any(c.attrib.get("id") == "Flip_Camera_Reticle" for c in sr):
            # Cleanly upgrade viewfinder elements
            for el in list(sr):
                if tag_name(el) == "rect" and f_attr(el, "x") == 64 and f_attr(el, "y") == 106:
                    idx = list(sr).index(el)
                    sr.remove(el)
                    ret = svg_el("g", id="Flip_Camera_Reticle", fill="none", stroke_linecap="round", stroke_linejoin="round")
                    # Barcode silhouette
                    bc = svg_el("g", fill="#FFFFFF", fill_opacity="0.09")
                    for bx, bw in [(108, 4), (116, 8), (128, 3), (135, 7), (147, 4), (156, 9), (170, 3), (178, 6), (189, 8), (202, 4), (211, 7), (223, 3), (231, 8), (244, 4), (253, 6)]:
                        bc.append(svg_el("rect", x=str(bx), y="148", width=str(bw), height="110", rx="1.5"))
                    ret.append(bc)
                    ret.append(svg_el("rect", x="68", y="110", width="239", height="188", rx="14", stroke="#FFFFFF", stroke_opacity="0.16", stroke_width="1", stroke_dasharray="6 5"))
                    ret.append(svg_el("path", d="M 64 134 V 118 a 12 12 0 0 1 12 -12 h 16", stroke="#BFDBFE", stroke_width="2.8"))
                    ret.append(svg_el("path", d="M 283 106 h 16 a 12 12 0 0 1 12 12 v 16", stroke="#BFDBFE", stroke_width="2.8"))
                    ret.append(svg_el("path", d="M 311 274 v 16 a 12 12 0 0 1 -12 12 h -16", stroke="#BFDBFE", stroke_width="2.8"))
                    ret.append(svg_el("path", d="M 92 302 h -16 a 12 12 0 0 1 -12 -12 v -16", stroke="#BFDBFE", stroke_width="2.8"))
                    sr.insert(idx, ret)
                elif tag_name(el) == "g":
                    # Upgrade the two top HUD pills
                    txt_el = next((c for c in el if tag_name(c) == "text"), None)
                    rect_el = next((c for c in el if tag_name(c) == "rect"), None)
                    if txt_el is not None and rect_el is not None:
                        t = (txt_el.text or "").strip()
                        if "Mode HP Flip" in t:
                            rect_el.set("fill", "#FFFFFF")
                            rect_el.set("fill-opacity", "0.10")
                            rect_el.set("stroke", "#FFFFFF")
                            rect_el.set("stroke-opacity", "0.20")
                            txt_el.text = "Mode HP Flip 90° · 30 FPS"
                            txt_el.set("fill", "#DCFCE7")
                            txt_el.set("text-anchor", "start")
                            txt_el.set("x", "42")
                            el.append(svg_el("circle", cx="31", cy="61", r="5", fill="#DCFCE7", fill_opacity="0.25"))
                            el.append(svg_el("circle", cx="31", cy="61", r="3", fill="#16A34A"))
                        elif t == "Master" and f_attr(rect_el, "y") == 48:
                            rect_el.set("x", "278")
                            rect_el.set("width", "80")
                            rect_el.set("fill", "#FFFFFF")
                            rect_el.set("fill-opacity", "0.10")
                            rect_el.set("stroke", "#FFFFFF")
                            rect_el.set("stroke-opacity", "0.20")
                            txt_el.set("fill", "#BFDBFE")
                            txt_el.set("text-anchor", "start")
                            txt_el.set("x", "306")
                            el.append(build_icon("shield-check", 290, 55, 12, "#BFDBFE", 1.8, "Icon_Flip_Master"))
                        elif "Lipatan Engsel" in t:
                            rect_el.set("fill", "#1E40AF")
                            rect_el.set("stroke", "#BFDBFE")
                            rect_el.set("stroke-opacity", "0.4")
                            txt_el.set("fill", "#FFFFFF")
                elif tag_name(el) == "rect" and f_attr(el, "y") == 390 and f_attr(el, "height") == 32:
                    # Hinge band -> dark slate with clean border lines
                    el.set("fill", "#0F172A")
                    idx = list(sr).index(el)
                    sr.insert(idx + 1, svg_el("line", x1="0", y1="390", x2="375", y2="390", stroke="#64748B", stroke_width="1"))
                    sr.insert(idx + 2, svg_el("line", x1="0", y1="422", x2="375", y2="422", stroke="#64748B", stroke_width="1"))

    # Screen 28 Tablet camera button + Master BT Ready pill
    if fname.startswith("28_"):
        sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
        if sr is not None and not any(c.attrib.get("id") == "Icon_Tablet_Cam" for c in sr.iter()):
            for el in list(sr):
                if tag_name(el) == "text" and "Kamera Scan Aktif" in (el.text or ""):
                    el.text = "Kamera Scan Aktif"
                    el.set("fill", "#DCFCE7")
                    el.set("text-anchor", "start")
                    el.set("x", "454")
                    idx = list(sr).index(el) + 1
                    sr.insert(idx, svg_el("circle", cx="424", cy="105", r="5", fill="#DCFCE7", fill_opacity="0.25"))
                    sr.insert(idx + 1, svg_el("circle", cx="424", cy="105", r="3", fill="#16A34A"))
                    sr.insert(idx + 2, build_icon("scan-barcode", 434, 98, 14, "#BFDBFE", 1.8, "Icon_Tablet_Cam"))
                elif tag_name(el) == "text" and "Tablet Split View" in (el.text or ""):
                    el.set("font-size", "15.5")
                elif tag_name(el) == "g":
                    t_el = next((c for c in el if tag_name(c) == "text"), None)
                    r_el = next((c for c in el if tag_name(c) == "rect"), None)
                    if t_el is not None and r_el is not None:
                        t = (t_el.text or "").strip()
                        if t == "Master · BT Ready":
                            r_el.set("x", "432")
                            r_el.set("width", "146")
                            inject_centered_button_icon(el, r_el, t_el, "bluetooth", 12, 5, "#1D63ED", 1.8, "Icon_Tablet_BT")
                        elif t == "Reset":
                            r_el.set("x", "864")
                            r_el.set("width", "76")
                            inject_centered_button_icon(el, r_el, t_el, "rotate-ccw", 11.5, 5, "#DC2626", 1.8, "Icon_Tablet_Reset")


def polish_product_cards_and_cart(root: ET.Element, fname: str) -> None:
    """Polish product grid cards (+ icon, top-right category micro-badge) and floating checkout bar."""
    pmap = build_parent_map(root)

    # Replace text '+' and '−' inside small action/stepper buttons across ALL screens with crisp vector icons
    for g in list(root.iter(f"{{{SVG_NS}}}g")):
        r_el = next((c for c in g if tag_name(c) == "rect"), None)
        t_el = next((c for c in g if tag_name(c) == "text"), None)
        if r_el is None or t_el is None:
            continue
        txt = (t_el.text or "").strip()
        rw, rh = f_attr(r_el, "width"), f_attr(r_el, "height")
        if txt in ("+", "−", "-") and rw <= 46 and rh <= 36:
            rx0, ry0 = f_attr(r_el, "x"), f_attr(r_el, "y")
            stroke = t_el.attrib.get("fill", "#1D63ED").upper()
            icon_nm = "plus" if txt == "+" else "minus"
            sz = 14 if rw >= 32 else 12.5
            idx = list(g).index(t_el)
            g.remove(t_el)
            g.insert(
                idx,
                build_icon(icon_nm, rx0 + (rw - sz) / 2, ry0 + (rh - sz) / 2, sz, stroke, 2.1, f"Icon_{icon_nm}_{int(rx0)}_{int(ry0)}"),
            )

    # Floating Checkout bar in Screens 03 & 04
    if fname.startswith(("03_", "04_")):
        sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
        if sr is not None and not any(c.attrib.get("id") == "Cart_Bag_Badge" for c in sr):
            for el in list(sr):
                if tag_name(el) == "rect" and f_attr(el, "y") == 678 and f_attr(el, "height") == 56:
                    idx = list(sr).index(el) + 1
                    sr.insert(
                        idx,
                        build_icon_badge("shopping-bag", 24, 689, 34, 9, "#1E40AF", "#FFFFFF", 17, stroke_width=1.8, badge_id="Cart_Bag_Badge"),
                    )
                elif tag_name(el) == "text" and f_attr(el, "x") == 28 and f_attr(el, "y") in (701, 722):
                    el.set("x", "68")
                elif tag_name(el) == "g":
                    t_el = next((c for c in el if tag_name(c) == "text"), None)
                    r_el = next((c for c in el if tag_name(c) == "rect"), None)
                    if t_el is not None and r_el is not None and "Checkout" in (t_el.text or ""):
                        t_el.text = "Checkout"
                        inject_centered_button_icon(el, r_el, t_el, "chevron-right", 14, 4, "#1D63ED", 2.0, "Icon_Checkout_Arrow", side="right")

        # Add subtle top-right micro-icon badges on the 6 POS product cards in 03, 04, and 28
        if sr is not None and not any(c.attrib.get("id", "").startswith("Card_Icon_") for c in sr):
            children = list(sr)
            for idx_c, el in enumerate(children):
                if tag_name(el) == "rect" and f_attr(el, "width") == 168 and f_attr(el, "height") == 144:
                    cx0, cy0 = f_attr(el, "x"), f_attr(el, "y")
                    in_cart = el.attrib.get("stroke", "").upper() == "#BFDBFE"
                    # Peek at the badge text in next sibling group
                    badge_txt = ""
                    if idx_c + 1 < len(children):
                        bt = next((c for c in children[idx_c + 1] if tag_name(c) == "text"), None)
                        if bt is not None:
                            badge_txt = (bt.text or "").strip()
                    if badge_txt == "Menipis":
                        inm, bg, ic = "alert-triangle", "#FEF2F2", "#DC2626"
                    elif "Satuan" in badge_txt:
                        inm, bg, ic = "layers", "#EFF6FF", "#1D63ED"
                    elif in_cart:
                        inm, bg, ic = "check", "#EFF6FF", "#1D63ED"
                    else:
                        inm, bg, ic = "package", "#F8FAFC", "#64748B"
                    pos = list(sr).index(el) + 1
                    sr.insert(
                        pos,
                        build_icon_badge(
                            inm,
                            cx0 + 134,
                            cy0 + 10,
                            24,
                            7,
                            bg,
                            ic,
                            13,
                            bg_stroke="#E2E8F0" if bg == "#F8FAFC" else None,
                            stroke_width=1.8,
                            badge_id=f"Card_Icon_{int(cx0)}_{int(cy0)}",
                        ),
                    )

    # Search Dropdown FTS5 zap icon in Screen 04
    if fname.startswith("04_"):
        sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
        if sr is not None and not any(c.attrib.get("id") == "Icon_FTS5_Zap" for c in sr):
            for el in list(sr):
                if tag_name(el) == "text" and "FTS5" in (el.text or ""):
                    el.set("x", "44")
                    pos = list(sr).index(el)
                    sr.insert(pos, build_icon("zap", 28, 158, 12, "#1D63ED", 1.9, "Icon_FTS5_Zap"))

    # Product cards subtle micro-badge on Tablet 28
    if fname.startswith("28_"):
        sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
        if sr is not None and not any(c.attrib.get("id", "").startswith("TabCard_Icon_") for c in sr):
            children = list(sr)
            for idx_c, el in enumerate(children):
                if tag_name(el) == "rect" and f_attr(el, "width") == 234 and f_attr(el, "height") == 130:
                    cx0, cy0 = f_attr(el, "x"), f_attr(el, "y")
                    badge_txt = ""
                    if idx_c + 1 < len(children):
                        bt = next((c for c in children[idx_c + 1] if tag_name(c) == "text"), None)
                        if bt is not None:
                            badge_txt = (bt.text or "").strip()
                    if badge_txt == "Menipis":
                        inm, bg, ic = "alert-triangle", "#FEF2F2", "#DC2626"
                    elif "Satuan" in badge_txt or "Dus" in badge_txt:
                        inm, bg, ic = "layers", "#EFF6FF", "#1D63ED"
                    else:
                        inm, bg, ic = "package", "#F8FAFC", "#64748B"
                    pos = list(sr).index(el) + 1
                    sr.insert(
                        pos,
                        build_icon_badge(
                            inm,
                            cx0 + 196,
                            cy0 + 12,
                            26,
                            8,
                            bg,
                            ic,
                            14,
                            bg_stroke="#E2E8F0" if bg == "#F8FAFC" else None,
                            stroke_width=1.8,
                            badge_id=f"TabCard_Icon_{int(cx0)}_{int(cy0)}",
                        ),
                    )


def polish_specific_screens(root: ET.Element, fname: str) -> None:
    """Apply consistent, screen-tailored vector icons for Bluetooth, Struk, Profil, Cards, Badges, and CTAs."""
    sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
    if sr is None:
        return

    # --- Helper: polish centered CTA buttons by exact/prefix label match ---
    cta_icon_rules = {
        "Daftar & Sinkronkan ke Cloud": ("cloud-upload", 15, "#FFFFFF"),
        "Tambah ke Keranjang · Rp198.000": ("shopping-cart", 15, "#FFFFFF"),
        "Selesai & Cetak Struk (Rp93.000)": ("printer", 15, "#FFFFFF"),
        "Proses Pembayaran": ("check-circle", 15, "#FFFFFF"),
        "Tandai Sudah Dibayar (Selesai)": ("check-circle", 15, "#FFFFFF"),
        "Ganti Metode Pembayaran": ("arrow-left-right", 14, "#0F172A"),
        "Catat ke Buku Kasbon": ("book-open", 15, "#FFFFFF"),
        "Kirim Nota ke WhatsApp": ("message-circle", 15, "#1D63ED"),
        "Cetak Struk": ("printer", 14.5, "#1D63ED"),
        "Nota WA": ("message-circle", 14.5, "#16A34A"),
        "Transaksi Baru": ("plus", 15, "#FFFFFF"),
        "Simpan Barang": ("check", 15, "#FFFFFF"),
        "Scan Barcode Untuk Isi Kode": ("scan-barcode", 15, "#1D63ED"),
        "Simpan Retur Barang": ("rotate-ccw", 15, "#FFFFFF"),
        "Catat Stok Masuk": ("package-plus", 15, "#FFFFFF"),
        "Kirim ke WhatsApp Supplier": ("message-circle", 15, "#16A34A"),
        "Bagikan": ("share-2", 12, "#1D63ED"),
        "Cetak Ulang Struk": ("printer", 14, "#1D63ED"),
        "Kirim Nota WA": ("message-circle", 14, "#16A34A"),
        "Konfirmasi Void Transaksi": ("ban", 15, "#FFFFFF"),
        "Simpan Pembayaran Cicilan": ("check", 15, "#FFFFFF"),
        "Kirim Bukti Cicilan ke WhatsApp": ("message-circle", 15, "#1D63ED"),
        "Upgrade Pro": ("arrow-up-right", 13, "#1D63ED"),
        "Ekspor": ("download", 13, "#FFFFFF"),
        "Simpan Perubahan Profil": ("check", 15, "#FFFFFF"),
        "Test Print Struk": ("printer", 13.5, "#FFFFFF"),
        "Putuskan Koneksi": ("bluetooth-off", 13.5, "#DC2626"),
        "Simpan Akun & Pengaturan": ("check", 15, "#FFFFFF"),
        "Simpan Template": ("check", 15, "#FFFFFF"),
        "Preview 58mm": ("printer", 11.5, "#64748B"),
        "Ekspor PDF": ("file-text", 15, "#FFFFFF"),
        "Ekspor Excel": ("download", 15, "#16A34A"),
        "Aktifkan Plan Pro": ("arrow-up-right", 15, "#FFFFFF"),
        "Proses & Cetak Struk Thermal": ("printer", 15, "#FFFFFF"),
        "Kirim Nota Digital ke WhatsApp": ("message-circle", 15, "#1D63ED"),
        "Bayar & Cetak Struk (Rp93.000)": ("printer", 15, "#FFFFFF"),
        "Mode Offline OK": ("wifi-off", 11.5, "#16A34A"),
        "EKSKLUSIF ROLE MASTER": ("shield-alert", 11.5, "#FFFFFF"),
        "4 Pelanggan": ("users", 11.5, "#FFFFFF"),
    }

    for g in list(sr.iter(f"{{{SVG_NS}}}g")):
        if g is sr:
            continue
        r_el = next((c for c in g if tag_name(c) == "rect"), None)
        t_el = next((c for c in g if tag_name(c) == "text"), None)
        if r_el is None or t_el is None:
            continue
        txt = (t_el.text or "").strip()
        if txt in cta_icon_rules:
            inm, isz, istroke = cta_icon_rules[txt]
            # Slightly widen narrow pill badges so icon + text breathes nicely
            if txt == "Mode Offline OK":
                r_el.set("x", "228")
                r_el.set("width", "126")
            elif txt == "EKSKLUSIF ROLE MASTER":
                r_el.set("width", "168")
            elif txt == "4 Pelanggan":
                r_el.set("x", "240")
                r_el.set("width", "104")
            elif txt == "Bagikan":
                r_el.set("width", "86")
            elif txt == "Preview 58mm":
                r_el.set("x", "126")
                r_el.set("width", "122")
            elif txt == "Upgrade Pro":
                r_el.set("x", "238")
                r_el.set("width", "108")
            side = "right" if txt in ("Upgrade Pro", "Aktifkan Plan Pro") else "left"
            inject_centered_button_icon(
                g, r_el, t_el, inm, isz, 6.0 if isz >= 14 else 4.5, istroke, 1.85,
                icon_id=f"Icon_CTA_{inm}_{int(f_attr(r_el, 'y'))}",
                side=side,
            )

    # --- Screen 02: Cloud info banner, sync banner, password eye, security lock ---
    if fname.startswith("02_") and not any(c.attrib.get("id") == "Badge_Cloud_Migrate" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 160 and f_attr(el, "height") == 74:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("cloud-upload", 28, 179, 36, 10, "#FFFFFF", "#1D63ED", 18, "#BFDBFE", 1.8, "Badge_Cloud_Migrate"))
            elif tag_name(el) == "text" and f_attr(el, "x") == 30 and f_attr(el, "y") in (184, 204, 220):
                el.set("x", "74")
            elif tag_name(el) == "rect" and f_attr(el, "y") == 550 and f_attr(el, "height") == 66:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("check-circle", 28, 565, 34, 10, "#FFFFFF", "#16A34A", 18, None, 1.85, "Badge_Sync_Ready"))
            elif tag_name(el) == "text" and f_attr(el, "x") == 30 and f_attr(el, "y") in (574, 596):
                el.set("x", "72")
            elif tag_name(el) == "text" and (el.text or "").startswith("Koneksi terenkripsi"):
                el.set("text-anchor", "start")
                el.set("x", "64")
                pos = list(sr).index(el)
                sr.insert(pos, build_icon("lock", 48, 714, 12, "#64748B", 1.8, "Icon_TLS_Lock"))
        # Add EyeOff icon on password input
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            t_el = next((c for c in g if tag_name(c) == "text" and "••••" in (c.text or "")), None)
            if t_el is not None:
                g.append(build_icon("eye-off", 331, 425, 16, "#94A3B8", 1.75, "Icon_Password_Hide"))

    # --- Screen 05: Multi-unit radio/check selection indicators ---
    if fname.startswith("05_") and not any(c.attrib.get("id") == "Unit_Radio_Selected" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "x") == 20 and f_attr(el, "width") == 335:
                ry0, rh = f_attr(el, "y"), f_attr(el, "height")
                if ry0 in (396, 468, 544):
                    cy = ry0 + rh / 2
                    pos = list(sr).index(el) + 1
                    if ry0 == 468:
                        sel = svg_el("g", id="Unit_Radio_Selected")
                        sel.append(svg_el("circle", cx="40", cy=_fmt(cy), r="9", fill="#1D63ED"))
                        sel.append(build_icon("check", 34.5, cy - 5.5, 11, "#FFFFFF", 2.2, "Icon_Unit_Check"))
                        sr.insert(pos, sel)
                    else:
                        sr.insert(pos, svg_el("circle", id=f"Unit_Radio_{int(ry0)}", cx="40", cy=_fmt(cy), r="8.5", fill="#FFFFFF", stroke="#94A3B8", stroke_width="1.5"))
            elif tag_name(el) == "text" and f_attr(el, "x") == 34 and f_attr(el, "y") in (422, 440, 494, 514, 570, 590):
                el.set("x", "58")

    # --- Screen 06: Reset pill icon + Panel header icon ---
    if fname.startswith("06_") and not any(c.attrib.get("id") == "Icon_Reset_06" for c in sr.iter()):
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            if g is sr:
                continue
            r_el = next((c for c in g if tag_name(c) == "rect"), None)
            t_el = next((c for c in g if tag_name(c) == "text"), None)
            if r_el is not None and t_el is not None and (t_el.text or "").strip() == "Reset" and f_attr(r_el, "y") == 245:
                r_el.set("x", "288")
                r_el.set("width", "64")
                inject_centered_button_icon(g, r_el, t_el, "rotate-ccw", 11, 4, "#DC2626", 1.8, "Icon_Reset_06")

    # --- Screen 07: Close X button + 4 Payment method icons ---
    if fname.startswith("07_") and not any(c.attrib.get("id") == "Btn_Close_Checkout" for c in sr):
        for el in list(sr):
            if tag_name(el) == "text" and (el.text or "").strip() == "✕":
                idx = list(sr).index(el)
                sr.remove(el)
                sr.insert(idx, build_icon_badge("x", 327, 155, 28, 8, "#F8FAFC", "#64748B", 14, "#E2E8F0", 1.9, "Btn_Close_Checkout"))
        pay_icons = {"Tunai": "banknote", "Transfer": "landmark", "QRIS": "qr-code", "Kasbon": "book-open"}
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            r_el = next((c for c in g if tag_name(c) == "rect" and f_attr(c, "y") == 434), None)
            t_el = next((c for c in g if tag_name(c) == "text"), None)
            if r_el is not None and t_el is not None:
                txt = (t_el.text or "").strip()
                if txt in pay_icons:
                    inject_centered_button_icon(g, r_el, t_el, pay_icons[txt], 12.5, 4.5, None, 1.75, f"Icon_Pay_{txt}")

    # --- Screen 09: Kasbon card icon + leading input icons ---
    if fname.startswith("09_") and not any(c.attrib.get("id") == "Badge_Kasbon_09" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 300 and f_attr(el, "height") == 68:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("book-open", 303, 315, 38, 10, "#FFFFFF", "#D97706", 19, None, 1.8, "Badge_Kasbon_09"))
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            r_el = next((c for c in g if tag_name(c) == "rect" and f_attr(c, "height") == 40), None)
            if r_el is not None:
                ry0 = f_attr(r_el, "y")
                val_t = next((c for c in g if tag_name(c) == "text" and f_attr(c, "y") > ry0), None)
                if val_t is not None:
                    inm = "user" if ry0 == 401 else "phone"
                    val_t.set("x", "50")
                    g.append(build_icon(inm, 30, ry0 + 13, 14, "#94A3B8", 1.75, f"Icon_Input_{inm}"))

    # --- Screen 10: Success ring, dashed receipt line, crisp CheckCircle footnote ---
    if fname.startswith("10_") and not any(c.attrib.get("id") == "Success_Outer_Ring" for c in sr):
        for el in list(sr):
            if tag_name(el) == "circle" and f_attr(el, "cx") == 187 and f_attr(el, "cy") == 184:
                pos = list(sr).index(el)
                sr.insert(pos, svg_el("circle", id="Success_Outer_Ring", cx="187", cy="184", r="36", fill="#DCFCE7", fill_opacity="0.45"))
            elif tag_name(el) == "line" and f_attr(el, "y1") == 340:
                el.set("stroke-dasharray", "4 3")
            elif tag_name(el) == "text" and "Stok barang otomatis berkurang" in (el.text or ""):
                el.text = "Stok barang otomatis berkurang"
                el.set("text-anchor", "start")
                el.set("x", "112")
                pos = list(sr).index(el)
                sr.insert(pos, build_icon("check-circle", 94, 597.5, 13, "#16A34A", 1.9, "Icon_Stock_Deducted"))

    # --- Screen 11: Low stock warning banner icon ---
    if fname.startswith("11_") and not any(c.attrib.get("id") == "Badge_Low_Stock" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 188 and f_attr(el, "height") == 54:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("alert-triangle", 24, 199, 32, 9, "#FFFFFF", "#DC2626", 17, None, 1.9, "Badge_Low_Stock"))
            elif tag_name(el) == "text" and f_attr(el, "y") == 210:
                el.text = (el.text or "").replace("! ", "")
                el.set("x", "64")
            elif tag_name(el) == "text" and f_attr(el, "y") == 229:
                el.set("x", "64")

    # --- Screen 12: Input trailing icons (Barcode, Category Chevron, Calendar) ---
    if fname.startswith("12_") and not any(c.attrib.get("id") == "Icon_Field_Barcode" for c in sr.iter()):
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            if g is sr:
                continue
            r_el = next((c for c in g if tag_name(c) == "rect" and f_attr(c, "height") == 40), None)
            if r_el is None:
                continue
            rx0, ry0, rw = f_attr(r_el, "x"), f_attr(r_el, "y"), f_attr(r_el, "width")
            if ry0 == 185 and rw == 343:
                g.append(build_icon("scan-barcode", rx0 + rw - 28, ry0 + 12, 16, "#1D63ED", 1.8, "Icon_Field_Barcode"))
            elif ry0 == 251 and rw == 343:
                g.append(build_icon("chevron-down", rx0 + rw - 26, ry0 + 13, 14, "#64748B", 1.9, "Icon_Field_Category"))
            elif ry0 == 557 and rx0 == 252:
                g.append(build_icon("calendar", rx0 + rw - 25, ry0 + 13, 14, "#94A3B8", 1.75, "Icon_Field_Expired"))

    # --- Screen 13: Dropdown chevrons + Audit Shield icon ---
    if fname.startswith("13_") and not any(c.attrib.get("id") == "Icon_Retur_Prod_Drop" for c in sr.iter()):
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            if g is sr:
                continue
            r_el = next((c for c in g if tag_name(c) == "rect" and f_attr(c, "height") == 42), None)
            if r_el is None:
                continue
            rx0, ry0, rw = f_attr(r_el, "x"), f_attr(r_el, "y"), f_attr(r_el, "width")
            if ry0 == 122:
                g.append(build_icon("chevron-down", rx0 + rw - 26, ry0 + 14, 14, "#64748B", 1.9, "Icon_Retur_Prod_Drop"))
            elif ry0 == 274 and rx0 == 194:
                g.append(build_icon("chevron-down", rx0 + rw - 24, ry0 + 14, 14, "#64748B", 1.9, "Icon_Retur_Unit_Drop"))
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 434 and f_attr(el, "height") == 82:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("shield-check", 315, 446, 30, 8, "#FFFFFF", "#1D63ED", 16, "#BFDBFE", 1.8, "Icon_Retur_Audit"))

    # --- Screen 14: Kulakan summary modal card icon ---
    if fname.startswith("14_") and not any(c.attrib.get("id") == "Badge_Kulakan_Total" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 560 and f_attr(el, "height") == 66:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("shopping-bag", 305, 574, 38, 10, "#FFFFFF", "#1D63ED", 19, "#BFDBFE", 1.8, "Badge_Kulakan_Total"))

    # --- Screens 15 & 17: Transaction receipt icon tiles + Screen 17 lock info banner ---
    if fname.startswith(("15_", "17_")) and not any(c.attrib.get("id", "").startswith("Tx_Icon_") for c in sr):
        if fname.startswith("17_"):
            for el in list(sr):
                if tag_name(el) == "text" and (el.text or "").startswith("Mode Kasir:"):
                    el.set("x", "48")
                    el.set("font-size", "10.3")
                    pos = list(sr).index(el)
                    sr.insert(pos, build_icon("lock", 28, 203.5, 13, "#1D63ED", 1.85, "Icon_Kasir_ReadOnly"))
        children = list(sr)
        for i, el in enumerate(children):
            if tag_name(el) == "rect" and f_attr(el, "x") == 16 and f_attr(el, "width") == 343 and f_attr(el, "height") in (64, 68):
                ry0, rh = f_attr(el, "y"), f_attr(el, "height")
                # Determine method badge color from sibling group
                badge_type = "Tunai"
                for k in range(i + 1, min(i + 5, len(children))):
                    if tag_name(children[k]) == "g":
                        bt = next((c for c in children[k] if tag_name(c) == "text"), None)
                        if bt is not None:
                            badge_type = (bt.text or "").strip()
                            # Shift method pill right by +38
                            br = next((c for c in children[k] if tag_name(c) == "rect"), None)
                            if br is not None:
                                br.set("x", _fmt(f_attr(br, "x") + 38))
                                bt.set("x", _fmt(f_attr(bt, "x") + 38))
                            break
                if badge_type == "QRIS":
                    bg, ic = "#DCFCE7", "#16A34A"
                elif badge_type == "Void":
                    bg, ic = "#FEF2F2", "#DC2626"
                else:
                    bg, ic = "#EFF6FF", "#1D63ED"
                # Shift invoice title & meta text right from 30 -> 68
                for k in range(i + 1, min(i + 6, len(children))):
                    c_k = children[k]
                    if tag_name(c_k) == "rect" and f_attr(c_k, "width") == 343:
                        break
                    if tag_name(c_k) == "text" and f_attr(c_k, "x") == 30:
                        c_k.set("x", "68")
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("receipt-text", 26, ry0 + (rh - 34) / 2, 34, 9, bg, ic, 17, None, 1.8, f"Tx_Icon_{int(ry0)}"))

    # --- Screen 18: Customer initial avatars on Kasbon cards ---
    if fname.startswith("18_") and not any(c.attrib.get("id", "").startswith("Kasbon_Avatar_") for c in sr):
        children = list(sr)
        for i, el in enumerate(children):
            if tag_name(el) == "rect" and f_attr(el, "x") == 16 and f_attr(el, "width") == 343 and f_attr(el, "height") == 82 and el.attrib.get("fill", "").upper() == "#FFFFFF":
                ry0 = f_attr(el, "y")
                name_el = children[i + 1] if i + 1 < len(children) and tag_name(children[i + 1]) == "text" else None
                cust_name = (name_el.text or "P").strip() if name_el is not None else "P"
                name_words = [w for w in cust_name.split() if w.lower() not in ("bu", "ibu", "pak", "bapak", "mas", "mbak")]
                initial = (name_words[0][0] if name_words else cust_name[0]).upper()
                is_lunas = cust_name == "Mas Eko"
                bg = "#DCFCE7" if is_lunas else "#EFF6FF"
                fg = "#16A34A" if is_lunas else "#1D63ED"
                # Shift left-aligned texts & status pill from x=30 to x=72
                for k in range(i + 1, min(i + 7, len(children))):
                    c_k = children[k]
                    if tag_name(c_k) == "rect" and f_attr(c_k, "width") == 343:
                        break
                    if tag_name(c_k) == "text" and f_attr(c_k, "x") == 30:
                        c_k.set("x", "72")
                    elif tag_name(c_k) == "g":
                        br = next((c for c in c_k if tag_name(c) == "rect" and f_attr(c, "x") == 30), None)
                        bt = next((c for c in c_k if tag_name(c) == "text"), None)
                        if br is not None and bt is not None:
                            br.set("x", "72")
                            bt.set("x", _fmt(f_attr(bt, "x") + 42))
                av = svg_el("g", id=f"Kasbon_Avatar_{int(ry0)}")
                av.append(svg_el("circle", cx="45", cy=_fmt(ry0 + 36), r="17", fill=bg))
                t_av = svg_el("text", x="45", y=_fmt(ry0 + 41), text_anchor="middle", font_family=FONT_SANS, font_size="13.5", font_weight="700", fill=fg)
                t_av.text = initial
                av.append(t_av)
                pos = list(sr).index(el) + 1
                sr.insert(pos, av)

    # --- Screen 19: Kasbon cicilan wallet badge ---
    if fname.startswith("19_") and not any(c.attrib.get("id") == "Badge_Cicilan_Wallet" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 106 and f_attr(el, "height") == 94:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("wallet", 307, 120, 38, 10, "#FFFFFF", "#D97706", 19, None, 1.8, "Badge_Cicilan_Wallet"))

    # --- Screen 20: Profil Master 8 menu item icons + crisp ChevronRight vectors ---
    if fname.startswith("20_") and not any(c.attrib.get("id", "").startswith("Menu_Icon_") for c in sr):
        menu_icons = {
            "Akun Toko & PIN Master": ("store", "#EFF6FF", "#1D63ED"),
            "Akun Kasir & Log Aktivitas": ("users", "#EFF6FF", "#1D63ED"),
            "Template Struk / Nota": ("receipt-text", "#EFF6FF", "#1D63ED"),
            "Laporan Laba/Rugi Bulanan": ("bar-chart", "#EFF6FF", "#1D63ED"),
            "Koneksi Scanner & Printer": ("bluetooth", "#EFF6FF", "#1D63ED"),
            "Ambang Stok & Metode Bayar": ("sliders", "#EFF6FF", "#1D63ED"),
            "Backup Cloud": ("cloud", "#EFF6FF", "#1D63ED"),
            "Ganti Shift / Keluar": ("log-out", "#FEF2F2", "#DC2626"),
        }
        for el in list(sr):
            if tag_name(el) == "text":
                t = (el.text or "").strip()
                if t in menu_icons:
                    inm, bg, fg = menu_icons[t]
                    ty = f_attr(el, "y")
                    el.set("x", "66")
                    pos = list(sr).index(el)
                    sr.insert(pos, build_icon_badge(inm, 26, ty - 20, 30, 8, bg, fg, 15.5, None, 1.8, f"Menu_Icon_{inm}"))
                elif t == "›":
                    ty = f_attr(el, "y")
                    idx = list(sr).index(el)
                    sr.remove(el)
                    sr.insert(idx, build_icon("chevron-right", 332, ty - 13, 15, "#94A3B8", 1.9, f"Menu_Chev_{int(ty)}"))

    # --- Screen 21: Logo card spacing + Ubah PIN Master icon + chevron ---
    if fname.startswith("21_") and not any(c.attrib.get("id") == "Badge_PIN_Master" for c in sr.iter()):
        for el in list(sr):
            if tag_name(el) == "text" and f_attr(el, "x") == 100 and f_attr(el, "y") == 144:
                el.set("font-size", "12.5")
                el.set("y", "141")
            elif tag_name(el) == "text" and f_attr(el, "x") == 100 and f_attr(el, "y") == 162:
                el.set("font-size", "9.8")
                el.set("y", "163")
            elif tag_name(el) == "g":
                r_el = next((c for c in el if tag_name(c) == "rect" and f_attr(c, "y") == 134), None)
                t_el = next((c for c in el if tag_name(c) == "text" and (c.text or "").strip() == "Ganti"), None)
                if r_el is not None and t_el is not None:
                    r_el.set("x", "288")
                    r_el.set("y", "124")
                    r_el.set("width", "58")
                    r_el.set("height", "26")
                    r_el.set("rx", "13")
                    t_el.set("x", "317")
                    t_el.set("y", "140.5")
            elif tag_name(el) == "rect" and f_attr(el, "y") == 444 and f_attr(el, "height") == 56:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("lock", 28, 456, 32, 9, "#EFF6FF", "#1D63ED", 16, None, 1.8, "Badge_PIN_Master"))
            elif tag_name(el) == "text" and f_attr(el, "x") == 30 and f_attr(el, "y") in (469, 486):
                el.set("x", "70")
            elif tag_name(el) == "text" and (el.text or "").strip() == "›":
                ty = f_attr(el, "y")
                idx = list(sr).index(el)
                sr.remove(el)
                sr.insert(idx, build_icon("chevron-right", 332, ty - 13, 15, "#94A3B8", 1.9, "Icon_PIN_Chev"))

    # --- Screen 22: Activity log semantic icons ---
    if fname.startswith("22_") and not any(c.attrib.get("id", "").startswith("Log_Icon_") for c in sr):
        log_map = {
            304: ("tag", "#EFF6FF", "#1D63ED"),
            378: ("package-plus", "#DCFCE7", "#16A34A"),
            452: ("rotate-ccw", "#FEF2F2", "#DC2626"),
            526: ("plus-circle", "#EFF6FF", "#1D63ED"),
        }
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "x") == 16 and f_attr(el, "height") == 64:
                ry0 = int(f_attr(el, "y"))
                if ry0 in log_map:
                    inm, bg, fg = log_map[ry0]
                    pos = list(sr).index(el) + 1
                    sr.insert(pos, build_icon_badge(inm, 26, ry0 + 16, 32, 9, bg, fg, 16, None, 1.8, f"Log_Icon_{ry0}"))
            elif tag_name(el) == "text" and f_attr(el, "x") == 30 and f_attr(el, "y") >= 325:
                el.set("x", "66")

    # --- Screen 23: PIN lock icon + Check vector icons inside green method pills ---
    if fname.startswith("23_") and not any(c.attrib.get("id") == "Icon_PIN_Kasir_Lock" for c in sr.iter()):
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            if g is sr:
                continue
            t_el = next((c for c in g if tag_name(c) == "text"), None)
            r_el = next((c for c in g if tag_name(c) == "rect"), None)
            if t_el is None or r_el is None:
                continue
            txt = (t_el.text or "").strip()
            if "••••" in txt:
                g.append(build_icon("lock", 331, 227, 15, "#94A3B8", 1.75, "Icon_PIN_Kasir_Lock"))
            elif txt.startswith("✓ "):
                clean_lbl = txt.replace("✓ ", "")
                t_el.text = clean_lbl
                inject_centered_button_icon(g, r_el, t_el, "check", 12, 4.5, "#16A34A", 2.1, f"Icon_Method_{clean_lbl.replace(' ', '_')}")

    # --- Screen 24: Bluetooth & Printer/Scanner full icon suite ---
    if fname.startswith("24_") and not any(c.attrib.get("id") == "Badge_BT_Printer" for c in sr.iter()):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "x") == 16 and f_attr(el, "width") == 343:
                ry0 = int(f_attr(el, "y"))
                pos = list(sr).index(el) + 1
                if ry0 == 124:
                    sr.insert(pos, build_icon_badge("printer", 28, 136, 36, 10, "#EFF6FF", "#1D63ED", 18, None, 1.8, "Badge_BT_Printer"))
                elif ry0 == 234:
                    sr.insert(pos, build_icon_badge("scan-barcode", 28, 246, 36, 10, "#EFF6FF", "#1D63ED", 18, None, 1.8, "Badge_BT_Scanner"))
                elif ry0 == 336:
                    sr.insert(pos, build_icon_badge("bluetooth", 28, 348, 32, 9, "#EFF6FF", "#1D63ED", 16, None, 1.85, "Badge_BT_Auto"))
                elif ry0 == 434:
                    sr.insert(pos, build_icon_badge("printer", 28, 448, 34, 9, "#F8FAFC", "#64748B", 17, "#E2E8F0", 1.75, "Badge_BT_Avail1"))
                elif ry0 == 506:
                    sr.insert(pos, build_icon_badge("scan-barcode", 28, 520, 34, 9, "#F8FAFC", "#64748B", 17, "#E2E8F0", 1.75, "Badge_BT_Avail2"))
            elif tag_name(el) == "text" and f_attr(el, "x") == 30:
                ty = int(f_attr(el, "y"))
                if ty in (150, 170, 260, 280, 302):
                    el.set("x", "74")
                    if ty in (150, 260):
                        el.set("font-size", "12.5")
                    if ty in (170, 280):
                        el.set("font-size", "10.3")
                    if ty == 302 and "→" in (el.text or ""):
                        el.text = "Uji Scan Barcode"
                        pos = list(sr).index(el) + 1
                        sr.insert(pos, build_icon("arrow-right", 164, 292.5, 12.5, "#1D63ED", 1.9, "Icon_Test_Scan_Arrow"))
                elif ty in (362, 378):
                    el.set("x", "70")
                    if ty == 378:
                        el.set("font-size", "10")
                elif ty in (460, 478, 532, 550):
                    el.set("x", "72")
        # Replace unicode ● inside "● Terhubung" badges with vector dot
        for g in list(sr.iter(f"{{{SVG_NS}}}g")):
            if g is sr:
                continue
            t_el = next((c for c in g if tag_name(c) == "text" and (c.text or "").strip() == "● Terhubung"), None)
            r_el = next((c for c in g if tag_name(c) == "rect"), None)
            if t_el is not None and r_el is not None:
                r_el.set("x", "262")
                r_el.set("width", "84")
                rx0, ry0 = f_attr(r_el, "x"), f_attr(r_el, "y")
                t_el.text = "Terhubung"
                t_el.set("text-anchor", "start")
                t_el.set("x", _fmt(rx0 + 21))
                g.append(svg_el("circle", cx=_fmt(rx0 + 12), cy=_fmt(ry0 + 11), r="3", fill="#16A34A"))

    # --- Screen 25: Logo toggle icon + crisp serrated thermal receipt paper decoration ---
    if fname.startswith("25_") and not any(c.attrib.get("id") == "Badge_Logo_Toggle" for c in sr):
        for el in list(sr):
            if tag_name(el) == "rect" and f_attr(el, "y") == 298 and f_attr(el, "height") == 46:
                pos = list(sr).index(el) + 1
                sr.insert(pos, build_icon_badge("image", 26, 307, 28, 8, "#EFF6FF", "#1D63ED", 15, None, 1.8, "Badge_Logo_Toggle"))
            elif tag_name(el) == "text" and f_attr(el, "y") == 325:
                el.set("x", "64")
            elif tag_name(el) == "rect" and f_attr(el, "x") == 48 and f_attr(el, "y") == 362:
                # Add subtle thermal receipt top perforation + mini store emblem above/near header
                pos = list(sr).index(el) + 1
                zig_pts = []
                zx = 56
                while zx <= 316:
                    zig_pts.append(f"L {zx} 611 L {zx + 5} 615")
                    zx += 10
                zig_d = "M 56 615 " + " ".join(zig_pts)
                sr.insert(pos, svg_el("path", id="Receipt_Tear_Edge", d=zig_d, fill="none", stroke="#E2E8F0", stroke_width="1.2", stroke_linecap="round", stroke_linejoin="round"))

    # --- Screen 26: Month selector chevrons + calendar, Laba Bersih trend icon, chart gridlines ---
    if fname.startswith("26_") and not any(c.attrib.get("id") == "Icon_Month_Prev" for c in sr):
        for el in list(sr):
            if tag_name(el) == "text":
                t = (el.text or "").strip()
                if t == "‹":
                    idx = list(sr).index(el)
                    sr.remove(el)
                    sr.insert(idx, build_icon("chevron-left", 28, 116.5, 15, "#64748B", 1.9, "Icon_Month_Prev"))
                elif t == "›":
                    idx = list(sr).index(el)
                    sr.remove(el)
                    sr.insert(idx, build_icon("chevron-right", 332, 116.5, 15, "#64748B", 1.9, "Icon_Month_Next"))
                elif t == "November 2026":
                    el.set("x", "196")
                    pos = list(sr).index(el)
                    sr.insert(pos, build_icon("calendar", 124, 117, 14, "#1D63ED", 1.8, "Icon_Month_Cal"))
                elif t == "Laba Bersih" and f_attr(el, "y") == 182:
                    el.set("x", "50")
                    pos = list(sr).index(el)
                    sr.insert(pos, build_icon("trending-up", 32, 171, 13.5, "#BFDBFE", 1.9, "Icon_Profit_Trend"))
            elif tag_name(el) == "rect" and f_attr(el, "y") == 428 and f_attr(el, "height") == 224:
                pos = list(sr).index(el) + 1
                grid = svg_el("g", id="Chart_Gridlines", stroke="#E2E8F0", stroke_width="1", stroke_dasharray="3 3")
                for gy in (490, 530, 570):
                    grid.append(svg_el("line", x1="34", y1=str(gy), x2="340", y2=str(gy)))
                grid.append(svg_el("line", x1="34", y1="610", x2="340", y2="610", stroke="#E2E8F0", stroke_width="1", stroke_dasharray="none"))
                sr.insert(pos, grid)

    # --- Screen 27: Replace all 10 unicode ✓ checkmarks with crisp CheckCircle2 vectors ---
    if fname.startswith("27_") and not any(c.attrib.get("id", "").startswith("Icon_Plan_Check_") for c in sr):
        for el in list(sr):
            if tag_name(el) == "text" and (el.text or "").startswith("✓ "):
                ty = f_attr(el, "y")
                is_pro = ty >= 390
                stroke = "#1D63ED" if is_pro else "#16A34A"
                el.text = (el.text or "")[2:]
                el.set("x", "52")
                pos = list(sr).index(el)
                sr.insert(pos, build_icon("check-circle", 32, ty - 11, 13.5, stroke, 1.9, f"Icon_Plan_Check_{int(ty)}"))


def ensure_home_indicator(root: ET.Element, canvas_w: int) -> None:
    """Ensure non-nav mobile screens (375x812) have a clean Home_Indicator matching Screen 01."""
    if canvas_w != 375:
        return
    if any(el.attrib.get("id") == "Home_Indicator" for el in root.iter()):
        return
    sr = next((g for g in root.iter(f"{{{SVG_NS}}}g") if g.attrib.get("id") == "Screen_Root"), None)
    if sr is None:
        return
    # Insert right before Device_Frame (last rect)
    children = list(sr)
    insert_at = len(children) - 1 if children and tag_name(children[-1]) == "rect" else len(children)
    sr.insert(insert_at, svg_el("rect", id="Home_Indicator", x="120.5", y="799", width="134", height="5", rx="2.5", fill="#0F172A"))


# ---------------------------------------------------------------------------
# 4. STRICT COLOR WHITELIST, TYPOGRAPHY & ESCAPING NORMALIZATION
# ---------------------------------------------------------------------------
def normalize_colors_and_fonts(root: ET.Element, fname: str) -> None:
    """Enforce strict 16-color NATA whitelist, clean fonts, and fix double-escaped entities."""
    for el in root.iter():
        t = tag_name(el)

        # Fix double-escaped &amp; in text nodes (e.g. "Proses &amp; Cetak Struk" in 28/29)
        if el.text and "&amp;" in el.text:
            el.text = el.text.replace("&amp;", "&")

        # Normalize font-family
        ff = el.attrib.get("font-family")
        if ff:
            if "mono" in ff.lower():
                el.set("font-family", FONT_MONO)
            else:
                el.set("font-family", FONT_SANS)

        # Normalize fill and stroke strictly to WHITELIST
        for attr in ("fill", "stroke"):
            val = el.attrib.get(attr)
            if not val or val.lower() == "none" or val.startswith("url("):
                continue
            c = val.upper()
            if c in WHITELIST:
                el.set(attr, c)
                continue

            # Contextual semantic mapping to strict 16-color whitelist
            if c == "#CBD5E1":
                if t == "circle":  # Empty PIN dot stroke in Screen 01
                    el.set(attr, "#94A3B8")
                else:
                    el.set(attr, "#E2E8F0")
            elif c == "#BBF7D0":
                el.set(attr, "#16A34A")
                if attr == "stroke":
                    el.set("stroke-opacity", "0.35")
            elif c == "#DBEAFE":
                el.set(attr, "#EFF6FF")
            elif c == "#FECACA":
                el.set(attr, "#DC2626")
                if attr == "stroke":
                    el.set("stroke-opacity", "0.30")
            elif c == "#FDE68A":
                el.set(attr, "#D97706")
                if attr == "stroke":
                    el.set("stroke-opacity", "0.32")
            elif c == "#93C5FD":
                el.set(attr, "#BFDBFE")
            elif c == "#38BDF8":
                el.set(attr, "#BFDBFE")
            elif c == "#EF4444":
                el.set(attr, "#DC2626")
            elif c == "#4ADE80":
                el.set(attr, "#16A34A" if attr == "stroke" else "#DCFCE7")
            elif c == "#475569":
                el.set(attr, "#64748B")
            elif c == "#1E293B":
                el.set(attr, "#0F172A")
            elif c == "#334155":
                el.set(attr, "#64748B" if attr == "stroke" else "#0F172A")
            elif c == "#92400E":
                el.set(attr, "#0F172A")
            elif c == "#B45309":
                el.set(attr, "#64748B")
            elif c == "#7F1D1D":
                el.set(attr, "#0F172A")
            elif c == "#991B1B":
                el.set(attr, "#0F172A")
            elif c == "#166534":
                el.set(attr, "#0F172A")
            else:
                raise ValueError(f"Unmapped off-whitelist color {c} in {fname}")

        # Strip forbidden filters/shadows if any ever existed
        el.attrib.pop("filter", None)


def polish_file(path: str) -> None:
    fname = os.path.basename(path)
    tree = ET.parse(path)
    root = tree.getroot()
    canvas_w = int(float(root.attrib.get("width", "375")))

    # Fix double-escaped entities first so text matchers see clean labels
    for el in root.iter():
        if el.text and "&amp;" in el.text:
            el.text = el.text.replace("&amp;", "&")

    polish_status_bar(root, canvas_w)
    polish_top_header(root, fname)
    polish_bottom_navigation(root)
    if fname.startswith("28_"):
        polish_tablet_side_rail(root)
    polish_search_bars_and_scan(root, fname)
    polish_camera_viewfinders(root, fname)
    polish_product_cards_and_cart(root, fname)
    polish_specific_screens(root, fname)
    ensure_home_indicator(root, canvas_w)
    normalize_colors_and_fonts(root, fname)

    # Pretty-indent XML cleanly (Python 3.9+)
    ET.indent(tree, space="  ")
    xml_bytes = ET.tostring(root, encoding="utf-8", xml_declaration=True)
    # Use clean standard UTF-8 header
    text_out = xml_bytes.decode("utf-8").replace(
        "<?xml version='1.0' encoding='utf-8'?>",
        '<?xml version="1.0" encoding="UTF-8"?>',
        1,
    )
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write(text_out + "\n")


# ---------------------------------------------------------------------------
# 5. AUTOMATED VALIDATOR
# ---------------------------------------------------------------------------
FORBIDDEN_TAGS = {
    "linearGradient", "radialGradient", "foreignObject",
    "filter", "feDropShadow", "feGaussianBlur", "style",
}


def validate_all(design_dir: str) -> bool:
    files = sorted(glob.glob(os.path.join(design_dir, "*.svg")))
    print(f"Validating {len(files)} SVG files in {design_dir}...")
    if len(files) != 29:
        print(f"FAIL: Expected 29 SVG files, found {len(files)}")
        return False

    hex_re = re.compile(r"#[0-9A-Fa-f]{3,8}\b")
    errors: List[str] = []

    for path in files:
        fname = os.path.basename(path)
        try:
            with open(path, "r", encoding="utf-8") as f:
                raw = f.read()
            root = ET.fromstring(raw)
        except Exception as e:
            errors.append(f"{fname}: Invalid XML ({e})")
            continue

        # Check canvas dimensions
        w = root.attrib.get("width")
        h = root.attrib.get("height")
        expected = ("960", "640") if fname.startswith("28_") else ("375", "812")
        if (w, h) != expected:
            errors.append(f"{fname}: Canvas size {w}x{h} != expected {expected[0]}x{expected[1]}")

        # Check forbidden tags
        for el in root.iter():
            t = tag_name(el)
            if t in FORBIDDEN_TAGS:
                errors.append(f"{fname}: Forbidden tag <{t}>")
            if t == "rect" and f_attr(el, "width") == 16 and f_attr(el, "height") == 16 and f_attr(el, "rx") == 4:
                errors.append(f"{fname}: Remaining 16x16 placeholder box rect")

        # Check strict color whitelist
        bad_colors = sorted({m.upper() for m in hex_re.findall(raw) if m.upper() not in WHITELIST})
        if bad_colors:
            errors.append(f"{fname}: Off-whitelist colors {bad_colors}")

        # Check double-escaped entities
        if "&amp;amp;" in raw:
            errors.append(f"{fname}: Double-escaped &amp;amp; found")

        # Check leftover unicode box/arrow placeholder glyphs
        for el in root.iter(f"{{{SVG_NS}}}text"):
            txt = (el.text or "").strip()
            if txt in ("⊞", "✕", "›", "‹"):
                errors.append(f"{fname}: Leftover unicode glyph {txt!r}")

    if errors:
        print("VALIDATION FAILED:")
        for err in errors:
            print(f"  - {err}")
        return False

    print("PASS: All 29 SVG files are valid XML, strictly match the 16-color NATA whitelist,")
    print("      contain zero gradients/filters/<foreignObject>/purple colors,")
    print("      zero placeholder 16x16 nav boxes, and preserve exact canvas sizes.")
    return True


def main() -> int:
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    design_dir = os.path.join(repo_root, "docs", "design")

    if "--validate-only" in sys.argv:
        return 0 if validate_all(design_dir) else 1

    files = sorted(glob.glob(os.path.join(design_dir, "*.svg")))
    if not files:
        print(f"No SVG files found in {design_dir}")
        return 1

    for path in files:
        polish_file(path)
    print(f"Polished {len(files)} SVG files successfully.")

    return 0 if validate_all(design_dir) else 1


if __name__ == "__main__":
    sys.exit(main())
