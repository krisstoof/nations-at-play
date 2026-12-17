#!/usr/bin/env python3
"""Build deterministic Natural Earth ADM0 Europe products."""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import shutil
import sys
import time
import tracemalloc
import zipfile
from pathlib import Path

import shapefile
from pyproj import Transformer
from shapely.geometry import shape, mapping
from shapely.ops import transform
from shapely import make_valid, constrained_delaunay_triangles, coverage_simplify, coverage_is_valid, orient_polygons
from shapely.validation import explain_validity

ROOT = Path(__file__).resolve().parents[2]
MANIFEST = ROOT / "data/manifests/natural-earth-europe-5.1.1.json"

def fail(message: str) -> None:
    raise ValueError(message)

def digest(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()

def run(archive: Path, manifest: dict, output: Path) -> dict:
    started = time.perf_counter()
    tracemalloc.start()
    actual_hash = digest(archive)
    if actual_hash != manifest["sha256"]:
        fail(f"SHA-256 mismatch: expected {manifest['sha256']}, got {actual_hash}")
    with zipfile.ZipFile(archive) as z:
        bad = z.testzip()
        if bad:
            fail(f"Corrupt ZIP member: {bad}")
        shp = next((n for n in z.namelist() if n.endswith("ne_10m_admin_0_countries.shp")), None)
        if not shp:
            fail("Required Natural Earth countries shapefile is missing")
    reader = shapefile.Reader(f"{archive.resolve()}/{Path(shp).name}", encoding="utf-8")
    fields = [f[0] for f in reader.fields[1:]]
    project = Transformer.from_crs("EPSG:4326", "EPSG:3035", always_xy=True).transform
    records = []
    for row in reader.iterShapeRecords():
        attrs = dict(zip(fields, row.record))
        if attrs.get("CONTINENT") != "Europe":
            continue
        code = str(attrs.get("ISO_A2", ""))
        alpha3 = str(attrs.get("ISO_A3", ""))
        if alpha3 == "-99":
            alpha3 = str(attrs.get("ADM0_A3", ""))
        if code in ("-99", ""):
            code = manifest["id_exceptions"].get(alpha3, "")
        if not code:
            fail(f"No stable ISO alpha-2 or exception for {alpha3}")
        geom = shape(row.shape.__geo_interface__)
        if geom.is_empty or not geom.is_valid or geom.geom_type not in ("Polygon", "MultiPolygon"):
            fail(f"Invalid geometry for {code}: {explain_validity(geom)}")
        projected = transform(project, geom)
        if not projected.is_valid:
            projected = make_valid(projected)
        if projected.geom_type == "GeometryCollection":
            polygons = [part for part in projected.geoms if part.geom_type in ("Polygon", "MultiPolygon")]
            projected = polygons[0] if len(polygons) == 1 else __import__("shapely.geometry", fromlist=["MultiPolygon"]).MultiPolygon([p for part in polygons for p in ([part] if part.geom_type == "Polygon" else part.geoms)])
        projected = orient_polygons(projected, exterior_cw=False)
        records.append((code, alpha3, str(attrs["ADMIN"]), geom, projected))

    reader.close()
    records.sort(key=lambda row: row[0])
    expected = manifest.get("expected_country_ids")
    if expected and [r[0] for r in records] != expected:
        fail("Country ID registry differs from manifest")
    expected_count = manifest.get("expected_feature_count")
    if expected_count is not None and len(records) != expected_count:
        fail(f"Unexpected country count: expected {expected_count}, got {len(records)}")
    polygon_parts = sum(len(geom.geoms) if geom.geom_type == "MultiPolygon" else 1
                        for _code, _alpha, _name, geom, _projected in records)
    expected_parts = manifest.get("expected_polygon_parts")
    if expected_parts is not None and polygon_parts != expected_parts:
        fail(f"Unexpected polygon part count: expected {expected_parts}, got {polygon_parts}")
    stage = output.with_name(output.name + ".staging")
    if stage.exists():
        shutil.rmtree(stage)
    stage.mkdir(parents=True)
    countries, features, bounds = [], [], {}
    mesh_products = {"lod0": [], "lod1": [], "lod2": []}
    vertex_counts = {"source": 0, "lod0": 0, "lod1": 0, "lod2": 0}
    triangle_counts = {"lod0": 0, "lod1": 0, "lod2": 0}
    projected_geometries = [record[4] for record in records]
    if not coverage_is_valid(projected_geometries):
        fail("Natural Earth Europe ADM0 polygons are not a valid shared-edge coverage")
    lod_geometries = {"lod2": projected_geometries}
    for lod, tolerance in (("lod0", 20000), ("lod1", 2500)):
        simplified = coverage_simplify(projected_geometries, tolerance=tolerance, simplify_boundary=True)
        if (len(simplified) != len(records) or not coverage_is_valid(simplified)
                or any(g.is_empty or not g.is_valid for g in simplified)):
            simplified = projected_geometries
        lod_geometries[lod] = simplified
    for code, alpha3, name, geo, projected in records:
        countries.append({"id": code, "iso_alpha2": code, "iso_alpha3": alpha3, "name": name,
                          "source_code": alpha3, "admin_levels": [0], "geometry_file": f"geometry/{code}.json"})
        bounds[code] = list(projected.bounds)
        vertex_counts["source"] += sum(len(r) for p in ([projected] if projected.geom_type == "Polygon" else projected.geoms) for r in [p.exterior.coords, *[x.coords for x in p.interiors]])
        record_index = len(countries) - 1
        for level in ("lod0", "lod1", "lod2"):
            g = lod_geometries[level][record_index]
            if g.is_empty or not g.is_valid:
                g = projected
            if g.is_empty or not g.is_valid:
                fail(f"Invalid {level} geometry for {code}")
            original_parts = len(projected.geoms) if projected.geom_type == "MultiPolygon" else 1
            simplified_parts = len(g.geoms) if g.geom_type == "MultiPolygon" else 1
            if simplified_parts < original_parts:
                g = projected
            vertex_counts[level] += sum(len(r) for p in ([g] if g.geom_type == "Polygon" else g.geoms) for r in [p.exterior.coords, *[x.coords for x in p.interiors]])
            features.append({"type":"Feature","id":code,"properties":{"id":code,"lod":level},"geometry":mapping(g)})
            triangles = constrained_delaunay_triangles(g)
            vertices, indices = [], []
            for triangle in triangles.geoms:
                coords = list(triangle.exterior.coords)[:3]
                offset = len(vertices)
                vertices.extend([[round(x, 3), round(y, 3)] for x, y in coords])
                indices.extend([offset, offset + 1, offset + 2])
            triangle_counts[level] += len(indices) // 3
            mesh_products[level].append({"country_id": code, "vertices": vertices, "indices": indices})
        # Keep source lon/lat and projected LOD geometries separately for future reprojection.
        (stage / "geometry").mkdir(exist_ok=True)
        (stage / "geometry" / f"{code}.json").write_text(json.dumps({"type":"Feature","id":code,"properties":{"id":code,"source_crs":"EPSG:4326","target_crs":"EPSG:3035"},"geometry":mapping(geo)},sort_keys=True,separators=(",",":")),encoding="utf-8")
    for lod in ("lod0","lod1","lod2"):
        feats=[f for f in features if f["properties"]["lod"]==lod]
        (stage/f"boundaries_{lod}.json").write_text(json.dumps({"schema_version":1,"dataset_id":manifest["dataset_id"],"coordinate_reference_system":"EPSG:3035","features":feats},sort_keys=True,separators=(",",":")),encoding="utf-8")
        (stage/f"map_meshes_{lod}.json").write_text(json.dumps({"schema_version":1,"dataset_id":manifest["dataset_id"],"crs":"EPSG:3035","lod":lod,"countries":mesh_products[lod]},sort_keys=True,separators=(",",":")),encoding="utf-8")
    files={p.relative_to(stage).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in stage.rglob("*") if p.is_file()}
    metadata={"schema_version":1,"dataset_id":manifest["dataset_id"],"source_archive_sha256":actual_hash,"source_crs":"EPSG:4326","target_crs":"EPSG:3035","admin_levels":{"ADM0":True,"ADM1":False,"ADM2":False},"country_count":len(records),"bounds_epsg3035":bounds,"files":files}
    current, peak = tracemalloc.get_traced_memory()
    tracemalloc.stop()
    output_bytes = sum(p.stat().st_size for p in stage.rglob("*") if p.is_file())
    report={"elapsed_seconds":round(time.perf_counter()-started,3),"source_bytes":archive.stat().st_size,"output_bytes":output_bytes,"peak_python_memory_bytes":peak,"countries":len(records),"polygons":polygon_parts,"vertices":vertex_counts,"triangles":triangle_counts,"environment":{"python":sys.version.split()[0],"shapely":__import__("shapely").__version__,"pyproj":__import__("pyproj").__version__}}
    for name,data in (("countries.json",countries),("metadata.json",metadata),("spatial_index.json",bounds),("import_report.json",report)):
        (stage/name).write_text(json.dumps(data,sort_keys=True,separators=(",",":")),encoding="utf-8")
    if output.exists():
        backup=output.with_name(output.name+".previous")
        if backup.exists(): fail(f"Remove or inspect previous backup first: {backup}")
        output.rename(backup)
        try: stage.rename(output)
        except Exception: backup.rename(output); raise
        shutil.rmtree(backup)
    else: stage.rename(output)
    return metadata

def main() -> int:
    ap=argparse.ArgumentParser()
    group=ap.add_mutually_exclusive_group(required=True); group.add_argument("--download",action="store_true"); group.add_argument("--archive",type=Path)
    ap.add_argument("--output-dir",type=Path,default=ROOT/"data/generated/europe-5.1.1")
    args=ap.parse_args(); manifest=json.loads(MANIFEST.read_text(encoding="utf-8"))
    archive=args.archive or ROOT/"data/raw/ne_10m_admin_0_countries.zip"
    if args.download:
        import urllib.request
        archive.parent.mkdir(parents=True,exist_ok=True)
        urllib.request.urlretrieve(manifest["download_url"],archive)
    try: run(archive,manifest,args.output_dir)
    except Exception as e: print(f"Europe import failed: {e}",file=sys.stderr); return 1
    return 0
if __name__=="__main__": raise SystemExit(main())
