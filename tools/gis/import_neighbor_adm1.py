#!/usr/bin/env python3
"""Build deterministic projected DE/CZ/SK ADM1 inputs from pinned local sources."""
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
from shapely.geometry import mapping, shape

ROOT = Path(__file__).resolve().parents[2]
MANIFEST_PATH = ROOT / "data/manifests/natural-earth-admin1-5.1.1.json"
NUTS_MANIFEST_PATH = ROOT / "data/manifests/nuts-2024-adm1-register.json"
REGISTRY_PATH = ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv"
DEFAULT_ARCHIVE = ROOT / "data/raw/ne_10m_admin_1_states_provinces.zip"
DEFAULT_NUTS_REGISTER = ROOT / "data/raw/NUTS_AT_2024.csv"
DEFAULT_ADM0_ARCHIVE = ROOT / "data/raw/ne_10m_admin_0_countries.zip"
DEFAULT_OUTPUT = ROOT / "data/generated/natural-earth-admin1-5.1.1"
COUNTRIES = ("CZ", "DE", "SK")
SOURCE_MAX_BOUNDARY_DEVIATION_M = 125.0
SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO = 1e-5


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


def load_registry(path: Path) -> dict[str, dict]:
    with path.open(encoding="utf-8", newline="") as stream:
        rows = list(csv.DictReader(stream))
    expected_fields = {"country_id", "nuts_2024_code", "ne_adm1_code", "iso_3166_2",
                       "local_name", "name_pl", "administrative_unit_type"}
    if not rows or set(rows[0]) != expected_fields:
        raise ValueError("Invalid neighboring ADM1 registry columns")
    registry = {}
    source_codes = set()
    nuts_codes = set()
    for row in rows:
        if row["country_id"] not in COUNTRIES or any(not row[key].strip() for key in expected_fields):
            raise ValueError("Incomplete or unexpected neighboring ADM1 registry row")
        if row["ne_adm1_code"] in source_codes or row["nuts_2024_code"] in nuts_codes:
            raise ValueError("Duplicate ADM1 source or NUTS code in registry")
        source_codes.add(row["ne_adm1_code"])
        nuts_codes.add(row["nuts_2024_code"])
        registry[row["ne_adm1_code"]] = row
    if len(registry) != sum({"DE": 16, "CZ": 14, "SK": 8}.values()):
        raise ValueError(f"Expected 38 registered neighboring ADM1 units, found {len(registry)}")
    return registry


def validate_nuts_register(path: Path, registry: dict[str, dict], manifest: dict) -> dict:
    actual_hash = sha256(path)
    if actual_hash != manifest["sha256"]:
        raise ValueError(f"NUTS 2024 attribute table SHA-256 mismatch: {actual_hash}")
    with path.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    if not rows or not {"CNTR_CODE", "NUTS_ID", "NAME_LATN"}.issubset(rows[0]):
        raise ValueError("NUTS 2024 attribute table is missing required columns")
    expected_codes = {country: set() for country in COUNTRIES}
    names = {}
    for row in rows:
        country = row["CNTR_CODE"]
        if country not in expected_codes:
            continue
        code = row["NUTS_ID"]
        if (country == "DE" and len(code) == 3) or (country in {"CZ", "SK"} and len(code) == 5):
            if code in names:
                raise ValueError(f"Duplicate NUTS 2024 code {code}")
            expected_codes[country].add(code)
            names[code] = row["NAME_LATN"]
    expected_counts = manifest["expected_feature_counts"]
    for country in COUNTRIES:
        registered = {row["nuts_2024_code"] for row in registry.values()
                      if row["country_id"] == country}
        if len(registered) != expected_counts[country] or registered != expected_codes[country]:
            raise ValueError(f"{country}: registry codes differ from dated NUTS 2024 register")
    for row in registry.values():
        if names.get(row["nuts_2024_code"]) != row["local_name"]:
            raise ValueError(f"NUTS 2024 local name differs for {row['nuts_2024_code']}")
    return {"sha256": actual_hash, "row_count": len(rows),
            "unit_counts": {country: len(expected_codes[country]) for country in COUNTRIES}}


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
        registry_path: Path = REGISTRY_PATH) -> dict:
    archive = archive.resolve()
    nuts_register = nuts_register.resolve()
    adm0_archive = adm0_archive.resolve()
    output = output.resolve()
    manifest = read_json(manifest_path)
    nuts_manifest = read_json(nuts_manifest_path)
    registry = load_registry(registry_path)
    nuts_report = validate_nuts_register(nuts_register, registry, nuts_manifest)
    source_rows, source_hash = validate_source_release(archive, manifest)
    project = Transformer.from_crs(manifest["source_crs"], manifest["target_crs"],
                                   always_xy=True).transform
    adm0 = _raw_admin0_geometries(adm0_archive, project)

    source_by_code = {}
    for attributes, feature_shape in source_rows:
        country = str(attributes.get("iso_a2", ""))
        source_code = str(attributes.get("adm1_code", ""))
        if country not in COUNTRIES:
            continue
        if source_code in source_by_code:
            raise ValueError(f"Duplicate Natural Earth ADM1 source code {source_code}")
        row = registry.get(source_code)
        if row is None or row["country_id"] != country:
            raise ValueError(f"Unregistered or wrong-country ADM1 source feature {source_code}")
        if str(attributes.get("iso_3166_2", "")) != row["iso_3166_2"]:
            raise ValueError(f"Natural Earth ISO 3166-2 code differs for {source_code}")
        geometry = sh.transform(shape(feature_shape.__geo_interface__), project, interleaved=False)
        if geometry.is_empty or not geometry.is_valid or geometry.geom_type not in {"Polygon", "MultiPolygon"}:
            raise ValueError(f"Invalid Natural Earth ADM1 geometry for {source_code}")
        source_by_code[source_code] = (row, geometry)
    if set(source_by_code) != set(registry):
        missing = sorted(set(registry).difference(source_by_code))
        extra = sorted(set(source_by_code).difference(registry))
        raise ValueError(f"Natural Earth ADM1 registry mismatch; missing={missing}, extra={extra}")

    country_products = {}
    report = {}
    for country in COUNTRIES:
        features = [(row, geometry) for row, geometry in source_by_code.values()
                    if row["country_id"] == country]
        features.sort(key=lambda pair: pair[0]["nuts_2024_code"])
        geometries = [geometry for _row, geometry in features]
        expected = manifest["expected_feature_counts"][country]
        if len(features) != expected or not sh.coverage_is_valid(geometries):
            raise ValueError(f"{country}: source ADM1 coverage is incomplete, overlapping or invalid")
        union = sh.union_all(geometries)
        symdiff = union.symmetric_difference(adm0[country]).area
        edge_deviation = sh.hausdorff_distance(union.boundary, adm0[country].boundary, densify=0.1)
        ratio = symdiff / adm0[country].area
        if edge_deviation > SOURCE_MAX_BOUNDARY_DEVIATION_M \
                or ratio > SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO:
            raise ValueError(f"{country}: source ADM1/ADM0 mismatch exceeds guardrail")
        region_rows = []
        part_count = hole_count = vertex_count = 0
        for row, geometry in features:
            parts = list(sh.get_parts(geometry))
            part_count += len(parts)
            hole_count += sum(len(part.interiors) for part in parts)
            vertex_count += sum(len(part.exterior.coords) + sum(len(hole.coords) for hole in part.interiors)
                                for part in parts)
            region_rows.append({
                "id": f"{country}-ADM1-{row['nuts_2024_code']}",
                "country_id": country,
                "parent_id": country,
                "admin_level": 1,
                "source_code": row["nuts_2024_code"],
                "ne_adm1_code": row["ne_adm1_code"],
                "iso_3166_2": row["iso_3166_2"],
                "name": row["local_name"],
                "name_pl": row["name_pl"],
                "administrative_unit_type": row["administrative_unit_type"],
                "bbox_m": list(geometry.bounds),
                "projected_area_m2": geometry.area,
                "geometry": mapping(geometry),
            })
        country_products[country] = {
            "schema_version": 1,
            "country_id": country,
            "dataset_id": manifest["dataset_id"],
            "source_release": manifest["source_release"],
            "source_archive_sha256": source_hash,
            "source_crs": manifest["source_crs"],
            "projected_crs": manifest["target_crs"],
            "administrative_reference_date": nuts_manifest["reference_date"],
            "geometry_snapshot_date": manifest["geometry_snapshot_date"],
            "registry_dataset_id": nuts_manifest["dataset_id"],
            "registry_sha256": nuts_report["sha256"],
            "regions": region_rows,
        }
        report[country] = {
            "region_count": len(region_rows), "polygon_parts": part_count,
            "holes": hole_count, "vertices": vertex_count,
            "source_vs_raw_adm0_symmetric_difference_m2": round(symdiff, 3),
            "source_vs_raw_adm0_boundary_hausdorff_m": round(edge_deviation, 3),
            "source_vs_raw_adm0_symmetric_difference_ratio": ratio,
        }

    if output.exists():
        raise FileExistsError(f"Inspect or remove the existing generated ADM1 output: {output}")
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
            "administrative_reference_date": nuts_manifest["reference_date"],
            "geometry_snapshot_date": manifest["geometry_snapshot_date"],
            "registry_dataset_id": nuts_manifest["dataset_id"],
            "registry_sha256": nuts_report["sha256"],
            "registry_artifact_sha256": sha256(registry_path),
            "country_counts": {country: report[country]["region_count"] for country in COUNTRIES},
            "source_comparison": report,
            "source_comparison_policy": {
                "maximum_boundary_hausdorff_m": SOURCE_MAX_BOUNDARY_DEVIATION_M,
                "maximum_symmetric_difference_ratio": SOURCE_MAX_SYMMETRIC_DIFFERENCE_RATIO,
            },
        }
        write_json(stage / "metadata.json", metadata)
        shutil.copytree(stage, output)
    return {"output": str(output), "countries": report, "nuts_register": nuts_report}


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archive", type=Path, default=DEFAULT_ARCHIVE)
    parser.add_argument("--nuts-register", type=Path, default=DEFAULT_NUTS_REGISTER)
    parser.add_argument("--adm0-archive", type=Path, default=DEFAULT_ADM0_ARCHIVE)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    args = parser.parse_args(argv)
    try:
        report = run(args.archive, args.nuts_register, args.adm0_archive, args.output)
    except Exception as error:
        parser.exit(1, f"FAIL {error}\n")
    print(json.dumps(report, ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
