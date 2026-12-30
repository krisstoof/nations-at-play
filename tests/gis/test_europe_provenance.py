import json
import unittest
from pathlib import Path

from tools.gis.build_europe_game_map import load_boundary_layer_metadata
from tools.gis.prg_source import read_terc_archive


ROOT = Path(__file__).resolve().parents[2]


class EuropeBoundaryProvenanceTests(unittest.TestCase):
    def test_pinned_terc_archive_is_valid_and_covers_all_counties(self):
        prg = json.loads((ROOT / "data/manifests/prg-pl-2025.json").read_text(encoding="utf-8"))
        archive = ROOT / prg["terc"]["archive_path"]
        rows = read_terc_archive(archive, prg)
        self.assertEqual(len(rows), 380)
        self.assertEqual(sum(row["unit_type"] == "land_county" for row in rows.values()), 314)
        self.assertEqual(sum(row["unit_type"] == "city_with_county_rights" for row in rows.values()), 66)
        self.assertEqual(rows["1465"]["name"], "Warszawa")

    def test_source_manifests_record_date_license_and_redistribution(self):
        natural_earth = json.loads(
            (ROOT / "data/manifests/natural-earth-europe-5.1.1.json").read_text(encoding="utf-8"))
        prg = json.loads((ROOT / "data/manifests/prg-pl-2025.json").read_text(encoding="utf-8"))
        for manifest in (natural_earth, prg):
            self.assertTrue(manifest["dataset_id"])
            self.assertTrue(manifest.get("source_release", manifest.get("edition")))
            self.assertTrue(manifest.get("source", manifest.get("provider")))
            self.assertIn("geometry_snapshot_date", manifest)
            self.assertTrue(manifest["boundary_date_note"])
            self.assertTrue(manifest["redistribution_scope"])
            self.assertTrue(manifest.get("license") or manifest.get("reuse_terms_url"))

        self.assertIsNone(natural_earth["boundary_reference_date"])
        self.assertEqual(natural_earth["license"], "Public domain")
        self.assertEqual(prg["boundary_reference_date"], "2025-01-01")
        self.assertIsNone(prg["geometry_snapshot_date"])
        self.assertIsNone(prg["license"])

    def test_composite_manifest_carries_all_layer_records(self):
        layers = {row["layer_id"]: row for row in load_boundary_layer_metadata()}
        self.assertEqual(set(layers), {
            "natural-earth-europe-adm0", "natural-earth-context-land", "natural-earth-admin1",
            "nuts-2024-adm1-register", "prg-pl-adm1",
        })
        for row in layers.values():
            for field in ("dataset_id", "source_release", "source", "boundary_date_note",
                          "redistribution_scope", "manifest_path"):
                self.assertTrue(row[field], (row["layer_id"], field))
            self.assertTrue(row.get("license") or row.get("reuse_terms_url"))

        europe = layers["natural-earth-europe-adm0"]
        self.assertEqual(europe["dataset_id"], "natural-earth-europe-5.1.1")
        self.assertEqual(europe["boundary_reference_date"], None)
        self.assertEqual(europe["geometry_snapshot_date"], None)
        self.assertEqual(europe["license"], "Public domain")
        context = layers["natural-earth-context-land"]
        self.assertEqual(context["dataset_id"], "natural-earth-context-land-5.1.1")
        self.assertEqual(context["license"], "Public domain")
        neighbor = layers["natural-earth-admin1"]
        self.assertEqual(neighbor["dataset_id"], "natural-earth-admin1-5.1.1")
        self.assertIsNone(neighbor["geometry_snapshot_date"])
        self.assertEqual(neighbor["license"], "Public domain")
        nuts = layers["nuts-2024-adm1-register"]
        self.assertEqual(nuts["dataset_id"], "nuts-2024-adm1-register")
        self.assertEqual(nuts["boundary_reference_date"], "2024-01-01")
        prg = layers["prg-pl-adm1"]
        self.assertEqual(prg["dataset_id"], "prg-pl-2025")
        self.assertEqual(prg["boundary_reference_date"], "2025-01-01")
        self.assertEqual(prg["geometry_snapshot_date"], None)
        self.assertIsNone(prg["license"])
        self.assertTrue(prg["reuse_terms_url"])


if __name__ == "__main__":
    unittest.main()
