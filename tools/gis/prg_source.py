"""Verified ZIP acquisition, registry checks and selective in-memory reading."""
import csv
import hashlib
from io import BytesIO, StringIO
from pathlib import Path, PureWindowsPath
import re
import tempfile
from time import sleep
import unicodedata
from urllib.error import URLError
from urllib.request import urlopen
from zipfile import ZipFile

from pyproj import CRS
import shapefile
from shapely.geometry import shape

from tools.gis.geometry_validation import require, validate

DOWNLOAD_ATTEMPTS = 3


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify(path, manifest):
    require(path.stat().st_size == manifest["size_bytes"], "Wrong archive size")
    require(digest(path) == manifest["sha256"], "Wrong SHA-256")
    with ZipFile(path) as archive:
        for name in archive.namelist():
            member = PureWindowsPath(name)
            require(not member.anchor and ".." not in member.parts, f"Unsafe ZIP path: {name}")
        require(archive.testzip() is None, "ZIP CRC error")


def acquire(path, manifest, download):
    if path.exists() or not download:
        verify(path, manifest)
        return
    path.parent.mkdir(parents=True, exist_ok=True)
    require(manifest["source_url"].startswith("https://"), "Expected HTTPS source")
    size = manifest["size_bytes"]
    with tempfile.TemporaryDirectory(dir=path.parent) as temp:
        target = Path(temp) / "download.zip"
        for attempt in range(1, DOWNLOAD_ATTEMPTS + 1):
            try:
                target.unlink(missing_ok=True)
                with urlopen(manifest["source_url"], timeout=300) as response, target.open("wb") as stream:
                    require(response.status == 200 and response.url.startswith("https://"), "HTTP error")
                    while chunk := response.read(1024 * 1024):
                        stream.write(chunk)
                        require(stream.tell() <= size, "Download exceeds expected size")
                        if stream.tell() % (16 * 1024 * 1024) == 0:
                            print(f"Downloaded {stream.tell()} / {size} bytes", flush=True)
                verify(target, manifest)
                target.rename(path)
                return
            except (URLError, TimeoutError, OSError) as error:
                if attempt == DOWNLOAD_ATTEMPTS:
                    raise
                delay = 2 ** (attempt - 1)
                print(f"PRG download attempt {attempt}/{DOWNLOAD_ATTEMPTS} failed: {error}; retrying in {delay}s",
                      flush=True)
                sleep(delay)


def registry(path):
    with path.open(encoding="utf-8", newline="") as stream:
        reader = csv.reader(stream)
        require(next(reader, []) == ["region_id", "teryt_code", "name", "country_code", "admin_level"],
                "Unexpected registry header")
        rows = {}
        for key, code, name, country, level in reader:
            require(re.fullmatch("[0-9]{2}", code) and key == "PL-ADM1-" + code
                    and country == "PL" and level == "ADM1" and name.strip(), f"Bad row {key}")
            require(code not in rows, f"Duplicate registry code {code}")
            rows[code] = (key, name)
    require(len(rows) == 16, "Expected 16 registry entries")
    return rows


def normalized(text):
    return unicodedata.normalize("NFC", text.strip()).casefold()


def match(records, rows, dataset):
    result = {}
    for attrs, g in records:
        code = attrs["JPT_KOD_JE"]
        require(code in rows and attrs["JPT_SJR_KO"] == "WOJ", f"Unexpected unit {code}")
        key, name = rows[code]
        require(key not in result, f"Duplicate source unit {code}")
        original = attrs["JPT_NAZWA_"]
        require(normalized(original) == normalized(name), f"{code}: name mismatch {original}")
        properties = dict(region_id=key, source_code=code, name=name, source_name=original,
                          country_id="PL", parent_id="PL", admin_level=1, dataset_id=dataset,
                          source_attributes=attrs)
        result[key] = (properties, g)
    require(len(result) == len(rows), f"Missing units: {set(rows) - {p['source_code'] for p, _ in result.values()}}")
    return dict(sorted(result.items()))


def match_adm2(records, terc_rows, adm1_codes, dataset):
    """Match A02 records to official TERC county rows, preserving text codes."""
    result = {}
    for attrs, geometry in records:
        code = attrs.get("JPT_KOD_JE", "")
        require(re.fullmatch(r"[0-9]{4}", code) is not None, f"Invalid A02 TERYT code: {code!r}")
        require(attrs.get("JPT_SJR_KO") == "POW", f"Unexpected A02 unit type for {code}")
        require(code in terc_rows, f"A02 code {code} is absent from official TERC")
        woj = code[:2]
        require(woj in adm1_codes, f"A02 {code} has unknown ADM1 parent {woj}")
        terc = terc_rows[code]
        source_name = attrs.get("JPT_NAZWA_", "").strip()
        comparison_name = source_name
        if normalized(comparison_name).startswith("powiat "):
            comparison_name = comparison_name[len("powiat "):].strip()
        require(normalized(comparison_name) == normalized(terc["name"]),
                f"A02/TERC name mismatch for {code}: {source_name!r} != {terc['name']!r}")
        region_id = "PL-ADM2-" + code
        require(region_id not in result, f"Duplicate A02 code {code}")
        props = dict(region_id=region_id, source_code=code, name=terc["name"],
                     source_name=source_name, country_id="PL", parent_id="PL-ADM1-" + woj,
                     admin_level=2, administrative_unit_type=terc["unit_type"],
                     dataset_id=dataset, source_attributes=attrs)
        result[region_id] = (props, geometry)
    require(len(result) == 380, f"Expected 380 A02 units, found {len(result)}")
    require(len(terc_rows) == 380, f"Expected 380 TERC county rows, found {len(terc_rows)}")
    require(set(result) == {"PL-ADM2-" + code for code in terc_rows},
            "A02 code set does not match official TERC")
    types = [props["administrative_unit_type"] for props, _ in result.values()]
    require(types.count("land_county") == 314 and types.count("city_with_county_rights") == 66,
            "Expected 314 land counties and 66 cities with county rights")
    return dict(sorted(result.items()))


def read_terc_archive(path, manifest):
    """Read and verify the dated official TERC archive without downloading it."""
    from zipfile import ZipFile
    require(path.is_file() and digest(path) == manifest["terc"]["archive_sha256"],
            "Missing or invalid cached official TERC archive")
    with ZipFile(path) as archive:
        require(archive.testzip() is None, "TERC archive CRC error")
        candidates = [name for name in archive.namelist()
                      if PureWindowsPath(name).name == manifest["terc"]["file"]]
        require(len(candidates) == 1, "Missing or ambiguous dated TERC CSV")
        text = archive.read(candidates[0]).decode("utf-8-sig")
    reader = csv.DictReader(StringIO(text), delimiter=";")
    require(reader.fieldnames is not None and
            {"WOJ", "POW", "GMI", "RODZ", "NAZWA", "NAZWA_DOD", "STAN_NA"}.issubset(reader.fieldnames),
            "Unexpected TERC CSV schema")
    result = {}
    for row in reader:
        require(row["STAN_NA"] == manifest["reference_date"], "TERC reference date mismatch")
        if not row["WOJ"] or not row["POW"] or row["GMI"]:
            continue
        code = row["WOJ"] + row["POW"]
        description = normalized(row["NAZWA_DOD"])
        if description == "powiat":
            unit_type = "land_county"
        elif "na prawach powiatu" in description:
            unit_type = "city_with_county_rights"
        else:
            raise ValueError(f"Unsupported TERC county classification for {code}: {row['NAZWA_DOD']!r}")
        require(re.fullmatch(r"[0-9]{4}", code) is not None and code not in result,
                f"Invalid or duplicate TERC county code {code}")
        result[code] = {"name": row["NAZWA"].strip(), "unit_type": unit_type,
                        "voivodeship_code": row["WOJ"], "description": row["NAZWA_DOD"]}
    require(len(result) == 380, f"Expected 380 dated TERC counties, found {len(result)}")
    require(sum(row["unit_type"] == "land_county" for row in result.values()) == 314
            and sum(row["unit_type"] == "city_with_county_rights" for row in result.values()) == 66,
            "TERC county type counts mismatch")
    return result


def read_layer(archive, layer, crs):
    def component(ext):
        name = layer["name"] + "." + ext
        matches = [i for i in archive.infolist() if PureWindowsPath(i.filename).name == name]
        require(len(matches) == 1, f"Missing or ambiguous {name}")
        return archive.read(matches[0])

    require(component("cpg").decode("ascii").strip().upper() == "UTF-8", "Expected UTF-8")
    require(CRS.from_wkt(component("prj").decode()).to_epsg() == 4258 and crs == "EPSG:4258", "Wrong CRS")
    files = {ext: BytesIO(component(ext)) for ext in ("shp", "shx", "dbf")}
    with shapefile.Reader(**files, encoding="utf-8") as reader:
        require(len(reader) == layer["features"], "Unexpected record count")
        for record in reader.iterShapeRecords():
            attrs = record.record.as_dict()
            code = attrs["JPT_KOD_JE"]
            require(record.shape.shapeType == shapefile.POLYGON and record.shape.points,
                    f"{code}: missing or unsupported shape")
            points = record.shape.points
            starts = list(record.shape.parts) + [len(points)]
            for start, end in zip(starts, starts[1:]):
                require(end - start >= 4 and points[start] == points[end-1], f"{code}: open/short ring")
            yield attrs, validate(code, shape(record.shape.__geo_interface__))
