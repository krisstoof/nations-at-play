"""Validate the pinned Eurostat JSON-stat slice and write deterministic runtime packs."""

from __future__ import annotations

import argparse
import csv
import datetime as dt
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE_PATH = ROOT / "docs/data/EUROSTAT_POPULATION_2025.json"
REGISTRY_PATH = ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv"
OUTPUT_ROOT = ROOT / "data/population"
INDEX_PATH = OUTPUT_ROOT / "index.json"
COVERAGE_PATH = ROOT / "docs/data/EUROPE_STATISTICS_COVERAGE.csv"
COUNTRY_CATALOG_PATH = ROOT / "data/europe/country_catalog.json"
COUNTRIES = {"DE": 1, "CZ": 3, "SK": 3}
COUNTRY_SOURCE_CODES = {"DE": "DEU", "CZ": "CZE", "SK": "SVK"}
EXPECTED_COUNTS = {"DE": 16, "CZ": 14, "SK": 8}
SOURCE_ID = "EUROSTAT-DEMO_R_PJANAGGR3-2025"
DATASET_PAGE = "https://ec.europa.eu/eurostat/databrowser/view/demo_r_pjanaggr3/default/table?lang=en"
LICENSE_URL = "https://ec.europa.eu/eurostat/web/main/help/copyright-notice"
COLLECTED_AT = "2027-01-01"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def read_registry() -> dict[str, list[dict[str, str]]]:
    result = {country: [] for country in COUNTRIES}
    with REGISTRY_PATH.open("r", encoding="utf-8-sig", newline="") as source:
        for row in csv.DictReader(source):
            country = row["country_id"]
            if country in result and row["identity_dataset_id"] == "nuts-2024-adm1-register":
                result[country].append(row)
    for country, expected in EXPECTED_COUNTS.items():
        rows = result[country]
        ids = [row["identity_code"] for row in rows]
        region_ids = [f"{country}-ADM1-{code}" for code in ids]
        if len(rows) != expected or len(set(ids)) != expected or len(set(region_ids)) != expected:
            raise ValueError(f"Registry must contain exactly {expected} unique {country} ADM1 identities")
    return result


def read_json_stat(source_bytes: bytes) -> tuple[dict[str, int], dict[str, int], str]:
    data = json.loads(source_bytes)
    if data.get("extension", {}).get("id") != "DEMO_R_PJANAGGR3":
        raise ValueError("Pinned source is not Eurostat DEMO_R_PJANAGGR3")
    if data.get("id") != ["freq", "unit", "sex", "age", "geo", "time"]:
        raise ValueError("Unexpected Eurostat JSON-stat dimensions")
    for dimension, expected in {"freq": "A", "unit": "NR", "sex": "T", "age": "TOTAL", "time": "2025"}.items():
        index = data.get("dimension", {}).get(dimension, {}).get("category", {}).get("index", {})
        if index != {expected: 0}:
            raise ValueError(f"Eurostat response must contain only {dimension}={expected}")
    geo_index = data["dimension"]["geo"]["category"]["index"]
    values = data.get("value", {})
    if not isinstance(values, dict):
        raise ValueError("Eurostat value payload must be a sparse JSON-stat object")
    populations = {}
    for code, position in geo_index.items():
        value = values.get(str(position))
        if isinstance(value, bool) or not isinstance(value, int) or value < 0:
            raise ValueError(f"Missing or invalid population for Eurostat geography {code}")
        populations[code] = value
    updated = data.get("updated")
    if not isinstance(updated, str) or not updated:
        raise ValueError("Eurostat source has no update timestamp")
    return populations, geo_index, updated


def serialize_runtime(dataset_id: str, rows: list[dict], national_total: int) -> bytes:
    data = {"schema_version": 1, "dataset_id": dataset_id, "region_count": len(rows),
            "national_population_people": national_total, "records": rows}
    return (json.dumps(data, ensure_ascii=False, indent=2) + "\n").encode("utf-8")


def build_outputs() -> dict[Path, bytes]:
    source_bytes = SOURCE_PATH.read_bytes()
    populations, geo_index, source_updated = read_json_stat(source_bytes)
    registry = read_registry()
    for country in COUNTRIES:
        if country not in populations:
            raise ValueError(f"Eurostat slice is missing country aggregate {country}")
    outputs: dict[Path, bytes] = {}
    existing_index = json.loads(INDEX_PATH.read_text(encoding="utf-8")) if INDEX_PATH.exists() else {"datasets": []}
    index_entries = [{"metadata_file": "pl-adm1-2024/metadata.json"}]
    for country, nuts_level in COUNTRIES.items():
        region_rows = registry[country]
        records = []
        for row in region_rows:
            code = row["identity_code"]
            if code not in populations:
                raise ValueError(f"Eurostat slice is missing ADM1 geography {code}")
            records.append({"region_id": f"{country}-ADM1-{code}", "source_code": code,
                            "population_people": populations[code]})
        records.sort(key=lambda row: row["region_id"])
        regional_total = sum(row["population_people"] for row in records)
        national_total = populations[country]
        if regional_total != national_total:
            raise ValueError(f"{country} ADM1 sum {regional_total} differs from Eurostat ADM0 {national_total}")
        country_packages = [(0, [{"region_id": f"ADM0-{country}", "source_code": COUNTRY_SOURCE_CODES[country],
                                 "population_people": national_total}], national_total),
                            (1, records, national_total)]
        for level, package_records, total in country_packages:
            dataset_id = f"eurostat-{country.lower()}-adm{level}-population-2025-01-01"
            relative_directory = Path(f"{country.lower()}-adm{level}-eurostat-2025")
            data_path = OUTPUT_ROOT / relative_directory / "population.json"
            metadata_path = OUTPUT_ROOT / relative_directory / "metadata.json"
            runtime_bytes = serialize_runtime(dataset_id, package_records, total)
            metadata = {
                "schema_version": 2,
                "dataset_id": dataset_id,
                "source_id": SOURCE_ID,
                "source_name": "Eurostat, population on 1 January by broad age group, sex and NUTS 3 region",
                "publisher": "Eurostat",
                "publication_title": "Population on 1 January by broad age group, sex and NUTS 3 region",
                "publication_year": 2025,
                "source_url": DATASET_PAGE,
                "source_table": "DEMO_R_PJANAGGR3",
                "source_page": 0,
                "country_id": country,
                "admin_level": level,
                "reference_date": "2025-01-01",
                "administrative_reference_date": "2025-01-01",
                "value_status": "observed",
                "unit": "persons",
                "expected_region_count": len(package_records),
                "expected_national_population": total,
                "is_synthetic": False,
                "source_data_file": "res://docs/data/EUROSTAT_POPULATION_2025.json",
                "source_data_sha256": sha256(source_bytes),
                "source_updated_at": source_updated,
                "source_nuts_level": nuts_level if level == 1 else 0,
                "source_country_geo": country,
                "license": "Eurostat data may be reused when the source is acknowledged.",
                "license_url": LICENSE_URL,
                "attribution": "Eurostat, DEMO_R_PJANAGGR3, accessed 2027-01-01. Values are population on 2025-01-01.",
                "data_collected_at": COLLECTED_AT,
                "updated_at": COLLECTED_AT,
                "runtime_data_file": f"res://data/population/{relative_directory.as_posix()}/population.json",
                "runtime_data_sha256": sha256(runtime_bytes),
            }
            outputs[data_path] = runtime_bytes
            outputs[metadata_path] = (json.dumps(metadata, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
            index_entries.append({"metadata_file": f"{relative_directory.as_posix()}/metadata.json"})
    index_entries.extend(row for row in existing_index.get("datasets", [])
                         if "-adm0-world-bank-2024/metadata.json" in row.get("metadata_file", ""))
    index = {"schema_version": 1, "index_id": "europe-population-v1", "datasets": index_entries}
    outputs[INDEX_PATH] = (json.dumps(index, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    country_catalog = json.loads(COUNTRY_CATALOG_PATH.read_text(encoding="utf-8"))
    population_country_counts = {country: count for country, count in EXPECTED_COUNTS.items()}
    coverage_lines = ["country_id,adm0_population,adm0_reference_date,adm1_population,adm1_unit_count,adm1_reference_date,model_data_ready,campaign_ready"]
    for country in sorted(country_catalog["countries"], key=lambda row: row["id"]):
        country_id = country["id"]
        has_world_bank_adm0 = any(country_id.lower() + "-adm0-world-bank-2024/metadata.json" in row.get("metadata_file", "")
                                  for row in index_entries)
        adm0_status = "available" if country_id in COUNTRIES else ("available_estimate" if has_world_bank_adm0 else "no_data")
        adm1_status = "available" if country_id in COUNTRIES or country_id == "PL" else "no_data"
        adm1_count = population_country_counts.get(country_id, 16 if country_id == "PL" else 0)
        coverage_lines.append(",".join([country_id, adm0_status,
            "2025-01-01" if country_id in COUNTRIES else ("2024 annual estimate" if has_world_bank_adm0 else ""), adm1_status, str(adm1_count),
            "2025-01-01" if country_id in COUNTRIES else ("2024-12-31" if country_id == "PL" else ""),
            "not_configured", "available" if country_id == "PL" else "not_enabled"]))
    outputs[COVERAGE_PATH] = ("\n".join(coverage_lines) + "\n").encode("utf-8")
    return outputs


def run(check: bool = False) -> None:
    outputs = build_outputs()
    stale = [path for path, content in outputs.items() if not path.exists() or path.read_bytes() != content]
    if check:
        if stale:
            raise SystemExit("Generated Eurostat population files are stale: " + ", ".join(str(path) for path in stale))
        print(f"Eurostat population files are reproducible and up to date ({len(outputs)} files)")
        return
    for path, content in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        print(f"Wrote {path}")


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail if generated files are stale")
    args = parser.parse_args()
    run(check=args.check)


if __name__ == "__main__":
    main()
