import unittest

import shapely as sh
from shapely.geometry import LineString, Polygon, box

from tools.gis.europe_hydrography import (_catalog_lookup, _key, _record_entry,
                                          build_hydrography_product)


class EuropeHydrographyImportTests(unittest.TestCase):
    def test_unicode_name_matching_keeps_script_and_rejects_empty_or_other_names(self):
        lookup = _catalog_lookup((
            {"id": "river-volga", "aliases": ("Волга", "Wołga", "Wołgę")},
        ))

        self.assertEqual(_key("Волга"), "волга")
        self.assertEqual(_record_entry({"name": "Волга"}, lookup)["id"], "river-volga")
        self.assertEqual(_record_entry({"name": "Wołgę"}, lookup)["id"], "river-volga")
        for unrelated in ("Нева", "Дон", "", " \t "):
            self.assertIsNone(_record_entry({"name": unrelated}, lookup), unrelated)
        self.assertEqual(_catalog_lookup(({"id": "empty", "aliases": ("", "   ")},)), {})

    def test_selects_curated_major_rivers_without_country_boundary_splitting(self):
        river_records = [
            {"source_id": "r1", "name": "Vistula", "geometry": LineString([(0, 0), (125_000, 0)])},
            {"source_id": "r2", "name": "Wisła", "geometry": LineString([(125_000, 0), (300_000, 0)])},
            {"source_id": "r3", "name": "Small Creek", "geometry": LineString([(0, 1), (300_000, 1)])},
        ]
        product = build_hydrography_product(river_records, [], box(0, -2, 300_000, 2))

        rivers = {row["id"]: row for row in product["rivers"]}
        self.assertIn("river-vistula", rivers)
        self.assertNotIn("Small Creek", {row["name"] for row in product["rivers"]})
        self.assertEqual(len(rivers["river-vistula"]["geometry"]), 1)
        self.assertEqual(rivers["river-vistula"]["geometry"][0], [[0.0, 0.0], [300_000.0, 0.0]])

    def test_lake_simplification_keeps_holes_and_drops_unselected_features(self):
        lake = Polygon(
            [(0, 0), (10_000, 0), (10_000, 10_000), (0, 10_000), (0, 0)],
            [[(4_000, 4_000), (6_000, 4_000), (6_000, 6_000), (4_000, 6_000), (4_000, 4_000)]],
        )
        product = build_hydrography_product([], [
            {"source_id": "l1", "name": "Lake Ladoga", "geometry": lake},
            {"source_id": "l2", "name": "Farm Pond", "geometry": box(20_000, 20_000, 21_000, 21_000)},
        ], box(-1, -1, 11_000, 11_000))

        lakes = {row["id"]: row for row in product["lakes"]}
        self.assertEqual(set(lakes), {"lake-ladoga"})
        self.assertEqual(len(lakes["lake-ladoga"]["geometry"][0]["holes"]), 1)

    def test_products_have_stable_ids_and_scale_threshold_metadata(self):
        product = build_hydrography_product(
            [{"source_id": "r1", "name": "Danube", "geometry": LineString([(0, 0), (300_000, 0)])}],
            [{"source_id": "l1", "name": "Lake Peipus", "geometry": box(0, 0, 10_000, 10_000)}],
            box(-1, -1, 300_000, 10_000),
        )

        self.assertEqual(product["schema_version"], 1)
        self.assertEqual(product["projected_crs"], "EPSG:3035")
        self.assertGreater(product["rivers"][0]["show_at_or_below_m_per_pixel"], 0)
        self.assertGreater(product["lakes"][0]["show_at_or_below_m_per_pixel"], 0)

    def test_river_is_clipped_to_masked_land_and_lake_water(self):
        river = LineString([(-50_000, 0), (250_000, 0)])
        land = box(0, -50_000, 100_000, 50_000)
        lake = box(100_000, -50_000, 200_000, 50_000)
        existing_water_mask = box(40_000, -10_000, 60_000, 10_000)
        product = build_hydrography_product(
            [{"source_id": "r1", "name": "Danube", "geometry": river}],
            [{"source_id": "l1", "name": "Lake Ladoga", "geometry": lake}],
            box(-60_000, -60_000, 260_000, 60_000),
            river_clip_geometry=land.difference(existing_water_mask).union(lake),
            lake_exclusion_geometry=existing_water_mask,
        )

        river_geometry = sh.union_all([
            LineString(line) for line in product["rivers"][0]["geometry"]
        ])
        lake_geometry = sh.union_all([
            Polygon(polygon["exterior"], polygon["holes"])
            for polygon in product["lakes"][0]["geometry"]
        ])
        self.assertAlmostEqual(river_geometry.difference(land.union(lake)).length, 0.0)
        self.assertAlmostEqual(river_geometry.intersection(existing_water_mask).length, 0.0)
        self.assertAlmostEqual(lake_geometry.intersection(existing_water_mask).area, 0.0)
        self.assertAlmostEqual(river_geometry.bounds[0], 0.0)
        self.assertAlmostEqual(river_geometry.bounds[2], 200_000.0)


if __name__ == "__main__":
    unittest.main()
