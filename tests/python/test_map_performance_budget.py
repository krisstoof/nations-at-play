import json
import tempfile
import unittest
from pathlib import Path

from tools.map_performance_budget import compare_profiles, load_profile_rows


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

    def test_loads_result_records_from_a_godot_console_log(self):
        with tempfile.TemporaryDirectory() as temporary:
            path = Path(temporary) / "profile.stdout"
            path.write_text("Godot Engine\nADM0_PROFILE_RESULT " + json.dumps(row()) + "\n")
            self.assertEqual(load_profile_rows(path), [row()])


if __name__ == "__main__":
    unittest.main()
