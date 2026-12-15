"""Geometry checks in a common metric CRS. Never modify the source."""
from itertools import combinations
import math

import numpy as np
import shapely as sh


AREA_TOLERANCE_M2 = 0.1
POSITION_TOLERANCE_M = 1e-7


def require(condition, message):
    if not condition:
        raise ValueError(message)


def validate(key, geometry):
    require(geometry is not None and not geometry.is_empty, f"{key}: missing/empty geometry")
    require(geometry.geom_type in ("Polygon", "MultiPolygon"), f"{key}: {geometry.geom_type}")
    require(np.isfinite(sh.get_coordinates(geometry)).all(), f"{key}: non-finite position")
    if not geometry.is_valid:
        raise ValueError(f"{key}: {sh.is_valid_reason(geometry)}")
    return geometry


def counts(regions):
    parts = sh.get_parts(list(regions.values()))
    polygons = sum(g.geom_type == "Polygon" for g in regions.values())
    return dict(features=len(regions), polygons=polygons, multipolygons=len(regions)-polygons,
                parts=len(parts), holes=int(sh.get_num_interior_rings(parts).sum()),
                vertices=int(sh.get_num_coordinates(parts).sum()), invalid=0)


def coverage(country, regions):
    geometries = list(regions.values())
    union = sh.union_all(geometries)
    overlaps = {}
    shared = {}
    for (a, left), (b, right) in combinations(regions.items(), 2):
        if not left.intersects(right):
            continue
        contact = left.intersection(right)
        if contact.area > 0:
            overlaps[f"{a}/{b}"] = contact.area
        length = left.boundary.intersection(right.boundary).length
        if length > 0:
            shared[f"{a}/{b}"] = length
    return dict(sum_m2=math.fsum(g.area for g in geometries), union_m2=union.area,
                country_m2=country.area, uncovered_m2=country.difference(union).area,
                outside_m2=union.difference(country).area, overlaps_m2=overlaps,
                shared_edges_m=shared, edge_matched=bool(sh.coverage_is_valid(geometries)))


def compare(source, result, before, after):
    require(counts(source) == counts(result) and source.keys() == result.keys(), "Changed units or parts")
    for key, original in source.items():
        current = validate(key, result[key])
        require(original.geom_type == current.geom_type and
                original.equals_exact(current, POSITION_TOLERANCE_M, normalize=True),
                f"{key}: changed coordinates or ring structure")
    for field in ("sum_m2", "union_m2", "uncovered_m2", "outside_m2"):
        require(abs(before[field] - after[field]) <= AREA_TOLERANCE_M2, f"Changed {field}")
    for field, tolerance in (("overlaps_m2", AREA_TOLERANCE_M2), ("shared_edges_m", 0.001)):
        a, b = before[field], after[field]
        for pair in a.keys() | b.keys():
            require(abs(a.get(pair, 0) - b.get(pair, 0)) <= tolerance, f"Changed {field}: {pair}")
    require(before["edge_matched"] == after["edge_matched"], "Changed shared-edge topology")
