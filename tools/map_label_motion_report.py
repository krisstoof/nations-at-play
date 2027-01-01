"""Summarize label-motion profiler JSONL runs by resolution, motion and label state."""

from __future__ import annotations

import argparse
import json
from collections import defaultdict
from pathlib import Path
from statistics import median
from typing import Any


GROUP_KEYS = ("width", "height", "scenario", "labels")
MEASUREMENTS = (
    "wall_frame_ms_p95", "wall_frame_ms_p99", "wall_frame_ms_max",
    "label_callback_ms_mean", "label_callback_ms_p95", "label_callback_ms_p99",
    "label_callback_ms_max",
    "label_callback_count", "label_solves",
)


def load_rows(path: Path) -> list[dict[str, Any]]:
    rows = []
    for line_number, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        if not line.strip():
            continue
        row = json.loads(line)
        if not isinstance(row, dict):
            raise ValueError(f"Expected a JSON object at {path}:{line_number}")
        rows.append(row)
    return rows


def build_report(rows: list[dict[str, Any]], source: str) -> dict[str, Any]:
    groups: dict[tuple[int, int, str, str], list[dict[str, Any]]] = defaultdict(list)
    for row in rows:
        key = (int(row["width"]), int(row["height"]), str(row["scenario"]), str(row["labels"]))
        groups[key].append(row)
    expected = {(width, height, scenario, labels)
                for width, height in ((1600, 900), (1920, 1080))
                for scenario in ("pan", "zoom")
                for labels in ("on", "off")}
    if set(groups) != expected:
        raise ValueError(f"Expected exactly the 8 label-motion configurations, got {sorted(groups)}")
    configurations = []
    for key in sorted(groups):
        run_rows = groups[key]
        repeats = sorted(int(row.get("repeat", 0)) for row in run_rows)
        if repeats != [1, 2, 3]:
            raise ValueError(f"Expected repeats 1, 2, 3 for {key}, got {repeats}")
        measurements: dict[str, dict[str, float | int]] = {}
        for field in MEASUREMENTS:
            values = [float(row.get(field, 0.0)) for row in run_rows]
            measurements[field] = {"median": median(values), "min": min(values), "max": max(values)}
        configurations.append({
            "width": key[0], "height": key[1], "scenario": key[2], "labels": key[3],
            "repeats": repeats, "duration_ms": sorted(int(row["duration_ms"]) for row in run_rows),
            "measurements": measurements,
        })
    return {"schema_version": 1, "source": source, "run_count": len(rows),
            "configurations": configurations}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("input", type=Path)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    report = build_report(load_rows(args.input), args.input.as_posix())
    args.output.parent.mkdir(exist_ok=True, parents=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                           encoding="utf-8", newline="\n")
    print(json.dumps({"run_count": report["run_count"],
                      "configurations": len(report["configurations"])}, sort_keys=True))


if __name__ == "__main__":
    main()
