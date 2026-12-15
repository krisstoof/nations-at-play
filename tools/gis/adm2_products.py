"""Build county hierarchy and topologically shared ADM2 border LOD products."""
import math

import shapely as sh
from shapely.geometry import GeometryCollection, LineString, MultiLineString

from tools.gis.geometry_validation import require, validate


TOLERANCES_M = {1: 200.0, 2: 35.0}
COVERAGE_GAP_CHECK_M = 0.1
OUTSIDE_LENGTH_TOLERANCE_M = 1e-6


def catalog(metadata, units, terc_sha256, source_geometry_sha256, origin_e, origin_n,
            meters_per_map_unit, map_bounds):
    regions = []
    unit_types = {"land_county": 0, "city_with_county_rights": 0}
    for region_id, (properties, _geometry) in units.items():
        unit_types[properties["administrative_unit_type"]] += 1
        reference = {key: value for key, value in metadata.items()
                     if key not in ("schema_version", "source_archive_sha256")}
        reference["feature_id"] = properties["source_code"]
        regions.append({
            "id": region_id,
            "name": properties["name"],
            "country_id": properties["country_id"],
            "parent_id": properties["parent_id"],
            "admin_level": 2,
            "source_code": properties["source_code"],
            "administrative_unit_type": properties["administrative_unit_type"],
            "geometry_reference": reference,
        })
    return {**metadata, "projected_crs": "EPSG:2180", "meters_per_map_unit": meters_per_map_unit,
            "origin_easting_m": origin_e, "origin_northing_m": origin_n,
            "map_bounds": map_bounds, "admin_level": 2, "source_layer": "A02_Granice_powiatow",
            "terc_archive_sha256": terc_sha256, "unit_count": len(regions),
            "source_geometry_sha256": source_geometry_sha256,
            "unit_type_counts": unit_types,
            "adm1_parent_count": len({properties["parent_id"] for properties, _g in units.values()}),
            "regions": regions}


def _vertex_count(geometry):
    count = 0
    for polygon in sh.get_parts(geometry):
        count += len(polygon.exterior.coords)
        count += sum(len(ring.coords) for ring in polygon.interiors)
    return count


def _lines(geometry):
    if geometry.is_empty:
        return []
    if isinstance(geometry, LineString):
        return [geometry]
    if isinstance(geometry, (MultiLineString, GeometryCollection)):
        result = []
        for part in geometry.geoms:
            result.extend(_lines(part))
        return result
    return []


def _shared_internal_borders(parented):
    """Return each common edge once, excluding all ADM1 exterior boundaries."""
    shared = []
    items = list(parented)
    for index, (left_id, left) in enumerate(items):
        min_x, min_y, max_x, max_y = left.bounds
        for right_id, right in items[index + 1:]:
            rmin_x, rmin_y, rmax_x, rmax_y = right.bounds
            if max_x < rmin_x or rmax_x < min_x or max_y < rmin_y or rmax_y < min_y:
                continue
            if not left.intersects(right):
                continue
            overlap = left.boundary.intersection(right.boundary)
            shared.extend(line for line in _lines(overlap) if line.length > 0.001)
    if not shared:
        return GeometryCollection()
    return sh.line_merge(sh.union_all(shared))


def _flatten_lines(geometry, origin_e, origin_n, scale):
    output = []
    for line in _lines(geometry):
        coordinates = list(line.coords)
        for first, second in zip(coordinates, coordinates[1:]):
            x1, y1 = (first[0] - origin_e) / scale, (origin_n - first[1]) / scale
            x2, y2 = (second[0] - origin_e) / scale, (origin_n - second[1]) / scale
            if not all(math.isfinite(value) for value in (x1, y1, x2, y2)):
                raise ValueError("Non-finite local ADM2 border coordinate")
            if x1 == x2 and y1 == y2:
                continue
            output.extend((x1, y1, x2, y2))
    return output


def _coverage_for_lod(by_parent, tolerance):
    result = {}
    valid_source_coverages = 0
    topology_errors = []
    for parent_id in sorted(by_parent):
        entries = by_parent[parent_id]
        ids = sorted(entries)
        originals = [entries[region_id] for region_id in ids]
        source_valid = bool(sh.coverage_is_valid(originals, gap_width=COVERAGE_GAP_CHECK_M))
        if source_valid:
            valid_source_coverages += 1
            simplified = list(sh.coverage_simplify(originals, tolerance, simplify_boundary=False))
            safe = len(simplified) == len(originals)
            for original, candidate in zip(originals, simplified):
                if candidate.is_empty or not candidate.is_valid:
                    safe = False
                    break
                if sh.get_num_geometries(original) != sh.get_num_geometries(candidate):
                    safe = False
                    break
            safe = safe and bool(sh.coverage_is_valid(simplified, gap_width=COVERAGE_GAP_CHECK_M))
            result.update(dict(zip(ids, simplified if safe else originals)))
            if not safe:
                topology_errors.append(f"{parent_id}: simplification validation failed; original coverage used")
        else:
            result.update(entries)
            topology_errors.append(f"{parent_id}: source coverage invalid; unsimplified borders used")
    return result, valid_source_coverages, topology_errors


def _outside_length(line, polygonal_coverage):
    return float(sh.difference(line, polygonal_coverage).length)


def _simplify_shared_border_network(original_line, polygons, parent, actual_coverage, tolerance):
    """Simplify internal borders without letting them leave the parent or ADM2 coverage."""
    parent_outside = _outside_length(original_line, parent)
    coverage_outside = _outside_length(original_line, actual_coverage)
    if not sh.coverage_is_valid(polygons, gap_width=COVERAGE_GAP_CHECK_M):
        return original_line, False, "source coverage invalid; unsimplified borders used", 0.0, parent_outside, coverage_outside, 0.0

    used_tolerance = tolerance
    while used_tolerance >= 0.01:
        simplified = original_line.simplify(used_tolerance, preserve_topology=True)
        if simplified.is_empty != original_line.is_empty or not simplified.is_valid:
            used_tolerance *= 0.5
            continue
        deviation = 0.0 if original_line.is_empty else float(sh.hausdorff_distance(original_line, simplified))
        parent_outside = _outside_length(simplified, parent)
        coverage_outside = _outside_length(simplified, actual_coverage)
        if (deviation <= tolerance + 0.001
                and parent_outside <= OUTSIDE_LENGTH_TOLERANCE_M
                and coverage_outside <= OUTSIDE_LENGTH_TOLERANCE_M):
            return simplified, True, "", deviation, parent_outside, coverage_outside, used_tolerance
        used_tolerance *= 0.5

    original_deviation = 0.0
    return (original_line, True, "no safe simplification tolerance; original borders used",
            original_deviation, _outside_length(original_line, parent),
            _outside_length(original_line, actual_coverage), 0.0)


def build(metadata, units, adm1_geometries, terc_sha256, origin_e, origin_n,
          meters_per_map_unit, map_bounds, catalog_sha256, source_geometry_sha256):
    """Return three ADM2 products plus source/topology/simplification measurements."""
    counties = {region_id: validate(region_id, geometry)
                for region_id, (_properties, geometry) in units.items()}
    parents = {region_id: properties["parent_id"] for region_id, (properties, _g) in units.items()}
    by_parent = {}
    for region_id, geometry in counties.items():
        by_parent.setdefault(parents[region_id], {})[region_id] = geometry

    parent_coverage = {}
    adm2_coverage = {}
    for parent_id in sorted(by_parent):
        parts = list(by_parent[parent_id].values())
        parent_geometry = adm1_geometries[parent_id]
        union = sh.coverage_union_all(parts) if sh.coverage_is_valid(parts) else sh.union_all(parts)
        adm2_coverage[parent_id] = union
        difference = sh.symmetric_difference(union, parent_geometry)
        parent_coverage[parent_id] = {
            "county_count": len(parts),
            "coverage_valid": bool(sh.coverage_is_valid(parts)),
            "symmetric_difference_m2": float(difference.area),
            "outside_parent_m2": float(sh.difference(union, parent_geometry).area),
            "uncovered_parent_m2": float(sh.difference(parent_geometry, union).area),
        }

    lod_data = {}
    lod_report = {}
    source_internal = {parent_id: _shared_internal_borders(values.items())
                       for parent_id, values in by_parent.items()}
    source_vertices = sum(sh.get_num_coordinates(lines).item() for lines in source_internal.values())
    for lod, tolerance in TOLERANCES_M.items():
        valid_coverages = 0
        errors = []
        lines_by_parent = {}
        max_deviation = 0.0
        post_vertices = 0
        outside_parent_length = 0.0
        outside_coverage_length = 0.0
        effective_tolerances = {}
        for parent_id, original_entries in by_parent.items():
            original_line = source_internal[parent_id]
            lines, source_valid, error, deviation, parent_outside, coverage_outside, effective_tolerance = \
                _simplify_shared_border_network(original_line, list(original_entries.values()),
                    adm1_geometries[parent_id], adm2_coverage[parent_id], tolerance)
            if source_valid:
                valid_coverages += 1
            if error:
                errors.append(f"{parent_id}: {error}")
            if parent_outside > OUTSIDE_LENGTH_TOLERANCE_M:
                errors.append(f"{parent_id}: {parent_outside:.6f}m of borders outside ADM1 parent")
            if coverage_outside > OUTSIDE_LENGTH_TOLERANCE_M:
                errors.append(f"{parent_id}: {coverage_outside:.6f}m of borders outside ADM2 coverage")
            max_deviation = max(max_deviation, deviation)
            outside_parent_length += parent_outside
            outside_coverage_length += coverage_outside
            effective_tolerances[parent_id] = effective_tolerance
            post_vertices += sh.get_num_coordinates(lines).item()
            lines_by_parent[parent_id] = lines
        merged_lines = sh.union_all(list(lines_by_parent.values()))
        vertices = _flatten_lines(merged_lines, origin_e, origin_n, meters_per_map_unit)
        if len(vertices) % 4:
            raise ValueError("ADM2 border vertex buffer must contain line pairs")
        product = {
            **metadata,
            "adm2_border_schema_version": 1,
            "admin_level": 2,
            "lod": lod,
            "simplification_tolerance_m": tolerance,
            "projected_crs": "EPSG:2180",
            "meters_per_map_unit": meters_per_map_unit,
            "origin_easting_m": origin_e,
            "origin_northing_m": origin_n,
            "map_bounds": map_bounds,
            "adm2_catalog_sha256": catalog_sha256,
            "terc_archive_sha256": terc_sha256,
            "source_geometry_sha256": source_geometry_sha256,
            "vertex_layout": "flat_xy_line_pairs",
            "vertices": vertices,
        }
        reduction = 100.0 * (source_vertices - post_vertices) / max(source_vertices, 1)
        lod_data[f"adm2_borders_lod{lod}.json"] = product
        lod_report[str(lod)] = {
            "tolerance_m": tolerance,
            "simplification_method": "shared_internal_border_line_simplify",
            "input_boundary_vertices": source_vertices,
            "output_boundary_vertices": post_vertices,
            "vertex_reduction_percent": reduction,
            "maximum_boundary_deviation_m": max_deviation,
            "outside_parent_boundary_length_m": outside_parent_length,
            "outside_adm2_coverage_length_m": outside_coverage_length,
            "effective_tolerance_by_adm1_m": effective_tolerances,
            "topology_errors": errors,
            "valid_source_coverages": valid_coverages,
            "adm1_parent_count": len(by_parent),
            "internal_border_segment_count": len(vertices) // 4,
        }
    catalog_data = catalog(metadata, units, terc_sha256, source_geometry_sha256, origin_e, origin_n,
                           meters_per_map_unit, map_bounds)
    # Product hashes are established by the writer; the border products bind to the exact catalog bytes.
    return catalog_data, lod_data, {
        "county_count": len(counties),
        "polygon_count": sum(sh.get_num_geometries(g) for g in counties.values()),
        "source_boundary_vertices": source_vertices,
        "terc_archive_sha256": terc_sha256,
        "coverage_by_adm1": parent_coverage,
        "lod": lod_report,
    }
