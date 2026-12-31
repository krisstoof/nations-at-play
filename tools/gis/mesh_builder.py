"""Offline indexed CDT meshes. Coordinates and tolerances here are in map units (km)."""
import math
from time import perf_counter

import numpy as np
import shapely as sh

from tools.gis.geometry_validation import require, validate

AREA_EPS = 1e-7  # 0.1 projected m²
POSITION_EPS = 0.00005  # 5 cm at the scale of the Polish map
MIN_FACE_AREA = 1e-11  # 0.00001 m²; smaller faces are below useful render precision


def cross(points):
    a = points[:, 1] - points[:, 0]
    b = points[:, 2] - points[:, 0]
    return a[:, 0]*b[:, 1] - a[:, 1]*b[:, 0]


def verify_coverage(polygon, triangles, area_epsilon=AREA_EPS):
    """Check the indexed reconstruction, not just GEOS's initial output."""
    require(len(triangles) and np.isfinite(triangles).all(), "Missing or non-finite triangles")
    require((cross(triangles) > 0).all(), "Degenerate or reversed triangle")
    faces = sh.polygons(triangles)
    require(sh.is_valid(faces).all() and sh.coverage_is_valid(faces), "Overlap or unmatched edges")
    union = sh.coverage_union_all(faces)
    parts = sh.get_parts(union)
    require(union.is_valid and len(parts) and
            (sh.get_type_id(parts) == sh.GeometryType.POLYGON).all(), "Invalid component union")
    delta = max(union.symmetric_difference(polygon).area,
                abs(math.fsum(sh.area(faces)) - polygon.area))
    # Removing a sub-resolution face can split a component or open a tiny hole;
    # the symmetric-difference check keeps that loss inside the existing budget.
    require(delta <= area_epsilon, f"Coverage deviation {delta} km²")
    return delta


def pack_batches(points, indices):
    """Use one origin for the bulk, then rebase only faces unsafe in float32."""
    face_areas = cross(points[indices]) * 0.5
    indices = indices[face_areas >= MIN_FACE_AREA]
    require(len(indices), "No faces remain after removing sub-resolution triangles")
    pending = indices
    batches, ordered = [], []
    origin = np.zeros(2)
    max_error = 0.0
    unsafe = 0
    collapsed = 0
    while len(pending):
        local = (points - origin).astype(np.float32)
        used = np.unique(pending)
        _, inverse, counts = np.unique(local[used], axis=0, return_inverse=True, return_counts=True)
        duplicates = used[counts[inverse.ravel()] > 1]
        local_faces = local[pending]
        ok = (cross(local_faces) > 0) & (cross(local_faces.astype(float)) > 0)
        if duplicates.size:
            ok &= ~np.isin(pending, duplicates).any(axis=1)
        if not ordered and not origin.any():
            unsafe = int((~ok).sum())
            collapsed = int(len(used) - len(counts))
        if not ok.any():
            candidates = []
            sample_positions = sorted({0, len(pending) // 4, len(pending) // 2,
                                       (3 * len(pending)) // 4, len(pending) - 1})
            for sample_position in sample_positions:
                vertices = points[pending[sample_position]]
                candidates.append(vertices.mean(axis=0).astype(np.float32).astype(float))
                candidates.extend(point.astype(np.float32).astype(float) for point in vertices)
            best = None
            best_count = 0
            seen = []
            for candidate in candidates:
                if np.array_equal(candidate, origin) or any(np.array_equal(candidate, prior) for prior in seen):
                    continue
                seen.append(candidate)
                candidate_local = (points - candidate).astype(np.float32)
                candidate_used = np.unique(pending)
                _, candidate_inverse, candidate_counts = np.unique(
                    candidate_local[candidate_used], axis=0, return_inverse=True, return_counts=True)
                candidate_duplicates = candidate_used[candidate_counts[candidate_inverse.ravel()] > 1]
                candidate_faces = candidate_local[pending]
                candidate_ok = (cross(candidate_faces) > 0) \
                    & (cross(candidate_faces.astype(float)) > 0)
                if candidate_duplicates.size:
                    candidate_ok &= ~np.isin(pending, candidate_duplicates).any(axis=1)
                safe_count = int(candidate_ok.sum())
                if safe_count > best_count:
                    best = (candidate, candidate_local, candidate_ok)
                    best_count = safe_count
            if best is not None:
                origin, local, ok = best
            else:
                individually_packed = []
                still_pending = []
                for face in pending:
                    face_points = points[face]
                    face_origins = [face_points.mean(axis=0).astype(np.float32).astype(float)]
                    face_origins.extend(point.astype(np.float32).astype(float) for point in face_points)
                    packed = False
                    for face_origin in face_origins:
                        local_face = (face_points - face_origin).astype(np.float32)
                        if cross(local_face.reshape(1, 3, 2))[0] <= 0:
                            continue
                        displacement = local_face.astype(float) + face_origin - face_points
                        error = float(np.linalg.norm(displacement, axis=1).max())
                        if error > POSITION_EPS:
                            continue
                        individually_packed.append((face.copy(), face_origin, error))
                        packed = True
                        break
                    if not packed:
                        still_pending.append(face)
                for face, face_origin, error in individually_packed:
                    ordered.append(face.reshape(1, 3))
                    batches.append(dict(origin=face_origin.tolist(), index_count=3))
                    max_error = max(max_error, error)
                if individually_packed:
                    if not still_pending:
                        break
                    pending = np.asarray(still_pending, dtype=indices.dtype)
                    origin = points[pending[0]].mean(axis=0).astype(np.float32).astype(float)
                    continue
        if ok.any():
            good = pending[ok]
            ids = np.unique(good)
            displacement = local[ids].astype(float) + origin - points[ids]
            error = float(np.linalg.norm(displacement, axis=1).max())
            require(error <= POSITION_EPS, f"Float32 displacement {error} km")
            max_error = max(max_error, error)
            ordered.append(good)
            batches.append(dict(origin=origin.tolist(), index_count=good.size))
        remaining = pending[~ok]
        if len(remaining):
            center = points[remaining[0]].mean(axis=0).astype(np.float32).astype(float)
            if not ok.any() and np.array_equal(origin, center):
                remainder_area = math.fsum((cross(points[pending]) * 0.5).tolist())
                require(ordered and remainder_area <= AREA_EPS,
                        f"Cannot preserve float32 triangles; unrendered area {remainder_area} km²")
                break
            origin = center
        pending = remaining
    return np.concatenate(ordered), batches, max_error, unsafe, collapsed


def component(part, index, key, area_epsilon=AREA_EPS):
    polygon = validate(key, sh.Polygon(part["exterior"], part["holes"]))
    started = perf_counter()
    faces = sh.get_parts(sh.constrained_delaunay_triangles(polygon))
    elapsed = perf_counter() - started
    started = perf_counter()
    require(len(faces) and (sh.get_type_id(faces) == sh.GeometryType.POLYGON).all()
            and (sh.get_num_coordinates(faces) == 4).all() and sh.is_valid(faces).all(),
            f"{key}: expected triangular faces")
    coords = sh.get_coordinates(faces).reshape(-1, 4, 2)[:, :3]
    # Positive numeric cross product is clockwise on the Y-down canvas.
    flip = cross(coords) < 0
    coords[flip] = coords[flip, ::-1]
    points, inverse = np.unique(coords.reshape(-1, 2), axis=0, return_inverse=True)
    indices = inverse.reshape(-1, 3)
    # Rotate to smallest index and sort faces independently of GEOS enumeration.
    rotate = (indices.argmin(axis=1)[:, None] + np.arange(3)) % 3
    indices = np.take_along_axis(indices, rotate, axis=1)
    indices = indices[np.lexsort(indices.T[::-1])]
    require((cross(points[indices]) > 0).all(), f"{key}: degenerate face")
    try:
        indices, batches, error, unsafe, collapsed = pack_batches(points, indices)
    except ValueError as exc:
        raise ValueError(f"{key}: {exc}") from exc
    require(indices.size % 3 == 0 and indices.min() >= 0 and indices.max() < len(points), "Index range")
    delta = verify_coverage(polygon, points[indices], area_epsilon)
    mesh = dict(component_index=index, vertices=points.ravel().tolist(),
                indices=indices.ravel().tolist(), batches=batches)
    stats = dict(components=1, holes=len(polygon.interiors), input_positions=sh.get_num_coordinates(polygon).item(),
                 vertices=len(points), triangles=len(indices), indices=indices.size, batches=len(batches),
                 unsafe_global_faces=unsafe, collapsed_global_vertices=collapsed,
                 max_displacement_m=error*1000, max_deviation_m2=delta*1e6,
                 triangulation_seconds=elapsed, validation_seconds=perf_counter()-started)
    return mesh, stats


def summarize(rows):
    return {key: (max if key.startswith("max_") else sum)(row[key] for row in rows) for key in rows[0]}


def build_meshes(data, checksum):
    started = perf_counter()
    require(hasattr(sh, "constrained_delaunay_triangles") and sh.geos_version >= (3, 12, 0),
            "Need constrained Delaunay and coverage validation in Shapely 2.1+ / GEOS 3.12+")
    header = {k: v for k, v in data.items() if k not in ("regions", "schema_version")}
    regions, stats = [], {}
    for region in sorted(data["regions"], key=lambda r: r["region_id"]):
        key = region["region_id"]
        require(key not in stats and region["polygons"], f"{key}: duplicate or empty")
        parts, measurements = [], []
        for i, part in enumerate(region["polygons"]):
            mesh, values = component(part, i, f"{key}/{i}")
            parts.append(mesh)
            measurements.append(values)
        regions.append(dict(region_id=key, components=parts))
        stats[key] = summarize(measurements)
    require(regions, "Empty map")
    result = dict(**header, mesh_schema_version=1, geometry_schema_version=data["schema_version"],
                  source_geometry_sha256=checksum, regions=regions)
    report = dict(**summarize(list(stats.values())), regions=len(regions), per_region=stats,
                  generation_seconds=perf_counter()-started, validation_status="passed",
                  position_limit_m=POSITION_EPS*1000, area_limit_m2=AREA_EPS*1e6)
    return result, report
