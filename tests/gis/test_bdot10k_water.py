import hashlib
import json
from io import BytesIO
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch
from urllib.error import URLError

import pyarrow as pa
import pyarrow.parquet as pq
import shapely as sh
from pyproj import CRS, Transformer
from shapely.geometry import box

from tools.gis.build_europe_game_map import read_surface_water
from tools.gis.export_bdot10k_lakes_subset import verify_subset as verify_mazury_lake_subset
from tools.gis.import_bdot10k_water import download, verify_coastal_subset


class Bdot10kWaterTests(unittest.TestCase):
    def test_bundled_coastal_subset_matches_its_manifest(self):
        root = Path(__file__).resolve().parents[2]
        manifest_path = root / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        result = verify_coastal_subset(root / manifest["coastal_subset"]["path"], manifest)

        self.assertEqual(result["feature_count"], manifest["coastal_subset"]["feature_count"])
        self.assertEqual(result["sha256"], manifest["coastal_subset"]["sha256"])

    def test_bundled_named_mazury_lakes_match_the_pinned_bdot10k_source(self):
        root = Path(__file__).resolve().parents[2]
        manifest_path = root / "data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json"
        manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        result = verify_mazury_lake_subset(root / manifest["mazury_lake_subset"]["path"], manifest)
        self.assertEqual(result["feature_count"], manifest["mazury_lake_subset"]["feature_count"])
        self.assertEqual(result["sha256"], manifest["mazury_lake_subset"]["sha256"])

    def test_download_retries_temporary_connection_failure_and_verifies_hash(self):
        payload = b"verified BDOT10k test payload"
        response = BytesIO(payload)
        response.status = 200
        with tempfile.TemporaryDirectory() as temporary_directory:
            output = Path(temporary_directory) / "water.parquet"
            with patch("tools.gis.import_bdot10k_water.urllib.request.urlopen",
                       side_effect=[URLError("temporary timeout"), response]) as urlopen, \
                    patch("tools.gis.import_bdot10k_water.time.sleep") as sleep:
                actual = download("https://example.test/water.parquet", output,
                                  hashlib.sha256(payload).hexdigest())
            output_bytes = output.read_bytes()

        self.assertEqual(actual, hashlib.sha256(payload).hexdigest())
        self.assertEqual(urlopen.call_count, 2)
        sleep.assert_called_once_with(1)
        self.assertEqual(output_bytes, payload)

    def test_geoparquet_water_is_reprojected_and_clipped_to_polish_land_extent(self):
        source_crs = CRS.from_epsg(4326)
        to_map = Transformer.from_crs(source_crs, "EPSG:3035", always_xy=True).transform
        land_geographic = box(18.5, 54.55, 18.75, 54.75)
        land = sh.transform(land_geographic, to_map, interleaved=False)
        source_water = box(18.55, 54.58, 18.70, 54.72)
        outside_water = box(10, 10, 11, 11)
        metadata = {
            "version": "1.0.0",
            "primary_column": "geometry",
            "columns": {
                "geometry": {
                    "encoding": "WKB",
                    "geometry_types": ["Polygon"],
                    "crs": source_crs.to_json(),
                }
            },
        }
        schema = pa.schema([pa.field("TERYT", pa.string()), pa.field("geometry", pa.binary())],
                           metadata={b"geo": json.dumps(metadata).encode("utf-8")})
        table = pa.Table.from_arrays([
            pa.array(["2201", "0403"], type=pa.string()),
            pa.array([sh.to_wkb(source_water), sh.to_wkb(outside_water)], type=pa.binary()),
        ], schema=schema)

        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / "water.parquet"
            pq.write_table(table, path)
            water, provenance = read_surface_water(path, land, "EPSG:3035", ("22",))

        expected = sh.transform(source_water, to_map, interleaved=False).intersection(land)
        self.assertAlmostEqual(water.symmetric_difference(expected).area, 0, delta=1e-3)
        self.assertEqual(provenance["source_crs"], "EPSG:4326")
        self.assertEqual(provenance["source_features_in_clip_extent"], 1)

    def test_coastal_mask_keeps_named_seas_and_omits_inland_lakes_and_canals(self):
        source_crs = CRS.from_epsg(4326)
        to_map = Transformer.from_crs(source_crs, "EPSG:3035", always_xy=True).transform
        clip = sh.transform(box(18.4, 54.2, 19.8, 54.8), to_map, interleaved=False)
        puck_bay = box(18.55, 54.58, 18.70, 54.72)
        gulf_and_estuary = box(18.82, 54.35, 19.10, 54.62)
        lagoon_west = box(19.45, 54.30, 19.52, 54.34)
        lagoon_east = box(19.60, 54.34, 19.67, 54.38)
        inland_lake = box(19.05, 54.16, 19.15, 54.24)
        inland_pond = box(19.20, 54.22, 19.204, 54.224)
        spit_canal = box(19.309, 54.356, 19.313, 54.358)
        metadata = {
            "version": "1.0.0",
            "primary_column": "geometry",
            "columns": {"geometry": {
                "encoding": "WKB", "geometry_types": ["Polygon"],
                "crs": source_crs.to_json(),
            }},
        }
        schema = pa.schema([pa.field("TERYT", pa.string()), pa.field("geometry", pa.binary())],
                           metadata={b"geo": json.dumps(metadata).encode("utf-8")})
        grouped_inland_water = sh.MultiPolygon([inland_lake, inland_pond])
        coastal_water = [puck_bay, gulf_and_estuary, lagoon_west, lagoon_east]
        table = pa.Table.from_arrays([
            pa.array(["2201"] * 6, type=pa.string()),
            pa.array([sh.to_wkb(geometry) for geometry in
                      [*coastal_water, grouped_inland_water, spit_canal]], type=pa.binary()),
        ], schema=schema)

        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / "water.parquet"
            pq.write_table(table, path)
            water, provenance = read_surface_water(path, clip, "EPSG:3035", ("22",))

        def projected_point(longitude, latitude):
            return sh.transform(sh.Point(longitude, latitude), to_map, interleaved=False)

        for label, coordinates in {
                "Puck Bay": (18.62, 54.65), "Gdańsk Bay": (18.90, 54.55),
                "Vistula mouth": (18.95, 54.40), "Vistula Lagoon west": (19.4833, 54.3167),
                "Vistula Lagoon east": (19.63, 54.36)}.items():
            self.assertTrue(water.covers(projected_point(*coordinates)), label)
        for label, geometry in {"large inland lake": inland_lake, "pond": inland_pond,
                                "Spit canal": spit_canal}.items():
            point = projected_point(*geometry.representative_point().coords[0])
            self.assertFalse(water.covers(point), label)
        self.assertEqual(provenance["retained_water_components"], 4)
        self.assertEqual(provenance["omitted_unselected_water_components"], 3)


if __name__ == "__main__":
    unittest.main()
