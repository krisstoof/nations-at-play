import csv
import hashlib
import importlib.util
import json
import shutil
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "tools/data/import_gus_population.py"
SPEC = importlib.util.spec_from_file_location("import_gus_population", SCRIPT)
IMPORTER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(IMPORTER)


class PopulationImportTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.directory = Path(self.temporary.name)
        self.csv_path = self.directory / "population.csv"
        self.registry_path = self.directory / "registry.csv"
        self.metadata_path = self.directory / "metadata.json"
        shutil.copyfile(IMPORTER.CSV_PATH, self.csv_path)
        shutil.copyfile(IMPORTER.REGISTRY_PATH, self.registry_path)
        shutil.copyfile(IMPORTER.METADATA_PATH, self.metadata_path)

    def tearDown(self):
        self.temporary.cleanup()

    def read_rows(self):
        with self.csv_path.open("r", encoding="utf-8", newline="") as source:
            return list(csv.reader(source))

    def write_rows(self, rows):
        self.csv_path.write_text("\n".join(",".join(row) for row in rows) + "\n", encoding="utf-8", newline="")

    def build(self):
        return IMPORTER.build(self.csv_path, self.metadata_path, self.registry_path)

    def assert_invalid_csv(self, mutate, message):
        rows = self.read_rows()
        mutate(rows)
        self.write_rows(rows)
        with self.assertRaisesRegex(ValueError, message):
            self.build()

    def test_curated_rows_and_official_aggregate(self):
        metadata, data = self.build()
        self.assertEqual(len(data["records"]), 16)
        self.assertEqual(len({row["region_id"] for row in data["records"]}), 16)
        self.assertEqual(sum(row["population_people"] for row in data["records"]), 37_489_087)
        self.assertEqual(data["national_population_people"], 37_489_087)
        self.assertEqual(metadata["reference_date"], "2024-12-31")
        self.assertEqual(metadata["administrative_reference_date"], "2025-01-01")

    def test_source_and_runtime_hashes_are_sha256(self):
        metadata, data = self.build()
        self.assertEqual(len(metadata["source_csv_sha256"]), 64)
        self.assertEqual(metadata["source_csv_sha256"], hashlib.sha256(self.csv_path.read_bytes()).hexdigest())
        serialized = IMPORTER.serialize_data(data)
        self.assertEqual(metadata["runtime_data_sha256"], hashlib.sha256(serialized).hexdigest())
        self.assertFalse(serialized.startswith(b"\xef\xbb\xbf"))
        self.assertTrue(serialized.endswith(b"\n"))
        self.assertNotIn(b"\r", serialized)

    def test_runtime_output_is_reproducible_after_reordering_source_rows(self):
        _, before = self.build()
        rows = self.read_rows()
        self.write_rows([rows[0], *reversed(rows[1:])])
        _, after = self.build()
        self.assertEqual(before, after)
        self.assertEqual([row["region_id"] for row in after["records"]],
                         sorted(row["region_id"] for row in after["records"]))

    def test_metadata_contract_rejects_wrong_types_and_missing_fields(self):
        metadata, _ = self.build()
        invalid = metadata.copy()
        invalid["expected_region_count"] = "16"
        with self.assertRaisesRegex(ValueError, "expected_region_count"):
            IMPORTER.validate_metadata(invalid)
        invalid = metadata.copy()
        invalid.pop("reference_date")
        with self.assertRaisesRegex(ValueError, "missing required"):
            IMPORTER.validate_metadata(invalid)

    def test_wrong_teryt_and_swapped_codes_are_rejected(self):
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(1, "06"), "CSV line 2")

        def swap(rows):
            rows[1][1], rows[2][1] = rows[2][1], rows[1][1]

        self.assert_invalid_csv(swap, "CSV line")

    def test_duplicate_teryt_is_rejected(self):
        self.assert_invalid_csv(lambda rows: rows[2].__setitem__(1, rows[1][1]), "CSV line")

    def test_extra_cell_and_missing_header_column_are_rejected(self):
        self.assert_invalid_csv(lambda rows: rows[1].append("extra"), "CSV line 2: extra column")
        self.csv_path.write_bytes(IMPORTER.CSV_PATH.read_bytes())
        self.assert_invalid_csv(lambda rows: rows[0].pop(), "CSV line 1")

    def test_missing_values_empty_code_and_lost_leading_zero_are_rejected(self):
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(1, ""), "CSV line 2")
        self.csv_path.write_bytes(IMPORTER.CSV_PATH.read_bytes())
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(1, "2"), "CSV line 2")
        self.csv_path.write_bytes(IMPORTER.CSV_PATH.read_bytes())
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(2, ""), "CSV line 2")

    def test_only_ascii_digits_are_accepted(self):
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(1, "٠٢"), "CSV line 2")
        self.csv_path.write_bytes(IMPORTER.CSV_PATH.read_bytes())
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(2, "２８６８２４２"), "CSV line 2")
        self.csv_path.write_bytes(IMPORTER.CSV_PATH.read_bytes())
        self.assert_invalid_csv(lambda rows: rows[1].__setitem__(2, "+2868242"), "CSV line 2")

    def test_missing_column_and_no_products_after_invalid_csv(self):
        rows = self.read_rows()
        rows[0].remove("teryt_code")
        self.write_rows(rows)
        output_path = self.directory / "not-created.json"
        metadata_before = self.metadata_path.read_bytes()
        with self.assertRaisesRegex(ValueError, "CSV line 1"):
            IMPORTER.run(self.csv_path, self.metadata_path, output_path, self.registry_path)
        self.assertFalse(output_path.exists())
        self.assertEqual(self.metadata_path.read_bytes(), metadata_before)


if __name__ == "__main__":
    unittest.main()
