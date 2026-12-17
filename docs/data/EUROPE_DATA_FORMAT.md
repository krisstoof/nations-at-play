# European ADM0 dataset

Source version 5.1.1 is Natural Earth's 1:10m Admin 0 Countries release. The official download page reports 258 world features and describes the default boundaries as de facto, according to control. It distinguishes countries from map units, which can represent overseas regions. The imported Europe subset follows the source `CONTINENT=Europe` field. This is a dataset inclusion rule, not a sovereignty decision. The source convention is retained in metadata. ISO alpha-2 is the country ID where available. The project registry records explicit exceptions for France (`FRA` → `FR`), Norway (`NOR` → `NO`) and Kosovo (`KOS` → `XK`). The alpha-3 value falls back to Natural Earth's `ADM0_A3` for those rows.

## Source review

Natural Earth is selected for this first rendering dataset because its 1:10m ADM0 release has a versioned, direct archive, global coverage, ISO fields and a public-domain dedication. Its country layer represents de facto boundaries by default. It includes Greenland separately and the source page directs users needing overseas regions as distinct features to map units. Its feature count and political convention are explicit, though coastline and boundary detail is cartographic rather than a legal cadastral authority.

Eurostat GISCO offers European countries in multiple coordinate systems and useful European-focused geometry, with official European Commission reuse terms and attribution requirements. Its geographic scope makes it less direct as the later global source. geoBoundaries provides administrative hierarchy by country and level, but the API requires preserving each source boundary's license and attribution, which varies and may be CC-BY-compatible or ODbL. That per-country variation complicates a single reproducible ADM0 package. We can use either source later for country-local ADM1/ADM2, after recording its release, license and local identifiers.

References: [Natural Earth 1:10m cultural vectors](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/), [Natural Earth terms](https://www.naturalearthdata.com/about/terms-of-use/), [Eurostat GISCO countries](https://ec.europa.eu/eurostat/web/gisco/geodata/administrative-units/countries), [geoBoundaries API and license notes](https://www.geoboundaries.org/api).

Natural Earth data is public domain. The project keeps the requested attribution in generated metadata. See [Natural Earth downloads](https://www.naturalearthdata.com/downloads/10m-cultural-vectors/) and [public domain terms](https://www.naturalearthdata.com/about/terms-of-use/). The verified archive digest and URL are in [the manifest](../../data/manifests/natural-earth-europe-5.1.1.json).

The source coordinates remain geographic EPSG:4326 in each per-country geometry file. Render products use versioned JSON feature collections in EPSG:3035 so planar simplification distances are metres. These projected JSON products are not RFC 7946 GeoJSON. EPSG:3035 is a Europe projection and must not be mixed with PRG's EPSG:2180 coordinates. Reproject from preserved source geometry for a future global projection.

Run `python tools/gis/import_europe.py --download` to explicitly download and import, or `python tools/gis/import_europe.py --archive data/raw/ne_10m_admin_0_countries.zip` offline. Products are versioned under `data/generated/europe-5.1.1/`. `countries.json` contains stable country IDs and per-country geometry paths. `spatial_index.json` contains EPSG:3035 bounds. `boundaries_lod0.json`, `boundaries_lod1.json`, and `boundaries_lod2.json` provide continent, country, and close-view geometry. No population or economic facts are included. ADM1 and ADM2 availability is explicitly false until licensed country-specific sources and local identifier registries are added.

The archive is excluded from version control. The import report records source and product sizes, elapsed time, Python traced peak memory, geometry counts and triangle counts. Geometry is stored per country in `geometry/<ID>.json`, while mesh products are split into one file per LOD. This allows loaders to request country geometries on demand. The importer validates the source as a shared-edge coverage and simplifies country polygons together to preserve shared borders. Per-country mesh triangles are constrained to the source polygon, including holes.

This import does not alter the main game scene. The playable Poland ADM1 interface, scenario initialization and save format remain unchanged. The European products are available for later renderer integration, but this PR adds no European selection or administrative zoom behavior.

## Save compatibility

No campaign state, save schema, compatibility fingerprint, or serialization path changes in this PR. Existing `poland-2025` saves keep their current compatibility and load behavior. European boundary products are immutable source-map assets and are not written into campaign saves.

## First import measurement

Measured on Windows, Python 3.12.13, Shapely 2.2.0, pyproj 3.8.0, Natural Earth 5.1.1 archive (4,930,492 bytes). One offline import took 16.755 s, produced 24,388,088 bytes, and peaked at 113,590,691 bytes of Python-traced memory. The selected Europe subset contains 51 country features, 799 polygon parts and 119,910 source vertices. LOD0/LOD1/LOD2 have 5,438/29,573/119,910 vertices and 3,044/27,179/117,516 constrained triangles. Traced Python memory excludes native GEOS allocations and is therefore a lower bound for process peak memory. Recreate with `python tools/gis/import_europe.py --archive data/raw/ne_10m_admin_0_countries.zip`.
