#!/usr/bin/env python3
"""Run the offline Godot and GIS test suites in an isolated project copy."""

from __future__ import annotations

import argparse
import os
import re
import shutil
import subprocess
import sys
import tempfile
import uuid
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
REAL_GODOT_TESTS = (
    "tests/data/run_map_data_tests.gd",
    "tests/map/run_map_label_tests.gd",
    "tests/map/run_map_render_tests.gd",
    "tests/map/run_region_selection_tests.gd",
    "tests/ui/run_game_hud_tests.gd",
)
BENCHMARKS = (
    "tests/simulation/benchmark_economy.gd",
    "tests/simulation/benchmark_migration.gd",
    "tests/simulation/benchmark_save_game.gd",
)
ERROR_PATTERNS = (
    re.compile(r"SCRIPT ERROR|Parse Error|Division by zero", re.IGNORECASE),
    re.compile(r"RID allocations leaked|ObjectDB instances leaked", re.IGNORECASE),
    re.compile(r"^\s*FAIL:", re.MULTILINE),
)


def find_executable(explicit: str | None, env_name: str, candidates: tuple[str, ...]) -> str | None:
    configured = explicit or os.environ.get(env_name)
    if configured:
        candidate = Path(configured).expanduser()
        if candidate.is_file():
            return str(candidate.resolve())
        found = shutil.which(configured)
        return found
    for name in candidates:
        found = shutil.which(name)
        if found:
            return found
    return None


def copy_project(destination: Path, include_generated: bool) -> None:
    excluded = {".git", ".godot", ".venv", "__pycache__", ".pytest_cache", ".mypy_cache", "saves"}

    def ignore(directory: str, names: list[str]) -> set[str]:
        relative = Path(directory).resolve().relative_to(ROOT)
        ignored: set[str] = set()
        for name in names:
            if name in excluded:
                ignored.add(name)
            elif relative.as_posix() == "data" and name == "raw":
                ignored.add(name)
            elif not include_generated and relative.as_posix() == "data" and name == "generated":
                ignored.add(name)
        return ignored

    shutil.copytree(ROOT, destination, ignore=ignore)
    project_file = destination / "project.godot"
    project_text = project_file.read_text(encoding="utf-8")
    project_text, replacements = re.subn(
        r'(?m)^config/name=.*$',
        f'config/name="Nations at Play Test {uuid.uuid4().hex[:12]}"',
        project_text,
        count=1,
    )
    if replacements != 1:
        raise RuntimeError("Could not assign an isolated Godot user-data directory")
    with project_file.open("w", encoding="utf-8", newline="\n") as stream:
        stream.write(project_text)


def real_data_available() -> bool:
    data_directory = ROOT / "data/generated/prg-pl-2025"
    try:
        names = {path.name for path in data_directory.iterdir()}
    except OSError:
        return False
    return {"region_catalog.json", "map_geometry.json"}.issubset(names)


def run_process(label: str, command: list[str], cwd: Path, log_path: Path,
                timeout: int = 300) -> tuple[str, bool]:
    try:
        result = subprocess.run(
            command,
            cwd=cwd,
            stdout=subprocess.PIPE,
            stderr=subprocess.STDOUT,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
            check=False,
        )
        output = result.stdout or ""
        log_path.write_text(output, encoding="utf-8")
        marker = any(pattern.search(output) for pattern in ERROR_PATTERNS)
        success = result.returncode == 0 and not marker
        summaries = [line.strip() for line in output.splitlines()
                     if re.search(r"\b\d+\s+(?:passed|failed|skipped|tests?)\b", line, re.I)]
        details = f"; {summaries[-1]}" if summaries else ""
        status = "PASS" if success else "FAIL"
        print(f"{status} {label} (exit {result.returncode}){details}")
        if not success:
            print(output.rstrip())
        return output, success
    except subprocess.TimeoutExpired as error:
        partial = error.stdout or ""
        if isinstance(partial, bytes):
            partial = partial.decode("utf-8", errors="replace")
        log_path.write_text(partial, encoding="utf-8")
        print(f"FAIL {label} (timeout after {timeout}s)")
        if partial:
            print(partial.rstrip())
        return partial, False


def godot_user_args() -> list[str]:
    return ["--"]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Godot 4 executable path (or set GODOT_BIN)")
    parser.add_argument("--python", help="Python executable for GIS tests")
    parser.add_argument("--real", action="store_true", help="Run optional checks against local generated PRG data")
    parser.add_argument("--benchmarks", action="store_true", help="Run slower simulation benchmarks")
    args = parser.parse_args()

    godot = find_executable(args.godot, "GODOT_BIN", ("godot", "godot4", "godot_console.exe", "godot.exe"))
    local_python = ROOT / (".venv/Scripts/python.exe" if os.name == "nt" else ".venv/bin/python")
    python = find_executable(args.python, "PYTHON_BIN", ("python3", "python")) \
        or (str(local_python) if local_python.is_file() else sys.executable)
    passed = failed = skipped = 0

    with tempfile.TemporaryDirectory(prefix="nations-at-play-tests-") as temporary:
        temp_root = Path(temporary)
        project = temp_root / "project"
        include_generated = args.real and real_data_available()
        copy_project(project, include_generated)
        godot_test_sources = sorted((ROOT / "tests").rglob("run_*_tests.gd"))

        if godot is None:
            print("SKIP Godot import, smoke test, and Godot test suites (Godot 4 not found)")
            skipped += 2 + len(godot_test_sources)
        else:
            version = subprocess.run([godot, "--version"], stdout=subprocess.PIPE,
                                     stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                                     errors="replace", check=False)
            match = re.search(r"\b(\d+)\.", version.stdout)
            if version.returncode != 0 or not match or int(match.group(1)) < 4:
                print(f"FAIL Godot version check: {version.stdout.strip() or 'not Godot 4'}")
                failed += 1
                godot = None
            else:
                print(f"INFO Godot {version.stdout.strip()}")

        if godot:
            import_log = temp_root / "godot-import.log"
            _, ok = run_process("Godot headless import", [godot, "--headless", "--path", str(project),
                "--editor", "--import", "--quit", "--log-file", str(import_log)], project, import_log)
            passed += int(ok)
            failed += int(not ok)

            smoke_log = temp_root / "godot-main-smoke.log"
            _, ok = run_process("main-scene smoke (120 frames)", [godot, "--headless", "--path", str(project),
                "--quit-after", "120", "--log-file", str(smoke_log)], project, smoke_log)
            passed += int(ok)
            failed += int(not ok)

            for test_file in sorted((project / "tests").rglob("run_*_tests.gd")):
                relative = test_file.relative_to(project).as_posix()
                log = temp_root / (relative.replace("/", "_") + ".log")
                _, ok = run_process(relative, [godot, "--headless", "--path", str(project),
                    "--script", f"res://{relative}", "--log-file", str(log)], project, log)
                passed += int(ok)
                failed += int(not ok)

            if args.real:
                if not include_generated:
                    print("SKIP --real Godot suites (data/generated/prg-pl-2025 is absent)")
                    skipped += len(REAL_GODOT_TESTS)
                else:
                    for relative in REAL_GODOT_TESTS:
                        if not (project / relative).is_file():
                            print(f"SKIP {relative} (not present)")
                            skipped += 1
                            continue
                        log = temp_root / (relative.replace("/", "_") + "_real.log")
                        _, ok = run_process(relative + " --real", [godot, "--headless", "--path", str(project),
                            "--script", f"res://{relative}", "--log-file", str(log), "--", "--real"], project, log)
                        passed += int(ok)
                        failed += int(not ok)

            if args.benchmarks:
                for relative in BENCHMARKS:
                    if not (project / relative).is_file():
                        print(f"SKIP {relative} (not present)")
                        skipped += 1
                        continue
                    log = temp_root / (relative.replace("/", "_") + ".log")
                    _, ok = run_process(relative, [godot, "--headless", "--path", str(project),
                        "--script", f"res://{relative}", "--log-file", str(log)], project, log, timeout=600)
                    passed += int(ok)
                    failed += int(not ok)

        python_check = subprocess.run(
            [python, "-c", "import numpy, pyproj, shapefile, shapely"],
            cwd=project, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, encoding="utf-8", errors="replace", check=False,
        )
        if python_check.returncode != 0:
            print("SKIP Python GIS suite (install project GIS test dependencies; see tools/gis/README.md)")
            skipped += 1
        else:
            log = temp_root / "python-gis.log"
            _, ok = run_process("Python GIS unittest", [python, "-m", "unittest", "discover",
                "-s", "tests/gis", "-v"], project, log, timeout=600)
            passed += int(ok)
            failed += int(not ok)

    if args.real and not include_generated:
        print("INFO --real requires locally generated PRG products; no downloads are performed")
    print(f"Summary: PASS {passed} | FAIL {failed} | SKIP {skipped}")
    return 1 if failed else 0


if __name__ == "__main__":
    raise SystemExit(main())
