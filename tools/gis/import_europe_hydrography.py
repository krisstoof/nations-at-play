#!/usr/bin/env python3
"""Build the pinned, offline Europe rivers and characteristic lakes product."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import time
import urllib.request
import zipfile
from pathlib import Path
from urllib.error import URLError

import pyarrow.parquet as pq
import shapefile
import shapely as sh
from pyproj import Transformer
from shapely.geometry import box, shape

ROOT = Path(__file__).resolve().parents[2]
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))
from tools.gis.europe_hydrography import (  # noqa: E402
    LAKE_CATALOG, RIVER_CATALOG, build_hydrography_product, _key, _polygon_parts,
)

MANIFEST_PATH = ROOT / "data/manifests/natural-earth-europe-hydrography-5.0.0.json"
DEFAULT_BDOT_SOURCE = ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet"
DEFAULT_BDOT_LAKES = ROOT / "data/sources/bdot10k/OT_PTWP_A-mazury-lakes-2026-12-23.parquet"
DEFAULT_OUTPUT = ROOT / "data/generated/europe-hydrography-5.0.0"
DOWNLOAD_ATTEMPTS = 3


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download_archive(url: str, output: Path, expected_sha256: str) -> str:
    output.parent.mkdir(parents=True, exist_ok=True)
    partial = output.with_name(output.name + ".part")
    for attempt in range(1, DOWNLOAD_ATTEMPTS + 1):
        offset = partial.stat().st_size if partial.exists() else 0
        headers = {"User-Agent": "Nations-at-Play GIS importer"}
        if offset:
            headers["Range"] = f"bytes={offset}-"
        request = urllib.request.Request(url, headers=headers)
        try:
            with urllib.request.urlopen(request, timeout=60) as response:
                if offset and response.status != 206:
                    offset = 0
                with partial.open("ab" if offset else "wb") as destination:
                    while chunk := response.read(1024 * 1024):
                        destination.write(chunk)
            actual = sha256(partial)
            if actual != expected_sha256:
                raise ValueError(f"Natural Earth hydrography SHA-256 mismatch for {output.name}: {actual}")
            os.replace(partial, output)
            return actual
        except (URLError, TimeoutError, OSError):
            if attempt == DOWNLOAD_ATTEMPTS:
                raise
            time.sleep(2 ** (attempt - 1))
    raise RuntimeError("Natural Earth hydrography download attempts exhausted")


def verify_archives(archives_dir: Path, manifest: dict, download: bool = False) -> dict:
    verified = {}
    for layer_id, record in manifest["archives"].items():
        path = ROOT / record["path"] if archives_dir == ROOT else archives_dir / Path(record["path"]).name
        if not path.is_file():
            if not download:
                raise FileNotFoundError(f"Missing Natural Earth hydrography source {path}; use --download")
            download_archive(record["url"], path, record["sha256"])
        actual = sha256(path)
        if actual != record["sha256"]:
            raise ValueError(f"Natural Earth hydrography SHA-256 mismatch for {path}: {actual}")
        verified[layer_id] = path
    return verified


def read_natural_earth(path: Path, target_crs: str) -> list[dict]:
    with zipfile.ZipFile(path) as archive:
        if archive.testzip() is not None:
            raise ValueError(f"Corrupt Natural Earth archive {path}")
        shp_name = next((name for name in archive.namelist() if name.endswith(".shp")), None)
        if shp_name is None:
            raise ValueError(f"Natural Earth archive has no shapefile {path}")
    reader = shapefile.Reader(f"{path.resolve()}/{Path(shp_name).name}", encoding="utf-8")
    fields = [field[0] for field in reader.fields[1:]]
    if "name" not in fields:
        raise ValueError(f"Natural Earth source has no name field {path}")
    transform = Transformer.from_crs("EPSG:4326", target_crs, always_xy=True).transform
    records = []
    for item in reader.iterShapeRecords():
        attributes = dict(zip(fields, item.record))
        raw_shape = shape(item.shape.__geo_interface__)
        if raw_shape.is_empty:
            continue
        candidates = [attributes.get(field) for field in
                      ("name", "name_alt", "name_en", "name_pl")]
        candidates = [str(value).strip() for value in candidates if value is not None and str(value).strip()]
        if not candidates or not _is_curated(candidates):
            continue
        projected = sh.transform(raw_shape, transform, interleaved=False)
        source_id = attributes.get("ne_id", attributes.get("id", ""))
        records.append({"source_id": str(source_id), "name": candidates[0],
                        "names": candidates, "geometry": projected})
    reader.close()
    return records


def _is_curated(names: list[str]) -> bool:
    lookup = {_key(alias) for entry in (*RIVER_CATALOG, *LAKE_CATALOG)
              for alias in entry["aliases"] if _key(alias)}
    return any(_key(name) in lookup for name in names if _key(name))


def read_bdot_lakes(paths: list[Path], target_crs: str, clip_geometry) -> list[dict]:
    project = Transformer.from_crs("EPSG:2180", target_crs, always_xy=True).transform
    lookup = {_key(alias) for lake in LAKE_CATALOG for alias in lake["aliases"] if _key(alias)}
    records = []
    source_clip = sh.transform(clip_geometry,
        Transformer.from_crs(target_crs, "EPSG:2180", always_xy=True).transform,
        interleaved=False)
    for path in paths:
        parquet = pq.ParquetFile(path)
        required = {"TERYT", "LOKALNYID", "NAZWA", "GEOM"}
        if not required.issubset(parquet.schema_arrow.names):
            continue
        metadata = parquet.schema_arrow.metadata or {}
        if b"geo" not in metadata:
            raise ValueError(f"BDOT10k source has no GeoParquet metadata: {path}")
        for batch in parquet.iter_batches(columns=["TERYT", "LOKALNYID", "NAZWA", "GEOM"],
                                          batch_size=4096, use_threads=True):
            codes, ids, names, wkb = (batch.column(index).to_pylist() for index in range(4))
            selected = [(str(name).strip(), str(object_id), geometry)
                        for code, object_id, name, geometry in zip(codes, ids, names, wkb)
                        if code and code.startswith("28") and name and _key(str(name)) in lookup]
            if not selected:
                continue
            geometries = sh.from_wkb([row[2] for row in selected], on_invalid="raise")
            for index in range(len(geometries)):
                if not sh.intersects(geometries[index], source_clip):
                    continue
                projected = sh.transform(geometries[index], project, interleaved=False)
                records.append({"source_id": f"BDOT10k:{selected[index][1]}",
                                "name": selected[index][0], "names": [selected[index][0]],
                                "geometry": projected})
    return records


def build_product(archives: dict, bdot_sources: list[Path], bounds_lon_lat: list[float],
                  origin_easting_m: float, origin_northing_m: float,
                  land_mask=None, existing_water_mask=None) -> dict:
    west, south, east, north = bounds_lon_lat
    wgs84_to_target = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform
    extent = sh.transform(sh.segmentize(box(west, south, east, north), 0.1),
                          wgs84_to_target, interleaved=False)
    river_records = read_natural_earth(archives["rivers"], "EPSG:3035")
    river_records.extend(read_natural_earth(archives["rivers_europe"], "EPSG:3035"))
    lake_records = read_natural_earth(archives["lakes"], "EPSG:3035")
    lake_records.extend(read_natural_earth(archives["lakes_europe"], "EPSG:3035"))
    lake_records.extend(read_bdot_lakes(bdot_sources, "EPSG:3035", extent))
    selected_lake_surfaces = [part for record in lake_records
                              for part in _polygon_parts(record["geometry"])]
    river_clip_geometry = None
    if land_mask is not None:
        land_surface = land_mask
        if existing_water_mask is not None:
            land_surface = land_surface.difference(existing_water_mask)
        if selected_lake_surfaces:
            land_surface = sh.union_all([land_surface, sh.union_all(selected_lake_surfaces)])
        river_clip_geometry = land_surface

    def to_local(point):
        return ((point[0] - origin_easting_m) / 1000.0,
                (origin_northing_m - point[1]) / 1000.0)

    product = build_hydrography_product(
        river_records, lake_records, extent, to_local,
        river_clip_geometry=river_clip_geometry,
        lake_exclusion_geometry=existing_water_mask)
    product.update({"dataset_id": "europe-main-hydrography-192",
                    "extent_bounds_lon_lat": bounds_lon_lat,
                    "origin_easting_m": origin_easting_m,
                    "origin_northing_m": origin_northing_m,
                    "source_release": "Natural Earth 5.0.0; BDOT10k 2026-12-23",
                    "source_archive_sha256": {name: sha256(path) for name, path in sorted(archives.items())},
                    "bdot10k_source_sha256": {str(path): sha256(path) for path in bdot_sources},
                    "bdot10k_source_crs": "EPSG:2180",
                    "existing_surface_water_mask": "bdot10k-ot-ptwp-a" if existing_water_mask is not None else None,
                    "attribution": "Natural Earth; BDOT10k, GUGiK"})
    return product


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--archives-dir", type=Path, default=ROOT / "data/raw/natural-earth-10m-hydrography")
    parser.add_argument("--bdot-source", type=Path, default=DEFAULT_BDOT_SOURCE,
                        help="full SHA-pinned BDOT10k source, preferred when present")
    parser.add_argument("--output-dir", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--download", action="store_true", help="Download missing pinned Natural Earth archives")
    parser.add_argument("--verify-only", action="store_true", help="Verify all four archives without building")
    parser.add_argument("--bounds", type=float, nargs=4, default=[-25.0, 30.0, 60.0, 72.0],
                        metavar=("WEST", "SOUTH", "EAST", "NORTH"))
    parser.add_argument("--origin", type=float, nargs=2, default=None,
                        metavar=("EASTING_M", "NORTHING_M"))
    args = parser.parse_args()
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    archives = verify_archives(args.archives_dir, manifest, args.download)
    if args.verify_only:
        print(json.dumps({key: {"path": str(path), "sha256": sha256(path)}
                          for key, path in archives.items()}, indent=2))
        return 0
    bdot_manifest = json.loads((ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json").read_text(encoding="utf-8"))
    if args.bdot_source.is_file():
        if sha256(args.bdot_source) != bdot_manifest["sha256"]:
            raise ValueError(f"BDOT10k full source SHA-256 mismatch: {args.bdot_source}")
        bdot_sources = [args.bdot_source]
    else:
        coastal = ROOT / bdot_manifest["coastal_subset"]["path"]
        mazury = ROOT / bdot_manifest["mazury_lake_subset"]["path"]
        if not coastal.is_file() or not mazury.is_file():
            raise FileNotFoundError("Missing bundled BDOT10k coastal or Mazury subset")
        if sha256(coastal) != bdot_manifest["coastal_subset"]["sha256"] \
                or sha256(mazury) != bdot_manifest["mazury_lake_subset"]["sha256"]:
            raise ValueError("Bundled BDOT10k subset checksum mismatch")
        bdot_sources = [coastal, mazury]
    if args.origin is None:
        raise ValueError("--origin EASTING_M NORTHING_M is required when building a map product")
    product = build_product(archives, bdot_sources, args.bounds, *args.origin)
    args.output_dir.mkdir(parents=True, exist_ok=True)
    output = args.output_dir / "map_hydrography.json"
    output.write_text(json.dumps(product, ensure_ascii=False, sort_keys=True,
                                 separators=(",", ":")) + "\n", encoding="utf-8", newline="\n")
    print(json.dumps({"output": str(output), "river_count": len(product["rivers"]),
                      "lake_count": len(product["lakes"]),
                      "river_vertices": sum(len(line) for river in product["rivers"] for line in river["geometry"]),
                      "lake_rings": sum(1 + len(polygon["holes"])
                                        for lake in product["lakes"] for polygon in lake["geometry"])}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
