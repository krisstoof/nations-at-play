import hashlib
import json
from pathlib import Path
import struct
import unittest


ROOT = Path(__file__).resolve().parents[2]
RELIEF = ROOT / "data/relief"


class TerrainReliefProductsTest(unittest.TestCase):
    def test_committed_levels_match_georeferenced_index(self):
        manifest = json.loads((RELIEF / "index.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest["schema_version"], 1)
        self.assertEqual(manifest["projected_crs"], "EPSG:3035")
        self.assertEqual([level["spacing_m"] for level in manifest["levels"]], [4000, 1000, 500])
        for level in manifest["levels"]:
            with self.subTest(level=level["spacing_m"]):
                spacing = level["spacing_m"]
                left, bottom, right, top = level["bounds_epsg3035_m"]
                self.assertEqual([value % spacing for value in (left, bottom, right, top)], [0] * 4)
                expected_size = ((right - left) // spacing, (top - bottom) // spacing)
                payload = (RELIEF / level["file"]).read_bytes()
                self.assertEqual(hashlib.sha256(payload).hexdigest(), level["sha256"])
                self.assertEqual(len(payload), level["png_bytes"])
                self.assertEqual(payload[:8], b"\x89PNG\r\n\x1a\n")
                self.assertEqual(struct.unpack_from(">IIBB", payload, 16), (*expected_size, 8, 2))
                self.assertEqual((level["width"], level["height"]), expected_size)

    def test_detail_grids_share_bounds_and_tile_comparison(self):
        _, medium, fine = json.loads((RELIEF / "index.json").read_text(encoding="utf-8"))["levels"]
        self.assertEqual(medium["bounds_epsg3035_m"], fine["bounds_epsg3035_m"])
        self.assertEqual(fine["width"], medium["width"] * 2)
        self.assertEqual(fine["height"], medium["height"] * 2)
        for level in (medium, fine):
            tile = level["tile_comparison"]
            self.assertEqual(tile["size_px"], 256)
            self.assertEqual(tile["gutter_px"], 1)
            self.assertGreater(tile["count"], 0)
            self.assertLessEqual(tile["max_png_bytes"], tile["total_png_bytes"])
