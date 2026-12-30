#!/usr/bin/env python3
"""Acquire pinned Natural Earth ADM1 geometry and NUTS 2024 code data."""
from __future__ import annotations

import argparse
import hashlib
import json
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
RAW = ROOT / "data/raw"
SOURCES = (
    (ROOT / "data/manifests/natural-earth-admin1-5.1.1.json", "download_url",
     "ne_10m_admin_1_states_provinces.zip"),
    (ROOT / "data/manifests/nuts-2024-adm1-register.json", "source_url",
     "NUTS_AT_2024.csv"),
)


def sha256(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def acquire(url: str, expected_hash: str, destination: Path, force: bool = False) -> dict:
    if destination.exists():
        actual = sha256(destination)
        if actual == expected_hash:
            return {"path": str(destination.relative_to(ROOT)), "sha256": actual, "status": "verified-local"}
        if not force:
            raise ValueError(f"Existing source has a different SHA-256: {destination}")
    destination.parent.mkdir(parents=True, exist_ok=True)
    partial = destination.with_name(destination.name + ".partial")
    digest = hashlib.sha256()
    try:
        with urllib.request.urlopen(url, timeout=90) as response, partial.open("wb") as stream:
            while chunk := response.read(1024 * 1024):
                stream.write(chunk)
                digest.update(chunk)
        actual = digest.hexdigest()
        if actual != expected_hash:
            raise ValueError(f"Downloaded SHA-256 mismatch for {destination.name}: {actual}")
        partial.replace(destination)
    finally:
        partial.unlink(missing_ok=True)
    return {"path": str(destination.relative_to(ROOT)), "sha256": actual, "status": "downloaded"}


def run(force: bool = False) -> list[dict]:
    result = []
    for manifest_path, url_key, filename in SOURCES:
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        result.append(acquire(manifest[url_key], manifest["sha256"], RAW / filename, force))
    return result


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--force", action="store_true", help="replace an existing source with the pinned copy")
    args = parser.parse_args(argv)
    try:
        for row in run(args.force):
            print(f"{row['status']}: {row['path']} ({row['sha256']})")
    except Exception as error:
        parser.exit(1, f"FAIL {error}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
