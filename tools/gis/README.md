# Import granic PRG 2025

Polecenia wykonuj w katalogu repozytorium. Użyj Pythona 3.12 (sprawdzono 3.12.14) oraz [przypiętych wersji bibliotek](requirements.txt). Godot czyta wyniki bez instalowania Pythona lub GIS w grze.

## Przygotowanie

Windows PowerShell

```powershell
python -m venv .venv
.venv/Scripts/python -m pip install -r tools/gis/requirements.txt
.venv/Scripts/Activate.ps1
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

Importer pobiera ZIP z [manifestu](../../data/manifests/prg-pl-2025.json) do `data/raw/prg-pl-2025.zip`. Istniejący plik przechodzi ponowną weryfikację bez połączenia. Błędna lokalna kopia zatrzymuje import. Zachowaj ją do diagnostyki pod inną nazwą przed ponownym pobraniem.

Alternatywnie pobierz [oficjalny ZIP](https://opendata.geoportal.gov.pl/prg/granice_archiwalne/PRG_jednostki_administracyjne_2025.zip) osobno. Po przygotowaniu bibliotek i pliku import działa offline.

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip
```

Domyślne ścieżki wynikają z położenia skryptu. Jawne ścieżki względne odnoszą się do katalogu roboczego. Przykład drugiego przebiegu w oddzielnym katalogu wynikowym

```sh
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --manifest data/manifests/prg-pl-2025.json --registry docs/data/PL_ADM1_REGISTRY.csv --output-dir data/generated/check
```

Porównaj sekcje `files` w obu raportach. Nie uruchamiaj dwóch publikacji do tego samego katalogu jednocześnie. Używaj katalogu przeznaczonego wyłącznie na wyniki. [Opis formatu i odtwarzania po awarii](../../docs/data/MAP_DATA_FORMAT.md) wyjaśnia ostrzeżenie o pokryciu A00.

## Testy

Pierwsze trzy polecenia nie wymagają danych ani sieci. Ostatnie dwa wymagają wygenerowanego zestawu lub projektu Godota. Zastąp `godot` ścieżką do pliku wykonywalnego, jeśli nie ma go w PATH.

```sh
python -m unittest discover -s tests/gis -v
godot --headless --path . --script res://tests/domain/run_domain_tests.gd
godot --headless --path . --script res://tests/data/run_map_data_tests.gd
godot --headless --path . --script res://tests/data/run_map_data_tests.gd -- --real
godot --headless --path . --quit-after 120
```

Opcjonalna integracja Pythona z oryginalnym ZIP generuje wyniki w katalogu tymczasowym. W PowerShell użyj

```powershell
$env:PRG_ARCHIVE = 'data/raw/prg-pl-2025.zip'
python -m unittest discover -s tests/gis -v
Remove-Item Env:PRG_ARCHIVE
```

W powłoce POSIX użyj

```sh
PRG_ARCHIVE=data/raw/prg-pl-2025.zip python -m unittest discover -s tests/gis -v
```
