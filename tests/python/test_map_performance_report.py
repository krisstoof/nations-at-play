import json
import tempfile
import unittest
from pathlib import Path

from tools.map_performance_report import render_markdown, summarize_investment_logs, summarize_profiles


def profile_row(**overrides):
    value = {
        "width": 1920,
        "height": 1080,
        "scenario": "route-static",
        "mean_fps": 70.0,
        "wall_frame_ms_p95": 14.0,
        "wall_frame_ms_p99": 15.0,
        "wall_frame_ms_max": 16.0,
        "wall_frames_over_50_ms": 0,
        "geometry_mesh_surfaces": 375,
        "view": "europe",
        "transition_stalls_over_50_ms": 0,
        "lod_transition_sync_ms": 0.2,
        "camera_restore_sync_ms": 1.0,
        "view_transition_sync_ms": 1.2,
        "first_frame_after_transition_ms": 16.0,
        "transition_to_first_render_ms": 17.2,
        "from_view_setup_sync_ms": 0.5,
        "adm1_cache_phase": "unmarked",
        "adm1_transition_diagnostics": {},
        "startup_map_ready_ms": 4100.0,
        "startup_first_interactive_frame_ms": 2.5,
        "startup_scene_instantiate_ms": 3.0,
        "startup_data_file_io_ms": 100.0,
        "startup_json_parse_ms": 200.0,
        "startup_mesh_buffer_decode_ms": 300.0,
        "startup_scene_build_ms": 400.0,
        "startup_map_renderer_build_ms": 500.0,
        "startup_runtime_triangulation_ms": 0.0,
        "startup_static_memory_peak_bytes": 512 * 1024 * 1024,
        "godot_static_memory_bytes": 256 * 1024 * 1024,
        "godot_static_memory_peak_bytes": 768 * 1024 * 1024,
        "video_memory_bytes": 64 * 1024 * 1024,
    }
    value.update(overrides)
    return value


class MapPerformanceReportTests(unittest.TestCase):
    def test_summarizes_runs_and_keeps_transition_stops_separate(self):
        with tempfile.TemporaryDirectory() as temporary:
            paths = []
            for index, maximum in enumerate((14.996, 14.871, 22.418), 1):
                path = Path(temporary) / f"run-{index}.jsonl"
                rows = [
                    profile_row(wall_frame_ms_max=maximum),
                    profile_row(view="pl_de_cz", adm1_cache_phase="first-entry",
                                wall_frame_ms_max=maximum,
                                camera_restore_sync_ms=3000.0,
                                view_transition_sync_ms=3001.0,
                                transition_to_first_render_ms=3017.0,
                                transition_stalls_over_50_ms=0,
                                geometry_mesh_surfaces=544,
                                adm1_transition_diagnostics={
                                    "renderer_rebuild_ms": 125.0,
                                    "adm1_country_timings": {"PL": {
                                        "adm1_geometry_file_io_ms": 10.0,
                                        "adm1_geometry_decode_ms": 20.0,
                                        "adm1_geometry_build_ms": 30.0,
                                        "adm1_mesh_file_io_ms": 11.0,
                                        "adm1_mesh_decode_ms": 21.0,
                                    }},
                                },
                                adm1_pre_transition_diagnostics={
                                    "renderer_rebuild_ms": 5.0,
                                    "adm1_country_timings": {"PL": {
                                        "adm1_geometry_file_io_ms": 2.0,
                                    }},
                                }),
                    profile_row(view="pl_de_cz-cached-repeat", adm1_cache_phase="cached-repeat",
                                wall_frame_ms_max=maximum,
                                camera_restore_sync_ms=1.0,
                                view_transition_sync_ms=1.2,
                                transition_to_first_render_ms=17.2),
                ]
                path.write_text("\n".join(json.dumps(row) for row in rows) + "\n", encoding="utf-8")
                paths.append(path)

            report = summarize_profiles(paths)
            resolution = report["resolutions"]["1920x1080"]

            self.assertEqual(resolution["independent_runs"], 3)
            self.assertEqual(resolution["initial_geometry_mesh_surfaces_median"], 375)
            self.assertEqual(resolution["maximum_geometry_mesh_surfaces"], 544)
            self.assertEqual(resolution["stable_run_max_frame_ms_median"], 14.996)
            self.assertEqual(resolution["transition_stops_over_50_ms"], 3)
            self.assertEqual(resolution["transition_timings"][
                "lod_transition_sync_ms"]["median"], 0.2)
            self.assertEqual(resolution["transition_timings"][
                "first_frame_after_transition_ms"]["median"], 16.0)
            self.assertEqual(resolution["transition_timings"][
                "from_view_setup_sync_ms"]["median"], 0.5)
            self.assertEqual(resolution["pl_de_cz_entry_comparison"]["first-entry"][
                "camera_restore_sync_ms"]["median"], 3000.0)
            self.assertEqual(resolution["pl_de_cz_entry_comparison"][
                "first-entry"]["transition_stops_over_50_ms"], 3)
            self.assertEqual(resolution["pl_de_cz_entry_comparison"]["cached-repeat"][
                "camera_restore_sync_ms"]["median"], 1.0)
            self.assertEqual(resolution["transition_stage_timings"][
                "adm1_geometry_file_io_ms"]["median"], 12.0)
            self.assertFalse(resolution["smoothness_target_met"])
            self.assertEqual(resolution["startup_memory"]["startup_map_ready_ms"]["median"], 4100.0)
            self.assertEqual(resolution["startup_memory"]["godot_static_memory_mib"]["median"], 256.0)
            self.assertEqual(resolution["startup_memory"]["video_memory_peak_mib"]["median"], 64.0)
            markdown = render_markdown(report)
            self.assertIn("Powierzchnie geometrii", markdown)
            self.assertIn("Mediana zmiany LOD", markdown)
            self.assertIn("Start i pamięć", markdown)
            memory_table_header = next(line for line in markdown.splitlines()
                                       if line.startswith("| Rozdzielczość | Gotowość mapy |"))
            memory_table_separator = markdown.splitlines()[markdown.splitlines().index(
                memory_table_header) + 1]
            self.assertEqual(len(memory_table_header.strip("|").split("|")), 7)
            self.assertEqual(len(memory_table_separator.strip("|").split("|")), 7)
            report["historical_profile_summary"] = report
            self.assertIn("14.996 ms", render_markdown(report))

    def test_reads_investment_speed_matrix_and_checkpoint_continuation_from_logs(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "benchmark.log"
            lines = [
                "SAVE_STALL_BENCH runs=3 regions=16 projects=48 scale=SMALL cost_pln=50000000 "
                "duration_days=30 speed_level=2 speed_days_s=0.50 max_speed_level=4 max_speed_days_s=3.00"
            ]
            lines += [f"SAVE_STALL_RUN run={index} phase=checkpoint-32 continued_to_48=true"
                      for index in range(3)]
            lines += [f"SAVE_STALL_RUN run={index} phase=after-48 total_save_ms=10 reports=48 active=0"
                      for index in range(3)]
            path.write_text("\n".join(lines) + "\n", encoding="utf-8")

            result = summarize_investment_logs([path])[0]

            self.assertEqual(result["scale"], "SMALL")
            self.assertEqual(result["speed_days_per_second"], 0.5)
            self.assertEqual(result["max_speed_days_per_second"], 3.0)
            self.assertEqual(result["checkpoint_continuations_to_48"], 3)
            self.assertTrue(result["passed"])

    def test_does_not_claim_smoothness_when_transition_metrics_are_missing(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "historical.jsonl"
            historic = profile_row()
            for field in (
                "lod_transition_sync_ms",
                "camera_restore_sync_ms",
                "view_transition_sync_ms",
                "first_frame_after_transition_ms",
                "transition_to_first_render_ms",
                "transition_stalls_over_50_ms",
            ):
                historic.pop(field)
            path.write_text(json.dumps(historic) + "\n", encoding="utf-8")

            resolution = summarize_profiles([path])["resolutions"]["1920x1080"]

            self.assertFalse(resolution["transition_measurements_complete"])
            self.assertFalse(resolution["smoothness_target_met"])
            self.assertIn("n/a", render_markdown(summarize_profiles([path])))

    def test_does_not_claim_smoothness_with_a_stable_phase_stop(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "stable-stop.jsonl"
            path.write_text(json.dumps(profile_row(wall_frames_over_50_ms=1)) + "\n",
                            encoding="utf-8")

            resolution = summarize_profiles([path])["resolutions"]["1920x1080"]

            self.assertEqual(resolution["stable_stops_over_50_ms"], 1)
            self.assertFalse(resolution["smoothness_target_met"])

    def test_counts_total_transition_stop_when_components_are_under_50_ms(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "transition-stop.jsonl"
            path.write_text(json.dumps(profile_row(
                view_transition_sync_ms=30.0,
                first_frame_after_transition_ms=22.0,
                transition_to_first_render_ms=52.0,
            )) + "\n", encoding="utf-8")

            resolution = summarize_profiles([path])["resolutions"]["1920x1080"]

            self.assertEqual(resolution["transition_stops_over_50_ms"], 1)
            self.assertFalse(resolution["smoothness_target_met"])

    def test_rejects_warm_adm1_entries_mislabeled_as_first_entry(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "cache-phases.jsonl"
            cold = profile_row(
                view="pl_de_cz", adm1_cache_phase="first-entry",
                adm1_loaded_country_ids_before_transition=[],
                adm1_loaded_country_ids=["CZ", "DE", "PL"],
                adm1_transition_diagnostics={
                    "adm1_country_timings": {country: {} for country in ("CZ", "DE", "PL")}
                },
            )
            warm_rows = [profile_row(
                view="pl_de_cz-cached-repeat", adm1_cache_phase="first-entry",
                adm1_loaded_country_ids_before_transition=["CZ", "DE", "PL"],
                adm1_loaded_country_ids=["CZ", "DE", "PL"],
                adm1_transition_diagnostics={"adm1_country_timings": {}},
            ) for index in (2, 3)]
            path.write_text("\n".join(json.dumps(row) for row in [cold, *warm_rows]) + "\n",
                            encoding="utf-8")

            with self.assertRaisesRegex(ValueError, "inconsistent ADM1 cache phase"):
                summarize_profiles([path])

    def test_report_stage_conclusion_uses_the_largest_measured_stage(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "dominant-stage.jsonl"
            row = profile_row(
                view="pl_de_cz", adm1_cache_phase="first-entry",
                adm1_loaded_country_ids_before_transition=[],
                adm1_loaded_country_ids=["DE"],
                adm1_transition_diagnostics={
                    "renderer_rebuild_ms": 20.0,
                    "adm1_country_timings": {"DE": {"adm1_geometry_build_ms": 300.0}},
                },
            )
            path.write_text(json.dumps(row) + "\n", encoding="utf-8")

            markdown = render_markdown(summarize_profiles([path]))

            self.assertIn("`adm1_geometry_build_ms` (300.000 ms)", markdown)
            self.assertNotIn("koszt przebudowy renderera jako dominujący", markdown)


if __name__ == "__main__":
    unittest.main()
