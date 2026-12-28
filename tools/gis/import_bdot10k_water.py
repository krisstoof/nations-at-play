#!/usr/bin/env python3
"""Download or verify the pinned official BDOT10k OT_PTWP_A GeoParquet."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, output: Path, expected_sha256: str) -> str:
    output.parent.mkdir(parents=True, exist_ok=True)
    partial = output.with_name(output.name + ".part")
    offset = partial.stat().st_size if partial.exists() else 0
    headers = {"User-Agent": "Nations-at-Play GIS importer"}
    if offset:
        headers["Range"] = f"bytes={offset}-"
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=60) as response:
        if offset and response.status != 206:
            offset = 0
        mode = "ab" if offset else "wb"
        with partial.open(mode) as destination:
            while True:
                chunk = response.read(1024 * 1024)
                if not chunk:
                    break
                destination.write(chunk)
    actual = sha256(partial)
    if actual != expected_sha256:
        raise ValueError(f"BDOT10k SHA-256 mismatch: expected {expected_sha256}, got {actual}; partial kept at {partial}")
    os.replace(partial, output)
    return actual


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--download", action="store_true", help="Download the pinned 2026-12-23 release")
    parser.add_argument("--output", type=Path, default=ROOT / "data/raw/bdot10k/OT_PTWP_A.parquet")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text(encoding="utf-8"))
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
