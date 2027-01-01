"""Import the pinned World Bank WDI population series for European ADM0 entries."""

from __future__ import annotations

import csv
import datetime as dt
import hashlib
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE_PATH = ROOT / "docs/data/WORLD_BANK_POPULATION_2024.json"
COUNTRY_CATALOG = ROOT / "data/europe/country_catalog.json"
INDEX_PATH = ROOT / "data/population/index.json"
COVERAGE_PATH = ROOT / "docs/data/EUROPE_STATISTICS_COVERAGE.csv"
OUTPUT_ROOT = ROOT / "data/population"
EXCLUDED = {"DE", "CZ", "SK", "PL"}
COUNTRY_CODE_OVERRIDES = {"XK": "XKX"}
REMOVED_RUNTIME_FILES = (
    OUTPUT_ROOT / "pl-adm0-world-bank-2024/metadata.json",
    OUTPUT_ROOT / "pl-adm0-world-bank-2024/population.json",
)
SOURCE_ID = "WORLD_BANK-WDI-SP.POP.TOTL-2024"
SOURCE_URL = "https://api.worldbank.org/v2/country/all/indicator/SP.POP.TOTL?date=2024&format=json&per_page=20000"
LICENSE_URL = "https://datacatalog.worldbank.org/public-licenses#cc-by"
COLLECTED_AT = "2027-01-01"


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def country_codes() -> dict[str, str]:
    catalog = json.loads(COUNTRY_CATALOG.read_text(encoding="utf-8"))
    codes = {}
    for country in catalog["countries"]:
        alpha3 = next((row["value"] for row in country.get("source_ids", [])
                       if row.get("field") == "import.iso_alpha3"), None)
        if alpha3:
            codes[country["id"]] = alpha3
    return codes


def population_rows() -> dict[str, dict]:
    payload = json.loads(SOURCE_PATH.read_text(encoding="utf-8"))
    if not isinstance(payload, list) or len(payload) != 2 or payload[0].get("lastupdated") != "2026-12-16":
        raise ValueError("Pinned World Bank response metadata changed")
    result = {}
    for row in payload[1]:
        code = row.get("countryiso3code")
        if row.get("indicator", {}).get("id") != "SP.POP.TOTL" or row.get("date") != "2024":
            raise ValueError("Unexpected World Bank population row")
        value = row.get("value")
        if code and isinstance(value, int) and value > 0:
            if code in result:
                raise ValueError(f"Duplicate World Bank country code {code}")
            result[code] = row
    return result


def runtime_bytes(dataset_id: str, code: str, population: int) -> bytes:
    payload = {"schema_version": 1, "dataset_id": dataset_id, "region_count": 1,
               "national_population_people": population,
               "records": [{"region_id": f"ADM0-{code}", "source_code": country_codes()[code],
                            "population_people": population}]}
    return (json.dumps(payload, ensure_ascii=False, indent=2) + "\n").encode("utf-8")


def build_outputs() -> dict[Path, bytes]:
    source_bytes = SOURCE_PATH.read_bytes()
    rows_by_code = population_rows()
    iso3_by_country = country_codes()
    outputs: dict[Path, bytes] = {}
    index = json.loads(INDEX_PATH.read_text(encoding="utf-8"))
    index_entries = [row for row in index["datasets"]
                     if "-adm0-world-bank-2024/metadata.json" not in row.get("metadata_file", "")]
    coverage = {}
    with COVERAGE_PATH.open("r", encoding="utf-8-sig", newline="") as ledger:
        for row in csv.DictReader(ledger):
            coverage[row["country_id"]] = row
    for country_id, catalog_iso3 in sorted(iso3_by_country.items()):
        source_iso3 = COUNTRY_CODE_OVERRIDES.get(country_id, catalog_iso3)
        if country_id in EXCLUDED or source_iso3 not in rows_by_code:
            continue
        population = int(rows_by_code[source_iso3]["value"])
        dataset_id = f"world-bank-{country_id.lower()}-adm0-population-2024"
        relative_directory = Path(f"{country_id.lower()}-adm0-world-bank-2024")
        data_path = OUTPUT_ROOT / relative_directory / "population.json"
        metadata_path = OUTPUT_ROOT / relative_directory / "metadata.json"
        data = runtime_bytes(dataset_id, country_id, population)
        metadata = {
            "schema_version": 2,
            "dataset_id": dataset_id,
            "source_id": SOURCE_ID,
            "source_name": "World Bank, World Development Indicators, Population, total, 2024 annual estimate",
            "publisher": "World Bank",
            "publication_title": "World Development Indicators: Population, total",
            "publication_year": 2024,
            "source_url": SOURCE_URL,
            "source_table": "SP.POP.TOTL",
            "source_page": 0,
            "country_id": country_id,
            "admin_level": 0,
            "reference_date": "2024-12-31",
            "administrative_reference_date": "2025-01-01",
            "reference_period": "2024 annual estimate; this is not an exact 2024-12-31 observation",
            "value_status": "estimate",
            "unit": "persons",
            "expected_region_count": 1,
            "expected_national_population": population,
            "is_synthetic": False,
            "source_data_file": "res://docs/data/WORLD_BANK_POPULATION_2024.json",
            "source_data_sha256": sha256(source_bytes),
            "source_updated_at": "2026-12-16",
            "license": "Creative Commons Attribution 4.0 International (CC BY 4.0)",
            "license_url": LICENSE_URL,
            "attribution": "World Bank, World Development Indicators, SP.POP.TOTL, accessed 2027-01-01. Annual 2024 estimate.",
            "data_collected_at": COLLECTED_AT,
            "updated_at": COLLECTED_AT,
            "runtime_data_file": f"res://data/population/{relative_directory.as_posix()}/population.json",
            "runtime_data_sha256": sha256(data),
        }
        if country_id in COUNTRY_CODE_OVERRIDES:
            metadata["source_country_code"] = source_iso3
        outputs[data_path] = data
        outputs[metadata_path] = (json.dumps(metadata, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
        index_entries.append({"metadata_file": f"{relative_directory.as_posix()}/metadata.json"})
        coverage_row = coverage[country_id]
        coverage_row["adm0_population"] = "available_estimate"
        coverage_row["adm0_reference_date"] = "2024 annual estimate"
    coverage["PL"]["adm0_population"] = "no_data"
    coverage["PL"]["adm0_reference_date"] = ""
    index["datasets"] = index_entries
    outputs[INDEX_PATH] = (json.dumps(index, ensure_ascii=False, indent=2) + "\n").encode("utf-8")
    fieldnames = ["country_id", "adm0_population", "adm0_reference_date", "adm1_population",
                  "adm1_unit_count", "adm1_reference_date", "model_data_ready", "campaign_ready"]
    lines = [",".join(fieldnames)]
    for country_id in sorted(coverage):
        lines.append(",".join(coverage[country_id][field] for field in fieldnames))
    outputs[COVERAGE_PATH] = ("\n".join(lines) + "\n").encode("utf-8")
    return outputs


def run(check: bool = False) -> None:
    outputs = build_outputs()
    stale = [path for path, content in outputs.items() if not path.exists() or path.read_bytes() != content]
    if check:
        stale.extend(path for path in REMOVED_RUNTIME_FILES if path.exists())
        if stale:
            raise SystemExit("Generated World Bank population files are stale: " + ", ".join(str(path) for path in stale))
        print(f"World Bank population files are reproducible and up to date ({len(outputs)} files)")
        return
    for path in REMOVED_RUNTIME_FILES:
        path.unlink(missing_ok=True)
    removed_directory = OUTPUT_ROOT / "pl-adm0-world-bank-2024"
    if removed_directory.is_dir():
        removed_directory.rmdir()
    for path, content in outputs.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(content)
        print(f"Wrote {path}")


def main() -> None:
    import argparse
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail if generated files are stale")
    args = parser.parse_args()
    run(check=args.check)


if __name__ == "__main__":
    main()
