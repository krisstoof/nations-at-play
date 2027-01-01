from __future__ import annotations

import csv
import hashlib
import json
import tempfile
import unittest
import zipfile
from pathlib import Path

import shapefile
from pyproj import Transformer
from shapely.geometry import Point, shape

from tools.gis import import_neighbor_adm1 as importer


ROOT = Path(__file__).resolve().parents[2]
EXPECTED_COUNTS = {"AT": 9, "BY": 7, "CZ": 14, "DE": 16, "LT": 10, "RU": 85, "SK": 8, "UA": 25}
NUTS_COUNTRIES = {"CZ", "DE", "LT", "SK"}
COUNTRY_ORIGINS = {"BY": (25.0, 53.0), "CZ": (13.0, 49.0), "DE": (8.0, 50.0),
                   "LT": (24.0, 55.0), "RU": (28.0, 58.0), "SK": (17.0, 48.0),
                   "UA": (30.0, 48.0), "AT": (14.0, 47.5)}
CELL_WIDTH = 0.0001
CELL_HEIGHT = 0.0002


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def _clockwise_rectangle(west: float, south: float, east: float, north: float) -> list[tuple[float, float]]:
    return [(west, south), (west, north), (east, north), (east, south), (west, south)]


class NeighborAdm1ImportTests(unittest.TestCase):
    def setUp(self) -> None:
        self.temporary = tempfile.TemporaryDirectory(prefix="neighbor-adm1-test-")
        self.directory = Path(self.temporary.name)
        with (ROOT / "docs/data/NEIGHBOR_ADM1_REGISTRY.csv").open(encoding="utf-8", newline="") as stream:
            self.registry_rows = list(csv.DictReader(stream))
        self.registry_path = self.directory / "registry.csv"
        self.nuts_path = self.directory / "NUTS_AT_2024.csv"
        self.archive_path = self.directory / "admin1.zip"
        self.adm0_path = self.directory / "admin0.zip"
        self.manifest_path = self.directory / "admin1-manifest.json"
        self.nuts_manifest_path = self.directory / "nuts-manifest.json"
        self._write_registry(self.registry_rows)
        self._write_nuts_register()
        self._write_archive(self.archive_path, self.registry_rows)
        self._write_adm0(self.adm0_path)
        self._write_manifests()

    def tearDown(self) -> None:
        self.temporary.cleanup()

    def _write_registry(self, rows: list[dict[str, str]]) -> None:
        with self.registry_path.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=list(rows[0]))
            writer.writeheader()
            writer.writerows(rows)

    def _write_nuts_register(self) -> None:
        with self.nuts_path.open("w", encoding="utf-8", newline="") as stream:
            writer = csv.DictWriter(stream, fieldnames=["CNTR_CODE", "NUTS_ID", "NAME_LATN"])
            writer.writeheader()
            for row in self.registry_rows:
                if row["country_id"] not in NUTS_COUNTRIES:
                    continue
                writer.writerow({"CNTR_CODE": row["country_id"],
                                 "NUTS_ID": row["identity_code"],
                                 "NAME_LATN": row["local_name"]})

    def _write_archive(self, path: Path, rows: list[dict[str, str]],
                       wrong_country_code: str | None = None,
                       orphan_code: str | None = None,
                       overlap_second_de_region: bool = False) -> None:
        shp_path = self.directory / (path.stem + "-layer.shp")
        writer = shapefile.Writer(str(shp_path), shapeType=shapefile.POLYGON, encoding="utf-8")
        writer.field("iso_a2", "C", size=2)
        writer.field("adm1_code", "C", size=24)
        writer.field("iso_3166_2", "C", size=12)
        writer.field("NAME_LATN", "C", size=96)
        writer.field("name_ru", "C", size=96)
        writer.field("name_uk", "C", size=96)
        writer.field("name_local", "C", size=96)
        writer.field("name", "C", size=96)
        per_country_index = {country: 0 for country in EXPECTED_COUNTS}
        de_index = 0
        for row in rows:
            country_id = row["country_id"]
            index = per_country_index[country_id]
            per_country_index[country_id] += 1
            west, south = COUNTRY_ORIGINS[country_id]
            west += index * CELL_WIDTH
            east = west + CELL_WIDTH
            if overlap_second_de_region and country_id == "DE":
                de_index += 1
                if de_index == 2:
                    west -= CELL_WIDTH / 2
                    east -= CELL_WIDTH / 2
            writer.poly([_clockwise_rectangle(west, south, east, south + CELL_HEIGHT)])
            feature_country = country_id
            if row["ne_adm1_code"] == wrong_country_code:
                feature_country = "CZ" if country_id == "DE" else "DE"
            source_code = orphan_code if orphan_code and row["ne_adm1_code"] == "__ORPHAN__" else row["ne_adm1_code"]
            name_values = [row["source_name"] if row["local_name_field"] == field else ""
                           for field in ("NAME_LATN", "name_ru", "name_uk", "name_local", "name")]
            writer.record(feature_country, source_code, row["iso_3166_2"], *name_values)
        writer.close()
        with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            archive.write(shp_path, "ne_10m_admin_1_states_provinces.shp")
            archive.write(shp_path.with_suffix(".shx"), "ne_10m_admin_1_states_provinces.shx")
            archive.write(shp_path.with_suffix(".dbf"), "ne_10m_admin_1_states_provinces.dbf")
            archive.writestr("VERSION.txt", "Natural Earth 5.1.1\n")

    def _write_adm0(self, path: Path) -> None:
        shp_path = self.directory / (path.stem + "-layer.shp")
        writer = shapefile.Writer(str(shp_path), shapeType=shapefile.POLYGON, encoding="utf-8")
        writer.field("ISO_A2", "C", size=2)
        for country_id, count in EXPECTED_COUNTS.items():
            west, south = COUNTRY_ORIGINS[country_id]
            east = west + count * CELL_WIDTH
            north = south + CELL_HEIGHT
            ring = ([(west, south), (west, north)]
                    + [(west + index * CELL_WIDTH, north) for index in range(1, count + 1)]
                    + [(east, south)]
                    + [(west + index * CELL_WIDTH, south) for index in reversed(range(count))]
                    + [(west, south)])
            writer.poly([ring])
            writer.record(country_id)
        writer.close()
        with zipfile.ZipFile(path, "w", compression=zipfile.ZIP_DEFLATED) as archive:
            archive.write(shp_path, "ne_10m_admin_0_countries.shp")
            archive.write(shp_path.with_suffix(".shx"), "ne_10m_admin_0_countries.shx")
            archive.write(shp_path.with_suffix(".dbf"), "ne_10m_admin_0_countries.dbf")

    def _write_manifests(self) -> None:
        admin1 = {
            "dataset_id": "natural-earth-admin1-5.1.1",
            "source_release": "5.1.1",
            "expected_release_marker": "5.1.1",
            "expected_feature_counts": EXPECTED_COUNTS,
            "source_crs": "EPSG:4326",
            "target_crs": "EPSG:3035",
            "geometry_snapshot_date": None,
            "sha256": sha256(self.archive_path),
        }
        nuts = {
            "dataset_id": "nuts-2024-adm1-register",
            "reference_date": "2024-01-01",
            "expected_feature_counts": {country: EXPECTED_COUNTS[country] for country in NUTS_COUNTRIES},
            "sha256": sha256(self.nuts_path),
        }
        self.manifest_path.write_text(json.dumps(admin1), encoding="utf-8")
        self.nuts_manifest_path.write_text(json.dumps(nuts), encoding="utf-8")

    def _run(self, output: Path, archive: Path | None = None,
             replace_existing: bool = False) -> dict:
        return importer.run(
            archive=archive or self.archive_path,
            nuts_register=self.nuts_path,
            adm0_archive=self.adm0_path,
            output=output,
            manifest_path=self.manifest_path,
            nuts_manifest_path=self.nuts_manifest_path,
            registry_path=self.registry_path,
            replace_existing=replace_existing,
        )

    def _rehash_admin1(self, archive: Path) -> None:
        manifest = json.loads(self.manifest_path.read_text(encoding="utf-8"))
        manifest["sha256"] = sha256(archive)
        self.manifest_path.write_text(json.dumps(manifest), encoding="utf-8")

    def test_import_is_repeatable_and_orders_regions_by_stable_code(self) -> None:
        first = self._run(self.directory / "first")
        second = self._run(self.directory / "second")
        self.assertEqual(first["countries"], second["countries"])
        for country_id in EXPECTED_COUNTS:
            left = (self.directory / "first" / f"{country_id}.json").read_bytes()
            right = (self.directory / "second" / f"{country_id}.json").read_bytes()
            self.assertEqual(left, right)
            product = json.loads(left)
            ids = [row["id"] for row in product["regions"]]
            self.assertEqual(ids, sorted(ids))
            self.assertEqual(len(ids), EXPECTED_COUNTS[country_id])

    def test_existing_generated_package_requires_explicit_safe_replacement(self) -> None:
        output = self.directory / "replace"
        first = self._run(output)
        self.assertEqual(first["countries"]["AT"]["region_count"], 9)
        with self.assertRaisesRegex(FileExistsError, "Inspect or remove"):
            self._run(output)
        replaced = self._run(output, replace_existing=True)
        self.assertEqual(replaced["countries"], first["countries"])
        self.assertEqual(json.loads((output / "metadata.json").read_text(encoding="utf-8"))["country_counts"]["AT"], 9)

    def test_unknown_https_name_source_is_rejected(self) -> None:
        rows = [dict(row) for row in self.registry_rows]
        rows[0]["name_pl_source_url"] = "https://example.com/unknown-polish-name"
        self._write_registry(rows)
        with self.assertRaisesRegex(ValueError, "Unrecognized Polish display name source URL"):
            importer.load_registry(self.registry_path)

    def test_source_registry_rejects_duplicate_and_unregistered_codes(self) -> None:
        duplicate = [*self.registry_rows]
        duplicate[1] = {**duplicate[1], "identity_code": duplicate[0]["identity_code"]}
        self._write_registry(duplicate)
        with self.assertRaisesRegex(ValueError, "Duplicate ADM1 source or stable identity code"):
            importer.load_registry(self.registry_path)

        self._write_registry(self.registry_rows)
        rows = [*self.registry_rows]
        rows[0] = {**rows[0], "country_id": "PL"}
        self._write_registry(rows)
        with self.assertRaisesRegex(ValueError, "Incomplete or unexpected"):
            importer.load_registry(self.registry_path)

        rows = [*self.registry_rows]
        row = next(item for item in rows if item["ne_adm1_code"] == "RUS-2365")
        row["identity_code"] = "RU-TEST"
        self._write_registry(rows)
        with self.assertRaisesRegex(ValueError, "Natural Earth identity exception does not match"):
            importer.load_registry(self.registry_path)

    def test_corrupt_archive_fails_its_pinned_checksum(self) -> None:
        corrupted = self.directory / "corrupt.zip"
        corrupted.write_bytes(self.archive_path.read_bytes() + b"corrupt")
        with self.assertRaisesRegex(ValueError, "SHA-256 mismatch"):
            self._run(self.directory / "unused", corrupted)

    def test_duplicate_source_code_is_rejected(self) -> None:
        rows = [*self.registry_rows]
        rows[1] = {**rows[1], "ne_adm1_code": rows[0]["ne_adm1_code"]}
        archive = self.directory / "duplicate-code.zip"
        self._write_archive(archive, rows)
        self._rehash_admin1(archive)
        with self.assertRaisesRegex(ValueError, "Duplicate Natural Earth ADM1 source code"):
            self._run(self.directory / "unused", archive)

    def test_wrong_country_missing_unit_or_orphan_is_rejected(self) -> None:
        wrong_country_rows = [*self.registry_rows]
        wrong_code = wrong_country_rows[0]["ne_adm1_code"]
        wrong = self.directory / "wrong-country.zip"
        self._write_archive(wrong, wrong_country_rows, wrong_country_code=wrong_code)
        self._rehash_admin1(wrong)
        with self.assertRaisesRegex(ValueError, "Unregistered or wrong-country"):
            self._run(self.directory / "unused", wrong)

        missing = self.directory / "missing.zip"
        self._write_archive(missing, self.registry_rows[:-1])
        self._rehash_admin1(missing)
        with self.assertRaisesRegex(ValueError, "registry mismatch; missing="):
            self._run(self.directory / "unused", missing)

        orphan_rows = [*self.registry_rows, {**self.registry_rows[0], "ne_adm1_code": "DEU-ORPHAN"}]
        orphan = self.directory / "orphan.zip"
        self._write_archive(orphan, orphan_rows, orphan_code="DEU-ORPHAN")
        self._rehash_admin1(orphan)
        with self.assertRaisesRegex(ValueError, "Unregistered or wrong-country"):
            self._run(self.directory / "unused", orphan)

    def test_overlapping_units_are_rejected(self) -> None:
        overlapping = self.directory / "overlap.zip"
        self._write_archive(overlapping, self.registry_rows, overlap_second_de_region=True)
        self._rehash_admin1(overlapping)
        with self.assertRaisesRegex(ValueError, "coverage is incomplete, overlapping or invalid"):
            self._run(self.directory / "unused", overlapping)

    def test_production_regions_keep_landmarks_holes_and_disconnected_parts(self) -> None:
        generated = ROOT / "data/generated/natural-earth-admin1-5.1.1"
        if not (generated / "DE.json").is_file():
            self.skipTest("generated neighboring ADM1 source geometry is unavailable")
        to_map = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform
        landmarks = {
            "AT": ("AT-9", 16.3738, 48.2082),
            "DE": ("DE3", 13.4050, 52.5200),
            "CZ": ("CZ010", 14.4378, 50.0755),
            "SK": ("SK010", 17.1077, 48.1486),
            "LT": ("LT011", 25.2797, 54.6872),
            "UA": ("UA-30", 30.5234, 50.4501),
        }
        products = {}
        for country_id, (unit_code, longitude, latitude) in landmarks.items():
            product = json.loads((generated / f"{country_id}.json").read_text(encoding="utf-8"))
            products[country_id] = product
            self.assertEqual(len(product["regions"]), EXPECTED_COUNTS[country_id])
            self.assertTrue(all("?" not in row["name_pl"] for row in product["regions"]))
            region = next(row for row in product["regions"] if row["source_code"] == unit_code)
            self.assertTrue(shape(region["geometry"]).covers(Point(*to_map(longitude, latitude))))

        for country_id, feature_code in (("BY", "BY-HO"), ("RU", "RU-MOW"), ("UA", "UA-30")):
            product = json.loads((generated / f"{country_id}.json").read_text(encoding="utf-8"))
            products[country_id] = product
            region = next(row for row in product["regions"] if row["source_code"] == feature_code)
            self.assertTrue(region["name"], feature_code)
            self.assertTrue(region["name_pl"], feature_code)
            if country_id in {"BY", "RU", "UA"}:
                self.assertTrue(any(ord(character) > 127 for character in region["name"]), feature_code)
        disputed = [region for region in products["RU"]["regions"]
                    if region["territorial_status"] == "de_facto_disputed"]
        self.assertEqual({region["source_code"] for region in disputed}, {"UA-40", "UA-43"})
        self.assertTrue(all(region["territorial_note"] for region in disputed))
        metadata = json.loads((generated / "metadata.json").read_text(encoding="utf-8"))
        self.assertGreater(metadata["source_comparison"]["RU"]["projection_repaired_feature_count"], 0)

        german = [row for row in products["DE"]["regions"] if row["source_code"] == "DEF"]
        heligoland = Point(*to_map(7.923, 54.191))
        self.assertEqual(len(german), 1)
        self.assertTrue(shape(german[0]["geometry"]).covers(heligoland), "Heligoland stays in Schleswig-Holstein")
        geometries = [shape(row["geometry"]) for product in products.values() for row in product["regions"]]
        parts = sum(len(list(geometry.geoms)) if geometry.geom_type == "MultiPolygon" else 1
                    for geometry in geometries)
        holes = sum(sum(len(part.interiors) for part in
                        (list(geometry.geoms) if geometry.geom_type == "MultiPolygon" else [geometry]))
                    for geometry in geometries)
        self.assertGreater(parts, 174, "disconnected administrative pieces remain present")
        self.assertGreater(holes, 0, "source enclave/hole rings remain present")


if __name__ == "__main__":
    unittest.main()
