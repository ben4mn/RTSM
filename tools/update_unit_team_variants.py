#!/usr/bin/env python3
"""Keep cloth variants tied to battle art.

Neutral materials stay identical. Re-run after editing a primary unit SVG.
"""
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
UNITS = ROOT / "assets/units"
PALETTE = {"#406861": "#855949", "#6E9C94": "#BD8067", "#A9C7BB": "#DFB498"}

for name in ("worker", "warrior", "archer", "cavalry", "scout", "siege"):
    source = (UNITS / f"{name}.svg").read_text()
    for base, alternate in PALETTE.items():
        source = source.replace(base, alternate)
    (UNITS / f"{name}_enemy.svg").write_text(source)
