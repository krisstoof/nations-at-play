"""Synthetic topology and precision regressions for the staged mesh product."""
import hashlib
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import numpy as np
import shapely as sh

from tools.gis import mesh_builder as mb
from tools.gis.import_prg import arguments, run, save
from tools.gis.prg_source import digest


def part(exterior, *holes):
    return {"exterior": exterior, "holes": list(holes)}


SQUARE = [(0, 0), (0, 5), (5, 5), (5, 0), (0, 0)]
HOLE = [(1, 1), (2, 1), (2, 2), (1, 2), (1, 1)]
ISLAND = [(7, 0), (7, 1), (8, 0), (7, 0)]
LEFT = [(0, 0), (5, 0), (0, 5)]
RIGHT = [(5, 0), (5, 5), (0, 5)]


def generate(*parts):
    source = {"schema_version": 1, "regions": [{"region_id": "test-X", "polygons": parts}]}
    checksum = hashlib.sha256(json.dumps(source).encode()).hexdigest()
    return mb.build_meshes(source, checksum)


def decode(mesh):
    xy = np.array(mesh["vertices"]).reshape(-1, 2)
    return xy[np.array(mesh["indices"]).reshape(-1, 3)]


class MeshTests(unittest.TestCase):
    def triangles(self, *rings):
        data, _ = generate(part(*rings))
        return decode(data["regions"][0]["components"][0])

    def test_convex(self):
        self.assertEqual(len(self.triangles(SQUARE)), 2)

    def test_concave(self):
        ring = [(0, 0), (0, 4), (2, 1), (4, 4), (4, 0), (0, 0)]
        self.assertTrue(sh.union_all(sh.polygons(self.triangles(ring))).equals(sh.Polygon(ring)))

    def test_hole(self):
        triangles = self.triangles(SQUARE, HOLE)
        self.assertEqual(sh.union_all(sh.polygons(triangles)).intersection(sh.Polygon(HOLE)).area, 0)

    def test_two_holes(self):
        _, stats = generate(part(SQUARE, HOLE, [(3, 3), (4, 3), (3, 4), (3, 3)]))
        self.assertEqual(stats["holes"], 2)

    def test_disconnected(self):
        mesh, _ = generate(part(SQUARE), part(ISLAND))
        a, b = mesh["regions"][0]["components"]
        self.assertLess(decode(a)[:, :, 0].max(), decode(b)[:, :, 0].min())

    def test_island_without_hole(self):
        mesh, _ = generate(part(SQUARE, HOLE), part(ISLAND))
        for element, expected in zip(mesh["regions"][0]["components"], [1, 0]):
            self.assertEqual(len(sh.union_all(sh.polygons(decode(element))).interiors), expected)

    def test_invalid(self):
        with self.assertRaises(ValueError):
            generate(part([(0, 0), (1, 1), (0, 1), (1, 0), (0, 0)]))

    def test_empty(self):
        with self.assertRaises(ValueError):
            generate(part([]))

    def test_repeat_close(self):
        self.assertEqual(generate(part(SQUARE + [(0, 0)]))[1]["vertices"], 4)

    def test_duplicate(self):
        self.assertEqual(generate(part(SQUARE[:2]+SQUARE[1:]))[1]["vertices"], 4)

    def test_collinear(self):
        self.assertEqual(generate(part(SQUARE[:1]+[(0, 2)]+SQUARE[1:]))[1]["validation_status"], "passed")

    def test_indices(self):
        mesh, _ = generate(part(SQUARE))
        component = mesh["regions"][0]["components"][0]
        self.assertEqual(len(component["indices"]), 6)
        self.assertEqual(set(component["indices"]), set(range(4)))

    def test_winding(self):
        self.assertTrue((mb.cross(self.triangles(SQUARE, HOLE)) > 0).all())

    def test_positive_overlap(self):
        with self.assertRaises(ValueError):
            mb.verify_coverage(sh.Polygon(SQUARE), np.array([LEFT, LEFT]))

    def test_outside_same_area(self):
        with self.assertRaises(ValueError):
            mb.verify_coverage(sh.Polygon(SQUARE), np.array([LEFT, RIGHT])+1)

    def test_filled_hole(self):
        with self.assertRaises(ValueError):
            mb.verify_coverage(sh.Polygon(SQUARE, [HOLE]), np.array([LEFT, RIGHT]))

    def test_missing_face(self):
        with self.assertRaises(ValueError):
            mb.verify_coverage(sh.Polygon(SQUARE), np.array([LEFT]))

    def test_determinism(self):
        self.assertEqual(generate(part(SQUARE))[0], generate(part(SQUARE))[0])

    def test_stable_id(self):
        self.assertEqual(generate(part(SQUARE))[0]["regions"][0]["region_id"], "test-X")

    def test_binding(self):
        a, _ = generate(part(SQUARE))
        b, _ = generate(part(ISLAND))
        self.assertNotEqual(a["source_geometry_sha256"], b["source_geometry_sha256"])

    def test_precision(self):
        tiny = [(600, 0), (600.000001, 0), (600, 1), (600, 0)]
        mesh, stats = generate(part(tiny))
        self.assertGreater(stats["collapsed_global_vertices"], 0)
        self.assertNotEqual(mesh["regions"][0]["components"][0]["batches"][0]["origin"], [0, 0])
        self.assertLess(stats["max_displacement_m"], 0.05)

    def test_sub_resolution_face_is_removed_within_coverage_budget(self):
        points = np.array([
            [0.0, 0.0], [1.0, 0.0], [1.0, 1.0], [0.0, 1.0],
            [2.0, 0.0], [2.000000000001, 0.0], [2.0, 0.000000000001],
        ])
        packed_indices, _batches, _error, _unsafe, _collapsed = mb.pack_batches(
            points, np.array([[0, 1, 2], [0, 2, 3], [4, 5, 6]], dtype=np.int64))
        self.assertEqual(packed_indices.size, 6)

    def test_sub_resolution_bridge_can_split_component_within_coverage_budget(self):
        half_width = 5e-12
        dumbbell = [
            (0, 0), (0, 1), (1, 1), (1, 0.5 + half_width),
            (2, 0.5 + half_width), (2, 1), (3, 1), (3, 0),
            (2, 0), (2, 0.5 - half_width), (1, 0.5 - half_width),
            (1, 0), (0, 0),
        ]
        data, stats = generate(part(dumbbell))
        faces = decode(data["regions"][0]["components"][0])
        union = sh.union_all(sh.polygons(faces))
        self.assertEqual(union.geom_type, "MultiPolygon")
        self.assertLess(stats["max_deviation_m2"], 0.1)

    def test_failed_mesh_preserves_previous(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "dataset"
            path.mkdir()
            existing = path / "map_geometry.json"
            save(existing, {"old": True})
            with patch("tools.gis.import_prg.acquire"), patch("tools.gis.import_prg.build",
                    side_effect=lambda *args: generate(part([]))):
                with self.assertRaises(ValueError):
                    run(arguments(["--download", "--output-dir", str(path)]))
            self.assertEqual(json.loads(existing.read_bytes()), {"old": True})

    @unittest.skipUnless(os.getenv("PRG_GENERATED"), "set PRG_GENERATED for staged output checks")
    def test_real(self):
        path = Path(os.environ["PRG_GENERATED"])
        data = json.loads((path / "map_meshes.json").read_bytes())
        geo = json.loads((path / "map_geometry.json").read_bytes())
        self.assertEqual(data["source_geometry_sha256"], digest(path / "map_geometry.json"))
        self.assertEqual(len(data["regions"]), 16)
        parts = holes = 0
        for row, region in zip(data["regions"], geo["regions"], strict=True):
            self.assertEqual(row["region_id"], region["region_id"])
            for mesh, raw in zip(row["components"], region["polygons"], strict=True):
                parts += 1
                holes += len(raw["holes"])
                self.assertGreaterEqual(min(mesh["indices"]), 0)
                polygon = sh.Polygon(raw["exterior"], raw["holes"])
                self.assertLessEqual(mb.verify_coverage(polygon, decode(mesh)), mb.AREA_EPS)
        self.assertEqual((parts, holes), (18, 2))
