from __future__ import annotations

import io
import os
import sys
import tempfile
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest import mock

from tools import run_tests


class TestAgentStartup(unittest.TestCase):
    def test_windows_steam_fallback_and_precedence(self):
        with tempfile.TemporaryDirectory() as folder:
            steam = Path(folder) / "Steam/steamapps/common/Godot Engine/godot.windows.opt.tools.64.exe"
            steam.parent.mkdir(parents=True)
            steam.touch()
            with mock.patch.object(sys, "platform", "win32"), mock.patch.dict(
                    os.environ, {"ProgramFiles(x86)": folder, "GODOT_BIN": ""}), mock.patch.object(
                    run_tests.shutil, "which", return_value=None) as which:
                self.assertEqual(run_tests.choose_godot(None), str(steam))
                with self.assertRaises(FileNotFoundError):
                    run_tests.choose_godot(str(steam.parent / "missing.exe"))
                preferred = str(Path(folder) / "godot.exe")
                which.return_value = preferred
                self.assertEqual(run_tests.choose_godot(None), preferred)
                os.environ["GODOT_BIN"] = str(steam)
                self.assertEqual(run_tests.choose_godot(None), str(steam))

    def test_default_benchmark_execution_keeps_tracked_baseline_logs_unchanged(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            artifact_directory = root / "artifacts/pr-28-map-performance"
            artifact_directory.mkdir(parents=True)
            baseline_logs = {
                f"tests_simulation_benchmark_save_stall.gd_investment_scale-{scale}_speed_level-{speed}_benchmark.log":
                f"baseline {scale} {speed}\n"
                for scale in ("SMALL", "LARGE") for speed in (2, 4)
            }
            for name, content in baseline_logs.items():
                (artifact_directory / name).write_text(content, encoding="utf-8")

            seen_benchmark_logs = []

            def fake_run_process(label, command, _cwd, log_path, **_kwargs):
                log_path = Path(log_path)
                log_path.parent.mkdir(parents=True, exist_ok=True)
                log_path.write_text(label + "\n", encoding="utf-8")
                if label.endswith(" benchmark"):
                    seen_benchmark_logs.append(log_path)
                return "", True

            def fake_copy_project(project, _include_generated):
                project.mkdir(parents=True, exist_ok=True)
                for relative, _extra_args in run_tests.benchmark_command_specs():
                    script = project / relative
                    script.parent.mkdir(parents=True, exist_ok=True)
                    script.touch()

            with mock.patch.object(run_tests, "ROOT", root), \
                    mock.patch.object(sys, "argv", ["run_tests.py", "--benchmarks"]), \
                    mock.patch.object(run_tests, "choose_map_data_directory", return_value=None), \
                    mock.patch.object(run_tests, "choose_godot", return_value="godot"), \
                    mock.patch.object(run_tests, "choose_python", return_value=sys.executable), \
                    mock.patch.object(run_tests, "command_version", return_value=("4.8.stable", None)), \
                    mock.patch.object(run_tests, "copy_project", side_effect=fake_copy_project), \
                    mock.patch.object(run_tests, "build_godot_environment", return_value={}), \
                    mock.patch.object(run_tests, "run_process", side_effect=fake_run_process), \
                    mock.patch.object(run_tests, "python_gis_available", return_value=False), \
                    redirect_stdout(io.StringIO()):
                self.assertEqual(run_tests.main(), 0)

            self.assertEqual(len(seen_benchmark_logs), len(run_tests.BENCHMARKS) - 1 + 5)
            self.assertTrue(all(artifact_directory not in path.parents for path in seen_benchmark_logs))
            self.assertTrue(all(path.parent.name == "benchmarks" for path in seen_benchmark_logs))
            for name, expected in baseline_logs.items():
                self.assertEqual((artifact_directory / name).read_text(encoding="utf-8"), expected)

    def test_benchmark_output_directory_supports_explicit_export(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            with mock.patch.object(run_tests, "ROOT", root):
                self.assertEqual(run_tests.benchmark_output_directory(root / "tmp", None),
                                 root / "tmp/benchmarks")
                self.assertEqual(run_tests.benchmark_output_directory(root / "tmp", Path("export")),
                                 root / "export")

    def test_save_stall_benchmarks_keep_all_scale_and_speed_combinations(self):
        matrix = [extra_args for relative, extra_args in run_tests.benchmark_command_specs()
                  if relative == run_tests.SAVE_STALL_BENCHMARK]
        self.assertEqual(matrix, [
            ["--investment_scale=SMALL", "--speed_level=2"],
            ["--investment_scale=SMALL", "--speed_level=4"],
            ["--investment_scale=LARGE", "--speed_level=2"],
            ["--investment_scale=LARGE", "--speed_level=4"],
        ])

    def test_unknown_or_incompatible_suite_fails_before_running(self):
        for args in [["--suite", "missing.gd"], ["--suite", "a", "--real"],
                     ["--suite", "a", "--benchmarks"],
                     ["--benchmark-output-dir", "results"]]:
            with mock.patch.object(sys, "argv", ["run_tests.py", *args]), mock.patch.object(
                    sys, "stderr", io.StringIO()), self.assertRaises(SystemExit) as exc:
                run_tests.main()
            self.assertEqual(exc.exception.code, 2)

    def test_focused_run_checks_import_and_selected_suite_only(self):
        suite = "tests/simulation/run_migration_tests.gd"
        for results, code, labels in [
            ([True, True], 0, ["Godot headless import", suite]),
            ([True, False], 1, ["Godot headless import", suite]),
            ([False], 1, ["Godot headless import"]),
        ]:
            with mock.patch.object(sys, "argv", ["run_tests.py", "--suite", suite, "--suite", suite]), \
                    mock.patch.object(run_tests, "choose_godot", return_value="godot"), \
                    mock.patch.object(run_tests, "command_version", return_value=("4.8.stable", None)), \
                    mock.patch.object(run_tests, "copy_project"), \
                    mock.patch.object(run_tests, "build_godot_environment", return_value={}), \
                    mock.patch.object(run_tests, "run_process", side_effect=[("", ok) for ok in results]) as run, \
                    redirect_stdout(io.StringIO()) as output:
                self.assertEqual(run_tests.main(), code)
                self.assertEqual([call.args[0] for call in run.call_args_list], labels)
                self.assertNotIn("Summary: PASS", output.getvalue())


class TestRunnerDiagnostics(unittest.TestCase):
    def _run_text(self, text: str, *, windows_import: bool = False, exit_code: int = 0) -> tuple[str, bool]:
        temporary = tempfile.TemporaryDirectory()
        self.addCleanup(temporary.cleanup)
        log = Path(temporary.name) / "runner.log"
        output = io.StringIO()
        with redirect_stdout(output):
            result = run_tests.run_process("synthetic process", [
                sys.executable, "-c", f"print({text!r}); raise SystemExit({exit_code})"
            ], Path.cwd(), log, allow_windows_import_diagnostic=windows_import)
        self.assertEqual(log.read_text(encoding="utf-8").rstrip("\n"), text)
        return output.getvalue(), result[1]

    def test_script_error_with_zero_exit_is_failure(self) -> None:
        output, success = self._run_text("SCRIPT ERROR: bad resource")
        self.assertFalse(success)
        self.assertIn("FAIL synthetic process (exit 0)", output)

    def test_godot_error_with_zero_exit_is_failure(self) -> None:
        output, success = self._run_text("ERROR: Failed loading resource: res://missing.tscn")
        self.assertFalse(success)
        self.assertIn("FAIL synthetic process (exit 0)", output)

    def test_population_load_warning_with_zero_exit_is_failure(self) -> None:
        output, success = self._run_text("POPULATION_LOAD_WARNING: invalid snapshot index")
        self.assertFalse(success)
        self.assertIn("FAIL synthetic process (exit 0)", output)

    def test_other_godot_error_diagnostic_with_zero_exit_is_failure(self) -> None:
        _, success = self._run_text("ERROR: Cannot open file 'res://missing.cfg'.")
        self.assertFalse(success)

    def test_clean_zero_exit_is_pass(self) -> None:
        output, success = self._run_text("all good")
        self.assertTrue(success)
        self.assertIn("PASS synthetic process (exit 0)", output)

    CA_ERROR = "ERROR: Failed to read the root certificate store.\n   at: get_system_ca_certificates (platform/windows/os_windows.cpp:123)"
    NESTED_IMAGE_ERROR = (
        'While attempting to print an error, another error was printed:\n'
        'ERROR: Condition "p_image.is_null()" is true.\n'
        '   at: RichTextLabel::add_image (scene\\gui\\rich_text_label.cpp:4565)'
    )
    WINDOWS_STARTUP_NESTED_IMAGE_ERROR = (
        'While attempting to print an error, another error was printed:\n'
        'ERROR: Condition "p_image.is_null()" is true.\n'
        '   at: add_image (scene/gui/rich_text_label.cpp:4565)'
    )
    UNMARKED_IMAGE_ERROR = (
        'ERROR: Condition "p_image.is_null()" is true.\n'
        '   at: add_image (scene/gui/rich_text_label.cpp:4565)'
    )

    def test_windows_import_root_ca_warning_and_nested_console_error(self) -> None:
        for diagnostic in (self.CA_ERROR, self.CA_ERROR + "\n" + self.NESTED_IMAGE_ERROR):
            with self.subTest(diagnostic=diagnostic):
                output, success = self._run_text(diagnostic + "\nImport complete", windows_import=True)
                self.assertTrue(success)
                self.assertIn("WARN synthetic process:", output)
                self.assertIn("PASS synthetic process (exit 0)", output)

    def test_windows_import_unrelated_nested_error_before_ca_is_failure(self) -> None:
        _, success = self._run_text(self.NESTED_IMAGE_ERROR + "\n" + self.CA_ERROR,
                                    windows_import=True)
        self.assertFalse(success)

    def test_windows_import_root_ca_warning_with_godot_48_duplicate_image_errors(self) -> None:
        diagnostic = (self.CA_ERROR + "\n" + self.UNMARKED_IMAGE_ERROR + "\n"
                      + self.UNMARKED_IMAGE_ERROR)
        output, success = self._run_text(diagnostic + "\nImport complete", windows_import=True)
        self.assertTrue(success)
        self.assertIn("WARN synthetic process:", output)
        self.assertIn("PASS synthetic process (exit 0)", output)

    def test_windows_import_exact_delayed_godot_48_ca_render_chain_is_tolerated(self) -> None:
        diagnostic = (self.CA_ERROR + "\n" + self.UNMARKED_IMAGE_ERROR + "\n"
                      + self.UNMARKED_IMAGE_ERROR + "\nImport progress complete\n"
                      + self.WINDOWS_STARTUP_NESTED_IMAGE_ERROR + "\n"
                      + self.WINDOWS_STARTUP_NESTED_IMAGE_ERROR)
        output, success = self._run_text(diagnostic, windows_import=True)
        self.assertTrue(success)
        self.assertIn("WARN synthetic process:", output)
        self.assertIn("PASS synthetic process (exit 0)", output)

    def test_windows_import_nested_rich_text_errors_after_progress_are_not_hidden(self) -> None:
        diagnostic = (self.CA_ERROR + "\n" + self.UNMARKED_IMAGE_ERROR + "\n"
                      + self.UNMARKED_IMAGE_ERROR + "\nImport progress complete\n"
                      + self.WINDOWS_STARTUP_NESTED_IMAGE_ERROR + "\n"
                      + self.WINDOWS_STARTUP_NESTED_IMAGE_ERROR
                      + "\nImport complete")
        output, success = self._run_text(diagnostic, windows_import=True)
        self.assertFalse(success)
        self.assertIn("FAIL synthetic process (exit 0)", output)

    def test_root_ca_error_outside_windows_import_is_failure(self) -> None:
        _, success = self._run_text(self.CA_ERROR)
        self.assertFalse(success)

    def test_windows_import_nonzero_exit_is_failure(self) -> None:
        _, success = self._run_text(self.CA_ERROR, windows_import=True, exit_code=1)
        self.assertFalse(success)

    def test_windows_import_unrelated_errors_remain_failures(self) -> None:
        for diagnostic in (
            'ERROR: Failed loading resource: res://missing.tscn',
            'ERROR: Condition "p_image.is_null()" is true.',
            'SCRIPT ERROR: bad resource',
            'FAIL: import assertion',
            'ObjectDB instances leaked',
            self.NESTED_IMAGE_ERROR,
        ):
            with self.subTest(diagnostic=diagnostic):
                _, success = self._run_text(self.CA_ERROR + "\nImporting resources\n" + diagnostic,
                                            windows_import=True)
                self.assertFalse(success)

    def test_image_error_without_nested_marker_is_failure(self) -> None:
        _, success = self._run_text(self.CA_ERROR + "\n" + self.NESTED_IMAGE_ERROR.split("\n", 1)[1],
                                    windows_import=True)
        self.assertFalse(success)

    def test_missing_nested_trace_is_failure(self) -> None:
        _, success = self._run_text(self.CA_ERROR + "\n" + self.NESTED_IMAGE_ERROR.rsplit("\n", 1)[0],
                                    windows_import=True)
        self.assertFalse(success)

    def test_nested_console_error_without_ca_error_is_failure(self) -> None:
        _, success = self._run_text(self.NESTED_IMAGE_ERROR, windows_import=True)
        self.assertFalse(success)

    def test_other_error_even_inside_ca_diagnostic_remains_failure(self) -> None:
        _, success = self._run_text(self.CA_ERROR + "\nERROR: TLS bundle could not be loaded\n"
                                    + self.NESTED_IMAGE_ERROR, windows_import=True)
        self.assertFalse(success)


class TestRunnerPathsAndSkips(unittest.TestCase):
    def test_external_package_replaces_stale_files_without_mutating_source(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "new-package"
            destination = root / "temporary-project" / "data/generated/package"
            source.mkdir(parents=True)
            destination.mkdir(parents=True)

            (source / "region_catalog.json").write_text("new catalog", encoding="utf-8")
            (source / "map_geometry.json").write_text("new geometry", encoding="utf-8")
            (destination / "region_catalog.json").write_text("old catalog", encoding="utf-8")
            (destination / "map_geometry.json").write_text("old geometry", encoding="utf-8")
            (destination / "map_labels.json").write_text("stale labels", encoding="utf-8")
            (destination / "map_meshes.json").write_text("stale meshes", encoding="utf-8")

            run_tests.install_data_package(source, destination)

            self.assertEqual((destination / "region_catalog.json").read_text(encoding="utf-8"),
                             "new catalog")
            self.assertEqual((destination / "map_geometry.json").read_text(encoding="utf-8"),
                             "new geometry")
            self.assertFalse((destination / "map_labels.json").exists())
            self.assertFalse((destination / "map_meshes.json").exists())
            self.assertEqual({path.name for path in source.iterdir()},
                             {"region_catalog.json", "map_geometry.json"})

    def test_map_data_directory_requires_complete_context_package(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            directory = Path(temporary)
            required = ("region_catalog.json", "map_geometry.json", "map_meshes.json",
                        "map_context_meshes.json", "map_hydrography.json")
            for name in required:
                (directory / name).write_text("{}", encoding="utf-8")
            self.assertEqual(run_tests.choose_map_data_directory(temporary), str(directory.resolve()))
            (directory / "map_context_meshes.json").unlink()
            with self.assertRaisesRegex(ValueError, "map_context_meshes.json"):
                run_tests.choose_map_data_directory(temporary)
            (directory / "map_context_meshes.json").write_text("{}", encoding="utf-8")
            (directory / "map_hydrography.json").unlink()
            with self.assertRaisesRegex(ValueError, "map_hydrography.json"):
                run_tests.choose_map_data_directory(temporary)

    def test_map_data_environment_is_scoped_to_a_copy(self) -> None:
        original = {"PATH": "path", "NATIONS_GAME_MAP_DIR": "old"}
        updated = run_tests.environment_with_map_data(original, "C:/map-data")
        self.assertEqual(original["NATIONS_GAME_MAP_DIR"], "old")
        self.assertEqual(updated["NATIONS_GAME_MAP_DIR"], "C:/map-data")

    def test_real_render_command_receives_external_package_arguments(self) -> None:
        command = run_tests.godot_suite_command(
            "godot", Path("project"), "tests/map/run_map_render_tests.gd",
            Path("render.log"), "C:/map-data")
        self.assertEqual(command[-3:], ["--", "--real", "--real-data=C:/map-data"])
        self.assertNotIn("--log-file", command)

    def test_project_copy_ignores_task_checkouts_and_preserves_project_tests(self) -> None:
        with tempfile.TemporaryDirectory() as source, tempfile.TemporaryDirectory() as destination:
            source_root = Path(source)
            (source_root / "project.godot").write_text('config/name="Test"\n', encoding="utf-8")
            (source_root / ".task-79" / "tests").mkdir(parents=True)
            (source_root / ".task-79" / "tests" / "run_old_tests.gd").write_text("", encoding="utf-8")
            (source_root / "tests").mkdir()
            (source_root / "tests" / "run_current_tests.gd").write_text("", encoding="utf-8")
            copied = Path(destination) / "project"
            with mock.patch.object(run_tests, "ROOT", source_root):
                run_tests.copy_project(copied, include_generated=False)
            self.assertFalse((copied / ".task-79").exists())
            self.assertTrue((copied / "tests" / "run_current_tests.gd").is_file())

    def test_include_generated_data_does_not_enable_optional_real_suites(self) -> None:
        self.assertTrue(run_tests.should_include_generated_data(
            real_tests=False, copy_generated=True, data_available=True))
        self.assertFalse(run_tests.should_include_generated_data(
            real_tests=False, copy_generated=False, data_available=True))
        self.assertFalse(run_tests.should_include_generated_data(
            real_tests=True, copy_generated=True, data_available=False))

    def test_composite_products_count_as_generated_test_data(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            composite = root / "data/generated/europe-game-5.1.1-prg-2025"
            composite.mkdir(parents=True)
            for name in ("region_catalog.json", "map_geometry.json", "map_meshes.json",
                         "map_hydrography.json"):
                (composite / name).write_text("{}", encoding="utf-8")
            with mock.patch.object(run_tests, "ROOT", root):
                self.assertTrue(run_tests.generated_data_available())
                self.assertTrue(run_tests.should_include_generated_data(
                    real_tests=False, copy_generated=True,
                    data_available=run_tests.generated_data_available()))

    def test_nonexistent_godot_option_fails_main(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            missing = str(Path(temporary) / "missing-godot")
            with mock.patch.object(sys, "argv", ["run_tests.py", "--godot", missing]):
                with redirect_stdout(io.StringIO()):
                    self.assertEqual(run_tests.main(), 1)

    def test_nonexistent_python_option_fails_main(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            missing = str(Path(temporary) / "missing-python")
            with mock.patch.object(sys, "argv", ["run_tests.py", "--python", missing]):
                with redirect_stdout(io.StringIO()):
                    self.assertEqual(run_tests.main(), 1)

    def test_project_virtualenv_is_preferred_without_resolving_its_path(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            virtualenv_python = Path(temporary) / ".venv" / "bin" / "python"
            virtualenv_python.parent.mkdir(parents=True)
            virtualenv_python.write_text("placeholder", encoding="utf-8")
            with mock.patch.object(Path, "resolve", side_effect=AssertionError("must preserve interpreter path")):
                selected = run_tests.choose_python(None, virtualenv_python, sys.executable)
            self.assertEqual(selected, os.path.abspath(str(virtualenv_python)))

    def test_windows_godot_uses_isolated_editor_settings_and_project_ca_bundle(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            temp_root = Path(temporary)
            project = temp_root / "project"
            bundle = project / "third_party" / "certifi" / "cacert.pem"
            bundle.parent.mkdir(parents=True)
            bundle.write_text("test bundle", encoding="utf-8")

            environment = run_tests.build_godot_environment(
                temp_root, project, "4.8.stable.official", windows=True)

            self.assertEqual(environment["APPDATA"], str(temp_root / "godot-appdata"))
            self.assertEqual(environment["LOCALAPPDATA"], str(temp_root / "godot-localappdata"))
            settings = temp_root / "godot-appdata" / "Godot" / "editor_settings-4.8.tres"
            settings_text = settings.read_text(encoding="utf-8")
            self.assertIn(bundle.resolve().as_posix(), settings_text)
            self.assertIn("network/tls/editor_tls_certificates", settings_text)

    def test_explicit_python_is_preferred_to_project_virtualenv(self) -> None:
        with tempfile.TemporaryDirectory() as temporary:
            explicit = Path(temporary) / "custom-python"
            virtualenv_python = Path(temporary) / ".venv-python"
            explicit.write_text("placeholder", encoding="utf-8")
            virtualenv_python.write_text("placeholder", encoding="utf-8")
            self.assertEqual(
                run_tests.choose_python(str(explicit), virtualenv_python, sys.executable),
                os.path.abspath(str(explicit)),
            )

    def test_optional_gis_skip_is_allowed_when_python_tests_ran(self) -> None:
        missing_dependencies = mock.Mock(return_value=mock.Mock(returncode=1))
        with mock.patch.object(run_tests.subprocess, "run", missing_dependencies):
            self.assertFalse(run_tests.python_gis_available(sys.executable, Path.cwd()))
        self.assertEqual(run_tests.final_exit_code(failed=0, tests_run=1), 0)

    def test_all_tests_skipped_cannot_return_success(self) -> None:
        self.assertEqual(run_tests.final_exit_code(failed=0, tests_run=0), 1)


if __name__ == "__main__":
    unittest.main()
