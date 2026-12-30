"""Shared edges for strategic map products in projected metres."""

import math

import shapely as sh

from tools.gis.geometry_validation import AREA_TOLERANCE_M2, counts, require


STRATEGIC_TOLERANCE_M = 35
COMPARISON_TOLERANCE_M = 20
MAX_EDGE_ERROR_M = 125
EDGE_SAMPLE_SPACING_M = 25


def simplify_internal_edges(regions, tolerance_m):
    """Simplify each matched edge once, retaining junctions and the full exterior."""
    ids = sorted(regions)
    originals = [regions[key] for key in ids]
    require(sh.coverage_is_valid(originals), "Strategic map input has unmatched edges or overlaps")
    original_union = sh.coverage_union_all(originals)
    original_counts = counts(regions)
    effective_tolerance_m = tolerance_m
    while effective_tolerance_m > 0:
        candidates = sh.coverage_simplify(originals, effective_tolerance_m, simplify_boundary=False)
        result = dict(zip(ids, candidates))
        candidate_counts = counts(result)
        if (all(candidate.is_valid and not candidate.is_empty for candidate in candidates)
                and all(candidate_counts[key] == original_counts[key]
                        for key in ("parts", "holes", "multipolygons"))
                and sh.coverage_is_valid(candidates)):
            candidate_union = sh.coverage_union_all(candidates)
            difference_m2 = original_union.symmetric_difference(candidate_union).area
            sum_m2 = math.fsum(candidate.area for candidate in candidates)
            if difference_m2 <= AREA_TOLERANCE_M2 and abs(sum_m2 - original_union.area) <= AREA_TOLERANCE_M2:
                # The exterior is frozen. Measure only changed lines, excluding
                # fixed coastlines and other edges that can dominate the cost.
                error_m = max(_edge_error(before, after)
                              for before, after in zip(originals, candidates))
                if error_m <= MAX_EDGE_ERROR_M:
                    return result, {
                        "tolerance_m": tolerance_m,
                        "effective_tolerance_m": effective_tolerance_m,
                        "edge_error_m": error_m,
                        "vertices_before": original_counts["vertices"],
                        "vertices_after": candidate_counts["vertices"],
                        "sum_m2": sum_m2,
                        "symmetric_difference_m2": difference_m2,
                    }
        effective_tolerance_m //= 2
    raise ValueError("No strategic simplification meets topology and screen error requirements")


def _edge_error(original, simplified):
    before = original.boundary
    after = simplified.boundary
    removed = before.difference(after)
    added = after.difference(before)
    if removed.is_empty and added.is_empty:
        return 0.0
    return max(_directed_edge_error(removed, after), _directed_edge_error(added, before))


def _directed_edge_error(changed, target):
    if changed.is_empty:
        return 0.0
    lines = sh.get_parts(changed)
    points = sh.points(sh.get_coordinates(sh.segmentize(lines, EDGE_SAMPLE_SPACING_M)))
    target_segments = [sh.LineString([start, end]) for line in sh.get_parts(target)
                       for start, end in zip(line.coords[:-1], line.coords[1:])]
    tree = sh.STRtree(target_segments)
    _, distances = tree.query_nearest(points, return_distance=True, all_matches=False)
    # Distance to a set is 1-Lipschitz. Every point on the edge is at
    # most half a sample spacing from a sample.
    return float(distances.max()) + EDGE_SAMPLE_SPACING_M / 2
