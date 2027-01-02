#!/usr/bin/env python3
"""Combine the PRG Poland campaign and Natural Earth Europe in EPSG:3035."""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import shutil
import sys
import tempfile
import zipfile
from pathlib import Path

import pyarrow.parquet as pq
import pyarrow.compute as pc
import shapely as sh
import shapefile
from shapely.geometry import Point, Polygon, box, shape
from pyproj import CRS, Transformer

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.gis import geojson_converter, mesh_builder, map_label_data, import_europe_hydrography
from tools.gis.geometry_validation import AREA_TOLERANCE_M2, require, validate
from tools import country_catalog as country_catalog_tool
from tools.gis.strategic_geometry import (
    COMPARISON_TOLERANCE_M, STRATEGIC_TOLERANCE_M, simplify_internal_edges,
)
EUROPE_DATASET = "natural-earth-europe-5.1.1"
NEIGHBOR_ADM1_DATASET = "natural-earth-admin1-5.1.1"
NUTS_2024_DATASET = "nuts-2024-adm1-register"
NEIGHBOR_ADM1_COUNTRIES = ("AT", "BY", "CZ", "DE", "LT", "RU", "SK", "UA")
NUTS_ADM1_COUNTRIES = {"CZ", "DE", "LT", "SK"}
FOREIGN_ADM1_LABEL_PRIORITY = 55
ACTIVE_ADM0_PREMATCH_LIMIT_M = 10_000.0
ACTIVE_ADM0_PREMATCH_AREA_RATIO_LIMIT = 0.02
ACTIVE_ADM0_PRG_SEAM_PREMATCH_LIMIT_M = 20_000.0
ACTIVE_ADM0_POSTMATCH_LIMIT_M = 125.0
CONTEXT_DATASET = "natural-earth-context-land-5.1.1"
TARGET_CRS = "EPSG:3035"
SCALE = 1000
COASTAL_WATER_SIMPLIFICATION_M = 1.0
COASTAL_WATER_ANCHORS_LON_LAT = {
    "puck_bay": (18.62, 54.65),
    "gulf_of_gdansk": (18.90, 54.55),
    "vistula_mouth": (18.95, 54.40),
    "vistula_lagoon_west": (19.4833, 54.3167),
    "vistula_lagoon_east": (19.63, 54.36),
}
COASTAL_SUPPORT_ENVELOPES_LON_LAT = (
    [17.5, 54.42, 19.35, 55.2],
    [19.35, 54.28, 20.5, 55.2],
)
COASTAL_WATER_MIN_COMPONENT_AREA_M2 = 50_000_000.0
COASTAL_DISPLAY_HOLE_FILL_AREA_M2 = 50_000_000.0
EUROPE_VIEWPORT_LON_LAT = [-25.0, 30.0, 60.0, 72.0]
COASTAL_MASK_EXTENT_LON_LAT = [18.0, 54.0, 20.2, 55.0]
COUNTRY_NAMES_PL = ROOT / "data/europe/country_names_pl.json"
CONTEXT_MANIFEST = ROOT / "data/manifests/natural-earth-context-5.1.1.json"
BDOT_WATER_MANIFEST = ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path: Path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")), encoding="utf-8")


def digest(path: Path) -> str:
    hasher = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            hasher.update(chunk)
    return hasher.hexdigest()


def append_neighbor_adm1_labels(labels: list[dict], neighbor_adm1: dict, local) -> None:
    """Append stable, lower-priority anchors for every displayed foreign ADM1."""
    existing_ids = {row["id"] for row in labels}
    for country_id in sorted(neighbor_adm1):
        for region_id, item in sorted(neighbor_adm1[country_id].items()):
            geometry = item.get("display_geometry")
            if geometry is None:
                continue
            require(region_id not in existing_ids, f"Duplicate map label ID: {region_id}")
            anchor = map_label_data._anchor(local(geometry), region_id)
            labels.append({"id": region_id, "kind": "region", "country_id": country_id,
                           "region_id": region_id, "map_position": anchor,
                           "priority": FOREIGN_ADM1_LABEL_PRIORITY})
            existing_ids.add(region_id)


def fill_small_coastal_water_holes(geometry, maximum_area_m2: float):
    """Fill sub-resolution inland water holes in rendered coastal land only."""
    polygons = []
    for polygon in sh.get_parts(geometry):
        if polygon.geom_type != "Polygon" or polygon.is_empty:
            continue
        retained_holes = [ring.coords for ring in polygon.interiors
                          if Polygon(ring).area > maximum_area_m2]
        polygons.append(Polygon(polygon.exterior, retained_holes))
    return sh.union_all(polygons)


def read_surface_water(path: Path, clip_geometry, target_crs: str,
                       teryt_prefixes: tuple[str, ...] = ()) -> tuple[object, dict]:
    """Read and clip the official BDOT10k water-surface GeoParquet layer."""
    parquet = pq.ParquetFile(path)
    schema_metadata = parquet.schema_arrow.metadata or {}
    require(b"geo" in schema_metadata, "BDOT10k file has no GeoParquet metadata")
    try:
        geo = json.loads(schema_metadata[b"geo"])
    except (TypeError, json.JSONDecodeError) as error:
        raise ValueError("Invalid BDOT10k GeoParquet metadata") from error
    column_name = geo.get("primary_column")
    columns = geo.get("columns")
    require(isinstance(column_name, str) and isinstance(columns, dict)
            and column_name in columns, "BDOT10k primary geometry column is missing")
    column = columns[column_name]
    require(isinstance(column, dict) and column.get("encoding") == "WKB",
            "BDOT10k geometry must use WKB encoding")
    crs_value = column.get("crs")
    if crs_value is None:
        source_crs = CRS.from_epsg(4326)
    elif isinstance(crs_value, str):
        source_crs = CRS.from_json(crs_value) if crs_value.lstrip().startswith("{") else CRS.from_wkt(crs_value)
    elif isinstance(crs_value, dict):
        source_crs = CRS.from_json_dict(crs_value)
    else:
        raise ValueError("Invalid BDOT10k geometry CRS")
    target = CRS.from_user_input(target_crs)
    to_target = Transformer.from_crs(source_crs, target, always_xy=True).transform
    to_source = Transformer.from_crs(target, source_crs, always_xy=True).transform
    wgs84_to_target = Transformer.from_crs("EPSG:4326", target, always_xy=True)
    coastal_water_anchors = [
        Point(*wgs84_to_target.transform(*coordinates))
        for coordinates in COASTAL_WATER_ANCHORS_LON_LAT.values()
    ]
    coastal_support_area = sh.union_all([
        sh.transform(box(*envelope), wgs84_to_target.transform, interleaved=False)
        for envelope in COASTAL_SUPPORT_ENVELOPES_LON_LAT
    ])
    clip_source = sh.transform(clip_geometry, to_source, interleaved=False)
    source_window = clip_source.envelope
    row_groups = list(range(parquet.metadata.num_row_groups))
    teryt_column_index = parquet.schema_arrow.get_field_index("TERYT")
    if teryt_prefixes:
        require(teryt_column_index >= 0, "BDOT10k TERYT field is missing")
        prefixes = tuple(sorted(set(teryt_prefixes)))
        require(all(len(prefix) == 2 and prefix.isdigit() for prefix in prefixes),
                "Invalid BDOT10k TERYT province prefix")
        row_groups = []
        for index in range(parquet.metadata.num_row_groups):
            stats = parquet.metadata.row_group(index).column(teryt_column_index).statistics
            if stats is None or not stats.has_min_max:
                row_groups.append(index)
                continue
            minimum, maximum = str(stats.min)[:2], str(stats.max)[:2]
            if any(minimum <= prefix <= maximum for prefix in prefixes):
                row_groups.append(index)
    columns_to_read = [column_name]
    if teryt_prefixes:
        columns_to_read.insert(0, "TERYT")
    water_features = []
    source_features_in_clip_extent = 0
    retained_water_components = 0
    omitted_unselected_water_components = 0
    for batch in parquet.iter_batches(columns=columns_to_read, row_groups=row_groups,
                                      batch_size=2048, use_threads=True):
        if teryt_prefixes:
            province_codes = batch.column(0)
            matching_codes = pc.starts_with(province_codes, prefixes[0])
            for prefix in prefixes[1:]:
                matching_codes = pc.or_(matching_codes, pc.starts_with(province_codes, prefix))
            values = batch.column(1).filter(matching_codes).to_pylist()
        else:
            values = batch.column(0).to_pylist()
        if not values:
            continue
        geometries = sh.from_wkb(values, on_invalid="raise")
        candidates = geometries[sh.intersects(geometries, source_window)]
        if not len(candidates):
            continue
        projected = sh.transform(candidates, to_target, interleaved=False)
        source_features_in_clip_extent += len(projected)
        projected = sh.get_parts(projected)
        coastal_large = (sh.area(projected) >= COASTAL_WATER_MIN_COMPONENT_AREA_M2) & (
            sh.intersects(projected, coastal_support_area))
        anchored = sh.covers(projected, coastal_water_anchors[0])
        for anchor in coastal_water_anchors[1:]:
            anchored |= sh.covers(projected, anchor)
        keep = coastal_large | anchored
        omitted_unselected_water_components += int((~keep).sum())
        projected = projected[keep]
        if not len(projected):
            continue
        retained_water_components += len(projected)
        water_features.extend(projected)
    parquet.close()
    require(water_features, "BDOT10k water layer has no polygons inside the Polish land extent")
    water = sh.simplify(sh.union_all(water_features).intersection(clip_geometry),
                        COASTAL_WATER_SIMPLIFICATION_M, preserve_topology=True)
    require(water.is_valid and not water.is_empty, "Invalid clipped BDOT10k water geometry")
    return water, {
        "source_crs": source_crs.to_string(),
        "target_crs": target.to_string(),
        "teryt_prefixes": list(teryt_prefixes),
        "source_features_in_clip_extent": source_features_in_clip_extent,
        "retained_water_components": retained_water_components,
        "omitted_unselected_water_components": omitted_unselected_water_components,
        "water_area_m2": water.area,
    }


def boundary_layer_metadata(manifest: dict, layer_id: str, packaged_manifest_path: str) -> dict:
    source_release = manifest.get("source_release", manifest.get("edition"))
    source = manifest.get("source", manifest.get("provider"))
    reference_date = manifest.get("boundary_reference_date", manifest.get("reference_date"))
    terms_url = manifest.get("reuse_terms_url", "")
    license_url = manifest.get("license_url", "")
    require(isinstance(layer_id, str) and layer_id.strip(), "Missing boundary layer ID")
    require(isinstance(manifest.get("dataset_id"), str) and manifest["dataset_id"].strip(),
            "Missing boundary dataset ID")
    require(isinstance(source_release, str) and source_release.strip(), "Missing boundary source release")
    require(isinstance(source, str) and source.strip(), "Missing boundary source")
    require(manifest.get("geometry_snapshot_date") is None
            or isinstance(manifest.get("geometry_snapshot_date"), str),
            "Invalid boundary geometry snapshot date")
    require(reference_date is None or isinstance(reference_date, str), "Invalid boundary reference date")
    require(isinstance(manifest.get("boundary_date_note"), str)
            and manifest["boundary_date_note"].strip(), "Missing boundary date note")
    require(isinstance(manifest.get("redistribution_scope"), str)
            and manifest["redistribution_scope"].strip(), "Missing boundary redistribution scope")
    require(manifest.get("license") is not None or isinstance(terms_url, str) and terms_url.strip(),
            "Boundary layer needs a license or reuse-terms URL")
    return {
        "layer_id": layer_id,
        "dataset_id": manifest["dataset_id"],
        "source_release": source_release,
        "source": source,
        "source_url": manifest.get("download_url", manifest.get("source_url", "")),
        "boundary_reference_date": reference_date,
        "geometry_snapshot_date": manifest.get("geometry_snapshot_date"),
        "boundary_date_note": manifest["boundary_date_note"],
        "license": manifest.get("license"),
        "license_url": license_url,
        "reuse_terms_url": terms_url,
        "redistribution_scope": manifest["redistribution_scope"],
        "manifest_path": packaged_manifest_path,
    }


def load_boundary_layer_metadata() -> list[dict]:
    return [
        boundary_layer_metadata(read(ROOT / "data/manifests/natural-earth-europe-5.1.1.json"),
                                "natural-earth-europe-adm0", "source/natural-earth/manifest.json"),
        boundary_layer_metadata(read(ROOT / "data/manifests/natural-earth-admin1-5.1.1.json"),
                                "natural-earth-admin1", "source/natural-earth-admin1/manifest.json"),
        boundary_layer_metadata(read(ROOT / "data/manifests/nuts-2024-adm1-register.json"),
                                "nuts-2024-adm1-register", "source/nuts-2024/manifest.json"),
        boundary_layer_metadata(read(CONTEXT_MANIFEST), "natural-earth-context-land",
                                "source/natural-earth-context/manifest.json"),
        boundary_layer_metadata(read(ROOT / "data/manifests/prg-pl-2025.json"),
                                "prg-pl-adm1", "source/prg/manifest.json"),
    ]


def line_vertices(geometry) -> list[float]:
    vertices = []
    for line in sh.get_parts(geometry):
        if line.geom_type != "LineString" or line.is_empty:
            continue
        points = list(line.coords)
        for first, second in zip(points, points[1:]):
            # Float32 map coordinates can collapse sub-half-metre fragments.
            if math.dist(first, second) >= 0.0005:
                vertices.extend(round(value, 5) for value in (*first, *second))
    return vertices


def remove_open_water_linework(geometry, water_mask, clearance_m: float = 500.0,
                               coastal_extent=None, land_geometry=None):
    """Remove line fragments that traverse mapped or country-free coastal water."""
    open_water_parts = [water_mask.buffer(-clearance_m)]
    if coastal_extent is not None and land_geometry is not None:
        open_water_parts.append(coastal_extent.difference(land_geometry.buffer(clearance_m)))
    open_water_core = sh.union_all([part for part in open_water_parts if not part.is_empty])
    if open_water_core.is_empty:
        return geometry
    return geometry.difference(open_water_core)


def build_polish_outlines(provinces, display_poland, water_mask, countries, local,
                          coastal_extent=None) -> dict:
    administrative = sh.union_all([g.boundary for g in provinces.values()])
    administrative = administrative.difference(display_poland.boundary)
    # Cut-water edges are classified from the actual drawn boundary. A tenth
    # of a millimetre absorbs overlay rounding at coincident edges.
    hydro = display_poland.boundary.intersection(water_mask.boundary.buffer(0.0001))
    country = display_poland.boundary.difference(hydro)
    coastal_land = sh.union_all([display_poland, *countries.values()])
    if coastal_extent is not None:
        coastal_land = coastal_land.intersection(coastal_extent.buffer(1000.0))
    administrative = remove_open_water_linework(administrative, water_mask,
                                                coastal_extent=coastal_extent,
                                                land_geometry=coastal_land)
    country = remove_open_water_linework(country, water_mask,
                                         coastal_extent=coastal_extent,
                                         land_geometry=coastal_land)
    hydro = remove_open_water_linework(hydro, water_mask,
                                       coastal_extent=coastal_extent,
                                       land_geometry=coastal_land)
    hydro = sh.get_parts(sh.line_merge(sh.union_all([part for part in sh.get_parts(hydro)
                                                    if part.geom_type == "LineString"])))
    tolerances = [300, 80, 10]
    minimum_spans = [1000, 400, 60]
    hydrography = []
    for tolerance, minimum_span in zip(tolerances, minimum_spans):
        bounds = sh.bounds(hydro)
        keep = ((bounds[:, 2:] - bounds[:, :2]).max(axis=1) >= minimum_span)
        lines = sh.simplify(hydro[keep], tolerance, preserve_topology=True)
        hydrography.append(line_vertices(local(sh.MultiLineString(lines.tolist()))))
    return {
        "schema_version": 1,
        "country": line_vertices(local(sh.line_merge(country))),
        "administrative": line_vertices(local(sh.line_merge(administrative))),
        "neighbors": sorted(code for code, geometry in countries.items()
                            if geometry.boundary.intersection(display_poland.boundary).length > 1),
        "hydrography_tolerances_m": tolerances,
        "hydrography_minimum_span_m": minimum_spans,
        "hydrography": hydrography,
    }


def build_context_mesh(archive: Path, manifest: dict, active_land, excluded_water, origin: list[float]) -> dict:
    actual_hash = digest(archive)
    require(actual_hash == manifest.get("sha256"),
            f"Natural Earth context SHA-256 mismatch: expected {manifest.get('sha256')}, got {actual_hash}")
    require(manifest.get("dataset_id") == CONTEXT_DATASET
            and manifest.get("source_crs") == "EPSG:4326"
            and manifest.get("target_crs") == TARGET_CRS,
            "Invalid Natural Earth context manifest")
    source_window = manifest.get("source_search_window_lon_lat")
    camera_polygon = manifest.get("camera_extent_polygon_lon_lat")
    export_buffer_m = manifest.get("export_buffer_m")
    tolerance_m = manifest.get("simplification_tolerance_m")
    require(isinstance(source_window, list) and len(source_window) == 4
            and all(isinstance(value, (int, float)) and math.isfinite(value) for value in source_window),
            "Invalid context source search window")
    require(isinstance(camera_polygon, list) and len(camera_polygon) >= 4
            and all(isinstance(point, list) and len(point) == 2
                    and all(isinstance(value, (int, float)) and math.isfinite(value) for value in point)
                    for point in camera_polygon), "Invalid context camera extent")
    require(isinstance(tolerance_m, (int, float)) and math.isfinite(tolerance_m) and tolerance_m > 0,
            "Invalid context simplification tolerance")
    require(isinstance(export_buffer_m, (int, float))
            and math.isfinite(export_buffer_m) and export_buffer_m > 0,
            "Invalid context export buffer")
    project = Transformer.from_crs("EPSG:4326", TARGET_CRS, always_xy=True).transform
    camera_wgs84 = sh.segmentize(sh.Polygon(camera_polygon), 0.25)
    camera_projected = sh.transform(camera_wgs84, project, interleaved=False)
    camera_min_x, camera_min_y, camera_max_x, camera_max_y = camera_projected.bounds
    export_mask = box(camera_min_x - export_buffer_m, camera_min_y - export_buffer_m,
                      camera_max_x + export_buffer_m, camera_max_y + export_buffer_m)
    with zipfile.ZipFile(archive) as source:
        require(source.testzip() is None, "Natural Earth context ZIP is corrupt")
        shp = next((name for name in source.namelist()
                    if name.endswith("ne_10m_admin_0_countries.shp")), None)
        require(shp is not None, "Natural Earth countries shapefile is missing")

    reader = shapefile.Reader(f"{archive.resolve()}/{Path(shp).name}", encoding="utf-8")
    source_mask = box(*source_window)
    projected_land = []
    for row in reader.iterShapeRecords():
        source_geometry = shape(row.shape.__geo_interface__)
        if source_geometry.is_empty or not source_geometry.intersects(source_mask):
            continue
        clipped = source_geometry.intersection(source_mask)
        projected = sh.transform(clipped, project, interleaved=False)
        if not projected.is_valid:
            projected = sh.make_valid(projected)
        projected = projected.intersection(export_mask)
        if not projected.is_valid:
            projected = sh.make_valid(projected)
        projected_land.extend(part for part in sh.get_parts(projected)
                              if part.geom_type == "Polygon" and not part.is_empty and part.area > 0)
    reader.close()
    require(projected_land, "Natural Earth context export window contains no land")
    land = sh.union_all(projected_land)
    exclusion = sh.union_all([active_land, excluded_water])
    context = sh.make_valid(land.difference(exclusion))
    context = sh.make_valid(context.simplify(float(tolerance_m), preserve_topology=True)
                            .difference(exclusion))
    parts = [part for part in sh.get_parts(context)
             if part.geom_type == "Polygon" and not part.is_empty and part.area > 0]
    require(parts, "Natural Earth context has no land outside the active Europe polygons")

    west, north = origin
    local = sh.transform(context, lambda xy: (xy - [west, north]) / [SCALE, -SCALE])
    local = sh.orient_polygons(local, exterior_cw=True)
    components = []
    triangle_count = 0
    vertex_count = 0
    max_mesh_deviation_m2 = 0.0
    omitted_component_count = 0
    omitted_area_m2 = 0.0
    render_bounds = None
    context_area_epsilon_km2 = 1e-6
    for index, part in enumerate(sh.get_parts(local)):
        if part.geom_type != "Polygon" or part.is_empty or part.area <= 0:
            continue
        if part.area <= context_area_epsilon_km2:
            omitted_component_count += 1
            omitted_area_m2 += part.area * SCALE * SCALE
            continue
        polygon = {"exterior": list(part.exterior.coords),
                   "holes": [list(ring.coords) for ring in part.interiors]}
        # A 1 m² reconstruction tolerance is negligible at the context layer's
        # 12 km simplification scale and handles GEOS area roundoff on large
        # projected components. The gameplay mesh keeps its stricter default.
        mesh, stats = mesh_builder.component(polygon, index, f"context/{index}",
                                             area_epsilon=context_area_epsilon_km2)
        components.append(mesh)
        triangle_count += len(mesh["indices"]) // 3
        vertex_count += len(mesh["vertices"]) // 2
        max_mesh_deviation_m2 = max(max_mesh_deviation_m2, stats["max_deviation_m2"])
        bounds = part.bounds
        if render_bounds is None:
            render_bounds = list(bounds)
        else:
            render_bounds[0] = min(render_bounds[0], bounds[0])
            render_bounds[1] = min(render_bounds[1], bounds[1])
            render_bounds[2] = max(render_bounds[2], bounds[2])
            render_bounds[3] = max(render_bounds[3], bounds[3])
    require(components, "Natural Earth context triangulation is empty")

    camera_bounds = [(camera_min_x - west) / SCALE, (north - camera_max_y) / SCALE,
                     (camera_max_x - camera_min_x) / SCALE, (camera_max_y - camera_min_y) / SCALE]
    require(all(math.isfinite(value) for value in camera_bounds)
            and camera_bounds[2] > 0 and camera_bounds[3] > 0, "Invalid projected context camera bounds")
    context_bounds = [render_bounds[0], render_bounds[1],
                      render_bounds[2] - render_bounds[0], render_bounds[3] - render_bounds[1]]
    return {
        "schema_version": 1,
        "dataset_id": CONTEXT_DATASET,
        "source_release": manifest["source_release"],
        "source_archive_sha256": actual_hash,
        "source_crs": manifest["source_crs"],
        "projected_crs": TARGET_CRS,
        "meters_per_map_unit": SCALE,
        "origin_easting_m": west,
        "origin_northing_m": north,
        "active_geometry_sha256": "",
        "camera_bounds_map_units": camera_bounds,
        "context_bounds_map_units": context_bounds,
        "export_buffer_m": float(export_buffer_m),
        "simplification_tolerance_m": float(tolerance_m),
        "component_count": len(components),
        "subresolution_component_count": omitted_component_count,
        "subresolution_omitted_area_m2": omitted_area_m2,
        "vertex_count": vertex_count,
        "triangle_count": triangle_count,
        "max_mesh_coverage_deviation_m2": max_mesh_deviation_m2,
        "components": components,
    }


def load_country_names(path: Path = COUNTRY_NAMES_PL) -> dict[str, str]:
    data = read(path)
    require(data.get("schema_version") == 1 and data.get("language") == "pl"
            and isinstance(data.get("names"), dict), "Invalid Polish country-name catalog")
    names = data["names"]
    require(all(isinstance(key, str) and len(key) == 2 and isinstance(value, str)
                and value.strip() for key, value in names.items()),
            "Invalid Polish country-name entry")
    return names


def load_neighbor_adm1(adm1_dir: Path, country_geometries: dict[str, object],
                      reference_country_geometries: dict[str, object],
                      viewport_geometry) -> tuple[dict, dict]:
    manifest = read(ROOT / "data/manifests/natural-earth-admin1-5.1.1.json")
    nuts_manifest = read(ROOT / "data/manifests/nuts-2024-adm1-register.json")
    package_metadata = read(adm1_dir / "metadata.json")
    require(package_metadata.get("dataset_id") == NEIGHBOR_ADM1_DATASET
            and package_metadata.get("source_archive_sha256") == manifest["sha256"]
            and package_metadata.get("target_crs") == TARGET_CRS
            and package_metadata.get("identity_registries") == {
                NEIGHBOR_ADM1_DATASET: {"sha256": manifest["sha256"], "reference_date": None},
                NUTS_2024_DATASET: {"sha256": nuts_manifest["sha256"],
                                    "reference_date": nuts_manifest["reference_date"]},
            },
            "Neighbor ADM1 import does not match the pinned source manifests")
    expected_catalog = country_catalog_tool.build_catalog()
    expected_regions = {row["id"]: row for row in expected_catalog["regions"]
                        if row.get("country_id") in NEIGHBOR_ADM1_COUNTRIES
                        and row.get("admin_level") == 1}
    outputs = {}
    audits = {}
    for country_id in NEIGHBOR_ADM1_COUNTRIES:
        imported = read(adm1_dir / f"{country_id}.json")
        expected_count = manifest["expected_feature_counts"][country_id]
        expected_identity_dataset = NUTS_2024_DATASET if country_id in NUTS_ADM1_COUNTRIES \
            else NEIGHBOR_ADM1_DATASET
        expected_identity_date = nuts_manifest["reference_date"] if country_id in NUTS_ADM1_COUNTRIES else None
        expected_identity_sha = nuts_manifest["sha256"] if country_id in NUTS_ADM1_COUNTRIES else manifest["sha256"]
        require(imported.get("schema_version") == 1 and imported.get("country_id") == country_id
                and imported.get("dataset_id") == NEIGHBOR_ADM1_DATASET
                and imported.get("source_archive_sha256") == manifest["sha256"]
                and imported.get("source_crs") == manifest["source_crs"]
                and imported.get("projected_crs") == TARGET_CRS
                and imported.get("identity_dataset_id") == expected_identity_dataset
                and imported.get("identity_reference_date") == expected_identity_date
                and imported.get("identity_registry_sha256") == expected_identity_sha
                and isinstance(imported.get("regions"), list)
                and len(imported["regions"]) == expected_count,
                f"Invalid neighboring ADM1 product for {country_id}")
        source_geometries = {}
        viewport_clip_audits = {}
        region_geometries = {}
        rows_by_id = {}
        out_of_view_region_ids = []
        target = country_geometries.get(country_id)
        require(target is not None and target.is_valid and not target.is_empty,
                f"Current ADM0 geometry is missing for {country_id}")
        reference_target = reference_country_geometries.get(country_id)
        require(reference_target is not None and reference_target.is_valid and not reference_target.is_empty,
                f"Natural Earth ADM0 reference geometry is missing for {country_id}")
        for row in imported["regions"]:
            region_id = row.get("id", "")
            expected = expected_regions.get(region_id)
            require(expected is not None and row.get("country_id") == country_id
                    and row.get("parent_id") == country_id and row.get("admin_level") == 1
                    and row.get("source_code") == expected.get("source_code")
                    and row.get("identity_code") == expected.get("identity_code")
                    and row.get("source_code_field") == expected.get("source_code_field")
                    and row.get("identity_dataset_id") == expected.get("identity_dataset_id")
                    and row.get("identity_reference_date") == expected.get("identity_reference_date")
                    and row.get("name") == expected.get("name")
                    and row.get("source_name") == expected.get("source_name")
                    and row.get("source_name_field") == expected.get("source_name_field")
                    and row.get("name_pl") == expected.get("name_pl")
                    and row.get("administrative_unit_type") == expected.get("administrative_unit_type")
                    and row.get("territorial_status") == expected.get("territorial_status")
                    and row.get("territorial_note") == expected.get("territorial_note"),
                    f"Unknown, wrong-country or mismatched ADM1 source row {region_id}")
            geometry = shape(row.get("geometry"))
            require(geometry.is_valid and not geometry.is_empty
                    and geometry.geom_type in {"Polygon", "MultiPolygon"},
                    f"Invalid neighboring ADM1 geometry {region_id}")
            source_geometries[region_id] = geometry
            viewport_clip_audits[region_id] = viewport_clip_audit(geometry, viewport_geometry)
            visible_geometry = geometry.intersection(target)
            if visible_geometry.is_empty:
                out_of_view_region_ids.append(region_id)
            else:
                region_geometries[region_id] = visible_geometry
            rows_by_id[region_id] = row
        require(len(source_geometries) == expected_count
                and sh.coverage_is_valid(list(source_geometries.values())),
                f"ADM1 source coverage contains duplicate, overlap or broken edges for {country_id}")
        require(region_geometries and sh.coverage_is_valid(list(region_geometries.values())),
                f"ADM1 source has no valid regions inside the Europe map window for {country_id}")
        reference_regions = [geometry.intersection(reference_target)
                             for geometry in source_geometries.values()]
        reference_regions = [geometry for geometry in reference_regions if not geometry.is_empty]
        reference_union = sh.coverage_union_all(reference_regions)
        reference_symdiff = reference_union.symmetric_difference(reference_target).area
        reference_edge = sh.hausdorff_distance(reference_union.boundary,
                                               reference_target.boundary, densify=0.1)
        require(reference_edge <= ACTIVE_ADM0_PREMATCH_LIMIT_M
                and reference_symdiff / reference_target.area <= ACTIVE_ADM0_PREMATCH_AREA_RATIO_LIMIT,
                f"Neighbor ADM1 does not match pinned Natural Earth ADM0 for {country_id} "
                f"(boundary Hausdorff {reference_edge:.3f} m; symmetric-difference ratio "
                f"{reference_symdiff / reference_target.area:.8f})")
        source_union = sh.coverage_union_all(list(region_geometries.values()))
        before_symdiff = source_union.symmetric_difference(target).area
        before_gap = target.difference(source_union).area
        before_excess = source_union.difference(target).area
        before_edge = sh.hausdorff_distance(source_union.boundary, target.boundary, densify=0.1)
        require(before_edge <= ACTIVE_ADM0_PRG_SEAM_PREMATCH_LIMIT_M
                and before_symdiff / target.area <= ACTIVE_ADM0_PREMATCH_AREA_RATIO_LIMIT,
                f"Current ADM0 exceeds the documented PRG seam reconciliation envelope for {country_id} "
                f"(boundary Hausdorff {before_edge:.3f} m; symmetric-difference ratio "
                f"{before_symdiff / target.area:.8f})")
        reconciled = {}
        for region_id, geometry in region_geometries.items():
            clipped = geometry.intersection(target)
            require(not clipped.is_empty and clipped.is_valid,
                    f"Clipping current ADM0 removed or broke {region_id}")
            reconciled[region_id] = clipped
        clipped_union = sh.coverage_union_all(list(reconciled.values()))
        gap = target.difference(clipped_union)
        excess = clipped_union.difference(target)
        require(excess.area <= AREA_TOLERANCE_M2,
                f"ADM1 clipping left geometry outside current ADM0 in {country_id}")
        gap_area = gap.area
        for patch in sh.get_parts(gap):
            if patch.is_empty or patch.area <= 0:
                continue
            point = patch.representative_point()
            owner = min(reconciled, key=lambda region_id: (point.distance(region_geometries[region_id]), region_id))
            reconciled[owner] = sh.union_all([reconciled[owner], patch])
        reconciled = {region_id: validate(region_id, geometry)
                      for region_id, geometry in sorted(reconciled.items())}
        noding_difference = 0.0
        if not sh.coverage_is_valid(list(reconciled.values())):
            original = list(reconciled.values())
            cleaned = sh.coverage_clean(original, snapping_distance=0.00001, merge_strategy="min_index")
            noding_difference = math.fsum(sh.symmetric_difference(before, after).area
                                          for before, after in zip(original, cleaned))
            require(noding_difference <= AREA_TOLERANCE_M2
                    and sh.coverage_is_valid(cleaned),
                    f"ADM1 common edges cannot be reconciled safely for {country_id}")
            reconciled = dict(zip(reconciled, cleaned))
        after_union = sh.coverage_union_all(list(reconciled.values()))
        after_symdiff = after_union.symmetric_difference(target).area
        after_edge = sh.hausdorff_distance(after_union.boundary, target.boundary, densify=0.1)
        require(after_symdiff <= AREA_TOLERANCE_M2 and after_edge <= ACTIVE_ADM0_POSTMATCH_LIMIT_M,
                f"ADM1 geometry does not reconcile to current ADM0 for {country_id}: "
                f"symmetric difference {after_symdiff:.6g} m2, edge deviation {after_edge:.6g} m")
        outputs[country_id] = {
            region_id: {
                "record": rows_by_id[region_id],
                # Render only the part that belongs to the fixed, displayed
                # ADM0. Keep complete source geometry only for registered
                # units that do not intersect the Europe map window.
                "geometry": (reconciled[region_id] if region_id in reconciled
                             else source_geometries[region_id]),
                "display_geometry": reconciled.get(region_id),
                "viewport_clip": viewport_clip_audits[region_id],
            }
            for region_id in sorted(source_geometries)
        }
        audits[country_id] = {
            "source_feature_count": expected_count,
            "visible_feature_count": len(region_geometries),
            "out_of_view_region_ids": out_of_view_region_ids,
            "viewport_clipped_region_ids": [region_id for region_id, audit in sorted(viewport_clip_audits.items())
                                             if audit["viewport_clipped"]],
            "viewport_omitted_component_count": sum(audit["viewport_omitted_component_count"]
                                                    for audit in viewport_clip_audits.values()),
            "viewport_omitted_area_m2": math.fsum(audit["viewport_omitted_area_m2"]
                                                   for audit in viewport_clip_audits.values()),
            "source_adm0_comparison": {
                "dataset_id": EUROPE_DATASET,
                "symmetric_difference_m2": reference_symdiff,
                "symmetric_difference_ratio": reference_symdiff / reference_target.area,
                "boundary_hausdorff_m": reference_edge,
                "maximum_boundary_hausdorff_m": ACTIVE_ADM0_PREMATCH_LIMIT_M,
            },
            "before_reconciliation": {
                "symmetric_difference_m2": before_symdiff,
                "uncovered_current_adm0_m2": before_gap,
                "outside_current_adm0_m2": before_excess,
                "boundary_hausdorff_m": before_edge,
            },
            "reconciliation": {
                "target_adm0_changed": False,
                "gap_assigned_to_nearest_source_region_m2": gap_area,
                "clipped_source_excess_m2": before_excess,
                "noding_difference_m2": noding_difference,
            },
            "after_reconciliation": {
                "symmetric_difference_m2": after_symdiff,
                "boundary_hausdorff_m": after_edge,
                "maximum_boundary_hausdorff_m": ACTIVE_ADM0_POSTMATCH_LIMIT_M,
                "coverage_valid": bool(sh.coverage_is_valid(list(reconciled.values()))),
            },
        }
    return outputs, audits


def run(prg_dir: Path, europe_dir: Path, output: Path,
        context_archive: Path | None = None,
        coastal_water_archive: Path | None = None,
        adm1_dir: Path | None = None,
        hydrography_archives_dir: Path | None = None) -> dict:
    adm1_dir = adm1_dir or ROOT / "data/generated/natural-earth-admin1-5.1.1"
    context_archive = context_archive or ROOT / "data/raw/ne_10m_admin_0_countries.zip"
    context_manifest = read(CONTEXT_MANIFEST)
    water_manifest = read(BDOT_WATER_MANIFEST)
    if coastal_water_archive is None:
        full_water_source = ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet"
        coastal_subset = ROOT / water_manifest["coastal_subset"]["path"]
        coastal_water_archive = full_water_source if full_water_source.is_file() else coastal_subset
    water_sha256 = digest(coastal_water_archive)
    subset_manifest = water_manifest.get("coastal_subset", {})
    subset_sha256 = subset_manifest.get("sha256")
    require(water_sha256 in {water_manifest.get("sha256"), subset_sha256},
            "BDOT10k water SHA-256 does not match the pinned full source or coastal subset: "
            f"got {water_sha256}")
    prg_map = read(prg_dir / "map_geometry.json")
    prg_catalog = read(prg_dir / "region_catalog.json")
    prg_metadata = {key: prg_map[key] for key in (
        "schema_version", "dataset_id", "source_crs", "source_archive_sha256",
        "administrative_reference_date", "geometry_snapshot_date")}
    country_names_pl = load_country_names()
    europe_meta = read(europe_dir / "metadata.json")
    require(europe_meta.get("dataset_id") == EUROPE_DATASET and europe_meta.get("target_crs") == TARGET_CRS,
            "Expected Natural Earth Europe 5.1.1 products in EPSG:3035")
    require(prg_map.get("projected_crs") == "EPSG:2180", "Expected PRG geometry in EPSG:2180")
    to_3035 = Transformer.from_crs("EPSG:2180", TARGET_CRS, always_xy=True).transform
    wgs84_to_3035 = Transformer.from_crs("EPSG:4326", TARGET_CRS, always_xy=True).transform
    west_lon, south_lat, east_lon, north_lat = EUROPE_VIEWPORT_LON_LAT
    viewport_wgs84 = sh.segmentize(box(west_lon, south_lat, east_lon, north_lat), 0.25)
    viewport_3035 = sh.transform(viewport_wgs84, wgs84_to_3035, interleaved=False)
    scale_2180 = prg_map["meters_per_map_unit"]
    source_prg = geojson_converter.project_collection(read(prg_dir / "boundaries.geojson"))
    prg_geometries = {region_id: validate(region_id, sh.transform(geometry, to_3035, interleaved=False))
                      for region_id, geometry in source_prg.items()}
    poland = validate("PL", sh.union_all(list(prg_geometries.values())))
    coastal_regions = ["PL-ADM1-22", "PL-ADM1-28"]
    coastal_window = sh.segmentize(box(*COASTAL_MASK_EXTENT_LON_LAT), 0.05)
    coastal_window = sh.transform(coastal_window, wgs84_to_3035, interleaved=False)
    water_mask, water_statistics = read_surface_water(
        coastal_water_archive, coastal_window, TARGET_CRS, ("22", "28"))
    require(water_statistics["source_crs"] == water_manifest.get("source_crs"),
            "BDOT10k source CRS does not match its manifest")
    display_prg_geometries = {}
    for region_id, geometry in prg_geometries.items():
        displayed = sh.make_valid(geometry.difference(water_mask))
        if region_id in coastal_regions:
            displayed = fill_small_coastal_water_holes(
                displayed, COASTAL_DISPLAY_HOLE_FILL_AREA_M2)
        parts = [part for part in sh.get_parts(displayed)
                 if part.geom_type == "Polygon" and not part.is_empty and part.area > 0]
        require(parts, f"BDOT10k water mask removed all land from {region_id}")
        surface = parts[0] if len(parts) == 1 else sh.MultiPolygon(parts)
        display_prg_geometries[region_id] = validate(region_id, surface)
    features = read(europe_dir / "boundaries_lod1.json")["features"]
    country_rows = read(europe_dir / "countries.json")
    by_id = {row["id"]: row for row in country_rows}
    require(len(features) == len(by_id) == 51 and "PL" in by_id, "Unexpected Natural Earth country set")
    country_geometries = {}
    reference_country_geometries = {}
    source_foreign = {}
    # The PRG ADM1 union is the sole Poland geometry. Trim Natural Earth neighbors
    # against it so no foreign fill or border is drawn over Polish territory.
    for feature in features:
        country_id = feature["id"]
        if country_id == "PL":
            continue
        geometry = validate(country_id, shape(feature["geometry"]))
        source_foreign[country_id] = geometry
        displayed = geometry.intersection(viewport_3035)
        if displayed.is_empty:
            continue
        reference_country_geometries[country_id] = displayed
        clipped = validate(country_id, displayed.difference(poland))
        country_geometries[country_id] = clipped

    # Natural Earth and PRG are independently maintained boundary sources, so
    # their Polish borders do not coincide. Keep PRG authoritative for Poland;
    # reassign only the Natural Earth Poland land outside PRG to the adjacent
    # Natural Earth country. This closes the seam without buffering coastlines,
    # filling water, or changing either retained source geometry.
    ne_poland_feature = next(feature for feature in features if feature["id"] == "PL")
    ne_poland = validate("Natural Earth PL", shape(ne_poland_feature["geometry"]))
    seam_patches = sh.get_parts(ne_poland.intersection(viewport_3035).difference(poland))
    reassigned_seam_area = 0.0
    coastline_discrepancies = []
    tripoint_discrepancy_area = 0.0
    frozen_foreign = dict(country_geometries)
    terrestrial_borders = {
        country_id: ne_poland.boundary.intersection(source.boundary)
        for country_id, source in source_foreign.items()
    }
    # Overlay intersections introduce tiny coordinate offsets. A centimetre
    # recovers coincident lines without turning a point touch into a border.
    border_buffers = {code: edge.buffer(0.01) for code, edge in terrestrial_borders.items()
                      if edge.length > 0}
    ne_coast = ne_poland.boundary.difference(sh.union_all(list(terrestrial_borders.values())))
    coast_buffer = ne_coast.buffer(0.01)
    for patch in seam_patches:
        if patch.is_empty or patch.area == 0:
            continue
        # A PRG cut creates new edges in the clipped foreign polygon. Those
        # edges cannot establish Natural Earth ownership of a coastal sliver.
        contacts = {
            country_id: patch.boundary.intersection(border)
            for country_id, border in border_buffers.items()
        }
        candidates = sorted(country_id for country_id, contact in contacts.items()
                            if contact.length > 1)
        # A long coastal discrepancy can reach a land border at one end,
        # as on the Vistula Spit. That contact cannot transfer the whole strip.
        if not candidates or patch.boundary.intersection(coast_buffer).length > sum(
                contacts[country_id].length for country_id in candidates):
            coastline_discrepancies.append(patch)
            continue
        if len(candidates) == 1:
            allocations = [(candidates[0], patch)]
        else:
            # Build a deterministic Voronoi partition from points on the actual
            # shared terrestrial boundaries, then clip every cell to this patch.
            # Each subcell inherits the country of its closest shared-border
            # sample; stable country ID breaks exact ties.
            seeds = []
            for code in candidates:
                for segment in sh.get_parts(contacts[code]):
                    if segment.geom_type == "LineString" and segment.length > 0:
                        seeds.append((segment.interpolate(0.5, normalized=True), code))
            require(len(seeds) >= 2, "Tripoint discrepancy has fewer than two shared-border seeds")
            voronoi = sh.voronoi_polygons(sh.MultiPoint([point for point, _code in seeds]),
                                          extend_to=patch.envelope)
            allocations = []
            for cell in sh.get_parts(voronoi):
                clipped_cell = patch.intersection(cell)
                for part in sh.get_parts(clipped_cell):
                    if part.is_empty or part.area <= 0:
                        continue
                    point = part.representative_point()
                    _seed, owner = min(seeds, key=lambda entry: (point.distance(entry[0]), entry[1]))
                    allocations.append((owner, part))
            tripoint_discrepancy_area += max(0.0, patch.area - sum(cell.area for _, cell in allocations))
        for owner, cell in allocations:
            if cell.area <= 0:
                continue
            country_geometries[owner] = validate(owner, sh.union_all([country_geometries[owner], cell]))
            reassigned_seam_area += cell.area

    # Voronoi unions can leave nearly collinear rings whose winding flips
    # after Godot parses JSON. Only remove newly introduced slivers below
    # 10 mm² in projected metre coordinates. Keep original holes intact.
    sliver_area_m2 = 1e-5
    for code, geometry in list(country_geometries.items()):
        source_holes = [sh.Polygon(h) for part in sh.get_parts(frozen_foreign[code]) for h in part.interiors]
        clean = []
        for polygon in sh.get_parts(geometry):
            holes = []
            for ring in polygon.interiors:
                hole = sh.Polygon(ring)
                if hole.area < sliver_area_m2 and not any(hole.intersects(old) for old in source_holes):
                    print(f"Removed seam sliver in {code} ({hole.area:.3g} m2)")
                else:
                    holes.append(ring)
            clean.append(sh.Polygon(polygon.exterior, holes))
        country_geometries[code] = validate(code, clean[0] if len(clean)==1 else sh.MultiPolygon(clean))

    neighbor_adm1, neighbor_adm1_audits = load_neighbor_adm1(
        adm1_dir, country_geometries, reference_country_geometries, viewport_3035)

    coastline_discrepancy_area = math.fsum(patch.area for patch in coastline_discrepancies)
    expected_land = sh.union_all([
        validate(feature["id"], shape(feature["geometry"]).intersection(viewport_3035))
        for feature in features
    ] + [poland])
    rendered_regions = [poland, *country_geometries.values()]
    rendered_land = sh.union_all(rendered_regions)
    region_tree = sh.STRtree(rendered_regions)
    pairwise_overlap_area = 0.0
    for index, geometry in enumerate(rendered_regions):
        for candidate in region_tree.query(geometry):
            other_index = int(candidate)
            if other_index > index:
                pairwise_overlap_area += geometry.intersection(rendered_regions[other_index]).area
    coverage_gap_area = expected_land.difference(rendered_land).area
    coverage_excess_area = rendered_land.difference(expected_land).area

    # PRG is authoritative at the seam. Node the overlay edges including ADM1
    # junctions on the country border. Snap only 10 micrometres to repair GEOS
    # overlay roundoff, leaving intentional water and source coast gaps alone.
    strategic_source = dict(sorted(display_prg_geometries.items()))
    for code, geometry in sorted(country_geometries.items()):
        if code in neighbor_adm1:
            strategic_source.update((region_id, item["display_geometry"])
                                    for region_id, item in sorted(neighbor_adm1[code].items())
                                    if item["display_geometry"] is not None)
        else:
            strategic_source[f"ADM0-{code}"] = geometry
    original_regions = list(strategic_source.values())
    cleaned = sh.coverage_clean(original_regions, snapping_distance=0.00001, merge_strategy="min_index")
    noding_difference_m2 = math.fsum(sh.area(sh.symmetric_difference(original_regions, cleaned)))
    require(noding_difference_m2 <= AREA_TOLERANCE_M2, "Seam noding changed more than 0.1 m²")
    strategic_source = dict(zip(strategic_source, cleaned))
    _, comparison_audit = simplify_internal_edges(strategic_source, COMPARISON_TOLERANCE_M)
    strategic, strategic_audit = simplify_internal_edges(strategic_source, STRATEGIC_TOLERANCE_M)
    display_prg_geometries = {region_id: strategic[region_id] for region_id in display_prg_geometries}
    neighbor_adm1 = {
        country_id: {region_id: {**item, "geometry": strategic[region_id],
                                 "display_geometry": strategic[region_id]}
                     if item["display_geometry"] is not None else item
                     for region_id, item in regions.items()}
        for country_id, regions in neighbor_adm1.items()
    }
    # Keep Natural Earth ADM0 as the compact fallback; ADM1 mesh resources replace it when loaded.
    base_adm0_geometries = country_geometries
    country_geometries = {
        code: (base_adm0_geometries[code] if code in neighbor_adm1 else strategic[f"ADM0-{code}"])
        for code in country_geometries
    }
    display_poland = validate("PL surface", sh.coverage_union_all(list(display_prg_geometries.values())))

    # The displayed map includes the NE Europe-specific extent, but keeps full
    # source geometries separately for future projections and off-viewport land.
    all_projected = list(display_prg_geometries.values()) + list(country_geometries.values())
    west = min(g.bounds[0] for g in all_projected)
    south = min(g.bounds[1] for g in all_projected)
    east = max(g.bounds[2] for g in all_projected)
    north = max(g.bounds[3] for g in all_projected)
    origin = [west, north]

    neighbor_manifest = read(ROOT / "data/manifests/natural-earth-admin1-5.1.1.json")
    nuts_manifest = read(ROOT / "data/manifests/nuts-2024-adm1-register.json")
    metadata = prg_metadata.copy()
    boundary_layers = load_boundary_layer_metadata()
    boundary_layers.append(boundary_layer_metadata(
        water_manifest, "bdot10k-water-surfaces", "source/bdot10k/manifest.json"))
    metadata.update({
        "projected_crs": TARGET_CRS,
        "meters_per_map_unit": SCALE,
        "origin_easting_m": west,
        "origin_northing_m": north,
        "map_bounds": [0, 0, (east - west) / SCALE, (north - south) / SCALE],
        "composite_dataset_id": "prg-pl-2025+natural-earth-europe-5.1.1",
        "country_source_dataset_id": EUROPE_DATASET,
        "country_source_archive_sha256": europe_meta["source_archive_sha256"],
        "adm1_source_dataset_id": NEIGHBOR_ADM1_DATASET,
        "adm1_source_archive_sha256": read(ROOT / "data/manifests/natural-earth-admin1-5.1.1.json")["sha256"],
        "adm1_source_crs": "EPSG:4326",
        "adm1_administrative_reference_date": nuts_manifest["reference_date"],
        "adm1_geometry_snapshot_date": None,
        "nuts_2024_reference_date": nuts_manifest["reference_date"],
        "source_geometries_preserved": True,
    })

    def local(geometry):
        return sh.transform(geometry, lambda xy: (xy - [west, north]) / [SCALE, -SCALE])

    hydro_manifest = read(import_europe_hydrography.MANIFEST_PATH)
    hydro_archives = import_europe_hydrography.verify_archives(
        hydrography_archives_dir or ROOT / "data/raw/natural-earth-10m-hydrography",
        hydro_manifest)
    bdot_full_source = ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet"
    if bdot_full_source.is_file():
        hydro_bdot_sources = [bdot_full_source]
    else:
        hydro_bdot_sources = [
            ROOT / water_manifest["coastal_subset"]["path"],
            ROOT / water_manifest["mazury_lake_subset"]["path"],
        ]
        require(all(path.is_file() for path in hydro_bdot_sources),
                "Missing bundled BDOT10k coastal or Mazury lakes source")
        require(digest(hydro_bdot_sources[0]) == water_manifest["coastal_subset"]["sha256"]
                and digest(hydro_bdot_sources[1]) == water_manifest["mazury_lake_subset"]["sha256"],
                "BDOT10k bundled lake subset SHA-256 mismatch")
    hydro_land_parts = [display_poland, *country_geometries.values()]
    hydro_land_parts.extend(
        item["display_geometry"] for regions in neighbor_adm1.values()
        for item in regions.values() if item["display_geometry"] is not None)
    hydro_land_mask = sh.union_all(hydro_land_parts)
    hydrography = import_europe_hydrography.build_product(
        hydro_archives, hydro_bdot_sources, EUROPE_VIEWPORT_LON_LAT, west, north,
        land_mask=hydro_land_mask, existing_water_mask=water_mask)
    hydrography["administrative_river_meters_per_pixel"] = 4_500
    hydrography["administrative_regional_river_meters_per_pixel"] = 2_500
    hydrography["administrative_large_lake_meters_per_pixel"] = 4_500
    hydrography["terrain_regional_lake_meters_per_pixel"] = 3_000
    hydrography["analytical_meters_per_pixel"] = 1_200
    metadata.update({
        "hydrography_dataset_id": hydrography["dataset_id"],
        "hydrography_source_release": hydrography["source_release"],
        "hydrography_river_count": len(hydrography["rivers"]),
        "hydrography_lake_count": len(hydrography["lakes"]),
        "hydrography_source_archive_sha256": hydrography["source_archive_sha256"],
    })

    # Keep the projected edge used to clip the active Europe geometry so the
    # renderer can omit the synthetic country outlines that it created.
    metadata["country_geometry_clip_boundary_map_units"] = [
        [float(x), float(y)] for x, y in local(viewport_3035.boundary).coords]

    output_regions = []
    component_cleanup = {"omitted_component_count": 0, "omitted_area_m2": 0.0}
    for row in prg_map["regions"]:
        key = row["region_id"]
        geometry = local(display_prg_geometries[key])
        viewport_clip = viewport_clip_audit(prg_geometries[key], viewport_3035)
        output_regions.append(_geometry_row(
            key, geometry, prg_geometries[key].area, component_cleanup=component_cleanup,
            viewport_clip=viewport_clip))
    countries = [dict(row, name=country_names_pl.get(row["id"], row["name"]))
                 for row in prg_catalog["countries"]]
    country_defs = {row["id"] for row in countries}
    for country_id, geometry in sorted(country_geometries.items()):
        source_row = by_id[country_id]
        if country_id not in country_defs:
            countries.append({"id": country_id,
                              "name": country_names_pl.get(country_id, source_row["name"]),
                              "source_code": source_row["iso_alpha3"]})
            country_defs.add(country_id)
        region_id = f"ADM0-{country_id}"
        viewport_clip = viewport_clip_audit(source_foreign[country_id], viewport_3035)
        output_regions.append(_geometry_row(
            region_id, local(geometry), component_cleanup=component_cleanup,
            viewport_clip=viewport_clip))
    catalog_regions = [row for row in prg_catalog["regions"]]
    for country_id in sorted(country_geometries):
        source_row = by_id[country_id]
        region_id = f"ADM0-{country_id}"
        catalog_regions.append({
            "id": region_id, "name": source_row["name"], "country_id": country_id,
            "parent_id": country_id, "admin_level": 0, "source_code": source_row["iso_alpha3"],
            "geometry_reference": {
                "dataset_id": europe_meta["dataset_id"], "feature_id": source_row["iso_alpha3"],
                "source_crs": europe_meta["source_crs"],
                "administrative_reference_date": "",
                "geometry_snapshot_date": "",
            },
            "administrative_unit_type": "country",
        })
    neighbor_catalog = country_catalog_tool.build_catalog()
    neighbor_catalog_regions = {
        row["id"]: row for row in neighbor_catalog["regions"]
        if row.get("country_id") in NEIGHBOR_ADM1_COUNTRIES and row.get("admin_level") == 1
    }
    for country_id in NEIGHBOR_ADM1_COUNTRIES:
        for region_id, item in sorted(neighbor_adm1[country_id].items()):
            if item["display_geometry"] is None:
                continue
            region = neighbor_catalog_regions[region_id]
            catalog_regions.append({
                "id": region_id, "name": region["name"], "name_pl": region.get("name_pl", ""),
                "country_id": country_id, "parent_id": country_id, "admin_level": 1,
                "identity_code": region["identity_code"],
                "source_code": region["source_code"],
                "source_code_field": region["source_code_field"],
                "source_name": region["source_name"],
                "source_name_field": region["source_name_field"],
                "identity_dataset_id": region["identity_dataset_id"],
                "identity_reference_date": region.get("identity_reference_date"),
                "territorial_status": region.get("territorial_status", "standard"),
                "territorial_note": region.get("territorial_note", ""),
                "source_ids": region["source_ids"],
                "geometry_reference": {
                    "dataset_id": neighbor_manifest["dataset_id"],
                    "feature_id": item["record"]["ne_adm1_code"],
                    "source_crs": neighbor_manifest["source_crs"],
                    "administrative_reference_date": region.get("identity_reference_date") or "",
                    "geometry_snapshot_date": "",
                },
                "administrative_unit_type": region["administrative_unit_type"],
            })
    combined_catalog = dict(prg_catalog, countries=sorted(countries, key=lambda x: x["id"]),
                            regions=sorted(catalog_regions, key=lambda x: x["id"]))
    combined_catalog.update({
        "country_source_dataset_id": europe_meta["dataset_id"],
        "country_source_crs": europe_meta["source_crs"],
        "country_source_archive_sha256": europe_meta["source_archive_sha256"],
        "adm1_source_dataset_id": neighbor_manifest["dataset_id"],
        "adm1_source_crs": neighbor_manifest["source_crs"],
        "adm1_source_archive_sha256": neighbor_manifest["sha256"],
        "adm1_identity_sources": [
            {"dataset_id": NEIGHBOR_ADM1_DATASET, "reference_date": None,
             "sha256": neighbor_manifest["sha256"]},
            {"dataset_id": NUTS_2024_DATASET, "reference_date": nuts_manifest["reference_date"],
             "sha256": nuts_manifest["sha256"]},
        ],
        "adm1_geometry_snapshot_date": neighbor_manifest["geometry_snapshot_date"],
        "nuts_2024_registry_dataset_id": nuts_manifest["dataset_id"],
        "nuts_2024_reference_date": nuts_manifest["reference_date"],
        "nuts_2024_registry_sha256": nuts_manifest["sha256"],
        "adm1_resource_countries": list(NEIGHBOR_ADM1_COUNTRIES),
        "source_layers": boundary_layers,
    })
    composite_map = dict(**metadata, regions=sorted(output_regions, key=lambda x: x["region_id"]))
    # The rebased context spans beyond Europe; retain a 1 m float32 budget for
    # both the context mesh and the existing continental composite mesh.
    mesh_builder.POSITION_EPS = 0.001
    # Active PRG/NE fills are authoritative in this coastal window. A second,
    # independently simplified shoreline in the context mesh would draw gray
    # land beside the Polish spit even after the interactive sliver is removed.
    neighbor_active_land = [item["display_geometry"] for regions in neighbor_adm1.values()
                            for item in regions.values() if item["display_geometry"] is not None]
    fallback_country_land = [geometry for country_id, geometry in country_geometries.items()
                             if country_id not in NEIGHBOR_ADM1_COUNTRIES]
    context_product = build_context_mesh(context_archive, context_manifest,
                                         sh.union_all([display_poland, *fallback_country_land,
                                                       *neighbor_active_land]),
                                         sh.union_all([coastal_window, *coastline_discrepancies]), origin)
    outlines = build_polish_outlines(display_prg_geometries, display_poland,
                                    water_mask, country_geometries, local, coastal_window)
    mesh_input = dict(**metadata, regions=[
        {"region_id": row["region_id"], "polygons": row["polygons"]}
        for row in composite_map["regions"]])
    # Float32 map coordinates span the entire continent. Keep the existing
    # rebased-batch algorithm and allow a 1 m error budget for this derived CRS
    # product (the original PRG mesh remains preserved in its source folder).
    game_meshes, _stats = mesh_builder.build_meshes(mesh_input, "0" * 64)

    with tempfile.TemporaryDirectory(prefix="europe-game-map-") as temp_name:
        stage = Path(temp_name) / "dataset"
        shutil.copytree(prg_dir, stage, ignore=shutil.ignore_patterns("adm2_*.json"))
        original_prg_geometry = stage / "source" / "prg" / "map_geometry.json"
        original_prg_geometry.parent.mkdir(parents=True, exist_ok=True)
        write(original_prg_geometry, geojson_converter.game_map(source_prg, prg_metadata))
        write(stage / "region_catalog.json", combined_catalog)
        write(stage / "map_geometry.json", composite_map)
        game_meshes["source_geometry_sha256"] = digest(stage / "map_geometry.json")
        write(stage / "map_meshes.json", game_meshes)
        composite_geometry_hash = game_meshes["source_geometry_sha256"]
        adm1_resource_index = {
            "schema_version": 1,
            "projected_crs": TARGET_CRS,
            "source_geometry_sha256": composite_geometry_hash,
            "countries": [],
        }
        for country_id in NEIGHBOR_ADM1_COUNTRIES:
            geometry_rows = []
            for region_id, item in sorted(neighbor_adm1[country_id].items()):
                if item["display_geometry"] is None:
                    continue
                geometry_rows.append({
                    **_geometry_row(region_id, local(item["geometry"]),
                                    viewport_clip=item["viewport_clip"]),
                    "identity_dataset_id": item["record"]["identity_dataset_id"],
                    "identity_reference_date": item["record"].get("identity_reference_date"),
                })
            geometry_resource = {
                "schema_version": 1,
                "country_id": country_id,
                "dataset_id": neighbor_manifest["dataset_id"],
                "source_release": neighbor_manifest["source_release"],
                "source_archive_sha256": neighbor_manifest["sha256"],
                "source_crs": neighbor_manifest["source_crs"],
                "projected_crs": TARGET_CRS,
                "meters_per_map_unit": SCALE,
                "origin_easting_m": west,
                "origin_northing_m": north,
                "administrative_reference_date": item["record"].get("identity_reference_date"),
                "geometry_snapshot_date": neighbor_manifest["geometry_snapshot_date"],
                "identity_dataset_id": item["record"]["identity_dataset_id"],
                "identity_reference_date": item["record"].get("identity_reference_date"),
                "identity_registry_sha256": item["record"]["identity_registry_sha256"],
                "base_geometry_sha256": composite_geometry_hash,
                "regions": geometry_rows,
            }
            geometry_relative = f"adm1_geometry/{country_id}.json"
            write(stage / geometry_relative, geometry_resource)
            geometry_hash = digest(stage / geometry_relative)
            mesh_input = dict(**metadata, regions=[
                {"region_id": row["region_id"], "polygons": row["polygons"]}
                for row in geometry_rows
            ])
            country_meshes, mesh_report = mesh_builder.build_meshes(mesh_input, composite_geometry_hash)
            mesh_report.pop("generation_seconds", None)
            country_meshes.update({"country_id": country_id, "country_geometry_sha256": geometry_hash})
            mesh_relative = f"adm1_meshes/{country_id}.json"
            write(stage / mesh_relative, country_meshes)
            mesh_hash = digest(stage / mesh_relative)
            adm1_resource_index["countries"].append({
                "country_id": country_id,
                "base_region_id": f"ADM0-{country_id}",
                "region_ids": [row["region_id"] for row in geometry_rows],
                "geometry_file": geometry_relative,
                "geometry_sha256": geometry_hash,
                "mesh_file": mesh_relative,
                "mesh_sha256": mesh_hash,
                "source_dataset_id": neighbor_manifest["dataset_id"],
                "source_archive_sha256": neighbor_manifest["sha256"],
                "source_crs": neighbor_manifest["source_crs"],
                "identity_dataset_ids": sorted({item["record"]["identity_dataset_id"]
                                                 for item in neighbor_adm1[country_id].values()}),
                "identity_reference_date": (nuts_manifest["reference_date"]
                                            if country_id in NUTS_ADM1_COUNTRIES else None),
                "reconciliation": neighbor_adm1_audits[country_id],
                "mesh_report": mesh_report,
            })
        write(stage / "adm1_geometry_index.json", adm1_resource_index)
        adm1_resource_bytes = sum(
            path.stat().st_size for relative in [
                "adm1_geometry_index.json",
                *[f"adm1_geometry/{country_id}.json" for country_id in NEIGHBOR_ADM1_COUNTRIES],
                *[f"adm1_meshes/{country_id}.json" for country_id in NEIGHBOR_ADM1_COUNTRIES],
            ] for path in [stage / relative]
        )
        outlines["source_geometry_sha256"] = composite_geometry_hash
        write(stage / "map_polish_outlines.json", outlines)
        write(stage / "map_hydrography.json", hydrography)
        hydro_source_dir = stage / "source" / "hydrography"
        hydro_source_dir.mkdir(parents=True, exist_ok=True)
        shutil.copy2(import_europe_hydrography.MANIFEST_PATH,
                     hydro_source_dir / "natural-earth-manifest.json")
        context_product["active_geometry_sha256"] = composite_geometry_hash
        write(stage / "map_context_meshes.json", context_product)
        labels_path = stage / "map_labels.json"
        if labels_path.is_file():
            labels = read(labels_path)
            for row in labels["labels"]:
                old_x, old_y = row["map_position"]
                easting = prg_map["origin_easting_m"] + old_x * scale_2180
                northing = prg_map["origin_northing_m"] - old_y * scale_2180
                projected_x, projected_y = to_3035(easting, northing)
                row["map_position"] = [(projected_x - west) / SCALE, (north - projected_y) / SCALE]
            append_neighbor_adm1_labels(labels["labels"], neighbor_adm1, local)
            labels.update({"projected_crs": TARGET_CRS, "origin_easting_m": west,
                "origin_northing_m": north})
            write(labels_path, labels)
        write(stage / "country_spatial_index.json", {
            "schema_version": 1, "projected_crs": TARGET_CRS,
            "bounds_map_units": {f"ADM0-{country_id}": list(local(geometry).bounds)
                                 for country_id, geometry in country_geometries.items()},
        })
        # Preserve both original source sets alongside derived render products.
        shutil.copytree(europe_dir / "geometry", stage / "source" / "natural-earth" / "geometry")
        shutil.copy2(ROOT / "data/manifests/natural-earth-europe-5.1.1.json",
                     stage / "source" / "natural-earth" / "manifest.json")
        neighbor_manifest_output = stage / "source" / "natural-earth-admin1" / "manifest.json"
        neighbor_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "data/manifests/natural-earth-admin1-5.1.1.json",
                     neighbor_manifest_output)
        nuts_manifest_output = stage / "source" / "nuts-2024" / "manifest.json"
        nuts_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "data/manifests/nuts-2024-adm1-register.json", nuts_manifest_output)
        context_manifest_output = stage / "source" / "natural-earth-context" / "manifest.json"
        context_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(CONTEXT_MANIFEST, context_manifest_output)
        water_manifest_output = stage / "source" / "bdot10k" / "manifest.json"
        water_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(BDOT_WATER_MANIFEST, water_manifest_output)
        prg_manifest_output = stage / "source" / "prg" / "manifest.json"
        prg_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "data/manifests/prg-pl-2025.json", prg_manifest_output)
        write(stage / "composite_map_metadata.json", {
            "schema_version": 1, "target_crs": TARGET_CRS, "meters_per_map_unit": SCALE,
            "subresolution_mesh_components": component_cleanup,
            "strategic_geometry": {"selected": strategic_audit, "comparison": comparison_audit,
                                   "noding_difference_m2": noding_difference_m2},
            "prg_dataset_id": metadata["dataset_id"], "prg_source_crs": metadata["source_crs"],
            "natural_earth_dataset_id": EUROPE_DATASET,
            "natural_earth_source_crs": europe_meta["source_crs"],
            "neighbor_adm1": {
                "dataset_id": neighbor_manifest["dataset_id"],
                "source_release": neighbor_manifest["source_release"],
                "source_archive_sha256": neighbor_manifest["sha256"],
                "source_crs": neighbor_manifest["source_crs"],
                "projected_crs": TARGET_CRS,
                "identity_datasets": [
                    {"dataset_id": NEIGHBOR_ADM1_DATASET, "reference_date": None,
                     "sha256": neighbor_manifest["sha256"]},
                    {"dataset_id": NUTS_2024_DATASET, "reference_date": nuts_manifest["reference_date"],
                     "sha256": nuts_manifest["sha256"]},
                ],
                "country_audits": neighbor_adm1_audits,
                "package_resource_bytes": adm1_resource_bytes,
                "region_count": sum(sum(item["display_geometry"] is not None
                                         for item in regions.values())
                                     for regions in neighbor_adm1.values()),
                "source_region_count": sum(len(regions) for regions in neighbor_adm1.values()),
                "simulation_region_ids_added": 0,
                "geometry_resource_layout": "one geometry and one mesh file per country, referenced by adm1_geometry_index.json",
            },
            "layers": boundary_layers,
            "surface_water_mask": {
                "dataset_id": water_manifest["dataset_id"],
                "source_release": water_manifest["source_release"],
                "source_archive_sha256": water_manifest["sha256"],
                "source_artifact_sha256": water_sha256,
                "source_representation": (
                    "coastal_subset" if water_sha256 == subset_sha256 else "official_full_source"
                ),
                "source_crs": water_statistics["source_crs"],
                "projected_crs": water_statistics["target_crs"],
                "administrative_regions": coastal_regions,
                "extent_lon_lat": COASTAL_MASK_EXTENT_LON_LAT,
                "source_features_in_clip_extent": water_statistics["source_features_in_clip_extent"],
                "retained_water_components": water_statistics["retained_water_components"],
                "water_area_m2": water_statistics["water_area_m2"],
                "simplification_tolerance_m": COASTAL_WATER_SIMPLIFICATION_M,
                "coastal_water_selection": {
                    "display_policy_version": 1,
                    "anchor_points_lon_lat": {
                        name: list(coordinates)
                        for name, coordinates in COASTAL_WATER_ANCHORS_LON_LAT.items()
                    },
                    "support_envelopes_lon_lat": [
                        list(envelope) for envelope in COASTAL_SUPPORT_ENVELOPES_LON_LAT
                    ],
                    "minimum_component_area_m2": COASTAL_WATER_MIN_COMPONENT_AREA_M2,
                    "display_hole_fill_area_m2": COASTAL_DISPLAY_HOLE_FILL_AREA_M2,
                    "retained_component_count": water_statistics["retained_water_components"],
                    "omitted_unselected_component_count": water_statistics[
                        "omitted_unselected_water_components"],
                    "policy": "Retain large water components in the coastal support envelopes and explicitly anchored bays, lagoons, and the Vistula mouth; omit all other BDOT components.",
                },
                "geometry_policy": "Rendered region surfaces subtract official BDOT10k water polygons; administrative PRG area, region IDs, and source geometry remain preserved.",
            },
            "extent_bounds_epsg3035": [west, south, east, north],
            "viewport_extent_lon_lat": EUROPE_VIEWPORT_LON_LAT,
            "visible_camera_bounds_map_units": context_product["camera_bounds_map_units"],
            "context_layer": {
                "dataset_id": context_product["dataset_id"],
                "source_archive_sha256": context_product["source_archive_sha256"],
                "source_release": context_product["source_release"],
                "simplification_tolerance_m": context_product["simplification_tolerance_m"],
                "components": context_product["component_count"],
                "vertices": context_product["vertex_count"],
                "triangles": context_product["triangle_count"],
                "interactive": False,
                "simulation_region_ids_added": 0,
            },
            "poland_source": "PRG ADM1 union",
            "foreign_geometry_policy": "Keep the current ADM0 outer boundaries fixed; clip each imported ADM1 set to its country geometry and assign only the resulting generalized-boundary gap to the nearest registered region. Shared region edges use the #219 simplifier.",
            "source_geometries": "Original PRG boundaries in boundaries.geojson and unsimplified projected ADM1 in source/prg; Natural Earth source EPSG:4326 in source/natural-earth/geometry. ADM1 source archives and the NUTS attribute CSV are not packaged.",
            "gap_or_overlap_audit_m2": {
                "foreign_overlap_with_poland": sum(g.intersection(display_poland).area
                                                   for g in country_geometries.values()),
                "reassigned_ne_pl_seam_m2": reassigned_seam_area,
                "coastline_discrepancy_excluded_m2": coastline_discrepancy_area,
                "tripoint_discrepancy_unassigned_m2": tripoint_discrepancy_area,
                "terrestrial_coverage_gap_m2": max(0.0, coverage_gap_area - coastline_discrepancy_area - tripoint_discrepancy_area),
                "rendered_coverage_gap_m2": coverage_gap_area,
                "rendered_coverage_excess_m2": coverage_excess_area,
                "rendered_pairwise_overlap_m2": pairwise_overlap_area,
                "country_geometry_count": len(country_geometries),
            },
        })
        if output.exists():
            backup = output.with_name(output.name + ".previous")
            if backup.exists():
                raise FileExistsError(f"Inspect or remove existing backup: {backup}")
            output.rename(backup)
            try:
                shutil.copytree(stage, output)
            except Exception:
                backup.rename(output)
                raise
            shutil.rmtree(backup)
        else:
            shutil.copytree(stage, output)
    return {"output": str(output), "regions": len(composite_map["regions"]),
            "countries": len(countries), "projected_crs": TARGET_CRS, "bounds": metadata["map_bounds"]}


def viewport_clip_audit(source_geometry, viewport_geometry) -> dict:
    omitted = source_geometry.difference(viewport_geometry)
    omitted_components = [part for part in sh.get_parts(omitted)
                          if part.geom_type in {"Polygon", "MultiPolygon"}
                          and not part.is_empty and part.area > AREA_TOLERANCE_M2]
    omitted_area_m2 = math.fsum(part.area for part in omitted_components)
    return {
        "viewport_clipped": bool(omitted_area_m2 > AREA_TOLERANCE_M2),
        "viewport_omitted_component_count": len(omitted_components),
        "viewport_omitted_area_m2": omitted_area_m2,
    }


def _geometry_row(region_id: str, geometry, administrative_area_m2: float | None = None,
                  component_cleanup: dict | None = None, viewport_clip: dict | None = None) -> dict:
    if not geometry.is_valid:
        original_area = geometry.area
        repaired = sh.make_valid(geometry)
        parts = []
        for part in sh.get_parts(repaired):
            if part.geom_type == "Polygon":
                parts.append(part)
            elif part.geom_type == "MultiPolygon":
                parts.extend(sh.get_parts(part))
        require(parts, f"Invalid composite geometry {region_id} has no polygonal repair")
        geometry = sh.union_all(parts)
        require(geometry.is_valid and not geometry.is_empty,
                f"Invalid composite geometry after repair {region_id}")
        require(abs(geometry.area - original_area) * SCALE * SCALE <= 1.0,
                f"Topology repair changed more than 1 m² in {region_id}")
    require(geometry.is_valid and not geometry.is_empty, f"Invalid composite geometry {region_id}")
    parts = [part for part in sh.get_parts(geometry)
             if part.geom_type == "Polygon" and not part.is_empty and part.area > 0]
    renderable_parts = [part for part in parts if part.area > mesh_builder.AREA_EPS]
    omitted_parts = [part for part in parts if part.area <= mesh_builder.AREA_EPS]
    require(renderable_parts,
            f"Composite geometry {region_id} has no component above the mesh area budget")
    if component_cleanup is not None:
        component_cleanup["omitted_component_count"] += len(omitted_parts)
        component_cleanup["omitted_area_m2"] += math.fsum(part.area for part in omitted_parts) * SCALE * SCALE
    geometry = renderable_parts[0] if len(renderable_parts) == 1 else sh.MultiPolygon(renderable_parts)
    # Game coordinates have Y increasing south; clockwise exterior rings in
    # this map space keep the loader's RFC 7946 winding validation consistent.
    geometry = sh.orient_polygons(geometry, exterior_cw=True)
    polygons = [dict(exterior=list(p.exterior.coords), holes=[list(r.coords) for r in p.interiors])
                for p in sh.get_parts(geometry)]
    clip = viewport_clip or {"viewport_clipped": False,
                             "viewport_omitted_component_count": 0,
                             "viewport_omitted_area_m2": 0.0}
    return {"region_id": region_id, "source_geometry_type": geometry.geom_type,
            "bbox": list(geometry.bounds),
            "projected_area_m2": geometry.area * SCALE * SCALE if administrative_area_m2 is None
            else administrative_area_m2,
            **clip,
            "polygons": polygons}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prg-dir", type=Path, required=True)
    parser.add_argument("--europe-dir", type=Path, required=True)
    parser.add_argument("--natural-earth-archive", type=Path,
                        default=ROOT / "data/raw/ne_10m_admin_0_countries.zip")
    parser.add_argument("--coastal-water-archive", type=Path,
                        help=("verified full BDOT10k source or the bundled coastal subset "
                              "(default: full source if present, otherwise subset)"))
    parser.add_argument("--adm1-dir", type=Path,
                        default=ROOT / "data/generated/natural-earth-admin1-5.1.1",
                        help="deterministic projected Neighbor ADM1 products from import_neighbor_adm1.py")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "data/generated/europe-game-5.1.1-prg-2025")
    args = parser.parse_args()
    print(json.dumps(run(args.prg_dir, args.europe_dir, args.output_dir,
                         args.natural_earth_archive, args.coastal_water_archive, args.adm1_dir), indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
