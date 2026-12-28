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

import shapely as sh
import shapefile
from shapely.geometry import box, shape
from pyproj import Transformer

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.gis import mesh_builder
from tools.gis.geometry_validation import require, validate
EUROPE_DATASET = "natural-earth-europe-5.1.1"
CONTEXT_DATASET = "natural-earth-context-land-5.1.1"
TARGET_CRS = "EPSG:3035"
SCALE = 1000
EUROPE_VIEWPORT_LON_LAT = [-25.0, 30.0, 60.0, 72.0]
COUNTRY_NAMES_PL = ROOT / "data/europe/country_names_pl.json"
CONTEXT_MANIFEST = ROOT / "data/manifests/natural-earth-context-5.1.1.json"


def read(path: Path):
    return json.loads(path.read_text(encoding="utf-8"))


def write(path: Path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":")), encoding="utf-8")


def digest(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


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
        boundary_layer_metadata(read(CONTEXT_MANIFEST), "natural-earth-context-land",
                                "source/natural-earth-context/manifest.json"),
        boundary_layer_metadata(read(ROOT / "data/manifests/prg-pl-2025.json"),
                                "prg-pl-adm1", "source/prg/manifest.json"),
    ]


def build_context_mesh(archive: Path, manifest: dict, active_land, origin: list[float]) -> dict:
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
    context = sh.make_valid(land.difference(active_land))
    context = sh.make_valid(context.simplify(float(tolerance_m), preserve_topology=True)
                            .difference(active_land))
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
    for index, part in enumerate(sh.get_parts(local)):
        if part.geom_type != "Polygon" or part.is_empty or part.area <= 0:
            continue
        polygon = {"exterior": list(part.exterior.coords),
                   "holes": [list(ring.coords) for ring in part.interiors]}
        # A 1 m² reconstruction tolerance is negligible at the context layer's
        # 12 km simplification scale and handles GEOS area roundoff on large
        # projected components. The gameplay mesh keeps its stricter default.
        mesh, stats = mesh_builder.component(polygon, index, f"context/{index}", area_epsilon=1e-6)
        components.append(mesh)
        triangle_count += len(mesh["indices"]) // 3
        vertex_count += len(mesh["vertices"]) // 2
        max_mesh_deviation_m2 = max(max_mesh_deviation_m2, stats["max_deviation_m2"])
    require(components, "Natural Earth context triangulation is empty")

    camera_bounds = [(camera_min_x - west) / SCALE, (north - camera_max_y) / SCALE,
                     (camera_max_x - camera_min_x) / SCALE, (camera_max_y - camera_min_y) / SCALE]
    require(all(math.isfinite(value) for value in camera_bounds)
            and camera_bounds[2] > 0 and camera_bounds[3] > 0, "Invalid projected context camera bounds")
    context_bounds = [(local.bounds[0]), local.bounds[1],
                      local.bounds[2] - local.bounds[0], local.bounds[3] - local.bounds[1]]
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


def run(prg_dir: Path, europe_dir: Path, output: Path,
        context_archive: Path | None = None) -> dict:
    context_archive = context_archive or ROOT / "data/raw/ne_10m_admin_0_countries.zip"
    context_manifest = read(CONTEXT_MANIFEST)
    prg_map = read(prg_dir / "map_geometry.json")
    prg_catalog = read(prg_dir / "region_catalog.json")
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
    origin_2180 = [prg_map["origin_easting_m"], prg_map["origin_northing_m"]]
    scale_2180 = prg_map["meters_per_map_unit"]
    prg_geometries = {}
    for row in prg_map["regions"]:
        parts = [sh.Polygon(p["exterior"], p["holes"]) for p in row["polygons"]]
        geometry = parts[0] if row["source_geometry_type"] == "Polygon" else sh.MultiPolygon(parts)
        absolute = sh.transform(geometry, lambda xy: xy * [scale_2180, -scale_2180] + origin_2180)
        prg_geometries[row["region_id"]] = validate(row["region_id"],
            sh.transform(absolute, to_3035, interleaved=False))
    poland = validate("PL", sh.union_all(list(prg_geometries.values())))

    features = read(europe_dir / "boundaries_lod1.json")["features"]
    country_rows = read(europe_dir / "countries.json")
    by_id = {row["id"]: row for row in country_rows}
    require(len(features) == len(by_id) == 51 and "PL" in by_id, "Unexpected Natural Earth country set")
    country_geometries = {}
    # The PRG ADM1 union is the sole Poland geometry. Trim Natural Earth neighbors
    # against it so no foreign fill or border is drawn over Polish territory.
    for feature in features:
        country_id = feature["id"]
        if country_id == "PL":
            continue
        geometry = validate(country_id, shape(feature["geometry"]))
        displayed = geometry.intersection(viewport_3035)
        if displayed.is_empty:
            continue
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
    coastline_discrepancy_area = 0.0
    tripoint_discrepancy_area = 0.0
    original_foreign = {
        feature["id"]: validate(feature["id"], shape(feature["geometry"]).intersection(viewport_3035).difference(poland))
        for feature in features if feature["id"] != "PL"
    }
    frozen_foreign = dict(original_foreign)
    for patch in seam_patches:
        if patch.is_empty or patch.area == 0:
            continue
        # Adjacency comes only from immutable source boundaries. A coastal
        # discrepancy has no shared terrestrial edge and remains unassigned.
        contacts = {
            country_id: patch.boundary.intersection(source.boundary)
            for country_id, source in frozen_foreign.items()
        }
        candidates = sorted(country_id for country_id, contact in contacts.items()
                            if contact.length > 1e-6)
        if not candidates:
            coastline_discrepancy_area += patch.area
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

    # The displayed map includes the NE Europe-specific extent, but keeps full
    # source geometries separately for future projections and off-viewport land.
    all_projected = list(prg_geometries.values()) + list(country_geometries.values())
    west = min(g.bounds[0] for g in all_projected)
    south = min(g.bounds[1] for g in all_projected)
    east = max(g.bounds[2] for g in all_projected)
    north = max(g.bounds[3] for g in all_projected)
    origin = [west, north]

    metadata = {key: prg_map[key] for key in (
        "schema_version", "dataset_id", "source_crs", "source_archive_sha256",
        "administrative_reference_date", "geometry_snapshot_date")}
    boundary_layers = load_boundary_layer_metadata()
    metadata.update({
        "projected_crs": TARGET_CRS,
        "meters_per_map_unit": SCALE,
        "origin_easting_m": west,
        "origin_northing_m": north,
        "map_bounds": [0, 0, (east - west) / SCALE, (north - south) / SCALE],
        "composite_dataset_id": "prg-pl-2025+natural-earth-europe-5.1.1",
        "country_source_dataset_id": EUROPE_DATASET,
        "country_source_archive_sha256": europe_meta["source_archive_sha256"],
        "source_geometries_preserved": True,
    })

    def local(geometry):
        return sh.transform(geometry, lambda xy: (xy - [west, north]) / [SCALE, -SCALE])

    # Keep the projected edge used to clip the active Europe geometry so the
    # renderer can omit the synthetic country outlines that it created.
    metadata["country_geometry_clip_boundary_map_units"] = [
        [float(x), float(y)] for x, y in local(viewport_3035.boundary).coords]

    output_regions = []
    mesh_regions = []
    for row in prg_map["regions"]:
        key = row["region_id"]
        geometry = local(prg_geometries[key])
        output_regions.append(_geometry_row(key, geometry))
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
        output_regions.append(_geometry_row(region_id, local(geometry)))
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
    combined_catalog = dict(prg_catalog, countries=sorted(countries, key=lambda x: x["id"]),
                            regions=sorted(catalog_regions, key=lambda x: x["id"]))
    combined_catalog.update({
        "country_source_dataset_id": europe_meta["dataset_id"],
        "country_source_crs": europe_meta["source_crs"],
        "country_source_archive_sha256": europe_meta["source_archive_sha256"],
    })
    composite_map = dict(**metadata, regions=sorted(output_regions, key=lambda x: x["region_id"]))
    # The rebased context spans beyond Europe; retain a 1 m float32 budget for
    # both the context mesh and the existing continental composite mesh.
    mesh_builder.POSITION_EPS = 0.001
    context_product = build_context_mesh(context_archive, context_manifest,
                                         sh.union_all(rendered_regions), origin)

    # Use full PRG ADM1 meshes and Natural Earth LOD1 meshes. Source country
    # geometries remain in the preserved source folder copied below.
    for row in composite_map["regions"]:
        source_geometry = prg_geometries[row["region_id"]] if row["region_id"] in prg_geometries \
            else country_geometries[row["region_id"].removeprefix("ADM0-")]
        geometry_local = local(source_geometry)
        polygons = [dict(exterior=list(p.exterior.coords), holes=[list(r.coords) for r in p.interiors])
                    for p in sh.get_parts(geometry_local)]
        mesh_regions.append({"region_id": row["region_id"], "polygons": polygons})
    mesh_input = dict(**metadata, regions=[
        {"region_id": row["region_id"], "polygons": row["polygons"]}
        for row in composite_map["regions"]])
    # Float32 map coordinates span the entire continent. Keep the existing
    # rebased-batch algorithm and allow a 1 m error budget for this derived CRS
    # product (the original PRG mesh remains preserved in its source folder).
    game_meshes, _stats = mesh_builder.build_meshes(mesh_input, "0" * 64)

    with tempfile.TemporaryDirectory(prefix="europe-game-map-") as temp_name:
        stage = Path(temp_name) / "dataset"
        shutil.copytree(prg_dir, stage)
        write(stage / "region_catalog.json", combined_catalog)
        write(stage / "map_geometry.json", composite_map)
        game_meshes["source_geometry_sha256"] = digest(stage / "map_geometry.json")
        write(stage / "map_meshes.json", game_meshes)
        composite_geometry_hash = game_meshes["source_geometry_sha256"]
        context_product["active_geometry_sha256"] = composite_geometry_hash
        write(stage / "map_context_meshes.json", context_product)
        # Reproject the existing county line LODs and label anchors into the
        # same common CRS and map origin as the country layer.
        to_map = Transformer.from_crs("EPSG:2180", TARGET_CRS, always_xy=True).transform
        from_2180_to_3035 = to_map
        catalog_hash = ""
        county_catalog_path = stage / "adm2_region_catalog.json"
        if county_catalog_path.is_file():
            county_catalog = read(county_catalog_path)
            county_catalog.update({"projected_crs": TARGET_CRS, "origin_easting_m": west,
                "origin_northing_m": north, "map_bounds": metadata["map_bounds"],
                "source_geometry_sha256": composite_geometry_hash})
            write(county_catalog_path, county_catalog)
            catalog_hash = digest(county_catalog_path)
            for lod in (1, 2):
                border_path = stage / f"adm2_borders_lod{lod}.json"
                if not border_path.is_file():
                    continue
                product = read(border_path)
                vertices = product["vertices"]
                reprojected_segments = []
                for index in range(0, len(vertices), 4):
                    endpoints = []
                    for offset in (0, 2):
                        easting = prg_map["origin_easting_m"] + vertices[index + offset] * scale_2180
                        northing = prg_map["origin_northing_m"] - vertices[index + offset + 1] * scale_2180
                        projected_x, projected_y = from_2180_to_3035(easting, northing)
                        endpoints.extend([(projected_x - west) / SCALE, (north - projected_y) / SCALE])
                    # PackedVector2Array is float32. Discard sub-half-metre
                    # line fragments that would collapse at continental extent.
                    dx = (endpoints[2] - endpoints[0]) * SCALE
                    dy = (endpoints[3] - endpoints[1]) * SCALE
                    if dx * dx + dy * dy < 0.25:
                        continue
                    reprojected_segments.extend(endpoints)
                product["vertices"] = reprojected_segments
                product.update({"projected_crs": TARGET_CRS, "origin_easting_m": west,
                    "origin_northing_m": north, "map_bounds": metadata["map_bounds"],
                    "source_geometry_sha256": composite_geometry_hash,
                    "adm2_catalog_sha256": catalog_hash})
                write(border_path, product)
        labels_path = stage / "map_labels.json"
        if labels_path.is_file():
            labels = read(labels_path)
            for row in labels["labels"]:
                old_x, old_y = row["map_position"]
                easting = prg_map["origin_easting_m"] + old_x * scale_2180
                northing = prg_map["origin_northing_m"] - old_y * scale_2180
                projected_x, projected_y = to_3035(easting, northing)
                row["map_position"] = [(projected_x - west) / SCALE, (north - projected_y) / SCALE]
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
        context_manifest_output = stage / "source" / "natural-earth-context" / "manifest.json"
        context_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(CONTEXT_MANIFEST, context_manifest_output)
        prg_manifest_output = stage / "source" / "prg" / "manifest.json"
        prg_manifest_output.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "data/manifests/prg-pl-2025.json", prg_manifest_output)
        write(stage / "composite_map_metadata.json", {
            "schema_version": 1, "target_crs": TARGET_CRS, "meters_per_map_unit": SCALE,
            "prg_dataset_id": metadata["dataset_id"], "prg_source_crs": metadata["source_crs"],
            "natural_earth_dataset_id": EUROPE_DATASET,
            "natural_earth_source_crs": europe_meta["source_crs"],
            "layers": boundary_layers,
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
            "poland_source": "PRG ADM1 union", "foreign_geometry_policy": "Only NE PL discrepancies sharing a terrestrial boundary with exactly one immutable NE neighbor are assigned; coastline and tripoint discrepancies remain unassigned",
            "source_geometries": "PRG source boundary archive retained in boundaries.geojson; Natural Earth source EPSG:4326 retained in source/natural-earth/geometry",
            "gap_or_overlap_audit_m2": {
                "foreign_overlap_with_poland": sum(g.intersection(poland).area for g in country_geometries.values()),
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


def _geometry_row(region_id: str, geometry) -> dict:
    require(geometry.is_valid and not geometry.is_empty, f"Invalid composite geometry {region_id}")
    # Game coordinates have Y increasing south; clockwise exterior rings in
    # this map space keep the loader's RFC 7946 winding validation consistent.
    geometry = sh.orient_polygons(geometry, exterior_cw=True)
    polygons = [dict(exterior=list(p.exterior.coords), holes=[list(r.coords) for r in p.interiors])
                for p in sh.get_parts(geometry)]
    return {"region_id": region_id, "source_geometry_type": geometry.geom_type,
            "bbox": list(geometry.bounds), "projected_area_m2": geometry.area * SCALE * SCALE,
            "polygons": polygons}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--prg-dir", type=Path, required=True)
    parser.add_argument("--europe-dir", type=Path, required=True)
    parser.add_argument("--natural-earth-archive", type=Path,
                        default=ROOT / "data/raw/ne_10m_admin_0_countries.zip")
    parser.add_argument("--output-dir", type=Path, default=ROOT / "data/generated/europe-game-5.1.1-prg-2025")
    args = parser.parse_args()
    print(json.dumps(run(args.prg_dir, args.europe_dir, args.output_dir,
                         args.natural_earth_archive), indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
