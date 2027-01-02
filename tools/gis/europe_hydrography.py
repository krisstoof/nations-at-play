"""Curated, offline Europe hydrography selection and geometry simplification."""

from __future__ import annotations

import re
import unicodedata

import shapely as sh

from tools.gis import mesh_builder


RIVER_CATALOG = (
    {"id": "river-danube", "name": "Danube", "aliases": ("Danube", "Dunaj"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "river-dnieper", "name": "Dnieper", "aliases": ("Dnieper", "Dnepr", "Dnipro"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "river-don", "name": "Don", "aliases": ("Don",),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 3_000,
     "simplification_tolerance_m": 80},
    {"id": "river-elbe", "name": "Elbe", "aliases": ("Elbe", "Labe"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-loire", "name": "Loire", "aliases": ("Loire",),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-oder", "name": "Oder", "aliases": ("Oder", "Odra"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-po", "name": "Po", "aliases": ("Po", "Pad"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-rhine", "name": "Rhine", "aliases": ("Rhine", "Rhein", "Ren"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-seine", "name": "Seine", "aliases": ("Seine",),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-vistula", "name": "Vistula", "aliases": ("Vistula", "Wisła", "Wisla"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 2_500,
     "simplification_tolerance_m": 60},
    {"id": "river-volga", "name": "Volga", "aliases": ("Volga", "Волга", "Wołga", "Wołgę"),
     "minimum_length_m": 250_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
)

LAKE_CATALOG = (
    {"id": "lake-balaton", "name": "Balaton", "aliases": ("Lake Balaton", "Balaton"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "lake-geneva", "name": "Lake Geneva", "aliases": (
        "Lake Geneva", "Geneva", "Lac Léman", "Leman", "Jezioro Genewskie"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "lake-ladoga", "name": "Lake Ladoga", "aliases": ("Lake Ladoga", "Ladoga", "Ładoga"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "lake-mamry", "name": "Mamry", "aliases": (
        "Mamry", "Lake Mamry", "Mamry Małe", "Dargin", "Kisajno", "Dobskie Jezioro",
        "Święcajty", "Swiecajty", "Kirsajty"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 1_500,
     "simplification_tolerance_m": 20},
    {"id": "lake-onega", "name": "Lake Onega", "aliases": ("Lake Onega", "Onega"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "lake-peipus", "name": "Lake Peipus", "aliases": (
        "Lake Peipus", "Peipus", "Peipsi", "Pejpus", "Chudskoe Ozero"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
    {"id": "lake-sniardwy", "name": "Śniardwy", "aliases": ("Śniardwy", "Sniardwy", "Lake Śniardwy"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 1_500,
     "simplification_tolerance_m": 20},
    {"id": "lake-vanern", "name": "Lake Vänern", "aliases": ("Lake Vänern", "Vänern", "Vanern"),
     "minimum_area_m2": 40_000_000, "show_at_or_below_m_per_pixel": 4_500,
     "simplification_tolerance_m": 100},
)


def _key(value: str) -> str:
    normalized = unicodedata.normalize("NFC", unicodedata.normalize("NFKC", value).casefold())
    return " ".join(re.findall(r"[^\W_]+", normalized, flags=re.UNICODE))


def _catalog_lookup(catalog: tuple[dict, ...]) -> dict[str, dict]:
    lookup = {}
    for entry in catalog:
        for alias in entry["aliases"]:
            key = _key(alias)
            if key:
                lookup[key] = entry
    return lookup


def _line_parts(geometry) -> list:
    if geometry.is_empty:
        return []
    if geometry.geom_type == "LineString":
        return [geometry]
    if geometry.geom_type in ("MultiLineString", "GeometryCollection"):
        return [part for part in sh.get_parts(geometry)
                if part.geom_type == "LineString" and not part.is_empty]
    return []


def _polygon_parts(geometry) -> list:
    if geometry.is_empty:
        return []
    if geometry.geom_type == "Polygon":
        return [geometry]
    if geometry.geom_type in ("MultiPolygon", "GeometryCollection"):
        return [part for part in sh.get_parts(geometry)
                if part.geom_type == "Polygon" and not part.is_empty]
    return []


def _record_entry(record: dict, lookup: dict[str, dict]):
    values = [record.get("name", ""), *record.get("names", [])]
    for value in values:
        key = _key(str(value))
        entry = lookup.get(key) if key else None
        if entry is not None:
            return entry
    return None


def _local_ring(ring, to_local) -> list[list[float]]:
    return [[round(float(x), 5), round(float(y), 5)] for x, y in (to_local(point) for point in ring.coords)]


def build_hydrography_product(river_records: list[dict], lake_records: list[dict], clip_geometry,
                              to_local=None, projected_crs: str = "EPSG:3035",
                              river_clip_geometry=None, lake_exclusion_geometry=None) -> dict:
    """Select curated rivers and lakes, simplify in metres, then clip to map extent.

    Input geometry must already use the projected metric CRS. ``to_local`` converts
    projected coordinate pairs into the game's local map units after clipping.
    """
    if to_local is None:
        to_local = lambda point: point
    river_clip = clip_geometry if river_clip_geometry is None else clip_geometry.intersection(
        river_clip_geometry)
    lake_clip = clip_geometry if lake_exclusion_geometry is None else clip_geometry.difference(
        lake_exclusion_geometry)
    # The continental local coordinate extent is large. Mesh vertices are
    # rebased into small batches and allow the same 1 m float32 budget as map meshes.
    mesh_builder.POSITION_EPS = max(mesh_builder.POSITION_EPS, 0.001)
    rivers_by_id: dict[str, list[dict]] = {}
    river_lookup = _catalog_lookup(RIVER_CATALOG)
    for record in river_records:
        entry = _record_entry(record, river_lookup)
        if entry is not None:
            rivers_by_id.setdefault(entry["id"], []).append(record)

    rivers = []
    river_by_id = {entry["id"]: entry for entry in RIVER_CATALOG}
    for river_id in sorted(rivers_by_id):
        entry = river_by_id[river_id]
        records = rivers_by_id[river_id]
        original_lines = [line for record in records for line in _line_parts(record["geometry"])]
        if not original_lines:
            continue
        merged = sh.line_merge(sh.union_all(original_lines))
        original_length = float(sh.length(merged))
        if original_length < entry["minimum_length_m"]:
            continue
        simplified = sh.simplify(merged, entry["simplification_tolerance_m"], preserve_topology=True)
        clipped = simplified.intersection(river_clip)
        coordinates = []
        for line in _line_parts(clipped):
            points = [to_local(point) for point in line.coords]
            if len(points) >= 2:
                coordinates.append([[round(float(x), 5), round(float(y), 5)] for x, y in points])
        if coordinates:
            rivers.append({"id": river_id, "name": entry["name"],
                           "source_ids": sorted(str(record.get("source_id", "")) for record in records),
                           "length_m": round(original_length, 2),
                           "show_at_or_below_m_per_pixel": entry["show_at_or_below_m_per_pixel"],
                           "simplification_tolerance_m": entry["simplification_tolerance_m"],
                           "geometry": coordinates})

    lakes_by_id: dict[str, list[dict]] = {}
    lake_lookup = _catalog_lookup(LAKE_CATALOG)
    for record in lake_records:
        entry = _record_entry(record, lake_lookup)
        if entry is not None:
            lakes_by_id.setdefault(entry["id"], []).append(record)

    lakes = []
    lake_by_id = {entry["id"]: entry for entry in LAKE_CATALOG}
    for lake_id in sorted(lakes_by_id):
        entry = lake_by_id[lake_id]
        records = lakes_by_id[lake_id]
        polygons = [part for record in records for part in _polygon_parts(record["geometry"])]
        if not polygons:
            continue
        merged = sh.union_all(polygons)
        original_area = float(sh.area(merged))
        if original_area < entry["minimum_area_m2"]:
            continue
        simplified = sh.simplify(merged, entry["simplification_tolerance_m"], preserve_topology=True)
        clipped = simplified.intersection(lake_clip)
        geometry = []
        for component_index, polygon in enumerate(_polygon_parts(clipped)):
            exterior = _local_ring(polygon.exterior, to_local)
            holes = [_local_ring(ring, to_local) for ring in polygon.interiors]
            mesh, _ = mesh_builder.component({"exterior": exterior, "holes": holes},
                                              component_index, lake_id)
            geometry.append({"exterior": exterior, "holes": holes, "mesh": mesh})
        if geometry:
            lakes.append({"id": lake_id, "name": entry["name"],
                          "source_ids": sorted(str(record.get("source_id", "")) for record in records),
                          "area_m2": round(original_area, 2),
                          "show_at_or_below_m_per_pixel": entry["show_at_or_below_m_per_pixel"],
                          "simplification_tolerance_m": entry["simplification_tolerance_m"],
                          "geometry": geometry})

    return {"schema_version": 1, "projected_crs": projected_crs,
            "geometry_policy": "Named curated features only; simplify merged projected geometry before map-extent clipping.",
            "river_selection_rule": "Curated major rivers with a source-record name match and at least 250 km total source length.",
            "lake_selection_rule": "Curated characteristic lakes with a source-record name match and at least 40 km² total source area.",
            "rivers": rivers, "lakes": lakes}
