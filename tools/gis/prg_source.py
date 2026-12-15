"""Verified ZIP acquisition, registry checks and selective in-memory reading."""
import csv
import hashlib
from io import BytesIO
from pathlib import Path, PureWindowsPath
import re
import tempfile
import unicodedata
from urllib.request import urlopen
from zipfile import ZipFile

from pyproj import CRS
import shapefile
from shapely.geometry import shape

from tools.gis.geometry_validation import require, validate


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
        with urlopen(manifest["source_url"], timeout=300) as response, target.open("wb") as stream:
            require(response.status == 200 and response.url.startswith("https://"), "HTTP error")
            while chunk := response.read(1024 * 1024):
                stream.write(chunk)
                require(stream.tell() <= size, "Download exceeds expected size")
                if stream.tell() % (16 * 1024 * 1024) == 0:
                    print(f"Downloaded {stream.tell()} / {size} bytes", flush=True)
        verify(target, manifest)
        target.rename(path)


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
