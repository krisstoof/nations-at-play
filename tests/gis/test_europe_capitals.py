import csv
import json
import math
import tempfile
import unittest
from pathlib import Path

from tools.gis.export_europe_capitals import export


ROOT = Path(__file__).resolve().parents[2]
CAPITALS_PATH = ROOT / "data/europe/national_capitals.json"
EXCLUDED = {"PL", "AX", "FO", "GG", "GI", "IM", "JE"}


class EuropeCapitalsTests(unittest.TestCase):
    def test_bundled_layer_matches_europe_registry_and_preserves_provenance(self):
        product = json.loads(CAPITALS_PATH.read_text(encoding="utf-8"))
        with (ROOT / "docs/data/EUROPE_ADM0_REGISTRY.csv").open(encoding="utf-8", newline="") as stream:
            expected = {row["id"] for row in csv.DictReader(stream)} - EXCLUDED
        capitals = product["capitals"]
        self.assertEqual(len(capitals), 44)
        self.assertEqual(set(capitals), expected)
        self.assertEqual(product["projected_crs"], "EPSG:3035")
        self.assertEqual(product["source_crs"], "EPSG:4326")
        self.assertEqual(product["name_source_field"], "NAME_PL")
        self.assertEqual(product["sha256"], "cd149186f03d2603e0410da399b980a4357d0ac32d3a2305a49ed3dffcc41d7b")
        self.assertEqual(len({row["name"] for row in capitals.values()}), len(capitals))
        self.assertTrue(all(isinstance(row["ne_id"], str) and row["ne_id"]
                            and math.isfinite(row["easting_m"]) and math.isfinite(row["northing_m"])
                            for row in capitals.values()))
        self.assertEqual(capitals["DE"]["name"], "Berlin")
        self.assertEqual(capitals["UA"]["name"], "Kijów")

    def test_export_rejects_an_unverified_archive_before_writing(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "unverified.zip"
            destination = root / "capitals.json"
            archive.write_bytes(b"not a Natural Earth archive")
            with self.assertRaisesRegex(ValueError, "Unexpected Natural Earth"):
                export(archive, destination)
            self.assertFalse(destination.exists())


if __name__ == "__main__":
    unittest.main()
