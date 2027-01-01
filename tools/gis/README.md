# Import granic PRG 2025

## European ADM0 dataset

The first European ADM0 pipeline uses the versioned Natural Earth release and explicit manifest in `data/manifests/natural-earth-europe-5.1.1.json`. See [format, provenance and measured baseline](../../docs/data/EUROPE_DATA_FORMAT.md) and [the country ID registry](../../docs/data/EUROPE_ADM0_REGISTRY.csv). Import downloads only with an explicit `--download` flag. For offline import, provide the verified archive:

```sh
python tools/gis/import_europe.py --download
python tools/gis/import_europe.py --archive data/raw/ne_10m_admin_0_countries.zip
```

Products go to `data/generated/europe-5.1.1/`. The source country polygons are checked as a valid coverage, then simplified together to preserve shared edges. Geometry for original boundaries is retained per country. Political control and ownership remain outside this dataset.

Polecenia wykonuj w katalogu repozytorium. Użyj Pythona 3.12 (sprawdzono 3.12.14) oraz [przypiętych wersji bibliotek](requirements.txt). Godot czyta wyniki bez instalowania Pythona lub GIS w grze.

## Composite Europe game map

The main game scene uses a reproducible composite dataset. Import PRG and Natural Earth, verify the bundled BDOT10k coastal subset, then build the shared EPSG:3035 map:

```powershell
python tools/gis/import_prg.py --download --adm1-only
python tools/gis/import_europe.py --download
python tools/gis/import_bdot10k_water.py --verify-coastal-subset
python tools/gis/download_neighbor_adm1_sources.py
python tools/gis/import_neighbor_adm1.py --replace-existing
python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1 --adm1-dir data/generated/natural-earth-admin1-5.1.1 --natural-earth-archive data/raw/ne_10m_admin_0_countries.zip
```

`import_neighbor_adm1.py` reads the pinned Natural Earth 5.1.1 ADM1 archive and the NUTS 2024 identity register. Its manifest builds complete source packages for AT/BY/CZ/DE/LT/RU/SK/UA (174 units). Natural Earth ISO 3166-2 codes identify AT/BY/RU/UA; NUTS codes identify CZ/DE/LT/SK. Full country geometry is retained in each source package; the composite map audit separately records which Russian regions intersect the Europe viewport. ADM1/ADM0 symmetric difference is checked nationally. The composite compares ADM1 with pinned Natural Earth Europe LOD1 before reconciling the display boundary (10 km Hausdorff and 2% area envelope). PRG's authoritative Polish seam is audited separately (20 km and 2%), and the final boundary remains within 125 m of unchanged current country geometry. The source's minor-island feature `RUS+99?` is explicitly `not_applicable`; Crimea and Sevastopol keep their source-assigned de facto Russia IDs and dispute notes.

For offline use, the repository includes an 18 MB coastal subset selected from the pinned official BDOT10k GeoParquet release. Its original WKB geometries and EPSG:2180 coordinates are preserved; the manifest records its SHA-256, feature count and buffered extraction extent. The builder uses the full verified source when it is already present locally and otherwise uses this subset. To regenerate the subset from the full verified source, run `python tools/gis/import_bdot10k_water.py --download` followed by `python tools/gis/export_bdot10k_coastal_subset.py`. The composite builder verifies the input against either manifest hash. It subtracts official BDOT10k water-surface polygons in the coastal window from 18.0°E to 20.2°E and 54.0°N to 55.0°N, within Pomorskie and Warmińsko-Mazurskie (PRG ADM1 `22` and `28`). It retains water features of at least 1 ha, simplifies their boundaries by 1 m while preserving topology, keeps original PRG area and geometry and all region IDs, and excludes those water polygons from context land underneath. The source and reuse terms are recorded in `data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json`. The TERC 2025 ZIP is stored at `data/sources/terc-2025.zip`; the importer checks its SHA-256, internal filename and CRC before generating ADM2. The composite builder nodes and simplifies the shared ADM0 and ADM1 edges in EPSG:3035, with the coastal cut held in place. County products remain outside the game map package. It writes `data/generated/europe-game-5.1.1-prg-2025/` and leaves save compatibility keys unchanged. Context data adds no region IDs or simulation state.

## Cieniowanie Europy

Pakiet gry zawiera przegląd Natural Earth i lokalne rastry Copernicus GLO-30. [Instrukcja odtworzenia reliefu](../../docs/data/TERRAIN_RELIEF.md) opisuje osobny import offline i eksport próbnych kafli 500 i 1000 m.

## Przygotowanie

Windows PowerShell

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r tools/gis/requirements.txt
.\.venv\Scripts\Activate.ps1
```

Linux i macOS

```sh
python3 -m venv .venv
.venv/bin/python -m pip install -r tools/gis/requirements.txt
. .venv/bin/activate
```

Jeżeli aktywacja jest niedostępna, zastąp `python` ścieżką do interpretera środowiska.

## Generowanie

```sh
python tools/gis/import_prg.py --help
python tools/gis/import_prg.py --download
```

Importer korzysta z ZIP PRG wskazanego w [manifeście](../../data/manifests/prg-pl-2025.json), zwykle `data/raw/prg-pl-2025.zip`. Istniejące, poprawne archiwum jest weryfikowane i ponownie używane bez połączenia. Błędna lokalna kopia zatrzymuje import. Zachowaj ją do diagnostyki pod inną nazwą przed ponownym pobraniem.

Alternatywnie pobierz [oficjalny ZIP](https://opendata.geoportal.gov.pl/prg/granice_archiwalne/PRG_jednostki_administracyjne_2025.zip) osobno. Po przygotowaniu bibliotek i pliku import działa offline.

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip
```

## Domyślny import ADM1 i opcjonalne dane TERC 2025

Pełny import z powiatami wymaga oficjalnego archiwum TERC dla stanu na `2025-01-01`. Zweryfikowany ZIP znajduje się w `data/sources/terc-2025.zip`, a jego ścieżka i SHA-256 są zapisane w `data/manifests/prg-pl-2025.json`. GUS udostępnia historyczne pliki użytkownikom indywidualnym bez rejestracji na stronie [eTERYT — Pobieranie](https://eteryt.stat.gov.pl/eTeryt/rejestr_teryt/udostepnianie_danych/baza_teryt/uzytkownicy_indywidualni/pobieranie/pobieranie.aspx). Przy niezależnym odtworzeniu wybierz rejestr TERC, pełny zakres danych i stan historyczny 01.01.2025, a następnie pobierz plik ZIP. Portal wymaga ręcznego wyboru wersji; nie udostępnia stabilnego bezpośredniego URL do konkretnego archiwum.

Zapisz pobrany ZIP jako `data/raw/terc` (lub podaj inną ścieżkę przez `--terc-archive`). Przed importem sprawdź SHA-256 PowerShellem:

```powershell
Get-FileHash data/raw/terc -Algorithm SHA256
```

Oczekiwany skrót dla TERC 2025-01-01 to `a09fe2ffcf31824e9d3831d7dcdfd2d214302e39602ed5583a329cd67a2fc182`; importer ponownie weryfikuje skrót, nazwę pliku wewnątrz ZIP i CRC. Pełny import:

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --terc-archive data/sources/terc-2025.zip
```

Brak TERC nie blokuje mapy województw. Aby wygenerować komplet bazowych danych ADM1 bez produktów ADM2, użyj:

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --adm1-only
```

Można też połączyć `--adm1-only` z `--download`, aby pobrać lub zweryfikować PRG według manifestu bez źródła TERC.

Domyślne ścieżki wynikają z położenia skryptu. Jawne ścieżki względne odnoszą się do katalogu roboczego. Przykład drugiego przebiegu w oddzielnym katalogu wynikowym

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --manifest data/manifests/prg-pl-2025.json --registry docs/data/PL_ADM1_REGISTRY.csv --output-dir data/generated/check
```

Domyślny import buduje kompletną mapę 16 województw. `--terc-archive` dodaje katalog powiatów oraz dwa produkty granic ADM2 do odrębnego przetwarzania offline. Powiaty oraz miasta na prawach powiatu są dopasowane po czteroznakowym kodzie do wiersza TERC na 2025-01-01, a typ pochodzi z oficjalnego `NAZWA_DOD`. Mapa kompozytowa i eksport gry używają wyłącznie warstw ADM0 i ADM1.

Importer waliduje pokrycie ADM2, wyznacza każdą wspólną krawędź raz i upraszcza scaloną sieć linii. Każdy kandydat LOD jest sprawdzany względem geometrii rodzica ADM1 i rzeczywistej sumy pokrycia ADM2, także w otworach i enklawach. Jeśli linia wychodzi poza którąkolwiek geometrię, importer stopniowo zmniejsza tolerancję, a gdy nie znajdzie bezpiecznego wyniku, używa oryginalnych granic. Raport każdego LOD podaje długość odcinków poza rodzicem i pokryciem ADM2. Tolerancje maksymalne LOD1/LOD2 to 200 m i 35 m. Import nie zmienia źródłowych wielokątów i nie usuwa jednostek. Raport zapisuje pokrycie per ADM1, liczbę wierzchołków sieci granic przed i po, redukcję, odchylenie Hausdorffa, efektywną tolerancję, błędy topologiczne i rozmiary produktów.

Importer buduje także `map_meshes.json` przez triangulację z ograniczeniami (Shapely 2.2.0 i GEOS 3.14.1 w środowisku testowym). Starszy zestaw bez `map_labels.json` może działać bez etykiet; wygeneruj go ponownie tym samym poleceniem, aby je włączyć. Przy braku wymaganych operacji import zatrzyma się przed publikacją. Nie zastępuj triangulacji wersją bez ograniczeń.

Dla produktów porównaj sekcje `files` w obu raportach; zawierają skróty również trzech produktów ADM2. Powtórzenie importu do odrębnego katalogu (wymaga dodatkowego miejsca na osiem produktów) nie nadpisuje danych gry:

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --terc-archive data/raw/terc --output-dir .godot/issue13-run-2
```

Źródło 18 stolic można odświeżyć przez `python tools/gis/extract_prng_capitals.py docs/data/PRNG_CAPITALS.json --download`; zwykły import używa wersji zatwierdzonej i nie pobiera PRNG. Nie uruchamiaj dwóch publikacji do tego samego katalogu jednocześnie. Używaj katalogu przeznaczonego wyłącznie na wyniki. [Opis formatu i odtwarzania po awarii](../../docs/data/MAP_DATA_FORMAT.md) wyjaśnia ostrzeżenie o pokryciu A00 oraz kontrakt produktów ADM2.

## Testy

Run the full validation against a freshly generated context package with `--map-data`. The external package is used only by map integration and GIS checks; synthetic suites keep their own fixtures.

```powershell
.venv\Scripts\python.exe tools/run_tests.py --godot 'C:\path\to\godot.exe' --include-generated --map-data .godot\pr-203-context\final-map
```

Testy syntetyczne nie wymagają danych ani sieci. Tryb `--real` wymaga pełnego wygenerowanego zestawu. Zastąp `godot` ścieżką do pliku wykonywalnego, jeśli nie ma go w PATH.

```sh
python -m unittest discover -s tests/gis -v
godot --headless --path . --script res://tests/domain/run_domain_tests.gd
godot --headless --path . --script res://tests/data/run_map_data_tests.gd
godot --headless --path . --script res://tests/data/run_map_data_tests.gd -- --real
godot --headless --path . --script res://tests/map/run_map_render_tests.gd
godot --headless --path . --script res://tests/map/run_map_render_tests.gd -- --real
godot --headless --path . --script res://tests/map/run_map_lod_tests.gd
godot --headless --path . --script res://tests/data/run_adm2_data_tests.gd
godot --headless --path . --script res://tests/data/run_adm2_main_scene_tests.gd
godot --headless --path . --quit-after 120
```

[Testy graficzne i pomiary](../../docs/architecture/MAP_RENDERING.md) wymagają okna Godota. Ustawienie `PRG_GENERATED` włącza dodatkowo kontrolę trójkątów odczytanych z dysku.

Opcjonalna integracja Pythona z oryginalnym ZIP generuje wyniki w katalogu tymczasowym. W PowerShell użyj

```powershell
$env:PRG_GENERATED = 'data/generated/prg-pl-2025'
$env:PRG_ARCHIVE = 'data/raw/prg-pl-2025.zip'
python -m unittest discover -s tests/gis -v
Remove-Item Env:PRG_ARCHIVE, Env:PRG_GENERATED
```

W powłoce POSIX użyj

```sh
PRG_GENERATED=data/generated/prg-pl-2025 PRG_ARCHIVE=data/raw/prg-pl-2025.zip python -m unittest discover -s tests/gis -v
```
