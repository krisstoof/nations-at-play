"""Build and validate the metadata-only European country registry."""
from __future__ import annotations

import argparse
import csv
import hashlib
from datetime import date
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CATALOG_PATH = ROOT / "data/europe/country_catalog.json"
FIXTURE_PATH = ROOT / "tests/fixtures/country_profiles_m3.json"
COUNTRY_NAME_PATH = ROOT / "data/europe/country_names_pl.json"
EUROPE_MANIFEST_PATH = ROOT / "data/manifests/natural-earth-europe-5.1.1.json"
PRG_MANIFEST_PATH = ROOT / "data/manifests/prg-pl-2025.json"
POPULATION_METADATA_PATH = ROOT / "data/population/pl-adm1-2024/metadata.json"
ADM1_REGISTRY_PATH = ROOT / "docs/data/PL_ADM1_REGISTRY.csv"
NEIGHBOR_ADM1_REGISTRY_PATH = ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv"
NEIGHBOR_ADM1_IDENTITY_EXCEPTIONS_PATH = ROOT / "docs/data/ADM1_IDENTITY_EXCEPTIONS.csv"
NEIGHBOR_ADM1_MANIFEST_PATH = ROOT / "data/manifests/natural-earth-admin1-5.1.1.json"
NUTS_MANIFEST_PATH = ROOT / "data/manifests/nuts-2024-adm1-register.json"
ADM1_COVERAGE_REPORT_PATH = ROOT / "docs/data/ADM1_EUROPE_COVERAGE.csv"

SOURCE_ALPHA3 = {
    "AD": "AND", "AL": "ALB", "AT": "AUT", "AX": "ALA", "BA": "BIH",
    "BE": "BEL", "BG": "BGR", "BY": "BLR", "CH": "CHE", "CZ": "CZE",
    "DE": "DEU", "DK": "DNK", "EE": "EST", "ES": "ESP", "FI": "FIN",
    "FO": "FRO", "FR": "FRA", "GB": "GBR", "GG": "GGY", "GI": "GIB",
    "GR": "GRC", "HR": "HRV", "HU": "HUN", "IE": "IRL", "IM": "IMN",
    "IS": "ISL", "IT": "ITA", "JE": "JEY", "LI": "LIE", "LT": "LTU",
    "LU": "LUX", "LV": "LVA", "MC": "MCO", "MD": "MDA", "ME": "MNE",
    "MK": "MKD", "MT": "MLT", "NL": "NLD", "NO": "NOR", "PL": "POL",
    "PT": "PRT", "RO": "ROU", "RS": "SRB", "RU": "RUS", "SE": "SWE",
    "SI": "SVN", "SK": "SVK", "SM": "SMR", "UA": "UKR", "VA": "VAT",
    "XK": "KOS",
}
FALLBACK_NAMES_PL = {
    "AX": "Wyspy Alandzkie", "GG": "Guernsey", "GI": "Gibraltar",
    "JE": "Jersey", "LI": "Liechtenstein", "SM": "San Marino",
}
TERRITORY_TYPES = {
    "AX": ("dependent_territory", "FI"),
    "FO": ("dependent_territory", "DK"),
    "GG": ("dependent_territory", "GB"),
    "GI": ("overseas_part", "GB"),
    "IM": ("dependent_territory", "GB"),
    "JE": ("dependent_territory", "GB"),
    "XK": ("disputed_area", None),
}
REQUIRED_COVERAGE = ("adm0", "adm1", "adm2", "simulation", "sandbox", "political_campaign")
AVAILABILITY_STATES = {"available", "not_applicable", "no_data", "unavailable", "unknown"}
PARTY_SYSTEMS = {"multi_party", "single_party", "nonpartisan", "unknown"}


def read_json(path: Path) -> dict:
    return json.loads(path.read_text(encoding="utf-8"))


def sha256_file(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def source_ref(dataset_id: str, field: str, value: str) -> dict:
    return {"dataset_id": dataset_id, "field": field, "value": value}


def layer(status: str, count: int | None, source_ids: list[dict] | None = None,
          reason: str | None = None) -> dict:
    result = {"status": status, "count": count, "source_ids": source_ids or []}
    if reason:
        result["reason"] = reason
    return result


def _read_adm1_registry() -> list[dict]:
    with ADM1_REGISTRY_PATH.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    if len(rows) != 16:
        raise ValueError(f"Expected 16 Polish ADM1 rows, found {len(rows)}")
    return [{
        "id": row["region_id"], "country_id": "PL", "parent_id": "PL",
        "admin_level": 1, "identity_code": row["teryt_code"],
        "source_code": row["teryt_code"], "name": row["name"],
        "identity_dataset_id": "terc-pl-2025", "identity_reference_date": "2025-01-01",
        "name_source": source_ref("prg-pl-2025", "name", row["name"]),
        "administrative_unit_type": "voivodeship",
        "territorial_status": "standard", "territorial_note": "",
        "source_ids": [source_ref("terc-pl-2025", "JPT_KOD_JE", row["teryt_code"]),
                       source_ref("prg-pl-2025", "JPT_KOD_JE", row["teryt_code"])],
    } for row in rows]


def _read_neighbor_adm1_registry() -> list[dict]:
    with NEIGHBOR_ADM1_REGISTRY_PATH.open(encoding="utf-8-sig", newline="") as stream:
        rows = list(csv.DictReader(stream))
    manifest = read_json(NEIGHBOR_ADM1_MANIFEST_PATH)
    nuts_manifest = read_json(NUTS_MANIFEST_PATH)
    expected_counts = manifest["expected_feature_counts"]
    actual_counts = {country_id: sum(row.get("country_id") == country_id for row in rows)
                     for country_id in expected_counts}
    if actual_counts != expected_counts or len(rows) != sum(expected_counts.values()):
        raise ValueError(f"European ADM1 registry counts differ from the pinned manifest: {actual_counts}")
    required = {"country_id", "identity_code", "identity_dataset_id", "ne_adm1_code",
                "iso_3166_2", "local_name", "source_name", "local_name_field", "name_pl",
                "name_pl_source_url", "administrative_unit_type", "territorial_status",
                "territorial_note"}
    if not rows or set(rows[0]) != required:
        raise ValueError("Invalid neighboring ADM1 registry columns")
    with NEIGHBOR_ADM1_IDENTITY_EXCEPTIONS_PATH.open(encoding="utf-8-sig", newline="") as stream:
        exception_rows = list(csv.DictReader(stream))
    exception_fields = {"country_id", "identity_dataset_id", "ne_adm1_code", "source_field",
                        "source_code", "canonical_code", "reason"}
    if not exception_rows or set(exception_rows[0]) != exception_fields:
        raise ValueError("Invalid neighboring ADM1 identity exception columns")
    exceptions = {row["ne_adm1_code"]: row for row in exception_rows}
    if len(exceptions) != len(exception_rows):
        raise ValueError("Duplicate neighboring ADM1 identity exception feature")
    region_ids = set()
    source_codes = set()
    used_exceptions = set()
    regions = []
    for row in rows:
        country_id = row["country_id"]
        identity_code = row["identity_code"]
        identity_dataset_id = row["identity_dataset_id"]
        ne_code = row["ne_adm1_code"]
        region_id = f"{country_id}-ADM1-{identity_code}"
        if (not country_id or not identity_code or not ne_code or not row["local_name"].strip()
                or not row["source_name"].strip()):
            raise ValueError(f"Incomplete neighboring ADM1 registry row: {row}")
        if region_id in region_ids or (country_id, identity_code) in source_codes:
            raise ValueError(f"Duplicate neighboring ADM1 identity: {region_id}")
        if identity_dataset_id not in {manifest["dataset_id"], nuts_manifest["dataset_id"]}:
            raise ValueError(f"Unknown ADM1 identity source: {identity_dataset_id}")
        exception = exceptions.get(ne_code)
        if identity_dataset_id == manifest["dataset_id"]:
            expected_identity = row["iso_3166_2"]
            if exception is not None:
                if (exception["country_id"] != country_id
                        or exception["identity_dataset_id"] != manifest["dataset_id"]
                        or exception["source_field"] != "iso_3166_2"
                        or exception["source_code"] != row["iso_3166_2"]
                        or exception["canonical_code"] != identity_code
                        or not exception["reason"].strip()):
                    raise ValueError(f"Invalid neighboring ADM1 identity exception for {ne_code}")
                expected_identity = exception["canonical_code"]
                used_exceptions.add(ne_code)
            if expected_identity != identity_code:
                raise ValueError(f"Natural Earth canonical identity differs for {ne_code}")
        elif exception is not None:
            raise ValueError(f"Identity exception cannot target NUTS ADM1 feature {ne_code}")
        if not row["name_pl"].strip() or not row["local_name_field"].strip():
            raise ValueError(f"Incomplete ADM1 name metadata: {region_id}")
        if country_id == "AT" and not row["name_pl_source_url"].startswith("https://"):
            raise ValueError(f"Austria ADM1 display name source is missing: {region_id}")
        if row["territorial_status"] not in {"standard", "de_facto_disputed"}:
            raise ValueError(f"Invalid ADM1 territorial status: {region_id}")
        if row["territorial_status"] == "de_facto_disputed" and not row["territorial_note"].strip():
            raise ValueError(f"Disputed ADM1 identity needs a status note: {region_id}")
        region_ids.add(region_id)
        source_codes.add((country_id, identity_code))
        identity_reference_date = nuts_manifest["reference_date"] \
            if identity_dataset_id == nuts_manifest["dataset_id"] else None
        source_references = [
            source_ref(identity_dataset_id,
                       "NUTS_ID" if identity_dataset_id == nuts_manifest["dataset_id"] else "iso_3166_2",
                       identity_code if identity_dataset_id == nuts_manifest["dataset_id"]
                       else row["iso_3166_2"]),
            source_ref(manifest["dataset_id"], "adm1_code", ne_code),
        ]
        if identity_dataset_id == nuts_manifest["dataset_id"]:
            source_references.append(source_ref(manifest["dataset_id"], "iso_3166_2", row["iso_3166_2"]))
        source_name_dataset = nuts_manifest["dataset_id"] if identity_dataset_id == nuts_manifest["dataset_id"] \
            else manifest["dataset_id"]
        source_name_field = "NAME_LATN" if identity_dataset_id == nuts_manifest["dataset_id"] \
            else row["local_name_field"]
        name_pl_source_url = row["name_pl_source_url"]
        name_pl_source_dataset_id = (
            "prng-world-2019" if name_pl_source_url.startswith("https://ogcapi.geoportal.gov.pl/")
            else "ksng-world-gazetteer-europe-ii-2010" if country_id == "AT" else None
        )
        if country_id == "AT" and not name_pl_source_dataset_id:
            raise ValueError(f"Unknown Polish name source for {region_id}: {name_pl_source_url}")
        if name_pl_source_dataset_id:
            source_references.append(source_ref(name_pl_source_dataset_id, "name_pl", row["name_pl"]))
        regions.append({
            "id": region_id, "country_id": country_id, "parent_id": country_id,
            "admin_level": 1, "identity_code": identity_code, "source_code": identity_code,
            "source_code_field": "NUTS_ID" if identity_dataset_id == nuts_manifest["dataset_id"]
            else "iso_3166_2",
            "identity_dataset_id": identity_dataset_id,
            "identity_reference_date": identity_reference_date,
            "name": row["local_name"],
            "source_name": row["source_name"],
            "source_name_field": source_name_field,
            "name_pl": row["name_pl"],
            "name_pl_source_url": name_pl_source_url or None,
            "administrative_unit_type": row["administrative_unit_type"],
            "territorial_status": row["territorial_status"],
            "territorial_note": row["territorial_note"],
            "name_source": source_ref(source_name_dataset, source_name_field, row["source_name"]),
            "source_ids": source_references,
        })
    if used_exceptions != set(exceptions):
        raise ValueError(f"Neighbor ADM1 identity exceptions were not applied: "
                         f"{sorted(set(exceptions).difference(used_exceptions))}")
    return regions


def build_catalog() -> dict:
    ne = read_json(EUROPE_MANIFEST_PATH)
    neighbor_ne = read_json(NEIGHBOR_ADM1_MANIFEST_PATH)
    nuts = read_json(NUTS_MANIFEST_PATH)
    prg = read_json(PRG_MANIFEST_PATH)
    names = read_json(COUNTRY_NAME_PATH)["names"]
    population = read_json(POPULATION_METADATA_PATH)
    country_ids = ne["expected_country_ids"]
    if set(country_ids) != set(SOURCE_ALPHA3):
        raise ValueError("Natural Earth country IDs differ from the explicit source-code map")

    sources = [
        {
            "dataset_id": ne["dataset_id"], "publisher": ne["source"],
            "version": ne["source_release"], "reference_date": ne["boundary_reference_date"],
            "geometry_snapshot_date": ne["geometry_snapshot_date"], "source_crs": ne["source_crs"],
            "target_crs": ne["target_crs"], "sha256": ne["sha256"],
            "attribution": ne["attribution"], "license": ne["license"],
            "license_url": ne["license_url"], "redistribution_scope": ne["redistribution_scope"],
            "boundary_date_note": ne["boundary_date_note"],
            "import_id_fields": {"iso_alpha2": "normalized stable country ID", "iso_alpha3": "source_code"},
            "id_exceptions": ne["id_exceptions"],
        },
        {
            "dataset_id": neighbor_ne["dataset_id"], "publisher": neighbor_ne["source"],
            "version": neighbor_ne["source_release"],
            "reference_date": neighbor_ne["boundary_reference_date"],
            "geometry_snapshot_date": neighbor_ne["geometry_snapshot_date"],
            "source_crs": neighbor_ne["source_crs"], "target_crs": neighbor_ne["target_crs"],
            "sha256": neighbor_ne["sha256"], "attribution": neighbor_ne["attribution"],
            "license": neighbor_ne["license"], "license_url": neighbor_ne["license_url"],
            "redistribution_scope": neighbor_ne["redistribution_scope"],
            "boundary_date_note": neighbor_ne["boundary_date_note"],
            "identity_exception_register_path": str(NEIGHBOR_ADM1_IDENTITY_EXCEPTIONS_PATH.relative_to(ROOT)),
            "identity_exception_register_sha256": sha256_file(NEIGHBOR_ADM1_IDENTITY_EXCEPTIONS_PATH),
            "canonical_identity_registry_path": str(NEIGHBOR_ADM1_REGISTRY_PATH.relative_to(ROOT)),
            "canonical_identity_registry_sha256": sha256_file(NEIGHBOR_ADM1_REGISTRY_PATH),
            "import_id_fields": {"adm1_code": "Natural Earth feature key",
                                  "iso_3166_2": "original Natural Earth source identifier; canonical identity_code is registered separately",
                                  "identity_code": "canonical administrative identity from docs/data/NEIGHBOR_ADM1_REGISTRY.csv"},
        },
        {
            "dataset_id": "ksng-world-gazetteer-europe-ii-2010",
            "publisher": "Główny Urząd Geodezji i Kartografii / Komisja Standaryzacji Nazw Geograficznych",
            "version": "2010", "reference_date": "2010", "source_crs": None,
            "source_url": "https://www.gov.pl/attachment/695f4432-bd0d-4d9b-8180-0921d4c1ea6f#page=21",
            "attribution": "Nazewnictwo geograficzne świata, Zeszyt 12: Europa, Część II, Austria, Jednostki administracyjne, p. 21.",
            "license": None,
            "reuse_terms_url": "https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego",
            "redistribution_scope": "Used as the source for standardized Polish names of Austrian administrative units. The publication states it reflects 2010 and is not updated. No separate license is recorded.",
        },
        {
            "dataset_id": "prng-world-2019",
            "publisher": "Główny Urząd Geodezji i Kartografii / Komisja Standaryzacji Nazw Geograficznych",
            "version": "Urzędowy wykaz polskich nazw geograficznych świata, wydanie II (2019)",
            "reference_date": "2021-11-19", "source_crs": None,
            "source_url": "https://ogcapi.geoportal.gov.pl/res/ims/maps/PRNG/apiFeatures/collections/PolskaNazwaGeograficznaSwiata/",
            "attribution": "PRNG, collection PolskaNazwaGeograficznaSwiata; individual feature URLs are stored in the Austrian ADM1 identity registry.",
            "license": None,
            "reuse_terms_url": "https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego",
            "redistribution_scope": "Used for standardized Polish names of Austrian administrative units. Individual PRNG records in this batch carry a 2021-11-19 update date. No separate license is recorded.",
        },
        {
            "dataset_id": nuts["dataset_id"], "publisher": nuts["source"],
            "version": nuts["source_release"], "reference_date": nuts["reference_date"],
            "source_crs": nuts["source_crs"], "target_crs": nuts["target_crs"],
            "sha256": nuts["sha256"], "attribution": nuts["attribution"],
            "license": nuts["license"], "license_url": nuts["license_url"],
            "redistribution_scope": nuts["redistribution_scope"],
            "registry_artifact_path": nuts["registry_path"],
            "import_id_fields": {"NUTS_ID": "identity registry source for canonical LT/CZ/DE/SK identity_code"},
        },
        {
            "dataset_id": prg["dataset_id"], "publisher": "GUGiK", "version": prg["edition"],
            "reference_date": prg["reference_date"], "geometry_snapshot_date": prg["geometry_snapshot_date"],
            "source_crs": prg["source_crs"], "sha256": prg["sha256"],
            "attribution": prg["attribution"], "license": prg["license"],
            "reuse_terms_url": prg["reuse_terms_url"],
            "redistribution_scope": prg["redistribution_scope"],
            "acquired_at": prg["download_date"],
        },
        {
            "dataset_id": "terc-pl-2025", "publisher": "GUS / TERYT", "version": "2025-01-01",
            "reference_date": prg["reference_date"], "source_crs": None,
            "sha256": prg["terc"]["archive_sha256"],
            "attribution": "TERYT, official 2025-01-01 administrative identifiers and names.",
            "license": None, "source_url": prg["terc"]["source_url"],
            "reuse_terms_url": "https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/",
            "redistribution_scope": "GUS public-sector reuse terms require source, creation/acquisition date and processing attribution. No separate TERYT license is recorded.",
        },
        {
            "dataset_id": population["dataset_id"], "publisher": population["publisher"],
            "version": str(population["publication_year"]), "reference_date": population["reference_date"],
            "administrative_reference_date": population["administrative_reference_date"],
            "source_crs": None, "sha256": population["runtime_data_sha256"],
            "attribution": population["source_name"], "source_url": population["source_url"],
            "license": None, "reuse_terms_url": "https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/",
            "acquired_at": population["data_collected_at"],
            "redistribution_scope": "GUS terms require source, creation/acquisition date and disclosure of processing. No separate license is named in local source metadata.",
        },
    ]

    countries = []
    regions = []
    country_names = {country_id: names.get(country_id, FALLBACK_NAMES_PL.get(country_id, ""))
                     for country_id in country_ids}
    if any(not name for name in country_names.values()):
        raise ValueError("Display names do not cover the Natural Earth country registry")

    for country_id in country_ids:
        alpha3 = SOURCE_ALPHA3[country_id]
        kind, parent_id = TERRITORY_TYPES.get(country_id, ("state", None))
        country_sources = [
            source_ref(ne["dataset_id"], "import.iso_alpha2", country_id),
            source_ref(ne["dataset_id"], "import.iso_alpha3", alpha3),
        ]
        if country_id == "PL":
            country_sources.append(source_ref(prg["dataset_id"], "catalog.source_code", "PL"))
        countries.append({
            "id": country_id, "id_scheme": "project_exception" if country_id == "XK" else "ISO-3166-1-alpha2",
            "name": country_names[country_id], "classification": kind,
            "parent_country_id": parent_id, "classification_basis": ne["inclusion"],
            "source_ids": country_sources,
        })
        regions.append({
            "id": f"ADM0-{country_id}", "country_id": country_id,
            "parent_id": country_id, "admin_level": 0, "source_code": alpha3,
            "name": country_names[country_id], "administrative_unit_type": "country",
            "source_ids": [country_sources[1]],
        })

    regions.extend(_read_adm1_registry())
    regions.extend(_read_neighbor_adm1_registry())
    regions.sort(key=lambda row: row["id"])

    coverage = {}
    for country_id in country_ids:
        polish = country_id == "PL"
        coverage[country_id] = {
            "adm0": layer("available", 1, [source_ref(
                ne["dataset_id"], "import.iso_alpha3", SOURCE_ALPHA3[country_id])]),
            "adm1": layer("available", 16, [source_ref(prg["dataset_id"], "admin_level", "ADM1")]) if polish else
                    layer("available", neighbor_ne["expected_feature_counts"][country_id], [source_ref(
                        nuts["dataset_id"] if country_id in {"DE", "CZ", "LT", "SK"} else neighbor_ne["dataset_id"],
                        "country_id" if country_id in {"DE", "CZ", "LT", "SK"} else "iso_a2", country_id)])
                    if country_id in neighbor_ne["expected_feature_counts"] else
                    layer("no_data", None, reason="No source-backed ADM1 dataset is included for this country in the current M3 batch. This status records a data gap, not the absence of administrative divisions."),
            "adm2": layer("not_applicable", 0, reason="Strategic map coverage ends at ADM1."),
            "simulation": layer("available", 16, [source_ref(population["dataset_id"], "admin_level", "ADM1")]) if polish else
                          layer("no_data", None, reason="No dated regional simulation input is included for this country in the M3 catalog."),
            "sandbox": layer("available", 1, reason="The existing scenario initializer can start the Polish 16-region simulation without a political profile.") if polish else
                       layer("unavailable", 0, reason="No regional simulation dataset is included for this country."),
            "political_campaign": layer("unavailable", 0, reason="No verified country political profile is included. Missing profile data does not imply a nonpartisan system."),
        }

    return {
        "schema_version": 1,
        "catalog_id": "europe-m3-2026-12-30",
        "catalog_scope": "Natural Earth Europe feature set; its boundary convention is de facto.",
        "identity_policy": "Country IDs are existing map ISO alpha-2 IDs. ADM1 identity_code is canonical and country-qualified; source_ids retain original Natural Earth/NUTS values. Natural Earth identity deviations are limited to the explicit docs/data/ADM1_IDENTITY_EXCEPTIONS.csv register.",
        "sources": sources,
        "countries": countries,
        "regions": regions,
        "coverage": coverage,
        "political_profiles": [],
        "test_fixtures": "tests/fixtures/country_profiles_m3.json",
    }


def _valid_source_reference(reference: object, source_ids: set[str] | None = None) -> bool:
    if not isinstance(reference, dict):
        return False
    dataset_id = reference.get("dataset_id")
    field = reference.get("field")
    value = reference.get("value")
    return all(isinstance(part, str) and part.strip() for part in (dataset_id, field, value)) \
        and (source_ids is None or dataset_id in source_ids)


def validate_coverage(record: dict, label: str, source_ids: set[str] | None = None) -> list[str]:
    errors = []
    for key in REQUIRED_COVERAGE:
        item = record.get(key)
        if not isinstance(item, dict):
            errors.append(f"{label}.{key}: missing coverage record")
            continue
        status = item.get("status")
        count = item.get("count")
        if status not in AVAILABILITY_STATES:
            errors.append(f"{label}.{key}: invalid status {status!r}")
        if status == "available" and (type(count) is not int or count < 0):
            errors.append(f"{label}.{key}: available data needs a non-negative count")
        if status in {"no_data", "unknown"} and count is not None:
            errors.append(f"{label}.{key}: missing data must have a null count")
        if status in {"not_applicable", "unavailable"} and count != 0:
            errors.append(f"{label}.{key}: known absence must have count zero")
        if status != "available" and not str(item.get("reason", "")).strip():
            errors.append(f"{label}.{key}: missing-data state needs a reason")
        references = item.get("source_ids", [])
        if not isinstance(references, list):
            errors.append(f"{label}.{key}: source_ids must be an array")
        else:
            for reference in references:
                if not _valid_source_reference(reference, source_ids):
                    errors.append(f"{label}.{key}: invalid source reference")
    return errors


def validate_profile(profile: dict, source_ids: set[str] | None = None) -> list[str]:
    errors = []
    profile_id = str(profile.get("profile_id", "<missing>"))
    if not isinstance(profile.get("profile_id"), str) or not profile["profile_id"].strip():
        errors.append(f"{profile_id}: missing profile_id")
    test_only = profile.get("test_only", False)
    if not isinstance(test_only, bool):
        errors.append(f"{profile_id}: test_only must be true or false")
    for key in ("version", "source_id", "source_date"):
        value = profile.get(key)
        if not isinstance(value, str) or not value.strip():
            errors.append(f"{profile_id}: missing {key}")
    try:
        parsed_date = date.fromisoformat(profile["source_date"])
        if parsed_date.isoformat() != profile["source_date"]:
            raise ValueError("source_date is not canonical ISO format")
    except (KeyError, TypeError, ValueError):
        errors.append(f"{profile_id}: source_date must be YYYY-MM-DD")
    if profile.get("status") not in {"complete", "incomplete"}:
        errors.append(f"{profile_id}: status must be complete or incomplete")
    system = profile.get("party_system")
    if system not in PARTY_SYSTEMS:
        errors.append(f"{profile_id}: invalid party system")
    selection_enabled = profile.get("party_selection_enabled")
    if not isinstance(selection_enabled, bool):
        errors.append(f"{profile_id}: party_selection_enabled must be true or false")
    elif system in {"single_party", "multi_party"} and not selection_enabled:
        errors.append(f"{profile_id}: party system must enable party selection")
    elif system in {"nonpartisan", "unknown"} and selection_enabled:
        errors.append(f"{profile_id}: nonpartisan or unknown systems cannot enable party selection")
    parties = profile.get("available_parties")
    if not isinstance(parties, list):
        errors.append(f"{profile_id}: available_parties must be an array")
        parties = []
    party_ids = [party.get("id") for party in parties if isinstance(party, dict)]
    if len(party_ids) != len(parties) or any(not isinstance(value, str) or not value.strip() for value in party_ids):
        errors.append(f"{profile_id}: every party needs a non-empty ID")
    valid_party_ids = [value for value in party_ids if isinstance(value, str) and value.strip()]
    if len(set(valid_party_ids)) != len(valid_party_ids):
        errors.append(f"{profile_id}: duplicate party ID")
    if system == "single_party" and len(party_ids) != 1:
        errors.append(f"{profile_id}: a single-party profile needs exactly one party")
    if system == "multi_party" and len(party_ids) < 2:
        errors.append(f"{profile_id}: a multi-party profile needs at least two parties")
    if system == "nonpartisan" and party_ids:
        errors.append(f"{profile_id}: a confirmed nonpartisan profile must have an empty party list")
    if system == "unknown" and profile.get("status") != "incomplete":
        errors.append(f"{profile_id}: unknown party system must remain incomplete")
    incomplete_reason = profile.get("incomplete_reason")
    if profile.get("status") == "incomplete" and (
            not isinstance(incomplete_reason, str) or not incomplete_reason.strip()):
        errors.append(f"{profile_id}: incomplete profile needs a reason")
    if not isinstance(profile.get("custom_party_allowed"), bool) and profile.get("custom_party_allowed") is not None:
        errors.append(f"{profile_id}: custom_party_allowed must be true, false or null")
    if system in {"nonpartisan", "unknown"} and profile.get("custom_party_allowed") is True:
        errors.append(f"{profile_id}: nonpartisan or unknown systems cannot enable custom parties")
    if not isinstance(profile.get("general_elections"), bool) and profile.get("general_elections") is not None:
        errors.append(f"{profile_id}: general_elections must be true, false or null")
    if source_ids is not None and profile.get("source_id") not in source_ids and not test_only:
        errors.append(f"{profile_id}: unknown source ID")
    return errors


def validate_catalog(catalog: dict) -> list[str]:
    errors = []
    if catalog.get("schema_version") != 1:
        errors.append("unsupported catalog schema_version")
    sources = catalog.get("sources")
    countries = catalog.get("countries")
    regions = catalog.get("regions")
    if not isinstance(sources, list) or not isinstance(countries, list) or not isinstance(regions, list):
        return errors + ["sources, countries and regions must be arrays"]
    source_id_values = [row.get("dataset_id") for row in sources if isinstance(row, dict)]
    source_ids = {value for value in source_id_values if isinstance(value, str) and value.strip()}
    if len(source_ids) != len(sources) or len(source_id_values) != len(sources):
        errors.append("source dataset IDs must be present and unique")
    country_by_id = {}
    if not isinstance(catalog.get("coverage"), dict):
        return errors + ["coverage must be an object"]
    country_source_keys = set()
    for country in countries:
        if not isinstance(country, dict):
            errors.append("country record must be an object")
            continue
        country_id = country.get("id")
        if not isinstance(country_id, str) or not country_id:
            errors.append("country ID must be non-empty")
            continue
        if country_id in country_by_id:
            errors.append(f"duplicate country ID {country_id}")
        country_by_id[country_id] = country
        if country.get("classification") not in {"state", "dependent_territory", "overseas_part", "disputed_area"}:
            errors.append(f"{country_id}: invalid classification")
        parent_id = country.get("parent_country_id")
        if parent_id == country_id:
            errors.append(f"{country_id}: country cannot parent itself")
        references = country.get("source_ids", [])
        if not isinstance(references, list):
            errors.append(f"{country_id}: source_ids must be an array")
            references = []
        for ref in references:
            if not _valid_source_reference(ref, source_ids):
                errors.append(f"{country_id}: invalid country source ID {ref!r}")
                continue
            key = (ref["dataset_id"], ref["field"], ref["value"])
            if key[0] not in source_ids or not all(isinstance(part, str) and part for part in key):
                errors.append(f"{country_id}: invalid country source ID {key}")
            if key in country_source_keys:
                errors.append(f"duplicate country source ID {key}")
            country_source_keys.add(key)
        errors.extend(validate_coverage(catalog.get("coverage", {}).get(country_id, {}), country_id, source_ids))
        for layer_key, layer_record in catalog["coverage"].get(country_id, {}).items():
            if not isinstance(layer_record, dict):
                continue
            for reference in layer_record.get("source_ids", []):
                if not _valid_source_reference(reference, source_ids):
                    errors.append(f"{country_id}.{layer_key}: unknown coverage source ID")
    for country_id, country in country_by_id.items():
        parent_id = country.get("parent_country_id")
        if parent_id is not None and parent_id not in country_by_id:
            errors.append(f"{country_id}: orphan country parent {parent_id}")
        visited = set()
        cursor = country_id
        while cursor in country_by_id:
            if cursor in visited:
                errors.append(f"{country_id}: country parent cycle")
                break
            visited.add(cursor)
            cursor = country_by_id[cursor].get("parent_country_id")
    for country_id in catalog["coverage"]:
        if country_id not in country_by_id:
            errors.append(f"orphan coverage record for country {country_id}")

    region_by_id = {}
    scoped_source_keys = set()
    for region in regions:
        if not isinstance(region, dict):
            errors.append("region record must be an object")
            continue
        region_id = region.get("id")
        if not isinstance(region_id, str) or not region_id:
            errors.append("region ID must be non-empty")
            continue
        if region_id in region_by_id:
            errors.append(f"duplicate region ID {region_id}")
        region_by_id[region_id] = region
        country_id = region.get("country_id")
        level = region.get("admin_level")
        if country_id not in country_by_id or not isinstance(level, int) or level < 0:
            errors.append(f"{region_id}: invalid country or administrative level")
        if not str(region.get("name", "")).strip() or not str(region.get("administrative_unit_type", "")).strip():
            errors.append(f"{region_id}: missing local name or administrative type")
        if not isinstance(region.get("source_ids"), list) or not region["source_ids"]:
            errors.append(f"{region_id}: missing source ID mapping")
        canonical_code = region.get("identity_code", region.get("source_code", ""))
        if level == 1 and (not isinstance(region.get("identity_code"), str)
                           or region.get("identity_code") != region.get("source_code")):
            errors.append(f"{region_id}: ADM1 canonical identity_code must match source_code")
        expected_id = (f"ADM0-{country_id}" if level == 0 else
                       f"{country_id}-ADM{level}-{canonical_code}")
        if region_id != expected_id:
            errors.append(f"{region_id}: ID is not stable and country-qualified")
        for ref in region.get("source_ids", []) if isinstance(region.get("source_ids"), list) else []:
            if not _valid_source_reference(ref, source_ids):
                errors.append(f"{region_id}: invalid region source ID {ref!r}")
                continue
            key = (country_id, level, ref.get("dataset_id"), ref.get("field"), ref.get("value"))
            if key[2] not in source_ids or not all(isinstance(part, str) and part for part in (key[0], key[2], key[3], key[4])):
                errors.append(f"{region_id}: invalid region source ID {key}")
            if key in scoped_source_keys:
                errors.append(f"duplicate source code within country and level {key}")
            scoped_source_keys.add(key)
    for region_id, region in region_by_id.items():
        level = region.get("admin_level")
        country_id = region.get("country_id")
        parent_id = region.get("parent_id")
        if level == 0:
            if parent_id != country_id or region.get("administrative_unit_type") != "country":
                errors.append(f"{region_id}: invalid ADM0 parent")
            continue
        if level == 1:
            if parent_id != country_id or country_id not in country_by_id:
                errors.append(f"{region_id}: invalid ADM1 parent")
            continue
        parent = region_by_id.get(parent_id)
        if parent is None:
            errors.append(f"{region_id}: orphan parent {parent_id}")
        elif parent.get("country_id") != country_id or parent.get("admin_level") != level - 1:
            errors.append(f"{region_id}: parent country or level mismatch")
        if parent_id == region_id:
            errors.append(f"{region_id}: parent cycle")
    for region_id in region_by_id:
        visited = set()
        cursor = region_id
        while cursor in region_by_id:
            if cursor in visited:
                errors.append(f"{region_id}: parent cycle")
                break
            visited.add(cursor)
            cursor = region_by_id[cursor].get("parent_id")
    actual_region_counts = {
        country_id: {
            "adm0": sum(row.get("country_id") == country_id and row.get("admin_level") == 0
                        for row in region_by_id.values()),
            "adm1": sum(row.get("country_id") == country_id and row.get("admin_level") == 1
                        for row in region_by_id.values()),
            "adm2": sum(row.get("country_id") == country_id and row.get("admin_level") == 2
                        for row in region_by_id.values()),
        } for country_id in country_by_id
    }
    for country_id, layers in catalog.get("coverage", {}).items():
        for key in ("adm0", "adm1", "adm2"):
            item = layers.get(key, {})
            actual_count = actual_region_counts.get(country_id, {}).get(key, 0)
            if item.get("status") == "available" and item.get("count") != actual_count:
                errors.append(f"{country_id}.{key}: coverage count differs from registered regions")
            elif item.get("status") != "available" and actual_count > 0:
                errors.append(f"{country_id}.{key}: non-available coverage has registered regions")
    profiles = catalog.get("political_profiles", [])
    if not isinstance(profiles, list):
        errors.append("political_profiles must be an array")
        profiles = []
    profile_ids = set()
    profile_countries = set()
    for profile in profiles:
        if not isinstance(profile, dict):
            errors.append("political profile must be an object")
            continue
        profile_id = profile.get("profile_id")
        if not isinstance(profile_id, str) or not profile_id.strip():
            errors.append("political profile ID must be non-empty")
        elif profile_id in profile_ids:
            errors.append(f"duplicate political profile ID {profile_id}")
        else:
            profile_ids.add(profile_id)
        country_id = profile.get("country_id")
        if not isinstance(country_id, str) or country_id not in country_by_id:
            errors.append(f"{profile_id}: orphan political profile country")
        elif country_id in profile_countries:
            errors.append(f"{country_id}: multiple political profiles are not allowed")
        else:
            profile_countries.add(country_id)
        errors.extend(validate_profile(profile, source_ids))
    return errors


def coverage_report(catalog: dict) -> dict:
    report = {key: {} for key in REQUIRED_COVERAGE}
    countries = catalog["countries"]
    for key in REQUIRED_COVERAGE:
        counts = {state: 0 for state in sorted(AVAILABILITY_STATES)}
        units = 0
        affected = {state: [] for state in sorted(AVAILABILITY_STATES)}
        for country in countries:
            item = catalog.get("coverage", {}).get(country["id"], {}).get(key, {})
            status = item.get("status", "unknown")
            counts[status] = counts.get(status, 0) + 1
            if status != "available":
                affected.setdefault(status, []).append({"country_id": country["id"], "reason": item.get("reason", "")})
            if item.get("status") == "available":
                units += int(item.get("count", 0))
        report[key] = {"countries": counts, "available_units": units, "gaps": affected}
    report["regions"] = {
        f"ADM{level}": sum(region.get("admin_level") == level for region in catalog["regions"])
        for level in range(3)
    }
    report["warnings"] = sorted({
        item.get("reason", "")
        for rows in catalog.get("coverage", {}).values()
        for item in rows.values()
        if item.get("status") != "available" and item.get("reason")
    })
    return report


def adm1_coverage_rows(catalog: dict) -> list[dict[str, str | int]]:
    """Return one auditable ADM1 coverage row for every country in the catalog."""
    sources = {row["dataset_id"]: row for row in catalog["sources"]}
    europe = sources["natural-earth-europe-5.1.1"]
    neighbor_manifest = read_json(NEIGHBOR_ADM1_MANIFEST_PATH)
    disputed_codes = {row["iso_3166_2"] for row in neighbor_manifest.get("disputed_features", [])}
    country_names = {row["id"]: row["name"] for row in catalog["countries"]}
    regions_by_country = {
        country_id: [row for row in catalog["regions"]
                     if row.get("country_id") == country_id and row.get("admin_level") == 1]
        for country_id in country_names
    }
    rows = []
    for country_id in sorted(country_names):
        coverage = catalog["coverage"][country_id]["adm1"]
        regions = regions_by_country[country_id]
        geometry_dataset_id = "prg-pl-2025" if country_id == "PL" else (
            "natural-earth-admin1-5.1.1" if regions else "")
        geometry_source = sources.get(geometry_dataset_id, {})
        identity_sources = sorted({row.get("identity_dataset_id", "") for row in regions} - {""})
        identity_dates = sorted({row.get("identity_reference_date") or "" for row in regions} - {""})
        exceptions = []
        if country_id == "RU":
            exceptions.append("RU-ADM1-UA-43 and RU-ADM1-UA-40 are disputed de facto Natural Earth assignments; RUS+99? is not_applicable (source marks minor island, no ADM1 identity).")
        elif country_id == "UA" and {"UA-43", "UA-40"}.issubset(disputed_codes):
            exceptions.append("Natural Earth 5.1.1 assigns Crimea and Sevastopol to RU; this de facto map convention does not resolve sovereignty.")
        rows.append({
            "country_id": country_id,
            "country_name_pl": country_names[country_id],
            "adm1_status": coverage["status"],
            "adm1_unit_count": coverage["count"] if coverage["count"] is not None else "",
            "adm1_geometry_dataset_id": geometry_dataset_id,
            "adm1_geometry_version": geometry_source.get("version", ""),
            "adm1_geometry_reference_date": geometry_source.get("reference_date") or "",
            "adm1_geometry_snapshot_date": geometry_source.get("geometry_snapshot_date") or "",
            "adm1_identity_datasets": ";".join(identity_sources),
            "adm1_identity_reference_dates": ";".join(identity_dates),
            "adm1_geometry_sha256": geometry_source.get("sha256", ""),
            "adm1_license": geometry_source.get("license", ""),
            "adm1_attribution": geometry_source.get("attribution", ""),
            "adm0_fallback_dataset_id": europe["dataset_id"],
            "adm0_fallback_version": europe["version"],
            "adm0_fallback_sha256": europe["sha256"],
            "adm0_fallback_license": europe["license"],
            "adm0_fallback_attribution": europe["attribution"],
            "territorial_exceptions": "; ".join(exceptions),
            "status_reason": coverage.get("reason", "ADM1 available for geographic browsing. This does not add simulation or campaign readiness."),
        })
    return rows


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--write", action="store_true", help="write the generated production catalog")
    parser.add_argument("--json", action="store_true", help="print the complete machine-readable report")
    args = parser.parse_args(argv)
    catalog = build_catalog()
    errors = validate_catalog(catalog)
    if errors:
        print("\n".join(f"FAIL {error}" for error in errors), file=sys.stderr)
        return 1
    payload = json.dumps(catalog, ensure_ascii=False, indent=2) + "\n"
    if args.write:
        CATALOG_PATH.write_text(payload, encoding="utf-8", newline="\n")
        rows = adm1_coverage_rows(catalog)
        fields = list(rows[0])
        with ADM1_COVERAGE_REPORT_PATH.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=fields, lineterminator="\n")
            writer.writeheader()
            writer.writerows(rows)
    elif CATALOG_PATH.exists() and CATALOG_PATH.read_text(encoding="utf-8") != payload:
        print("FAIL generated catalog differs from data/europe/country_catalog.json", file=sys.stderr)
        return 1
    else:
        rows = adm1_coverage_rows(catalog)
        fields = list(rows[0])
        import io
        report_buffer = io.StringIO(newline="")
        writer = csv.DictWriter(report_buffer, fieldnames=fields, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)
        if not ADM1_COVERAGE_REPORT_PATH.is_file() \
                or ADM1_COVERAGE_REPORT_PATH.read_text(encoding="utf-8") != report_buffer.getvalue():
            print("FAIL ADM1 coverage report differs from docs/data/ADM1_EUROPE_COVERAGE.csv", file=sys.stderr)
            return 1
    report = coverage_report(catalog)
    if args.json:
        print(json.dumps(report, ensure_ascii=False, indent=2))
        return 0
    print("Country catalog coverage")
    for key in REQUIRED_COVERAGE:
        item = report[key]
        counts = item["countries"]
        summary = ", ".join(f"{status}={count}" for status, count in counts.items() if count)
        print(f"{key}: {summary}; available units={item['available_units']}")
        for status, rows in item["gaps"].items():
            if rows:
                country_ids = ", ".join(row["country_id"] for row in rows)
                reason = rows[0]["reason"]
                print(f"  {status}: {country_ids} — {reason}")
    print("regions: " + ", ".join(f"{key}={value}" for key, value in report["regions"].items()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
