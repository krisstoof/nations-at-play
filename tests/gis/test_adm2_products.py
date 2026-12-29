"""Synthetic coverage and product tests; no production geometry is changed."""
import json
import os
from pathlib import Path
import unittest

import shapely as sh

from tools.gis.adm2_products import (
    _coverage_for_lod, _shared_internal_borders, _simplify_shared_border_network, build,
)
from tools.gis.prg_source import read_terc_archive


class Adm2ProductTests(unittest.TestCase):
    def setUp(self):
        self.left = sh.box(0, 0, 1, 1)
        self.right = sh.box(1, 0, 2, 1)
        self.parent = sh.box(0, 0, 2, 1)
        self.units = {
            "PL-ADM2-0101": ({"parent_id": "PL-ADM1-01", "source_code": "0101",
                              "name": "A", "country_id": "PL",
                              "administrative_unit_type": "land_county"}, self.left),
            "PL-ADM2-0102": ({"parent_id": "PL-ADM1-01", "source_code": "0102",
                              "name": "B", "country_id": "PL",
                              "administrative_unit_type": "city_with_county_rights"}, self.right),
        }

    def test_shared_border_is_emitted_once_and_exteriors_are_excluded(self):
        line = _shared_internal_borders((key, self.units[key][1]) for key in sorted(self.units))
        self.assertAlmostEqual(line.length, 1.0)
        self.assertEqual(len(sh.get_parts(line)), 1)

    def test_coverage_simplification_keeps_units_and_valid_adjacency(self):
        simplified, valid, errors = _coverage_for_lod(
            {"PL-ADM1-01": {key: value[1] for key, value in self.units.items()}}, 200.0)
        self.assertEqual(valid, 1)
        self.assertFalse(errors)
        self.assertEqual(set(simplified), set(self.units))
        self.assertTrue(sh.coverage_is_valid(list(simplified.values())))
        self.assertTrue(sh.coverage_union_all(list(simplified.values())).equals(self.parent))

    def test_shared_border_line_simplification_is_topology_safe_and_within_tolerance(self):
        source = sh.LineString([(0, 0), (1, 0.1), (2, 0), (3, 0.1), (4, 0)])
        left, right = sh.box(-1, -1, 2, 1), sh.box(2, -1, 5, 1)
        parent = left.union(right)
        simplified, valid, error, deviation, outside_parent, outside_coverage, _effective = \
            _simplify_shared_border_network(source, [left, right], parent, parent, 0.2)
        self.assertTrue(valid)
        self.assertFalse(error)
        self.assertTrue(simplified.is_valid)
        self.assertLess(sh.get_num_coordinates(simplified), sh.get_num_coordinates(source))
        self.assertLessEqual(deviation, 0.2)
        self.assertEqual(outside_parent, 0.0)
        self.assertEqual(outside_coverage, 0.0)

    def test_invalid_source_coverage_falls_back_without_repair(self):
        gap = sh.box(1.01, 0, 2, 1)
        source = {"a": self.left, "b": gap}
        simplified, valid, errors = _coverage_for_lod({"parent": source}, 200.0)
        self.assertEqual(valid, 0)
        self.assertTrue(errors)
        self.assertTrue(simplified["b"].equals_exact(gap, 0))
        source_line = _shared_internal_borders(source.items())
        lines, source_is_valid, error, _deviation, outside_parent, outside_coverage, _effective = \
            _simplify_shared_border_network(source_line, list(source.values()), gap, gap, 200.0)
        self.assertFalse(source_is_valid)
        self.assertIn("source coverage invalid", error)
        self.assertEqual(outside_parent, 0.0)
        self.assertEqual(outside_coverage, 0.0)
        self.assertTrue(lines.is_empty)

    def test_concave_shared_border_simplification_stays_inside_parent_and_coverage(self):
        shared = [(0, 500), (500, 530), (1000, 500)]
        county_a = sh.Polygon(shared + [(1000, 1000), (0, 1000)])
        county_b = sh.Polygon(shared + [(1000, 0), (600, 0), (500, 520), (400, 0), (0, 0)])
        parent = county_a.union(county_b)
        source_coverage = sh.union_all([county_a, county_b])
        source_line = _shared_internal_borders([("a", county_a), ("b", county_b)])
        naive = source_line.simplify(200.0, preserve_topology=True)
        self.assertAlmostEqual(naive.difference(parent).length, 7.6923, places=3)

        for tolerance in (200.0, 35.0):
            simplified, valid, _error, deviation, outside_parent, outside_coverage, effective = \
                _simplify_shared_border_network(source_line, [county_a, county_b], parent,
                    source_coverage, tolerance)
            self.assertTrue(valid)
            self.assertLessEqual(deviation, tolerance + 0.001)
            self.assertLessEqual(outside_parent, 1e-6)
            self.assertLessEqual(outside_coverage, 1e-6)
            self.assertLessEqual(simplified.difference(parent).length, 1e-6)
            self.assertLessEqual(simplified.difference(source_coverage).length, 1e-6)
            self.assertLessEqual(effective, tolerance)

    def test_simplification_respects_holes_and_disconnected_enclaves(self):
        county_with_hole = sh.Polygon([(0, 0), (5, 0), (5, 10), (0, 10), (0, 0)],
                                      holes=[[(1, 3), (3, 3), (3, 7), (1, 7), (1, 3)]])
        neighbor = sh.box(5, 0, 10, 10)
        enclave = sh.box(20, 2, 21, 3)
        source = [("a", county_with_hole), ("b", neighbor), ("island", enclave)]
        coverage = sh.union_all([geometry for _key, geometry in source])
        parent = coverage
        lines = _shared_internal_borders(source)
        self.assertEqual(len(sh.get_parts(parent)), 2)
        self.assertEqual(len(county_with_hole.interiors), 1)
        simplified, valid, error, _deviation, outside_parent, outside_coverage, _effective = \
            _simplify_shared_border_network(lines, [geometry for _key, geometry in source],
                parent, coverage, 35.0)
        self.assertTrue(valid)
        self.assertFalse(error)
        self.assertEqual(outside_parent, 0.0)
        self.assertEqual(outside_coverage, 0.0)

    def test_build_writes_two_lod_products_on_common_map_origin(self):
        metadata = {"schema_version": 1, "dataset_id": "synthetic", "source_crs": "EPSG:4258",
                    "source_archive_sha256": "a" * 64, "administrative_reference_date": "2025-01-01",
                    "geometry_snapshot_date": None}
        projected = {key: (properties, geometry) for key, (properties, geometry) in self.units.items()}
        catalog, products, report = build(metadata, projected, {"PL-ADM1-01": self.parent},
                                          "b" * 64, 0.0, 1.0, 1.0, [0, 0, 2, 1], "c" * 64,
                                          "d" * 64)
        self.assertEqual(catalog["map_bounds"], [0, 0, 2, 1])
        self.assertEqual(set(products), {"adm2_borders_lod1.json", "adm2_borders_lod2.json"})
        for name, product in products.items():
            self.assertEqual(product["adm2_catalog_sha256"], "c" * 64)
            self.assertEqual(product["source_geometry_sha256"], "d" * 64)
            self.assertEqual(product["origin_northing_m"], 1.0)
            self.assertEqual(len(product["vertices"]), 4)
            self.assertEqual(report["lod"][str(product["lod"])]["internal_border_segment_count"], 1)

    @unittest.skipUnless(os.getenv("TERC_ARCHIVE"), "set TERC_ARCHIVE for official TERC check")
    def test_official_terc_2025_classifies_all_counties(self):
        manifest = {
            "reference_date": "2025-01-01",
            "terc": {
                "file": "TERC_Urzedowy_2025-01-01.csv",
                "archive_sha256": "a09fe2ffcf31824e9d3831d7dcdfd2d214302e39602ed5583a329cd67a2fc182",
            },
        }
        rows = read_terc_archive(Path(os.environ["TERC_ARCHIVE"]), manifest)
        self.assertEqual(len(rows), 380)
        self.assertEqual(sum(row["unit_type"] == "land_county" for row in rows.values()), 314)
        self.assertEqual(sum(row["unit_type"] == "city_with_county_rights" for row in rows.values()), 66)
        self.assertEqual(rows["1465"]["unit_type"], "city_with_county_rights")
        self.assertEqual(rows["1465"]["name"], "Warszawa")

    @unittest.skipUnless(os.getenv("PRG_ADM2_GENERATED"), "set PRG_ADM2_GENERATED for offline county LOD checks")
    def test_real_lod_metrics_respect_tolerance_and_reduce_vertices(self):
        report_path = Path(os.environ["PRG_ADM2_GENERATED"]) / "import_report.json"
        report = json.loads(report_path.read_text(encoding="utf-8"))
        self.assertEqual(report["adm2"]["county_count"], 380)
        for stats in report["adm2"]["lod"].values():
            self.assertEqual(stats["valid_source_coverages"], 16)
            self.assertFalse(stats["topology_errors"])
            self.assertLess(stats["output_boundary_vertices"], stats["input_boundary_vertices"])
            self.assertLessEqual(stats["maximum_boundary_deviation_m"], stats["tolerance_m"] + 0.001)


if __name__ == "__main__":
    unittest.main()
