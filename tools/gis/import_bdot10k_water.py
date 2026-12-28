#!/usr/bin/env python3
"""Download or verify the pinned official BDOT10k OT_PTWP_A GeoParquet."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import time
import urllib.request
from urllib.error import URLError
from pathlib import Path

import pyarrow.parquet as pq

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"
DOWNLOAD_ATTEMPTS = 3


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def verify_coastal_subset(path: Path, manifest: dict) -> dict:
    subset = manifest["coastal_subset"]
    if not path.is_file():
        raise FileNotFoundError(f"Bundled BDOT10k coastal subset is missing: {path}")
    actual = sha256(path)
    expected = subset["sha256"]
    if actual != expected:
        raise ValueError(f"BDOT10k coastal subset SHA-256 mismatch: expected {expected}, got {actual}")
    parquet = pq.ParquetFile(path)
    if parquet.metadata.num_rows != subset["feature_count"]:
        raise ValueError("BDOT10k coastal subset feature count does not match its manifest")
    metadata = parquet.schema_arrow.metadata or {}
    if b"geo" not in metadata or "TERYT" not in parquet.schema_arrow.names:
        raise ValueError("BDOT10k coastal subset is missing GeoParquet metadata or TERYT codes")
    return {"path": str(path), "feature_count": parquet.metadata.num_rows, "sha256": actual}


def download(url: str, output: Path, expected_sha256: str) -> str:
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
                mode = "ab" if offset else "wb"
                with partial.open(mode) as destination:
                    next_report = destination.tell() + 16 * 1024 * 1024
                    while True:
                        chunk = response.read(1024 * 1024)
                        if not chunk:
                            break
                        destination.write(chunk)
                        if destination.tell() >= next_report:
                            print(f"Downloaded {destination.tell()} bytes of BDOT10k source", flush=True)
                            next_report = destination.tell() + 16 * 1024 * 1024
            actual = sha256(partial)
            if actual != expected_sha256:
                raise ValueError(f"BDOT10k SHA-256 mismatch: expected {expected_sha256}, got {actual}; partial kept at {partial}")
            os.replace(partial, output)
            return actual
        except (URLError, TimeoutError, OSError) as error:
            if attempt == DOWNLOAD_ATTEMPTS:
                raise
            delay = 2 ** (attempt - 1)
            print(f"BDOT10k download attempt {attempt}/{DOWNLOAD_ATTEMPTS} failed: {error}; retrying in {delay}s",
                  flush=True)
            time.sleep(delay)
    raise RuntimeError("BDOT10k download attempts exhausted")


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--download", action="store_true", help="Download the pinned 2026-12-23 release")
    parser.add_argument("--verify-coastal-subset", action="store_true",
                        help="verify the bundled source-faithful coastal subset without downloading")
    parser.add_argument("--output", type=Path, default=ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
    if args.verify_coastal_subset:
        path = ROOT / manifest["coastal_subset"]["path"]
        print(json.dumps(verify_coastal_subset(path, manifest), ensure_ascii=False, indent=2))
        return 0
    if args.output.is_file():
        actual = sha256(args.output)
        if actual != manifest["sha256"]:
            raise ValueError(f"Existing file is not the pinned source: {args.output}; keep it for inspection")
        print(f"Verified {args.output} SHA-256 {actual}")
        return 0
    if not args.download:
        parser.error("source is missing; use --download to retrieve the pinned official release")
    actual = download(manifest["download_url"], args.output, manifest["sha256"])
    print(f"Downloaded and verified {args.output} SHA-256 {actual}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
