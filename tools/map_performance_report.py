"""Recalculate the issue #28 map benchmark report from preserved JSONL runs."""

from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from statistics import mean, median
from typing import Any

try:
    from tools.map_performance_budget import load_profile_rows
except ModuleNotFoundError:
    from map_performance_budget import load_profile_rows


def _stats(values: list[float]) -> dict[str, float | int | None]:
    if not values:
        return {"count": 0, "min": None, "median": None, "mean": None, "max": None}
    return {"count": len(values), "min": min(values), "median": median(values),
            "mean": mean(values), "max": max(values)}


def _format_ms(value: float | int | None) -> str:
    return "n/a" if value is None else f"{value:.3f} ms"


def _format_mib(value: float | int | None) -> str:
    return "n/a" if value is None else f"{value:.1f} MiB"


def _transition_stop_count(row: dict[str, Any]) -> int:
    recorded = int(row.get("transition_stalls_over_50_ms", 0))
    measured = int(any(float(row.get(field, 0.0)) > 50.0
                       for field in ("view_transition_sync_ms", "lod_transition_sync_ms",
                                     "camera_restore_sync_ms", "first_frame_after_transition_ms",
                                     "transition_to_first_render_ms")))
    return max(recorded, measured)


def _adm1_stage_values(rows: list[dict[str, Any]]) -> dict[str, list[float]]:
    stages: dict[str, list[float]] = {}
    for row in rows:
        row_stages: dict[str, float] = {}
        for diagnostics_name in ("adm1_pre_transition_diagnostics", "adm1_transition_diagnostics"):
            transition = row.get(diagnostics_name, {})
            if not isinstance(transition, dict):
                continue
            by_country = transition.get("adm1_country_timings", {})
            if isinstance(by_country, dict):
                for country in by_country.values():
                    if not isinstance(country, dict):
                        continue
                    for field in ("adm1_geometry_file_io_ms", "adm1_geometry_decode_ms",
                                  "adm1_geometry_build_ms", "adm1_mesh_file_io_ms",
                                  "adm1_mesh_decode_ms", "adm1_mesh_json_parse_ms",
                                  "adm1_mesh_buffer_decode_ms", "adm1_mesh_validation_ms"):
                        if field in country:
                            row_stages[field] = row_stages.get(field, 0.0) + float(country[field])
            if not by_country:
                for field in ("adm1_geometry_file_io_ms", "adm1_geometry_decode_ms",
                              "adm1_geometry_build_ms", "adm1_mesh_file_io_ms",
                              "adm1_mesh_decode_ms", "adm1_mesh_json_parse_ms",
                              "adm1_mesh_buffer_decode_ms", "adm1_mesh_validation_ms"):
                    value = float(transition.get(field, 0.0))
                    if value:
                        row_stages[field] = row_stages.get(field, 0.0) + value
            renderer_rebuild_ms = float(transition.get("renderer_rebuild_ms", 0.0))
            if renderer_rebuild_ms > 0.0:
                row_stages["renderer_rebuild_ms"] = row_stages.get("renderer_rebuild_ms", 0.0) \
                    + renderer_rebuild_ms
        for field, value in row_stages.items():
            stages.setdefault(field, []).append(value)
    return stages


def _observed_adm1_cache_phase(row: dict[str, Any]) -> str | None:
    before_field = "adm1_loaded_country_ids_before_transition"
    after_field = "adm1_loaded_country_ids"
    if before_field not in row or after_field not in row:
        return None
    before_values = row[before_field]
    after_values = row[after_field]
    if not isinstance(before_values, list) or not isinstance(after_values, list):
        raise ValueError("ADM1 cache state must contain country ID lists")
    before = {str(country_id) for country_id in before_values}
    after = {str(country_id) for country_id in after_values}
    if not before and after:
        return "first-entry"
    if before and after and not (after - before):
        return "cached-repeat"
    if before and after - before:
        return "partial-entry"
    return "unmarked"


def _stats_mib(values: list[int | float]) -> dict[str, float | int | None]:
    return _stats([float(value) / (1024.0 * 1024.0) for value in values])


def _per_run_memory_max(runs: list[tuple[Path, list[dict[str, Any]]]], field: str) -> list[int]:
    values = []
    for _, run_rows in runs:
        present = [int(row[field]) for row in run_rows if field in row]
        if present:
            values.append(max(present))
    return values


def summarize_profiles(paths: list[str | Path]) -> dict[str, Any]:
    rows_by_file = [(Path(path), load_profile_rows(path)) for path in paths]
    for path, rows in rows_by_file:
        for row_index, row in enumerate(rows, start=1):
            observed_phase = _observed_adm1_cache_phase(row)
            recorded_phase = str(row.get("adm1_cache_phase", "unmarked"))
            if observed_phase is not None and recorded_phase != observed_phase:
                raise ValueError(
                    f"inconsistent ADM1 cache phase in {path.name} row {row_index}: "
                    f"recorded {recorded_phase!r}, observed {observed_phase!r}"
                )
    by_resolution: dict[str, list[tuple[Path, list[dict[str, Any]]]]] = {}
    for path, rows in rows_by_file:
        for resolution in sorted({(int(row["width"]), int(row["height"])) for row in rows}):
            key = f"{resolution[0]}x{resolution[1]}"
            selected = [row for row in rows
                        if int(row["width"]) == resolution[0] and int(row["height"]) == resolution[1]]
            by_resolution.setdefault(key, []).append((path, selected))

    resolutions: dict[str, Any] = {}
    for key, runs in sorted(by_resolution.items()):
        all_rows = [row for _, run_rows in runs for row in run_rows]
        first_rows = [run_rows[0] for _, run_rows in runs if run_rows]
        run_maxima = [max(float(row["wall_frame_ms_max"]) for row in run_rows)
                      for _, run_rows in runs if run_rows]
        stable_fps = [float(row["mean_fps"]) for row in all_rows]
        stable_stops = sum(int(row.get("wall_frames_over_50_ms", 0)) for row in all_rows)
        transition_stops = sum(_transition_stop_count(row) for row in all_rows)
        transition_fields = ("view_transition_sync_ms", "lod_transition_sync_ms",
                             "camera_restore_sync_ms", "first_frame_after_transition_ms",
                             "transition_to_first_render_ms")
        transition_measurements_complete = bool(all_rows) and all(
            all(field in row for field in transition_fields) for row in all_rows
        )
        surfaces = [int(row["geometry_mesh_surfaces"]) for row in all_rows
                    if "geometry_mesh_surfaces" in row]
        startup_fields = ("startup_map_ready_ms", "startup_first_interactive_frame_ms",
                          "startup_scene_instantiate_ms")
        startup_memory = {
            field: _stats([float(row[field]) for row in first_rows if field in row])
            for field in startup_fields
        }
        startup_memory.update({
            "startup_static_memory_peak_mib": _stats_mib([
                int(row["startup_static_memory_peak_bytes"])
                for row in first_rows if "startup_static_memory_peak_bytes" in row
            ]),
            "godot_static_memory_mib": _stats_mib([
                int(row["godot_static_memory_bytes"])
                for row in all_rows if "godot_static_memory_bytes" in row
            ]),
            "godot_static_memory_peak_mib": _stats_mib(
                _per_run_memory_max(runs, "godot_static_memory_peak_bytes")),
            "video_memory_peak_mib": _stats_mib(
                _per_run_memory_max(runs, "video_memory_bytes")),
        })
        entries: dict[str, Any] = {}
        for phase in ("first-entry", "cached-repeat"):
            phase_rows = [row for row in all_rows
                          if row.get("view") in ("pl_de_cz", "pl_de_cz-cached-repeat")
                          and row.get("adm1_cache_phase") == phase]
            if phase_rows:
                entries[phase] = {
                    "rows": len(phase_rows),
                    "from_views": sorted({str(row.get("from_view", "")) for row in phase_rows}),
                    "camera_restore_sync_ms": _stats([float(row["camera_restore_sync_ms"])
                        for row in phase_rows if "camera_restore_sync_ms" in row]),
                    "view_transition_sync_ms": _stats([float(row["view_transition_sync_ms"])
                        for row in phase_rows if "view_transition_sync_ms" in row]),
                    "first_frame_after_transition_ms": _stats([float(row["first_frame_after_transition_ms"])
                        for row in phase_rows if "first_frame_after_transition_ms" in row]),
                    "transition_to_first_render_ms": _stats([float(row["transition_to_first_render_ms"])
                        for row in phase_rows if "transition_to_first_render_ms" in row]),
                    "lod_transition_sync_ms": _stats([float(row["lod_transition_sync_ms"])
                        for row in phase_rows if "lod_transition_sync_ms" in row]),
                    "transition_stops_over_50_ms": sum(_transition_stop_count(row)
                        for row in phase_rows),
                    "adm1_stage_timings": {field: _stats(values)
                        for field, values in _adm1_stage_values(phase_rows).items()},
                }
        resolutions[key] = {
            "independent_runs": len(runs),
            "rows": len(all_rows),
            "run_files": [path.name for path, _ in runs],
            "initial_geometry_mesh_surfaces_median": median(
                [int(row["geometry_mesh_surfaces"]) for row in first_rows
                 if "geometry_mesh_surfaces" in row]
            ) if any("geometry_mesh_surfaces" in row for row in first_rows) else None,
            "maximum_geometry_mesh_surfaces": max(surfaces) if surfaces else None,
            "stable_mean_fps": _stats(stable_fps),
            "stable_p95_ms": _stats([float(row["wall_frame_ms_p95"]) for row in all_rows
                                      if "wall_frame_ms_p95" in row]),
            "stable_p99_ms": _stats([float(row["wall_frame_ms_p99"]) for row in all_rows
                                      if "wall_frame_ms_p99" in row]),
            "stable_frame_max_ms_median_per_row": median(
                [float(row["wall_frame_ms_max"]) for row in all_rows]
            ) if all_rows else None,
            "stable_run_max_frame_ms_median": median(run_maxima) if run_maxima else None,
            "stable_stops_over_50_ms": stable_stops,
            "transition_stops_over_50_ms": transition_stops,
            "transition_timings": {field: _stats([float(row[field]) for row in all_rows
                if field in row]) for field in (*transition_fields, "from_view_setup_sync_ms")},
            "transition_stage_timings": {field: _stats(values)
                for field, values in _adm1_stage_values(all_rows).items()},
            "startup_memory": startup_memory,
            "pl_de_cz_entry_comparison": entries,
            "transition_measurements_complete": transition_measurements_complete,
            "smoothness_target_met": median(stable_fps) >= 60.0 and stable_stops == 0
                and transition_stops == 0 and transition_measurements_complete,
        }

    return {"schema_version": 1,
            "source_files": [path.name for path, _ in rows_by_file],
            "resolutions": resolutions,
            "interpretation": {
                "stable_measurement": "wall-frame metrics after the 60-frame transition stabilization window",
                "transition_measurement": "synchronous view/LOD/camera change through the first post-draw frame",
                "stop_threshold_ms": 50.0,
                "target_rule": "60 FPS is met only when stable FPS is at least 60, both measurement phases are complete, and no stop exceeds 50 ms in either phase",
            }}


def summarize_investment_logs(paths: list[str | Path]) -> list[dict[str, Any]]:
    summaries = []
    header_pattern = re.compile(
        r"SAVE_STALL_BENCH .*?runs=(\d+).*?scale=(SMALL|LARGE).*?cost_pln=(\d+)"
        r".*?duration_days=(\d+).*?speed_level=(\d+).*?speed_days_s=([\d.]+)"
        r".*?max_speed_level=(\d+).*?max_speed_days_s=([\d.]+)"
    )
    after48_pattern = re.compile(r"phase=after-48 .*?reports=(\d+).*?active=(\d+)")
    for path_value in paths:
        path = Path(path_value)
        content = path.read_text(encoding="utf-8-sig", errors="replace")
        header_match = header_pattern.search(content)
        if not header_match:
            raise ValueError(f"Investment benchmark log has no configuration header: {path}")
        checkpoint_lines = re.findall(r"phase=checkpoint-32 .*?continued_to_48=(true|false)", content)
        after48_rows = [(int(reports), int(active)) for reports, active in after48_pattern.findall(content)]
        expected_runs = int(header_match.group(1))
        clean = "FAIL:" not in content and "ERROR:" not in content
        continuation_passes = sum(value == "true" for value in checkpoint_lines)
        final_passes = sum(reports == 48 and active == 0 for reports, active in after48_rows)
        summaries.append({
            "log": path.name,
            "scale": header_match.group(2),
            "cost_pln": int(header_match.group(3)),
            "duration_days": int(header_match.group(4)),
            "speed_level": int(header_match.group(5)),
            "speed_days_per_second": float(header_match.group(6)),
            "max_speed_level": int(header_match.group(7)),
            "max_speed_days_per_second": float(header_match.group(8)),
            "expected_runs": expected_runs,
            "checkpoint_continuations_to_48": continuation_passes,
            "final_48_report_runs": final_passes,
            "contains_user_url_drive_path_error": "user://C:" in content,
            "passed": clean and len(checkpoint_lines) == expected_runs
                and continuation_passes == expected_runs and final_passes == expected_runs,
        })
    return summaries


def render_markdown(report: dict[str, Any]) -> str:
    lines = [
        "# Pomiar wydajności mapy — zadanie #28",
        "",
        "Raport wygenerowany automatycznie przez `tools/map_performance_report.py` z surowych plików JSONL wskazanych w sekcji źródeł. Statystyki stabilnych klatek i przejść są liczone osobno.",
        "",
        "## Wyniki według rozdzielczości",
        "",
        "| Rozdzielczość | Przebiegi | Wiersze | Powierzchnie początkowe | Maks. powierzchnie | Mediana FPS stabilnego | Mediana P95 klatki | Mediana P99 klatki | Mediana maks. klatki na przebieg | Zatrzymania stabilne >50 ms | Zatrzymania przejść >50 ms | Cel 60 FPS |",
        "|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|",
    ]
    for resolution, item in sorted(report["resolutions"].items()):
        fps = item["stable_mean_fps"]["median"]
        p95 = item["stable_p95_ms"]["median"]
        p99 = item["stable_p99_ms"]["median"]
        run_max = item["stable_run_max_frame_ms_median"]
        lines.append(
            f"| {resolution} | {item['independent_runs']} | {item['rows']} | "
            f"{item['initial_geometry_mesh_surfaces_median']} | {item['maximum_geometry_mesh_surfaces']} | "
            f"{fps:.3f} | {_format_ms(p95)} | {_format_ms(p99)} | {_format_ms(run_max)} | "
            f"{item['stable_stops_over_50_ms']} | "
            f"{item['transition_stops_over_50_ms']} | {'PASS' if item['smoothness_target_met'] else 'FAIL'} |"
        )
    lines += ["", "## Start i pamięć", "",
              "Czasy startu są liczone raz na surowy plik. Pamięć Godota oznacza pamięć statyczną silnika; VRAM to wartość raportowana przez renderer. Wartości szczytowe są liczone osobno dla każdego przebiegu.", "",
              "| Rozdzielczość | Gotowość mapy | Pierwsza klatka interaktywna | Szczyt pamięci Godota przy starcie | Pamięć statyczna Godota, mediana | Szczyt pamięci Godota | Szczyt VRAM |", "|---|---:|---:|---:|---:|---:|---:|"]
    for resolution, item in sorted(report["resolutions"].items()):
        memory = item["startup_memory"]
        lines.append(f"| {resolution} | "
                     f"{_format_ms(memory['startup_map_ready_ms']['median'])} | "
                     f"{_format_ms(memory['startup_first_interactive_frame_ms']['median'])} | "
                     f"{_format_mib(memory['startup_static_memory_peak_mib']['median'])} | "
                     f"{_format_mib(memory['godot_static_memory_mib']['median'])} | "
                     f"{_format_mib(memory['godot_static_memory_peak_mib']['median'])} | "
                     f"{_format_mib(memory['video_memory_peak_mib']['median'])} |")
    historical = report.get("historical_profile_summary")
    if historical:
        lines += ["", "## Wyniki stabilne historycznego przebiegu M3", "",
                  "Te surowe pomiary poprzedzają instrumentację przejść. Zatrzymań podczas przejść w nich nie mierzono, więc same nie potwierdzają celu płynności.", "",
                  "| Rozdzielczość | Przebiegi | Wiersze | Powierzchnie początkowe | Maks. powierzchnie | Mediana maks. klatki na przebieg | Zatrzymania stabilne >50 ms | Przejścia zmierzone |", "|---|---:|---:|---:|---:|---:|---:|---|"]
        for resolution, item in sorted(historical["resolutions"].items()):
            run_max = item["stable_run_max_frame_ms_median"]
            lines.append(f"| {resolution} | {item['independent_runs']} | {item['rows']} | "
                         f"{item['initial_geometry_mesh_surfaces_median']} | "
                         f"{item['maximum_geometry_mesh_surfaces']} | "
                         f"{_format_ms(run_max)} | {item['stable_stops_over_50_ms']} | "
                         f"{'tak' if item['transition_measurements_complete'] else 'nie'} |")
        if any(not item["transition_measurements_complete"] for item in historical["resolutions"].values()):
            lines += ["", "W historycznych wejściach brakuje pełnego pomiaru przejść; nie są one dowodem spełnienia celu płynności."]
        lines += ["", "Źródła tej sekcji są wymienione w polu `historical_source_files` podsumowania JSON."]
    lines += ["", "Powierzchnie geometrii: wartość początkowa opisuje pierwszy pomiar trasy; maksimum pochodzi z dowolnego wiersza przebiegu. Mediana maksymalnej klatki na przebieg jest medianą z maksimów obliczonych oddzielnie dla każdego surowego pliku.", "",
              "## Przejście i stabilizacja", "",
              "Przejście obejmuje synchroniczną zmianę widoku, LOD i przywrócenie kamery, a następnie oczekiwanie do pierwszej wyrenderowanej klatki. Pomiar stabilny zaczyna się po 60 klatkach stabilizacji. Zatrzymania przejścia nie są ukrywane w metrykach stabilnych.", "",
              "| Rozdzielczość | Mediana przygotowania widoku źródłowego | Mediana zmiany widoku | Mediana zmiany LOD | Mediana przywrócenia kamery | Mediana pierwszej klatki | Mediana do pierwszego renderu | Maks. do pierwszego renderu | Zatrzymania >50 ms |", "|---|---:|---:|---:|---:|---:|---:|---:|---:|"]
    for resolution, item in sorted(report["resolutions"].items()):
        timings = item["transition_timings"]
        lines.append(f"| {resolution} | {_format_ms(timings['from_view_setup_sync_ms']['median'])} | "
                     f"{_format_ms(timings['view_transition_sync_ms']['median'])} | "
                     f"{_format_ms(timings['lod_transition_sync_ms']['median'])} | "
                     f"{_format_ms(timings['camera_restore_sync_ms']['median'])} | "
                     f"{_format_ms(timings['first_frame_after_transition_ms']['median'])} | "
                     f"{_format_ms(timings['transition_to_first_render_ms']['median'])} | "
                     f"{_format_ms(timings['transition_to_first_render_ms']['max'])} | "
                     f"{item['transition_stops_over_50_ms']} |")
    lines += ["", "### Pierwsze i ponowne wejście do PL–DE–CZ", "",
              "| Rozdzielczość | Faza ADM1 | Widok źródłowy | Próbki | Mediana camera restore | Maks. camera restore | Mediana pierwszej klatki | Mediana do pierwszego renderu | Zatrzymania >50 ms |", "|---|---|---|---:|---:|---:|---:|---:|---:|"]
    for resolution, item in sorted(report["resolutions"].items()):
        for phase, values in item["pl_de_cz_entry_comparison"].items():
            camera = values["camera_restore_sync_ms"]
            render = values["transition_to_first_render_ms"]
            first = values["first_frame_after_transition_ms"]
            lines.append(f"| {resolution} | {phase} | {', '.join(values['from_views'])} | {values['rows']} | "
                         f"{_format_ms(camera['median'])} | {_format_ms(camera['max'])} | "
                         f"{_format_ms(first['median'])} | "
                         f"{_format_ms(render['median'])} | {values['transition_stops_over_50_ms']} |")
    lines += ["", "### Etapy ADM1 podczas przygotowania widoku źródłowego i przejść", "",
              "| Rozdzielczość | Etap | Próbki | Mediana | Maksimum |", "|---|---|---:|---:|"]
    for resolution, item in sorted(report["resolutions"].items()):
        for stage, values in sorted(item["transition_stage_timings"].items()):
            lines.append(f"| {resolution} | `{stage}` | {values['count']} | {values['median']:.3f} ms | {values['max']:.3f} ms |")
    if report.get("investment_benchmarks"):
        lines += ["", "## Benchmark inwestycji", "",
                  "| Skala | Koszt | Czas kontraktu | Poziom kampanii | Tempo kampanii | Maks. poziom | Maks. tempo | Przebiegi 32→48 | Wynik |", "|---|---:|---:|---:|---:|---:|---:|---:|---|"]
        for item in report["investment_benchmarks"]:
            lines.append(f"| {item['scale']} | {item['cost_pln']:,} PLN | {item['duration_days']} dni | "
                         f"{item['speed_level']} | {item['speed_days_per_second']:.2f} dnia/s | "
                         f"{item['max_speed_level']} | {item['max_speed_days_per_second']:.2f} dnia/s | "
                         f"{item['checkpoint_continuations_to_48']}/{item['expected_runs']} | "
                         f"{'PASS' if item['passed'] else 'FAIL'} |")
        passed_logs = sum(bool(item["passed"]) for item in report["investment_benchmarks"])
        bad_user_paths = [item["log"] for item in report["investment_benchmarks"]
                          if item["contains_user_url_drive_path_error"]]
        lines += ["", f"Zaliczone konfiguracje inwestycji: {passed_logs}/{len(report['investment_benchmarks'])}."]
        if bad_user_paths:
            lines.append("Błąd `user://C:` występuje w logach: " + ", ".join(bad_user_paths) + ".")
        else:
            lines.append("W przekazanych logach nie znaleziono tekstu błędu `user://C:`.")
    lines += ["", "## Diagnoza i decyzja o #207", "",
              "Profil zapisuje osobno odczyt indeksu/geometrii ADM1, dekodowanie JSON i buforów siatek, budowę geometrii, przebudowę renderera, przygotowanie widoku źródłowego, synchroniczne przejście, LOD, kamerę i pierwszą wyrenderowaną klatkę.", "",
              "| Rozdzielczość | Renderer rebuild, pierwsze wejście | Geometria ADM1: odczyt / dekodowanie / budowa | Siatki ADM1: odczyt / dekodowanie | Pierwsze camera restore | Powtórne camera restore |", "|---|---:|---:|---:|---:|---:|"]
    for resolution, item in sorted(report["resolutions"].items()):
        entries = item["pl_de_cz_entry_comparison"]
        first = entries.get("first-entry", {})
        cached = entries.get("cached-repeat", {})
        stages = first.get("adm1_stage_timings", {})
        def stage_median(field: str) -> float | None:
            return stages.get(field, {}).get("median")
        first_camera = first.get("camera_restore_sync_ms", {}).get("median")
        cached_camera = cached.get("camera_restore_sync_ms", {}).get("median")
        lines.append(f"| {resolution} | {_format_ms(stage_median('renderer_rebuild_ms'))} | "
                     f"{_format_ms(stage_median('adm1_geometry_file_io_ms'))} / "
                     f"{_format_ms(stage_median('adm1_geometry_decode_ms'))} / "
                     f"{_format_ms(stage_median('adm1_geometry_build_ms'))} | "
                     f"{_format_ms(stage_median('adm1_mesh_file_io_ms'))} / "
                     f"{_format_ms(stage_median('adm1_mesh_decode_ms'))} | "
                     f"{_format_ms(first_camera)} | {_format_ms(cached_camera)} |")
    measured_stops = sum(item["transition_stops_over_50_ms"]
                         for item in report["resolutions"].values())
    measured_entry_stages = [
        (stage, stats["median"])
        for item in report["resolutions"].values()
        for stage, stats in item["pl_de_cz_entry_comparison"].get("first-entry", {}).get(
            "adm1_stage_timings", {}).items()
        if stats["median"] is not None
    ]
    if measured_entry_stages:
        dominant_stage, dominant_median = max(measured_entry_stages, key=lambda value: value[1])
        stage_conclusion = (f"Najwyższa mediana zmierzonego etapu pierwszego wejścia to "
                            f"`{dominant_stage}` ({dominant_median:.3f} ms).")
    else:
        stage_conclusion = "Brak danych etapowych dla pierwszego wejścia, więc nie można wskazać dominującego etapu."
    if measured_stops:
        decision = (f"Dane zawierają {measured_stops} zatrzymań przejścia ponad 50 ms; "
                    "#207 pozostaje uzasadnionym oddzielnym zadaniem diagnostyczno-optymalizacyjnym.")
    elif report["resolutions"] and all(
            item["transition_measurements_complete"] for item in report["resolutions"].values()):
        decision = "W tych kompletnych przebiegach nie zarejestrowano zatrzymań przejścia ponad 50 ms; dane nie wskazują tu regresji opisanej w #207."
    else:
        decision = "Pomiary przejść są niekompletne, więc te dane nie rozstrzygają potrzeby prac z #207."
    lines += ["", "Wynik pierwszego wejścia i powtórnego wejścia wynika z załadowanych identyfikatorów ADM1 przed i po przejściu; widoki źródłowe są mierzone oddzielnie. " + stage_conclusion, "",
              decision + " #28 dostarcza pomiar bez implementowania #207 ani #206. Cel płynności jest zaliczony tylko wtedy, gdy kompletne pomiary stabilizacji i przejść nie wykazują zatrzymań ponad 50 ms.", "",
              "## Ograniczenia porównywalności historycznej", "",
              "Starsze pliki nie zawierają pełnych hashy indeksu i zasobów ADM1 ani konfiguracji reliefu. Porównywarka zachowuje ich odczyt, oznacza te braki ostrzeżeniem i nie traktuje ich jako dowodu zgodności konfiguracji. Porównanie z różnym stanem reliefu albo niezgodnym pakietem danych jest odrzucane.", "",
              "## Źródła surowe", ""]
    lines.extend(f"- `{name}`" for name in report["source_files"])
    if report.get("historical_source_files"):
        lines += ["", "Źródła historyczne:"]
        lines.extend(f"- `{name}`" for name in report["historical_source_files"])
    lines += ["", "Podsumowanie maszynowe: `artifacts/pr-28-map-performance/map-route-review-summary.json`.", ""]
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("profiles", nargs="+", type=Path)
    parser.add_argument("--json-out", type=Path, required=True)
    parser.add_argument("--markdown-out", type=Path, required=True)
    parser.add_argument("--investment-log", action="append", type=Path, default=[])
    parser.add_argument("--historical-profile", action="append", type=Path, default=[])
    args = parser.parse_args()
    try:
        report = summarize_profiles(args.profiles)
        report["investment_benchmarks"] = summarize_investment_logs(args.investment_log)
        if args.historical_profile:
            historical = summarize_profiles(args.historical_profile)
            report["historical_profile_summary"] = historical
            report["historical_source_files"] = historical["source_files"]
        args.json_out.parent.mkdir(parents=True, exist_ok=True)
        args.json_out.write_text(json.dumps(report, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
        args.markdown_out.parent.mkdir(parents=True, exist_ok=True)
        args.markdown_out.write_text(render_markdown(report), encoding="utf-8")
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(f"Map performance report: {args.markdown_out} ({len(report['resolutions'])} resolutions)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
