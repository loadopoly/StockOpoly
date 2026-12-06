#!/usr/bin/env python3
"""Unified CLI runner for the x_sc_portfolio Holon (FY26/FY27 SC Portfolio)."""
from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
STAGES = [
    ("portfolio", "scp-portfolio-nerve-center/scripts/portfolio_tracker.py"),
    ("hub", "scp-hub-spoke-optimizer/scripts/hub_spoke_optimizer.py"),
    ("plant-id", "scp-plant-cutover-kbd/scripts/plant_cutover_kbd.py"),
    ("uhi", "scp-uhi-cube-exit/scripts/uhi_cube_exit.py"),
    ("four-wall", "scp-four-wall-continuity/scripts/four_wall_continuity.py"),
    ("revrec", "scp-revrec-hu-flo/scripts/revrec_hu_flo.py"),
    ("graph", "scp-graph-attribution/scripts/graph_network_attribution.py"),
]


def main() -> int:
    cmd = (sys.argv[1] if len(sys.argv) > 1 else "run").lower()
    if cmd == "run":
        results = {}
        for key, rel in STAGES:
            p = ROOT / rel
            proc = subprocess.run([sys.executable, str(p)], capture_output=True, text=True, check=True)
            results[key] = json.loads(proc.stdout or "{}")
        print(json.dumps({"ok": True, "holon": "x_sc_portfolio", "version": "1.1.0", "stages": results}, indent=2))
        return 0
    for key, rel in STAGES:
        if cmd == key:
            proc = subprocess.run([sys.executable, str(ROOT / rel)], check=True)
            return proc.returncode
    print(json.dumps({"ok": False, "error": f"Unknown command: {cmd}"}))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
