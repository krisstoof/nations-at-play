#!/usr/bin/env python3
"""Create or verify the small, source-faithful coastal subset of BDOT10k."""
from __future__ import annotations

import argparse
import hashlib
import json
import tempfile
from pathlib import Path

import pyarrow as pa
import pyarrow.compute as pc
import pyarrow.parquet as pq
import shapely as sh
from pyproj import CRS, Transformer
from shapely.geometry import box

ROOT = Path(__file__).resolve().parents[2]
MANIFEST_PATH = ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"
DEFAULT_SOURCE = ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def geometry_crs(value) -> CRS:
    if value is None:
        return CRS.from_epsg(4326)
    if isinstance(value, str):
        return CRS.from_json(value) if value.lstrip().startswith("{") else CRS.from_wkt(value)
    if isinstance(value, dict):
        return CRS.from_json_dict(value)
    raise ValueError("Invalid BDOT10k GeoParquet geometry CRS")


def export_subset(source: Path, output: Path, manifest: dict) -> dict:
    subset = manifest["coastal_subset"]
    expected_subset_sha = subset.get("sha256")
    if output.is_file() and expected_subset_sha and sha256(output) == expected_subset_sha:
        return {"output": str(output), "feature_count": subset["feature_count"],
                "sha256": expected_subset_sha, "verified_existing": True}
    if sha256(source) != manifest["sha256"]:
        raise ValueError("Full BDOT10k source SHA-256 does not match its manifest")

    parquet = pq.ParquetFile(source)
    source_metadata = parquet.schema_arrow.metadata or {}
    if b"geo" not in source_metadata:
        raise ValueError("BDOT10k source has no GeoParquet metadata")
    geo = json.loads(source_metadata[b"geo"])
    geometry_name = geo.get("primary_column")
    columns = geo.get("columns")
    if not isinstance(geometry_name, str) or not isinstance(columns, dict) or geometry_name not in columns:
        raise ValueError("BDOT10k primary geometry column is missing")
    if columns[geometry_name].get("encoding") != "WKB":
        raise ValueError("BDOT10k geometry must use WKB encoding")
    source_crs = geometry_crs(columns[geometry_name].get("crs"))
    if source_crs.to_string() != manifest["source_crs"]:
        raise ValueError("BDOT10k source CRS does not match its manifest")
    to_source = Transformer.from_crs("EPSG:4326", source_crs, always_xy=True).transform
    extent = box(*subset["filter_extent_lon_lat"])
    source_window = sh.transform(extent, to_source, interleaved=False)
    prefixes = tuple(subset["teryt_prefixes"])
    teryt_index = parquet.schema_arrow.get_field_index("TERYT")
    if teryt_index < 0:
        raise ValueError("BDOT10k TERYT field is missing")
    row_groups = []
    for index in range(parquet.metadata.num_row_groups):
        stats = parquet.metadata.row_group(index).column(teryt_index).statistics
        if stats is None or not stats.has_min_max:
            row_groups.append(index)
            continue
        minimum, maximum = str(stats.min)[:2], str(stats.max)[:2]
        if any(minimum <= prefix <= maximum for prefix in prefixes):
            row_groups.append(index)

    codes = []
    geometries_wkb = []
    for batch in parquet.iter_batches(columns=["TERYT", geometry_name], row_groups=row_groups,
                                      batch_size=2048, use_threads=True):
        matching = pc.starts_with(batch.column(0), prefixes[0])
        for prefix in prefixes[1:]:
            matching = pc.or_(matching, pc.starts_with(batch.column(0), prefix))
        batch_codes = batch.column(0).filter(matching).to_pylist()
        batch_wkb = batch.column(1).filter(matching).to_pylist()
        if not batch_wkb:
            continue
        intersects = sh.intersects(sh.from_wkb(batch_wkb), source_window)
        codes.extend(code for code, keep in zip(batch_codes, intersects) if keep)
        geometries_wkb.extend(value for value, keep in zip(batch_wkb, intersects) if keep)
    if len(codes) != subset["feature_count"]:
        raise ValueError(f"BDOT10k subset feature count changed: expected {subset['feature_count']}, got {len(codes)}")

    table = pa.Table.from_arrays([pa.array(codes, type=pa.string()),
                                  pa.array(geometries_wkb, type=pa.binary())],
                                 names=["TERYT", geometry_name]).replace_schema_metadata(source_metadata)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent, prefix="bdot10k-subset-") as temporary:
        staged = Path(temporary) / output.name
        pq.write_table(table, staged, compression=subset.get("compression", "zstd"),
                       row_group_size=2048, version="2.6")
        actual = sha256(staged)
        if expected_subset_sha and actual != expected_subset_sha:
            raise ValueError(f"BDOT10k subset SHA-256 mismatch: expected {expected_subset_sha}, got {actual}")
        staged.replace(output)
    return {"output": str(output), "feature_count": len(codes), "sha256": actual,
            "verified_existing": False}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE,
                        help="full, SHA-256-verified official BDOT10k GeoParquet")
    parser.add_argument("--output", type=Path)
    args = parser.parse_args()
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    output = args.output or ROOT / manifest["coastal_subset"]["path"]
    print(json.dumps(export_subset(args.source, output, manifest), ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
