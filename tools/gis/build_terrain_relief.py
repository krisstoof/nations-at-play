#!/usr/bin/env python3
"""Reproject offline elevation samples and make the EPSG:3035 relief products."""

import argparse
from contextlib import ExitStack
import hashlib
import json
from pathlib import Path
import shutil
import tempfile
import uuid
import warnings
import zipfile

import numpy as np
import rasterio
from rasterio.io import MemoryFile
from rasterio.errors import NotGeoreferencedWarning
from rasterio.merge import merge
from rasterio.transform import from_origin
from rasterio.warp import reproject, Resampling

from fetch_relief_samples import EAST, NORTH, SOUTH, WEST

TARGET_CRS = "EPSG:3035"
NE_SHA256 = "ff810f5f2747463fd8ffa612b23e5f5e5d593a345218976872b6749610976ab7"
COARSE_BOUNDS = (1_700_000, 1_200_000, 7_600_000, 6_000_000)
DETAIL_BOUNDS = (3_760_000, 2_160_000, 5_760_000, 3_720_000)
TILE_SIZE = 256
PACKAGE_DIRECTORY = Path("data/relief")


def digest(path: Path) -> str:
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def projected_raster(source, transform, crs, bounds, spacing, nodata=None):
    west, south, east, north = bounds
    result = np.full(((north - south) // spacing, (east - west) // spacing), np.nan, np.float32)
    reproject(source, result, src_transform=transform, src_crs=crs, src_nodata=nodata,
              dst_transform=from_origin(west, north, spacing, spacing), dst_crs=TARGET_CRS,
              dst_nodata=np.nan, resampling=Resampling.average)
    return result


def encode_relief(shade: np.ndarray, coverage: np.ndarray) -> np.ndarray:
    weight = np.clip(coverage, 0, 1)
    # Premultiply contrast around neutral so linear filtering at holes stays neutral.
    return np.stack((np.rint(128 + 127 * np.clip(shade, -1, 1) * weight),
                     np.rint(255 * weight), np.zeros_like(weight))).astype(np.uint8)


def hillshade(heights: np.ndarray, spacing: int) -> np.ndarray:
    south, east = np.gradient(heights, spacing)
    altitude = np.deg2rad(40.0)
    azimuth = np.deg2rad(315.0)
    east *= 1.6
    south *= 1.6
    flat = np.sin(altitude)
    illumination = (flat - np.cos(altitude) *
                    (east * np.sin(azimuth) - south * np.cos(azimuth)))
    illumination /= np.sqrt(1 + east**2 + south**2)
    valid = np.isfinite(illumination) & np.isfinite(heights)
    # Taper the transition from Copernicus to the overview in 16 km.
    coverage = valid.astype(np.uint8)
    for _ in range(max(1, 16_000 // spacing) - 1):
        contraction = np.zeros_like(coverage)
        contraction[1:-1, 1:-1] = np.minimum.reduce((
            coverage[:-2, 1:-1], coverage[2:, 1:-1], coverage[1:-1, :-2],
            coverage[1:-1, 2:])) + 1
        coverage = np.where(valid, contraction, 0)
    return encode_relief(np.where(valid, (illumination - flat) * 2.2, 0),
                         coverage / max(1, 16_000 // spacing))


def png_bytes(pixels: np.ndarray) -> bytes:
    # PNG placement lives in the index, rather than a GDAL sidecar.
    with MemoryFile() as output, warnings.catch_warnings():
        warnings.simplefilter("ignore", NotGeoreferencedWarning)
        with output.open(driver="PNG", count=3, width=pixels.shape[2],
                         height=pixels.shape[1], dtype="uint8") as image:
            image.write(pixels)
        return output.read()


def tile_sizes(pixels: np.ndarray, output: Path | None, bounds: tuple, spacing: int) -> dict:
    # One texel on all sides lets adjacent tiles share the same bilinear samples.
    padded = np.pad(pixels, ((0, 0), (1, 1), (1, 1)), mode="edge")
    height, width = pixels.shape[1:]
    records = []
    west, _, _, north = bounds
    if output is not None:
        output.mkdir(parents=True, exist_ok=True)
    for row in range(0, height, TILE_SIZE):
        for column in range(0, width, TILE_SIZE):
            tile = padded[:, row:min(row + TILE_SIZE, height) + 2,
                          column:min(column + TILE_SIZE, width) + 2]
            if tile[1].any():
                payload = png_bytes(tile)
                tile_id = f"{column // TILE_SIZE}-{row // TILE_SIZE}"
                file = f"{tile_id}.png"
                if output is not None:
                    (output / file).write_bytes(payload)
                records.append({
                    "id": tile_id, "file": file, "offset_bytes": 0, "png_bytes": len(payload),
                    "decoded_rgb_bytes": tile.nbytes, "sha256": hashlib.sha256(payload).hexdigest(),
                    "bounds_epsg3035_m": [west + column * spacing,
                                           north - min(row + TILE_SIZE, height) * spacing,
                                           west + min(column + TILE_SIZE, width) * spacing,
                                           north - row * spacing],
                })
    if output is not None:
        index = {"schema_version": 1, "layer": "terrain_relief", "projected_crs": TARGET_CRS,
                 "origin_easting_m": west, "origin_northing_m": north, "y_axis": "south",
                 "spacing_m": spacing, "gutter_px": 1, "tiles": records}
        (output / "index.json").write_text(json.dumps(index, indent=2) + "\n", encoding="utf-8")
    sizes = [record["png_bytes"] for record in records]
    return {"size_px": TILE_SIZE, "gutter_px": 1, "count": len(sizes),
            "total_png_bytes": sum(sizes), "max_png_bytes": max(sizes, default=0)}


def write_level(output: Path, bounds: tuple, spacing: int, pixels: np.ndarray,
                tiles: Path | None) -> dict:
    file = output / f"relief-{spacing}.png.bin"
    payload = png_bytes(pixels)
    file.write_bytes(payload)
    return {"spacing_m": spacing, "bounds_epsg3035_m": bounds, "file": file.name,
            "width": pixels.shape[2], "height": pixels.shape[1],
            "png_bytes": len(payload), "sha256": digest(file),
            "tile_comparison": tile_sizes(pixels, tiles, bounds, spacing)}


def publish_file(source: Path, destination: Path) -> None:
    # Create the file in the destination directory so it inherits access there.
    temporary = destination.with_name(f".{destination.name}.{uuid.uuid4().hex}.tmp")
    try:
        shutil.copyfile(source, temporary)
        temporary.replace(destination)
    finally:
        temporary.unlink(missing_ok=True)


def build(cache: Path, output: Path, lock: dict | None, with_tiles: bool) -> dict:
    natural_earth = cache / "SR_50M.zip"
    if digest(natural_earth) != NE_SHA256:
        raise ValueError("Unexpected Natural Earth Shaded Relief archive SHA-256")
    index = cache / "tileList.txt"
    available = set(index.read_text(encoding="ascii").splitlines())
    wanted = {f"Copernicus_DSM_COG_10_N{lat:02}_00_E{lon:03}_00_DEM"
              for lat in range(SOUTH, NORTH) for lon in range(WEST, EAST)}
    files = [cache / f"{name}.tif" for name in sorted(wanted & available)]
    inputs = {"natural_earth_archive_sha256": NE_SHA256, "copernicus_index_sha256": digest(index),
              "copernicus_overviews_sha256": {file.name: digest(file) for file in files},
              "copernicus_unlisted_geocells": sorted(wanted - available)}
    if lock is not None and lock != inputs:
        raise ValueError("Relief input hashes differ from the committed source lock")
    if not files:
        raise ValueError("No matching Copernicus source samples")
    with rasterio.Env(GDAL_NUM_THREADS="1"), zipfile.ZipFile(natural_earth) as archive:
        with MemoryFile(archive.read("SR_50M.tif")) as tiff, tiff.open() as source:
            coarse = projected_raster(rasterio.band(source, 1), source.transform, source.crs,
                                      COARSE_BOUNDS, 4000)
        levels = [write_level(output, COARSE_BOUNDS, 4000,
                              encode_relief(np.nan_to_num((coarse - 206) / 55), np.isfinite(coarse)),
                              output / "tiles-4000" if with_tiles else None)]
        with ExitStack() as stack:
            geocells = [stack.enter_context(rasterio.open(file)) for file in files]
            if any(cell.crs.to_epsg() != 4326 or cell.count != 1 for cell in geocells):
                raise ValueError("Expected single-band EPSG:4326 elevation geocells")
            elevation, transform = merge(geocells, bounds=(WEST, SOUTH, EAST, NORTH),
                                         res=1 / 450, nodata=np.nan, dtype="float32",
                                         resampling=Resampling.bilinear)
        for spacing in (1000, 500):
            heights = projected_raster(elevation[0], transform, "EPSG:4326",
                                       DETAIL_BOUNDS, spacing, np.nan)
            levels.append(write_level(output, DETAIL_BOUNDS, spacing, hillshade(heights, spacing),
                                      output / f"tiles-{spacing}" if with_tiles else None))
    return {"schema_version": 1, "layer": "terrain_relief", "projected_crs": TARGET_CRS,
            "levels": levels, "inputs": inputs}


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path("data/raw/relief"))
    parser.add_argument("--output", type=Path, default=PACKAGE_DIRECTORY)
    parser.add_argument("--tiles", action="store_true", help="Write the #206 tile comparison products")
    parser.add_argument("--record-inputs", action="store_true",
                        help="Record a new source lock when reviewing a source update")
    args = parser.parse_args()
    if args.tiles and args.output.resolve() == PACKAGE_DIRECTORY.resolve():
        parser.error("--tiles needs a separate output directory from the shipped rasters")
    lock_path = Path("data/manifests/terrain-relief-inputs.json")
    lock = None if args.record_inputs else json.loads(lock_path.read_text(encoding="utf-8"))
    args.output.mkdir(parents=True, exist_ok=True)
    if args.tiles and any((args.output / f"tiles-{level}").exists() for level in (4000, 1000, 500)):
        parser.error("--tiles needs an output directory without previous tile products")
    if args.tiles:
        (args.output / ".gdignore").touch()
    with tempfile.TemporaryDirectory(dir=args.output) as temporary:
        stage = Path(temporary)
        manifest = build(args.cache, stage, lock, args.tiles)
        if args.record_inputs:
            lock_path.write_text(json.dumps(manifest["inputs"], indent=2) + "\n", encoding="utf-8")
        del manifest["inputs"]
        (stage / "index.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
        for level in manifest["levels"]:
            publish_file(stage / level["file"], args.output / level["file"])
            if args.tiles:
                directory = f"tiles-{level['spacing_m']}"
                shutil.copytree(stage / directory, args.output / directory, copy_function=shutil.copyfile)
        publish_file(stage / "index.json", args.output / "index.json")
    print(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
