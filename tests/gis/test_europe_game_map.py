import json
import os
import unittest
from pathlib import Path

import shapely as sh
from shapely.geometry import Polygon, MultiPolygon
from tools.gis.build_europe_game_map import load_country_names


ROOT = Path(__file__).resolve().parents[2]


def polygonal(row):
    parts = [Polygon(part["exterior"], part["holes"]) for part in row["polygons"]]
    return parts[0] if row["source_geometry_type"] == "Polygon" else MultiPolygon(parts)


class CompositeEuropeMapTests(unittest.TestCase):
    def test_polish_country_name_catalog_uses_stable_ids_and_keeps_native_names(self):
        names = load_country_names()
        expected = {"PL": "Polska", "DE": "Niemcy", "CZ": "Czechy",
                    "SK": "Słowacja", "LT": "Litwa", "UA": "Ukraina"}
        self.assertTrue(set(expected).issubset(names))
        for country_id, name in expected.items():
            self.assertEqual(names[country_id], name)
        self.assertNotIn("GG", names)
        self.assertEqual(names.get("GG", "Guernsey"), "Guernsey")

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

    def test_prg_natural_earth_seam_has_no_gaps_or_overlaps_and_hit_tests(self):
        by_id = {row["region_id"]: row for row in self.geometry["regions"]}
        geometries = {key: polygonal(row) for key, row in by_id.items()}
        poland = sh.union_all([geometry for key, geometry in geometries.items()
                               if key.startswith("PL-ADM1-")])
        foreign = {key: geometry for key, geometry in geometries.items() if key.startswith("ADM0-")}
        for region_id, geometry in foreign.items():
            self.assertLessEqual(geometry.intersection(poland).area, 1e-8, region_id)
        foreign_rows = list(foreign.items())
        for index, (left_id, left) in enumerate(foreign_rows):
            for right_id, right in foreign_rows[index + 1:]:
                self.assertLessEqual(left.intersection(right).area, 1e-8, f"{left_id}/{right_id}")
        metadata = json.loads((self.directory / "composite_map_metadata.json").read_text(encoding="utf-8"))
        audit = metadata["gap_or_overlap_audit_m2"]
        self.assertGreater(audit["reassigned_ne_pl_seam_m2"], 0)
        self.assertAlmostEqual(audit["rendered_coverage_gap_m2"],
                               audit["coastline_discrepancy_excluded_m2"], delta=1e-3)
        self.assertLess(audit["terrestrial_coverage_gap_m2"], 1e-4)
        self.assertLess(audit["rendered_coverage_excess_m2"], 1e-4)
        self.assertLess(audit["rendered_pairwise_overlap_m2"], 1e-4)
        germany = foreign["ADM0-DE"]
        point = germany.representative_point()
        self.assertEqual(next(key for key, geometry in foreign.items() if geometry.covers(point)), "ADM0-DE")

    def test_baltic_coast_discrepancies_never_become_german_territory(self):
        by_id = {row["region_id"]: polygonal(row) for row in self.geometry["regions"]}
        germany = by_id["ADM0-DE"]
        for x, y in ((3082.948, 2390.3894), (2907.8267, 2462.8887), (3009.8354, 2394.6769)):
            self.assertFalse(germany.covers(sh.Point(x, y)), (x, y))
        audit = json.loads((self.directory / "composite_map_metadata.json").read_text(encoding="utf-8"))["gap_or_overlap_audit_m2"]
        self.assertGreater(audit["coastline_discrepancy_excluded_m2"], 0)
        self.assertLess(audit["tripoint_discrepancy_unassigned_m2"], 1e-4)
        self.assertLess(audit["terrestrial_coverage_gap_m2"], 1e-4)
        points = ((3076.61873, 2885.99875, "ADM0-CZ"),
                  (3347.26285, 2948.46828, "ADM0-SK"),
                  (2841.26336, 2665.37885, "ADM0-DE"))
        for x, y, expected in points:
            hits = [key for key, geometry in by_id.items() if geometry.covers(sh.Point(x, y))]
            self.assertEqual(hits, [expected], (x, y, hits))


if __name__ == "__main__":
    unittest.main()
