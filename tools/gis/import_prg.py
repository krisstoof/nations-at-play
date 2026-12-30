"""Build the offline Polish ADM1 dataset from the checked-in manifest."""
import argparse
from datetime import date
import json
from pathlib import Path
import platform
import sys
import tempfile
import time
from zipfile import ZipFile

import numpy
import pyproj
import shapefile
import shapely

ROOT = Path(__file__).resolve().parents[2]
if __name__ == "__main__":
    sys.path.insert(0, str(ROOT))

from tools.gis import adm2_products, geojson_converter as converter, map_label_data, mesh_builder
from tools.gis.geometry_validation import (
    AREA_TOLERANCE_M2, POSITION_TOLERANCE_M, compare, counts, coverage, require, validate,
)
from tools.gis.prg_source import acquire, digest, match, match_adm2, read_layer, read_terc_archive, registry
from tools.gis.strategic_geometry import STRATEGIC_TOLERANCE_M, simplify_internal_edges

ADM1_FILES = ("boundaries.geojson", "region_catalog.json", "map_geometry.json", "map_meshes.json",
              "map_labels.json")
ADM2_FILES = ("adm2_region_catalog.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json")
FILES = (*ADM1_FILES, *ADM2_FILES)
REPORT = "import_report.json"


def encode(value):
    if isinstance(value, date):
        return value.isoformat()
    if isinstance(value, numpy.generic):
        return value.item()
    raise TypeError(type(value).__name__)


def save(path, data):
    path.write_text(json.dumps(data, default=encode, sort_keys=True, ensure_ascii=False,
                               separators=(",", ":"), allow_nan=False), encoding="utf-8")


def read(path):
    return json.loads(path.read_text(encoding="utf-8"))


def publish(stage, destination):
    backup = destination.with_name(destination.name + ".previous")
    require(not backup.exists(), f"Review previous interrupted publish: {backup}")
    if destination.exists():
        require(not destination.is_symlink() and
                all(p.name in (*FILES, REPORT) and p.is_file() for p in destination.iterdir()),
                "Output directory contains unrelated files")
        destination.rename(backup)
    try:
        stage.rename(destination)
    except OSError:
        if backup.exists():
            backup.rename(destination)
        raise
    if backup.exists():
        try:
            for name in (*FILES, REPORT):
                (backup / name).unlink(missing_ok=True)
            backup.rmdir()
        except OSError as error:
            print(f"Published, previous files remain: {error}", file=sys.stderr)


def catalog(metadata, units):
    regions = []
    for key, (props, _) in units.items():
        fields = {k: props[k] for k in ("name", "country_id", "parent_id", "admin_level", "source_code")}
        reference = {k: v for k, v in metadata.items() if k not in ("schema_version", "source_archive_sha256")}
        reference["feature_id"] = fields["source_code"]
        regions.append(dict(id=key, **fields, geometry_reference=reference))
    return dict(**metadata, countries=[dict(id="PL", name="Polska", source_code="PL")], regions=regions)


def build(stage, archive, manifest, rows, city_source_path, terc_archive=None, include_adm2=True):
    layers = {item["admin_level"]: item for item in manifest["layers"]}
    crs = manifest["source_crs"]
    metadata = dict(schema_version=1, dataset_id=manifest["dataset_id"], source_crs=crs,
                    source_archive_sha256=manifest["sha256"],
                    administrative_reference_date=manifest["reference_date"],
                    geometry_snapshot_date=manifest["geometry_snapshot_date"])
    with ZipFile(archive) as source:
        [(attrs, border)] = read_layer(source, layers["ADM0"], crs)
        require(attrs["JPT_SJR_KO"] == "PAN" and attrs["JPT_KOD_JE"] == "0", "Expected A00 country")
        units = match(read_layer(source, layers["ADM1"], crs), rows, manifest["dataset_id"])
        if include_adm2:
            require(terc_archive is not None, "ADM2 requires a verified TERC archive; use --adm1-only")
            terc_rows = read_terc_archive(terc_archive, manifest)
            adm1_codes = {props["source_code"] for props, _geometry in units.values()}
            adm2_units = match_adm2(read_layer(source, layers["ADM2"], crs), terc_rows,
                                    adm1_codes, manifest["dataset_id"])
    country = validate("A00", converter.transform(border, crs, converter.PROJECTED))
    original = {k: g for k, (_, g) in units.items()}
    stats = counts(original)
    for field, value in stats.items():
        if field != "vertices":
            require(value == layers["ADM1"][field], f"A01 count mismatch: {field}")
    source_map = {k: validate(k, converter.transform(g, crs, converter.PROJECTED))
                  for k, g in original.items()}
    adm2_source_map = {}
    if include_adm2:
        adm2_source_map = {k: validate(k, converter.transform(g, crs, converter.PROJECTED))
                           for k, (_, g) in adm2_units.items()}
        adm2_source_stats = counts({key: geometry for key, (_properties, geometry) in adm2_units.items()})
        for field, value in adm2_source_stats.items():
            if field != "vertices":
                require(value == layers["ADM2"][field], f"A02 count mismatch: {field}")
        require(counts(adm2_source_map) == adm2_source_stats, "A02 projection changed geometry counts")
    require(counts(source_map) == stats, "Source projection changed counts")
    geo, definitions, game, meshes, labels = [stage / name for name in FILES[:5]]
    save(geo, dict(type="FeatureCollection",
                   features=[converter.feature(p, g, crs) for p, g in units.values()]))
    admin = catalog(metadata, units)
    save(definitions, admin)
    require(read(definitions) == admin, "Catalog readback mismatch")
    collection = read(geo)
    projected = converter.project_collection(collection)
    del collection
    require(list(projected) == list(units), "GeoJSON IDs differ from catalog")
    strategic, strategic_audit = simplify_internal_edges(projected, STRATEGIC_TOLERANCE_M)
    game_map = converter.game_map(strategic, metadata)
    for row in game_map["regions"]:
        row["projected_area_m2"] = projected[row["region_id"]].area
    save(game, game_map)
    exported = read(game)
    require(all(exported[key] == value for key, value in metadata.items()), "Map header mismatch")
    label_data = map_label_data.build(metadata, country, projected,
                                      map_label_data.read_city_source(city_source_path), exported)
    save(labels, label_data)
    require(read(labels) == label_data, "Map labels readback mismatch")
    restored = converter.reconstruct(exported)

    metrics = {}
    geometry_counts = {}
    for label, geometries in (("source", source_map), ("geojson", projected), ("game", restored)):
        print(f"Validating {label} coverage", flush=True)
        metrics[label] = coverage(country, geometries)
        geometry_counts[label] = counts(geometries)
        if label == "game":
            compare(strategic, geometries, coverage(country, strategic), metrics[label])
        else:
            compare(source_map, geometries, metrics["source"], metrics[label])
    print("Building constrained meshes", flush=True)
    mesh_data, mesh_stats = mesh_builder.build_meshes(exported, digest(game))
    require([r["region_id"] for r in mesh_data["regions"]] == list(units), "Mesh IDs differ")
    save(meshes, mesh_data)
    require(read(meshes) == mesh_data, "Mesh readback mismatch")
    mesh_stats.update(size_bytes=meshes.stat().st_size, sha256=digest(meshes))
    geometry_sha256 = digest(game)
    adm2_stats = {"enabled": False, "reason": "ADM1-only import requested"}
    if include_adm2:
        terc_sha256 = digest(terc_archive)
        adm2_catalog = adm2_products.catalog(metadata, adm2_units, terc_sha256,
            geometry_sha256, exported["origin_easting_m"], exported["origin_northing_m"],
            exported["meters_per_map_unit"], exported["map_bounds"])
        adm2_catalog_path = stage / "adm2_region_catalog.json"
        save(adm2_catalog_path, adm2_catalog)
        require(read(adm2_catalog_path) == adm2_catalog, "ADM2 catalog readback mismatch")
        adm2_catalog_sha256 = digest(adm2_catalog_path)
        adm2_projected_units = {key: (properties, adm2_source_map[key])
                                for key, (properties, _geometry) in adm2_units.items()}
        adm2_catalog_readback, adm2_borders, adm2_stats = adm2_products.build(
            metadata, adm2_projected_units, source_map, terc_sha256, exported["origin_easting_m"],
            exported["origin_northing_m"], exported["meters_per_map_unit"],
            exported["map_bounds"], adm2_catalog_sha256, geometry_sha256)
        require(adm2_catalog_readback == adm2_catalog, "ADM2 catalog changed during border generation")
        for name, product in adm2_borders.items():
            path = stage / name
            save(path, product)
            require(read(path) == product, f"{name} readback mismatch")
        adm2_stats["catalog_size_bytes"] = adm2_catalog_path.stat().st_size
        adm2_stats["catalog_sha256"] = adm2_catalog_sha256
        adm2_stats["products"] = {
            name: {"size_bytes": (stage / name).stat().st_size, "sha256": digest(stage / name)}
            for name in ("adm2_region_catalog.json", *adm2_borders.keys())
        }
    src = metrics["source"]
    warnings = []
    if (not src["edge_matched"] or src["uncovered_m2"] > AREA_TOLERANCE_M2
            or src["outside_m2"] > AREA_TOLERANCE_M2 or sum(src["overlaps_m2"].values()) > AREA_TOLERANCE_M2):
        warnings.append("Review A00/A01 source coverage before claiming complete country coverage.")
    labels_stats = dict(label_count=len(label_data["labels"]), size_bytes=labels.stat().st_size,
                        sha256=digest(labels), city_source_sha256=digest(city_source_path))
    if include_adm2:
        for parent_id, metrics_for_parent in adm2_stats["coverage_by_adm1"].items():
            if metrics_for_parent["symmetric_difference_m2"] > 0.1:
                warnings.append("ADM2/ADM1 source coverage discrepancy for %s: %.3f m2" % (
                    parent_id, metrics_for_parent["symmetric_difference_m2"]))
        for lod_metrics in adm2_stats["lod"].values():
            warnings.extend(lod_metrics["topology_errors"])
    return dict(**metadata, mesh=mesh_stats, labels=labels_stats, adm2=adm2_stats,
                strategic_geometry=strategic_audit,
                coverage=metrics, geometry_counts=geometry_counts, warnings=warnings,
                validation_status="source_review_required" if warnings else "passed")


def run(args):
    started = time.monotonic()
    manifest = read(args.manifest)
    dataset = manifest["dataset_id"]
    require(dataset == "prg-pl-2025" and manifest["edition"] == "2025"
            and manifest["reference_date"] == "2025-01-01" and manifest["geometry_snapshot_date"] is None,
            "Expected historical PRG 2025 manifest")
    archive = args.archive or ROOT / "data/raw" / (dataset + ".zip")
    terc_archive = args.terc_archive
    include_adm2 = terc_archive is not None and not args.adm1_only
    if include_adm2 and not terc_archive.is_file():
        raise ValueError(f"Missing official TERC 2025 archive at {terc_archive}; use --adm1-only or --terc-archive PATH")
    output = args.output_dir or ROOT / "data/generated" / dataset
    rows = registry(args.registry)
    acquire(archive, manifest, args.download)
    print("Verified", archive, flush=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent, prefix=".prg-") as temp:
        stage = Path(temp) / "dataset"
        stage.mkdir()
        report = build(stage, archive, manifest, rows, args.city_source, terc_archive, include_adm2)
        report.update(
            source_manifest=args.manifest.name, manifest_sha256=digest(args.manifest),
            registry_sha256=digest(args.registry),
            attribution=manifest["attribution"], projected_crs=converter.PROJECTED,
            transformation="ADM1 / XY to WGS84 RFC 7946, oriented rings, EPSG:2180, km east/south from NW",
            versions=dict(python=platform.python_version(), pyshp=shapefile.__version__,
                          pyproj=pyproj.__version__, shapely=shapely.__version__, numpy=numpy.__version__,
                          proj=pyproj.proj_version_str, geos=shapely.geos_version_string),
            tolerances=dict(area_m2=AREA_TOLERANCE_M2, position_m=POSITION_TOLERANCE_M, edge_m=0.001),
            files={name: dict(size_bytes=(stage/name).stat().st_size, sha256=digest(stage/name))
                   for name in FILES if (stage/name).is_file()}, elapsed_seconds=time.monotonic()-started)
        save(stage / REPORT, report)
        require(read(stage / REPORT) == report, "Report readback failed")
        publish(stage, output)
    print(output, report["validation_status"], report["warnings"])
    return report


def arguments(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--download", action="store_true", help="Download or reuse verified cached ZIP")
    source.add_argument("--archive", type=Path, help="Local ZIP, never access network")
    parser.add_argument("--manifest", type=Path, default=ROOT / "data/manifests/prg-pl-2025.json")
    parser.add_argument("--registry", type=Path, default=ROOT / "docs/data/PL_ADM1_REGISTRY.csv")
    parser.add_argument("--city-source", type=Path, default=ROOT / "docs/data/PRNG_CAPITALS.json",
                        help="Curated official PRNG WFS records for the 18 voivodeship capitals")
    parser.add_argument("--terc-archive", type=Path,
                        help="Also generate offline ADM2 products using the official TERC 2025 ZIP")
    parser.add_argument("--adm1-only", action="store_true",
                        help="Generate the complete ADM1 map even if a TERC archive was supplied (default map scope)")
    parser.add_argument("--output-dir", type=Path, help="Dedicated dataset directory")
    return parser.parse_args(argv)


if __name__ == "__main__":
    try:
        run(arguments())
    except Exception as error:
        sys.exit(f"Import failed: {error}. ADM1-only: python tools/gis/import_prg.py "
                 "--archive data/raw/prg-pl-2025.zip --adm1-only")
