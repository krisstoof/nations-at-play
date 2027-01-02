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
        land = sh.transform(box(-0.2, -0.2, 0.2, 0.2), to_map, interleaved=False)
        source_water = box(-0.1, -0.1, 0.1, 0.1)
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

    def test_vistula_mouth_drops_small_water_bodies_but_keeps_coast_and_spit_canal(self):
        source_crs = CRS.from_epsg(4326)
        to_map = Transformer.from_crs(source_crs, "EPSG:3035", always_xy=True).transform
        clip = sh.transform(box(18.8, 54.3, 19.45, 54.5), to_map, interleaved=False)
        small_pond = box(18.955, 54.395, 18.957, 54.397)
        estuary_water = box(18.91, 54.37, 18.95, 54.41)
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
        grouped_estuary = sh.MultiPolygon([small_pond, estuary_water])
        table = pa.Table.from_arrays([
            pa.array(["2201", "2201"], type=pa.string()),
            pa.array([sh.to_wkb(grouped_estuary), sh.to_wkb(spit_canal)], type=pa.binary()),
        ], schema=schema)

        with tempfile.TemporaryDirectory() as temporary_directory:
            path = Path(temporary_directory) / "water.parquet"
            pq.write_table(table, path)
            water, provenance = read_surface_water(path, clip, "EPSG:3035", ("22",))

        to_map_geom = lambda geometry: sh.transform(geometry, to_map, interleaved=False)
        pond_center = to_map_geom(small_pond.representative_point())
        estuary_center = to_map_geom(estuary_water.representative_point())
        canal_center = to_map_geom(spit_canal.representative_point())
        self.assertFalse(water.intersects(pond_center))
        self.assertTrue(water.covers(estuary_center))
        self.assertTrue(water.covers(canal_center))
        self.assertEqual(provenance["vistula_mouth_suppressed_components"], 1)


if __name__ == "__main__":
    unittest.main()
