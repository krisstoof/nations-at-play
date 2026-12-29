#!/usr/bin/env python3
"""Build and read independently compressed offline geometry package chunks."""
from __future__ import annotations

import argparse
from bisect import bisect_left, bisect_right
from collections import defaultdict
import gzip
import hashlib
import json
import math
from pathlib import Path
import struct
import tempfile
import zlib

PACKAGE_SCHEMA_VERSION = 2
MAGIC = b"NAPGEO2\0"
HEADER = struct.Struct("<8sI")


def _canonical(value: object) -> bytes:
    return json.dumps(value, ensure_ascii=False, sort_keys=True,
                      separators=(",", ":"), allow_nan=False).encode("utf-8")


def _sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def _atomic_write(path: Path, content: bytes) -> None:
    temporary_name = None
    try:
        with tempfile.NamedTemporaryFile(dir=path.parent, prefix=f".{path.name}.", suffix=".tmp",
                                         delete=False) as stream:
            temporary_name = stream.name
            stream.write(content)
            stream.flush()
        Path(temporary_name).replace(path)
    finally:
        if temporary_name is not None:
            Path(temporary_name).unlink(missing_ok=True)


def _finite_bounds(value: object) -> bool:
    return (isinstance(value, list) and len(value) == 4
            and all(type(v) in (int, float) and math.isfinite(v) for v in value)
            and value[0] <= value[2] and value[1] <= value[3])


def _point_bounds(values: object) -> list[float] | None:
    if not isinstance(values, list) or len(values) < 4 or len(values) % 2:
        return None
    points = values
    if isinstance(values[0], list):
        points = [axis for point in values if isinstance(point, list) and len(point) == 2
                  for axis in point]
    if len(points) < 4 or len(points) % 2 or any(
            type(v) not in (int, float) or not math.isfinite(v) for v in points):
        return None
    xs, ys = points[0::2], points[1::2]
    return [min(xs), min(ys), max(xs), max(ys)]


def _small_metadata(document: dict) -> dict:
    result = {}
    for key, value in document.items():
        if type(value) in (str, int, float, bool) or value is None:
            result[key] = value
        elif (isinstance(value, list) and len(value) <= 8 and all(
                type(item) in (str, int, float, bool) or item is None for item in value)):
            result[key] = value
    return result


def build_shared_edges(document: dict, quantum_map_units: float = 1e-12) -> dict:
    """Quantize rings, split collinear overlaps at every source vertex, and store edges once."""
    if not math.isfinite(quantum_map_units) or quantum_map_units <= 0:
        raise ValueError("Invalid shared-edge quantization")
    line_ids: dict[tuple[int, int, int], int] = {}
    line_points: list[set[int]] = []
    line_values: list[tuple[int, int, int]] = []
    segments: list[tuple[int, int, int, int]] = []
    ring_rows: list[dict] = []
    point_coordinates: dict[tuple[int, int], tuple[float, float]] = {}
    vertices = 0
    max_error = 0.0
    for region_index, region in enumerate(document.get("regions", [])):
        region_id = region.get("region_id")
        if not isinstance(region_id, str):
            raise ValueError("Invalid region ID for shared boundaries")
        for polygon_index, polygon in enumerate(region.get("polygons", [])):
            rings = [("exterior", 0, polygon.get("exterior", []))]
            rings.extend(("hole", hole_index, hole)
                         for hole_index, hole in enumerate(polygon.get("holes", [])))
            for ring_kind, ring_index, ring in rings:
                if not isinstance(ring, list) or len(ring) < 4 or ring[0] != ring[-1]:
                    raise ValueError(f"Invalid {ring_kind} ring in {region_id}")
                quantized = []
                for point in ring:
                    if (not isinstance(point, list) or len(point) != 2 or any(
                            type(v) not in (int, float) or not math.isfinite(v) for v in point)):
                        raise ValueError(f"Invalid coordinate in {region_id}")
                    q = (round(point[0] / quantum_map_units), round(point[1] / quantum_map_units))
                    quantized.append(q)
                    coordinate = (float(point[0]), float(point[1]))
                    canonical_coordinate = point_coordinates.setdefault(q, coordinate)
                    max_error = max(max_error, math.hypot(
                        coordinate[0] - canonical_coordinate[0],
                        coordinate[1] - canonical_coordinate[1]))
                    vertices += 1
                ring_id = len(ring_rows)
                ring_rows.append({"region_index": region_index, "region_id": region_id,
                                  "polygon_index": polygon_index, "ring_kind": ring_kind,
                                  "ring_index": ring_index, "edges": []})
                segment_count = 0
                for segment_index, (start, end) in enumerate(zip(quantized, quantized[1:])):
                    if start == end:
                        continue
                    dx, dy = end[0] - start[0], end[1] - start[1]
                    divisor = math.gcd(abs(dx), abs(dy))
                    ux, uy = dx // divisor, dy // divisor
                    if ux < 0 or (ux == 0 and uy < 0):
                        ux, uy = -ux, -uy
                    intercept = uy * start[0] - ux * start[1]
                    line_key = (ux, uy, intercept)
                    start_t, end_t = ux * start[0] + uy * start[1], ux * end[0] + uy * end[1]
                    line_id = line_ids.get(line_key)
                    if line_id is None:
                        line_id = len(line_points)
                        line_ids[line_key] = line_id
                        line_points.append(set())
                        line_values.append(line_key)
                    line_points[line_id].update((start_t, end_t))
                    segments.append((line_id, start_t, end_t, ring_id))
                    segment_count += 1
                if segment_count < 3:
                    raise ValueError(f"Quantization collapsed a polygon ring in {region_id}")

    ordered_line_points = [sorted(points) for points in line_points]
    atomic_edge_use_count: dict[tuple[tuple[int, int], tuple[int, int]], int] = defaultdict(int)
    for line_id, start_t, end_t, ring_id in segments:
        ux, uy, intercept = line_values[line_id]
        ordered_t = ordered_line_points[line_id]
        left, right = sorted((start_t, end_t))
        split_t = ordered_t[bisect_left(ordered_t, left):bisect_right(ordered_t, right)]
        if end_t < start_t:
            split_t.reverse()
        denominator = ux * ux + uy * uy
        for first_t, second_t in zip(split_t, split_t[1:]):
            start = ((ux * first_t + uy * intercept) // denominator,
                     (uy * first_t - ux * intercept) // denominator)
            end = ((ux * second_t + uy * intercept) // denominator,
                   (uy * second_t - ux * intercept) // denominator)
            canonical = (start, end) if start < end else (end, start)
            direction = 1 if start < end else -1
            edge_id = hashlib.blake2b(struct.pack("<qqqq", *canonical[0], *canonical[1]),
                                      digest_size=16).hexdigest()
            ring_rows[ring_id]["edges"].append([edge_id, direction])
            atomic_edge_use_count[canonical] += 1
            if atomic_edge_use_count[canonical] > 2:
                raise ValueError("A quantized boundary segment has more than two owners")

    for ring in ring_rows:
        if len(ring["edges"]) < 3:
            raise ValueError(f"Quantization collapsed a polygon ring in {ring['region_id']}")
    rows = [{"edge_id": hashlib.blake2b(struct.pack("<qqqq", *edge[0], *edge[1]),
                                          digest_size=16).hexdigest(),
             "start": list(point_coordinates[edge[0]]),
             "end": list(point_coordinates[edge[1]])}
            for edge in sorted(atomic_edge_use_count)]
    return {"quantum_map_units": quantum_map_units,
            "max_quantization_error_map_units": max_error,
            "max_quantization_error_m": max_error * float(document.get("meters_per_map_unit", 1)),
            "input_vertices": vertices, "unique_edges": len(rows),
            "shared_edges": sum(count > 1 for count in atomic_edge_use_count.values()),
            "edges": rows, "rings": ring_rows}


def _chunks(document: dict) -> list[dict]:
    """Split source JSON by independently useful spatial and LOD units."""
    chunks: list[dict] = []
    shared = None
    rings_by_region: dict[int, dict[int, dict]] = {}
    if document.get("regions") and all(isinstance(row, dict) and "polygons" in row
                                        for row in document["regions"]):
        shared = build_shared_edges(document)
        for ring in shared["rings"]:
            region = rings_by_region.setdefault(ring["region_index"], {}).setdefault(
                ring["polygon_index"], {"rings": []})
            ring_slot = 0 if ring["ring_kind"] == "exterior" else ring["ring_index"] + 1
            while len(region["rings"]) <= ring_slot:
                region["rings"].append([])
            region["rings"][ring_slot] = ring["edges"]
    for region_index, row in enumerate(document.get("regions", [])):
        if not isinstance(row, dict) or not isinstance(row.get("region_id"), str):
            raise ValueError("Invalid geometry region record")
        if not isinstance(row.get("polygons"), list):
            continue
        compact = dict(row)
        compact["polygons"] = [{"edge_rings": rings_by_region[region_index][polygon_index]["rings"]}
                               for polygon_index, _polygon in enumerate(row["polygons"])]
        chunks.append({"layer_id": "administrative_fill", "lod": 0,
                       "chunk_id": row["region_id"], "extent": row.get("bbox"),
                       "payload": compact})
    for row in document.get("components", []):
        if not isinstance(row, dict):
            raise ValueError("Invalid mesh component")
        bounds = row.get("bbox", document.get("context_bounds_map_units", document.get("map_bounds")))
        bounds = bounds or _point_bounds(row.get("vertices"))
        chunks.append({"layer_id": "context_fill", "lod": 0,
                       "chunk_id": str(row.get("component_index", len(chunks))),
                       "extent": bounds, "payload": row})
    for row in document.get("regions", []):
        for component in row.get("components", []):
            chunks.append({"layer_id": "administrative_mesh", "lod": 0,
                           "chunk_id": f"{row['region_id']}:{component.get('component_index', 0)}",
                           "extent": (component.get("bbox") or row.get("bbox")
                                      or _point_bounds(component.get("vertices"))
                                      or document.get("map_bounds")), "payload": component})
    for name in ("country", "administrative"):
        if isinstance(document.get(name), list):
            chunks.append({"layer_id": f"political_{name}", "lod": 0, "chunk_id": name,
                           "extent": (document.get("map_bounds") or _point_bounds(document[name])),
                           "payload": document[name]})
    if isinstance(document.get("neighbors"), list):
        chunks.append({"layer_id": "boundary_neighbors", "lod": 0,
                       "chunk_id": "boundary_neighbors",
                       "extent": document.get("map_bounds", [0, 0, 0, 0]),
                       "payload": document["neighbors"]})
    hydro = document.get("hydrography")
    if isinstance(hydro, list):
        for lod, lines in enumerate(hydro):
            chunks.append({"layer_id": "hydrography", "lod": lod,
                           "chunk_id": "hydrography",
                           "extent": (document.get("map_bounds") or _point_bounds(lines)), "payload": lines})
    if isinstance(document.get("vertices"), list) and isinstance(document.get("lod"), int):
        chunks.append({"layer_id": "shared_admin_boundaries", "lod": document["lod"],
                       "chunk_id": "adm2_boundaries",
                       "extent": document.get("map_bounds") or _point_bounds(document["vertices"]),
                       "payload": {"vertices": document["vertices"],
                                   "vertex_layout": document.get("vertex_layout"),
                                   "source_geometry_sha256": document.get("source_geometry_sha256")}})
    if not chunks:
        raise ValueError("No geometry chunks found")
    if shared is not None:
        tile_size = 500.0
        edge_chunk_size = 2048
        quantum = shared["quantum_map_units"]
        buckets: dict[tuple[int, int], list[dict]] = {}
        edge_rows = shared.pop("edges")
        shared.pop("rings")
        for edge in edge_rows:
            midpoint_x = (edge["start"][0] + edge["end"][0]) * quantum / 2
            midpoint_y = (edge["start"][1] + edge["end"][1]) * quantum / 2
            key = (math.floor(midpoint_x / tile_size), math.floor(midpoint_y / tile_size))
            buckets.setdefault(key, []).append(edge)
        for (tile_x, tile_y), edges in sorted(buckets.items()):
            for batch_index, offset in enumerate(range(0, len(edges), edge_chunk_size)):
                batch = edges[offset:offset + edge_chunk_size]
                xs = [point[0] * quantum for edge in batch for point in (edge["start"], edge["end"])]
                ys = [point[1] * quantum for edge in batch for point in (edge["start"], edge["end"])]
                payload = {"edges": batch}
                chunks.append({"layer_id": "shared_boundaries", "lod": 0,
                               "chunk_id": f"administrative:{tile_x}:{tile_y}:{batch_index}",
                               "extent": [min(xs), min(ys), max(xs), max(ys)],
                               "shared_summary": shared, "payload": payload})
    ids = set()
    for chunk in chunks:
        if not _finite_bounds(chunk["extent"]):
            raise ValueError(f"Invalid or missing extent for {chunk['chunk_id']}")
        key = (chunk["layer_id"], chunk["lod"], chunk["chunk_id"])
        if key in ids:
            raise ValueError(f"Duplicate geometry chunk {key}")
        ids.add(key)
    return chunks


def build_package(documents: dict[str, dict], package_path: Path, manifest_path: Path,
                  *, projected_crs: str, origin_easting_m: float,
                  origin_northing_m: float, meters_per_map_unit: float) -> dict:
    """Write compressed chunks and an offset/size/checksum manifest atomically."""
    if not projected_crs or not all(math.isfinite(v) for v in
                                    (origin_easting_m, origin_northing_m, meters_per_map_unit)):
        raise ValueError("Invalid package coordinate reference")
    if meters_per_map_unit <= 0 or not documents:
        raise ValueError("Package needs documents and a positive scale")
    records: list[dict] = []
    payloads: list[bytes] = []
    source_products: dict[str, dict] = {}
    shared_edge_summary: dict | None = None
    for source_name in sorted(documents):
        document = documents[source_name]
        if not isinstance(document, dict):
            raise ValueError(f"Expected a JSON object in {source_name}")
        canonical_document = _canonical(document)
        metadata = _small_metadata(document)
        source_products[source_name] = {"canonical_json_bytes": len(canonical_document),
                                        "canonical_json_sha256": _sha(canonical_document),
                                        "metadata": metadata}
    geometry_source_hash = source_products.get("map_geometry.json", {}).get("canonical_json_sha256")
    if geometry_source_hash:
        for product_name, field_name in (
                ("map_meshes.json", "source_geometry_sha256"),
                ("map_context_meshes.json", "active_geometry_sha256"),
                ("map_polish_outlines.json", "source_geometry_sha256"),
                ("adm2_borders_lod1.json", "source_geometry_sha256"),
                ("adm2_borders_lod2.json", "source_geometry_sha256")):
            product = source_products.get(product_name)
            if product is not None and product["metadata"].get(field_name) != geometry_source_hash:
                raise ValueError(f"{product_name} {field_name} does not match map_geometry.json")
    chunk_keys: set[tuple[str, str, int, str]] = set()
    chunk_ids: set[str] = set()
    for source_name in sorted(documents):
        document = documents[source_name]
        for chunk in _chunks(document):
            chunk_id = f"{source_name}::{chunk['layer_id']}::lod{chunk['lod']}::{chunk['chunk_id']}"
            raw = _canonical(chunk["payload"])
            compressed = gzip.compress(raw, compresslevel=9, mtime=0)
            if chunk["layer_id"] == "shared_boundaries" and shared_edge_summary is None:
                shared_edge_summary = {key: chunk["shared_summary"][key] for key in (
                    "quantum_map_units", "max_quantization_error_map_units",
                    "max_quantization_error_m", "input_vertices", "unique_edges", "shared_edges")}
            key = (source_name, chunk["layer_id"], chunk["lod"], chunk_id)
            if key in chunk_keys or chunk_id in chunk_ids:
                raise ValueError(f"Duplicate geometry chunk ID {chunk_id}")
            chunk_keys.add(key)
            chunk_ids.add(chunk_id)
            records.append({"source_product": source_name, "layer_id": chunk["layer_id"],
                            "lod": chunk["lod"], "chunk_id": chunk_id,
                            "local_chunk_id": chunk["chunk_id"],
                            "extent": chunk["extent"],
                            "offset_bytes": 0, "compressed_bytes": len(compressed),
                            "uncompressed_bytes": len(raw), "compressed_sha256": _sha(compressed),
                            "sha256": _sha(raw)})
            payloads.append(compressed)
    # Offsets are relative to the payload area after the fixed header.
    offset = HEADER.size
    for record, payload in zip(records, payloads):
        record["offset_bytes"] = offset
        offset += len(payload)
    package_path.parent.mkdir(parents=True, exist_ok=True)
    manifest_path.parent.mkdir(parents=True, exist_ok=True)
    package_bytes = HEADER.pack(MAGIC, PACKAGE_SCHEMA_VERSION) + b"".join(payloads)
    _atomic_write(package_path, package_bytes)
    manifest = {"schema_version": PACKAGE_SCHEMA_VERSION,
                "package_file": package_path.name, "package_bytes": len(package_bytes),
                "package_sha256": _sha(package_bytes), "projected_crs": projected_crs,
                "axis_order": ["easting", "northing"], "y_axis": "south",
                "origin_easting_m": origin_easting_m,
                "origin_northing_m": origin_northing_m,
                "meters_per_map_unit": meters_per_map_unit,
                "source_products": source_products,
                "shared_edge_summary": shared_edge_summary, "chunks": records}
    _atomic_write(manifest_path, _canonical(manifest) + b"\n")
    return manifest


class GeometryPackage:
    """Validate package metadata and read only requested independently packed chunks."""

    def __init__(self, manifest_path: Path):
        self.manifest_path = manifest_path
        self.manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
        if not isinstance(self.manifest, dict) or self.manifest.get("schema_version") != PACKAGE_SCHEMA_VERSION:
            raise ValueError("Unsupported geometry package manifest version")
        products = self.manifest.get("source_products")
        chunks = self.manifest.get("chunks")
        if not isinstance(products, dict) or not isinstance(chunks, list):
            raise ValueError("Invalid geometry package manifest")
        for name, product in products.items():
            if not isinstance(product, dict) or not isinstance(product.get("metadata"), dict) \
                    or not isinstance(product.get("canonical_json_sha256"), str) \
                    or len(product["canonical_json_sha256"]) != 64:
                raise ValueError(f"Invalid source product checksum or metadata: {name}")
        geometry_hash = products.get("map_geometry.json", {}).get("canonical_json_sha256")
        if geometry_hash:
            for name, field in (
                    ("map_meshes.json", "source_geometry_sha256"),
                    ("map_context_meshes.json", "active_geometry_sha256"),
                    ("map_polish_outlines.json", "source_geometry_sha256"),
                    ("adm2_borders_lod1.json", "source_geometry_sha256"),
                    ("adm2_borders_lod2.json", "source_geometry_sha256")):
                if name in products and products[name]["metadata"].get(field) != geometry_hash:
                    raise ValueError(f"{name} {field} does not match map_geometry.json")
        package = manifest_path.parent / self.manifest.get("package_file", "")
        self._file = package.open("rb")
        header = self._file.read(HEADER.size)
        if len(header) != HEADER.size:
            raise ValueError("Truncated geometry package header")
        magic, version = HEADER.unpack(header)
        if magic != MAGIC or version != PACKAGE_SCHEMA_VERSION:
            raise ValueError("Unsupported geometry package version")
        self._size = package.stat().st_size
        if self.manifest.get("package_bytes") != self._size:
            raise ValueError("Geometry package size mismatch")
        self._chunk_index: dict[tuple[str, str, str, int], dict] = {}
        self._lod_index: dict[tuple[str, str, str], dict[int, dict]] = {}
        for row in chunks:
            if not isinstance(row, dict):
                raise ValueError("Invalid geometry chunk identity")
            key = (row.get("source_product"), row.get("layer_id"),
                   row.get("chunk_id"), row.get("lod"))
            if not all(isinstance(value, str) for value in key[:3]) or type(key[3]) is not int:
                raise ValueError("Invalid geometry chunk identity")
            if key in self._chunk_index:
                raise ValueError("Duplicate geometry chunk identity")
            self._chunk_index[key] = row
            lod_key = (key[0], key[1], row.get("local_chunk_id", key[2]))
            if not isinstance(lod_key[2], str):
                raise ValueError("Invalid local geometry chunk ID")
            lod_rows = self._lod_index.setdefault(lod_key, {})
            if key[3] in lod_rows:
                raise ValueError("Duplicate geometry chunk LOD")
            lod_rows[key[3]] = row

    def close(self) -> None:
        self._file.close()

    def read_chunk(self, source_product: str, layer_id: str, chunk_id: str, lod: int = 0) -> object:
        record = self._chunk_index.get((source_product, layer_id, chunk_id, lod))
        if record is None:
            raise ValueError("Missing geometry chunk")
        row = record
        offset, size = row.get("offset_bytes"), row.get("compressed_bytes")
        raw_size = row.get("uncompressed_bytes")
        if type(offset) is not int or type(size) is not int or offset < HEADER.size or size < 1 \
                or offset + size > self._size or type(raw_size) is not int \
                or raw_size < 1 or raw_size > 512 * 1024 * 1024:
            raise ValueError("Invalid geometry chunk bounds")
        self._file.seek(offset)
        compressed = self._file.read(size)
        if _sha(compressed) != row.get("compressed_sha256"):
            raise ValueError("Geometry chunk compressed SHA-256 mismatch")
        try:
            decompressor = zlib.decompressobj(16 + zlib.MAX_WBITS)
            raw = decompressor.decompress(compressed, raw_size + 1)
        except zlib.error as error:
            raise ValueError("Corrupt geometry chunk compression") from error
        if (len(raw) != raw_size or decompressor.unconsumed_tail or not decompressor.eof
                or decompressor.unused_data or _sha(raw) != row.get("sha256")):
            raise ValueError("Geometry chunk size or checksum mismatch")
        try:
            return json.loads(raw)
        except (UnicodeDecodeError, json.JSONDecodeError) as error:
            raise ValueError("Invalid geometry chunk payload") from error

    def read_chunk_or_lower_lod(self, source_product: str, layer_id: str, chunk_id: str,
                                desired_lod: int) -> tuple[object, int]:
        """Return the best available lower-or-equal LOD after a missing/corrupt request."""
        lod_rows = self._lod_index.get((source_product, layer_id, chunk_id), {})
        candidate_records = [row for lod, row in lod_rows.items() if lod <= desired_lod]
        candidate_records.sort(key=lambda row: row["lod"], reverse=True)
        candidates = [row["lod"] for row in candidate_records]
        if not candidates:
            raise ValueError("No available geometry LOD")
        last_error: ValueError | None = None
        for lod in candidates:
            try:
                row = next(item for item in candidate_records if item["lod"] == lod)
                return self.read_chunk(source_product, layer_id, row["chunk_id"], lod), lod
            except ValueError as error:
                last_error = error
        raise ValueError(f"No valid geometry LOD: {last_error}")

    def __enter__(self) -> "GeometryPackage":
        return self

    def __exit__(self, *_: object) -> None:
        self.close()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input-dir", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--manifest", type=Path, required=True)
    parser.add_argument("--projected-crs", required=True)
    parser.add_argument("--origin-easting-m", type=float, required=True)
    parser.add_argument("--origin-northing-m", type=float, required=True)
    parser.add_argument("--meters-per-map-unit", type=float, default=1000)
    args = parser.parse_args()
    docs = {}
    for name in ("map_geometry.json", "map_meshes.json", "map_context_meshes.json",
                 "map_polish_outlines.json", "adm2_borders_lod1.json", "adm2_borders_lod2.json"):
        path = args.input_dir / name
        if path.is_file():
            docs[name] = json.loads(path.read_text(encoding="utf-8"))
    manifest = build_package(docs, args.output, args.manifest,
                             projected_crs=args.projected_crs,
                             origin_easting_m=args.origin_easting_m,
                             origin_northing_m=args.origin_northing_m,
                             meters_per_map_unit=args.meters_per_map_unit)
    print(json.dumps({"package_bytes": manifest["package_bytes"],
                      "chunks": len(manifest["chunks"]),
                      "shared_edge_summary": manifest["shared_edge_summary"],
                      "sha256": manifest["package_sha256"]}, indent=2))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
