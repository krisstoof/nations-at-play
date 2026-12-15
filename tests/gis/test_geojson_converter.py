"""Synthetic fixtures only. Coordinates represent no administrative units."""
import json
import unittest

import shapely as sh

from tools.gis.geojson_converter import (
    PROJECTED, feature, game_map, project_collection, reconstruct, transform,
)
from tools.gis.geometry_validation import compare, coverage, validate

SQUARE = sh.box(18, 50, 19, 51)
ISLAND = sh.box(20, 52, 21, 53)
HOLED = sh.Polygon(SQUARE.exterior, [sh.box(18.2, 50.2, 18.4, 50.4).exterior])
HEADER = dict(schema_version=1, dataset_id="synthetic", source_crs="EPSG:4258",
              source_archive_sha256="a"*64, administrative_reference_date="2025-01-01",
              geometry_snapshot_date=None)


def convert(geometries):
    collection = dict(type="FeatureCollection", features=[
        feature({"region_id": key}, g, "EPSG:4258") for key, g in geometries.items()])
    projected = project_collection(json.loads(json.dumps(collection)))
    result = json.loads(json.dumps(game_map(projected, HEADER)))
    restored = reconstruct(result)
    for key in projected:
        assert projected[key].equals_exact(restored[key], 1e-7)
    return result


class GeometryTests(unittest.TestCase):
    def test_map_header(self):
        data = convert({"A": SQUARE})
        self.assertEqual({k: data[k] for k in HEADER}, HEADER)
        for field in HEADER:
            with self.subTest(field=field), self.assertRaises(ValueError):
                game_map({"A": SQUARE}, {k: v for k, v in HEADER.items() if k != field})
        for invalid in (42, "a"*63, "g"*64):
            with self.assertRaises(ValueError):
                game_map({"A": SQUARE}, dict(HEADER, source_archive_sha256=invalid))

    def parts(self, geometry):
        return convert({"A": geometry})["regions"][0]["polygons"]

    def test_polygon(self):
        ring = self.parts(SQUARE)[0]["exterior"]
        self.assertEqual(ring[0], ring[-1])
        self.assertEqual(len(ring), 5)

    def test_multi(self):
        self.assertEqual(len(self.parts(sh.MultiPolygon([SQUARE, ISLAND]))), 2)

    def test_hole(self):
        self.assertEqual(len(self.parts(HOLED)[0]["holes"]), 1)

    def test_hole_association(self):
        parts = self.parts(sh.MultiPolygon([HOLED, ISLAND]))
        self.assertEqual([len(p["holes"]) for p in parts], [1, 0])

    def test_disconnected(self):
        parts = self.parts(sh.MultiPolygon([SQUARE, ISLAND]))
        self.assertTrue(sh.Polygon(parts[0]["exterior"]).disjoint(sh.Polygon(parts[1]["exterior"])))

    def test_empty(self):
        for g in (None, sh.Polygon()):
            with self.assertRaises(ValueError):
                validate("test", g)

    def test_self_intersection(self):
        with self.assertRaisesRegex(ValueError, "test: Self-intersection"):
            validate("test", sh.Polygon([(0, 0), (1, 1), (0, 1), (1, 0)]))

    def test_unsupported(self):
        with self.assertRaises(ValueError):
            validate("test", sh.Point(0, 1))

    def test_nonfinite(self):
        with self.assertRaisesRegex(ValueError, "non-finite"):
            validate("test", sh.Polygon([(0, 0), (float("inf"), 1), (1, 0)]))

    def test_lon_lat(self):
        item = feature({"region_id": "test"}, HOLED, "EPSG:4258")
        g = sh.geometry.shape(item["geometry"])
        self.assertEqual(g.bounds, (18, 50, 19, 51))
        self.assertTrue(g.exterior.is_ccw)
        self.assertFalse(g.interiors[0].is_ccw)

    def test_projection_origin(self):
        # EPSG:2180 natural origin: central meridian, equator, false offsets.
        point = transform(sh.Point(19, 0), "EPSG:4326", PROJECTED)
        self.assertAlmostEqual(point.x, 500000, places=5)
        self.assertAlmostEqual(point.y, -5300000, places=5)

    def test_shared_scale(self):
        data = game_map({"a": sh.box(5, 0, 1005, 1000), "b": sh.box(1005, 0, 3005, 1000)}, HEADER)
        self.assertEqual(data["regions"][1]["bbox"], (1, 0, 3, 1))
        self.assertEqual(data["map_bounds"], [0, 0, 3, 1])

    def test_north(self):
        a, b = convert({"a": SQUARE, "b": ISLAND})["regions"]
        self.assertLess(b["bbox"][3], a["bbox"][1])

    def test_shared_edge(self):
        data = convert({"a": SQUARE, "b": sh.box(19, 50, 20, 51)})
        regions = reconstruct(data)
        metrics = coverage(sh.union_all(list(regions.values())), regions)
        self.assertGreater(metrics["shared_edges_m"]["a/b"], 0)
        self.assertFalse(metrics["overlaps_m2"])
        self.assertTrue(metrics["edge_matched"])

    def test_overlap(self):
        other = sh.box(18.5, 50, 20, 51)
        self.assertEqual(coverage(SQUARE, {"a": SQUARE, "b": other})["overlaps_m2"]["a/b"], 0.5)

    def test_uncovered(self):
        self.assertEqual(coverage(sh.box(18, 50, 20, 51), {"a": SQUARE})["uncovered_m2"], 1)

    def test_new_gap_fails(self):
        before = {"a": SQUARE}
        after = {"a": sh.box(18, 50, 18.99, 51)}
        with self.assertRaises(ValueError):
            compare(before, after, coverage(SQUARE, before), coverage(SQUARE, after))
