# Save stall benchmark for issue #146

## Workload and setup

The focused benchmark runs the same fixture three times per revision. It uses
the production simulation, save service, repository, save panel and event
journal with a synthetic 16-region campaign. Sixteen investment orders start
on one day; two later rounds finish on days 30, 60, 65 and 95, producing 48
reports. The benchmark saves with 16 active orders, at 32 completed projects,
and after all 48 projects finish. It checks a 0.5 days/second level-2 clock
and a 3 days/second level-4 maximum-speed clock, manual/quick/exit/month-close
saves, ten autosaves and rotation of the eleventh. It restores the 32- and 48-report
saves and continues the 32-report save for one day.

Both revisions were measured on the same Windows 10 Home 26H2 machine with
Godot 4.8-stable.steam.6b1d9928d, Ryzen 9 8940HX, 32 logical processors,
23.1 GiB RAM and an RTX 5060 Laptop GPU. Windows results used the native
OpenGL 3 renderer at 1280x720; headless results used Godot's headless display.
The project has no configured application version, so commit SHA and Godot
version identify the measured build.

## Three-run medians and worst runs

Times are milliseconds. Each cell is `median / worst` across three runs.

| Stage | Headless before | Headless after | Windows before | Windows after |
|---|---:|---:|---:|---:|
| Save after 48 reports | 161.706 / 164.458 | 43.679 / 44.925 | 157.671 / 158.693 | 101.607 / 117.388 |
| Month-close autosave | 142.467 / 159.690 | 44.151 / 46.217 | 160.866 / 166.288 | 98.760 / 120.319 |
| Eleventh autosave including rotation | 341.188 / 376.669 | 42.680 / 45.223 | 328.964 / 338.004 | 99.291 / 101.378 |
| Catalog scan after rotation | 234.740 / 258.432 | 12.390 / 12.751 | 206.183 / 232.623 | 14.883 / 14.968 |
| Save panel refresh after rotation | 1,272.148 / 1,274.359 | 64.718 / 72.873 | 1,014.795 / 1,090.956 | 89.922 / 93.415 |

On Windows, thumbnail capture took 4.344 ms median / 4.449 ms worst before,
and 3.427 / 4.007 ms after. The measured stall was dominated by catalog work,
not viewport readback. The maximum measured process frame after the change was
213.936 / 228.394 ms on Windows and 134.239 / 138.787 ms headless. The slowest
Windows sample was tagged `simulation-day-5`, separate from a save action. A
synchronous save action was at most 120.319 ms in this set. The panel previously
ran three full repository scans
when opening or refreshing. Those scans decoded and validated each save and
backup. Saves also encoded the same document again in the repository and
decoded/validated the destination a second time after validating the temporary
file. The panel now filters one scan into its three groups. Repository records
are reused only while SHA-256 signatures of the save and backup are unchanged.
The repository returns the already verified temporary document after its
atomic rename, and the service passes through the one encoded document.

The benchmark observed 15 catalog records after rotation (three manual/quick
records plus ten autosaves), ten retained autosaves, 16 active projects at
the 32-project checkpoint, and all 48 completion reports after the final
save/load. Restore preserved the simulation date and investment budget; one
day of continuation did not replay or duplicate a report. The regular save
tests also cover legacy-format saves, backups, missing thumbnails, corruption,
same-second ordering and autosave rotation.

The fixture is a controlled reproduction using production save and UI code,
not a user-provided campaign or a full loaded map. The rendered run exercised a
real Windows viewport for thumbnail capture and the save-panel UI. Its frame
maximum includes synchronous benchmark setup and restore work, so use the
per-stage timings above to attribute save and catalog costs.
