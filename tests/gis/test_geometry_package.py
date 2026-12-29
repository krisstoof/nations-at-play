import json
from pathlib import Path
import tempfile
import unittest

from tools.gis.geometry_package import GeometryPackage, build_package, build_shared_edges


class GeometryPackageTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.directory = Path(self.temp.name)
        self.package = self.directory / "geometry.bin"
        self.manifest = self.directory / "geometry-manifest.json"
        self.document = {
            "dataset_id": "fixture-v1", "source_crs": "EPSG:3035",
            "map_bounds": [0, 0, 20, 10],
            "regions": [
                {"region_id": "A", "bbox": [0, 0, 10, 10], "polygons": [{"exterior": [[0, 0], [10, 0], [10, 10], [0, 10], [0, 0]]}]},
                {"region_id": "B", "bbox": [10, 0, 20, 10], "polygons": [{"exterior": [[10, 0], [20, 0], [20, 10], [10, 10], [10, 0]]}]},
            ]
        }

    def tearDown(self):
        self.temp.cleanup()

    def build(self):
        return build_package({"map_geometry.json": self.document}, self.package,
                             self.manifest, projected_crs="EPSG:3035",
                             origin_easting_m=1000, origin_northing_m=2000,
                             meters_per_map_unit=1000)

    def test_chunks_are_independent_and_round_trip(self):
        manifest = self.build()
        self.assertEqual(len(manifest["chunks"]), 3)
        self.assertEqual(manifest["shared_edge_summary"]["shared_edges"], 1)
        self.assertAlmostEqual(manifest["shared_edge_summary"]["max_quantization_error_m"], 0)
        first, second = manifest["chunks"][:2]
        self.assertEqual(first["offset_bytes"] + first["compressed_bytes"], second["offset_bytes"])
        with GeometryPackage(self.manifest) as package:
            compact = package.read_chunk("map_geometry.json", "administrative_fill",
                                         "map_geometry.json::administrative_fill::lod0::A")
            self.assertEqual(compact["region_id"], "A")
            self.assertNotIn("exterior", compact["polygons"][0])
            self.assertEqual(len(compact["polygons"][0]["edge_rings"][0]), 4)
            other = package.read_chunk("map_geometry.json", "administrative_fill",
                                       "map_geometry.json::administrative_fill::lod0::B")
            first_refs = compact["polygons"][0]["edge_rings"][0]
            second_refs = other["polygons"][0]["edge_rings"][0]
            shared_ids = set(row[0] for row in first_refs) & set(row[0] for row in second_refs)
            self.assertEqual(len(shared_ids), 1)
            edge_id = next(iter(shared_ids))
            directions = [next(row[1] for row in refs if row[0] == edge_id)
                          for refs in (first_refs, second_refs)]
            self.assertEqual(set(directions), {-1, 1})
            self.assertEqual(len({row["chunk_id"] for row in manifest["chunks"]}),
                             len(manifest["chunks"]))
            shared_rows = [package.read_chunk(row["source_product"], row["layer_id"],
                                              row["chunk_id"], row["lod"])
                           for row in manifest["chunks"] if row["layer_id"] == "shared_boundaries"]
            self.assertEqual(sum(len(shared["edges"]) for shared in shared_rows),
                             manifest["shared_edge_summary"]["unique_edges"])

    def test_shared_border_with_different_source_segmentation_is_split(self):
        self.document["regions"][1]["polygons"][0]["exterior"] = [
            [10, 0], [20, 0], [20, 10], [10, 10], [10, 5], [10, 0]]
        result = build_shared_edges(self.document)
        use_count = {}
        for ring in result["rings"]:
            for edge_id, _direction in ring["edges"]:
                use_count[edge_id] = use_count.get(edge_id, 0) + 1
        shared_ids = {edge_id for edge_id, count in use_count.items() if count == 2}
        shared = [edge for edge in result["edges"] if edge["edge_id"] in shared_ids]
        self.assertEqual(len(shared), 2)
        self.assertEqual({edge["end"][1] - edge["start"][1] for edge in shared}, {5.0})

    def test_tile_boundary_and_antimeridian_edges_are_single_referenced_edges(self):
        cases = [
            ("tile", 500.0, 0.0, 501.0, 2.0),
            ("antimeridian", 179.0, 0.0, 181.0, 2.0),
        ]
        for label, left, bottom, right, top in cases:
            middle = left + (right - left) / 2
            document = {"meters_per_map_unit": 1,
                "regions": [
                    {"region_id": label + "-west", "polygons": [{"exterior": [
                        [left, bottom], [middle, bottom], [middle, top], [left, top], [left, bottom]],
                        "holes": []}]},
                    {"region_id": label + "-east", "polygons": [{"exterior": [
                        [middle, bottom], [right, bottom], [right, top], [middle, top], [middle, bottom]],
                        "holes": []}]},
                ]}
            result = build_shared_edges(document)
            use_count = {}
            directions = {}
            for ring in result["rings"]:
                for edge_id, direction in ring["edges"]:
                    use_count[edge_id] = use_count.get(edge_id, 0) + 1
                    directions.setdefault(edge_id, []).append(direction)
            shared = [edge_id for edge_id, count in use_count.items() if count == 2]
            self.assertEqual(len(shared), 1, label)
            self.assertEqual(set(directions[shared[0]]), {-1, 1}, label)

    def test_shared_edge_quantization_reports_its_error(self):
        result = build_shared_edges(self.document, quantum_map_units=0.01)
        self.assertEqual(result["shared_edges"], 1)
        self.assertLessEqual(result["max_quantization_error_map_units"], 0.01)

    def test_build_is_deterministic(self):
        first = self.build()
        bytes_one = self.package.read_bytes()
        self.build()
        self.assertEqual(self.package.read_bytes(), bytes_one)
        self.assertEqual(first["package_sha256"], self.build()["package_sha256"])

    def test_shared_edges_preserve_hole_references(self):
        self.document["regions"][0]["polygons"][0]["holes"] = [
            [[2, 2], [4, 2], [4, 4], [2, 4], [2, 2]]]
        result = build_shared_edges(self.document)
        self.assertTrue(any(ring["ring_kind"] == "hole" for ring in result["rings"]))

    def test_unknown_lod_is_a_clear_missing_chunk_error(self):
        self.build()
        with GeometryPackage(self.manifest) as package:
            with self.assertRaisesRegex(ValueError, "Missing geometry chunk"):
                package.read_chunk("map_geometry.json", "administrative_fill",
                                   "map_geometry.json::administrative_fill::lod0::A", lod=1)

    def test_corrupt_requested_lod_falls_back_to_available_lower_lod(self):
        hydro = {"map_bounds": [0, 0, 20, 10], "hydrography": [[0, 0, 2, 2], [0, 0, 2, 2, 4, 4]]}
        build_package({"map_polish_outlines.json": hydro}, self.package, self.manifest,
                      projected_crs="EPSG:3035", origin_easting_m=1000,
                      origin_northing_m=2000, meters_per_map_unit=1000)
        data = json.loads(self.manifest.read_text(encoding="utf-8"))
        lod_one = next(row for row in data["chunks"] if row["lod"] == 1)
        content = bytearray(self.package.read_bytes())
        content[lod_one["offset_bytes"] + lod_one["compressed_bytes"] // 2] ^= 0x40
        self.package.write_bytes(content)
        with GeometryPackage(self.manifest) as package:
            value, actual_lod = package.read_chunk_or_lower_lod(
                "map_polish_outlines.json", "hydrography", "hydrography", 1)
            self.assertEqual(value, [0, 0, 2, 2])
            self.assertEqual(actual_lod, 0)

    def test_payload_corruption_is_detected_on_read(self):
        manifest = self.build()
        row = manifest["chunks"][0]
        content = bytearray(self.package.read_bytes())
        content[row["offset_bytes"] + row["compressed_bytes"] // 2] ^= 0x40
        self.package.write_bytes(content)
        with GeometryPackage(self.manifest) as package:
            with self.assertRaisesRegex(ValueError, "Corrupt geometry chunk|checksum mismatch|SHA-256 mismatch"):
                package.read_chunk("map_geometry.json", "administrative_fill",
                                   "map_geometry.json::administrative_fill::lod0::A")

    def test_source_geometry_checksums_are_not_rewritten(self):
        mesh = {"dataset_id": "fixture-v1", "source_geometry_sha256": "0" * 64,
                "regions": [{"region_id": "A", "components": [{"component_index": 0,
                    "vertices": [0, 0, 1, 0, 0, 1], "indices": [0, 1, 2]}]}]}
        with self.assertRaisesRegex(ValueError, "does not match map_geometry.json"):
            build_package({"map_geometry.json": self.document, "map_meshes.json": mesh},
                          self.package, self.manifest, projected_crs="EPSG:3035",
                          origin_easting_m=1000, origin_northing_m=2000,
                          meters_per_map_unit=1000)

    def test_unknown_manifest_version_is_rejected(self):
        self.build()
        data = json.loads(self.manifest.read_text(encoding="utf-8"))
        data["schema_version"] = 3
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Unsupported geometry package manifest version"):
            GeometryPackage(self.manifest)

    def test_chunk_extent_and_duplicate_ids_are_validated(self):
        self.document["regions"][1]["region_id"] = "A"
        with self.assertRaisesRegex(ValueError, "Duplicate geometry chunk"):
            self.build()


if __name__ == "__main__":
    unittest.main()
