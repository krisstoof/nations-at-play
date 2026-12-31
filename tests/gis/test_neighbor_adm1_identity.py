"""Independent checks for canonical neighbor ADM1 identities and classifications."""
from __future__ import annotations

import csv
import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
REGISTRY_PATH = ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv"
EXCEPTIONS_PATH = ROOT / "docs/data/ADM1_IDENTITY_EXCEPTIONS.csv"
CATALOG_PATH = ROOT / "data/europe/country_catalog.json"
PRODUCT_DIR = ROOT / "data/generated/natural-earth-admin1-5.1.1"


class NeighborAdm1IdentityTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        with REGISTRY_PATH.open(encoding="utf-8-sig", newline="") as stream:
            cls.registry = list(csv.DictReader(stream))
        with EXCEPTIONS_PATH.open(encoding="utf-8-sig", newline="") as stream:
            cls.exceptions = list(csv.DictReader(stream))
        cls.catalog = json.loads(CATALOG_PATH.read_text(encoding="utf-8"))
        cls.products = {
            country: json.loads(product_path.read_text(encoding="utf-8"))
            for country in ("BY", "RU", "UA")
            if (product_path := PRODUCT_DIR / f"{country}.json").is_file()
        }

    def test_moscow_codes_are_canonicalized_without_losing_natural_earth_values(self) -> None:
        expected = {
            "RUS-2365": ("RU-MOW", "RU-MOS", "Москва"),
            "RUS-2364": ("RU-MOS", "RU-MOW", "Московская область"),
        }
        by_ne_code = {row["ne_adm1_code"]: row for row in self.registry}
        exception_pairs = {
            (row["ne_adm1_code"], row["source_code"], row["canonical_code"])
            for row in self.exceptions
        }
        regions = {row["id"]: row for row in self.catalog["regions"]}

        for ne_code, (canonical_code, natural_earth_code, source_name) in expected.items():
            row = by_ne_code[ne_code]
            self.assertEqual(row["identity_code"], canonical_code)
            self.assertEqual(row["iso_3166_2"], natural_earth_code)
            self.assertEqual(row["source_name"], source_name)
            self.assertIn((ne_code, natural_earth_code, canonical_code), exception_pairs)

            if "RU" in self.products:
                product_row = next(
                    item for item in self.products["RU"]["regions"]
                    if item["ne_adm1_code"] == ne_code
                )
                self.assertEqual(product_row["identity_code"], canonical_code)
                self.assertEqual(product_row["source_code"], canonical_code)
                self.assertEqual(product_row["iso_3166_2"], natural_earth_code)
                self.assertEqual(product_row["source_name"], source_name)

            catalog_row = regions[f"RU-ADM1-{canonical_code}"]
            self.assertEqual(catalog_row["identity_code"], canonical_code)
            self.assertEqual(catalog_row["source_code"], canonical_code)
            self.assertIn(
                {"dataset_id": "natural-earth-admin1-5.1.1", "field": "iso_3166_2",
                 "value": natural_earth_code}, catalog_row["source_ids"]
            )

    def test_corrected_names_and_types_cover_all_new_neighbor_units(self) -> None:
        expected_exceptions = {
            ("RU", "RU-SA"): ("Республика Саха (Якутия)", "Republika Sacha (Jakucja)", "republic", "Якутия"),
            ("RU", "RU-KAM"): ("Камчатский край", "Kraj Kamczacki", "krai", "Камчатский край"),
            ("RU", "RU-ZAB"): ("Забайкальский край", "Kraj Zabajkalski", "krai", "Забайкальский край"),
            ("UA", "UA-32"): ("Київська область", "Obwód kijowski", "oblast", "Київ"),
        }
        by_canonical = {(row["country_id"], row["identity_code"]): row for row in self.registry}
        for key, (name, name_pl, unit_type, source_name) in expected_exceptions.items():
            row = by_canonical[key]
            self.assertEqual((row["local_name"], row["name_pl"], row["administrative_unit_type"],
                              row["source_name"]), (name, name_pl, unit_type, source_name))
            if key[0] in self.products:
                product_row = next(item for item in self.products[key[0]]["regions"]
                                   if item["identity_code"] == key[1])
                self.assertEqual((product_row["name"], product_row["name_pl"],
                                  product_row["administrative_unit_type"], product_row["source_name"]),
                                 (name, name_pl, unit_type, source_name))

        expected_counts = {"BY": 7, "LT": 10, "RU": 85, "UA": 25}
        self.assertEqual({country: sum(row["country_id"] == country for row in self.registry)
                          for country in expected_counts}, expected_counts)
        for row in self.registry:
            country = row["country_id"]
            if country not in expected_counts:
                continue
            code = row["identity_code"]
            if country == "BY":
                expected_type = "independent_city" if code == "BY-HM" else "voblast"
            elif country == "LT":
                expected_type = "apskritis"
            elif country == "RU":
                expected_type = self._expected_russian_type(code)
            else:
                expected_type = "city" if code == "UA-30" else "oblast"
            self.assertEqual(row["administrative_unit_type"], expected_type, f"{country}:{code}")
            self.assertTrue(row["source_name"], f"{country}:{code} keeps its source name")
            self.assertTrue(row["local_name"], f"{country}:{code} has a canonical local name")

    @staticmethod
    def _expected_russian_type(code: str) -> str:
        if code in {"RU-AD", "RU-AL", "RU-BA", "RU-BU", "RU-CE", "RU-CU", "RU-DA", "RU-IN",
                    "RU-KB", "RU-KC", "RU-KK", "RU-KL", "RU-KO", "RU-KR", "RU-ME", "RU-MO",
                    "RU-SA", "RU-SE", "RU-TA", "RU-TY", "RU-UD"}:
            return "republic"
        if code in {"RU-ALT", "RU-KAM", "RU-KDA", "RU-KHA", "RU-KYA", "RU-PER", "RU-PRI",
                    "RU-STA", "RU-ZAB"}:
            return "krai"
        if code in {"RU-CHU", "RU-KHM", "RU-NEN", "RU-YAN"}:
            return "autonomous_okrug"
        if code == "RU-YEV":
            return "autonomous_oblast"
        if code in {"RU-MOW", "RU-SPE", "UA-40"}:
            return "federal_city"
        if code == "UA-43":
            return "autonomous_republic"
        return "oblast"


if __name__ == "__main__":
    unittest.main()
