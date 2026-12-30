"""RFC 7946 and common-origin game coordinates."""
from datetime import date
import re

import numpy as np
from pyproj import Transformer
import shapely as sh
from shapely.geometry import shape, mapping

from tools.gis.geometry_validation import require, validate

PROJECTED = "EPSG:2180"
SCALE = 1000


def transform(g, source, target):
    operation = Transformer.from_crs(source, target, always_xy=True)
    return sh.transform(g, operation.transform, interleaved=False)


def feature(properties, geometry, crs):
    key = properties["region_id"]
    geographic = sh.orient_polygons(transform(validate(key, geometry), crs, "EPSG:4326"))
    validate(key, geographic)
    return dict(type="Feature", id=key, properties=properties, geometry=mapping(geographic))


def project_collection(collection):
    require(collection["type"] == "FeatureCollection" and "crs" not in collection, "Expected RFC 7946")
    projected = {}
    for item in collection["features"]:
        key = item["id"]
        require(key not in projected and key == item["properties"]["region_id"], f"Duplicate/bad ID {key}")
        raw = item["geometry"]
        groups = [raw["coordinates"]] if raw["type"] == "Polygon" else raw["coordinates"]
        for rings in groups:
            for ring in rings:
                require(len(ring) >= 4 and ring[0] == ring[-1], f"{key}: unclosed ring")
        geo = validate(key, shape(raw))
        require(sh.orient_polygons(geo).equals_exact(geo, 0), f"{key}: invalid winding")
        projected[key] = validate(key, transform(geo, "EPSG:4326", PROJECTED))
    return projected


def game_map(projected, metadata):
    require(type(metadata.get("schema_version")) is int and metadata["schema_version"] == 1,
            "Expected schema version 1")
    for field in ("dataset_id", "source_crs", "source_archive_sha256"):
        require(isinstance(metadata.get(field), str) and metadata[field].strip(), f"Invalid {field}")
    require(re.fullmatch(r"[a-fA-F0-9]{64}", metadata["source_archive_sha256"]), "Invalid archive hash")
    for field in ("administrative_reference_date", "geometry_snapshot_date"):
        require(field in metadata, f"Missing {field}")
        value = metadata[field]
        if field == "geometry_snapshot_date" and value is None:
            continue
        require(isinstance(value, str) and date.fromisoformat(value).isoformat() == value, f"Invalid {field}")
    west, south, east, north = sh.total_bounds(list(projected.values()))
    regions = []
    for key, g in sorted(projected.items()):
        local = sh.transform(g, lambda xy: (xy - [west, north]) / [SCALE, -SCALE])
        local = sh.orient_polygons(local, exterior_cw=True)
        validate(key, local)
        polygons = [dict(exterior=list(p.exterior.coords),
                         holes=[list(r.coords) for r in p.interiors]) for p in sh.get_parts(local)]
        regions.append(dict(region_id=key, source_geometry_type=g.geom_type, bbox=local.bounds,
                            projected_area_m2=g.area, polygons=polygons))
    return dict(**metadata, projected_crs=PROJECTED, meters_per_map_unit=SCALE,
                origin_easting_m=west, origin_northing_m=north,
                map_bounds=[0, 0, (east-west)/SCALE, (north-south)/SCALE], regions=regions)


def reconstruct(data):
    origin = [data["origin_easting_m"], data["origin_northing_m"]]
    scale = data["meters_per_map_unit"]
    regions = {}
    boxes = []
    for entry in data["regions"]:
        key = entry["region_id"]
        parts = []
        for p in entry["polygons"]:
            for ring in [p["exterior"], *p["holes"]]:
                require(len(ring) >= 4 and ring[0] == ring[-1], f"{key}: malformed ring")
            parts.append(sh.Polygon(p["exterior"], p["holes"]))
        g = parts[0] if entry["source_geometry_type"] == "Polygon" else sh.MultiPolygon(parts)
        require(key not in regions and list(g.bounds) == entry["bbox"], f"{key}: duplicate or bad bounds")
        boxes.append(g.bounds)
        regions[key] = validate(key, sh.transform(g, lambda xy: xy * [scale, -scale] + origin))
    bounds = np.array(boxes)
    require([*bounds.min(axis=0)[:2], *bounds.max(axis=0)[2:]] == data["map_bounds"], "Map bounds")
    return regions
