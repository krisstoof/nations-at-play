import hashlib
import json
import os
import unittest
from pathlib import Path

import shapely as sh
from pyproj import Transformer
from shapely.geometry import Polygon, MultiPolygon, Point
from tools.gis.build_europe_game_map import _geometry_row, load_country_names


ROOT = Path(__file__).resolve().parents[2]


def polygonal(row):
    parts = [Polygon(part["exterior"], part["holes"]) for part in row["polygons"]]
    return parts[0] if row["source_geometry_type"] == "Polygon" else MultiPolygon(parts)


def context_mesh_geometry(product):
    triangles = []
    for component in product["components"]:
        vertices = component["vertices"]
        start = 0
        for batch in component["batches"]:
            origin_x, origin_y = batch["origin"]
            indexes = component["indices"][start:start + batch["index_count"]]
            for offset in range(0, len(indexes), 3):
                coordinates = [
                    (vertices[2 * indexes[offset + i]] + origin_x,
                     vertices[2 * indexes[offset + i] + 1] + origin_y)
                    for i in range(3)
                ]
                triangles.append(Polygon(coordinates))
            start += batch["index_count"]
        if start != len(component["indices"]):
            raise AssertionError("context mesh batches do not cover the component")
    return sh.coverage_union_all(triangles)


class CompositeEuropeMapTests(unittest.TestCase):
    def test_subresolution_components_are_removed_within_the_mesh_area_budget(self):
        large = Polygon([(0, 0), (0, 1), (1, 1), (1, 0), (0, 0)])
        tiny = Polygon([(2, 0), (2, 0.0001), (2.0001, 0.0001), (2.0001, 0), (2, 0)])
        cleanup = {"omitted_component_count": 0, "omitted_area_m2": 0.0}

        row = _geometry_row("test-region", MultiPolygon([large, tiny]),
                            administrative_area_m2=12_345, component_cleanup=cleanup)

        self.assertEqual(len(row["polygons"]), 1)
        self.assertEqual(row["source_geometry_type"], "Polygon")
        self.assertEqual(row["projected_area_m2"], 12_345)
        self.assertEqual(cleanup["omitted_component_count"], 1)
        self.assertAlmostEqual(cleanup["omitted_area_m2"], 0.01)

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

    def test_context_mesh_is_separate_verified_and_covers_neighboring_land(self):
        context_path = self.directory / "map_context_meshes.json"
        self.assertTrue(context_path.is_file(), "fresh composite package has the offline context mesh")
        context = json.loads(context_path.read_text(encoding="utf-8"))
        manifest_path = self.directory / "source/natural-earth-context/manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        self.assertEqual(context["dataset_id"], "natural-earth-context-land-5.1.1")
        self.assertEqual(context["source_archive_sha256"], manifest["sha256"])
        self.assertEqual(context["source_crs"], "EPSG:4326")
        self.assertEqual(context["projected_crs"], self.geometry["projected_crs"])
        self.assertEqual(context["meters_per_map_unit"], self.geometry["meters_per_map_unit"])
        self.assertEqual(context["origin_easting_m"], self.geometry["origin_easting_m"])
        self.assertEqual(context["origin_northing_m"], self.geometry["origin_northing_m"])
        self.assertEqual(context["export_buffer_m"], 6_000_000)
        self.assertLessEqual(context["max_mesh_coverage_deviation_m2"], 1.0)
        self.assertEqual(context["active_geometry_sha256"],
                         hashlib.sha256((self.directory / "map_geometry.json").read_bytes()).hexdigest())
        self.assertGreater(context["camera_bounds_map_units"][2], self.geometry["map_bounds"][2])
        self.assertGreater(context["camera_bounds_map_units"][3], self.geometry["map_bounds"][3])
        self.assertNotIn("region_id", context)
        self.assertTrue(context["components"])
        self.assertTrue(all("region_id" not in component for component in context["components"]))
        self.assertEqual(context["component_count"], len(context["components"]))
        self.assertEqual(context["vertex_count"],
                         sum(len(component["vertices"]) // 2 for component in context["components"]))
        self.assertEqual(context["triangle_count"],
                         sum(len(component["indices"]) // 3 for component in context["components"]))

        context_land = context_mesh_geometry(context)
        active = sh.union_all([polygonal(row) for row in self.geometry["regions"]])
        self.assertLessEqual(context_land.intersection(active).area, 1e-4,
                             "neutral context never overlaps active country or Polish geometry")
        to_map = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform
        for label, longitude, latitude in (("Greenland", -40, 70), ("North Africa", 25, 25),
                                           ("Anatolia", 35, 39), ("farther Russia", 80, 55)):
            x, y = to_map(longitude, latitude)
            point = Point((x - self.geometry["origin_easting_m"]) / 1000,
                          (self.geometry["origin_northing_m"] - y) / 1000)
            self.assertTrue(context_land.covers(point), f"context includes {label}")

    def test_poland_uses_only_prg_adm1_and_keeps_source_geometry(self):
        ids = {row["region_id"] for row in self.geometry["regions"]}
        self.assertEqual(sum(value.startswith("PL-ADM1-") for value in ids), 16)
        self.assertNotIn("ADM0-PL", ids)
        self.assertTrue((self.directory / "boundaries.geojson").is_file())
        original = json.loads((self.directory / "source/prg/map_geometry.json").read_text(encoding="utf-8"))
        self.assertEqual(original["projected_crs"], "EPSG:2180")
        self.assertEqual(sum(sh.get_num_coordinates(polygonal(row)) for row in original["regions"]), 414595)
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

    def test_strategic_package_has_one_matched_coverage(self):
        regions = [polygonal(row) for row in self.geometry["regions"]]
        self.assertTrue(sh.coverage_is_valid(regions))
        metadata = json.loads((self.directory / "composite_map_metadata.json").read_text(encoding="utf-8"))
        audit = metadata["strategic_geometry"]
        selected = audit["selected"]
        comparison = audit["comparison"]
        self.assertLessEqual(audit["noding_difference_m2"], 0.1)
        self.assertLessEqual(selected["symmetric_difference_m2"], 0.1)
        self.assertLessEqual(selected["edge_error_m"], 125)
        self.assertLess(selected["vertices_after"], comparison["vertices_after"])
        self.assertLess(comparison["vertices_after"], comparison["vertices_before"])
        self.assertEqual(list(self.directory.glob("adm2_*.json")), [])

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

    def test_vistula_spit_seam_preserves_water_and_country_ownership(self):
        regions = {row["region_id"]: polygonal(row) for row in self.geometry["regions"]}
        context = context_mesh_geometry(json.loads(
            (self.directory / "map_context_meshes.json").read_text(encoding="utf-8")))
        project = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform
        coastal_window = sh.segmentize(sh.box(18, 54, 20.2, 55), 0.05)
        coastal_window = sh.transform(coastal_window, project, interleaved=False)
        origin = [self.geometry["origin_easting_m"], self.geometry["origin_northing_m"]]
        coastal_window = sh.transform(coastal_window, lambda xy: (xy - origin) / [1000, -1000])
        self.assertLess(context.intersection(coastal_window).area, 1e-4)
        samples = [
            (19.364693629, 54.375480940, []),
            (19.517603286, 54.410848546, []),  # Baltic water in the former red strip
            (19.580627851, 54.435976855, []),
            (19.609245273, 54.449388490, []),
            (19.312, 54.357, []),  # canal
            (19.4444, 54.3825, ["PL-ADM1-22"]),  # Krynica Morska
            (19.58, 54.43, ["PL-ADM1-22"]),  # Piaski
            (19.65, 54.46, ["ADM0-RU"]),  # land on the other side of the border
        ]
        for lon, lat, expected in samples:
            with self.subTest(lon=lon, lat=lat):
                east, north = project(lon, lat)
                point = Point((east - self.geometry["origin_easting_m"]) / 1000,
                              (self.geometry["origin_northing_m"] - north) / 1000)
                self.assertEqual([key for key, shape in regions.items() if shape.covers(point)], expected)
                self.assertFalse(context.covers(point))

    def test_hydrography_outline_lod_is_separate_from_political_lines(self):
        path = self.directory / "map_polish_outlines.json"
        outlines = json.loads(path.read_text(encoding="utf-8"))
        self.assertEqual(outlines["source_geometry_sha256"],
                         hashlib.sha256((self.directory / "map_geometry.json").read_bytes()).hexdigest())
        self.assertTrue({"CZ", "DE", "RU", "SK"}.issubset(outlines["neighbors"]))
        self.assertEqual(outlines["hydrography_tolerances_m"], [300, 80, 10])
        hydro_lods = outlines["hydrography"]
        counts = [len(line) // 4 for line in hydro_lods]
        self.assertTrue(0 < counts[0] < counts[1] < counts[2], counts)
        for line in [outlines["country"], outlines["administrative"], *hydro_lods]:
            self.assertTrue(line and len(line) % 4 == 0)
        self.assertLess(len(outlines["country"]) // 4, 78_840)

    def test_polish_coast_land_and_water_use_the_pinned_bdot10k_surface(self):
        metadata = json.loads((self.directory / "composite_map_metadata.json").read_text(encoding="utf-8"))
        mask = metadata["surface_water_mask"]
        manifest_path = self.directory / "source/bdot10k/manifest.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        self.assertEqual(mask["dataset_id"], "bdot10k-ot-ptwp-a")
        self.assertEqual(mask["source_archive_sha256"], manifest["sha256"])
        self.assertIn(mask["source_representation"], ("official_full_source", "coastal_subset"))
        self.assertIn(mask["source_artifact_sha256"],
                      (manifest["sha256"], manifest["coastal_subset"]["sha256"]))
        self.assertEqual(mask["source_crs"], "EPSG:2180")
        self.assertEqual(mask["projected_crs"], self.geometry["projected_crs"])
        self.assertEqual(mask["administrative_regions"], ["PL-ADM1-22", "PL-ADM1-28"])
        self.assertEqual(mask["extent_lon_lat"], [18.0, 54.0, 20.2, 55.0])
        self.assertEqual(mask["simplification_tolerance_m"], 1.0)
        self.assertEqual(mask["minimum_rendered_feature_area_m2"], 10_000.0)
        self.assertGreater(mask["water_area_m2"], 0)
        self.assertGreater(mask["source_features_in_clip_extent"], 0)
        self.assertGreater(mask["retained_water_features"], 0)

        by_id = {row["region_id"]: polygonal(row) for row in self.geometry["regions"]}
        rows_by_id = {row["region_id"]: row for row in self.geometry["regions"]}
        polish = {key: geometry for key, geometry in by_id.items() if key.startswith("PL-ADM1-")}
        for region_id in mask["administrative_regions"]:
            self.assertGreater(rows_by_id[region_id]["projected_area_m2"],
                               by_id[region_id].area * 1_000_000,
                               "administrative area remains unchanged while rendered water is removed")
        to_map = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform

        def point_in_map(longitude, latitude):
            easting, northing = to_map(longitude, latitude)
            return Point((easting - self.geometry["origin_easting_m"]) / 1000,
                         (self.geometry["origin_northing_m"] - northing) / 1000)

        water_points = {
            "Vistula Lagoon": (19.4833, 54.3167),
            "Puck Bay": (18.62, 54.65),
            "Eastern Vistula Lagoon": (19.63, 54.36),
            "Vistula Spit canal": (19.312, 54.357),
        }
        for label, coordinates in water_points.items():
            point = point_in_map(*coordinates)
            hits = [region_id for region_id, geometry in polish.items() if geometry.covers(point)]
            self.assertEqual(hits, [], f"{label} stays open water for rendering and hit tests")

        land_points = {
            "Władysławowo": (18.406, 54.79, "PL-ADM1-22"),
            "Jastarnia": (18.6714, 54.7014, "PL-ADM1-22"),
            "Hel tip": (18.801, 54.608, "PL-ADM1-22"),
            "Western Vistula Spit": (19.233, 54.35, "PL-ADM1-22"),
            "Krynica Morska": (19.4444, 54.3825, "PL-ADM1-22"),
            "Piaski": (19.58, 54.43, "PL-ADM1-22"),
            "Frombork": (19.68, 54.358, "PL-ADM1-28"),
        }
        for label, (longitude, latitude, expected_region) in land_points.items():
            point = point_in_map(longitude, latitude)
            hits = [region_id for region_id, geometry in polish.items() if geometry.covers(point)]
            self.assertEqual(hits, [expected_region], f"{label} remains a selectable land point")

        pomorskie_parts = list(sh.get_parts(polish["PL-ADM1-22"]))

        def land_component(longitude, latitude):
            point = point_in_map(longitude, latitude)
            return [index for index, component in enumerate(pomorskie_parts)
                    if component.covers(point)]

        hel_components = [land_component(*coordinates) for coordinates in [
            (18.406, 54.79), (18.6714, 54.7014), (18.801, 54.608)]]
        self.assertTrue(all(len(components) == 1 for components in hel_components))
        self.assertEqual(len({components[0] for components in hel_components}), 1,
                         "the Hel land points stay on one continuous polygon component")
        western_spit_components = [land_component(*coordinates) for coordinates in [
            (19.11, 54.33), (19.233, 54.35)]]
        eastern_spit_components = [land_component(*coordinates) for coordinates in [
            (19.4444, 54.3825), (19.58, 54.43)]]
        self.assertEqual(len({components[0] for components in western_spit_components}), 1,
                         "the western Vistula Spit segment is continuous")
        self.assertEqual(len({components[0] for components in eastern_spit_components}), 1,
                         "the eastern Vistula Spit segment is continuous")
        self.assertTrue(any(polygon.interiors for geometry in polish.values()
                            for polygon in sh.get_parts(geometry)),
                        "water subtraction preserves interior holes in region geometry")


if __name__ == "__main__":
    unittest.main()
