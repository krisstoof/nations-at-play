"""Metadata catalog tests. These fixtures never enter the game data package."""
from __future__ import annotations

import copy
import csv
import json
import unittest
from pathlib import Path

from tools.country_catalog import (
    CATALOG_PATH,
    FIXTURE_PATH,
    SOURCE_ALPHA3,
    ADM1_COVERAGE_REPORT_PATH,
    adm1_coverage_rows,
    build_catalog,
    coverage_report,
    validate_catalog,
    validate_coverage,
    validate_profile,
)

ROOT = Path(__file__).resolve().parents[2]


class CountryCatalogTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
        cls.fixtures = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
        with (ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv").open(encoding="utf-8-sig", newline="") as stream:
            cls.neighbor_registry = {
                (row["country_id"], row["identity_code"]): row for row in csv.DictReader(stream)
            }

    def test_checked_in_catalog_matches_reproducible_sources(self):
        self.assertEqual(self.catalog, build_catalog())
        self.assertEqual(validate_catalog(self.catalog), [])
        with ADM1_COVERAGE_REPORT_PATH.open(encoding="utf-8", newline="") as stream:
            checked_in_rows = list(csv.DictReader(stream))
        expected_rows = [{key: "" if value is None else str(value) for key, value in row.items()}
                         for row in adm1_coverage_rows(self.catalog)]
        self.assertEqual(checked_in_rows, expected_rows)

    def test_preserves_europe_and_polish_legacy_ids(self):
        self.assertEqual(len(self.catalog["countries"]), 51)
        regions = {row["id"]: row for row in self.catalog["regions"]}
        self.assertEqual(len([r for r in regions.values() if r["admin_level"] == 1]), 190)
        self.assertTrue(all(r["admin_level"] in (0, 1) for r in regions.values()))
        self.assertIn("PL-ADM1-14", regions)
        self.assertEqual(regions["DE-ADM1-DE1"]["parent_id"], "DE")
        self.assertEqual(regions["CZ-ADM1-CZ010"]["name"], "Hlavní město Praha")
        self.assertEqual(regions["SK-ADM1-SK010"]["administrative_unit_type"], "kraj")
        self.assertEqual(regions["AT-ADM1-AT-9"]["name_pl"], "Wiedeń")
        self.assertNotIn("PL-ADM2-0201", regions)


    def test_reports_layer_coverage_independently(self):
        report = coverage_report(self.catalog)
        self.assertEqual(report["adm0"]["countries"]["available"], 51)
        self.assertEqual(report["adm1"]["countries"]["available"], 9)
        self.assertEqual(report["adm1"]["available_units"], 190)
        self.assertEqual(report["adm2"]["available_units"], 0)
        self.assertEqual(report["adm2"]["countries"]["not_applicable"], 51)
        self.assertEqual(report["simulation"]["available_units"], 16)
        self.assertEqual(report["sandbox"]["countries"]["available"], 1)
        self.assertEqual(report["political_campaign"]["countries"]["unavailable"], 51)

    def test_europe_adm1_registry_matches_country_counts_and_stable_codes(self):
        regions = [row for row in self.catalog["regions"] if row["admin_level"] == 1]
        counts = {country_id: sum(row["country_id"] == country_id for row in regions)
                  for country_id in ("AT", "BY", "CZ", "DE", "LT", "RU", "SK", "UA")}
        self.assertEqual(counts, {"AT": 9, "BY": 7, "CZ": 14, "DE": 16, "LT": 10,
                                  "RU": 85, "SK": 8, "UA": 25})
        for region in regions:
            if region["country_id"] not in counts:
                continue
            self.assertEqual(region["id"], f"{region['country_id']}-ADM1-{region['source_code']}")
            self.assertEqual(region["parent_id"], region["country_id"])
            self.assertTrue(region["name"])
            self.assertTrue(region["name_pl"])
            self.assertNotIn("?", region["name_pl"])
            self.assertTrue(region["name_source"]["field"])
            self.assertEqual(region["identity_code"], region["source_code"])
            if region["country_id"] == "AT" and region["admin_level"] == 1:
                self.assertTrue(region["name_pl_source_url"].startswith("https://"))
                name_source_id = next(
                    ref["dataset_id"] for ref in region["source_ids"]
                    if ref["field"] == "name_pl"
                )
                self.assertIn(name_source_id, {"prng-world-2019", "ksng-world-gazetteer-europe-ii-2010"})
            if (region["country_id"], region["identity_code"]) in self.neighbor_registry:
                source_row = self.neighbor_registry[(region["country_id"], region["identity_code"])]
                self.assertEqual(region["source_name"], source_row["source_name"])
            self.assertTrue(any(ref["dataset_id"] == "natural-earth-admin1-5.1.1"
                                and ref["field"] == "adm1_code" for ref in region["source_ids"]))
            if region["country_id"] in {"AT", "BY", "RU", "UA"}:
                source_row = self.neighbor_registry[(region["country_id"], region["identity_code"])]
                self.assertIn({"dataset_id": "natural-earth-admin1-5.1.1", "field": "iso_3166_2",
                               "value": source_row["iso_3166_2"]}, region["source_ids"])
                self.assertEqual(region["source_code_field"], "iso_3166_2")
            else:
                self.assertIn({"dataset_id": "nuts-2024-adm1-register", "field": "NUTS_ID",
                               "value": region["source_code"]}, region["source_ids"])
        disputed = [row for row in regions if row["territorial_status"] == "de_facto_disputed"]
        self.assertEqual({row["id"] for row in disputed}, {"RU-ADM1-UA-40", "RU-ADM1-UA-43"})
        germany = self.catalog["coverage"]["DE"]
        self.assertEqual(germany["adm1"]["status"], "available")
        self.assertEqual(germany["simulation"]["status"], "no_data")
        self.assertEqual(germany["sandbox"]["status"], "unavailable")

    def test_country_catalog_preserves_explicit_no_data_without_claiming_no_subdivisions(self):
        for country_id in ("AD", "AL", "XK"):
            record = self.catalog["coverage"][country_id]["adm1"]
            self.assertEqual(record["status"], "no_data")
            self.assertIsNone(record["count"])
            self.assertIn("not the absence of administrative divisions", record["reason"])

    def test_per_country_coverage_report_has_one_row_for_every_catalog_entry(self):
        rows = adm1_coverage_rows(self.catalog)
        self.assertEqual(len(rows), len(self.catalog["countries"]))
        self.assertEqual(len({row["country_id"] for row in rows}), 51)
        by_country = {row["country_id"]: row for row in rows}
        self.assertEqual(by_country["BY"]["adm1_unit_count"], 7)
        self.assertEqual(by_country["LT"]["adm1_identity_reference_dates"], "2024-01-01")
        self.assertIn("UA-43", by_country["RU"]["territorial_exceptions"])
        self.assertEqual(by_country["AD"]["adm1_status"], "no_data")
        self.assertEqual(by_country["AD"]["adm1_geometry_sha256"], "")
        self.assertEqual(by_country["AD"]["adm0_fallback_dataset_id"], "natural-earth-europe-5.1.1")

    def test_adm0_coverage_source_matches_every_country_alpha3(self):
        countries = {country["id"]: country for country in self.catalog["countries"]}
        self.assertEqual(len(countries), 51)
        for country_id, country in countries.items():
            expected = SOURCE_ALPHA3[country_id]
            country_ref = next(
                ref for ref in country["source_ids"]
                if ref["dataset_id"] == "natural-earth-europe-5.1.1"
                and ref["field"] == "import.iso_alpha3"
            )
            coverage_refs = self.catalog["coverage"][country_id]["adm0"]["source_ids"]
            self.assertEqual(len(coverage_refs), 1)
            coverage_ref = coverage_refs[0]
            self.assertEqual(coverage_ref, country_ref)
            self.assertEqual(coverage_ref["value"], expected)
        self.assertEqual(self.catalog["coverage"]["PL"]["adm0"]["source_ids"][0]["value"], "POL")
        self.assertEqual(self.catalog["coverage"]["DE"]["adm0"]["source_ids"][0]["value"], "DEU")
        self.assertEqual(self.catalog["coverage"]["XK"]["adm0"]["source_ids"][0]["value"], "KOS")

    def test_local_codes_are_country_scoped(self):
        catalog = copy.deepcopy(self.catalog)
        for country_id in ("AD", "AL"):
            region_id = f"{country_id}-ADM1-01"
            source_ref = {"dataset_id": "natural-earth-europe-5.1.1",
                          "field": "fixture-local-code", "value": "01"}
            catalog["regions"].append({
                "id": region_id, "country_id": country_id,
                "parent_id": country_id, "admin_level": 1, "identity_code": "01",
                "source_code": "01", "name": f"Test {country_id}",
                "administrative_unit_type": "test-region",
                "source_ids": [source_ref],
            })
            catalog["coverage"][country_id]["adm1"] = {
                "status": "available", "count": 1, "source_ids": [source_ref],
            }
        self.assertEqual(validate_catalog(catalog), [])
        self.assertEqual(catalog["coverage"]["AD"]["simulation"]["status"], "no_data")

    def test_rejects_duplicate_source_code_inside_one_country_level(self):
        catalog = copy.deepcopy(self.catalog)
        row = copy.deepcopy(next(item for item in catalog["regions"] if item["id"] == "PL-ADM1-02"))
        row["id"] = "PL-ADM1-duplicate"
        catalog["regions"].append(row)
        self.assertTrue(any("duplicate source code within country and level" in error
                            for error in validate_catalog(catalog)))

    def test_rejects_orphan_and_cycle(self):
        catalog = copy.deepcopy(self.catalog)
        catalog["regions"].append({
            "id": "PL-ADM2-orphan", "country_id": "PL", "parent_id": "missing-parent",
            "admin_level": 2, "source_code": "9999", "name": "orphan",
            "administrative_unit_type": "land_county", "source_ids": [],
        })
        errors = validate_catalog(catalog)
        self.assertTrue(any("orphan parent missing-parent" in error for error in errors))

        cyclic = copy.deepcopy(self.catalog)
        first = copy.deepcopy(next(item for item in cyclic["regions"] if item["id"] == "PL-ADM1-02"))
        second = copy.deepcopy(next(item for item in cyclic["regions"] if item["id"] == "PL-ADM1-04"))
        first["id"], second["id"] = "cycle-a", "cycle-b"
        first["parent_id"], second["parent_id"] = "cycle-b", "cycle-a"
        cyclic["regions"].extend([first, second])
        self.assertTrue(any("parent cycle" in error for error in validate_catalog(cyclic)))

    def test_not_applicable_no_data_and_zero_are_distinct(self):
        no_adm1, microstate, _archipelago = self.fixtures["countries"]
        self.assertEqual(no_adm1["adm1"]["status"], "not_applicable")
        self.assertEqual(no_adm1["adm1"]["count"], 0)
        self.assertEqual(microstate["adm1"]["status"], "no_data")
        self.assertIsNone(microstate["adm1"]["count"])
        self.assertEqual(validate_profile(self.fixtures["political_profiles"][2]), [])

    def test_confirmed_zero_is_not_missing_data(self):
        record = {
            key: {"status": "available", "count": 0, "source_ids": []}
            for key in ("adm0", "adm1", "adm2", "simulation", "sandbox", "political_campaign")
        }
        self.assertEqual(validate_coverage(record, "TEST-ZERO"), [])

    def test_nonpartisan_elections_and_single_party_without_general_elections(self):
        nonpartisan, single_party, _unknown = self.fixtures["political_profiles"]
        self.assertEqual(validate_profile(nonpartisan), [])
        self.assertTrue(nonpartisan["general_elections"])
        self.assertEqual(nonpartisan["available_parties"], [])
        self.assertEqual(validate_profile(single_party), [])
        self.assertFalse(single_party["general_elections"])
        self.assertEqual(single_party["available_parties"][0]["id"], "test-party-sole")

    def test_unknown_profile_is_not_inferred_nonpartisan(self):
        unknown = copy.deepcopy(self.fixtures["political_profiles"][2])
        self.assertEqual(validate_profile(unknown), [])
        self.assertEqual(unknown["party_system"], "unknown")
        self.assertIsNone(unknown["custom_party_allowed"])
        unknown["party_selection_enabled"] = True
        self.assertTrue(any("cannot enable party selection" in error for error in validate_profile(unknown)))

    def test_required_single_party_needs_a_valid_id(self):
        invalid = copy.deepcopy(self.fixtures["political_profiles"][1])
        invalid["available_parties"] = [{"id": " "}]
        errors = validate_profile(invalid)
        self.assertTrue(any("non-empty ID" in error for error in errors))

    def test_profile_requires_version_source_and_valid_source_date(self):
        invalid = copy.deepcopy(self.fixtures["political_profiles"][0])
        invalid.pop("version")
        invalid["source_id"] = " "
        invalid["source_date"] = None
        errors = validate_profile(invalid)
        self.assertTrue(any("missing version" in error for error in errors))
        self.assertTrue(any("missing source_id" in error for error in errors))
        self.assertTrue(any("missing source_date" in error for error in errors))
        self.assertTrue(any("source_date must be YYYY-MM-DD" in error for error in errors))

    def test_multi_party_profile_needs_two_distinct_ids(self):
        profile = copy.deepcopy(self.fixtures["political_profiles"][1])
        profile["party_system"] = "multi_party"
        profile["available_parties"].append(copy.deepcopy(profile["available_parties"][0]))
        self.assertTrue(any("duplicate party ID" in error for error in validate_profile(profile)))
        profile["available_parties"][1]["id"] = "test-party-second"
        self.assertEqual(validate_profile(profile), [])

    def test_unknown_and_nonpartisan_profiles_cannot_enable_custom_parties(self):
        for index in (0, 2):
            profile = copy.deepcopy(self.fixtures["political_profiles"][index])
            profile["custom_party_allowed"] = True
            self.assertTrue(any("cannot enable custom parties" in error
                                for error in validate_profile(profile)))

    def test_profile_party_flags_and_incomplete_reason_types_are_checked(self):
        profile = copy.deepcopy(self.fixtures["political_profiles"][1])
        profile["custom_party_allowed"] = "yes"
        profile["general_elections"] = 1
        errors = validate_profile(profile)
        self.assertTrue(any("custom_party_allowed must be true, false or null" in error
                            for error in errors))
        self.assertTrue(any("general_elections must be true, false or null" in error
                            for error in errors))

        profile["status"] = "incomplete"
        profile["incomplete_reason"] = 42
        self.assertTrue(any("incomplete profile needs a reason" in error
                            for error in validate_profile(profile)))

    def test_catalog_rejects_duplicate_profile_ids_and_multiple_country_profiles(self):
        profile = copy.deepcopy(self.fixtures["political_profiles"][0])
        profile["country_id"] = "PL"
        profile["test_only"] = False
        profile["source_id"] = "natural-earth-europe-5.1.1"

        duplicate_id = copy.deepcopy(self.catalog)
        profile["country_id"] = "DE"
        duplicate_id["political_profiles"] = [profile, copy.deepcopy(profile)]
        self.assertTrue(any("duplicate political profile ID" in error
                            for error in validate_catalog(duplicate_id)))

        multiple_country_profiles = copy.deepcopy(self.catalog)
        first = copy.deepcopy(profile)
        first["country_id"] = "PL"
        second = copy.deepcopy(first)
        second["profile_id"] = "another-profile"
        multiple_country_profiles["political_profiles"] = [first, second]
        self.assertTrue(any("multiple political profiles" in error
                            for error in validate_catalog(multiple_country_profiles)))

    def test_coverage_rejects_unknown_sources_and_incompatible_region_counts(self):
        invalid_source = copy.deepcopy(self.catalog)
        invalid_source["coverage"]["PL"]["adm0"]["source_ids"][0]["dataset_id"] = "missing"
        self.assertTrue(any("invalid source reference" in error
                            for error in validate_catalog(invalid_source)))

        wrong_count = copy.deepcopy(self.catalog)
        wrong_count["coverage"]["PL"]["adm1"]["count"] = 15
        self.assertTrue(any("coverage count differs" in error
                            for error in validate_catalog(wrong_count)))

        hidden_regions = copy.deepcopy(self.catalog)
        hidden_regions["coverage"]["PL"]["adm1"]["status"] = "no_data"
        hidden_regions["coverage"]["PL"]["adm1"]["count"] = None
        hidden_regions["coverage"]["PL"]["adm1"]["reason"] = "intentionally incorrect"
        self.assertTrue(any("non-available coverage has registered regions" in error
                            for error in validate_catalog(hidden_regions)))


if __name__ == "__main__":
    unittest.main()
