#!/usr/bin/env python3
"""Export and compare binary-geometry and JSON-baseline Windows PCKs."""
from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import statistics
import subprocess
import sys
import tempfile
import time
from pathlib import Path

PRODUCTS = (
    "map_geometry.json", "map_meshes.json", "map_context_meshes.json",
    "map_polish_outlines.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json",
)
METRICS = re.compile(
    r"PCK METRICS startup_us=(\d+) lod1_us=(\d+) lod2_us=(\d+) peak_static_bytes=(\d+)")
VERIFY = "PCK VERIFY: PASS EPSG:3035 | context visible | ADM2 LOD1+2 available | BDOT10k source and license verified | 66 rendered | 16 simulated | Germany selectable | Berlin capital visible"


def preset_text(source: str, package: bool) -> str:
    lines = source.splitlines()
    for index, line in enumerate(lines):
        if not line.startswith("include_filter="):
            continue
        content = line[len('include_filter="'):-1]
        entries = [item for item in content.split(",") if item]
        geometry_prefix = "data/generated/europe-game-5.1.1-prg-2025/"
        package_entries = {geometry_prefix + "geometry.bin",
                           geometry_prefix + "geometry-manifest.json"}
        json_entries = {geometry_prefix + name for name in PRODUCTS}
        entries = [item for item in entries if item not in package_entries | json_entries]
        entries.extend(sorted(package_entries if package else json_entries))
        lines[index] = 'include_filter="' + ",".join(entries) + '"'
        break
    else:
        raise ValueError("Windows preset has no include_filter")
    geometry_prefix = "data/generated/europe-game-5.1.1-prg-2025/"
    json_entries = {geometry_prefix + name for name in PRODUCTS}
    package_entries = {geometry_prefix + "geometry.bin",
                       geometry_prefix + "geometry-manifest.json"}
    for index, line in enumerate(lines):
        if not line.startswith("exclude_filter="):
            continue
        content = line[len('exclude_filter="'):-1]
        excluded_geometry = json_entries if package else json_entries | package_entries
        entries = [item for item in content.split(",") if item and item not in excluded_geometry]
        if package:
            entries.extend(sorted(json_entries))
        else:
            entries.extend(sorted(package_entries))
        lines[index] = 'exclude_filter="' + ",".join(entries) + '"'
        break
    else:
        raise ValueError("Windows preset has no exclude_filter")
    return "\n".join(lines) + "\n"


def run_checked(command: list[str], cwd: Path, label: str,
                environment: dict[str, str] | None = None) -> str:
    result = subprocess.run(command, cwd=cwd, text=True, encoding="utf-8",
                            errors="replace", stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, timeout=600, env=environment)
    if result.returncode:
        raise RuntimeError(f"{label} failed ({result.returncode}):\n{result.stdout}")
    return result.stdout


def export_pck(godot: str, project: Path, output: Path, package: bool,
               environment: dict[str, str]) -> None:
    preset = project / "export_presets.cfg"
    source = (project / "tools/release/windows.cfg").read_text(encoding="utf-8")
    previous = preset.read_bytes() if preset.exists() else None
    try:
        preset.write_text(preset_text(source, package), encoding="utf-8", newline="\n")
        log = run_checked([godot, "--headless", "--path", str(project),
                           "--export-pack", "Windows Desktop", str(output)],
                          project, "Windows PCK export", environment)
        if not output.is_file() or output.stat().st_size == 0:
            raise RuntimeError("Windows PCK export did not create a valid file:\n" + log)
    finally:
        if previous is None:
            preset.unlink(missing_ok=True)
        else:
            preset.write_bytes(previous)


def probe(godot: str, project: Path, pck: Path, package: bool,
          output_dir: Path, environment: dict[str, str]) -> dict[str, int]:
    command = [godot, "--headless", "--path", str(project), "--script",
               str(project / "tests/exported_pck_probe.gd"), "--",
               "--pck=" + str(pck), "--expect-binary" if package else "--expect-json"]
    time_tool = shutil.which("/usr/bin/time")
    time_file = output_dir / "pck-rss.txt"
    if time_tool:
        command = [time_tool, "-f", "PCK_PEAK_RSS_KB=%M", "-o", str(time_file), *command]
    started = time.perf_counter_ns()
    log = run_checked(command, output_dir, "PCK offline runtime probe", environment)
    wall_us = (time.perf_counter_ns() - started) // 1000
    if VERIFY not in log:
        raise RuntimeError("PCK runtime probe did not verify all map layers:\n" + log)
    metric = METRICS.search(log)
    if not metric:
        raise RuntimeError("PCK runtime probe did not report map and LOD timings:\n" + log)
    values = {"startup_us": int(metric.group(1)), "lod1_us": int(metric.group(2)),
              "lod2_us": int(metric.group(3)), "peak_static_bytes": int(metric.group(4)),
              "wall_us": wall_us}
    if time_tool:
        match = re.search(r"PCK_PEAK_RSS_KB=(\d+)", time_file.read_text(encoding="ascii"))
        if not match:
            raise RuntimeError("Could not read PCK process peak RSS")
        values["peak_rss_kb"] = int(match.group(1))
    return values


def summarize(values: list[dict[str, int]]) -> dict[str, tuple[int, int, int]]:
    result = {}
    for name in values[0]:
        samples = [row[name] for row in values]
        result[name] = (int(statistics.median(samples)), min(samples), max(samples))
    return result


def copy_export_project(source: Path, destination: Path) -> None:
    excluded = {".git", ".godot", ".venv", ".worktrees", "__pycache__",
                ".pytest_cache", ".mypy_cache", "saves", "raw", "sources"}

    def ignore(directory: str, names: list[str]) -> set[str]:
        relative = Path(directory).resolve().relative_to(source)
        ignored = {name for name in names if name in excluded}
        if relative.as_posix() == "data/generated" and "prg-pl-2025" in names:
            ignored.add("prg-pl-2025")
        if relative == Path("."):
            ignored.update(name for name in names if name.startswith(".task-"))
            ignored.update(name for name in names if name in {
                "Nations at Play.exe", "Nations at Play.console.exe", "Nations at Play.pck"})
        return ignored

    shutil.copytree(source, destination, ignore=ignore)


def build_geometry_package(project: Path, temporary: Path) -> None:
    data = project / "data/generated/europe-game-5.1.1-prg-2025"
    geometry = json.loads((data / "map_geometry.json").read_text(encoding="utf-8"))
    run_checked([
        sys.executable, str(project / "tools/gis/geometry_package.py"),
        "--input-dir", str(data), "--output", str(data / "geometry.bin"),
        "--manifest", str(data / "geometry-manifest.json"),
        "--projected-crs", str(geometry["projected_crs"]),
        "--origin-easting-m", str(geometry["origin_easting_m"]),
        "--origin-northing-m", str(geometry["origin_northing_m"]),
        "--meters-per-map-unit", str(geometry["meters_per_map_unit"]),
    ], temporary, "Europe geometry package build")


def profile_environment(temp: Path, godot: str, project: Path) -> dict[str, str]:
    environment = os.environ.copy()
    if os.name != "nt":
        return environment
    version = run_checked([godot, "--version"], project, "Godot version").strip()
    match = re.match(r"(\d+\.\d+)", version)
    if match is None:
        raise RuntimeError(f"Could not determine Godot editor settings version from {version!r}")
    app_data = temp / "godot-appdata"
    local_app_data = temp / "godot-localappdata"
    settings_dir = app_data / "Godot"
    settings_dir.mkdir(parents=True, exist_ok=True)
    local_app_data.mkdir(parents=True, exist_ok=True)
    bundle = (project / "third_party/certifi/cacert.pem").resolve().as_posix()
    (settings_dir / f"editor_settings-{match.group(1)}.tres").write_text(
        "[gd_resource type=\"EditorSettings\" format=3]\n\n[resource]\n"
        f"network/tls/editor_tls_certificates = \"{bundle}\"\n", encoding="utf-8")
    environment["APPDATA"] = str(app_data)
    environment["LOCALAPPDATA"] = str(local_app_data)
    return environment


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", required=True)
    parser.add_argument("--project", type=Path, required=True)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--runs", type=int, default=3)
    args = parser.parse_args()
    if args.runs < 3:
        parser.error("--runs must be at least three for comparable medians")
    project = args.project.resolve()
    output_dir = args.output_dir.resolve()
    output_dir.mkdir(parents=True, exist_ok=True)
    results = {}
    with tempfile.TemporaryDirectory(prefix="geometry-pck-profile-") as temporary:
        temp = Path(temporary)
        project_copy = temp / "project"
        copy_export_project(project, project_copy)
        build_geometry_package(project_copy, temp)
        environment = profile_environment(temp, args.godot, project_copy)
        packs: dict[str, Path] = {}
        for package, label in ((True, "binary"), (False, "json")):
            pck = temp / f"NationsAtPlay-{label}.pck"
            export_pck(args.godot, project_copy, pck, package, environment)
            packs[label] = pck
            results[label] = {"bytes": pck.stat().st_size}
        data = project_copy / "data/generated/europe-game-5.1.1-prg-2025"
        for name in (*PRODUCTS, "geometry.bin", "geometry-manifest.json"):
            (data / name).unlink(missing_ok=True)
        for package, label in ((True, "binary"), (False, "json")):
            samples = [probe(args.godot, project_copy, packs[label], package, temp, environment)
                       for _ in range(args.runs)]
            results[label].update(summarize(samples))
    for label in ("binary", "json"):
        print(f"PCK_PROFILE {label} " + " ".join(
            [f"bytes={results[label]['bytes']}"] +
            [f"{name}={values[0]} [{values[1]},{values[2]}]"
             for name, values in results[label].items() if name != "bytes"]))
    binary_bytes, json_bytes = results["binary"]["bytes"], results["json"]["bytes"]
    delta = 100.0 * (binary_bytes - json_bytes) / json_bytes
    print(f"PCK_COMPARISON binary_vs_json_bytes={binary_bytes - json_bytes} percent={delta:.2f}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
