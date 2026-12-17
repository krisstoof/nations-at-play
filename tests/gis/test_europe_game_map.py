import json
import os
import unittest
from pathlib import Path

import shapely as sh
from shapely.geometry import Polygon, MultiPolygon


ROOT = Path(__file__).resolve().parents[2]


def polygonal(row):
    parts = [Polygon(part["exterior"], part["holes"]) for part in row["polygons"]]
    return parts[0] if row["source_geometry_type"] == "Polygon" else MultiPolygon(parts)


class CompositeEuropeMapTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        configured = os.environ.get("NATIONS_GAME_MAP_DIR")
        cls.directory = Path(configured) if configured else ROOT / "data/generated/europe-game-5.1.1-prg-2025"
        if not (cls.directory / "map_geometry.json").is_file():
            raise unittest.SkipTest("composite Europe game map has not been generated")
        cls.geometry = json.loads((cls.directory / "map_geometry.json").read_text(encoding="utf-8"))
        cls.catalog = json.loads((cls.directory / "region_catalog.json").read_text(encoding="utf-8"))

    def test_composite_uses_one_projected_coordinate_system_and_europe_extent(self):
        self.assertEqual(self.geometry["projected_crs"], "EPSG:3035")
        self.assertEqual(self.geometry["meters_per_map_unit"], 1000)
        self.assertLess(self.geometry["map_bounds"][2], 7000)
        self.assertLess(self.geometry["map_bounds"][3], 6000)

    def test_poland_uses_only_prg_adm1_and_keeps_source_geometry(self):
        ids = {row["region_id"] for row in self.geometry["regions"]}
        self.assertEqual(sum(value.startswith("PL-ADM1-") for value in ids), 16)
        self.assertNotIn("ADM0-PL", ids)
        self.assertTrue((self.directory / "boundaries.geojson").is_file())
        for country_id in ("PL", "FR", "RU"):
            source = json.loads((self.directory / "source/natural-earth/geometry" / f"{country_id}.json")
                                .read_text(encoding="utf-8"))
            self.assertEqual(source["properties"]["source_crs"], "EPSG:4326")

    def test_foreign_adm0_geometry_is_clipped_to_poland_and_selectable_without_adm1(self):
        by_id = {row["region_id"]: row for row in self.geometry["regions"]}
        poland = sh.union_all([polygonal(row) for key, row in by_id.items() if key.startswith("PL-ADM1-")])
        foreign_ids = [key for key in by_id if key.startswith("ADM0-")]
        self.assertEqual(len(foreign_ids), 50)
        for region_id in foreign_ids:
            self.assertLessEqual(polygonal(by_id[region_id]).intersection(poland).area, 1e-8)
        countries = {row["id"] for row in self.catalog["countries"]}
        self.assertIn("DE", countries)
        self.assertIn("ADM0-DE", by_id)
        self.assertFalse(any(row["id"] == "ADM0-DE" and "population" in row
                             for row in self.catalog["regions"]))


if __name__ == "__main__":
    unittest.main()
