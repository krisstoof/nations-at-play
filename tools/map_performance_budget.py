"""Compare repeated Godot map-profile runs against a main-branch baseline."""

from __future__ import annotations

import argparse
import json
import math
from decimal import Decimal, ROUND_HALF_UP
from pathlib import Path
from statistics import mean
from typing import Any


FPS_DROP_LIMIT = 0.05
FRAME_TIME_INCREASE_LIMIT = 0.05
STUTTER_THRESHOLD_MS = 50.0
PROFILE_COORDINATE_DIMENSIONS = frozenset((
    "camera_center_easting_m",
    "camera_center_northing_m",
    "from_camera_center_easting_m",
    "from_camera_center_northing_m",
))
PROFILE_CASE_DIMENSIONS = (
    "width",
    "height",
    "scenario",
    "suite",
    "zoom",
    "geometry_mode",
    "labels",
    "country_labels",
    "label_visuals",
    "game_time",
    "simulation_clock_speed",
    "comparison_panel_state",
    "duration_ms",
    "warmup_frames",
    "stabilization_frames",
    "render_server_sample_interval_frames",
    "vsync_mode",
    "render_driver",
    "view",
    "from_view",
    "map_mode",
    "relief",
    "relief_spacing_m",
    "camera_center_easting_m",
    "camera_center_northing_m",
    "from_camera_center_easting_m",
    "from_camera_center_northing_m",
    "layer_state",
)
STARTUP_TIMING_FIELDS = (
    "startup_scene_instantiate_ms",
    "startup_map_ready_ms",
    "startup_first_interactive_frame_ms",
    "startup_data_file_io_ms",
    "startup_json_parse_ms",
    "startup_mesh_buffer_decode_ms",
    "startup_scene_build_ms",
    "startup_map_renderer_build_ms",
    "startup_runtime_triangulation_ms",
)
PROFILE_DATA_IDENTITY_FIELDS = (
    "map_dataset_id",
    "map_geometry_sha256",
    "map_mesh_package_sha256",
    "map_context_package_sha256",
    "map_label_package_sha256",
)
PROFILE_ADM1_IDENTITY_FIELDS = (
    "map_adm1_index_sha256",
    "map_adm1_geometry_bundle_sha256",
    "map_adm1_mesh_bundle_sha256",
)


def validate_startup_timing_fields(row: dict[str, Any]) -> None:
    """Validate the optional staged cold-start metrics in a runtime profile row."""
    present = {field for field in STARTUP_TIMING_FIELDS if field in row}
    if not present:
        return
    missing = sorted(set(STARTUP_TIMING_FIELDS) - present)
    if missing:
        raise ValueError(f"Profile row is missing startup timing fields: {missing}")
    for field in STARTUP_TIMING_FIELDS:
        value = row[field]
        if not isinstance(value, (int, float)) or not math.isfinite(float(value)) or value < 0:
            raise ValueError(f"Profile field {field} must be finite and non-negative")


def validate_transition_timing_fields(row: dict[str, Any]) -> None:
    fields = ("view_transition_sync_ms", "lod_transition_sync_ms", "camera_restore_sync_ms",
              "first_frame_after_transition_ms", "transition_to_first_render_ms")
    for field in fields:
        if field not in row:
            continue
        value = row[field]
        if not isinstance(value, (int, float)) or not math.isfinite(float(value)) or value < 0:
            raise ValueError(f"Profile field {field} must be finite and non-negative")
    if "transition_stalls_over_50_ms" in row:
        value = row["transition_stalls_over_50_ms"]
        if not isinstance(value, int) or value < 0:
            raise ValueError("Profile transition_stalls_over_50_ms must be a non-negative integer")


def _profile_dataset_identity(row: dict[str, Any]) -> tuple[str, ...] | None:
    all_fields = PROFILE_DATA_IDENTITY_FIELDS + PROFILE_ADM1_IDENTITY_FIELDS
    present = {field for field in all_fields if field in row}
    if not present:
        return None
    missing = sorted(set(PROFILE_DATA_IDENTITY_FIELDS) - present)
    if missing:
        raise ValueError(f"Profile row is missing map package identity fields: {missing}")
    adm1_present = set(PROFILE_ADM1_IDENTITY_FIELDS) & present
    if adm1_present and len(adm1_present) != len(PROFILE_ADM1_IDENTITY_FIELDS):
        missing_adm1 = sorted(set(PROFILE_ADM1_IDENTITY_FIELDS) - present)
        raise ValueError(f"Profile row is missing ADM1 package identity fields: {missing_adm1}")
    identity_fields = PROFILE_DATA_IDENTITY_FIELDS + (
        PROFILE_ADM1_IDENTITY_FIELDS if adm1_present else ()
    )
    values = tuple(row[field] for field in identity_fields)
    if any(not isinstance(value, str) or not value for value in values):
        raise ValueError("Profile map package identity fields must be non-empty strings")
    return ("adm1-complete" if adm1_present else "historical-no-adm1", *values)


def _validate_comparable_datasets(
    baseline: list[dict[str, Any]], candidate: list[dict[str, Any]]
) -> list[str]:
    baseline_identities = {_profile_dataset_identity(row) for row in baseline}
    candidate_identities = {_profile_dataset_identity(row) for row in candidate}
    if len(baseline_identities) != 1 or len(candidate_identities) != 1:
        raise ValueError("Each profile must use one complete, consistent map data package identity")
    baseline_identity = next(iter(baseline_identities))
    candidate_identity = next(iter(candidate_identities))
    warnings: list[str] = []
    if baseline_identity is None and candidate_identity is None:
        warnings = ["Historical profiles have no map package identity; dataset comparability is unverified"]
    elif baseline_identity is None or candidate_identity is None:
        raise ValueError("Cannot compare identified and unidentified map data packages")
    elif baseline_identity[0] != candidate_identity[0]:
        if baseline_identity[1:6] != candidate_identity[1:6]:
            raise ValueError("Cannot compare profiles from different map data packages")
        warnings.append("One profile predates ADM1 resource hashes; ADM1 geometry and mesh identity is unverified")
    if (baseline_identity is not None and candidate_identity is not None
            and baseline_identity[0] == candidate_identity[0]
            and baseline_identity != candidate_identity):
        raise ValueError("Cannot compare profiles from different map data packages")
    for label, rows in (("baseline", baseline), ("candidate", candidate)):
        relief_pairs = ["relief" in row and "relief_spacing_m" in row for row in rows]
        if any(("relief" in row) != ("relief_spacing_m" in row) for row in rows):
            raise ValueError(f"{label} profile has an incomplete relief configuration")
        if any(relief_pairs) and not all(relief_pairs):
            raise ValueError(f"{label} profile mixes historical and configured relief states")
        if all("relief" not in row or "relief_spacing_m" not in row for row in rows):
            warnings.append(f"{label} historical profile has no relief configuration")
    return warnings


def _coordinate_millimeters(value: Any) -> int | None:
    if value is None:
        return None
    return int((Decimal(str(value)) * 1000).quantize(Decimal("1"), rounding=ROUND_HALF_UP))


def _group_dimension_value(name: str, value: Any) -> Any:
    if name in PROFILE_COORDINATE_DIMENSIONS:
        return _coordinate_millimeters(value)
    return value


def _display_dimension_value(name: str, value: Any) -> Any:
    if name in PROFILE_COORDINATE_DIMENSIONS and value is not None:
        return _coordinate_millimeters(value) / 1000.0
    return value


def load_profile_rows(path: str | Path) -> list[dict[str, Any]]:
    rows: list[dict[str, Any]] = []
    for line_number, line in enumerate(Path(path).read_text(encoding="utf-8-sig").splitlines(), 1):
        candidate = line.removeprefix("ADM0_PROFILE_RESULT ")
        try:
            value = json.loads(candidate)
        except json.JSONDecodeError:
            continue
        if isinstance(value, dict) and {"width", "height", "scenario", "mean_fps"} <= value.keys():
            validate_startup_timing_fields(value)
            validate_transition_timing_fields(value)
            rows.append(value)
    if not rows:
        raise ValueError(f"No Godot ADM0 profile rows found in {path}")
    return rows


def mean_action_ms(rows: list[dict[str, Any]], action_kind: str) -> float | None:
    values = [float(timing["mean_ms"])
              for row in rows
              if isinstance((timing := row.get("panel_action_timings", {}).get(action_kind)), dict)
              and "mean_ms" in timing]
    return mean(values) if values else None


def compare_profiles(
    baseline: list[dict[str, Any]],
    candidate: list[dict[str, Any]],
    *,
    fps_drop_limit: float = FPS_DROP_LIMIT,
    frame_time_increase_limit: float = FRAME_TIME_INCREASE_LIMIT,
) -> dict[str, Any]:
    comparability_warnings = _validate_comparable_datasets(baseline, candidate)
    relief_configuration_complete = all(
        "relief" in row and "relief_spacing_m" in row for row in (*baseline, *candidate)
    )

    def grouped(rows: list[dict[str, Any]]) -> dict[tuple[str, ...], list[dict[str, Any]]]:
        result: dict[tuple[str, ...], list[dict[str, Any]]] = {}
        for row in rows:
            dimensions = (PROFILE_CASE_DIMENSIONS if relief_configuration_complete else
                          tuple(dimension for dimension in PROFILE_CASE_DIMENSIONS
                                if dimension not in {"relief", "relief_spacing_m"}))
            key = tuple(json.dumps(_group_dimension_value(dimension, row.get(dimension)), sort_keys=True)
                        for dimension in dimensions)
            result.setdefault(key, []).append(row)
        return result

    base_groups = grouped(baseline)
    candidate_groups = grouped(candidate)
    if set(base_groups) != set(candidate_groups):
        missing = sorted(set(base_groups) - set(candidate_groups))
        unexpected = sorted(set(candidate_groups) - set(base_groups))
        raise ValueError(f"Profile scenarios/configurations differ. Missing {missing}, unexpected {unexpected}")

    summaries: list[dict[str, Any]] = []
    failures: list[str] = []
    transition_metrics = ("view_transition_sync_ms", "camera_restore_sync_ms",
                          "lod_transition_sync_ms", "first_frame_after_transition_ms",
                          "transition_to_first_render_ms")
    for key in sorted(base_groups):
        base = base_groups[key]
        current = candidate_groups[key]
        sample = base[0]
        width = int(sample["width"])
        height = int(sample["height"])
        scenario = str(sample["scenario"])
        dimensions = {name: _display_dimension_value(name, sample[name])
                      for name in PROFILE_CASE_DIMENSIONS if name in sample}
        if len(base) != len(current):
            raise ValueError(f"Repeat counts differ for {width}x{height} {scenario}")
        base_fps = mean(float(row["mean_fps"]) for row in base)
        current_fps = mean(float(row["mean_fps"]) for row in current)
        base_low = mean(float(row["one_percent_low_fps"]) for row in base)
        current_low = mean(float(row["one_percent_low_fps"]) for row in current)
        base_p95 = mean(float(row["wall_frame_ms_p95"]) for row in base)
        current_p95 = mean(float(row["wall_frame_ms_p95"]) for row in current)
        base_p99 = mean(float(row["wall_frame_ms_p99"]) for row in base)
        current_p99 = mean(float(row["wall_frame_ms_p99"]) for row in current)
        base_max = max(float(row["wall_frame_ms_max"]) for row in base)
        current_max = max(float(row["wall_frame_ms_max"]) for row in current)
        base_stutters = sum(int(row["wall_frames_over_50_ms"]) for row in base)
        current_stutters = sum(int(row["wall_frames_over_50_ms"]) for row in current)
        details = " ".join(f"{field}={value}" for field, value in dimensions.items()
                           if field not in {"width", "height", "scenario"})
        name = f"{width}x{height} {scenario}" + (f" {details}" if details else "")
        base_transition: dict[str, float] = {}
        current_transition: dict[str, float] = {}
        for field in transition_metrics:
            base_values = [float(row[field]) for row in base if field in row]
            current_values = [float(row[field]) for row in current if field in row]
            if base_values:
                base_transition[field] = mean(base_values)
            if current_values:
                current_transition[field] = mean(current_values)
            if base_values and len(current_values) != len(current):
                failures.append(f"{name} candidate is missing transition metric {field}")
            if base_values and current_values:
                metric_delta = (mean(current_values) / mean(base_values) - 1.0
                                if mean(base_values) > 0 else (math.inf if mean(current_values) > 0 else 0.0))
                if metric_delta > frame_time_increase_limit:
                    failures.append(f"{name} transition {field} grew by {metric_delta:.1%}, "
                                    f"over {frame_time_increase_limit:.0%}")
        transition_stalls = sum(max(
            int(row.get("transition_stalls_over_50_ms", 0)),
            int(any(float(row.get(field, 0.0)) > STUTTER_THRESHOLD_MS
                    for field in ("view_transition_sync_ms", "lod_transition_sync_ms",
                                  "camera_restore_sync_ms", "first_frame_after_transition_ms",
                                  "transition_to_first_render_ms")))
        ) for row in current)
        if transition_stalls:
            failures.append(f"{name} contains {transition_stalls} transition stop(s) over "
                            f"{STUTTER_THRESHOLD_MS:.0f} ms")
        fps_delta = (current_fps / base_fps) - 1.0 if base_fps > 0 else 0.0
        low_delta = (current_low / base_low) - 1.0 if base_low > 0 else 0.0
        p95_delta = (current_p95 / base_p95) - 1.0 if base_p95 > 0 else 0.0
        p99_delta = (current_p99 / base_p99) - 1.0 if base_p99 > 0 else 0.0
        max_delta = (current_max / base_max) - 1.0 if base_max > 0 else 0.0
        if fps_delta < -fps_drop_limit:
            failures.append(f"{name} mean FPS fell by {-fps_delta:.1%}, over {fps_drop_limit:.0%}")
        if low_delta < -fps_drop_limit:
            failures.append(f"{name} 1% low fell by {-low_delta:.1%}, over {fps_drop_limit:.0%}")
        if p95_delta > frame_time_increase_limit:
            failures.append(f"{name} P95 frame time grew by {p95_delta:.1%}, over {frame_time_increase_limit:.0%}")
        if p99_delta > frame_time_increase_limit:
            failures.append(f"{name} P99 frame time grew by {p99_delta:.1%}, over {frame_time_increase_limit:.0%}")
        if current_stutters > base_stutters:
            failures.append(f"{name} frames over {STUTTER_THRESHOLD_MS:.0f} ms increased from "
                            f"{base_stutters} to {current_stutters}")
        summaries.append({
            "width": width,
            "height": height,
            "scenario": scenario,
            "dimensions": dimensions,
            "repeats": len(base),
            "baseline_mean_fps": base_fps,
            "candidate_mean_fps": current_fps,
            "mean_fps_delta_pct": fps_delta * 100.0,
            "baseline_1_percent_low_fps": base_low,
            "candidate_1_percent_low_fps": current_low,
            "one_percent_low_delta_pct": low_delta * 100.0,
            "baseline_p95_ms": base_p95,
            "candidate_p95_ms": current_p95,
            "p95_delta_pct": p95_delta * 100.0,
            "baseline_p99_ms": base_p99,
            "candidate_p99_ms": current_p99,
            "p99_delta_pct": p99_delta * 100.0,
            "baseline_max_ms": base_max,
            "candidate_max_ms": current_max,
            "max_delta_pct": max_delta * 100.0,
            "baseline_frames_over_50_ms": base_stutters,
            "candidate_frames_over_50_ms": current_stutters,
            "baseline_transition_ms": base_transition,
            "candidate_transition_ms": current_transition,
            "candidate_transition_stops_over_50_ms": transition_stalls,
            "baseline_draw_calls_mean": mean(float(row["draw_calls_mean"]) for row in base),
            "candidate_draw_calls_mean": mean(float(row["draw_calls_mean"]) for row in current),
            "baseline_render_cpu_ms_mean": mean(float(row["render_cpu_ms_mean"]) for row in base),
            "candidate_render_cpu_ms_mean": mean(float(row["render_cpu_ms_mean"]) for row in current),
            "baseline_label_callback_ms_mean": mean(float(row["label_callback_ms_mean"]) for row in base),
            "candidate_label_callback_ms_mean": mean(float(row["label_callback_ms_mean"]) for row in current),
            "baseline_simulation_step_ms_mean": mean(float(row.get("simulation_step_mean_ms", 0.0))
                                                       for row in base),
            "candidate_simulation_step_ms_mean": mean(float(row.get("simulation_step_mean_ms", 0.0))
                                                        for row in current),
            "baseline_simulation_step_ms_max": max(float(row.get("simulation_step_max_ms", 0.0))
                                                     for row in base),
            "candidate_simulation_step_ms_max": max(float(row.get("simulation_step_max_ms", 0.0))
                                                      for row in current),
            "baseline_comparison_refresh_ms_mean": mean_action_ms(base, "comparison_open_refresh"),
            "candidate_comparison_refresh_ms_mean": mean_action_ms(current, "comparison_open_refresh"),
            "simulation_steps": sum(int(row["simulation_steps"]) for row in current),
        })
    if any(not any(field in row for field in transition_metrics) for row in baseline):
        comparability_warnings.append("Historical profile lacks transition-phase timings")
    return {"passed": not failures, "groups": summaries, "failures": failures,
            "comparability_warnings": sorted(set(comparability_warnings))}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("baseline", type=Path, help="main-branch ADM0_PROFILE_RESULT log")
    parser.add_argument("candidate", type=Path, help="candidate-branch ADM0_PROFILE_RESULT log")
    args = parser.parse_args()
    try:
        result = compare_profiles(load_profile_rows(args.baseline), load_profile_rows(args.candidate))
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print("Map performance budget: PASS" if result["passed"] else "Map performance budget: FAIL")
    for row in result["groups"]:
        details = " ".join(f"{field}={value}" for field, value in row["dimensions"].items()
                           if field not in {"width", "height", "scenario"})
        metrics = (
            f"FPS {row['baseline_mean_fps']:.1f} -> {row['candidate_mean_fps']:.1f} "
            f"({row['mean_fps_delta_pct']:+.1f}%), "
            f"1% low {row['baseline_1_percent_low_fps']:.1f} -> {row['candidate_1_percent_low_fps']:.1f}, "
            f"P95 {row['baseline_p95_ms']:.2f} -> {row['candidate_p95_ms']:.2f} ms, "
            f"P99 {row['baseline_p99_ms']:.2f} -> {row['candidate_p99_ms']:.2f} ms, "
            f"max {row['baseline_max_ms']:.2f} -> {row['candidate_max_ms']:.2f} ms, "
            f">50 ms {row['baseline_frames_over_50_ms']} -> {row['candidate_frames_over_50_ms']}"
        )
        metrics += (
            f", simulation step {row['baseline_simulation_step_ms_mean']:.3f} -> "
            f"{row['candidate_simulation_step_ms_mean']:.3f} ms mean, "
            f"{row['baseline_simulation_step_ms_max']:.3f} -> "
            f"{row['candidate_simulation_step_ms_max']:.3f} ms max"
        )
        for field in row["baseline_transition_ms"]:
            metrics += f", transition {field} {row['baseline_transition_ms'][field]:.2f} -> " \
                f"{row['candidate_transition_ms'].get(field, 0.0):.2f} ms"
        refresh_before = row["baseline_comparison_refresh_ms_mean"]
        refresh_after = row["candidate_comparison_refresh_ms_mean"]
        if refresh_before is not None or refresh_after is not None:
            metrics += f", comparison refresh {refresh_before or 0.0:.2f} -> {refresh_after or 0.0:.2f} ms"
        print(
            f"{row['width']}x{row['height']} {row['scenario']} "
            + (f"{details} " if details else "") + metrics
        )
    for failure in result["failures"]:
        print(f"FAIL: {failure}")
    for warning in result["comparability_warnings"]:
        print(f"COMPARABILITY: {warning}")
    return 0 if result["passed"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
