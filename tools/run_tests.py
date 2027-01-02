#!/usr/bin/env python3
"""Run the offline Godot and GIS test suites in an isolated project copy."""

from __future__ import annotations

import argparse
import json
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
    "tests/data/run_hydrography_loader_tests.gd",
    "tests/map/run_hydrography_style_tests.gd",
    "tests/map/run_map_label_tests.gd",
    "tests/map/run_map_render_tests.gd",
    "tests/map/run_region_selection_tests.gd",
    "tests/ui/run_game_hud_tests.gd",
    "tests/ui/run_long_campaign_ui_tests.gd",
    "tests/ui/run_region_comparison_tests.gd",
)
BENCHMARKS = (
    "tests/simulation/benchmark_economy.gd",
    "tests/simulation/benchmark_migration.gd",
    "tests/simulation/benchmark_save_game.gd",
    "tests/simulation/benchmark_save_stall.gd",
    "tests/simulation/benchmark_simulation_speed.gd",
    "tests/simulation/benchmark_investment_report_ui.gd",
    "tests/simulation/benchmark_event_journal.gd",
    "tests/simulation/benchmark_event_journal_time_filter.gd",
)
LARGE_SIMULATION_BENCHMARK = "tests/simulation/run_simulation_tests.gd"
SAVE_STALL_BENCHMARK = "tests/simulation/benchmark_save_stall.gd"
MAP_DATA_INTEGRATION_SUITES = {
    "tests/data/run_composite_map_tests.gd",
    "tests/data/run_composite_map_runtime_tests.gd",
    "tests/data/run_population_map_integration_tests.gd",
    "tests/map/run_map_render_tests.gd",
}
GODOT_CANDIDATES = ("godot", "godot4", "godot_console.exe", "godot.exe")
ERROR_PATTERNS = (
    re.compile(r"SCRIPT ERROR|Parse Error|Division by zero", re.IGNORECASE),
    re.compile(r"^POPULATION_LOAD_WARNING:", re.MULTILINE),
    re.compile(r"RID allocations leaked|ObjectDB instances leaked", re.IGNORECASE),
    re.compile(r"^\s*ERROR:", re.MULTILINE),
    re.compile(r"^\s*FAIL:", re.MULTILINE),
)


def find_executable(configured: str) -> str | None:
    """Return an absolute invocation path without resolving symlinks."""
    candidate = Path(configured).expanduser()
    if candidate.is_file():
        return os.path.abspath(str(candidate))
    found = shutil.which(configured)
    return os.path.abspath(found) if found else None


def choose_python(explicit: str | None, project_venv: Path, fallback: str) -> str:
    if explicit:
        executable = find_executable(explicit)
        if executable is None:
            raise FileNotFoundError(f"Python executable not found: {explicit}")
        return executable
    virtualenv = find_executable(str(project_venv))
    if virtualenv:
        return virtualenv
    executable = find_executable(fallback)
    if executable:
        return executable
    raise FileNotFoundError(f"Python executable not found: {fallback}")


def choose_godot(explicit: str | None) -> str | None:
    configured = explicit or os.environ.get("GODOT_BIN")
    if configured:
        executable = find_executable(configured)
        if executable is None:
            raise FileNotFoundError(f"Godot executable not found: {configured}")
        return executable
    for name in GODOT_CANDIDATES:
        found = shutil.which(name)
        if found:
            return os.path.abspath(found)
    if sys.platform == "win32":
        for key in ("ProgramFiles(x86)", "ProgramFiles"):
            directory = os.environ.get(key)
            if directory and Path(directory).is_absolute():
                steam = Path(directory) / "Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
                if steam.is_file():
                    return str(steam)
    return None


def command_version(executable: str, label: str) -> tuple[str | None, str | None]:
    try:
        result = subprocess.run([executable, "--version"], stdout=subprocess.PIPE,
                                 stderr=subprocess.STDOUT, text=True, encoding="utf-8",
                                 errors="replace", check=False)
    except OSError as error:
        return None, f"{label} could not be started: {error}"
    output = result.stdout.strip()
    if result.returncode != 0:
        return output or None, f"{label} returned exit code {result.returncode}"
    if label == "Godot" and any(pattern.search(output) for pattern in ERROR_PATTERNS):
        return output or None, f"{label} emitted an error diagnostic"
    return output, None


def final_exit_code(failed: int, tests_run: int) -> int:
    return 1 if failed > 0 or tests_run == 0 else 0


def python_gis_available(executable: str, cwd: Path) -> bool:
    try:
        result = subprocess.run(
            [executable, "-c", "import numpy, pyproj, shapefile, shapely"],
            cwd=cwd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            text=True, encoding="utf-8", errors="replace", check=False,
        )
    except OSError:
        return False
    return result.returncode == 0


def copy_project(destination: Path, include_generated: bool) -> None:
    excluded = {".git", ".godot", ".venv", ".worktrees", "__pycache__", ".pytest_cache", ".mypy_cache", "saves"}

    def ignore(directory: str, names: list[str]) -> set[str]:
        relative = Path(directory).resolve().relative_to(ROOT)
        ignored: set[str] = set()
        if relative == Path("."):
            ignored.update(name for name in names if name.startswith(".task-"))
        for name in names:
            if name in excluded:
                ignored.add(name)
            elif relative.as_posix() == "data" and name == "raw":
                ignored.add(name)
            elif not include_generated and relative.as_posix() == "data" and name == "generated":
                ignored.add(name)
            elif relative.as_posix() == "data/generated" and name == "prg-pl-2025":
                try:
                    next((ROOT / "data/generated/prg-pl-2025").iterdir())
                except (OSError, StopIteration):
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


def install_data_package(source: Path, destination: Path) -> None:
    """Replace a package in the temporary project copy without touching its source."""
    source = source.resolve()
    destination = destination.resolve()
    if source == destination:
        raise ValueError("Package source and temporary destination must be different")

    if destination.is_symlink() or destination.is_file():
        destination.unlink()
    elif destination.exists():
        shutil.rmtree(destination)
    destination.parent.mkdir(parents=True, exist_ok=True)
    shutil.copytree(source, destination)


def real_data_available(data_directory: Path = ROOT / "data/generated/prg-pl-2025") -> bool:
    try:
        names = {path.name for path in data_directory.iterdir()}
    except OSError:
        return False
    return {"region_catalog.json", "map_geometry.json"}.issubset(names)


def generated_data_available() -> bool:
    if real_data_available():
        return True
    composite = ROOT / "data/generated/europe-game-5.1.1-prg-2025"
    return all((composite / name).is_file() for name in ("region_catalog.json", "map_geometry.json", "map_meshes.json", "map_hydrography.json"))


def choose_map_data_directory(configured: str | None) -> str | None:
    """Validate and return an absolute path for an external generated map package."""
    if configured is None:
        return None
    directory = Path(configured).expanduser().resolve()
    if not directory.is_dir():
        raise FileNotFoundError(f"Map data directory not found: {configured}")
    required = ("region_catalog.json", "map_geometry.json", "map_meshes.json", "map_context_meshes.json", "map_hydrography.json")
    missing = [name for name in required if not (directory / name).is_file()]
    if missing:
        raise ValueError(f"Map data directory is missing required products: {', '.join(missing)}")
    return str(directory)


def environment_with_map_data(environment: dict[str, str], map_data_directory: str | None) -> dict[str, str]:
    """Return a child environment that points map integration checks at one package."""
    if map_data_directory is None:
        return environment
    result = environment.copy()
    result["NATIONS_GAME_MAP_DIR"] = map_data_directory
    return result


def godot_suite_command(godot: str, project: Path, relative: str, log: Path,
                        map_data_directory: str | None = None) -> list[str]:
    command = [godot, "--headless", "--path", str(project), "--script",
               f"res://{relative}"]
    if relative == "tests/map/run_map_render_tests.gd" and map_data_directory is not None:
        command.extend(["--", "--real", f"--real-data={map_data_directory}"])
    return command


def should_include_generated_data(real_tests: bool, copy_generated: bool, data_available: bool) -> bool:
    """Copy products for map smoke tests without requiring all optional real-data suites."""
    return data_available and (real_tests or copy_generated)


WINDOWS_ROOT_CA_ERROR = "ERROR: Failed to read the root certificate store."
NESTED_ERROR_MARKER = "While attempting to print an error, another error was printed:"
RICH_TEXT_IMAGE_ERROR = 'ERROR: Condition "p_image.is_null()" is true.'
ROOT_CA_TRACE = re.compile(r"at: (?:OS_Windows::)?get_system_ca_certificates \(platform[/\\]windows[/\\]os_windows\.cpp:\d+\)")
RICH_TEXT_IMAGE_TRACE = re.compile(r"at: (?:RichTextLabel::)?add_image \(scene[/\\]gui[/\\]rich_text_label\.cpp:\d+\)")


def windows_import_diagnostics(output: str) -> tuple[str, list[str]]:
    """Separate the Windows editor startup CA diagnostic from real import errors.

    The caller has already configured the isolated editor with the bundled CA
    file. Only a traced root-store error, its adjacent duplicate image errors,
    and the matching nested image-error pair at the end of Godot 4.8 startup
    output are removed. A matching RichTextLabel error elsewhere remains a
    failure.
    """
    lines = output.splitlines(keepends=True)
    tolerated: set[int] = set()
    paired_startup_image_errors = False
    index = 0
    while index < len(lines):
        start = index
        while index < len(lines):
            line = lines[index].strip()
            if line in ("", WINDOWS_ROOT_CA_ERROR, NESTED_ERROR_MARKER, RICH_TEXT_IMAGE_ERROR) \
                    or ROOT_CA_TRACE.fullmatch(line) or RICH_TEXT_IMAGE_TRACE.fullmatch(line):
                index += 1
            else:
                break
        if start == index:
            index += 1
            continue
        block = [line.strip() for line in lines[start:index]]
        if WINDOWS_ROOT_CA_ERROR not in block:
            continue
        root_ca_offset = block.index(WINDOWS_ROOT_CA_ERROR)
        root_trace_offset = root_ca_offset + 1
        if root_trace_offset >= len(block) \
                or not ROOT_CA_TRACE.fullmatch(block[root_trace_offset]):
            continue
        tolerated.add(start + root_ca_offset)

        nested_offset = root_trace_offset + 1
        if nested_offset + 2 < len(block) \
                and block[nested_offset] == NESTED_ERROR_MARKER \
                and block[nested_offset + 1] == RICH_TEXT_IMAGE_ERROR \
                and RICH_TEXT_IMAGE_TRACE.fullmatch(block[nested_offset + 2]):
            tolerated.add(start + nested_offset + 1)

        pair_offset = root_trace_offset + 1
        if pair_offset + 3 < len(block) \
                and block[pair_offset] == RICH_TEXT_IMAGE_ERROR \
                and RICH_TEXT_IMAGE_TRACE.fullmatch(block[pair_offset + 1]) \
                and block[pair_offset + 2] == RICH_TEXT_IMAGE_ERROR \
                and RICH_TEXT_IMAGE_TRACE.fullmatch(block[pair_offset + 3]):
            tolerated.update({start + pair_offset, start + pair_offset + 2})
            paired_startup_image_errors = True

    if paired_startup_image_errors and len(lines) >= 6:
        trailing_chain = [line.strip() for line in lines[-6:]]
        expected_chain = [
            NESTED_ERROR_MARKER,
            RICH_TEXT_IMAGE_ERROR,
            "at: add_image (scene/gui/rich_text_label.cpp:4565)",
            NESTED_ERROR_MARKER,
            RICH_TEXT_IMAGE_ERROR,
            "at: add_image (scene/gui/rich_text_label.cpp:4565)",
        ]
        if trailing_chain == expected_chain:
            tolerated.update({len(lines) - 5, len(lines) - 2})
    return ("".join(line for i, line in enumerate(lines) if i not in tolerated),
            [lines[i].strip() for i in sorted(tolerated)])


def run_process(label: str, command: list[str], cwd: Path, log_path: Path,
                timeout: int = 300, env: dict[str, str] | None = None,
                *, allow_windows_import_diagnostic: bool = False) -> tuple[str, bool]:
    try:
        result = subprocess.run(
            command,
            cwd=cwd,
            env=env,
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
        diagnostics = output
        if result.returncode == 0 and allow_windows_import_diagnostic:
            diagnostics, tolerated = windows_import_diagnostics(output)
            if tolerated:
                for line in dict.fromkeys(tolerated):
                    print(f"WARN {label}: {line} (Windows editor startup; bundled CA configured)")
        marker = any(pattern.search(diagnostics) for pattern in ERROR_PATTERNS)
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
    except OSError as error:
        output = f"{label} could not be started: {error}"
        log_path.write_text(output + "\n", encoding="utf-8")
        print(f"FAIL {output}")
        return output, False


def build_godot_environment(temp_root: Path, project: Path, godot_version: str | None,
                            *, windows: bool | None = None) -> dict[str, str]:
    """Isolate Windows Godot user data and give the headless editor the project CA bundle."""
    if windows is None:
        windows = os.name == "nt"
    environment = os.environ.copy()
    if not windows:
        return environment

    version_match = re.match(r"(\d+\.\d+)", godot_version or "")
    if version_match is None:
        raise RuntimeError(f"Could not determine Godot editor settings version from {godot_version!r}")

    app_data = temp_root / "godot-appdata"
    local_app_data = temp_root / "godot-localappdata"
    editor_settings_dir = app_data / "Godot"
    editor_settings_dir.mkdir(parents=True, exist_ok=True)
    local_app_data.mkdir(parents=True, exist_ok=True)

    bundle_path = (project / "third_party" / "certifi" / "cacert.pem").resolve()
    if not bundle_path.is_file():
        raise RuntimeError(f"Godot CA bundle is missing: {bundle_path}")
    editor_settings = editor_settings_dir / f"editor_settings-{version_match.group(1)}.tres"
    editor_settings.write_text(
        "[gd_resource type=\"EditorSettings\" format=3]\n\n"
        "[resource]\n"
        f"network/tls/editor_tls_certificates = {json.dumps(bundle_path.as_posix())}\n",
        encoding="utf-8",
    )

    environment["APPDATA"] = str(app_data)
    environment["LOCALAPPDATA"] = str(local_app_data)
    return environment


def benchmark_command_specs() -> list[tuple[str, list[str]]]:
    specs = [(relative, []) for relative in BENCHMARKS if relative != SAVE_STALL_BENCHMARK]
    specs.extend(
        (SAVE_STALL_BENCHMARK, [f"--investment_scale={scale}", f"--speed_level={speed}"])
        for scale in ("SMALL", "LARGE") for speed in (2, 4)
    )
    specs.append((LARGE_SIMULATION_BENCHMARK, ["--benchmarks"]))
    return specs


def benchmark_output_directory(temp_root: Path, requested: Path | None) -> Path:
    if requested is None:
        return temp_root / "benchmarks"
    return (ROOT / requested).resolve() if not requested.is_absolute() else requested.resolve()


def benchmark_log_path(output_directory: Path, relative: str, extra_args: list[str]) -> Path:
    suffix = "_".join(argument.lstrip("-").replace("=", "-") for argument in extra_args)
    log_name = relative.replace("/", "_") + (f"_{suffix}" if suffix else "")
    return output_directory / (log_name + "_benchmark.log")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", help="Godot 4 executable path (or set GODOT_BIN)")
    parser.add_argument("--python", help="Python executable (defaults to project .venv, then this interpreter)")
    parser.add_argument("--real", action="store_true", help="Run optional checks against local generated PRG data")
    parser.add_argument("--include-generated", action="store_true",
                        help="Copy available generated map products without enabling optional real-data suites")
    parser.add_argument("--map-data", metavar="DIR",
                        help="Run map integration checks against this external generated package (including context meshes)")
    parser.add_argument("--prg-data", type=Path, metavar="DIR",
                        help="Use this standalone PRG package for --real")
    parser.add_argument("--benchmarks", action="store_true", help="Run slower simulation benchmarks")
    parser.add_argument("--benchmark-output-dir", type=Path, metavar="DIR",
                        help="Export benchmark logs to this directory (default: temporary directory)")
    parser.add_argument("--suite", action="append", metavar="tests/.../run_NAME_tests.gd",
                        help="Run only selected Godot suites after import. Repeat for more suites.")
    args = parser.parse_args()
    if args.benchmark_output_dir is not None and not args.benchmarks:
        parser.error("--benchmark-output-dir requires --benchmarks")
    try:
        map_data_directory = choose_map_data_directory(args.map_data)
    except (FileNotFoundError, ValueError) as error:
        print(f"FAIL {error}")
        return 1
    prg_data_directory = args.prg_data.resolve() if args.prg_data else None
    if prg_data_directory is not None and (not args.real or not real_data_available(prg_data_directory)):
        parser.error("--prg-data requires --real and a complete generated PRG package")
    suites = sorted(path.relative_to(ROOT).as_posix()
                    for path in (ROOT / "tests").rglob("run_*_tests.gd"))
    if args.suite:
        if args.real or args.benchmarks:
            parser.error("--suite cannot be combined with --real or --benchmarks")
        selected = {Path(name).as_posix() for name in args.suite}
        unknown = selected.difference(suites)
        if unknown:
            parser.error("Unknown Godot suite: " + ", ".join(sorted(unknown)))
        suites = sorted(selected)
        print("INFO Focused run only. Full validation still required.")

    local_python = ROOT / (".venv/Scripts/python.exe" if os.name == "nt" else ".venv/bin/python")
    try:
        godot = choose_godot(args.godot)
    except FileNotFoundError as error:
        print(f"FAIL {error}")
        return 1
    try:
        python = choose_python(args.python, local_python, sys.executable)
    except FileNotFoundError as error:
        print(f"FAIL {error}")
        return 1

    _, python_error = command_version(python, "Python")
    if python_error and args.python:
        print(f"FAIL invalid --python: {python_error}")
        return 1
    if python_error and python != os.path.abspath(sys.executable):
        # A stale or non-runnable project venv may fall back to the interpreter
        # running this script; explicit --python values never silently fall back.
        python = find_executable(sys.executable) or sys.executable
        _, python_error = command_version(python, "Python")
    if python_error:
        print(f"FAIL no runnable Python interpreter: {python_error}")
        return 1

    passed = failed = skipped = 0
    tests_run = 0
    godot_version: str | None = None
    if godot is not None:
        godot_version, version_error = command_version(godot, "Godot")
        match = re.search(r"\b(\d+)\.", godot_version or "")
        if version_error or not match or int(match.group(1)) < 4:
            print(f"FAIL Godot version check: {version_error or godot_version or 'not Godot 4'}")
            failed += 1
            godot = None
        else:
            print(f"INFO Godot {godot_version}")

    if args.suite and godot is None:
        print("FAIL --suite requires a working Godot executable")
        return 1

    with tempfile.TemporaryDirectory(prefix="nations-at-play-tests-") as temporary:
        temp_root = Path(temporary)
        project = temp_root / "project"
        include_generated = should_include_generated_data(
            args.real and prg_data_directory is None, args.include_generated, generated_data_available())
        copy_project(project, include_generated)
        if map_data_directory is not None:
            install_data_package(Path(map_data_directory),
                                 project / "data/generated/europe-game-5.1.1-prg-2025")
        if prg_data_directory is not None:
            install_data_package(prg_data_directory, project / "data/generated/prg-pl-2025")
        game_map_path = "res://data/generated/europe-game-5.1.1-prg-2025" if map_data_directory else None
        godot_environment = (
            build_godot_environment(temp_root, project, godot_version)
            if godot is not None
            else os.environ.copy()
        )

        if godot is None:
            print("SKIP Godot import, smoke test, and Godot test suites (Godot 4 unavailable)")
            skipped += 2 + len(suites)
        else:
            import_log = temp_root / "godot-import.log"
            _, ok = run_process("Godot headless import", [godot, "--headless", "--path", str(project),
                "--editor", "--import", "--quit"], project, import_log,
                env=godot_environment, allow_windows_import_diagnostic=os.name == "nt")
            passed += int(ok)
            failed += int(not ok)

            if args.suite and not ok:
                print("FAIL focused run stopped at Godot import")
                return 1

            if not args.suite:
                smoke_log = temp_root / "godot-main-smoke.log"
                _, ok = run_process("main-scene smoke (120 frames)", [godot, "--headless", "--path", str(project),
                    "--quit-after", "120"], project, smoke_log,
                    env=environment_with_map_data(godot_environment, game_map_path))
                passed += int(ok)
                failed += int(not ok)

            for relative in suites:
                log = temp_root / (relative.replace("/", "_") + ".log")
                tests_run += 1
                suite_environment = godot_environment
                if game_map_path is not None and relative in MAP_DATA_INTEGRATION_SUITES:
                    suite_environment = environment_with_map_data(godot_environment, game_map_path)
                output, ok = run_process(relative, godot_suite_command(
                    godot, project, relative, log, game_map_path), project, log,
                    env=suite_environment)
                if relative == "tests/data/run_composite_map_runtime_tests.gd":
                    for line in output.splitlines():
                        if line.startswith("EUROPE_ADM1_RUNTIME "):
                            print(line)
                elif relative == "tests/data/run_population_map_integration_tests.gd":
                    for line in output.splitlines():
                        if line.startswith("POPULATION_MAP_INTEGRATION:"):
                            print(line)
                passed += int(ok)
                failed += int(not ok)

            if args.suite:
                print(f"Focused result: PASS {passed} | FAIL {failed} (includes import)")
                return final_exit_code(failed, tests_run)

            if args.real:
                if not real_data_available(project / "data/generated/prg-pl-2025"):
                    print("SKIP --real Godot suites (data/generated/prg-pl-2025 is absent)")
                    skipped += len(REAL_GODOT_TESTS)
                else:
                    # The selection check compares hit-testing against an
                    # independent Shapely reference for this exact geometry.
                    log = temp_root / "region-selection-reference.log"
                    _, ok = run_process("Generate real selection reference", [
                        python, "tests/gis/generate_region_selection_reference.py",
                        "data/generated/prg-pl-2025/map_geometry.json",
                        ".godot/region_selection_reference.json",
                    ], project, log)
                    passed += int(ok)
                    failed += int(not ok)
                    for relative in REAL_GODOT_TESTS:
                        if not (project / relative).is_file():
                            print(f"SKIP {relative} (not present)")
                            skipped += 1
                            continue
                        log = temp_root / (relative.replace("/", "_") + "_real.log")
                        tests_run += 1
                        _, ok = run_process(relative + " --real", [godot, "--headless", "--path", str(project),
                            "--script", f"res://{relative}", "--", "--real"], project, log,
                            env=godot_environment)
                        passed += int(ok)
                        failed += int(not ok)

        runner_test_log = temp_root / "python-runner-tests.log"
        tests_run += 1
        _, ok = run_process("Python runner regression tests", [python, "-m", "unittest",
            "discover", "-s", "tests/python", "-v"], project, runner_test_log, timeout=300)
        passed += int(ok)
        failed += int(not ok)

        if godot is not None and args.benchmarks:
            benchmark_directory = benchmark_output_directory(temp_root, args.benchmark_output_dir)
            print(f"INFO Benchmark logs: {benchmark_directory}")
            for relative, extra_args in benchmark_command_specs():
                if not (project / relative).is_file():
                    print(f"SKIP {relative} (not present)")
                    skipped += 1
                    continue
                log = benchmark_log_path(benchmark_directory, relative, extra_args)
                log.parent.mkdir(parents=True, exist_ok=True)
                _, ok = run_process(relative + " benchmark", [godot, "--headless", "--path", str(project),
                    "--script", f"res://{relative}", *( ["--", *extra_args] if extra_args else [])],
                    project, log, timeout=600, env=godot_environment)
                passed += int(ok)
                failed += int(not ok)

        if not python_gis_available(python, project):
            print("SKIP Python GIS suite (install project GIS test dependencies; see tools/gis/README.md)")
            skipped += 1
        else:
            log = temp_root / "python-gis.log"
            tests_run += 1
            _, ok = run_process("Python GIS unittest", [python, "-m", "unittest", "discover",
                "-s", "tests/gis", "-v"], project, log, timeout=600,
                env=environment_with_map_data(os.environ.copy(), map_data_directory))
            passed += int(ok)
            failed += int(not ok)

    if args.real and not include_generated:
        print("INFO --real requires locally generated PRG products; no downloads are performed")
    if tests_run == 0:
        print("FAIL no tests were executed")
        failed += 1
    print(f"Summary: PASS {passed} | FAIL {failed} | SKIP {skipped}")
    return final_exit_code(failed, tests_run)


if __name__ == "__main__":
    raise SystemExit(main())
