"""Download the pinned Eurostat population slice used by the Europe importer."""

from __future__ import annotations

import argparse
import csv
import json
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[2]
REGISTRY = ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv"
OUTPUT = ROOT / "docs/data/EUROSTAT_POPULATION_2025.json"
ENDPOINT = "https://ec.europa.eu/eurostat/api/dissemination/statistics/1.0/data/DEMO_R_PJANAGGR3"
COUNTRIES = {"DE", "CZ", "SK"}


def load_geo_codes() -> list[str]:
    codes: set[str] = set(COUNTRIES)
    with REGISTRY.open("r", encoding="utf-8-sig", newline="") as source:
        for row in csv.DictReader(source):
            if row["country_id"] in COUNTRIES and row["identity_dataset_id"] == "nuts-2024-adm1-register":
                codes.add(row["identity_code"])
    if len(codes) != 41:
        raise ValueError(f"Expected 38 ADM1 IDs and 3 country IDs, found {len(codes) - 3} ADM1 IDs")
    return sorted(codes)


def download() -> bytes:
    params = [("lang", "en"), ("freq", "A"), ("unit", "NR"), ("sex", "T"),
              ("age", "TOTAL"), ("time", "2025")]
    params.extend(("geo", code) for code in load_geo_codes())
    request_url = ENDPOINT + "?" + urlencode(params)
    with urlopen(request_url, timeout=60) as response:
        if response.status != 200:
            raise RuntimeError(f"Eurostat returned HTTP {response.status}")
        content = response.read()
    parsed = json.loads(content)
    if parsed.get("extension", {}).get("id") != "DEMO_R_PJANAGGR3":
        raise ValueError("Eurostat response dataset ID does not match the requested table")
    if parsed.get("id") != ["freq", "unit", "sex", "age", "geo", "time"]:
        raise ValueError("Unexpected Eurostat JSON-stat dimensions")
    if parsed.get("dimension", {}).get("time", {}).get("category", {}).get("index") != {"2025": 0}:
        raise ValueError("Eurostat response does not contain exactly 2025")
    return content


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="verify the endpoint without writing the pinned response")
    args = parser.parse_args()
    content = download()
    if args.check:
        print(f"Eurostat population response verified: {len(content)} bytes")
        return
    OUTPUT.write_bytes(content)
    print(f"Wrote {OUTPUT} ({len(content)} bytes)")


if __name__ == "__main__":
    main()
