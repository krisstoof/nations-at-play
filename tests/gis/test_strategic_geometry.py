import unittest

import shapely as sh
from shapely.geometry import MultiPolygon, Point, Polygon, box

from tools.gis.strategic_geometry import simplify_internal_edges


class StrategicGeometryTests(unittest.TestCase):
    def test_shared_edge_preserves_both_sides_and_full_country_coverage(self):
        border = [(500, 0), (506, 200), (494, 400), (506, 600), (494, 800), (500, 1000)]
        inland_hole = box(100, 100, 200, 200)
        enclave = box(300, 300, 340, 340)
        left_main = Polygon([(0, 0), *border, (0, 1000)],
                            [inland_hole.exterior.coords, enclave.exterior.coords])
        left = MultiPolygon([left_main, box(-100, 10, -75, 35)])
        right = Polygon([border[0], (1000, 0), (1000, 1000), *reversed(border[1:])])
        original = {"L": left, "R": right, "E": enclave}

        reduced, report = simplify_internal_edges(original, 80)
        repeat, _ = simplify_internal_edges(dict(reversed(list(original.items()))), 80)
        self.assertEqual(sh.to_wkb(list(reduced.values())).tolist(),
                         sh.to_wkb(list(repeat.values())).tolist())
        self.assertLess(report["vertices_after"], report["vertices_before"])
        self.assertEqual(report["symmetric_difference_m2"], 0)
        self.assertAlmostEqual(report["sum_m2"], sh.union_all(list(original.values())).area)
        self.assertEqual(reduced["L"].intersection(reduced["R"]).area, 0)
        common = reduced["L"].boundary.intersection(reduced["R"].boundary)
        self.assertEqual(common.length, 1000)
        for region_id, point in [("L", Point(490, 500)), ("R", Point(510, 500)),
                                 ("E", reduced["E"].representative_point()), ("L", Point(-90, 20))]:
            self.assertEqual([key for key, polygon in reduced.items() if polygon.covers(point)],
                             [region_id])
        self.assertEqual([key for key, polygon in reduced.items() if polygon.covers(Point(500, 500))],
                         ["L", "R"])
        self.assertFalse(any(polygon.covers(Point(150, 150)) for polygon in reduced.values()))

    def test_source_overlap_cannot_be_published(self):
        with self.assertRaisesRegex(ValueError, "unmatched edges or overlaps"):
            simplify_internal_edges({"L": box(0, 0, 600, 500), "R": box(500, 0, 1000, 500)}, 35)
