#!/usr/bin/env python3
"""Build and read independently compressed offline geometry package chunks."""
from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import math
from pathlib import Path
import struct
import tempfile
import zlib

PACKAGE_SCHEMA_VERSION = 1
MAGIC = b"NAPGEO1\0"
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


def build_shared_edges(document: dict, quantum_map_units: float = 1e-6) -> dict:
    """Quantize polygon rings and store each undirected segment once with directed owners."""
    if not math.isfinite(quantum_map_units) or quantum_map_units <= 0:
        raise ValueError("Invalid shared-edge quantization")
    edges: dict[tuple[tuple[int, int], tuple[int, int]], list[dict]] = {}
    vertices = 0
    max_error = 0.0
    for region in document.get("regions", []):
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
                    max_error = max(max_error, math.hypot(
                        point[0] - q[0] * quantum_map_units,
                        point[1] - q[1] * quantum_map_units))
                    vertices += 1
                for segment_index, (start, end) in enumerate(zip(quantized, quantized[1:])):
                    if start == end:
                        continue
                    canonical = (start, end) if start < end else (end, start)
                    edges.setdefault(canonical, []).append({
                        "region_id": region_id, "polygon_index": polygon_index,
                        "ring_kind": ring_kind, "ring_index": ring_index,
                        "segment_index": segment_index,
                        "direction": 1 if start < end else -1,
                    })
    if any(len(references) > 2 for references in edges.values()):
        raise ValueError("A quantized boundary segment has more than two owners")
    rows = [{"start": list(start), "end": list(end),
             "references": sorted(refs, key=lambda row: (row["region_id"], row["polygon_index"],
                                                          row["ring_kind"], row["ring_index"]))}
            for (start, end), refs in sorted(edges.items())]
    return {"quantum_map_units": quantum_map_units,
            "max_quantization_error_map_units": max_error,
            "max_quantization_error_m": max_error * float(document.get("meters_per_map_unit", 1)),
            "input_vertices": vertices, "unique_edges": len(rows),
            "shared_edges": sum(len(row["references"]) == 2 for row in rows),
            "edges": rows}


def _chunks(document: dict) -> list[dict]:
    """Split source JSON by independently useful spatial and LOD units."""
    chunks: list[dict] = []
    for row in document.get("regions", []):
        if not isinstance(row, dict) or not isinstance(row.get("region_id"), str):
            raise ValueError("Invalid geometry region record")
        if not isinstance(row.get("polygons"), list):
            continue
        chunks.append({"layer_id": "administrative_fill", "lod": 0,
                       "chunk_id": row["region_id"], "extent": row.get("bbox"),
                       "payload": row})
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
    if document.get("regions") and all(isinstance(row, dict) and "polygons" in row
                                        for row in document["regions"]):
        shared = build_shared_edges(document)
        tile_size = 500.0
        quantum = shared["quantum_map_units"]
        buckets: dict[tuple[int, int], list[dict]] = {}
        for edge in shared.pop("edges"):
            midpoint_x = (edge["start"][0] + edge["end"][0]) * quantum / 2
            midpoint_y = (edge["start"][1] + edge["end"][1]) * quantum / 2
            key = (math.floor(midpoint_x / tile_size), math.floor(midpoint_y / tile_size))
            buckets.setdefault(key, []).append(edge)
        for (tile_x, tile_y), edges in sorted(buckets.items()):
            xs = [point[0] * quantum for edge in edges for point in (edge["start"], edge["end"])]
            ys = [point[1] * quantum for edge in edges for point in (edge["start"], edge["end"])]
            payload = {**shared, "edges": edges}
            chunks.append({"layer_id": "shared_boundaries", "lod": 0,
                           "chunk_id": f"administrative:{tile_x}:{tile_y}",
                           "extent": [min(xs), min(ys), max(xs), max(ys)],
                           "payload": payload})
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
        for chunk in _chunks(document):
            raw = _canonical(chunk["payload"])
            compressed = gzip.compress(raw, compresslevel=9, mtime=0)
            if chunk["layer_id"] == "shared_boundaries" and shared_edge_summary is None:
                shared_edge_summary = {key: chunk["payload"][key] for key in (
                    "quantum_map_units", "max_quantization_error_map_units",
                    "max_quantization_error_m", "input_vertices", "unique_edges", "shared_edges")}
            records.append({"source_product": source_name, "layer_id": chunk["layer_id"],
                            "lod": chunk["lod"], "chunk_id": chunk["chunk_id"],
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

    def close(self) -> None:
        self._file.close()

    def read_chunk(self, layer_id: str, chunk_id: str, lod: int = 0) -> object:
        matches = [row for row in self.manifest.get("chunks", [])
                   if row.get("layer_id") == layer_id and row.get("chunk_id") == chunk_id
                   and row.get("lod") == lod]
        if len(matches) != 1:
            raise ValueError("Missing or ambiguous geometry chunk")
        row = matches[0]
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

    def read_chunk_or_lower_lod(self, layer_id: str, chunk_id: str,
                                desired_lod: int) -> tuple[object, int]:
        """Return the best available lower-or-equal LOD after a missing/corrupt request."""
        candidates = sorted({row.get("lod") for row in self.manifest.get("chunks", [])
                             if row.get("layer_id") == layer_id and row.get("chunk_id") == chunk_id
                             and type(row.get("lod")) is int and row["lod"] <= desired_lod},
                            reverse=True)
        if not candidates:
            raise ValueError("No available geometry LOD")
        last_error: ValueError | None = None
        for lod in candidates:
            try:
                return self.read_chunk(layer_id, chunk_id, lod), lod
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
