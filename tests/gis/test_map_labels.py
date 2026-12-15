import unittest

import shapely as sh

from tools.gis.map_label_data import _anchor, build


NAMES = ["Białystok", "Bydgoszcz", "Gdańsk", "Gorzów Wielkopolski", "Katowice", "Kielce",
         "Kraków", "Łódź", "Lublin", "Olsztyn", "Opole", "Poznań", "Rzeszów", "Szczecin",
         "Toruń", "Warszawa", "Wrocław", "Zielona Góra"]
REGION_IDS = [f"PL-ADM1-{code:02}" for code in range(2, 34, 2)]
CITY_REGION_IDS = ["PL-ADM1-20", "PL-ADM1-04", "PL-ADM1-22", "PL-ADM1-08", "PL-ADM1-24",
                   "PL-ADM1-26", "PL-ADM1-12", "PL-ADM1-10", "PL-ADM1-06", "PL-ADM1-28",
                   "PL-ADM1-16", "PL-ADM1-30", "PL-ADM1-18", "PL-ADM1-32", "PL-ADM1-04",
                   "PL-ADM1-14", "PL-ADM1-02", "PL-ADM1-08"]
METADATA = dict(schema_version=1, dataset_id="synthetic", source_crs="EPSG:4258",
                source_archive_sha256="a" * 64, administrative_reference_date="2025-01-01",
                geometry_snapshot_date=None)
CITY_SOURCE = {
    "schema_version": 1,
    "source": {"provider": "GUGiK", "dataset": "PRNG", "source_url": "https://example.invalid",
               "feature_type": "M1_UrzedoweNazwyMiejscowosci", "retrieved_at": "2026-12-15T00:00:00Z",
               "source_response_sha256": "b" * 64, "licence": "public reuse", "coordinate_reference_system": "EPSG:2180"},
    "cities": [
        {"id": f"PL-PRNG-{index+1}", "name": name, "country_id": "PL",
         "region_id": CITY_REGION_IDS[index],
         "role": "country_and_voivodeship_capital" if name == "Warszawa" else "voivodeship_capital",
         "priority": 60, "projected_crs": "EPSG:2180", "projected_xy_m": [index * 1000.0, index * 1000.0],
         "prng_id": str(index + 1), "simc_id": f"{index+1:07}", "source_feature_id": f"feature-{index+1}"}
        for index, name in enumerate(NAMES)
    ],
}


class MapLabelDataTests(unittest.TestCase):
    def test_polylabel_inside_polygon_and_away_from_edges(self):
        polygon = sh.Polygon([(0, 0), (12, 0), (12, 8), (0, 8), (0, 0)])
        point = sh.Point(_anchor(polygon, "fixture"))
        self.assertTrue(polygon.contains(point))
        self.assertGreater(point.distance(polygon.boundary), 3.9)

    def test_polylabel_respects_holes(self):
        polygon = sh.Polygon([(0, 0), (20, 0), (20, 20), (0, 20), (0, 0)],
                             [[(4, 4), (16, 4), (16, 16), (4, 16), (4, 4)]])
        point = sh.Point(_anchor(polygon, "holed"))
        self.assertTrue(polygon.contains(point))
        self.assertFalse(point.within(sh.Polygon(polygon.interiors[0])))

    def test_multipolygon_uses_largest_part_only(self):
        small = sh.box(30, 0, 33, 3)
        large = sh.box(0, 0, 12, 8)
        point = sh.Point(_anchor(sh.MultiPolygon([small, large]), "multi"))
        self.assertTrue(large.contains(point))
        self.assertFalse(small.contains(point))

    def test_offline_dataset_has_16_anchors_and_18_prng_cities(self):
        regions = {region_id: sh.box(index * 10000, 0, index * 10000 + 9000, 9000)
                   for index, region_id in enumerate(REGION_IDS)}
        country = sh.union_all(list(regions.values()))
        map_geometry = {"origin_easting_m": 0, "origin_northing_m": 100000,
                        "meters_per_map_unit": 1000}
        data = build(METADATA, country, regions, CITY_SOURCE, map_geometry)
        kinds = [row["kind"] for row in data["labels"]]
        self.assertEqual(kinds.count("country"), 1)
        self.assertEqual(kinds.count("region"), 16)
        self.assertEqual(kinds.count("city"), 18)
        warsaw = next(row for row in data["labels"] if row.get("name") == "Warszawa")
        self.assertEqual(warsaw["map_position"], [15.0, 85.0])
        self.assertEqual(warsaw["priority"], 90)

    def test_invalid_city_source_is_rejected(self):
        cities = CITY_SOURCE["cities"][:-1]
        regions = {region_id: sh.box(index * 10000, 0, index * 10000 + 9000, 9000)
                   for index, region_id in enumerate(REGION_IDS)}
        with self.assertRaisesRegex(ValueError, "exactly 18"):
            build(METADATA, sh.union_all(list(regions.values())), regions,
                  dict(CITY_SOURCE, cities=cities), {"origin_easting_m": 0, "origin_northing_m": 100000,
                                                     "meters_per_map_unit": 1000})


if __name__ == "__main__":
    unittest.main()
