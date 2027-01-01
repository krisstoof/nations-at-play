import copy
import json
import os
import tempfile
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

import shapely as sh
from shapely.geometry import shape
from pyproj import Transformer

from tools.gis.extract_prng_capitals import GML, MS, WFS, PROVINCES, normalize_projected_position, extract
from tools.gis.map_label_data import _anchor, build
from tools.gis.report_map_name_coverage import build_report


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
               "source_response_sha256": "b" * 64, "licence": "public reuse",
               "coordinate_reference_system": "EPSG:2180", "response_crs": "urn:ogc:def:crs:EPSG::2180",
               "response_axis_order": ["Northing", "Easting"],
               "normalized_coordinate_order": ["easting", "northing"]},
    "cities": [
        {"name": name, "country_id": "PL",
         "region_id": CITY_REGION_IDS[index],
         "role": "country_and_voivodeship_capital" if name == "Warszawa" else "voivodeship_capital",
         "priority": 60, "projected_crs": "EPSG:2180", "projected_xy_m": [index * 1000.0, index * 1000.0],
         "prng_id": "144333" if name == "Warszawa" else str(index + 1),
         "id": f"PL-PRNG-{'144333' if name == 'Warszawa' else index+1}",
         "simc_id": f"{index+1:07}", "source_feature_id": f"feature-{index+1}"}
        for index, name in enumerate(NAMES)
    ],
}


class MapLabelDataTests(unittest.TestCase):
    def test_name_coverage_report_distinguishes_identical_names_and_missing_entries(self):
        report = build_report(
            {"countries": [{"id": "AA", "name": "Aland"}],
             "regions": [{"id": "AA-1", "country_id": "AA", "admin_level": 1,
                          "name": "Berlin", "source_name": "Berlin", "name_pl": "Berlin"},
                         {"id": "AA-2", "country_id": "AA", "admin_level": 1,
                          "name": "Westland", "source_name": "Westland", "name_pl": ""}]},
            {}, {"name_source_field": "NAME_PL", "capitals": {"AA": {"name": "Berlin", "ne_id": "1"}}},
            {"cities": [{"id": "CITY-2", "country_id": "AA", "name": "Berlin", "prng_id": "2"}]},
            [{"id": "AA", "name": "Aland"}], ["AA"])
        self.assertEqual([row["status"] for row in report["adm1"]],
                         ["same_as_source", "missing_translation"])
        self.assertEqual(report["countries"][0]["source_name"], "Aland")
        self.assertEqual(report["countries"][0]["game_name"], "Aland")
        self.assertEqual(report["countries"][0]["status"], "same_as_source")
        self.assertEqual(report["summary"]["cities"]["repeated_names_with_distinct_ids"], 1)
        self.assertEqual(report["duplicate_city_names"][0]["ids"], ["AA:capital", "CITY-2"])

    def test_six_named_country_sources_match_the_game_name_resolver(self):
        source = [
            {"id": "AX", "name": "Aland"}, {"id": "GG", "name": "Guernsey"},
            {"id": "GI", "name": "Gibraltar"}, {"id": "JE", "name": "Jersey"},
            {"id": "LI", "name": "Liechtenstein"}, {"id": "SM", "name": "San Marino"},
        ]
        game_names = {"AX": "Wyspy Alandzkie"}
        catalogue = {"countries": [{"id": row["id"], "name": row["name"]} for row in source],
                     "regions": []}
        report = build_report(catalogue, game_names, {"capitals": {}}, {"cities": []}, source,
                              ["GG", "GI", "JE", "LI", "SM"])
        rows = {row["id"]: row for row in report["countries"]}
        self.assertEqual(rows["AX"]["game_name"], "Wyspy Alandzkie")
        self.assertEqual(rows["AX"]["status"], "translated")
        for country_id in ["GG", "GI", "JE", "LI", "SM"]:
            self.assertEqual(rows[country_id]["source_name"], rows[country_id]["game_name"])
            self.assertEqual(rows[country_id]["status"], "same_as_source")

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
        origin_easting = 620000.0
        origin_northing = 900000.0
        regions = {region_id: sh.box(origin_easting + index * 10000,
                                     origin_northing - (index + 1) * 10000,
                                     origin_easting + index * 10000 + 9000,
                                     origin_northing - index * 10000)
                   for index, region_id in enumerate(REGION_IDS)}
        country = sh.union_all(list(regions.values()))
        city_source = copy.deepcopy(CITY_SOURCE)
        for city in city_source["cities"]:
            city["projected_xy_m"] = list(regions[city["region_id"]].representative_point().coords[0])
        map_geometry = {"origin_easting_m": origin_easting, "origin_northing_m": origin_northing,
                        "meters_per_map_unit": 1000}
        data = build(METADATA, country, regions, city_source, map_geometry)
        kinds = [row["kind"] for row in data["labels"]]
        self.assertEqual(kinds.count("country"), 1)
        self.assertEqual(kinds.count("region"), 16)
        self.assertEqual(kinds.count("city"), 18)
        self.assertEqual({row["name"] for row in data["labels"] if row["kind"] == "city"}, set(NAMES))
        warsaw = next(row for row in data["labels"] if row.get("name") == "Warszawa")
        self.assertEqual(warsaw["priority"], 90)
        self.assertEqual(data["meters_per_map_unit"], 1000)

        country_local = sh.transform(country, lambda xy: (xy - [origin_easting, origin_northing]) / [1000, -1000])
        self.assertTrue(country_local.contains(sh.Point(data["labels"][0]["map_position"])))
        for label in data["labels"]:
            if label["kind"] != "region":
                continue
            local_region = sh.transform(regions[label["region_id"]],
                                        lambda xy: (xy - [origin_easting, origin_northing]) / [1000, -1000])
            self.assertTrue(local_region.contains(sh.Point(label["map_position"])), label["region_id"])

    def test_import_rejects_city_outside_assigned_region(self):
        origin_easting = 620000.0
        origin_northing = 900000.0
        regions = {region_id: sh.box(origin_easting + index * 10000,
                                     origin_northing - (index + 1) * 10000,
                                     origin_easting + index * 10000 + 9000,
                                     origin_northing - index * 10000)
                   for index, region_id in enumerate(REGION_IDS)}
        city_source = copy.deepcopy(CITY_SOURCE)
        for city in city_source["cities"]:
            city["projected_xy_m"] = list(regions[city["region_id"]].representative_point().coords[0])
        city_source["cities"][0]["projected_xy_m"] = [1000000.0, 1000000.0]
        with self.assertRaisesRegex(ValueError, "outside assigned region"):
            build(METADATA, sh.union_all(list(regions.values())), regions, city_source,
                  {"origin_easting_m": origin_easting, "origin_northing_m": origin_northing,
                   "meters_per_map_unit": 1000})

    def test_import_keeps_different_city_ids_with_identical_display_names(self):
        origin_easting = 620000.0
        origin_northing = 900000.0
        regions = {region_id: sh.box(origin_easting + index * 10000,
                                     origin_northing - (index + 1) * 10000,
                                     origin_easting + index * 10000 + 9000,
                                     origin_northing - index * 10000)
                   for index, region_id in enumerate(REGION_IDS)}
        city_source = copy.deepcopy(CITY_SOURCE)
        for city in city_source["cities"]:
            city["projected_xy_m"] = list(regions[city["region_id"]].representative_point().coords[0])
        city_source["cities"][14]["name"] = city_source["cities"][1]["name"]
        data = build(METADATA, sh.union_all(list(regions.values())), regions, city_source,
                     {"origin_easting_m": origin_easting, "origin_northing_m": origin_northing,
                      "meters_per_map_unit": 1000})
        same_name_labels = [row for row in data["labels"]
                            if row["kind"] == "city" and row["name"] == NAMES[1]]
        self.assertEqual(len(same_name_labels), 2)
        self.assertNotEqual(same_name_labels[0]["id"], same_name_labels[1]["id"])

    def test_epsg_2180_gml_northing_easting_is_normalized_to_easting_northing(self):
        normalized, axes = normalize_projected_position(
            "778756.299173 593338.132855", "urn:ogc:def:crs:EPSG::2180")
        self.assertEqual(axes, ["Northing", "Easting"])
        self.assertEqual(normalized, [593338.132855, 778756.299173])

    def test_extractor_reads_crs_from_gml_point_and_normalizes_axes(self):
        root = ET.Element(f"{{{WFS}}}FeatureCollection")
        for index, name in enumerate(NAMES):
            member = ET.SubElement(root, f"{{{WFS}}}member")
            feature = ET.SubElement(member, f"{{{MS}}}M1_UrzedoweNazwyMiejscowosci",
                                     {f"{{{GML}}}id": f"fixture.{index}"})
            values = {
                "NAZWAGLOWNA": name, "RODZAJOBIEKTU": "miasto", "NAZWAMIEJSCOWOSCINADR": "",
                "GMINA": f"{name}-miasto", "WOJEWODZTWO": PROVINCES[CITY_REGION_IDS[index]],
                "IDENTYFIKATORPRNG": str(index + 1),
                "IDENTYFIKATORSIMC": f"{index + 1:07}",
            }
            for field, value in values.items():
                ET.SubElement(feature, f"{{{MS}}}{field}").text = value
            point = ET.SubElement(feature, f"{{{MS}}}GEOMETRIA")
            gml_point = ET.SubElement(point, f"{{{GML}}}Point", {"srsName": "urn:ogc:def:crs:EPSG::2180"})
            ET.SubElement(gml_point, f"{{{GML}}}pos").text = f"{800000 + index} {500000 + index}"
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "fixture.gml"
            path.write_bytes(ET.tostring(root, encoding="utf-8"))
            data = extract(path, "2026-12-15T00:00:00Z")
        self.assertEqual(data["cities"][0]["projected_xy_m"], [500000.0, 800000.0])
        self.assertEqual(data["source"]["response_axis_order"], ["Northing", "Easting"])
        self.assertEqual(data["source"]["normalized_coordinate_order"], ["easting", "northing"])
        self.assertEqual(data["source"]["response_crs"], "urn:ogc:def:crs:EPSG::2180")

    def test_invalid_city_source_is_rejected(self):
        cities = CITY_SOURCE["cities"][:-1]
        regions = {region_id: sh.box(index * 10000, 0, index * 10000 + 9000, 9000)
                   for index, region_id in enumerate(REGION_IDS)}
        with self.assertRaisesRegex(ValueError, "exactly 18"):
            build(METADATA, sh.union_all(list(regions.values())), regions,
                  dict(CITY_SOURCE, cities=cities), {"origin_easting_m": 0, "origin_northing_m": 100000,
                                                     "meters_per_map_unit": 1000})

    @unittest.skipUnless(os.getenv("PRG_GENERATED"), "set PRG_GENERATED for real PRG label checks")
    def test_real_prng_cities_transform_to_wgs84_inside_assigned_prg_regions(self):
        generated = Path(os.environ["PRG_GENERATED"])
        boundaries = json.loads((generated / "boundaries.geojson").read_text(encoding="utf-8"))
        capitals = json.loads(Path("docs/data/PRNG_CAPITALS.json").read_text(encoding="utf-8"))
        regions = {feature["properties"]["region_id"]: shape(feature["geometry"])
                   for feature in boundaries["features"]}
        transform = Transformer.from_crs("EPSG:2180", "EPSG:4326", always_xy=True)
        self.assertEqual(len(capitals["cities"]), 18)
        for city in capitals["cities"]:
            easting, northing = city["projected_xy_m"]
            longitude, latitude = transform.transform(easting, northing)
            self.assertTrue(14.0 <= longitude <= 25.0 and 48.0 <= latitude <= 56.0,
                            f"{city['name']} transformed outside Poland: {(longitude, latitude)}")
            point = sh.Point(longitude, latitude)
            self.assertIn(city["region_id"], regions)
            self.assertTrue(regions[city["region_id"]].covers(point),
                            f"{city['name']} at {(longitude, latitude)} is outside {city['region_id']}")

    @unittest.skipUnless(os.getenv("PRG_GENERATED"), "set PRG_GENERATED for real PRG label checks")
    def test_real_generated_country_region_and_city_anchors_are_inside_local_geometry(self):
        generated = Path(os.environ["PRG_GENERATED"])
        geometry = json.loads((generated / "map_geometry.json").read_text(encoding="utf-8"))
        labels = json.loads((generated / "map_labels.json").read_text(encoding="utf-8"))
        regions = {}
        for row in geometry["regions"]:
            parts = [sh.Polygon(part["exterior"], part["holes"]) for part in row["polygons"]]
            regions[row["region_id"]] = sh.union_all(parts)
        full_map = sh.union_all(list(regions.values()))
        self.assertEqual(sum(row["kind"] == "country" for row in labels["labels"]), 1)
        self.assertEqual(sum(row["kind"] == "region" for row in labels["labels"]), 16)
        self.assertEqual(sum(row["kind"] == "city" for row in labels["labels"]), 18)
        for row in labels["labels"]:
            point = sh.Point(row["map_position"])
            area = full_map if row["kind"] == "country" else regions[row["region_id"]]
            self.assertTrue(area.contains(point), f"{row['id']} anchor is outside its local map geometry")


if __name__ == "__main__":
    unittest.main()
