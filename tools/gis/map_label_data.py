"""Build deterministic offline map-label anchors and city points."""
import json
import math
from pathlib import Path

import shapely as sh
from shapely.geometry import Point
from shapely.ops import polylabel

from tools.gis.geometry_validation import require


def _anchor(geometry, label):
    parts = sorted(sh.get_parts(geometry), key=lambda part: (-part.area, part.wkb))
    require(bool(parts), f"{label}: no polygon part for label anchor")
    polygon = parts[0]
    point = polylabel(polygon, tolerance=1.0)
    require(polygon.contains(point), f"{label}: polylabel did not fall inside geometry")
    return [point.x, point.y]


def build(metadata, country_geometry, region_geometries, city_source, map_geometry):
    """Return a map-label dataset in the same local coordinates as map_geometry."""
    require(city_source.get("schema_version") == 1, "Unsupported PRNG city source schema")
    source = city_source.get("source")
    require(isinstance(source, dict) and source.get("coordinate_reference_system") == "EPSG:2180",
            "Expected PRNG city coordinates in EPSG:2180")
    require(source.get("normalized_coordinate_order") == ["easting", "northing"],
            "Expected normalized PRNG coordinates in [easting, northing] order")
    cities = city_source.get("cities")
    require(isinstance(cities, list) and len(cities) == 18, "Expected exactly 18 PRNG capital records")
    expected_region_ids = {
        "Białystok": "PL-ADM1-20", "Bydgoszcz": "PL-ADM1-04", "Gdańsk": "PL-ADM1-22",
        "Gorzów Wielkopolski": "PL-ADM1-08", "Katowice": "PL-ADM1-24", "Kielce": "PL-ADM1-26",
        "Kraków": "PL-ADM1-12", "Łódź": "PL-ADM1-10", "Lublin": "PL-ADM1-06",
        "Olsztyn": "PL-ADM1-28", "Opole": "PL-ADM1-16", "Poznań": "PL-ADM1-30",
        "Rzeszów": "PL-ADM1-18", "Szczecin": "PL-ADM1-32", "Toruń": "PL-ADM1-04",
        "Warszawa": "PL-ADM1-14", "Wrocław": "PL-ADM1-02", "Zielona Góra": "PL-ADM1-08",
    }
    origin_e = map_geometry["origin_easting_m"]
    origin_n = map_geometry["origin_northing_m"]
    scale = map_geometry["meters_per_map_unit"]

    def local(point):
        return [(point[0] - origin_e) / scale, (origin_n - point[1]) / scale]

    country_local = sh.transform(country_geometry, lambda xy: (xy - [origin_e, origin_n]) / [scale, -scale])
    labels = [dict(id="PL:country", kind="country", country_id="PL", region_id="",
                   map_position=_anchor(country_local, "PL"), priority=100)]
    for region_id, geometry in sorted(region_geometries.items()):
        local_geometry = sh.transform(geometry, lambda xy: (xy - [origin_e, origin_n]) / [scale, -scale])
        labels.append(dict(id=region_id, kind="region", country_id="PL", region_id=region_id,
                           map_position=_anchor(local_geometry, region_id), priority=70))
    ids = set()
    names = set()
    for city in cities:
        require(isinstance(city, dict), "Invalid PRNG capital record")
        for field in ("id", "name", "country_id", "region_id", "role", "prng_id", "projected_crs"):
            require(isinstance(city.get(field), str) and city[field].strip(), f"Invalid city {field}")
        require(city["country_id"] == "PL" and city["projected_crs"] == "EPSG:2180",
                f"Invalid country or CRS for {city['id']}")
        require(city["name"] in expected_region_ids
                and city["region_id"] == expected_region_ids[city["name"]],
                f"Invalid region assignment for {city['name']}")
        require(city["region_id"] in region_geometries, f"Unknown region for {city['id']}")
        require(city["id"] not in ids and city["name"] not in names, "Duplicate city ID or name")
        xy = city.get("projected_xy_m")
        require(isinstance(xy, list) and len(xy) == 2 and all(isinstance(v, (int, float)) for v in xy),
                f"Invalid PRNG coordinates for {city['id']}")
        require(all(math.isfinite(float(value)) for value in xy),
                f"Invalid non-finite PRNG coordinates for {city['id']}")
        require(region_geometries[city["region_id"]].covers(Point(float(xy[0]), float(xy[1]))),
                f"PRNG city {city['name']} is outside assigned region {city['region_id']}")
        ids.add(city["id"])
        names.add(city["name"])
        labels.append(dict(id=city["id"], kind="city", name=city["name"], country_id="PL",
                           region_id=city["region_id"], role=city["role"], map_position=local(xy),
                           priority=90 if city["name"] == "Warszawa" else int(city.get("priority", 60)),
                           source=dict(dataset=source["dataset"], prng_id=city["prng_id"],
                                       simc_id=city.get("simc_id", ""),
                                       source_feature_id=city.get("source_feature_id", ""))))
    require(len([row for row in labels if row["kind"] == "region"]) == 16,
            "Expected all 16 region anchors")
    require(len([row for row in labels if row["kind"] == "city"]) == 18,
            "Expected all 18 city labels")
    require(len(names) == len(expected_region_ids) and names == set(expected_region_ids),
            "Expected exactly one record for each required capital")
    return dict(**metadata, label_schema_version=1, projected_crs="EPSG:2180",
                meters_per_map_unit=scale, origin_easting_m=origin_e, origin_northing_m=origin_n,
                city_data_source=source, labels=labels)


def read_city_source(path: Path) -> dict:
    data = json.loads(path.read_text(encoding="utf-8"))
    require(isinstance(data, dict), "PRNG source must be a JSON object")
    return data
