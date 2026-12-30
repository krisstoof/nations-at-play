# European ADM1 coverage — issue #222

## Scope and status

This delivery extends the current European map slice with Belarus, Lithuania, Russia and Ukraine. Together with the existing Czech, German and Slovak source products, the neighboring package contains 165 units in seven countries. Of these, 141 intersect the map window and are rendered. Poland keeps its 16 PRG ADM1 units. The map exposes 157 in-view ADM1 regions and 43 ADM0 fallback regions, for 200 rendered region IDs. The source identity registry retains all 181 registered ADM1 units, including the 24 Russian units outside the map window.

The coverage ledger has one row for each of the 51 catalog countries. Eight have ADM1 geometry, including Poland; 43 are marked `no_data` because this batch has no accepted source for them. That status does not mean the country lacks administrative divisions. Those countries keep their Natural Earth ADM0 geometry. Issue #222 remains open for later data batches.

## Sources and identity

Natural Earth 5.1.1 supplies the new BY, LT, RU and UA geometry, with public-domain terms and the source attribution recorded in the manifests and coverage ledger. Natural Earth ISO 3166-2 codes identify Belarus, Russia and Ukraine. NUTS 2024 codes identify the existing Czech, German, Lithuanian and Slovak units. Natural Earth does not publish an exact boundary date for this release, so its ADM1 geometry references remain undated; the domain validator permits that only for Natural Earth ADM1 sources. Registry rows retain source names and territorial notes. Crimea and Sevastopol retain the source's de facto Russian assignments and are marked `de_facto_disputed`; this is a source-data note, not a sovereignty determination.

All 85 Russian units remain in the ADM1 source product. Sixty-one intersect the Europe map window; 24 are outside it and remain in the source audit rather than the rendered resource. The generated country resources and meshes total 9,972,117 bytes. The 51-row ledger records per-country source counts, hashes, identity dates where published, licenses, attribution and ADM0 fallback provenance.

## Geometry and runtime

ADM1 is compared with pinned Natural Earth Europe LOD1 before reconciliation: the maximum measured boundary Hausdorff distance is 8,479.635 m and the largest symmetric-difference ratio is 0.00344581, within the 10 km and 2% limits. Reconciliation against the fixed display ADM0 uses a separate 20 km, 2% PRG seam envelope. The largest final boundary deviation is 59.055452 m, within 125 m; the ADM0 targets do not change.

The seven countries load from separate geometry and mesh resources. Imported geometry adds no simulation region IDs, population or campaign readiness. The 16 Polish ADM1 IDs remain the active simulation set, and save compatibility keys are unchanged. GDD §03.2 governs the distinction between mapped ADM1 data and fallback ADM0; GDD §03.10.4 governs the political map treatment.

The neutral context mesh subtracts the active in-view neighboring ADM1 geometry, while retaining neutral context outside the map window. It contains 12,941 components and 23,132 triangles. Components below the 1 m² mesh threshold are counted and audited; this build omits 18 components totaling 0.704767 m².

## UI adjustment

The top-bar row now expands across the available width so the “Menu gry” control reaches the right edge. The UI layout suite checks its right margin at five window sizes.

## Validation

Full offline validation passed: 57 Godot suites and 144 Python GIS tests, with no failures. The Python runner regression suite passed 61 tests. The composite-map suite passed 343 checks, including validation of Russian source identities outside the map window; the top-bar layout suite passed 109 checks across five window sizes. PR validation and the Windows release workflow also run the exported PCK probe, which expects 200 rendered region IDs and the seven neighboring ADM1 resources.
