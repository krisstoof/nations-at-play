import hashlib
import json
import os
import unittest
from pathlib import Path

import shapely as sh
from pyproj import Transformer
from shapely.geometry import Polygon, MultiPolygon, Point
from tools.gis.build_europe_game_map import (_geometry_row, append_neighbor_adm1_labels,
                                             fill_small_coastal_water_holes,
                                             remove_open_water_linework, load_country_names,
                                             read_surface_water, viewport_clip_audit)
from tools.gis.mesh_builder import component as build_mesh_component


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
    def test_foreign_adm1_labels_use_stable_ids_and_lower_collision_priority(self):
        labels = [{"id": "PL-ADM1-01", "kind": "region", "country_id": "PL"}]
        geometry = sh.box(10, 10, 30, 30)
        neighbor_adm1 = {"DE": {"DE-ADM1-BY": {"display_geometry": geometry}},
                         "AT": {"AT-ADM1-AT-9": {"display_geometry": None}}}

        append_neighbor_adm1_labels(labels, neighbor_adm1, lambda shape: shape)

        self.assertEqual(len(labels), 2)
        self.assertEqual(labels[1]["id"], "DE-ADM1-BY")
        self.assertEqual(labels[1]["country_id"], "DE")
        self.assertEqual(labels[1]["priority"], 55)
        self.assertTrue(geometry.contains(sh.Point(labels[1]["map_position"])))

    def test_viewport_clip_audit_detects_diagonal_cut_with_unchanged_bbox(self):
        source = sh.box(0, 0, 10, 10)
        viewport = Polygon([(0, 0), (0, 10), (8, 10), (10, 8), (10, 0), (0, 0)])
        visible = source.intersection(viewport)

        self.assertEqual(source.bounds, visible.bounds)
        audit = viewport_clip_audit(source, viewport)
        self.assertTrue(audit["viewport_clipped"])
        self.assertEqual(audit["viewport_omitted_component_count"], 1)
        self.assertAlmostEqual(audit["viewport_omitted_area_m2"], 2.0)

    def test_viewport_clip_audit_accepts_complete_geometry_on_viewport_edge(self):
        source = sh.box(0, 0, 5, 5)
        viewport = sh.box(-5, -5, 5, 5)

        audit = viewport_clip_audit(source, viewport)
        self.assertFalse(audit["viewport_clipped"])
        self.assertEqual(audit["viewport_omitted_component_count"], 0)
        self.assertEqual(audit["viewport_omitted_area_m2"], 0.0)

    def test_viewport_clip_audit_counts_wholly_omitted_components(self):
        source = MultiPolygon([sh.box(0, 0, 5, 5), sh.box(20, 20, 22, 22)])
        viewport = sh.box(-1, -1, 10, 10)

        audit = viewport_clip_audit(source, viewport)
        self.assertTrue(audit["viewport_clipped"])
        self.assertEqual(audit["viewport_omitted_component_count"], 1)
        self.assertAlmostEqual(audit["viewport_omitted_area_m2"], 4.0)

    def test_float32_mesh_rebases_a_submeter_projected_component(self):
        mesh, stats = build_mesh_component({
            "exterior": [(5000.0, 3000.0), (5000.0002, 3000.0),
                         (5000.0, 3000.0002), (5000.0, 3000.0)],
            "holes": [],
        }, 0, "rebased-submeter-component")

        self.assertEqual(len(mesh["indices"]) // 3, 1)
        self.assertGreaterEqual(len(mesh["batches"]), 1)
        self.assertLessEqual(stats["max_displacement_m"], 1.0)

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

    def test_small_coastal_water_holes_are_filled_and_major_bays_remain_open(self):
        source = Polygon(
            [(0, 0), (30_000, 0), (30_000, 30_000), (0, 30_000), (0, 0)],
            holes=[
                [(2_000, 2_000), (3_000, 2_000), (3_000, 3_000), (2_000, 3_000),
                 (2_000, 2_000)],
                [(10_000, 10_000), (18_000, 10_000), (18_000, 18_000), (10_000, 18_000),
                 (10_000, 10_000)],
            ],
        )

        displayed = fill_small_coastal_water_holes(source, 50_000_000.0)

        self.assertTrue(displayed.covers(Point(2_500, 2_500)))
        self.assertFalse(displayed.covers(Point(14_000, 14_000)))
        self.assertTrue(displayed.is_valid)

    def test_linework_removes_open_water_chords_and_keeps_real_shoreline(self):
        water = sh.box(0, 0, 10_000, 10_000)
        chord = sh.LineString([(-1000, 5000), (11_000, 5000)])
        shoreline = sh.LineString([(0, 1000), (0, 9000)])
        land = sh.box(-1000, -1000, 0, 11_000)
        clipped = remove_open_water_linework(sh.union_all([chord, shoreline]), water,
                                             coastal_extent=sh.box(-2000, -2000, 12_000, 12_000),
                                             land_geometry=land)
        self.assertLess(clipped.intersection(water.buffer(-500)).length, 1.0)
        self.assertGreater(clipped.intersection(shoreline).length, 7_900)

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
        cls.active_by_id = {row["region_id"]: row for row in cls.geometry["regions"]}
        index_path = cls.directory / "adm1_geometry_index.json"
        if index_path.is_file():
            index = json.loads(index_path.read_text(encoding="utf-8"))
            for resource in index.get("countries", []):
                cls.active_by_id.pop(resource["base_region_id"], None)
                product = json.loads((cls.directory / resource["geometry_file"]).read_text(encoding="utf-8"))
                cls.active_by_id.update((row["region_id"], row) for row in product["regions"])

    def test_composite_uses_one_projected_coordinate_system_and_europe_extent(self):
        self.assertEqual(self.geometry["projected_crs"], "EPSG:3035")
        self.assertEqual(self.geometry["meters_per_map_unit"], 1000)
        self.assertLess(self.geometry["map_bounds"][2], 7000)
        self.assertLess(self.geometry["map_bounds"][3], 6000)
        adm0_by_id = {row["region_id"]: row for row in self.geometry["regions"]
                      if row["region_id"].startswith("ADM0-")}
        self.assertTrue(adm0_by_id["ADM0-DE"]["viewport_clipped"] is False)
        self.assertTrue(adm0_by_id["ADM0-RU"]["viewport_clipped"] is True)

    def test_hydrography_product_is_curated_topological_and_provenanced(self):
        path = self.directory / "map_hydrography.json"
        manifest_path = self.directory / "source/hydrography/natural-earth-manifest.json"
        self.assertTrue(path.is_file(), "composite package includes shared hydrography product")
        self.assertTrue(manifest_path.is_file(), "hydrography source manifest is packaged")
        product = json.loads(path.read_text(encoding="utf-8"))
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        self.assertEqual(product["projected_crs"], "EPSG:3035")
        self.assertIn(manifest["source_release"], product["source_release"])
        self.assertEqual(product["source_archive_sha256"],
                         {name: archive["sha256"] for name, archive in manifest["archives"].items()})
        rivers = {row["id"]: row for row in product["rivers"]}
        lakes = {row["id"]: row for row in product["lakes"]}
        self.assertTrue({"river-danube", "river-dnieper", "river-don", "river-elbe", "river-loire", "river-oder",
                         "river-po", "river-rhine", "river-seine", "river-vistula", "river-volga"}.issubset(rivers))
        self.assertTrue({"lake-balaton", "lake-geneva", "lake-ladoga", "lake-mamry", "lake-onega", "lake-peipus",
                         "lake-sniardwy", "lake-vanern"}.issubset(lakes))
        self.assertEqual(len(product["lakes"]), len(lakes))
        self.assertTrue(rivers["river-vistula"]["geometry"])
        self.assertGreater(sum(len(line) for line in rivers["river-vistula"]["geometry"]), 100)
        self.assertEqual(product["existing_surface_water_mask"], "bdot10k-ot-ptwp-a")
        active_land = sh.union_all([polygonal(row) for row in self.active_by_id.values()])
        selected_lake_water = sh.union_all([
            Polygon(polygon["exterior"], polygon["holes"])
            for lake in lakes.values() for polygon in lake["geometry"]
        ])
        navigable_surface = sh.union_all([active_land, selected_lake_water])
        local_origin = (product["origin_easting_m"], product["origin_northing_m"])
        river_lines = {}
        for river_id, river in rivers.items():
            lines = [sh.LineString(line) for line in river["geometry"] if len(line) >= 2]
            river_lines[river_id] = lines
            self.assertLessEqual(sh.union_all(lines).difference(navigable_surface).length, 0.05,
                                 f"{river_id} stays on land or selected lake water")
        for river_id in ("river-oder", "river-danube"):
            connected = sh.union_all([line.buffer(0.005) for line in river_lines[river_id]])
            connected_parts = [part for part in sh.get_parts(connected)
                               if part.geom_type in {"Polygon", "MultiPolygon"} and part.area > 0]
            self.assertEqual(len(connected_parts), 1,
                             f"{river_id} remains connected across the composite country seams")
        vistula = sh.union_all(river_lines["river-vistula"])
        self.assertLess(vistula.distance(active_land.boundary), 1.0,
                        "Vistula reaches its Baltic delta / coast")

        geographic_to_projected = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True)
        def lake_covers(lake_id, longitude, latitude):
            east, north = geographic_to_projected.transform(longitude, latitude)
            point = Point((east - local_origin[0]) / 1000, (local_origin[1] - north) / 1000)
            return any(Polygon(row["exterior"], row["holes"]).covers(point)
                       for row in lakes[lake_id]["geometry"])

        self.assertTrue(lake_covers("lake-geneva", 6.215, 46.315)
                        and lake_covers("lake-geneva", 6.14, 46.21),
                        "Lake Geneva spans its French and Swiss shores")
        self.assertTrue(lake_covers("lake-peipus", 27.2, 58.605)
                        and lake_covers("lake-peipus", 27.414, 58.75),
                        "Lake Peipus spans its Estonian and Russian shores")
        for lake_id, country_ids in {
                "lake-geneva": ("FR", "CH"), "lake-peipus": ("EE", "RU")}.items():
            lake_water = sh.union_all([
                Polygon(row["exterior"], row["holes"])
                for row in lakes[lake_id]["geometry"]
            ])
            for country_id in country_ids:
                country_id_row = next(row for row in self.geometry["regions"]
                                      if row["region_id"] == "ADM0-" + country_id)
                self.assertLessEqual(polygonal(country_id_row).distance(lake_water), 0.1,
                                     f"{lake_id} touches the {country_id} shore")
        for lake in lakes.values():
            self.assertTrue(lake["geometry"], lake["id"])
            for polygon in lake["geometry"]:
                mesh = polygon["mesh"]
                vertices = mesh["vertices"]
                indices = mesh["indices"]
                self.assertEqual(len(indices) % 3, 0, lake["id"])
                self.assertTrue(all(0 <= index < len(vertices) // 2 for index in indices), lake["id"])
                self.assertEqual(sum(batch["index_count"] for batch in mesh["batches"]),
                                 len(indices), lake["id"])
        self.assertGreater(sum(len(polygon["holes"]) for polygon in lakes["lake-ladoga"]["geometry"]), 0)

    def test_active_regions_publish_viewport_clip_audits(self):
        for region_id, row in self.active_by_id.items():
            self.assertIsInstance(row.get("viewport_clipped"), bool, region_id)
            self.assertGreater(row.get("projected_area_m2", 0), 0, region_id)
            self.assertGreaterEqual(row.get("viewport_omitted_component_count", -1), 0, region_id)
            self.assertGreaterEqual(row.get("viewport_omitted_area_m2", -1), 0, region_id)
            self.assertEqual(row["viewport_clipped"], row["viewport_omitted_component_count"] > 0, region_id)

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
        self.assertGreaterEqual(context["subresolution_component_count"], 0)
        self.assertGreaterEqual(context["subresolution_omitted_area_m2"], 0.0)
        self.assertLessEqual(context["subresolution_omitted_area_m2"],
                             context["subresolution_component_count"] + 1e-6)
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
        active = sh.union_all([polygonal(row) for row in self.active_by_id.values()])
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
        ids = set(self.active_by_id)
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

    def test_neighbor_adm1_resources_are_separate_and_reconciled_to_fixed_adm0(self):
        metadata = json.loads((self.directory / "composite_map_metadata.json").read_text(encoding="utf-8"))
        adm1 = metadata["neighbor_adm1"]
        index_path = self.directory / "adm1_geometry_index.json"
        index = json.loads(index_path.read_text(encoding="utf-8"))
        self.assertEqual(adm1["region_count"], 150)
        self.assertEqual(adm1["source_region_count"], 174)
        self.assertEqual(adm1["simulation_region_ids_added"], 0)
        self.assertEqual(index["projected_crs"], "EPSG:3035")
        self.assertEqual(index["source_geometry_sha256"],
                         hashlib.sha256((self.directory / "map_geometry.json").read_bytes()).hexdigest())
        self.assertNotIn("regions", index, "the metadata index never embeds or decodes geometry")
        self.assertEqual({row["country_id"] for row in index["countries"]},
                         {"AT", "BY", "CZ", "DE", "LT", "RU", "SK", "UA"})
        base = json.loads((self.directory / "map_geometry.json").read_text(encoding="utf-8"))
        base_ids = {row["region_id"] for row in base["regions"]}
        self.assertEqual(len(base_ids), 66)
        for country_id, source_count, expected_count in (("AT", 9, 9), ("BY", 7, 7), ("CZ", 14, 14),
                                                         ("DE", 16, 16), ("LT", 10, 10),
                                                         ("RU", 85, 61), ("SK", 8, 8),
                                                         ("UA", 25, 25)):
            resource = next(row for row in index["countries"] if row["country_id"] == country_id)
            self.assertEqual(len(resource["region_ids"]), expected_count)
            self.assertIn(f"ADM0-{country_id}", base_ids)
            self.assertFalse(any(region_id in base_ids for region_id in resource["region_ids"]))
            geometry_path = self.directory / resource["geometry_file"]
            mesh_path = self.directory / resource["mesh_file"]
            self.assertEqual(hashlib.sha256(geometry_path.read_bytes()).hexdigest(), resource["geometry_sha256"])
            self.assertEqual(hashlib.sha256(mesh_path.read_bytes()).hexdigest(), resource["mesh_sha256"])
            geometry_product = json.loads(geometry_path.read_text(encoding="utf-8"))
            self.assertEqual(geometry_product["country_id"], country_id)
            self.assertEqual(geometry_product["administrative_reference_date"],
                             "2024-01-01" if country_id in {"CZ", "DE", "LT", "SK"} else None)
            self.assertEqual(len(geometry_product["regions"]), expected_count)
            self.assertTrue(all("polygons" in row for row in geometry_product["regions"]))
            self.assertTrue(all(isinstance(row.get("viewport_clipped"), bool)
                                and row.get("viewport_omitted_component_count", -1) >= 0
                                and row.get("viewport_omitted_area_m2", -1) >= 0
                                for row in geometry_product["regions"]))
            expected_identity_dataset = "nuts-2024-adm1-register" \
                if country_id in {"CZ", "DE", "LT", "SK"} else "natural-earth-admin1-5.1.1"
            self.assertTrue(all(row.get("identity_dataset_id") == expected_identity_dataset
                                and row.get("identity_reference_date") == geometry_product["identity_reference_date"]
                                for row in geometry_product["regions"]))
            audit = resource["reconciliation"]
            self.assertEqual(audit["source_feature_count"], source_count)
            self.assertEqual(audit["visible_feature_count"], expected_count)
            self.assertEqual(len(audit["out_of_view_region_ids"]), source_count - expected_count)
            complete_source_ids = set(resource["region_ids"]) | set(audit["out_of_view_region_ids"])
            clipped_ids = audit["viewport_clipped_region_ids"]
            self.assertEqual(len(clipped_ids), len(set(clipped_ids)))
            self.assertTrue(set(clipped_ids).issubset(complete_source_ids))
            self.assertEqual(audit["viewport_omitted_component_count"] == 0, not clipped_ids)
            self.assertGreaterEqual(audit["viewport_omitted_area_m2"], 0)
            self.assertEqual(
                set(row["region_id"] for row in geometry_product["regions"]
                    if row["viewport_clipped"]),
                set(clipped_ids) & set(resource["region_ids"]))
            before = audit["before_reconciliation"]
            source_comparison = audit["source_adm0_comparison"]
            after = audit["after_reconciliation"]
            target_area_m2 = polygonal(next(row for row in base["regions"]
                                             if row["region_id"] == f"ADM0-{country_id}")).area * 1_000_000
            self.assertEqual(source_comparison["dataset_id"], "natural-earth-europe-5.1.1")
            self.assertLessEqual(source_comparison["boundary_hausdorff_m"], 10_000)
            self.assertLessEqual(source_comparison["symmetric_difference_ratio"], 0.02)
            self.assertLessEqual(before["boundary_hausdorff_m"], 20_000)
            self.assertLessEqual(before["symmetric_difference_m2"] / target_area_m2, 0.02)
            self.assertFalse(audit["reconciliation"]["target_adm0_changed"])
            self.assertLessEqual(after["symmetric_difference_m2"], 0.1)
            self.assertLessEqual(after["boundary_hausdorff_m"], 125)
            self.assertTrue(after["coverage_valid"])
            self.assertEqual(after["maximum_boundary_hausdorff_m"], 125)
        product_paths = [index_path, *[self.directory / row[key] for row in index["countries"]
                                       for key in ("geometry_file", "mesh_file")]]
        self.assertEqual(sum(path.stat().st_size for path in product_paths), adm1["package_resource_bytes"])

    def test_neighbor_adm1_landmarks_and_pl_de_cz_tripoint_are_covered(self):
        by_id = {key: polygonal(row) for key, row in self.active_by_id.items()}
        to_map = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform
        for region_id, coordinates in (("BY-ADM1-BY-HM", (27.5667, 53.9000)),
                                       ("DE-ADM1-DE3", (13.4050, 52.5200)),
                                       ("CZ-ADM1-CZ010", (14.4378, 50.0755)),
                                       ("SK-ADM1-SK010", (17.1077, 48.1486)),
                                       ("LT-ADM1-LT011", (25.2797, 54.6872)),
                                       ("RU-ADM1-RU-MOW", (37.6173, 55.7558)),
                                       ("UA-ADM1-UA-30", (30.5234, 50.4501))):
            east, north = to_map(*coordinates)
            point = Point((east - self.geometry["origin_easting_m"]) / 1000,
                          (self.geometry["origin_northing_m"] - north) / 1000)
            self.assertTrue(by_id[region_id].covers(point), region_id)

        country_shapes = {}
        for country_id in ("PL", "DE", "CZ"):
            prefix = "PL-ADM1-" if country_id == "PL" else f"{country_id}-ADM1-"
            country_shapes[country_id] = sh.union_all([
                geometry for region_id, geometry in by_id.items() if region_id.startswith(prefix)
            ])
        common_boundary = country_shapes["PL"].boundary.intersection(
            country_shapes["DE"].boundary
        ).intersection(country_shapes["CZ"].boundary)
        tripoint_candidates = ([common_boundary] if common_boundary.geom_type == "Point"
                               else [part for part in sh.get_parts(common_boundary)
                                     if part.geom_type == "Point"])
        self.assertTrue(tripoint_candidates, common_boundary.wkt)
        tripoint = min(tripoint_candidates, key=lambda point: (point.x, point.y))
        hits = [region_id for region_id, geometry in by_id.items() if geometry.covers(tripoint)]
        self.assertEqual(len(hits), 3, hits)
        self.assertTrue(any(region_id.startswith("PL-ADM1-") for region_id in hits), hits)
        self.assertTrue(any(region_id.startswith("DE-ADM1-") for region_id in hits), hits)
        self.assertTrue(any(region_id.startswith("CZ-ADM1-") for region_id in hits), hits)

    def test_foreign_adm0_and_neighbor_adm1_geometry_is_clipped_to_poland(self):
        by_id = self.active_by_id
        poland = sh.union_all([polygonal(row) for key, row in by_id.items() if key.startswith("PL-ADM1-")])
        foreign_ids = [key for key in by_id if not key.startswith("PL-ADM1-")]
        self.assertEqual(len(foreign_ids), 192)
        self.assertEqual(sum(key.startswith("ADM0-") for key in foreign_ids), 42)
        self.assertEqual(sum(key.startswith("AT-ADM1-") for key in foreign_ids), 9)
        self.assertEqual(sum(key.startswith("BY-ADM1-") for key in foreign_ids), 7)
        self.assertEqual(sum(key.startswith("DE-ADM1-") for key in foreign_ids), 16)
        self.assertEqual(sum(key.startswith("CZ-ADM1-") for key in foreign_ids), 14)
        self.assertEqual(sum(key.startswith("LT-ADM1-") for key in foreign_ids), 10)
        self.assertEqual(sum(key.startswith("RU-ADM1-") for key in foreign_ids), 61)
        self.assertEqual(sum(key.startswith("SK-ADM1-") for key in foreign_ids), 8)
        self.assertEqual(sum(key.startswith("UA-ADM1-") for key in foreign_ids), 25)
        for region_id in foreign_ids:
            self.assertLessEqual(polygonal(by_id[region_id]).intersection(poland).area, 1e-8)
        countries = {row["id"] for row in self.catalog["countries"]}
        self.assertIn("DE", countries)
        self.assertNotIn("ADM0-DE", by_id)
        self.assertIn("DE-ADM1-DE3", by_id)
        self.assertFalse(any(row["id"].startswith(("BY-ADM1-", "DE-ADM1-", "CZ-ADM1-", "LT-ADM1-",
                                                    "RU-ADM1-", "SK-ADM1-", "UA-ADM1-"))
                             and "population" in row for row in self.catalog["regions"]))

    def test_prg_natural_earth_seam_has_no_gaps_or_overlaps_and_hit_tests(self):
        by_id = self.active_by_id
        geometries = {key: polygonal(row) for key, row in by_id.items()}
        poland = sh.union_all([geometry for key, geometry in geometries.items()
                               if key.startswith("PL-ADM1-")])
        foreign = {key: geometry for key, geometry in geometries.items() if not key.startswith("PL-ADM1-")}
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
        germany = sh.union_all([geometry for key, geometry in foreign.items()
                                if key.startswith("DE-ADM1-")])
        point = germany.representative_point()
        self.assertTrue(next(key for key, geometry in foreign.items() if geometry.covers(point))
                        .startswith("DE-ADM1-"))

    def test_strategic_package_has_one_matched_coverage(self):
        regions = [polygonal(row) for row in self.active_by_id.values()]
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
        by_id = {key: polygonal(row) for key, row in self.active_by_id.items()}
        germany = sh.union_all([geometry for key, geometry in by_id.items()
                                if key.startswith("DE-ADM1-")])
        for x, y in ((3082.948, 2390.3894), (2907.8267, 2462.8887), (3009.8354, 2394.6769)):
            self.assertFalse(germany.covers(sh.Point(x, y)), (x, y))
        audit = json.loads((self.directory / "composite_map_metadata.json").read_text(encoding="utf-8"))["gap_or_overlap_audit_m2"]
        self.assertGreater(audit["coastline_discrepancy_excluded_m2"], 0)
        self.assertLess(audit["tripoint_discrepancy_unassigned_m2"], 1e-4)
        self.assertLess(audit["terrestrial_coverage_gap_m2"], 1e-4)
        points = ((3076.61873, 2885.99875, "CZ"),
                  (3347.26285, 2948.46828, "SK"),
                  (2841.26336, 2665.37885, "DE"))
        for x, y, country_id in points:
            hits = [key for key, geometry in by_id.items() if geometry.covers(sh.Point(x, y))]
            self.assertEqual(len(hits), 1, (x, y, hits))
            self.assertTrue(hits[0].startswith(f"{country_id}-ADM1-"), (x, y, hits))

    def test_vistula_spit_seam_preserves_water_and_country_ownership(self):
        regions = {key: polygonal(row) for key, row in self.active_by_id.items()}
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
            (19.312, 54.357, []),  # existing PRG water gap is not extended by BDOT mask data
            (19.4444, 54.3825, ["PL-ADM1-22"]),  # Krynica Morska
            (19.58, 54.43, ["PL-ADM1-22"]),  # Piaski
            (19.65, 54.46, ["RU-ADM1-RU-KGD"]),  # Russian ADM1 land on the other side of the border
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
        anchors = mask["coastal_water_selection"]["anchor_points_lon_lat"]
        self.assertEqual(set(anchors), {"puck_bay", "gulf_of_gdansk", "vistula_mouth",
                                       "vistula_lagoon_west", "vistula_lagoon_east"})
        self.assertEqual(mask["coastal_water_selection"]["minimum_component_area_m2"],
                         50_000_000.0)
        self.assertEqual(mask["coastal_water_selection"]["display_hole_fill_area_m2"],
                         50_000_000.0)
        self.assertEqual(mask["coastal_water_selection"]["retained_component_count"], 7)
        self.assertEqual(mask["coastal_water_selection"]["display_policy_version"], 1)
        self.assertGreater(mask["coastal_water_selection"]["omitted_unselected_component_count"], 0)
        self.assertGreater(mask["water_area_m2"], 0)
        self.assertGreater(mask["source_features_in_clip_extent"], 0)
        self.assertGreater(mask["retained_water_components"], 0)

        by_id = {key: polygonal(row) for key, row in self.active_by_id.items()}
        rows_by_id = self.active_by_id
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
            "Gdańsk Bay": (18.90, 54.55),
            "Natural Vistula mouth": (18.95, 54.40),
        }
        for label, coordinates in water_points.items():
            point = point_in_map(*coordinates)
            hits = [region_id for region_id, geometry in polish.items() if geometry.covers(point)]
            self.assertEqual(hits, [], f"{label} stays open water for rendering and hit tests")

        outlines = json.loads((self.directory / "map_polish_outlines.json").read_text(encoding="utf-8"))
        extent = sh.transform(sh.box(18.0, 54.0, 20.2, 55.0), to_map, interleaved=False)
        manifest_path = ROOT / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"
        bdot_manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        mask_path = ROOT / bdot_manifest["coastal_subset"]["path"]
        coastal_water, _statistics = read_surface_water(mask_path, extent, "EPSG:3035",
                                                        ("22", "28"))
        active_land = sh.transform(sh.union_all(list(by_id.values())),
                                   lambda x, y: (x * 1000 + self.geometry["origin_easting_m"],
                                                 self.geometry["origin_northing_m"] - y * 1000),
                                   interleaved=False)
        coastal_extent_m = sh.transform(sh.box(18.0, 54.0, 20.2, 55.0), to_map,
                                        interleaved=False)
        open_water = sh.union_all([coastal_water.buffer(-500.0),
                                   coastal_extent_m.difference(active_land.buffer(500.0))])
        for layer_name, values in [("country", outlines["country"]),
                                   ("administrative", outlines["administrative"]),
                                   *[(f"hydrography LOD {index}", lines)
                                     for index, lines in enumerate(outlines["hydrography"])]]:
            segments = [
                sh.LineString([
                    (values[offset] * 1000 + self.geometry["origin_easting_m"],
                     self.geometry["origin_northing_m"] - values[offset + 1] * 1000),
                    (values[offset + 2] * 1000 + self.geometry["origin_easting_m"],
                     self.geometry["origin_northing_m"] - values[offset + 3] * 1000),
                ])
                for offset in range(0, len(values), 4)
            ]
            linework = sh.union_all(segments)
            self.assertLess(linework.intersection(open_water).length, 1.0,
                            f"{layer_name} outlines do not cut across open coastal water")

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
