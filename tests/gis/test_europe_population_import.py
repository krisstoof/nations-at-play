import json
import unittest
from pathlib import Path

from tools.data.import_eurostat_population import build_outputs as build_eurostat_outputs
from tools.data.import_eurostat_population import read_json_stat, read_registry
from tools.data.import_world_bank_population import build_outputs as build_world_bank_outputs
from tools.data.import_world_bank_population import COUNTRY_CODE_OVERRIDES, country_codes, population_rows


ROOT = Path(__file__).resolve().parents[2]


class EuropePopulationImportTests(unittest.TestCase):
    def test_eurostat_regional_ids_match_catalog_and_sum_to_national_values(self):
        source = (ROOT / "docs/data/EUROSTAT_POPULATION_2025.json").read_bytes()
        populations, _, updated = read_json_stat(source)
        registry = read_registry()
        self.assertTrue(updated.startswith("2026-12-10"))
        for country, rows in registry.items():
            self.assertEqual(len(rows), {"DE": 16, "CZ": 14, "SK": 8}[country])
            self.assertEqual(sum(populations[row["identity_code"]] for row in rows), populations[country])

    def test_world_bank_rows_cover_catalog_codes_without_filling_missing_countries(self):
        codes = country_codes()
        rows = population_rows()
        available = {country for country, iso3 in codes.items()
                     if COUNTRY_CODE_OVERRIDES.get(country, iso3) in rows}
        self.assertEqual(len(codes), 51)
        self.assertEqual(codes["XK"], "KOS")
        self.assertEqual(COUNTRY_CODE_OVERRIDES["XK"], "XKX")
        self.assertEqual(len(available), 47)
        self.assertEqual(available.intersection({"DE", "CZ", "SK"}), {"DE", "CZ", "SK"})
        self.assertEqual({"AX", "GG", "JE", "VA"} - available,
                         {"AX", "GG", "JE", "VA"})
        self.assertEqual(rows["XKX"]["value"], 1594353)
        self.assertEqual(rows["CHI"]["value"], 168126)
        self.assertTrue(all(rows[COUNTRY_CODE_OVERRIDES.get(country, iso3)]["date"] == "2024"
                            for country, iso3 in codes.items()
                            if country in available))

    def test_both_importers_emit_hashed_index_and_coverage(self):
        outputs = build_eurostat_outputs()
        outputs.update(build_world_bank_outputs())
        index = json.loads(outputs[ROOT / "data/population/index.json"])
        coverage = outputs[ROOT / "docs/data/EUROPE_STATISTICS_COVERAGE.csv"].decode("utf-8")
        self.assertEqual(len(index["datasets"]), 50)
        paths = {row["metadata_file"] for row in index["datasets"]}
        self.assertNotIn("pl-adm0-world-bank-2024/metadata.json", paths)
        self.assertIn("xk-adm0-world-bank-2024/metadata.json", paths)
        self.assertNotIn("gg-adm0-world-bank-2024/metadata.json", paths)
        self.assertNotIn("je-adm0-world-bank-2024/metadata.json", paths)
        self.assertIn("PL,no_data,,available,16,2024-12-31,not_configured,available", coverage)
        self.assertIn("XK,available_estimate,2024 annual estimate,no_data,0,,not_configured,not_enabled", coverage)
        self.assertEqual(coverage.count("\n"), 52)
        xk_metadata = json.loads(outputs[ROOT / "data/population/xk-adm0-world-bank-2024/metadata.json"])
        self.assertEqual(xk_metadata["source_country_code"], "XKX")
        for path, content in outputs.items():
            if path.name == "metadata.json":
                metadata = json.loads(content)
                runtime_path = ROOT / Path(metadata["runtime_data_file"].removeprefix("res://"))
                if runtime_path.is_file():
                    self.assertEqual(metadata["runtime_data_sha256"], __import__("hashlib").sha256(
                        runtime_path.read_bytes()).hexdigest())


if __name__ == "__main__":
    unittest.main()
