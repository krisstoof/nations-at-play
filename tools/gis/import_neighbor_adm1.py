#!/usr/bin/env python3
"""Build deterministic projected European ADM1 inputs from pinned local sources."""
from __future__ import annotations

import argparse
import csv
import hashlib
import io
import json
import math
import shutil
import tempfile
import zipfile
from pathlib import Path

import shapefile
import shapely as sh
from pyproj import Transformer
from shapely.geometry import box, mapping, shape
try:
    from tools.gis.polish_name_sources import name_source_dataset_id
except ModuleNotFoundError:
    from polish_name_sources import name_source_dataset_id

ROOT = Path(__file__).resolve().parents[2]
MANIFEST_PATH = ROOT / "data/manifests/natural-earth-admin1-5.1.1.json"
NUTS_MANIFEST_PATH = ROOT / "data/manifests/nuts-2024-adm1-register.json"
REGISTRY_PATH = ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv"
IDENTITY_EXCEPTIONS_PATH = ROOT / "docs/data/ADM1_IDENTITY_EXCEPTIONS.csv"
DEFAULT_ARCHIVE = ROOT / "data/raw/ne_10m_admin_1_states_provinces.zip"
DEFAULT_NUTS_REGISTER = ROOT / "data/raw/NUTS_AT_2024.csv"
DEFAULT_ADM0_ARCHIVE = ROOT / "data/raw/ne_10m_admin_0_countries.zip"
DEFAULT_OUTPUT = ROOT / "data/generated/natural-earth-admin1-5.1.1"
COUNTRIES = ("AT", "BY", "CZ", "DE", "LT", "RU", "SK", "UA")
NUTS_COUNTRIES = ("CZ", "DE", "LT", "SK")
EXPECTED_COUNTS = {"AT": 9, "BY": 7, "CZ": 14, "DE": 16, "LT": 10, "RU": 85, "SK": 8, "UA": 25}
SOURCE_MAX_BOUNDARY_DEVIATION_M = 125.0
SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO = 1e-5
EUROPE_VIEWPORT_LON_LAT = (-25.0, 30.0, 60.0, 72.0)


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def write_json(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(value, ensure_ascii=False, sort_keys=True,
                               separators=(",", ":")) + "\n", encoding="utf-8", newline="\n")


def read_shapefile(archive: Path, layer_name: str) -> list[tuple[dict, object]]:
    with zipfile.ZipFile(archive) as source:
        bad_member = source.testzip()
        if bad_member:
            raise ValueError(f"Corrupt ZIP member in {archive.name}: {bad_member}")
        shp = next((name for name in source.namelist() if name.endswith(layer_name + ".shp")), None)
        if shp is None:
            raise ValueError(f"Missing {layer_name}.shp in {archive.name}")
        stem = shp[:-4]
        reader = shapefile.Reader(
            shp=io.BytesIO(source.read(shp)),
            shx=io.BytesIO(source.read(stem + ".shx")),
            dbf=io.BytesIO(source.read(stem + ".dbf")),
            encoding="utf-8",
        )
        fields = [field[0] for field in reader.fields[1:]]
        rows = [(dict(zip(fields, record)), feature_shape)
                for record, feature_shape in zip(reader.records(), reader.shapes(), strict=True)]
        reader.close()
    return rows


def load_identity_exceptions(path: Path) -> dict[str, dict]:
    with path.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    expected_fields = {"country_id", "identity_dataset_id", "ne_adm1_code", "source_field",
                       "source_code", "canonical_code", "reason"}
    if not rows or set(rows[0]) != expected_fields:
        raise ValueError("Invalid neighboring ADM1 identity exception columns")
    exceptions = {}
    canonical_codes = set()
    for row in rows:
        key = row["ne_adm1_code"]
        if (row["country_id"] not in COUNTRIES
                or row["identity_dataset_id"] != MANIFEST_PATH.stem
                or row["source_field"] != "iso_3166_2"
                or any(not row[field].strip() for field in expected_fields)
                or key in exceptions
                or (row["country_id"], row["canonical_code"]) in canonical_codes):
            raise ValueError("Incomplete or duplicate neighboring ADM1 identity exception")
        exceptions[key] = row
        canonical_codes.add((row["country_id"], row["canonical_code"]))
    return exceptions


def load_registry(path: Path, exceptions_path: Path = IDENTITY_EXCEPTIONS_PATH) -> dict[str, dict]:
    with path.open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream))
    expected_fields = {"country_id", "identity_code", "identity_dataset_id", "ne_adm1_code",
                       "iso_3166_2", "local_name", "source_name", "local_name_field", "name_pl",
                       "name_pl_source_url", "administrative_unit_type", "territorial_status",
                       "territorial_note"}
    if not rows or set(rows[0]) != expected_fields:
        raise ValueError("Invalid neighboring ADM1 registry columns")
    registry = {}
    source_codes = set()
    identity_codes = set()
    exceptions = load_identity_exceptions(exceptions_path)
    used_exceptions = set()
    for row in rows:
        required_values = expected_fields.difference({"territorial_note", "name_pl_source_url"})
        if row["country_id"] not in COUNTRIES or any(not row[key].strip() for key in required_values):
            raise ValueError("Incomplete or unexpected neighboring ADM1 registry row")
        if row["country_id"] == "AT" and not row["name_pl_source_url"]:
            raise ValueError("Austria ADM1 display names need an authoritative naming source")
        name_source_dataset_id(row["name_pl_source_url"])
        identity = (row["country_id"], row["identity_code"])
        if (row["ne_adm1_code"] in source_codes or identity in identity_codes
                or row["identity_dataset_id"] not in {"nuts-2024-adm1-register", MANIFEST_PATH.stem}):
            raise ValueError("Duplicate ADM1 source or stable identity code in registry")
        if row["identity_dataset_id"] == MANIFEST_PATH.stem:
            exception = exceptions.get(row["ne_adm1_code"])
            if exception is None:
                expected_identity = row["iso_3166_2"]
            else:
                if (exception["country_id"] != row["country_id"]
                        or exception["source_code"] != row["iso_3166_2"]
                        or exception["canonical_code"] != row["identity_code"]):
                    raise ValueError(f"Natural Earth identity exception does not match {row['ne_adm1_code']}")
                expected_identity = exception["canonical_code"]
                used_exceptions.add(row["ne_adm1_code"])
            if row["identity_code"] != expected_identity:
                raise ValueError(f"Natural Earth canonical identity differs for {row['ne_adm1_code']}")
        if row["identity_dataset_id"] == "nuts-2024-adm1-register" and row["country_id"] not in NUTS_COUNTRIES:
            raise ValueError("NUTS identity is not registered for this country")
        if row["territorial_status"] not in {"standard", "de_facto_disputed"}:
            raise ValueError("Invalid ADM1 territorial status")
        if row["territorial_status"] == "de_facto_disputed" and not row["territorial_note"].strip():
            raise ValueError("Disputed ADM1 row needs a source-status note")
        source_codes.add(row["ne_adm1_code"])
        identity_codes.add(identity)
        registry[row["ne_adm1_code"]] = row
    if used_exceptions != set(exceptions):
        raise ValueError(f"Neighbor ADM1 identity exceptions were not applied: "
                         f"{sorted(set(exceptions).difference(used_exceptions))}")
    actual_counts = {country: sum(row["country_id"] == country for row in registry.values())
                     for country in COUNTRIES}
    if actual_counts != EXPECTED_COUNTS:
        raise ValueError(f"European ADM1 registry counts differ from the pinned manifest: {actual_counts}")
    return registry


def validate_nuts_register(path: Path, registry: dict[str, dict], manifest: dict) -> dict:
    actual_hash = sha256(path)
    if actual_hash != manifest["sha256"]:
        raise ValueError(f"NUTS 2024 attribute table SHA-256 mismatch: {actual_hash}")
    with path.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    if not rows or not {"CNTR_CODE", "NUTS_ID", "NAME_LATN"}.issubset(rows[0]):
        raise ValueError("NUTS 2024 attribute table is missing required columns")
    expected_codes = {country: set() for country in NUTS_COUNTRIES}
    names = {}
    for row in rows:
        country = row["CNTR_CODE"]
        if country not in expected_codes:
            continue
        code = row["NUTS_ID"]
        if (country == "DE" and len(code) == 3) or (country in {"CZ", "SK", "LT"} and len(code) == 5):
            if code in names:
                raise ValueError(f"Duplicate NUTS 2024 code {code}")
            expected_codes[country].add(code)
            names[code] = row["NAME_LATN"]
    expected_counts = manifest["expected_feature_counts"]
    for country in NUTS_COUNTRIES:
        registered = {row["identity_code"] for row in registry.values()
                      if row["country_id"] == country
                      and row["identity_dataset_id"] == manifest["dataset_id"]}
        if len(registered) != expected_counts[country] or registered != expected_codes[country]:
            raise ValueError(f"{country}: registry codes differ from dated NUTS 2024 register")
    for row in registry.values():
        if row["identity_dataset_id"] == manifest["dataset_id"]:
            if names.get(row["identity_code"]) != row["source_name"]:
                raise ValueError(f"NUTS 2024 local name differs for {row['identity_code']}")
    return {"sha256": actual_hash, "row_count": len(rows),
            "unit_counts": {country: len(expected_codes[country]) for country in NUTS_COUNTRIES}}


def validate_source_release(archive: Path, manifest: dict) -> tuple[list[tuple[dict, object]], str]:
    actual_hash = sha256(archive)
    if actual_hash != manifest["sha256"]:
        raise ValueError(f"Natural Earth ADM1 SHA-256 mismatch: {actual_hash}")
    with zipfile.ZipFile(archive) as source:
        version_file = next((name for name in source.namelist()
                             if name.lower().endswith(".version.txt")
                             or name.lower().endswith("/version.txt")
                             or name.lower() == "version.txt"), None)
        if version_file is None:
            raise ValueError("Natural Earth ADM1 archive has no VERSION.txt")
        release_text = source.read(version_file).decode("utf-8-sig").strip()
        if manifest["expected_release_marker"] not in release_text:
            raise ValueError(f"Unexpected Natural Earth ADM1 release marker: {release_text}")
    rows = read_shapefile(archive, "ne_10m_admin_1_states_provinces")
    return rows, actual_hash


def _raw_admin0_geometries(archive: Path, project) -> dict[str, object]:
    result = {}
    for attributes, feature_shape in read_shapefile(archive, "ne_10m_admin_0_countries"):
        country = str(attributes.get("ISO_A2", ""))
        if country in COUNTRIES:
            geometry = sh.transform(shape(feature_shape.__geo_interface__), project, interleaved=False)
            if not geometry.is_valid:
                original = geometry
                repaired = sh.make_valid(geometry)
                polygon_parts = []
                for part in sh.get_parts(repaired):
                    if part.geom_type == "Polygon":
                        polygon_parts.append(part)
                    elif part.geom_type == "MultiPolygon":
                        polygon_parts.extend(sh.get_parts(part))
                if not polygon_parts:
                    raise ValueError(f"Natural Earth ADM0 repair has no polygonal geometry for {country}")
                geometry = sh.union_all(polygon_parts)
                if not geometry.is_valid or sh.symmetric_difference(original, geometry).area > 1.0:
                    raise ValueError(f"Natural Earth ADM0 projection repair exceeds 1 m² for {country}")
            if geometry.is_empty or not geometry.is_valid:
                raise ValueError(f"Invalid Natural Earth ADM0 geometry for {country}")
            result[country] = geometry
    if set(result) != set(COUNTRIES):
        raise ValueError("Natural Earth ADM0 comparison set is incomplete")
    return result


def run(archive: Path = DEFAULT_ARCHIVE,
        nuts_register: Path = DEFAULT_NUTS_REGISTER,
        adm0_archive: Path = DEFAULT_ADM0_ARCHIVE,
        output: Path = DEFAULT_OUTPUT,
        manifest_path: Path = MANIFEST_PATH,
        nuts_manifest_path: Path = NUTS_MANIFEST_PATH,
        registry_path: Path = REGISTRY_PATH,
        identity_exceptions_path: Path = IDENTITY_EXCEPTIONS_PATH,
        replace_existing: bool = False) -> dict:
    archive = archive.resolve()
    nuts_register = nuts_register.resolve()
    adm0_archive = adm0_archive.resolve()
    output = output.resolve()
    manifest = read_json(manifest_path)
    nuts_manifest = read_json(nuts_manifest_path)
    registry = load_registry(registry_path, identity_exceptions_path)
    nuts_report = validate_nuts_register(nuts_register, registry, nuts_manifest)
    source_rows, source_hash = validate_source_release(archive, manifest)
    project = Transformer.from_crs(manifest["source_crs"], manifest["target_crs"],
                                   always_xy=True).transform
    adm0 = _raw_admin0_geometries(adm0_archive, project)
    viewport = sh.segmentize(box(*EUROPE_VIEWPORT_LON_LAT), 0.25)
    viewport = sh.transform(viewport, project, interleaved=False)

    excluded = {(item["country_id"], item["adm1_code"])
                for item in manifest.get("excluded_features", [])}
    seen_excluded = set()
    source_by_code = {}
    for attributes, feature_shape in source_rows:
        country = str(attributes.get("iso_a2", ""))
        source_code = str(attributes.get("adm1_code", ""))
        if country not in COUNTRIES:
            continue
        if (country, source_code) in excluded:
            seen_excluded.add((country, source_code))
            continue
        if source_code in source_by_code:
            raise ValueError(f"Duplicate Natural Earth ADM1 source code {source_code}")
        row = registry.get(source_code)
        if row is None or row["country_id"] != country:
            raise ValueError(f"Unregistered or wrong-country ADM1 source feature {source_code}")
        if str(attributes.get("iso_3166_2", "")) != row["iso_3166_2"]:
            raise ValueError(f"Natural Earth ISO 3166-2 code differs for {source_code}")
        if row["identity_dataset_id"] == nuts_manifest["dataset_id"]:
            pass
        elif str(attributes.get(row["local_name_field"], "")) != row["source_name"]:
            raise ValueError(f"Natural Earth local name differs for {source_code}")
        geometry = sh.transform(shape(feature_shape.__geo_interface__), project, interleaved=False)
        projection_repair_m2 = 0.0
        projection_repaired = False
        if not geometry.is_valid:
            original = geometry
            repaired = sh.make_valid(geometry)
            polygon_parts = []
            for part in sh.get_parts(repaired):
                if part.geom_type == "Polygon":
                    polygon_parts.append(part)
                elif part.geom_type == "MultiPolygon":
                    polygon_parts.extend(sh.get_parts(part))
            if not polygon_parts:
                raise ValueError(f"Natural Earth ADM1 repair has no polygonal geometry for {source_code}")
            geometry = sh.union_all(polygon_parts)
            projection_repair_m2 = sh.symmetric_difference(original, geometry).area
            if not geometry.is_valid or projection_repair_m2 > 1.0:
                raise ValueError(f"Natural Earth ADM1 projection repair exceeds 1 m² for {source_code}")
            projection_repaired = True
        if geometry.is_empty or not geometry.is_valid or geometry.geom_type not in {"Polygon", "MultiPolygon"}:
            raise ValueError(f"Invalid Natural Earth ADM1 geometry for {source_code}")
        source_by_code[source_code] = (row, geometry, projection_repair_m2, projection_repaired)
    if seen_excluded != excluded:
        missing_exclusions = sorted(excluded.difference(seen_excluded))
        raise ValueError(f"Declared not_applicable source features are missing: {missing_exclusions}")
    if set(source_by_code) != set(registry):
        missing = sorted(set(registry).difference(source_by_code))
        extra = sorted(set(source_by_code).difference(registry))
        raise ValueError(f"Natural Earth ADM1 registry mismatch; missing={missing}, extra={extra}")

    country_products = {}
    report = {}
    for country in COUNTRIES:
        features = [(row, geometry, repair_m2, projection_repaired)
                    for row, geometry, repair_m2, projection_repaired in source_by_code.values()
                    if row["country_id"] == country]
        features.sort(key=lambda pair: pair[0]["identity_code"])
        geometries = [geometry for _row, geometry, _repair_m2, _repaired in features]
        expected = manifest["expected_feature_counts"][country]
        if len(features) != expected or not sh.coverage_is_valid(geometries):
            raise ValueError(f"{country}: source ADM1 coverage is incomplete, overlapping or invalid")
        union = sh.union_all(geometries)
        symdiff = union.symmetric_difference(adm0[country]).area
        ratio = symdiff / adm0[country].area
        visible_source = union.intersection(viewport)
        visible_adm0 = adm0[country].intersection(viewport)
        visible_symdiff = visible_source.symmetric_difference(visible_adm0).area
        visible_ratio = visible_symdiff / visible_adm0.area
        visible_edge_deviation = sh.hausdorff_distance(
            visible_source.boundary, visible_adm0.boundary, densify=0.1)
        if ratio > SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO \
                or visible_edge_deviation > SOURCE_MAX_BOUNDARY_DEVIATION_M \
                or visible_ratio > SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO:
            raise ValueError(
                f"{country}: source ADM1/ADM0 mismatch exceeds guardrail; "
                f"national symmetric difference ratio={ratio:.9g}, "
                f"Europe window edge={visible_edge_deviation:.3f} m, "
                f"Europe window symmetric difference ratio={visible_ratio:.9g}")
        region_rows = []
        part_count = hole_count = vertex_count = 0
        for row, geometry, projection_repair_m2, projection_repaired in features:
            parts = list(sh.get_parts(geometry))
            part_count += len(parts)
            hole_count += sum(len(part.interiors) for part in parts)
            vertex_count += sum(len(part.exterior.coords) + sum(len(hole.coords) for hole in part.interiors)
                                for part in parts)
            identity_date = nuts_manifest["reference_date"] \
                if row["identity_dataset_id"] == nuts_manifest["dataset_id"] else None
            identity_hash = nuts_report["sha256"] \
                if row["identity_dataset_id"] == nuts_manifest["dataset_id"] else source_hash
            region_rows.append({
                "id": f"{country}-ADM1-{row['identity_code']}",
                "country_id": country,
                "parent_id": country,
                "admin_level": 1,
                "identity_code": row["identity_code"],
                "source_code": row["identity_code"],
                "source_code_field": "NUTS_ID" if row["identity_dataset_id"] == nuts_manifest["dataset_id"]
                else "iso_3166_2",
                "identity_dataset_id": row["identity_dataset_id"],
                "identity_reference_date": identity_date,
                "identity_registry_sha256": identity_hash,
                "ne_adm1_code": row["ne_adm1_code"],
                "iso_3166_2": row["iso_3166_2"],
                "source_name": row["source_name"],
                "source_name_field": row["local_name_field"],
                "name": row["local_name"],
                "name_pl": row["name_pl"],
                "administrative_unit_type": row["administrative_unit_type"],
                "territorial_status": row["territorial_status"],
                "territorial_note": row["territorial_note"],
                "projection_repaired": projection_repaired,
                "projection_repair_symmetric_difference_m2": projection_repair_m2,
                "bbox_m": list(geometry.bounds),
                "projected_area_m2": geometry.area,
                "geometry": mapping(geometry),
            })
        identity_dataset_id = features[0][0]["identity_dataset_id"]
        identity_date = nuts_manifest["reference_date"] \
            if identity_dataset_id == nuts_manifest["dataset_id"] else None
        identity_hash = nuts_report["sha256"] if identity_dataset_id == nuts_manifest["dataset_id"] else source_hash
        country_products[country] = {
            "schema_version": 1,
            "country_id": country,
            "dataset_id": manifest["dataset_id"],
            "source_release": manifest["source_release"],
            "source_archive_sha256": source_hash,
            "source_crs": manifest["source_crs"],
            "projected_crs": manifest["target_crs"],
            "administrative_reference_date": identity_date,
            "geometry_snapshot_date": manifest["geometry_snapshot_date"],
            "identity_dataset_id": identity_dataset_id,
            "identity_reference_date": identity_date,
            "identity_registry_sha256": identity_hash,
            "regions": region_rows,
        }
        report[country] = {
            "region_count": len(region_rows), "polygon_parts": part_count,
            "holes": hole_count, "vertices": vertex_count,
            "projection_repaired_feature_count": sum(
                row.get("projection_repaired", False) for row in region_rows),
            "maximum_projection_repair_symmetric_difference_m2": max(
                repair_m2 for _row, _geometry, repair_m2, _repaired in features),
            "source_vs_raw_adm0_national_symmetric_difference_m2": round(symdiff, 3),
            "source_vs_raw_adm0_national_symmetric_difference_ratio": ratio,
            "source_vs_raw_adm0_europe_window_symmetric_difference_m2": round(visible_symdiff, 3),
            "source_vs_raw_adm0_europe_window_symmetric_difference_ratio": visible_ratio,
            "source_vs_raw_adm0_europe_window_boundary_hausdorff_m": round(visible_edge_deviation, 3),
        }

    if output.exists():
        if not replace_existing:
            raise FileExistsError(f"Inspect or remove the existing generated ADM1 output: {output}")
        if not output.is_dir():
            raise ValueError(f"Existing ADM1 output is not a directory: {output}")
        existing_metadata_path = output / "metadata.json"
        existing_metadata = read_json(existing_metadata_path) if existing_metadata_path.is_file() else {}
        existing_countries = existing_metadata.get("country_counts", {})
        expected_existing_files = {"metadata.json", *[f"{country}.json" for country in existing_countries]}
        actual_existing_files = {path.name for path in output.iterdir() if path.is_file()}
        if (existing_metadata.get("dataset_id") != manifest["dataset_id"]
                or not isinstance(existing_countries, dict)
                or not set(existing_countries).issubset(COUNTRIES)
                or actual_existing_files != expected_existing_files
                or any(path.is_dir() for path in output.iterdir())):
            raise ValueError(f"Existing ADM1 output does not match the replaceable generated package: {output}")
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="neighbor-adm1-") as temp_name:
        stage = Path(temp_name) / "dataset"
        stage.mkdir()
        for country in COUNTRIES:
            write_json(stage / f"{country}.json", country_products[country])
        metadata = {
            "schema_version": 1,
            "dataset_id": manifest["dataset_id"],
            "source_release": manifest["source_release"],
            "source_archive_sha256": source_hash,
            "source_crs": manifest["source_crs"],
            "target_crs": manifest["target_crs"],
            "administrative_reference_date": None,
            "geometry_snapshot_date": manifest["geometry_snapshot_date"],
            "identity_registries": {
                manifest["dataset_id"]: {"sha256": source_hash, "reference_date": None},
                nuts_manifest["dataset_id"]: {"sha256": nuts_report["sha256"],
                                               "reference_date": nuts_manifest["reference_date"]},
            },
            "registry_artifact_sha256": sha256(registry_path),
            "identity_exception_register_path": identity_exceptions_path.relative_to(ROOT).as_posix(),
            "identity_exception_register_sha256": sha256(identity_exceptions_path),
            "canonical_identity_policy": "identity_code and source_code are canonical; source_ids preserve Natural Earth/NUTS values",
            "country_counts": {country: report[country]["region_count"] for country in COUNTRIES},
            "source_comparison": report,
            "excluded_source_features": manifest.get("excluded_features", []),
            "disputed_features": manifest.get("disputed_features", []),
            "source_comparison_policy": {
                "maximum_boundary_hausdorff_m": SOURCE_MAX_BOUNDARY_DEVIATION_M,
                "maximum_symmetric_difference_ratio": SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO,
            },
        }
        write_json(stage / "metadata.json", metadata)
        if output.exists():
            for product in stage.iterdir():
                shutil.copy2(product, output / product.name)
        else:
            shutil.copytree(stage, output)
    return {"output": str(output), "countries": report, "nuts_register": nuts_report,
            "excluded_source_features": manifest.get("excluded_features", [])}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, default=DEFAULT_ARCHIVE)
    parser.add_argument("--nuts-register", type=Path, default=DEFAULT_NUTS_REGISTER)
    parser.add_argument("--adm0-archive", type=Path, default=DEFAULT_ADM0_ARCHIVE)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--identity-exceptions", type=Path, default=IDENTITY_EXCEPTIONS_PATH)
    parser.add_argument("--replace-existing", action="store_true",
                        help="replace an existing generated ADM1 package after validating its contents")
    args = parser.parse_args(argv)
    try:
        report = run(args.archive, args.nuts_register, args.adm0_archive, args.output,
                     identity_exceptions_path=args.identity_exceptions,
                     replace_existing=args.replace_existing)
    except Exception as error:
        parser.exit(1, f"FAIL {error}\n")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
