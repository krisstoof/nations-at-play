"""Extract the 18 voivodeship capitals from an official PRNG WFS response."""
import argparse
from datetime import datetime, timezone
import hashlib
import json
from pathlib import Path
from urllib.parse import urlencode
from urllib.request import urlopen
import xml.etree.ElementTree as ET
from pyproj import CRS

WFS = "http://www.opengis.net/wfs/2.0"
MS = "http://mapserver.gis.umn.edu/mapserver"
GML = "http://www.opengis.net/gml/3.2"
SOURCE_URL = "https://mapy.geoportal.gov.pl/wss/service/PZGiK/PRNG/WFS/GeographicalNames"
EXPECTED_EPSG = 2180

# The region associations are the existing stable ADM1 IDs from the PRG registry.
CAPITALS = {
    "Białystok": "PL-ADM1-20", "Bydgoszcz": "PL-ADM1-04", "Gdańsk": "PL-ADM1-22",
    "Gorzów Wielkopolski": "PL-ADM1-08", "Katowice": "PL-ADM1-24", "Kielce": "PL-ADM1-26",
    "Kraków": "PL-ADM1-12", "Łódź": "PL-ADM1-10", "Lublin": "PL-ADM1-06",
    "Olsztyn": "PL-ADM1-28", "Opole": "PL-ADM1-16", "Poznań": "PL-ADM1-30",
    "Rzeszów": "PL-ADM1-18", "Szczecin": "PL-ADM1-32", "Toruń": "PL-ADM1-04",
    "Warszawa": "PL-ADM1-14", "Wrocław": "PL-ADM1-02", "Zielona Góra": "PL-ADM1-08",
}
PROVINCES = {
    "PL-ADM1-02": "dolnośląskie", "PL-ADM1-04": "kujawsko-pomorskie",
    "PL-ADM1-06": "lubelskie", "PL-ADM1-08": "lubuskie", "PL-ADM1-10": "łódzkie",
    "PL-ADM1-12": "małopolskie", "PL-ADM1-14": "mazowieckie", "PL-ADM1-16": "opolskie",
    "PL-ADM1-18": "podkarpackie", "PL-ADM1-20": "podlaskie", "PL-ADM1-22": "pomorskie",
    "PL-ADM1-24": "śląskie", "PL-ADM1-26": "świętokrzyskie",
    "PL-ADM1-28": "warmińsko-mazurskie", "PL-ADM1-30": "wielkopolskie",
    "PL-ADM1-32": "zachodniopomorskie",
}


def normalize_projected_position(position: str, srs_name: str) -> tuple[list[float], list[str]]:
    """Normalize a GML position to [easting, northing] using the declared CRS axes."""
    crs = CRS.from_user_input(srs_name)
    if crs.to_epsg() != EXPECTED_EPSG:
        raise ValueError(f"Expected EPSG:{EXPECTED_EPSG} PRNG coordinates, got {srs_name}")
    axes = crs.axis_info
    directions = [axis.direction.casefold() for axis in axes]
    if len(directions) != 2 or set(directions) != {"east", "north"}:
        raise ValueError(f"Unsupported coordinate axis order for {srs_name}: {directions}")
    raw = [float(part) for part in position.split()]
    if len(raw) != 2:
        raise ValueError(f"Invalid projected point: {position}")
    axis_names = [axis.name for axis in axes]
    return [raw[directions.index("east")], raw[directions.index("north")]], axis_names


def extract(source: Path, retrieved_at: str) -> dict:
    tree = ET.parse(source)
    records = {}
    source_axis_names: list[str] | None = None
    source_srs_name: str | None = None
    for feature in tree.findall(f".//{{{WFS}}}member/{{{MS}}}M1_UrzedoweNazwyMiejscowosci"):
        def value(field):
            node = feature.find(f"{{{MS}}}{field}")
            return node.text.strip() if node is not None and node.text else ""

        name = value("NAZWAGLOWNA")
        if name not in CAPITALS or value("RODZAJOBIEKTU").casefold() != "miasto":
            continue
        parent = value("NAZWAMIEJSCOWOSCINADR")
        municipality = value("GMINA")
        province = value("WOJEWODZTWO")
        if province.casefold() != PROVINCES[CAPITALS[name]].casefold():
            continue
        if parent or not municipality.casefold().startswith(name.casefold() + "-"):
            continue
        point = feature.find(f".//{{{GML}}}Point")
        geometry = point.find(f"{{{GML}}}pos") if point is not None else None
        if geometry is None or not geometry.text:
            raise ValueError(f"Missing projected point for {name}")
        srs_name = (point.attrib.get("srsName", "") if point is not None else "")
        srs_name = srs_name or geometry.attrib.get("srsName", "")
        if not srs_name:
            raise ValueError(f"Missing CRS on GML point for {name}")
        xy, axis_names = normalize_projected_position(geometry.text, srs_name)
        if source_axis_names is None:
            source_axis_names = axis_names
            source_srs_name = srs_name
        elif source_axis_names != axis_names:
            raise ValueError("Inconsistent coordinate axis declarations in PRNG response")
        elif source_srs_name != srs_name:
            raise ValueError("Inconsistent CRS declarations in PRNG response")
        prng_id = value("IDENTYFIKATORPRNG")
        if not prng_id or name in records:
            raise ValueError(f"Missing or duplicate PRNG record for {name}")
        records[name] = {
            "id": f"PL-PRNG-{prng_id}", "name": name, "country_id": "PL",
            "region_id": CAPITALS[name],
            "role": "country_and_voivodeship_capital" if name == "Warszawa" else "voivodeship_capital",
            "priority": 90 if name == "Warszawa" else 60,
            "projected_crs": "EPSG:2180", "projected_xy_m": xy,
            "prng_id": prng_id, "simc_id": value("IDENTYFIKATORSIMC"),
            "source_feature_id": feature.attrib.get(f"{{{GML}}}id", ""),
            "source_name": name, "source_province": province,
        }
    missing = sorted(set(CAPITALS) - set(records))
    if missing:
        raise ValueError("Missing city records: " + ", ".join(missing))
    cities = [records[name] for name in sorted(records)]
    return {
        "schema_version": 1,
        "source": {
            "provider": "Główny Urząd Geodezji i Kartografii",
            "dataset": "Państwowy Rejestr Nazw Geograficznych (PRNG)",
            "source_url": SOURCE_URL,
            "feature_type": "M1_UrzedoweNazwyMiejscowosci",
            "retrieved_at": retrieved_at,
            "source_response_sha256": hashlib.sha256(source.read_bytes()).hexdigest(),
            "licence": "Dane bezpłatne i do dowolnego wykorzystania; Geoportal.gov.pl, PRNG.",
            "coordinate_reference_system": f"EPSG:{EXPECTED_EPSG}",
            "response_crs": source_srs_name or "",
            "response_axis_order": source_axis_names or [],
            "normalized_coordinate_order": ["easting", "northing"],
        },
        "cities": cities,
    }


def download_candidates() -> tuple[bytes, str]:
    clauses = "".join(
        "<fes:PropertyIsEqualTo><fes:ValueReference>NAZWAGLOWNA</fes:ValueReference>"
        f"<fes:Literal>{name}</fes:Literal></fes:PropertyIsEqualTo>"
        for name in CAPITALS
    )
    filter_xml = f'<fes:Filter xmlns:fes="http://www.opengis.net/fes/2.0"><fes:Or>{clauses}</fes:Or></fes:Filter>'
    query = urlencode({
        "service": "WFS", "version": "2.0.0", "request": "GetFeature",
        "typeNames": "ms:M1_UrzedoweNazwyMiejscowosci",
        "outputFormat": "application/gml+xml; version=3.2", "FILTER": filter_xml,
    })
    with urlopen(f"{SOURCE_URL}?{query}", timeout=60) as response:
        raw = response.read()
    timestamp = datetime.now(timezone.utc).isoformat(timespec="seconds")
    return raw, timestamp


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path)
    source_group = parser.add_mutually_exclusive_group(required=True)
    source_group.add_argument("--source-gml", type=Path, help="Use a previously downloaded WFS response")
    source_group.add_argument("--download", action="store_true", help="Query the official PRNG WFS for the 18 city names")
    parser.add_argument("--retrieved-at", help="Source response timestamp in ISO 8601 when using a local GML")
    args = parser.parse_args()
    if args.download:
        raw, retrieved_at = download_candidates()
        # Use a temporary GML file so parsing and response hashing share one code path.
        import tempfile
        with tempfile.TemporaryDirectory() as directory:
            source = Path(directory) / "prng-capitals.gml"
            source.write_bytes(raw)
            data = extract(source, retrieved_at)
    else:
        if not args.retrieved_at:
            parser.error("--retrieved-at is required when using a local GML")
        timestamp = datetime.fromisoformat(args.retrieved_at)
        if timestamp.tzinfo is None:
            parser.error("--retrieved-at must include a timezone")
        data = extract(args.source_gml, args.retrieved_at)
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(data, ensure_ascii=False, sort_keys=True, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
