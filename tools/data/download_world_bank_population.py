"""Download the pinned World Bank WDI population series for European ADM0 entries."""

from __future__ import annotations

import argparse
import json
from pathlib import Path
from urllib.request import urlopen

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "docs/data/WORLD_BANK_POPULATION_2024.json"
URL = "https://api.worldbank.org/v2/country/all/indicator/SP.POP.TOTL?date=2024&format=json&per_page=20000"


def download() -> bytes:
    with urlopen(URL, timeout=60) as response:
        if response.status != 200:
            raise RuntimeError(f"World Bank returned HTTP {response.status}")
        content = response.read()
    parsed = json.loads(content)
    if not isinstance(parsed, list) or len(parsed) != 2 or parsed[0].get("total", 0) <= 0:
        raise ValueError("Unexpected World Bank API response")
    if any(row.get("indicator", {}).get("id") != "SP.POP.TOTL" or row.get("date") != "2024"
           for row in parsed[1]):
        raise ValueError("World Bank response contains a different indicator or year")
    return content


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="verify the endpoint without writing")
    args = parser.parse_args()
    content = download()
    if args.check:
        print(f"World Bank population response verified: {len(content)} bytes")
        return
    OUTPUT.write_bytes(content)
    print(f"Wrote {OUTPUT} ({len(content)} bytes)")


if __name__ == "__main__":
    main()
