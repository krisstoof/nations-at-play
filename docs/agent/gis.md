# GIS, imports and licensing

- Record CRS and transform coordinates explicitly (lon/lat order for GeoJSON), handle MultiPolygon, holes, disconnected territories and shared borders. Use suitable projected or geodesic area calculations, never square degrees for density. Preserve original IDs/metadata. Support zoom-dependent detail and spatial lookup when justified. Profile before optimizing.
- Do not use Google Maps assets or bulk-download public OSM tiles. Verify each dataset's specific license, attribution, data year and redistribution terms. Document provenance and import steps. Prefer reproducible imports over committing large/raw datasets. No credentials in repository or logs.
- Test identifiers across countries, absent subdivisions, selection at each zoom level, holes and shared borders.
