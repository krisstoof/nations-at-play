"""Rebuild the small offline national-capital point layer for the Europe map."""
import argparse
import csv
import hashlib
import json
from pathlib import Path

import shapefile
from pyproj import Transformer

ROOT = Path(__file__).resolve().parents[2]
URL = "https://naturalearth.s3.amazonaws.com/10m_cultural/ne_10m_populated_places.zip"
SHA256 = "cd149186f03d2603e0410da399b980a4357d0ac32d3a2305a49ed3dffcc41d7b"
# Warsaw already comes from PRNG. These six territories have no ADM0CAP point.
EXCLUDED = {"PL", "AX", "FO", "GG", "GI", "IM", "JE"}


def export(archive: Path, destination: Path) -> None:
    if hashlib.sha256(archive.read_bytes()).hexdigest() != SHA256:
        raise ValueError("Unexpected Natural Earth Populated Places 5.1.2 archive")
    with (ROOT / "docs/data/EUROPE_ADM0_REGISTRY.csv").open(encoding="utf-8") as stream:
        codes = {row["iso_alpha3"]: row["id"] for row in csv.DictReader(stream)}
    project = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True)
    cities = {}
    fields = ["ADM0_A3", "ADM0CAP", "NAME_PL", "NE_ID"]
    with shapefile.Reader(str(archive), encoding="utf-8") as reader:
        for point in reader.iterShapeRecords(fields=fields):
            row = point.record
            country = codes.get(row.ADM0_A3)
            if not row.ADM0CAP or not country or country in EXCLUDED:
                continue
            if country in cities or not row.NAME_PL or not row.NE_ID:
                raise ValueError(f"Ambiguous or incomplete national capital for {country}")
            east, north = project.transform(*point.shape.points[0], errcheck=True)
            cities[country] = dict(name=row.NAME_PL, ne_id=str(row.NE_ID),
                                   easting_m=round(east, 2), northing_m=round(north, 2))
    if cities.keys() != set(codes.values()) - EXCLUDED:
        raise ValueError("Unexpected coverage for the Europe ADM0 registry")
    product = dict(schema_version=1, projected_crs="EPSG:3035", source_crs="EPSG:4326",
                   source="Natural Earth Populated Places 5.1.2", source_url=URL,
                   name_source_field="NAME_PL", sha256=SHA256,
                   license="Public domain", capitals=cities)
    destination.parent.mkdir(exist_ok=True, parents=True)
    destination.write_text(json.dumps(product, ensure_ascii=False, sort_keys=True,
                                      indent=2, allow_nan=False) + "\n", encoding="utf-8", newline="\n")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("--output", type=Path, default=ROOT / "data/europe/national_capitals.json")
    args = parser.parse_args()
    export(args.archive, args.output)
