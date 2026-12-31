import json
import tempfile
import unittest
from pathlib import Path

from tools.map_performance_budget import (
    compare_profiles,
    load_profile_rows,
    validate_startup_timing_fields,
)


def row(**overrides):
    result = {
        "width": 1600,
        "height": 900,
        "scenario": "wheel",
        "mean_fps": 100.0,
        "one_percent_low_fps": 80.0,
        "wall_frame_ms_p95": 10.0,
        "wall_frame_ms_p99": 20.0,
        "wall_frame_ms_max": 40.0,
        "wall_frames_over_50_ms": 0,
        "draw_calls_mean": 100.0,
        "render_cpu_ms_mean": 1.0,
        "label_callback_ms_mean": 0.5,
        "simulation_steps": 60,
    }
    result.update(overrides)
    return result


class MapPerformanceBudgetTests(unittest.TestCase):
    def test_accepts_complete_startup_stage_timing_record(self):
        value = row(
            startup_scene_instantiate_ms=12.0,
            startup_map_ready_ms=4100.0,
            startup_first_interactive_frame_ms=7.0,
            startup_data_file_io_ms=290.0,
            startup_json_parse_ms=1230.0,
            startup_mesh_buffer_decode_ms=320.0,
            startup_scene_build_ms=1700.0,
            startup_map_renderer_build_ms=900.0,
            startup_runtime_triangulation_ms=0.0,
        )

        validate_startup_timing_fields(value)

    def test_rejects_negative_or_incomplete_startup_stage_timing_record(self):
        with self.assertRaisesRegex(ValueError, "missing startup timing fields"):
            validate_startup_timing_fields(row(startup_scene_instantiate_ms=12.0))

        fields = {
            "startup_scene_instantiate_ms": 12.0,
            "startup_map_ready_ms": 4100.0,
            "startup_first_interactive_frame_ms": 7.0,
            "startup_data_file_io_ms": 290.0,
            "startup_json_parse_ms": 1230.0,
            "startup_mesh_buffer_decode_ms": 320.0,
            "startup_scene_build_ms": 1700.0,
            "startup_map_renderer_build_ms": 900.0,
            "startup_runtime_triangulation_ms": 0.0,
        }
        with self.assertRaisesRegex(ValueError, "must be finite and non-negative"):
            validate_startup_timing_fields(row(**{**fields, "startup_json_parse_ms": -1.0}))

    def test_rejects_profiles_from_different_map_data_packages(self):
        identity = {
            "map_dataset_id": "map-v1",
            "map_geometry_sha256": "geometry-a",
            "map_mesh_package_sha256": "mesh-a",
            "map_context_package_sha256": "context-a",
            "map_label_package_sha256": "labels-a",
        }

        with self.assertRaisesRegex(ValueError, "different map data packages"):
            compare_profiles(
                [row(**identity)],
                [row(**{**identity, "map_mesh_package_sha256": "mesh-b"})],
            )

    def test_rejects_profiles_with_different_adm1_index_geometry_or_mesh(self):
        identity = {
            "map_dataset_id": "map-v1",
            "map_geometry_sha256": "geometry-a",
            "map_mesh_package_sha256": "mesh-a",
            "map_context_package_sha256": "context-a",
            "map_label_package_sha256": "labels-a",
            "map_adm1_index_sha256": "index-a",
            "map_adm1_geometry_bundle_sha256": "adm1-geometry-a",
            "map_adm1_mesh_bundle_sha256": "adm1-mesh-a",
        }
        for field in (
            "map_adm1_index_sha256",
            "map_adm1_geometry_bundle_sha256",
            "map_adm1_mesh_bundle_sha256",
        ):
            with self.subTest(field=field), self.assertRaisesRegex(
                ValueError, "different map data packages"
            ):
                compare_profiles([row(**identity)], [row(**{**identity, field: "different"})])

    def test_rejects_comparison_with_different_relief_state(self):
        with self.assertRaisesRegex(ValueError, "scenarios/configurations differ"):
            compare_profiles(
                [row(relief="on", relief_spacing_m=1000)],
                [row(relief="off", relief_spacing_m=0)],
            )

    def test_rejects_comparison_with_different_relief_spacing(self):
        with self.assertRaisesRegex(ValueError, "scenarios/configurations differ"):
            compare_profiles(
                [row(relief="on", relief_spacing_m=1000)],
                [row(relief="on", relief_spacing_m=2000)],
            )

    def test_historical_profiles_are_accepted_with_comparability_warning(self):
        result = compare_profiles([row()], [row()])
        self.assertTrue(result["passed"])
        self.assertTrue(any("no map package identity" in warning
                            for warning in result["comparability_warnings"]))

    def test_historical_relief_state_is_accepted_with_a_comparability_warning(self):
        result = compare_profiles([row()], [row(relief="on", relief_spacing_m=1000)])
        self.assertTrue(result["passed"])
        self.assertTrue(any("no relief configuration" in warning
                            for warning in result["comparability_warnings"]))

    def test_historical_adm1_hash_limitation_is_reported_when_common_identity_matches(self):
        legacy = {
            "map_dataset_id": "map-v1",
            "map_geometry_sha256": "geometry-a",
            "map_mesh_package_sha256": "mesh-a",
            "map_context_package_sha256": "context-a",
            "map_label_package_sha256": "labels-a",
        }
        current = {
            **legacy,
            "map_adm1_index_sha256": "index-a",
            "map_adm1_geometry_bundle_sha256": "adm1-geometry-a",
            "map_adm1_mesh_bundle_sha256": "adm1-mesh-a",
        }
        result = compare_profiles([row(**legacy)], [row(**current)])
        self.assertTrue(result["passed"])
        self.assertTrue(any("predates ADM1 resource hashes" in warning
                            for warning in result["comparability_warnings"]))

    def test_rejects_partially_recorded_relief_configuration(self):
        with self.assertRaisesRegex(ValueError, "incomplete relief configuration"):
            compare_profiles([row(relief="on")], [row(relief="on")])

    def test_rejects_camera_restore_regression_from_one_to_3500_ms(self):
        result = compare_profiles(
            [row(camera_restore_sync_ms=1.0, view_transition_sync_ms=1.2,
                 lod_transition_sync_ms=0.2, first_frame_after_transition_ms=16.0,
                 transition_to_first_render_ms=17.2, transition_stalls_over_50_ms=0)],
            [row(camera_restore_sync_ms=3500.0, view_transition_sync_ms=3500.2,
                 lod_transition_sync_ms=0.2, first_frame_after_transition_ms=16.0,
                 transition_to_first_render_ms=3516.2, transition_stalls_over_50_ms=0)],
        )
        self.assertFalse(result["passed"])
        self.assertTrue(any("transition camera_restore_sync_ms" in failure
                            for failure in result["failures"]))
        self.assertTrue(any("transition stop(s) over 50 ms" in failure
                            for failure in result["failures"]))

    def test_rejects_missing_transition_metrics_after_the_baseline_recorded_them(self):
        baseline = row(camera_restore_sync_ms=1.0, view_transition_sync_ms=1.2,
                       lod_transition_sync_ms=0.2, first_frame_after_transition_ms=16.0,
                       transition_to_first_render_ms=17.2)
        candidate = row()

        result = compare_profiles([baseline], [candidate])

        self.assertFalse(result["passed"])
        self.assertTrue(any("candidate is missing transition metric" in failure
                            for failure in result["failures"]))

    def test_counts_total_transition_over_50_ms_when_components_are_under_limit(self):
        candidate = row(view_transition_sync_ms=30.0, camera_restore_sync_ms=29.0,
                        lod_transition_sync_ms=1.0, first_frame_after_transition_ms=22.0,
                        transition_to_first_render_ms=52.0, transition_stalls_over_50_ms=0)

        result = compare_profiles([row()], [candidate])

        self.assertFalse(result["passed"])
        self.assertEqual(result["groups"][0]["candidate_transition_stops_over_50_ms"], 1)

    def test_m3_followup_route_covers_required_regions_and_ten_lod_round_trips(self):
        route_path = Path(__file__).parents[2] / "artifacts/pr-28-map-performance/map-route-m3-followup.json"
        manifest = json.loads(route_path.read_text(encoding="utf-8"))
        waypoints = manifest["waypoints"]
        by_id = {waypoint["id"]: waypoint for waypoint in waypoints}

        self.assertEqual(len(by_id), len(waypoints))
        for waypoint_id in (
            "europe", "poland", "pl_de_cz", "mierzeja_wislana", "polwysep_helski",
            "tatry", "sudety", "microstate_monaco", "no_adm1_iceland",
            "motion-pan-europe", "motion-zoom-poland", "map-mode-administrative",
            "map-mode-population", "map-mode-population-change", "map-mode-territorial-control",
        ):
            self.assertIn(waypoint_id, by_id)
        self.assertEqual(by_id["motion-pan-europe"]["scenario"], "pan")
        self.assertEqual(by_id["pl_de_cz"]["adm1_cache_phase"], "first-entry")
        self.assertEqual(by_id["pl_de_cz-cached-repeat"]["adm1_cache_phase"], "cached-repeat")
        self.assertEqual(by_id["pl_de_cz-cached-repeat"]["from_view"], waypoints[-2]["id"])
        self.assertEqual(by_id["motion-zoom-poland"]["scenario"], "zoom")
        self.assertEqual(
            {by_id[f"map-mode-{mode}"]["map_mode"] for mode in (
                "administrative", "population", "population-change", "territorial-control"
            )},
            {0, 1, 2, 3},
        )

        expected_cycles = (("lod01", 3.0, 4.5), ("lod12", 5.0, 9.0))
        for prefix, low_zoom, high_zoom in expected_cycles:
            for cycle in range(1, 6):
                low_id = f"{prefix}-{cycle:02d}-low"
                high_id = f"{prefix}-{cycle:02d}-high"
                self.assertEqual(by_id[low_id]["zoom"], low_zoom)
                self.assertEqual(by_id[high_id]["zoom"], high_zoom)
                self.assertEqual(by_id[high_id]["from_view"], low_id)
                previous_view = (
                    "pl_de_cz" if prefix == "lod01" else "tatry"
                ) if cycle == 1 else f"{prefix}-{cycle - 1:02d}-high"
                self.assertEqual(by_id[low_id]["from_view"], previous_view)
        settings = manifest["measurement_settings"]
        self.assertEqual(settings["widths_px"], [[1600, 900], [1920, 1080]])
        self.assertEqual(settings["repeats_per_view_and_width"], 3)

    def test_accepts_results_within_five_percent_and_no_extra_stutters(self):
        result = compare_profiles(
            [row(), row(mean_fps=101.0)],
            [row(mean_fps=96.0, wall_frame_ms_p95=10.4, wall_frame_ms_p99=20.8,
                 wall_frame_ms_max=41.5),
             row(mean_fps=97.0, wall_frame_ms_p95=10.4, wall_frame_ms_p99=20.8,
                 wall_frame_ms_max=41.5)],
        )
        self.assertTrue(result["passed"])

    def test_rejects_mean_fps_regression_over_five_percent(self):
        result = compare_profiles([row()], [row(mean_fps=94.9)])
        self.assertFalse(result["passed"])
        self.assertTrue(any("mean FPS" in item for item in result["failures"]))

    def test_rejects_one_percent_low_regression_over_five_percent(self):
        result = compare_profiles([row()], [row(one_percent_low_fps=75.9)])
        self.assertFalse(result["passed"])
        self.assertTrue(any("1% low" in item for item in result["failures"]))

    def test_rejects_p95_and_p99_regressions_over_five_percent(self):
        result = compare_profiles(
            [row()],
            [row(wall_frame_ms_p95=10.6, wall_frame_ms_p99=21.1)],
        )
        self.assertFalse(result["passed"])
        self.assertEqual(len(result["failures"]), 2)

    def test_rejects_additional_long_stutters_even_when_average_fps_is_healthy(self):
        result = compare_profiles([row()], [row(wall_frames_over_50_ms=1)])
        self.assertFalse(result["passed"])
        self.assertTrue(any("over 50 ms" in item for item in result["failures"]))

    def test_rejects_different_scenarios_or_repeat_counts(self):
        with self.assertRaisesRegex(ValueError, "scenarios/configurations differ"):
            compare_profiles([row()], [row(scenario="pan")])
        with self.assertRaisesRegex(ValueError, "Repeat counts differ"):
            compare_profiles([row(), row()], [row()])

    def test_keeps_open_and_closed_panel_profiles_in_separate_groups(self):
        baseline = [
            row(comparison_panel_state="closed"),
            row(comparison_panel_state="open", panel_action_timings={
                "comparison_open_refresh": {"mean_ms": 37.0},
            }),
        ]
        candidate = [
            row(comparison_panel_state="closed"),
            row(comparison_panel_state="open", mean_fps=94.0, panel_action_timings={
                "comparison_open_refresh": {"mean_ms": 2.0},
            }),
        ]

        result = compare_profiles(baseline, candidate)

        self.assertFalse(result["passed"])
        self.assertEqual(len(result["groups"]), 2)
        open_group = next(group for group in result["groups"]
                          if group["dimensions"]["comparison_panel_state"] == "open")
        self.assertAlmostEqual(open_group["mean_fps_delta_pct"], -6.0)
        self.assertEqual(open_group["baseline_comparison_refresh_ms_mean"], 37.0)
        self.assertEqual(open_group["candidate_comparison_refresh_ms_mean"], 2.0)
        self.assertTrue(any("comparison_panel_state=open" in failure
                            for failure in result["failures"]))

    def test_keeps_clock_and_measurement_settings_in_separate_groups(self):
        baseline = [
            row(simulation_clock_speed=1, duration_ms=8500, warmup_frames=180,
                stabilization_frames=60, render_server_sample_interval_frames=10,
                vsync_mode=1, render_driver="vulkan", view="poland", from_view="europe"),
            row(simulation_clock_speed=4, duration_ms=8500, warmup_frames=180,
                stabilization_frames=60, render_server_sample_interval_frames=10,
                vsync_mode=1, render_driver="vulkan", view="poland", from_view="europe"),
        ]
        candidate = [dict(item) for item in baseline]

        result = compare_profiles(baseline, candidate)

        self.assertTrue(result["passed"])
        self.assertEqual(len(result["groups"]), 2)
        speeds = {group["dimensions"]["simulation_clock_speed"] for group in result["groups"]}
        self.assertEqual(speeds, {1, 4})

    def test_rejects_profiles_with_different_clock_or_route_settings(self):
        baseline = row(simulation_clock_speed=4, duration_ms=8500,
                       view="zalew_wislany", from_view="poland",
                       camera_center_easting_m=4920000.0,
                       camera_center_northing_m=3510000.0)
        candidate = row(simulation_clock_speed=4, duration_ms=8500,
                        view="zalew_wislany", from_view="poland",
                        camera_center_easting_m=4920001.0,
                        camera_center_northing_m=3510000.0)

        with self.assertRaisesRegex(ValueError, "scenarios/configurations differ"):
            compare_profiles([baseline], [candidate])

    def test_groups_epsg3035_camera_centers_to_nearest_millimeter(self):
        baseline = row(camera_center_easting_m=4920724.014,
                       camera_center_northing_m=3509947.267,
                       from_camera_center_easting_m=4954152.969,
                       from_camera_center_northing_m=3251010.988)
        replay = row(camera_center_easting_m=4920724.0144,
                     camera_center_northing_m=3509947.2674,
                     from_camera_center_easting_m=4954152.9694,
                     from_camera_center_northing_m=3251010.9884)

        result = compare_profiles([baseline], [replay])

        self.assertTrue(result["passed"])
        self.assertEqual(len(result["groups"]), 1)
        self.assertEqual(result["groups"][0]["dimensions"]["camera_center_easting_m"], 4920724.014)
        with self.assertRaisesRegex(ValueError, "scenarios/configurations differ"):
            compare_profiles([baseline], [row(**{
                **replay,
                "from_camera_center_northing_m": 3251010.989,
            })])

    def test_compares_baseline_with_actual_replayed_route_record(self):
        repo_root = Path(__file__).resolve().parents[2]
        baseline_path = repo_root / "artifacts/pr-28-map-performance/map-route-baseline.jsonl"
        replay_path = repo_root / "artifacts/pr-28-map-performance/map-route-cold-cache-1920.jsonl"
        baseline_rows = load_profile_rows(baseline_path)
        replay_rows = load_profile_rows(replay_path)
        baseline = next(item for item in baseline_rows
                        if item["view"] == "poland" and item["width"] == 1920
                        and item["height"] == 1080 and item["repeat"] == 1)
        replay = next(item for item in replay_rows if item["view"] == "poland")

        self.assertIn("from_camera_center_easting_m", replay)
        self.assertIn("from_camera_center_northing_m", replay)
        result = compare_profiles([baseline], [replay])

        self.assertTrue(result["passed"], result["failures"])
        self.assertEqual(len(result["groups"]), 1)

    def test_loads_result_records_from_a_godot_console_log(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "profile.stdout"
            path.write_text("Godot Engine\nADM0_PROFILE_RESULT " + json.dumps(row()) + "\n")
            self.assertEqual(load_profile_rows(path), [row()])


if __name__ == "__main__":
    unittest.main()
