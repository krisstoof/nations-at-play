# European ADM1 coverage — issue #222

## Scope and status

This delivery extends the current European map slice with Belarus, Lithuania, Russia and Ukraine. Together with the existing Czech, German and Slovak source products, the neighboring package contains 165 units in seven countries. Of these, 141 intersect the map window and are rendered. Poland keeps its 16 PRG ADM1 units. The map exposes 157 in-view ADM1 regions and 43 ADM0 fallback regions, for 200 rendered region IDs. The source identity registry retains all 181 registered ADM1 units, including the 24 Russian units outside the map window.

The coverage ledger has one row for each of the 51 catalog countries. Eight have ADM1 geometry, including Poland; 43 are marked `no_data` because this batch has no accepted source for them. That status does not mean the country lacks administrative divisions. Those countries keep their Natural Earth ADM0 geometry. Issue #222 remains open for later data batches.

## Sources and identity

Natural Earth 5.1.1 supplies the new BY, LT, RU and UA geometry, with public-domain terms and the source attribution recorded in the manifests and coverage ledger. Natural Earth ISO 3166-2 codes identify Belarus, Russia and Ukraine. NUTS 2024 codes identify the existing Czech, German, Lithuanian and Slovak units. Natural Earth does not publish an exact boundary date for this release, so its ADM1 geometry references remain undated; the domain validator permits that only for Natural Earth ADM1 sources. Registry rows retain source names and territorial notes. Crimea and Sevastopol retain the source's de facto Russian assignments and are marked `de_facto_disputed`; this is a source-data note, not a sovereignty determination.

The catalog's `identity_code` is canonical; Natural Earth's original `adm1_code`, `iso_3166_2` and names remain in source metadata. [`ADM1_IDENTITY_EXCEPTIONS.csv`](../data/ADM1_IDENTITY_EXCEPTIONS.csv) explicitly maps the two Natural Earth Moscow records: city `RUS-2365` (`RU-MOS` source code) to canonical `RU-MOW`, and Moscow Oblast `RUS-2364` (`RU-MOW` source code) to canonical `RU-MOS`. The importer applies only these exact registered exceptions and retains all other general consistency checks.

The 127 new BY/LT/RU/UA units were checked for code, local name and administrative type. Belarus has six `voblast` regions and Minsk city; Lithuania has ten `apskritis` counties; Russia's source set contains the registered republic, krai, oblast, autonomous area and federal city types; Ukraine has 24 oblasts and Kyiv city. The fixes include `RU-SA` as `republic` named `Республика Саха (Якутия)`, `RU-KAM` and `RU-ZAB` as `krai`, and `UA-32` as `Київська область`. Checks also pin BY's Minsk city/oblast types and the Moscow code pair. Reference classifications: [Belarus territorial units (UNECE)](https://unece.org/DAM/hlm/prgm/cph/countries/belarus/CPBelarus.e.pdf#page=17), [Lithuanian Statistics Portal](https://osp.stat.gov.lt/en/lietuvos-regionai-2023/lietuvos-suskirstymas), [GOST 7.67-2024 catalogue](https://protect.gost.ru/gost?month=0&page=37&search=&year=0), [GOST 7.67-2024 text](https://gostnorm.ru/gost/gost-767-2024), and [Kyiv Oblast Administration](https://koda.gov.ua/kiivshhina/pro-oblast/pasport-kyyivskoyi-oblasti/).

All 85 Russian units remain in the ADM1 source product. Sixty-one intersect the Europe map window; 24 are outside it and remain in the source audit rather than the rendered resource. The generated country resources and meshes total 9,972,117 bytes. The 51-row ledger records per-country source counts, hashes, identity dates where published, licenses, attribution and ADM0 fallback provenance.

## Geometry and runtime

ADM1 is compared with pinned Natural Earth Europe LOD1 before reconciliation: the maximum measured boundary Hausdorff distance is 8,479.635 m and the largest symmetric-difference ratio is 0.00344581, within the 10 km and 2% limits. Reconciliation against the fixed display ADM0 uses a separate 20 km, 2% PRG seam envelope. The largest final boundary deviation is 59.055452 m, within 125 m; the ADM0 targets do not change.

The seven countries load from separate geometry and mesh resources. Imported geometry adds no simulation region IDs, population or campaign readiness. The 16 Polish ADM1 IDs remain the active simulation set, and save compatibility keys are unchanged. GDD §03.2 governs the distinction between mapped ADM1 data and fallback ADM0; GDD §03.10.4 governs the political map treatment.

The neutral context mesh subtracts the active in-view neighboring ADM1 geometry, while retaining neutral context outside the map window. It contains 12,941 components and 23,132 triangles. Components below the 1 m² mesh threshold are counted and audited; this build omits 18 components totaling 0.704767 m².

### Startup and ADM1 loading measurements

The measurement harness `tests/data/run_composite_map_runtime_tests.gd` starts a fresh headless Godot process against the regenerated composite map. Four runs used Godot 4.8.stable (Windows, Steam build) and the same PRG plus Europe package. Startup ends when the main scene reports initialized map data; “first frame” is the first `process_frame` after that. The country route zooms into Germany, visits Portugal, then returns to Germany. First load and return times cover the synchronous camera update and renderer work through `restore_view()`.

| Measure | Median | Range |
| --- | ---: | ---: |
| Main scene ready | 4,428.350 ms | 4,379.168–4,758.989 ms |
| First frame after ready | 4,433.109 ms | 4,383.555–4,766.449 ms |
| First Germany ADM1 package load | 2,912.605 ms | 2,848.540–3,088.198 ms |
| Return to visited Germany from Portugal | 3.461 ms | 0.620–6.104 ms |

Godot static memory was stable across all four runs: 251,295,594 bytes at readiness (239.7 MiB), 740,242,670 bytes peak at startup (705.7 MiB), 260,875,162 bytes after first ADM1 load (248.7 MiB), and 260,880,150 bytes after returning to Germany (248.7 MiB). The full offline runner prints each `EUROPE_ADM1_RUNTIME` JSON measurement record.

## UI adjustment

The top-bar row now expands across the available width so the “Menu gry” control reaches the right edge. The UI layout suite checks its right margin at five window sizes.

## Validation

Full offline validation passed: 54 Godot suites, 146 Python GIS tests and 61 Python runner regression tests, with no failures (`Summary: PASS 58 | FAIL 0 | SKIP 0`). The composite-map suite passed 343 checks, the renderer suite passed 219, and the top-bar layout suite passed 109 checks across five window sizes. PR validation and the Windows release workflow run the exported PCK probe, which checks 200 rendered region IDs, 16 simulated regions and all seven neighboring ADM1 resources.
