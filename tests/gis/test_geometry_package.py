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
            self.assertEqual(package.read_chunk("administrative_fill", "A"), self.document["regions"][0])
            self.assertEqual(package.read_chunk("administrative_fill", "B"), self.document["regions"][1])
            shared_rows = [package.read_chunk(row["layer_id"], row["chunk_id"], row["lod"])
                           for row in manifest["chunks"] if row["layer_id"] == "shared_boundaries"]
            matches = [edge for shared in shared_rows for edge in shared["edges"]
                       if len(edge["references"]) == 2]
            self.assertEqual(len(matches), 1)
            self.assertEqual({row["direction"] for row in matches[0]["references"]}, {-1, 1})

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
        self.assertTrue(any(reference["ring_kind"] == "hole"
                            for edge in result["edges"] for reference in edge["references"]))

    def test_unknown_lod_is_a_clear_missing_chunk_error(self):
        self.build()
        with GeometryPackage(self.manifest) as package:
            with self.assertRaisesRegex(ValueError, "Missing or ambiguous"):
                package.read_chunk("administrative_fill", "A", lod=1)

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
            value, actual_lod = package.read_chunk_or_lower_lod("hydrography", "hydrography", 1)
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
                package.read_chunk("administrative_fill", "A")

    def test_unknown_manifest_version_is_rejected(self):
        self.build()
        data = json.loads(self.manifest.read_text(encoding="utf-8"))
        data["schema_version"] = 2
        self.manifest.write_text(json.dumps(data), encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Unsupported geometry package manifest version"):
            GeometryPackage(self.manifest)

    def test_chunk_extent_and_duplicate_ids_are_validated(self):
        self.document["regions"][1]["region_id"] = "A"
        with self.assertRaisesRegex(ValueError, "Duplicate geometry chunk"):
            self.build()


if __name__ == "__main__":
    unittest.main()
