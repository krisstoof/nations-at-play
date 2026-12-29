#!/usr/bin/env python3
"""Cache Copernicus GLO-30 COG overviews for the European relief pilot."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.request import urlopen

import certifi
import rasterio

BASE = "https://copernicus-dem-30m.s3.eu-central-1.amazonaws.com"
# Alps, Sudetes, Tatras and the Carpathian arc, with room for edge blending.
WEST, SOUTH, EAST, NORTH = 4, 43, 28, 54
OVERVIEW_INDEX = 2


def cache_tile(name: str, cache: Path) -> None:
    target = cache / f"{name}.tif"
    if target.is_file():
        return
    with rasterio.Env(GDAL_DISABLE_READDIR_ON_OPEN="EMPTY_DIR",
                      CURL_CA_BUNDLE=certifi.where(), GDAL_HTTP_MAX_RETRY=3,
                      GDAL_HTTP_TIMEOUT=40):
        with rasterio.open(f"{BASE}/{name}/{name}.tif", overview_level=OVERVIEW_INDEX) as source:
            profile = source.profile
            profile.update(driver="GTiff", compress="deflate")
            profile.pop("interleave", None)
            temporary = target.with_suffix(".partial.tif")
            with rasterio.open(temporary, "w", **profile) as output:
                output.write(source.read(1), 1)
            temporary.replace(target)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=Path("data/raw/relief"))
    args = parser.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    index = args.cache / "tileList.txt"
    if not index.is_file():
        with urlopen(f"{BASE}/tileList.txt", timeout=40) as response:
            index.write_bytes(response.read())
    available = set(index.read_text(encoding="ascii").splitlines())
    wanted = {f"Copernicus_DSM_COG_10_N{lat:02}_00_E{lon:03}_00_DEM"
              for lat in range(SOUTH, NORTH) for lon in range(WEST, EAST)}
    tiles = sorted(wanted & available)
    if not tiles:
        raise ValueError("No matching geocells in the Copernicus index")
    print(f"Caching {len(tiles)} COG overviews ({len(wanted - available)} absent)", flush=True)
    with ThreadPoolExecutor(max_workers=8) as executor:
        for _ in executor.map(lambda name: cache_tile(name, args.cache), tiles):
            pass


if __name__ == "__main__":
    main()
