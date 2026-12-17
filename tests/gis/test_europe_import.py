import json
import os
import tempfile
import unittest
from pathlib import Path
from shapely.geometry import shape
from shapely import coverage_is_valid

from tools.gis.import_europe import run


class EuropeImportTests(unittest.TestCase):
    def test_packaged_overview_contains_country_boundaries(self):
        path = Path(__file__).resolve().parents[2] / "data/europe/europe_adm0_overview.json"
        data = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(data["dataset_id"], "natural-earth-europe-5.1.1")
        self.assertEqual(data["crs"], "EPSG:3035")
        ids = {row["id"] for row in data["countries"]}
        self.assertEqual(len(ids), 51)
        self.assertIn("PL", ids)
        self.assertIn("DE", ids)
        self.assertTrue(all(shape(row["geometry"]).is_valid for row in data["countries"]))
        self.assertTrue(all(row["mesh_indices"] and len(row["mesh_indices"]) % 3 == 0
                            and all(0 <= index < len(row["mesh_vertices"]) for index in row["mesh_indices"])
                            for row in data["countries"]))

    def test_bad_digest_preserves_existing_output(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            archive = root / "bad.zip"
            archive.write_bytes(b"not a Natural Earth archive")
            output = root / "europe"
            output.mkdir()
            marker = output / "keep.txt"
            marker.write_text("previous valid output", encoding="utf-8")
            with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
                run(archive, {"sha256": "0" * 64}, output)
            self.assertEqual(marker.read_text(encoding="utf-8"), "previous valid output")

    @unittest.skipUnless(os.environ.get("EUROPE_ARCHIVE"), "set EUROPE_ARCHIVE for real-data integration")
    def test_real_import_is_deterministic(self):
        archive = Path(os.environ["EUROPE_ARCHIVE"])
        manifest_path = Path(__file__).resolve().parents[2] / "data/manifests/natural-earth-europe-5.1.1.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        with tempfile.TemporaryDirectory() as directory:
            first, second = Path(directory) / "first", Path(directory) / "second"
            run(archive, manifest, first)
            run(archive, manifest, second)
            def file_hashes(folder):
                import hashlib
                return {p.relative_to(folder).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
                        for p in folder.rglob("*") if p.is_file() and p.name != "import_report.json"}
            self.assertEqual(file_hashes(first), file_hashes(second))
            countries = json.loads((first / "countries.json").read_text(encoding="utf-8"))
            self.assertEqual(len(countries), 51)
            self.assertIn("PL", {row["id"] for row in countries})
            for lod in ("lod0", "lod1", "lod2"):
                collection = json.loads((first / f"boundaries_{lod}.json").read_text(encoding="utf-8"))
                self.assertTrue(coverage_is_valid([shape(feature["geometry"]) for feature in collection["features"]]))


if __name__ == "__main__":
    unittest.main()
