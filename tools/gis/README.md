# Import granic PRG 2025

Polecenia wykonuj w katalogu repozytorium. Użyj Pythona 3.12 (sprawdzono 3.12.14) oraz [przypiętych wersji bibliotek](requirements.txt). Godot czyta wyniki bez instalowania Pythona lub GIS w grze.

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

Importer korzysta z ZIP PRG wskazanego w [manifeście](../../data/manifests/prg-pl-2025.json), zwykle `data/raw/prg-pl-2025.zip`. Istniejące, poprawne archiwum jest weryfikowane i ponownie używane bez połączenia. Błędna lokalna kopia zatrzymuje import. Zachowaj ją do diagnostyki pod inną nazwą przed ponownym pobraniem. Ten sam manifest wiąże zestaw z oficjalnym archiwum TERC na 2025-01-01. Domyślna ścieżka `data/raw/terc` jest sprawdzana SHA-256 i CRC; importer nigdy nie pobiera drugiej kopii TERC.

Alternatywnie pobierz [oficjalny ZIP](https://opendata.geoportal.gov.pl/prg/granice_archiwalne/PRG_jednostki_administracyjne_2025.zip) osobno. Po przygotowaniu bibliotek i pliku import działa offline.

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip
```

Domyślne ścieżki wynikają z położenia skryptu. Jawne ścieżki względne odnoszą się do katalogu roboczego. Przykład drugiego przebiegu w oddzielnym katalogu wynikowym

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --manifest data/manifests/prg-pl-2025.json --registry docs/data/PL_ADM1_REGISTRY.csv --output-dir data/generated/check
```

Importer generuje też opcjonalne produkty ADM2: katalog powiatów oraz dwa buforowane produkty wewnętrznych granic, LOD1 i LOD2. Nie przelicza ponownie położenia ADM1; wszystkie granice korzystają z tego samego origin, skali i orientacji Y. Powiaty oraz miasta na prawach powiatu są dopasowane po czteroznakowym kodzie do wiersza TERC na 2025-01-01, a typ pochodzi z oficjalnego `NAZWA_DOD`. Starszy zestaw bez produktów ADM2 pozostaje zgodny: gra pokazuje województwa, a brak opcjonalnej warstwy zgłasza w pasku ostrzeżenia.

Importer waliduje pokrycie ADM2, wyznacza każdą wspólną krawędź raz i upraszcza scaloną sieć linii z zachowaniem jej topologii. Próba `coverage_simplify` dla wielokątów na PRG przekraczała budżet odchylenia, dlatego nie używa jej wyniku. Linie są upraszczane tylko dla poprawnego pokrycia ADM1; maksymalne odchylenie Hausdorffa jest sprawdzane względem tolerancji. Niepoprawna grupa lub błąd walidacji skutkuje eksportem oryginalnych linii i wpisem w raporcie. Tolerancje LOD1/LOD2 to 200 m i 35 m. Import nie zmienia źródłowych wielokątów, nie usuwa powiatów ani miejskich enklaw. Raport zapisuje pokrycie per ADM1, liczbę wierzchołków sieci granic przed i po, redukcję, odchylenie Hausdorffa, błędy topologiczne i rozmiary produktów.

Importer buduje także `map_meshes.json` przez triangulację z ograniczeniami (Shapely 2.2.0 i GEOS 3.14.1 w środowisku testowym). Starszy zestaw bez `map_labels.json` może działać bez etykiet; wygeneruj go ponownie tym samym poleceniem, aby je włączyć. Przy braku wymaganych operacji import zatrzyma się przed publikacją. Nie zastępuj triangulacji wersją bez ograniczeń.

Dla produktów porównaj sekcje `files` w obu raportach; zawierają skróty również trzech produktów ADM2. Powtórzenie importu do odrębnego katalogu (wymaga dodatkowego miejsca na osiem produktów) nie nadpisuje danych gry:

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --terc-archive data/raw/terc --output-dir .godot/issue13-run-2
```

Źródło 18 stolic można odświeżyć przez `python tools/gis/extract_prng_capitals.py docs/data/PRNG_CAPITALS.json --download`; zwykły import używa wersji zatwierdzonej i nie pobiera PRNG. Nie uruchamiaj dwóch publikacji do tego samego katalogu jednocześnie. Używaj katalogu przeznaczonego wyłącznie na wyniki. [Opis formatu i odtwarzania po awarii](../../docs/data/MAP_DATA_FORMAT.md) wyjaśnia ostrzeżenie o pokryciu A00 oraz kontrakt produktów ADM2.

## Testy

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
