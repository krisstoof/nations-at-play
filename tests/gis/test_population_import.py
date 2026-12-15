import hashlib
import importlib.util
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools/data/import_gus_population.py"
SPEC = importlib.util.spec_from_file_location("import_gus_population", SCRIPT)
IMPORTER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(IMPORTER)


class PopulationImportTests(unittest.TestCase):
    def test_curated_rows_and_official_aggregate(self):
        metadata, data = IMPORTER.build()
        self.assertEqual(len(data["records"]), 16)
        self.assertEqual(len({row["region_id"] for row in data["records"]}), 16)
        self.assertEqual(sum(row["population_people"] for row in data["records"]), 37_489_087)
        self.assertEqual(data["national_population_people"], 37_489_087)
        self.assertEqual(metadata["reference_date"], "2024-12-31")
        self.assertEqual(metadata["administrative_reference_date"], "2025-01-01")

    def test_source_and_runtime_hashes_are_sha256(self):
        metadata, data = IMPORTER.build()
        self.assertEqual(len(metadata["source_csv_sha256"]), 64)
        self.assertEqual(metadata["source_csv_sha256"], hashlib.sha256(IMPORTER.CSV_PATH.read_bytes()).hexdigest())
        serialized = IMPORTER.serialize_data(data)
        self.assertEqual(metadata["runtime_data_sha256"], hashlib.sha256(serialized).hexdigest())

    def test_runtime_output_is_reproducible(self):
        _, first = IMPORTER.build()
        _, second = IMPORTER.build()
        self.assertEqual(first, second)
        self.assertEqual([row["region_id"] for row in first["records"]],
                         sorted(row["region_id"] for row in first["records"]))

    def test_metadata_contract_rejects_wrong_types_and_missing_fields(self):
        metadata, _ = IMPORTER.build()
        invalid = metadata.copy()
        invalid["expected_region_count"] = "16"
        with self.assertRaisesRegex(ValueError, "expected_region_count"):
            IMPORTER.validate_metadata(invalid)
        invalid = metadata.copy()
        invalid.pop("reference_date")
        with self.assertRaisesRegex(ValueError, "missing required"):
            IMPORTER.validate_metadata(invalid)


if __name__ == "__main__":
    unittest.main()
