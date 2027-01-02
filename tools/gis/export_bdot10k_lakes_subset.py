#!/usr/bin/env python3
"""Export named Mazury lake surfaces from the pinned BDOT10k source."""
from __future__ import annotations

import argparse
import hashlib
import json
import tempfile
from pathlib import Path

import pyarrow as pa
import pyarrow.parquet as pq


ROOT = Path(__file__).resolve().parents[2]
MANIFEST_PATH = ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"
DEFAULT_SOURCE = ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet"
DEFAULT_OUTPUT = ROOT / "data/sources/bdot10k/OT_PTWP_A-mazury-lakes-2026-12-23.parquet"
LAKE_NAMES = (
    "Śniardwy", "Mamry", "Mamry Małe", "Dargin", "Kisajno", "Dobskie Jezioro",
    "Święcajty", "Kirsajty",
)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_subset(path: Path, manifest: dict) -> dict:
    subset = manifest["mazury_lake_subset"]
    if not path.is_file():
        raise FileNotFoundError(f"BDOT10k Mazury lake subset is missing: {path}")
    actual = sha256(path)
    if actual != subset["sha256"]:
        raise ValueError(f"BDOT10k Mazury lake subset SHA-256 mismatch: {actual}")
    parquet = pq.ParquetFile(path)
    if parquet.metadata.num_rows != subset["feature_count"]:
        raise ValueError("BDOT10k Mazury lake feature count does not match its manifest")
    if not {"TERYT", "LOKALNYID", "NAZWA", "RODZAJ", "KODKARTO10K", "GEOM"}.issubset(
            parquet.schema_arrow.names):
        raise ValueError("BDOT10k Mazury subset is missing source identity or geometry fields")
    return {"path": str(path), "feature_count": parquet.metadata.num_rows, "sha256": actual}


def export_subset(source: Path, output: Path, manifest: dict) -> dict:
    subset = manifest["mazury_lake_subset"]
    if output.is_file() and subset.get("sha256") and sha256(output) == subset["sha256"]:
        return {"output": str(output), "feature_count": subset["feature_count"],
                "sha256": subset["sha256"], "verified_existing": True}
    if sha256(source) != manifest["sha256"]:
        raise ValueError("Full BDOT10k source SHA-256 does not match its manifest")
    parquet = pq.ParquetFile(source)
    required = ("TERYT", "LOKALNYID", "NAZWA", "RODZAJ", "KODKARTO10K", "GEOM")
    if not set(required).issubset(parquet.schema_arrow.names):
        raise ValueError("BDOT10k source lacks fields for selected Mazury water surfaces")
    metadata = parquet.schema_arrow.metadata or {}
    if b"geo" not in metadata:
        raise ValueError("BDOT10k source has no GeoParquet metadata")
    columns = {name: parquet.schema_arrow.field(name).type for name in required}
    records: dict[str, list] = {name: [] for name in required}
    names = {name.casefold() for name in LAKE_NAMES}
    for batch in parquet.iter_batches(columns=list(required), batch_size=4096, use_threads=True):
        rows = {name: batch.column(index).to_pylist() for index, name in enumerate(required)}
        for index, (teryt, lake_name, water_code) in enumerate(zip(
                rows["TERYT"], rows["NAZWA"], rows["KODKARTO10K"])):
            if teryt and teryt.startswith("28") and lake_name and lake_name.casefold() in names \
                    and water_code == "0010_601":
                for field in required:
                    records[field].append(rows[field][index])
    if len(records["TERYT"]) != subset["feature_count"]:
        raise ValueError(f"Named Mazury lake source feature count changed: expected {subset['feature_count']}, "
                         f"got {len(records['TERYT'])}. Review the manifest before updating it.")
    table = pa.Table.from_arrays([pa.array(records[name], type=columns[name]) for name in required],
                                 names=list(required)).replace_schema_metadata(metadata)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent, prefix="bdot10k-lakes-") as temporary:
        staged = Path(temporary) / output.name
        pq.write_table(table, staged, compression=subset.get("compression", "zstd"),
                       row_group_size=2048, version="2.6")
        actual = sha256(staged)
        expected = subset.get("sha256")
        if expected and actual != expected:
            raise ValueError(f"BDOT10k Mazury subset SHA-256 mismatch: expected {expected}, got {actual}")
        staged.replace(output)
    return {"output": str(output), "feature_count": len(records["TERYT"]),
            "sha256": actual, "verified_existing": False}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--verify", action="store_true", help="verify the bundled source-faithful lake subset")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST_PATH.read_text(encoding="utf-8"))
    if args.verify:
        print(json.dumps(verify_subset(args.output, manifest), ensure_ascii=False, indent=2))
        return 0
    print(json.dumps(export_subset(args.source, args.output, manifest), ensure_ascii=False, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
