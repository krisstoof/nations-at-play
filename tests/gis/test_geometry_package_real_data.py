import json
from pathlib import Path
import tempfile
import unittest

from pyproj import Transformer
from shapely.geometry import Point, Polygon
from shapely.validation import explain_validity

from tools.gis.geometry_package import GeometryPackage, build_package


ROOT = Path(__file__).resolve().parents[2]
COMPOSITE = ROOT / "data/generated/europe-game-5.1.1-prg-2025"
PRODUCTS = (
    "map_geometry.json", "map_meshes.json", "map_context_meshes.json",
    "map_polish_outlines.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json",
)


class RealEuropeGeometryPackageTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        missing = [name for name in ("map_geometry.json", "adm2_region_catalog.json", *PRODUCTS[1:])
                   if not (COMPOSITE / name).is_file()]
        if missing:
            raise unittest.SkipTest("generated Europe composite unavailable: " + ", ".join(missing))
        cls.documents = {name: json.loads((COMPOSITE / name).read_text(encoding="utf-8"))
                         for name in PRODUCTS}
        cls.geometry = cls.documents["map_geometry.json"]
        if (COMPOSITE / "geometry.bin").is_file() and (COMPOSITE / "geometry-manifest.json").is_file():
            cls.package_path = COMPOSITE / "geometry.bin"
            cls.manifest_path = COMPOSITE / "geometry-manifest.json"
            cls.manifest = json.loads(cls.manifest_path.read_text(encoding="utf-8"))
        else:
            cls.temp = tempfile.TemporaryDirectory()
            temp_path = Path(cls.temp.name)
            cls.package_path = temp_path / "geometry.bin"
            cls.manifest_path = temp_path / "geometry-manifest.json"
            cls.manifest = build_package(
                cls.documents, cls.package_path, cls.manifest_path,
                projected_crs=cls.geometry["projected_crs"],
                origin_easting_m=cls.geometry["origin_easting_m"],
                origin_northing_m=cls.geometry["origin_northing_m"],
                meters_per_map_unit=cls.geometry["meters_per_map_unit"])

    @classmethod
    def tearDownClass(cls):
        if hasattr(cls, "temp"):
            cls.temp.cleanup()

    def test_real_map_ids_holes_islands_coast_and_all_adm2_lods(self):
        geometry = self.geometry
        summary = self.manifest["shared_edge_summary"]
        edge_index = {}
        edge_usage = {}
        regions = {}
        region_chunks = [row for row in self.manifest["chunks"]
                         if row["source_product"] == "map_geometry.json"
                         and row["layer_id"] == "administrative_fill"]
        self.assertEqual(len({row["chunk_id"] for row in self.manifest["chunks"]}),
                         len(self.manifest["chunks"]), "fragment IDs are global and collision-free")
        with GeometryPackage(self.manifest_path) as package:
            for record in self.manifest["chunks"]:
                if record["source_product"] == "map_geometry.json" \
                        and record["layer_id"] == "shared_boundaries":
                    payload = package.read_chunk("map_geometry.json", record["layer_id"],
                                                 record["chunk_id"], record["lod"])
                    for edge in payload["edges"]:
                        edge_index[edge["edge_id"]] = (tuple(edge["start"]), tuple(edge["end"]))
            for record in region_chunks:
                compact = package.read_chunk("map_geometry.json", record["layer_id"],
                                             record["chunk_id"], record["lod"])
                expanded = []
                for polygon_index, polygon in enumerate(compact["polygons"]):
                    rings = []
                    for references in polygon["edge_rings"]:
                        points = []
                        for edge_id, direction in references:
                            start, end = edge_index[edge_id]
                            edge_usage[edge_id] = edge_usage.get(edge_id, 0) + 1
                            if direction != 1:
                                start, end = end, start
                            first = [float(axis) for axis in start]
                            second = [float(axis) for axis in end]
                            if not points:
                                points.append(first)
                            else:
                                self.assertEqual(points[-1], first, "edge references stay continuous")
                            points.append(second)
                        self.assertEqual(points[0], points[-1], "each decoded ring closes")
                        rings.append(points)
                    shape = Polygon(rings[0], rings[1:])
                    self.assertTrue(shape.is_valid,
                                    f"decoded topology {compact['region_id']} polygon {polygon_index}: "
                                    + explain_validity(shape))
                    expanded.append(shape)
                regions[compact["region_id"]] = expanded

            source_regions = {row["region_id"]: [
                Polygon(part["exterior"], part["holes"]) for part in row["polygons"]]
                for row in geometry["regions"]}
            self.assertEqual(set(regions), set(source_regions))
            self.assertTrue(all(len(regions[key]) == len(source_regions[key]) for key in regions),
                            "all islands and multipart components survive reconstruction")
            hole_count = sum(len(part.interiors) for shapes in regions.values() for part in shapes)
            self.assertEqual(hole_count, 901)
            for shapes in regions.values():
                for part in shapes:
                    for interior in part.interiors:
                        point = Polygon(interior).representative_point()
                        self.assertFalse(part.contains(point), "hole interiors remain outside their region")

            transform = Transformer.from_crs("EPSG:4326", geometry["projected_crs"],
                                             always_xy=True).transform
            samples = {
                "Hel tip": (18.801, 54.608, "PL-ADM1-22"),
                "Western Vistula Spit": (19.233, 54.35, "PL-ADM1-22"),
                "Eastern Vistula Spit": (19.58, 54.43, "PL-ADM1-22"),
                "Frombork": (19.68, 54.358, "PL-ADM1-28"),
                "Bornholm island": (14.9, 55.1, "ADM0-DK"),
                "Gotland island": (18.3, 57.5, "ADM0-SE"),
                "Vistula Lagoon": (19.4833, 54.3167, ""),
            }
            for label, (longitude, latitude, expected) in samples.items():
                easting, northing = transform(longitude, latitude)
                point = Point((easting - geometry["origin_easting_m"]) / 1000,
                              (geometry["origin_northing_m"] - northing) / 1000)
                actual = [region_id for region_id, shapes in regions.items()
                          if any(shape.covers(point) for shape in shapes)]
                self.assertEqual(actual, [expected] if expected else [], label)

            adm2_catalog = json.loads((COMPOSITE / "adm2_region_catalog.json").read_text(encoding="utf-8"))
            self.assertEqual(adm2_catalog["unit_count"], 380)
            self.assertEqual(len(adm2_catalog["regions"]), 380)
            for lod in (1, 2):
                product_name = f"adm2_borders_lod{lod}.json"
                row = next(item for item in self.manifest["chunks"]
                           if item["source_product"] == product_name)
                payload = package.read_chunk(product_name, row["layer_id"], row["chunk_id"], lod)
                self.assertEqual(payload["vertices"], self.documents[product_name]["vertices"])
            self.assertTrue(all(count <= 2 for count in edge_usage.values()))
            self.assertEqual(summary["shared_edges"], sum(count == 2 for count in edge_usage.values()))
        print("Real Europe geometry package: 66 regions, 901 holes, 380 counties, Hel, Vistula Spit, Bornholm, Gotland and both ADM2 LODs PASS")
        print("Real Europe package metrics: %d chunks, %d unique edges, %d shared edges, "
              "max snap %.12g map units (%.12g m), package %d B, manifest %d B" % (
                  len(self.manifest["chunks"]), summary["unique_edges"], summary["shared_edges"],
                  summary["max_quantization_error_map_units"], summary["max_quantization_error_m"],
                  self.package_path.stat().st_size, self.manifest_path.stat().st_size))
