"""Report offline geographic-name coverage without confusing equal names with gaps."""
import argparse
import json
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def build_report(country_catalog: dict, country_names: dict, capitals: dict,
                 prng_cities: dict, source_countries: list[dict] | None = None,
                 same_as_source_ids: list[str] | None = None) -> dict:
    country_rows = country_catalog.get("countries", [])
    source_by_id = {row.get("id", ""): row for row in (source_countries or [])}
    accepted_source_forms = set(same_as_source_ids or [])
    region_rows = [row for row in country_catalog.get("regions", [])
                   if row.get("admin_level") == 1]
    countries = []
    for row in sorted(country_rows, key=lambda item: item.get("id", "")):
        country_id = row["id"]
        source_row = source_by_id.get(country_id, {})
        source_name = source_row.get("name", row.get("source_name", row.get("name", "")))
        mapped = country_names.get(country_id)
        game_name = mapped or source_name
        status = ("same_as_source" if country_id in accepted_source_forms and game_name == source_name else
                  "translated" if mapped and game_name != source_name else "missing_translation")
        countries.append({"id": country_id, "source_name": source_name,
                          "source_dataset": "natural-earth-europe-5.1.1" if source_row else
                              row.get("source_ids", [{}])[0].get("dataset_id", "country_catalog"),
                          "source_field": "ADMIN" if source_row else "country_catalog.name",
                          "game_name": game_name, "status": status})

    regions = []
    for row in sorted(region_rows, key=lambda item: item.get("id", "")):
        source_name = row.get("source_name", row.get("name", ""))
        polish_name = row.get("name_pl", "").strip()
        status = ("same_as_source" if not polish_name and row.get("country_id") == "PL" else
                  "missing_translation" if not polish_name else
                  "same_as_source" if polish_name == source_name else "translated")
        regions.append({"id": row["id"], "country_id": row["country_id"],
                        "source_name": source_name,
                        "game_name": polish_name or row.get("name", source_name), "status": status,
                        "source_field": row.get("source_name_field", "PRG.name")})

    cities = []
    for row in sorted(capitals.get("capitals", {}).items()):
        country_id, city = row
        cities.append({"id": country_id + ":capital", "country_id": country_id,
                       "name_pl": city["name"], "source_field": capitals.get("name_source_field", ""),
                       "source_id": city.get("ne_id", ""), "status": "polish_source_field"})
    for city in prng_cities.get("cities", []):
        cities.append({"id": city["id"], "country_id": city["country_id"],
                       "name_pl": city["name"], "source_field": "PRNG.NAZWAGLOWNA",
                       "source_id": city.get("prng_id", ""), "status": "polish_source_name"})
    by_name: dict[str, list[str]] = defaultdict(list)
    for city in cities:
        by_name[city["name_pl"]].append(city["id"])
    duplicate_names = [{"name_pl": name, "ids": sorted(ids)}
                       for name, ids in sorted(by_name.items()) if len(ids) > 1]
    return {
        "schema_version": 1,
        "sources": {
            "country_source": "data/generated/europe-5.1.1/countries.json (imported from Natural Earth ADMIN)",
            "country_names": "data/europe/country_names_pl.json, consumed by CountryDisplayNames",
            "adm1": "data/europe/country_catalog.json:regions[].name_pl",
            "national_capitals": "data/europe/national_capitals.json:capitals[].name",
            "poland_adm1_capitals": "docs/data/PRNG_CAPITALS.json:cities[].name",
        },
        "summary": {
            "countries": {"total": len(countries),
                          "translated": sum(row["status"] == "translated" for row in countries),
                          "same_as_source": sum(row["status"] == "same_as_source" for row in countries),
                          "missing_translation": sum(row["status"] == "missing_translation" for row in countries)},
            "adm1": {"total": len(regions),
                     "translated": sum(row["status"] == "translated" for row in regions),
                     "same_as_source": sum(row["status"] == "same_as_source" for row in regions),
                     "missing_translation": sum(row["status"] == "missing_translation" for row in regions)},
            "cities": {"total": len(cities), "repeated_names_with_distinct_ids": len(duplicate_names)},
        },
        "countries": countries,
        "adm1": regions,
        "cities": sorted(cities, key=lambda row: row["id"]),
        "duplicate_city_names": duplicate_names,
    }


def read_json(path: Path) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, dict):
        raise ValueError(f"Expected a JSON object in {path}")
    return data


def read_source_countries(path: Path) -> list[dict]:
    data = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(data, list) or any(not isinstance(row, dict) for row in data):
        raise ValueError(f"Expected a list of imported country records in {path}")
    return data


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, default=ROOT / "docs/testing/MAP_NAMES_88_REPORT.json")
    parser.add_argument("--europe-dir", type=Path, default=ROOT / "data/generated/europe-5.1.1",
                        help="verified Natural Earth import directory used by the map builder")
    args = parser.parse_args()
    names_document = read_json(ROOT / "data/europe/country_names_pl.json")
    report = build_report(read_json(ROOT / "data/europe/country_catalog.json"),
                          names_document.get("names", {}),
                          read_json(ROOT / "data/europe/national_capitals.json"),
                          read_json(ROOT / "docs/data/PRNG_CAPITALS.json"),
                          read_source_countries(args.europe_dir / "countries.json"),
                          names_document.get("same_as_source", []))
    args.output.parent.mkdir(exist_ok=True, parents=True)
    args.output.write_text(json.dumps(report, ensure_ascii=False, indent=2, sort_keys=True) + "\n",
                           encoding="utf-8", newline="\n")
    print(json.dumps(report["summary"], ensure_ascii=False, sort_keys=True))


if __name__ == "__main__":
    main()
