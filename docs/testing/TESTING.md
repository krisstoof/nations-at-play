# Testy projektu

## Przed rozpoczęciem zadania

W głównym katalogu projektu wykonaj `git fetch origin` i `git switch --no-track -c feat/22-europe origin/main` z nową nazwą gałęzi. Następnie uruchom `python tools/preflight.py --branch feat/22-europe` z tą samą nazwą. Skrypt sprawdza główny katalog roboczy Git, gałąź, zgodność HEAD z bazą, blokadę i dostęp do indeksu oraz lokalne zmiany. Opcja `--base` wskazuje lokalną bazę. Skrypt nie pobiera zmian.

Po sprawdzeniu, że istniejące zmiany dotyczą innych plików, dodaj `--preserve-local-changes`. Skrypt wypisze ostrzeżenie i pozostawi je na miejscu. Opcja nie omija kontroli konfliktów, blokady ani gałęzi. Do commita włącz tylko pliki zadania. Nie twórz dodatkowej kopii projektu.

Domyślnie sprawdza także Pythona, import bibliotek GIS i Godota 4.8 zgodnego z eksportem Windows. Przy pracy na lokalnych danych dodaj `--real`, aby wymagać czytelnego katalogu regionów i geometrii PRG. Do samej dokumentacji służy `--git-only`. Kod wyjścia 1 oznacza niespełniony warunek. Weryfikuj dane właściwymi testami.

### Czysty katalog po debugowaniu

Zrzuty do przeglądu zapisuj w `artifacts/`. Plik `artifacts/.gdignore` wyłącza ich import przez Godota. Git nadal śledzi obrazy. Dla zasobów gry zachowaj ustawienia `.import`, a nowy skrypt dodaj razem z jego `.gd.uid`. Przy zmianach ikon sprawdź wersję edytora i `git diff -- assets/ui`. Zachowaj świadome zmiany parametrów importu.

Sprawdzenie regresji na czystej gałęzi z Godotem 4.8.x wykonaj po dodaniu zrzutu PNG do `artifacts/` i zapisaniu go w Git. Uruchom dwukrotnie `godot --headless --import`, a następnie `git status --short`. Wynik powinien być pusty. Sprawdź również, czy obok zrzutu nie powstał plik `.png.import`, ponieważ Git ignoruje pozostałości ze starszych wersji.

### Walidacja PR

W PR do `main` zadanie **PR validation / offline** porównuje wynik scalenia z bazą PR. Jeśli zmiany dotyczą wyłącznie `README.md`, `AGENTS.md` i plików Markdown w `docs/`, sprawdza je przez `git diff --check` i podaje zakres zmian. Przeniesienie kodu do dokumentacji, zmiana konfiguracji lub brak potwierdzenia zakresu uruchamia pełną walidację.

Pełny przebieg odtwarza mapę z weryfikowanych archiwów PRG i Natural Earth, sprawdza stolice, uruchamia testy z wygenerowanymi danymi i sprawdza wyeksportowany PCK. Wymaga kodu 0 oraz podsumowania runnera bez błędów i pominiętych zestawów. Wynik nie obejmuje danych lokalnych, benchmarków ani ręcznej oceny gry. W opisie PR podaj także ograniczenia poszczególnych testów.

GitHub Actions przechowuje archiwa źródłowe, archiwa Godota i paczki pip. Po zmianie workflow lub wskazanych w nim źródeł na `main` pełny przebieg zasila wspólny cache. Można go też odtworzyć przez **Run workflow** na `main`. Brak pliku powoduje pobranie ze źródła. Błędna suma SHA-256 zatrzymuje walidację. W razie uszkodzenia usuń wadliwy wpis cache i ponów przebieg. Przy zmianie wydania Godota zaktualizuj klucz, adresy i sumy kontrolne.

## Uruchamianie

Podstawowy, offline'owy zestaw Godota i testów GIS uruchamia wspólny runner:

```sh
python tools/run_tests.py
```

Jeśli Godot nie znajduje się w `PATH`, podaj jego ścieżkę argumentem lub zmienną `GODOT_BIN`:

```powershell
python tools/run_tests.py --godot "C:\Tools\Godot_v4.8-stable_win64_console.exe"
```

```sh
python3 tools/run_tests.py --godot /usr/bin/godot4
```

Interpreter Python wybierany jest w kolejności: jawne `--python`, interpreter projektu `.venv`, a następnie `sys.executable`. Ścieżka do interpretera virtualenv jest zachowywana, także gdy jest dowiązaniem symbolicznym. Jawnie wskazana nieistniejąca ścieżka powoduje FAIL.

Runner sprawdza wersję silnika (Godot 4), importuje projekt headless, wykonuje 120-klatkowy smoke test sceny głównej i odkrywa wszystkie `tests/**/run_*_tests.gd`. Uruchamia też regresyjne testy samego runnera z `tests/python` i próbuje uruchomić `unittest` z `tests/gis`. Wynik każdej czynności jest oznaczony jako PASS, FAIL albo SKIP. Niezerowy kod procesu, linia `FAIL:`, diagnostyka `SCRIPT ERROR` lub `ERROR:` (w tym błędy zasobów) albo wycieki RID/ObjectDB oznaczają FAIL, nawet gdy proces kończy się kodem 0. Runner zwraca FAIL, jeśli nie wykonał żadnego testu.

Runner kopiuje projekt do katalogu tymczasowego, pomija `.git`, `.godot`, `.venv` i dane surowe, a kopii nadaje odrębną nazwę aplikacji. Testowe zapisy i `user://` pozostają poza working tree i danymi użytkownika. Kopia jest usuwana po zakończeniu. Bazowy zestaw nie pobiera PRG ani TERC i nie potrzebuje produkcyjnej mapy.

Opcjonalne testy produkcyjnych danych i pełne benchmarki są jawnie oddzielone:

```sh
python tools/run_tests.py --real
python tools/run_tests.py --benchmarks
```

`--real` używa wyłącznie lokalnego `data/generated/prg-pl-2025`; nie pobiera danych. Gdy pakietu nie ma lub nie można go odczytać, testy rzeczywistych danych otrzymują status SKIP. `--benchmarks` uruchamia pełne, kosztowne przebiegi dla 380 i 1000 regionów oraz dedykowane benchmarki gospodarki, migracji i save/load. Domyślne testy zachowują lekkie sprawdzenia poprawności katalogów 380 i 1000 regionów, wykonując dla nich po jednym kroku symulacji.

Testy Python GIS wymagają Python 3 oraz pakietów `numpy`, `pyproj`, `pyshp` i `shapely`; wskazówki instalacji znajdują się w [tools/gis/README.md](../../tools/gis/README.md). Jeżeli interpreter lub pakiety GIS są niedostępne, runner raportuje SKIP tej opcjonalnej części. Testy runnera używają wyłącznie biblioteki standardowej Pythona.

Wersja zweryfikowana w tym repozytorium: Godot 4.8 oraz Python 3.12.13.

## Przykład finansów na lokalnej mapie

W izolowanej kopii projektu z lokalnie przygotowaną mapą PRG/Europy uruchom `godot --headless --path . --script res://tests/ui/check_finance_real.gd`. Test rozpoczyna dwie inwestycje w pauzie, ogląda trzeci region, uruchamia czas 4× i porównuje przebieg ciągły z odczytem w połowie budowy. Sprawdza koszt, dwa raporty dostępne po wygaśnięciu powiadomień, przycisk raportów, kamerę i zaznaczenie. Tymczasowy zapis trafia wyłącznie do odrębnego katalogu w `.godot`. To test automatyczny, a nie sesja gracza ani pełny zestaw `--real`.

## Local production-data checks

`python tools/run_tests.py --real` builds an independent Shapely reference file in its temporary project before the real-region selection suite. With the verified PRG and TERC archives and regenerated Europe map, the 18 offline and GIS suites and 4 of 5 production-data Godot suites pass. The fifth suite, `tests/ui/run_game_hud_tests.gd --real`, crashes Godot 4.8 Windows during teardown with exit code 3221225477 and repeated `Object was deleted while awaiting a callback` diagnostics. The same issue was previously reproduced on the unmodified main branch. All synthetic HUD checks pass. This environment-specific crash is tracked in the result and does not affect the required offline PR validation.

## Odbiór mapy po ukończeniu inwestycji

Próba odbiorowa mapy dla #79 używa wygenerowanej mapy Europy i sceny kampanii. W Godot z aktywnym rendererem (bez `--headless`) uruchom:

```sh
godot --path . --script res://tests/ui/check_map_changes_real.gd -- --capture --1600
godot --path . --script res://tests/ui/check_map_changes_real.gd -- --capture --1920
```

Skrypt zapisuje zrzuty do `artifacts/pr-79-map-changes`. Sprawdza ukończenie dwóch inwestycji przy 4× podczas oglądania trzeciego regionu, zachowanie kamery i fokusu, wygaśnięcie w pauzie, zmianę warstwy, powrót z raportu, zoom i przesunięcie oraz porównanie ciągłego przebiegu z odczytem w połowie budowy. Testy `run_map_mode_tests.gd`, `run_migration_tests.gd` i `run_save_game_integration_tests.gd` pokrywają progi, brak danych, zero, niepełny miesiąc, granicę roku i kompatybilność zapisów. Zrzuty dokumentują interfejs. Samodzielna sesja gracza jest osobnym sprawdzeniem.

## Fixture'y offline

- `tests/fixtures/m2_loop_fixture.gd` tworzy deterministyczne państwo testowe z trzema aktywnymi regionami ADM1, jednostką ADM2, różną infrastrukturą, znanym zerem, znaną dodatnią populacją, nieznaną populacją i jawnym nadpisaniem pojemności. Rejestrację ADM1 można odwrócić, by sprawdzić determinizm.
- `tests/map/region_selection_fixture.gd` dostarcza Polygon, dwuczęściowy MultiPolygon, otwór, niepokryty obszar otworu i region położony wewnątrz otworu. Dane są syntetyczne, bez statystyk rzeczywistej ludności.
- Pozostałe zestawy używają lokalnych fixture'ów syntetycznych. Testy PRG/TERC uruchamiane są wyłącznie przez `--real` i wymagają przygotowanych, lokalnych produktów.

## Macierz kryteriów issue #21

| Kryterium | Pokrywające testy |
| --- | --- |
| Agregacja ludności, hierarchia ADM1/ADM2, brak podwójnego liczenia, błędne ID, zero vs brak danych, niezmienność źródeł | `tests/domain/run_domain_tests.gd` (`_register`, `_population`, `_partitions`, `_updates`); `tests/simulation/run_simulation_tests.gd`; `tests/simulation/run_m2_game_loop_tests.gd` |
| Zachowanie sumy ludności i raportowanie niepeĹ‚nych danych przy migracji | `tests/simulation/run_migration_tests.gd`; `tests/simulation/run_m2_game_loop_tests.gd` |
| Koszt i czasy SMALL/MEDIUM/LARGE, jednokrotne obciążenie i efekt, równoległe inwestycje, odrzucanie komend | `tests/simulation/run_investment_tests.gd`; `tests/simulation/run_m2_game_loop_tests.gd` |
| Pauza, prędkości i pojedynczy krok; miesiąc, rok i rok przestępny | `tests/simulation/run_clock_tests.gd`; `tests/simulation/run_investment_tests.gd`; `tests/simulation/run_migration_tests.gd` |
| Zapis, odczyt, checksum, odrzucenie bez zmian świata, backup i potwierdzanie odzyskania | `tests/simulation/run_save_game_tests.gd`; `tests/ui/run_save_game_integration_tests.gd` |
| Zgodność pól podsumowania migracji: ID kraju/regionu, typy i relacje pojemności, atrakcyjność, dozwolone `null`, poprawny checksum, atomowość świata i zegara oraz backup | `tests/simulation/run_save_game_tests.gd` (`_test_semantic_rejections`, `_test_mistyped_save_rejections`) |
| Pętla M2: inicjalizacja, odczyty, selekcja przez istniejący `RegionHitTester`, MEDIUM, 45 dni, zapis/restore do nowego silnika, 135 kolejnych dni i porównanie pełnego stanu po 180 dniach; odwrócona kolejność regionów | `tests/simulation/run_m2_game_loop_tests.gd` |
| MultiPolygon, obszar otworu, region w otworze, punkt poza mapą, wspólna krawędź, rozstrzyganie deterministyczne i niezależność od kolejności danych | `tests/map/run_region_selection_tests.gd` (`geometry_tests`) |
| Zachowanie selekcji przy zmianie LOD i trybu mapy | `tests/map/run_region_selection_tests.gd`; `tests/map/run_map_mode_tests.gd` |
| Walidacja/import danych GIS na syntetycznych geometriach i produktach | `tests/gis` uruchamiane przez `python -m unittest discover -s tests/gis -v` lub wspólny runner |

Wszystkie runner-y `run_*_tests.gd` są częścią podstawowego zestawu; istniejących zestawów nie zastępuje nowy scenariusz E2E. Czasochłonne benchmarki i testy rzeczywistych danych nie wchodzą do domyślnego przebiegu.
