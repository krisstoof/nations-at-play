"""Create independent Shapely representative points for the optional Godot test."""

from __future__ import annotations

import argparse
import json
from pathlib import Path

from shapely.geometry import MultiPolygon, Point, Polygon


def build_regions(path: Path) -> tuple[dict[str, MultiPolygon], int, int]:
    data = json.loads(path.read_text(encoding="utf-8"))
    regions: dict[str, MultiPolygon] = {}
    part_count = 0
    hole_count = 0
    for row in data["regions"]:
        parts = [Polygon(part["exterior"], part["holes"]) for part in row["polygons"]]
        regions[row["region_id"]] = MultiPolygon(parts)
        part_count += len(parts)
        hole_count += sum(len(part["holes"]) for part in row["polygons"])
    return regions, part_count, hole_count


def expected_at(point: Point, regions: dict[str, MultiPolygon], boundary_ids: list[str] | None = None) -> str:
    interiors = sorted(region_id for region_id, geometry in regions.items() if geometry.contains(point))
    if interiors:
        return interiors[0]
    if boundary_ids is None:
        boundary_ids = sorted(
            region_id
            for region_id, geometry in regions.items()
            if geometry.boundary.distance(point) <= 1e-8
        )
    return boundary_ids[0] if boundary_ids else ""


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("geometry", type=Path, help="generated map_geometry.json")
    parser.add_argument("output", type=Path, help="ignored .godot output file")
    args = parser.parse_args()

    regions, part_count, hole_count = build_regions(args.geometry)
    samples: list[dict[str, object]] = []
    for region_id in sorted(regions):
        geometry = regions[region_id]
        for part in geometry.geoms:
            point = part.representative_point()
            samples.append({"kind": "interior", "point": [point.x, point.y],
                            "expected": expected_at(point, regions)})

    # Derive hole samples from hole polygons, then evaluate them against every region.
    data = json.loads(args.geometry.read_text(encoding="utf-8"))
    for row in data["regions"]:
        for part in row["polygons"]:
            for coordinates in part["holes"]:
                point = Polygon(coordinates).representative_point()
                samples.append({"kind": "hole", "point": [point.x, point.y],
                                "expected": expected_at(point, regions)})

    # Exact shared ring segments are indexed in O(vertices), avoiding an expensive
    # all-pairs GEOS overlay of the full 400k-vertex coverage.
    edge_owners: dict[tuple[tuple[float, float], tuple[float, float]], set[str]] = {}
    for row in data["regions"]:
        region_id = row["region_id"]
        for part in row["polygons"]:
            for coordinates in [part["exterior"], *part["holes"]]:
                for start, end in zip(coordinates, coordinates[1:]):
                    a = (float(start[0]), float(start[1]))
                    b = (float(end[0]), float(end[1]))
                    if a == b:
                        continue
                    edge = tuple(sorted((a, b)))
                    edge_owners.setdefault(edge, set()).add(region_id)
    shared_edges = sorted((edge, owners) for edge, owners in edge_owners.items() if len(owners) > 1)
    if shared_edges:
        sample_count = min(100, len(shared_edges))
        selected = [shared_edges[index * len(shared_edges) // sample_count] for index in range(sample_count)]
        for (a, b), owners in selected:
            point = Point((a[0] + b[0]) * 0.5, (a[1] + b[1]) * 0.5)
            other_interiors = sorted(region_id for region_id, geometry in regions.items()
                                     if region_id not in owners and geometry.contains(point))
            samples.append({"kind": "shared_boundary", "point": [point.x, point.y],
                            "expected": other_interiors[0] if other_interiors else sorted(owners)[0],
                            "owners": sorted(owners),
                            "interiors": other_interiors})

    dense_part = max(
        (part for geometry in regions.values() for part in geometry.geoms),
        key=lambda part: len(part.exterior.coords) + sum(len(ring.coords) for ring in part.interiors),
    )
    dense_point = dense_part.representative_point()
    samples.append({"kind": "dense_interior", "point": [dense_point.x, dense_point.y],
                    "expected": expected_at(dense_point, regions)})

    min_x = min(geometry.bounds[0] for geometry in regions.values())
    min_y = min(geometry.bounds[1] for geometry in regions.values())
    outside = Point(min_x - 10.0, min_y - 10.0)
    samples.append({"kind": "outside", "point": [outside.x, outside.y], "expected": ""})

    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps({"region_ids": sorted(regions), "part_count": part_count,
                                       "hole_count": hole_count, "samples": samples},
                                      separators=(",", ":")), encoding="utf-8")
    print(f"Wrote {len(samples)} Shapely reference points ({part_count} parts, {hole_count} holes) to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
