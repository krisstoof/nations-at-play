from io import BytesIO
import os
from pathlib import Path
import tempfile
import unittest
from urllib.error import URLError
from unittest.mock import patch
from zipfile import ZipFile

from tools.gis.import_prg import ADM1_FILES, ADM2_FILES, FILES, arguments, publish, read, run, save
from tools.gis.prg_source import acquire, digest, match, registry, verify


class ImportTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name)
        self.file = self.path / "test.csv"
        self.header = "region_id,teryt_code,name,country_code,admin_level"
        self.rows = [f"PL-ADM1-{i:02},{i:02},Test {i},PL,ADM1" for i in range(16)]
        self.keys = {"02": ("PL-ADM1-02", "Łąka")}
        self.attrs = {"JPT_KOD_JE": "02", "JPT_NAZWA_": " ŁĄKA ", "JPT_SJR_KO": "WOJ"}

    def registry(self):
        self.file.write_text("\n".join([self.header, *self.rows]), encoding="utf-8")
        return registry(self.file)

    def test_string_codes(self):
        self.assertIn("02", self.registry())
        props, _ = match([(self.attrs, None)], self.keys, "test")["PL-ADM1-02"]
        self.assertEqual(props["source_name"], " ŁĄKA ")
        self.assertEqual(props["name"], "Łąka")

    def test_duplicate(self):
        self.rows[-1] = self.rows[0]
        with self.assertRaises(ValueError):
            self.registry()
        with self.assertRaises(ValueError):
            match([(self.attrs, None)] * 2, self.keys, "test")

    def test_missing(self):
        self.rows.pop()
        with self.assertRaises(ValueError):
            self.registry()
        with self.assertRaises(ValueError):
            match([], self.keys, "test")

    def test_unexpected(self):
        with self.assertRaises(ValueError):
            match([(self.attrs, None)], {}, "test")

    def test_name(self):
        self.attrs["JPT_NAZWA_"] = "Laka"
        with self.assertRaises(ValueError):
            match([(self.attrs, None)], self.keys, "test")

    def test_download_and_cache(self):
        with ZipFile(self.file, "w") as archive:
            archive.writestr("safe", "test")
        content = self.file.read_bytes()
        manifest = dict(source_url="https://example.invalid", size_bytes=len(content), sha256=digest(self.file))
        target = self.path / "cached.zip"
        with patch("tools.gis.prg_source.urlopen") as fetch:
            for body in (content[:-1], content):
                response = BytesIO(body)
                response.url = manifest["source_url"]
                response.status = 200
                fetch.return_value = response
                if body != content:
                    with self.assertRaises(ValueError):
                        acquire(target, manifest, True)
                    self.assertFalse(target.exists())
                else:
                    acquire(target, manifest, True)
                    acquire(target, manifest, True)
            self.assertEqual(fetch.call_count, 2)
            self.assertEqual(target.read_bytes(), content)

    def test_download_retries_transient_connection_timeout(self):
        with ZipFile(self.file, "w") as archive:
            archive.writestr("safe", "test")
        content = self.file.read_bytes()
        manifest = dict(source_url="https://example.invalid", size_bytes=len(content), sha256=digest(self.file))
        target = self.path / "retried.zip"
        response = BytesIO(content)
        response.url = manifest["source_url"]
        response.status = 200
        with patch("tools.gis.prg_source.urlopen", side_effect=[URLError("timed out"), response]) as fetch, \
                patch("tools.gis.prg_source.sleep") as wait:
            acquire(target, manifest, True)
        self.assertEqual(fetch.call_count, 2)
        wait.assert_called_once_with(1)
        self.assertEqual(target.read_bytes(), content)

    def test_hash(self):
        self.file.write_bytes(b"fixture")
        with self.assertRaisesRegex(ValueError, "SHA-256"):
            verify(self.file, {"size_bytes": 7, "sha256": "0"*64})

    def test_traversal(self):
        for name in ("../escape", "/absolute", r"folder\..\escape", "C:/bad"):
            with ZipFile(self.file, "w") as archive:
                archive.writestr(name, "x")
            with self.assertRaisesRegex(ValueError, "Unsafe"):
                verify(self.file, {"size_bytes": self.file.stat().st_size, "sha256": digest(self.file)})

    def test_deterministic(self):
        save(self.file, {"b": 1, "a": "Ł"})
        first = self.file.read_bytes()
        save(self.file, {"a": "Ł", "b": 1})
        self.assertEqual(self.file.read_bytes(), first)
        with self.assertRaises(ValueError):
            save(self.file, {"bad": float("nan")})

    def test_restore_after_failed_rename(self):
        old = self.path / "output"
        old.mkdir()
        (old / FILES[0]).write_bytes(b"previous")
        with self.assertRaises(OSError):
            publish(self.path / "absent-stage", old)
        self.assertEqual((old / FILES[0]).read_bytes(), b"previous")

    def test_staging_failure(self):
        output = self.path / "output"
        output.mkdir()
        (output / FILES[0]).write_bytes(b"previous")
        with patch("tools.gis.import_prg.acquire"), patch("tools.gis.import_prg.build", side_effect=ValueError):
            with self.assertRaises(ValueError):
                run(arguments(["--download", "--output-dir", str(output)]))
        self.assertEqual((output / FILES[0]).read_bytes(), b"previous")

    def test_adm1_only_does_not_require_terc_or_publish_adm2_products(self):
        output = self.path / "adm1-only"
        report_stub = {"validation_status": "passed", "warnings": [], "adm2": {"enabled": False}}
        def build_adm1_products(stage, _archive, _manifest, _rows, _city_source, _terc, include_adm2):
            self.assertFalse(include_adm2)
            for name in ADM1_FILES:
                (stage / name).write_text("synthetic product", encoding="utf-8")
            return report_stub
        with patch("tools.gis.import_prg.acquire"), \
                patch("tools.gis.import_prg.build", side_effect=build_adm1_products) as build:
            result = run(arguments(["--archive", str(self.file), "--adm1-only",
                                    "--output-dir", str(output)]))
        self.assertEqual(result["adm2"], {"enabled": False})
        self.assertTrue(build.called)
        self.assertEqual(set(result["files"]), set(ADM1_FILES))
        self.assertTrue(all((output / name).is_file() for name in ADM1_FILES))
        self.assertTrue(all((output / name).exists() is False for name in ADM2_FILES))

    def test_full_import_requires_terc_archive(self):
        with patch("tools.gis.import_prg.acquire") as acquire_source:
            with self.assertRaisesRegex(ValueError, "--adm1-only or --terc-archive"):
                run(arguments(["--archive", str(self.file), "--terc-archive",
                               str(self.path / "missing-terc.zip"), "--output-dir",
                               str(self.path / "out")]))
        acquire_source.assert_not_called()

    @unittest.skipUnless(os.getenv("PRG_ARCHIVE"), "set PRG_ARCHIVE for integration")
    def test_real(self):
        first_output = self.path / "out-first"
        second_output = self.path / "out-second"
        report = run(arguments(["--archive", os.environ["PRG_ARCHIVE"], "--output-dir", str(first_output)]))
        second_report = run(arguments(["--archive", os.environ["PRG_ARCHIVE"], "--output-dir", str(second_output)]))
        self.assertEqual(report["geometry_counts"]["game"]["parts"], 18)
        self.assertEqual(report["geometry_counts"]["game"]["holes"], 2)
        self.assertEqual(report["adm2"]["county_count"], 380)
        for lod_stats in report["adm2"]["lod"].values():
            self.assertEqual(lod_stats["valid_source_coverages"], 16)
            self.assertFalse(lod_stats["topology_errors"])
            self.assertLess(lod_stats["output_boundary_vertices"],
                            lod_stats["input_boundary_vertices"])
            self.assertLessEqual(lod_stats["maximum_boundary_deviation_m"],
                                 lod_stats["tolerance_m"] + 0.001)
            self.assertLessEqual(lod_stats["outside_parent_boundary_length_m"], 1e-6)
            self.assertLessEqual(lod_stats["outside_adm2_coverage_length_m"], 1e-6)
        adm2 = read(first_output / "adm2_region_catalog.json")
        self.assertEqual(len(adm2["regions"]), 380)
        self.assertEqual(adm2["unit_type_counts"], {"land_county": 314, "city_with_county_rights": 66})
        cities = {row["source_code"]: row for row in adm2["regions"]
                  if row["administrative_unit_type"] == "city_with_county_rights"}
        self.assertEqual(cities["1465"]["id"], "PL-ADM2-1465")
        self.assertEqual(cities["1465"]["name"], "Warszawa")
        self.assertEqual(cities["1465"]["parent_id"], "PL-ADM1-14")
        self.assertEqual({row["parent_id"] for row in adm2["regions"]},
                         {"PL-ADM1-" + code for code in
                          ("02", "04", "06", "08", "10", "12", "14", "16",
                           "18", "20", "22", "24", "26", "28", "30", "32")})
        self.assertEqual(report["adm2"]["lod"]["1"]["internal_border_segment_count"],
                         second_report["adm2"]["lod"]["1"]["internal_border_segment_count"])
        for name in FILES:
            self.assertEqual(digest(first_output / name), digest(second_output / name),
                             f"Non-deterministic generated product {name}")
        admin = read(first_output / "region_catalog.json")
        geometry = read(first_output / "map_geometry.json")
        for key in ("schema_version", "dataset_id", "source_crs", "source_archive_sha256",
                    "administrative_reference_date", "geometry_snapshot_date"):
            self.assertEqual(admin[key], geometry[key])
            self.assertEqual(admin[key], report[key])
        self.assertIsNone(geometry["geometry_snapshot_date"])
