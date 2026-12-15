"""Validate the curated GUS ADM1 table and write its deterministic runtime JSON."""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
CSV_PATH = ROOT / "docs/data/PL_ADM1_POPULATION_2024.csv"
METADATA_PATH = ROOT / "data/population/pl-adm1-2024/metadata.json"
OUTPUT_PATH = ROOT / "data/population/pl-adm1-2024/population.json"
EXPECTED_IDS = {
    "PL-ADM1-02", "PL-ADM1-04", "PL-ADM1-06", "PL-ADM1-08",
    "PL-ADM1-10", "PL-ADM1-12", "PL-ADM1-14", "PL-ADM1-16",
    "PL-ADM1-18", "PL-ADM1-20", "PL-ADM1-22", "PL-ADM1-24",
    "PL-ADM1-26", "PL-ADM1-28", "PL-ADM1-30", "PL-ADM1-32",
}
EXPECTED_TOTAL = 37_489_087
EXPECTED_DATASET_ID = "gus-pl-adm1-population-2024-12-31"
REQUIRED_METADATA = {
    "schema_version", "dataset_id", "source_id", "source_name", "publisher",
    "publication_title", "publication_year", "source_url", "source_table", "source_page",
    "country_id", "admin_level", "reference_date", "administrative_reference_date", "unit",
    "expected_region_count", "expected_national_population", "is_synthetic", "source_csv",
    "runtime_data_file", "data_collected_at", "updated_at",
}


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def serialize_data(data: dict) -> bytes:
    records = ",\n".join(
        "    " + json.dumps(row, ensure_ascii=False, separators=(",", ": "))
        for row in data["records"]
    )
    text = (
        "{\n"
        f'  "schema_version": {data["schema_version"]},\n'
        f'  "dataset_id": {json.dumps(data["dataset_id"])},\n'
        f'  "region_count": {data["region_count"]},\n'
        f'  "national_population_people": {data["national_population_people"]},\n'
        f'  "records": [\n{records}\n  ]\n'
        "}\n"
    )
    return text.encode("utf-8")


def validate_metadata(metadata: dict) -> None:
    if not isinstance(metadata, dict) or not REQUIRED_METADATA.issubset(metadata):
        raise ValueError("Population metadata is missing required fields")
    expected = {
        "schema_version": 1,
        "dataset_id": EXPECTED_DATASET_ID,
        "source_id": "GUS-RD-2025-II",
        "publication_title": "Rocznik Demograficzny 2025",
        "publication_year": 2025,
        "source_table": "II",
        "source_page": 34,
        "country_id": "PL",
        "admin_level": 1,
        "reference_date": "2024-12-31",
        "administrative_reference_date": "2025-01-01",
        "unit": "persons",
        "expected_region_count": 16,
        "expected_national_population": EXPECTED_TOTAL,
        "is_synthetic": False,
        "source_csv": "res://docs/data/PL_ADM1_POPULATION_2024.csv",
        "runtime_data_file": "res://data/population/pl-adm1-2024/population.json",
    }
    for key, value in expected.items():
        if type(metadata[key]) is not type(value) or metadata[key] != value:
            raise ValueError(f"Invalid population metadata field: {key}")
    for key in ("source_name", "publisher", "source_url"):
        if not isinstance(metadata[key], str) or not metadata[key].strip():
            raise ValueError(f"Invalid population metadata field: {key}")
    if not metadata["source_url"].startswith("https://"):
        raise ValueError("Population source URL must use HTTPS")
    for key in ("data_collected_at", "updated_at"):
        if not isinstance(metadata[key], str):
            raise ValueError(f"Invalid population metadata field: {key}")
        try:
            dt.date.fromisoformat(metadata[key])
        except ValueError as exc:
            raise ValueError(f"Invalid population metadata date: {key}") from exc


def build() -> tuple[dict, dict]:
    source_bytes = CSV_PATH.read_bytes()
    rows = []
    with CSV_PATH.open("r", encoding="utf-8-sig", newline="") as source:
        reader = csv.DictReader(source)
        if reader.fieldnames != ["region_id", "teryt_code", "population_people"]:
            raise ValueError("Unexpected CSV columns")
        for row in reader:
            region_id = row["region_id"]
            code = row["teryt_code"]
            population_text = row["population_people"]
            if not region_id or len(code) != 2 or not code.isdigit():
                raise ValueError(f"Invalid region key: {row}")
            if not population_text.isdigit():
                raise ValueError(f"Invalid population count: {row}")
            rows.append({"region_id": region_id, "teryt_code": code,
                         "population_people": int(population_text)})
    ids = [row["region_id"] for row in rows]
    if len(rows) != 16 or set(ids) != EXPECTED_IDS or len(ids) != len(set(ids)):
        raise ValueError("CSV must contain exactly the 16 unique Polish ADM1 IDs")
    if sum(row["population_people"] for row in rows) != EXPECTED_TOTAL:
        raise ValueError("National total does not match the GUS reference total")
    rows.sort(key=lambda row: row["region_id"])

    metadata = json.loads(METADATA_PATH.read_text(encoding="utf-8"))
    validate_metadata(metadata)
    data = {"schema_version": 1, "dataset_id": metadata["dataset_id"],
            "region_count": len(rows), "national_population_people": EXPECTED_TOTAL,
            "records": rows}
    data_bytes = serialize_data(data)
    metadata["source_csv_sha256"] = sha256(source_bytes)
    metadata["runtime_data_sha256"] = sha256(data_bytes)
    return metadata, data


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail if generated files are stale")
    args = parser.parse_args()
    metadata, data = build()
    outputs = {
        METADATA_PATH: (json.dumps(metadata, ensure_ascii=False, indent=2) + "\n").encode("utf-8"),
        OUTPUT_PATH: serialize_data(data),
    }
    stale = []
    for path, content in outputs.items():
        if not path.exists() or path.read_bytes() != content:
            stale.append(path)
    if args.check:
        if stale:
            raise SystemExit("Generated population files are stale: " + ", ".join(str(p.relative_to(ROOT)) for p in stale))
        print("Population data is reproducible and up to date")
        return
    for path, content in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        print(f"Wrote {path.relative_to(ROOT)}")


if __name__ == "__main__":
    main()
