# Testy projektu

## Przed rozpoczęciem zadania

W głównym katalogu sprawdź `git status --short --branch --untracked-files=all`. Dla nowego zadania wybierz wolną nazwę i wykonaj jedno polecenie (przykład dla PowerShell).

```powershell
.\.venv\Scripts\python.exe tools/preflight.py --start --git-only --branch feat/161-zero-migration-diagnostics
```

`--start` sprawdza zdalny main i nazwę gałęzi. Gdy lokalny origin/main jest aktualny, pomija fetch. W przeciwnym razie pobiera main bez zapisu FETCH_HEAD. Tworzy i przełącza lokalną gałąź w tym samym katalogu, po czym potwierdza jej SHA. Nie publikuje zmian. Przy wznowieniu nie powtarzaj `--start`. Bez tej opcji preflight tylko sprawdza stan i wymaga HEAD równego bazie, domyślnie origin/main. Opcja `--git-only` pomija kontrolę środowiska do czasu testów. Przy błędzie po przełączeniu sprawdź aktywną gałąź przed ponowieniem.

Po sprawdzeniu, że istniejące zmiany dotyczą innych plików, dodaj `--preserve-local-changes`. Skrypt wypisze ostrzeżenie i pozostawi je na miejscu. Opcja nie omija kontroli konfliktów, blokady ani gałęzi. Do commita włącz tylko pliki zadania. Nie twórz dodatkowej kopii projektu.

Domyślnie sprawdza także Pythona, import bibliotek GIS i Godota 4.8 zgodnego z eksportem Windows. Przy pracy na lokalnych danych dodaj `--real`, aby wymagać czytelnego katalogu regionów i geometrii PRG. Kod wyjścia 1 oznacza niespełniony warunek. Weryfikuj dane właściwymi testami.

### Krótka weryfikacja w trakcie pracy

W PowerShell użyj Pythona z projektu. Opcja `--suite` przyjmuje dokładną ścieżkę od katalogu głównego repozytorium. Przykład dla migracji i rankingu regionów

```powershell
.\.venv\Scripts\python.exe tools/run_tests.py --suite tests/simulation/run_migration_tests.gd --suite tests/ui/run_region_comparison_tests.gd
```

Jeden import obsługuje wszystkie wskazane zestawy. Błędna ścieżka, brak Godota lub nieudany import przerywają ten przebieg. Wynik `Focused result` obejmuje import i wybrane testy. Pomija uruchomienie sceny głównej, inne zestawy Godota i testy Pythona. Nie łącz `--suite` z `--real` ani `--benchmarks`. Po zmianach kodu wykonaj pełny przebieg bez `--suite`.

### Operacje wojskowe i generałowie (#27)

Uruchom rdzeń symulacji, panel rozkazów i osobny front mapy:

```powershell
.\.venv\Scripts\python.exe tools/run_tests.py --suite tests/simulation/run_operational_warfare_tests.gd --suite tests/ui/run_operational_warfare_ui_tests.gd --suite tests/map/run_operational_front_overlay_tests.gd
```

Testy sprawdzają konflikt dwóch państw, wpływ logistyki i terenu, limity strat i kosztów, zgodę rządu, rozdział kontroli od własności, zawieszenie broni, zapis zatrzymanej operacji, rozkazy z panelu oraz kontury frontu. Reguły i granice modelu opisuje [architektura operacji wojskowych](../architecture/OPERATIONAL_WARFARE.md).

Na Windows runner wybiera kolejno `--godot`, `GODOT_BIN`, program z `PATH` i standardową instalację Steam w Program Files (x86) lub Program Files. Preflight korzysta z tej samej funkcji bez argumentu `--godot`. Drukuje ścieżki narzędzi i nie tworzy próbnego pliku w `.git`. Uprawnienia do zapisu sprawdza Git przy operacjach wymagających zapisu.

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

Wyjątek dotyczy wyłącznie importu headless na Windows po skonfigurowaniu izolowanego edytora z dołączonym bundle'em CA. Jeżeli import kończy się kodem 0, komunikat o niedostępnym systemowym magazynie ROOT oraz bezpośrednio powiązany błąd wypisywania komunikatu w RichTextLabel są raportowane jako WARN. Pełny tekst pozostaje w logu procesu. Inne błędy importu, niezerowy kod wyjścia, diagnostyka poza tym przebiegiem oraz samodzielny błąd obrazu nadal oznaczają FAIL. Smoke test i wszystkie testy zachowują dotychczasowe zasady.

Runner kopiuje projekt do katalogu tymczasowego, pomija `.git`, `.godot`, `.venv` i dane surowe, a kopii nadaje odrębną nazwę aplikacji. Testowe zapisy i `user://` pozostają poza working tree i danymi użytkownika. Kopia jest usuwana po zakończeniu. Bazowy zestaw nie pobiera PRG ani TERC i nie potrzebuje produkcyjnej mapy.

Opcjonalne testy produkcyjnych danych i pełne benchmarki są jawnie oddzielone:

```sh
python tools/run_tests.py --real
python tools/run_tests.py --benchmarks
```

`--real` używa wyłącznie lokalnego `data/generated/prg-pl-2025`; nie pobiera danych. Gdy pakietu nie ma lub nie można go odczytać, testy rzeczywistych danych otrzymują status SKIP. `--benchmarks` uruchamia pełne, kosztowne przebiegi dla 380 i 1000 regionów oraz dedykowane benchmarki gospodarki, migracji, save/load, szybkości symulacji i dziennika zdarzeń. Benchmark dziennika mierzy 100, 500, 1000 i 5000 wpisów, po trzy przebiegi dla rozdzielczości 1280×720, 1600×900 i 1920×1080; raportuje medianę, rozrzut, koszt interakcji, pamięć i liczbę węzłów. Benchmark zegara porównuje cztery bieżące poziomy tempa i zdarzenia inwestycyjne; jego zakres, mediany i ograniczenia opisuje [raport szybkości](SIMULATION_SPEED_BENCHMARK.md). Domyślne testy zachowują lekkie sprawdzenia poprawności katalogów 380 i 1000 regionów, wykonując dla nich po jednym kroku symulacji.

Testy Python GIS wymagają Python 3 oraz pakietów `numpy`, `pyproj`, `pyshp` i `shapely`; wskazówki instalacji znajdują się w [tools/gis/README.md](../../tools/gis/README.md). Jeżeli interpreter lub pakiety GIS są niedostępne, runner raportuje SKIP tej opcjonalnej części. Testy runnera używają wyłącznie biblioteki standardowej Pythona.

Wersja zweryfikowana w tym repozytorium: Godot 4.8 oraz Python 3.12.13.

## Przykład finansów na lokalnej mapie

W izolowanej kopii projektu z lokalnie przygotowaną mapą PRG/Europy uruchom `godot --headless --path . --script res://tests/ui/check_finance_real.gd`. Test rozpoczyna dwie inwestycje w pauzie, zaznacza region A, przechodzi z A do B z centralnej listy i klika „Zarządzaj” dla A, uruchamia czas z poziomem 3, wykonuje skok zdarzenia i porównuje przebieg ciągły z odczytem w połowie budowy. Sprawdza koszt, dwa raporty o wspólnym terminie, centralną listę przed i po ukończeniu, raporty dostępne po wygaśnięciu powiadomień, przycisk dziennika, kamerę i zaznaczenie. `tests/ui/run_game_hud_tests.gd` sprawdza też pustą historię, skróty, filtry, wybór i bezpośrednie otwarcie raportu z powiadomienia. Tymczasowy zapis trafia wyłącznie do odrębnego katalogu w `.godot`. To test automatyczny, a nie sesja gracza ani pełny zestaw `--real`.

## Centralny panel aktywnych inwestycji (#119)

`tests/ui/run_central_investment_panel_tests.gd` sprawdza czytelny pusty stan, 1 i 16 pozycji, sortowanie po terminie i regionie ze stabilnym ID, tekst skali/kosztu/progresu, rzeczywiste kliknięcie myszy w wiersz oraz układ na 1600×900 i 1920×1080. Integracja z panelem głównym sprawdza dostęp z TopBar, aktualizowanie istniejącego wiersza po ID z zachowaniem fokusu, odświeżanie samego licznika przy zamkniętej liście, otwarcie właściwego okna akcji bez zmiany kamery lub zaznaczenia, ochronę celu podczas odświeżenia regionu i odczytu kampanii, pauzę, 3 dni/s, skok, ukończenie oraz wymianę pustej i aktywnej kampanii po odczycie. Zapis testowy pozostaje w osobnym katalogu pod `.godot`.

## Przewijanie porównania województw (#180)

`tests/ui/run_region_comparison_tests.gd` wysyła fizyczne `InputEventMouseButton` do widoku z 16 regionami. Sprawdza kółko w górę i w dół na górnym oraz dolnym krańcu, obie osie przepełnienia, gest Shift+kółko, brak ruchu mapy i selekcji, zachowanie pozycji po odświeżeniu oraz zamknięty panel bez odczytów. Wariant `--real` używa lokalnej mapy Polski. Macierz wyników i zrzuty są w [raporcie #180](REGION_COMPARISON_SCROLL_180.md).

Widoki listy z 16 pozycjami zapisuje jawny przebieg z rendererem:

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
& $env:GODOT_BIN --path . --script res://tests/ui/run_central_investment_panel_tests.gd -- --capture
```

Obrazy w `artifacts/pr-119-active-investments/` używają syntetycznych nazw i kwot, więc nie przedstawiają ich jako danych prawdziwych regionów. `tests/ui/check_finance_real.gd` na lokalnych danych sprawdza równoczesne zakończenie dwóch projektów i powrót do istniejącego Dziennika, przejście A → B → kliknięcie przycisku „Zarządzaj” dla A oraz pokazanie inwestycji A w oknie akcji, stabilny cel okna podczas odświeżenia i odczytu, a także 16 aktywnych projektów przez 3 symulowane dni przy prędkości 3 dni/s z zachowaniem fokusu i instancji wiersza. Panel nie utrwala drugiej historii ani dodatkowego stanu kampanii. Ta zmiana UI nie zmienia formatu zapisów.

## Dziennik zdarzeń (#81)

`tests/ui/run_event_journal_model_tests.gd` sprawdza wyszukiwanie bez rozróżniania wielkości liter i polskich znaków, kryteria AND, ordinal wpisu, granice okresów względem daty kampanii, zmianę jednego oraz wielu wpisów w cache, datę przestępną, sortowanie, wymianę historii oraz strony dla 0, 1, 99, 100, 101, 200, 201 i 1000 wpisów. `tests/ui/run_game_hud_tests.gd` dodaje próbę panelu z 203 wpisami: strony 100/100/3, filtrowanie, pusty dziennik, J i Escape, niepotrzebne renderowanie szczegółów, dokładny raport z powiadomienia oraz nawigację. Test widoczności zaznaczenia sprawdza prostokąt pozycji ItemList względem viewportu po uwzględnieniu scrolla przy 1280×720 i 1600×900, zmianę strony, aktywny filtr, ponowne otwarcie oraz brak automatycznego przewijania przy napływie raportu. Test integracyjny zapisu sprawdza stare pliki bez raportów i wyczyszczenie kolejki odroczonego batcha przy zmianie kampanii.

`tests/simulation/benchmark_event_journal.gd`, uruchamiany przez `python tools/run_tests.py --benchmarks`, mierzy konfigurację, otwarcie, region, wyszukiwanie, sort, zmianę strony, szczegóły i batch 16 raportów dla historii 100/500/1000/5000. Dla każdej wielkości i widoku 1280×720, 1600×900, 1920×1080 wykonuje trzy przebiegi i podaje medianę oraz zakres. Zlicza też pamięć statyczną Godota, elementy listy, stałe 20 komórek tabeli i węzły po sprzątaniu. Wyniki i metodologia są w [raporcie benchmarku dziennika](EVENT_JOURNAL_BENCHMARK.md).

`tests/simulation/benchmark_event_journal_time_filter.gd` sprawdza otwarty panel z filtrem 30 dni przy zegarowym harmonogramie poziomu 4 (3 dni/s, 60 FPS), trzy przebiegi po 30 zmian daty dla 100/1000/5000 wpisów oraz scenariusze bez wygasania, jednego wygasłego wpisu, wielu wpisów wygasających tego samego dnia i nowych raportów. Każdy dzień jest ograniczony do 24 synchronicznych kroków zegara; raport dodawany jest przed oczekiwaniem na odroczone odświeżenie, a czas pobierany po trzech klatkach i sprawdzeniu pojedynczego odświeżenia. Metodę i świeże wyniki opisuje [raport benchmarku dziennika](EVENT_JOURNAL_BENCHMARK.md).

Zrzuty faktycznego UI generuje uruchomienie skryptu HUD z rendererem oraz lokalnymi danymi PRG:

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
& $env:GODOT_BIN --path . --script res://tests/ui/run_game_hud_tests.gd -- --real --capture
```

Obrazy dziennika, pustej historii, braku wyników, powiadomień i nawigacji trafiają do `artifacts/pr-81-event-journal/`. Ten automatyczny przebieg nie zastępuje niezależnej sesji gracza.

## Local production-data checks

With the verified PRG/TERC products and regenerated Europe map, all 25 offline Godot `run_*_tests.gd` suites, 21 Python runner regression tests and 93 Python GIS tests pass in the PR checkout. The four passing production-data Godot suites are `run_map_data_tests.gd`, `run_map_label_tests.gd`, `run_map_render_tests.gd` and `run_region_selection_tests.gd`. The fifth suite, `tests/ui/run_game_hud_tests.gd --real`, crashes Godot 4.8 Windows during teardown with exit code 3221225477 and repeated `Object was deleted while awaiting a callback` diagnostics. A direct comparison against `origin/main` at `19c49e3f99305094ef9a3d4ef34edff275e530cc` reproduced the same exit code and teardown diagnostics on both the base and the PR #99 working copy, using Godot `4.8.stable.steam` (`6b1d9928daae3867beddb1110a99468b4b09cf34`). This confirms the reported HUD crash also occurs on base `main`; it is unrelated to the map-label changes. All synthetic HUD checks pass. This environment-specific crash is tracked in the result and does not affect the required offline PR validation.

## Odbiór mapy po ukończeniu inwestycji

Próba odbiorowa mapy dla #79 używa wygenerowanej mapy Europy i sceny kampanii. W Godot z aktywnym rendererem (bez `--headless`) uruchom:

```sh
godot --path . --script res://tests/ui/check_map_changes_real.gd -- --capture --1600
godot --path . --script res://tests/ui/check_map_changes_real.gd -- --capture --1920
```

Skrypt zapisuje zrzuty do `artifacts/pr-79-map-changes`. Sprawdza ukończenie dwóch inwestycji przy 4× podczas oglądania trzeciego regionu, zachowanie kamery i fokusu, wygaśnięcie w pauzie, zmianę warstwy, powrót z raportu, zoom i przesunięcie oraz porównanie ciągłego przebiegu z odczytem w połowie budowy. Testy `run_map_mode_tests.gd`, `run_migration_tests.gd` i `run_save_game_integration_tests.gd` pokrywają progi, brak danych, zero, niepełny miesiąc, granicę roku i kompatybilność zapisów; `run_map_change_marker_tests.gd` sprawdza odzyskiwanie pełnej dokładności, wartości dodatnie i ujemne, zero, brak danych oraz wielokrotne przejścia przez próg zoomu. Graficzny E2E zapisuje też widok tej samej rzeczywistej wartości przy 2,99× (etykieta kompaktowa) i 3,00× (pełna wartość z jednostką), we wszystkich wymaganych rozdzielczościach. Zrzuty dokumentują interfejs. Samodzielna sesja gracza jest osobnym sprawdzeniem.

## Tempo symulacji i przejście do wydarzenia (#80)

`tests/simulation/run_clock_tests.gd` sprawdza tempa 0,25, 0,5, 1 i 3 dni/s przy 15, 30, 60 i 120 klatkach/s, zachowanie ułamka i zaległych dni, jitter, pauzę, pojedynczy krok oraz migracje zapisów v1–v3. Test zapisu ładuje też stare poziomy v2 i v3 w istniejącym przepływie odczytu. `tests/simulation/run_event_scroll_tests.gd` porównuje wynik przewijania z ręcznym wykonaniem każdego dnia; obejmuje wspólne i rozdzielone daty ukończenia, koniec miesiąca/roku, rok przestępny, przerwanie, wznowienie, zapis/odczyt, zmianę celu, brak raportu, błąd kroku i zachowanie niezależnego akumulatora zwykłego tempa.

Test graficzny rzeczywistej mapy uruchom w Godot 4.8 z rendererem:

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
& $env:GODOT_BIN --path . --script res://tests/ui/check_simulation_speed_real.gd -- --1600
& $env:GODOT_BIN --path . --script res://tests/ui/check_simulation_speed_real.gd -- --1920
```

Skrypt zapisuje stany pauzy i braku celu, poziomy 1–4, równoczesnego przewijania, zatrzymania po dwóch raportach oraz panelu regionu do `artifacts/pr-181-simulation-tempo/`. Oddzielne obrazy `07-finance-popup-1600x900.png` i `07-finance-popup-1920x1080.png` pokazują treść okna finansów. Weryfikuje położenie i kolizje kontrolek TopBar, zatrzymanie bez dodatkowego dnia oraz zachowanie mapy, kamery, panelu i zaznaczenia.

`python tools/run_tests.py --real` przechodzi testy produkcyjnej mapy, etykiet, renderowania i selekcji; 93 testy GIS również przechodzą. Jedynym niezaliczonym zestawem jest `tests/ui/run_game_hud_tests.gd --real`: Godot 4.8 Windows kończy się kodem 3221225477/sygnałem 11, wypisując `Object was deleted while awaiting a callback`. Ten sam crash odtworzono na dokładnym bazowym `main` brancha #80 (`170accc9087aff9db9fedf4c991e390398cf5f60`). Syntezowane testy HUD przechodzą (1217/1217), więc awaria produkcyjnego testu teardownu nie zależy od zmian zegara.

Czas rzeczywistego oczekiwania na 30-dniowe ukończenie inwestycji oraz syntetyczne koszty kroków i klatek podano w [raporcie szybkości symulacji](SIMULATION_SPEED_BENCHMARK.md). Benchmark headless mierzy czas CPU; wartości 15/30/60/120 FPS są harmonogramami delt testowych, nie pomiarem renderowania.

## Fixture'y offline

- `tests/fixtures/m2_loop_fixture.gd` tworzy deterministyczne państwo testowe z trzema aktywnymi regionami ADM1, jednostką ADM2, różną infrastrukturą, znanym zerem, znaną dodatnią populacją, nieznaną populacją i jawnym nadpisaniem pojemności. Rejestrację ADM1 można odwrócić, by sprawdzić determinizm.
- `tests/map/region_selection_fixture.gd` dostarcza Polygon, dwuczęściowy MultiPolygon, otwór, niepokryty obszar otworu i region położony wewnątrz otworu. Dane są syntetyczne, bez statystyk rzeczywistej ludności.
- Pozostałe zestawy używają lokalnych fixture'ów syntetycznych. Testy PRG/TERC uruchamiane są wyłącznie przez `--real` i wymagają przygotowanych, lokalnych produktów.

## Wynik zadania #83: nadpisywanie slotów

Na Windows w Godot 4.8 sprawdzono ręczny zapis do zajętego `slot_01`. Przy pustej nazwie pole pokazuje walidację, pozostaje w fokusie i nie zmienia kampanii A. Z podaną nazwą dialog wymienia kampanię A i jej datę. Kliknięcie **Anuluj** lub `Escape` zachowuje A, a `Enter` zapisuje B. Test integracyjny wykonał zapis przy wstrzymanym zegarze, odtworzył B z tą samą datą, budżetem i postępem budowy, oraz potwierdził A w `.bak`. Kontrolowana kolizja pliku `.tmp` zwraca osobny błąd zapisu i pozostawia B oraz kopię A dostępne; `slot_02`, `slot_03` i `quicksave` pozostały bez zmian. Zgłoszony błąd zapisu podczas pauzy nie wystąpił przy podanej nazwie — odtworzono mylący przepływ walidacji pustego pola. Format zapisów i trzy sloty ręczne pozostają bez zmian; rozszerzenie liczby slotów pozostaje zadaniem #86.

Zrzuty widoku gracza: [`menu z fokusem pola`](../../artifacts/pr-83-save-overwrite/save-menu.png), [`potwierdzenie zastąpienia`](../../artifacts/pr-83-save-overwrite/overwrite-confirmation.png) i [`osobny komunikat błędu zapisu`](../../artifacts/pr-83-save-overwrite/write-error.png).

## Macierz kryteriów issue #21

| Kryterium | Pokrywające testy |
| --- | --- |
| Agregacja ludności, hierarchia ADM1/ADM2, brak podwójnego liczenia, błędne ID, zero vs brak danych, niezmienność źródeł | `tests/domain/run_domain_tests.gd` (`_register`, `_population`, `_partitions`, `_updates`); `tests/simulation/run_simulation_tests.gd`; `tests/simulation/run_m2_game_loop_tests.gd` |
| Zachowanie sumy ludności i raportowanie niepeĹ‚nych danych przy migracji | `tests/simulation/run_migration_tests.gd`; `tests/simulation/run_m2_game_loop_tests.gd` |
| Koszt i czasy SMALL/MEDIUM/LARGE, jednokrotne obciążenie i efekt, równoległe inwestycje, odrzucanie komend | `tests/simulation/run_investment_tests.gd`; `tests/simulation/run_m2_game_loop_tests.gd` |
| Pauza, prędkości i pojedynczy krok; miesiąc, rok i rok przestępny | `tests/simulation/run_clock_tests.gd`; `tests/simulation/run_investment_tests.gd`; `tests/simulation/run_migration_tests.gd` |
| Zapis, odczyt, checksum, odrzucenie bez zmian świata, backup i potwierdzanie odzyskania | `tests/simulation/run_save_game_tests.gd`; `tests/ui/run_save_game_integration_tests.gd` |
| Nadpisanie slotu: pusta nazwa i fokus, treść potwierdzenia, anulowanie kliknięciem/Escape, zapis Enterem w pauzie, odczyt stanu kampanii, `.bak`, błąd zapisu i niezmienność pozostałych slotów | `tests/simulation/run_save_game_tests.gd` (`_test_overwrite_preserves_campaigns`); `tests/ui/run_save_game_integration_tests.gd` (`_test_save_overwrite_flow`); ręczna weryfikacja Windows |
| Zgodność pól podsumowania migracji: ID kraju/regionu, typy i relacje pojemności, atrakcyjność, dozwolone `null`, poprawny checksum, atomowość świata i zegara oraz backup | `tests/simulation/run_save_game_tests.gd` (`_test_semantic_rejections`, `_test_mistyped_save_rejections`) |
| Pętla M2: inicjalizacja, odczyty, selekcja przez istniejący `RegionHitTester`, MEDIUM, 45 dni, zapis/restore do nowego silnika, 135 kolejnych dni i porównanie pełnego stanu po 180 dniach; odwrócona kolejność regionów | `tests/simulation/run_m2_game_loop_tests.gd` |
| MultiPolygon, obszar otworu, region w otworze, punkt poza mapą, wspólna krawędź, rozstrzyganie deterministyczne i niezależność od kolejności danych | `tests/map/run_region_selection_tests.gd` (`geometry_tests`) |
| Zachowanie selekcji przy zmianie LOD i trybu mapy | `tests/map/run_region_selection_tests.gd`; `tests/map/run_map_mode_tests.gd` |
| Walidacja/import danych GIS na syntetycznych geometriach i produktach | `tests/gis` uruchamiane przez `python -m unittest discover -s tests/gis -v` lub wspólny runner |

Wszystkie runner-y `run_*_tests.gd` są częścią podstawowego zestawu; istniejących zestawów nie zastępuje nowy scenariusz E2E. Czasochłonne benchmarki i testy rzeczywistych danych nie wchodzą do domyślnego przebiegu.

Dla dowodów stanu zegara uruchom `tests/ui/run_game_hud_tests.gd -- --clock-capture`. Test porównuje pauzę i bieg przy tym samym poziomie 4 (3 dni/s) oraz zapisuje oba stany przy 1600×900 i 1920×1080 w `artifacts/pr-149-clock-state/`.

## Profil wydajności mapy (#28)

Metodę, pomiary panelu zamkniętego/otwartego, wyniki i ograniczenia pamięci opisuje [raport wydajności #28](MAP_PERFORMANCE_28.md). Profil graficzny `tests/map/profile_adm0_runtime.gd -- --suite=comparison-panel` wykonuje po trzy przebiegi każdej konfiguracji przy 1600×900 i 1920×1080. Mierzy klatki HUD, pamięć Godota i VRAM, czas kroku silnika oraz synchroniczne odświeżenie porównania. Zachowuje bieżący stan kampanii, resetując go przed każdym przebiegiem.

Bieżące agregaty automatycznie przeliczone z JSONL znajdują się w [wynikach pomiaru #28](MAP_PERFORMANCE_28_RESULTS.md); raport historyczny powyżej zachowuje metodologię, porównanie panelu i bazową trasę.

`--suite=route` odtwarza punkty kamery z `artifacts/pr-28-map-performance/map-route.json`, w tym zapisane absolutne środki EPSG:3035 dla obu rozdzielczości. Zapisuje koszt przełączeń LOD, FPS, P95/P99, pamięć, czas ładowania i ustawienia próby; raport bazowy i ograniczenia są w `MAP_PERFORMANCE_28.md`.

Zmiana arytmetyki dat ma regresję w `tests/domain/run_domain_tests.gd`; integracja terminów panelu jest w `tests/ui/run_region_comparison_tests.gd`. Testy LOD i widoczności granic są w `tests/map/run_map_lod_tests.gd`; uproszczenie geometrii walidują testy importerów GIS.

## Macierz kryteriów issue #112

| Kryterium | Pokrywające testy | Ograniczenie |
| --- | --- | --- |
| Referencja ekonomiczna Polski, 5 × SMALL / 2 × MEDIUM / 1 × LARGE, zmierzony pierwszy dzień efektu oraz niezależny licznik ukończeń z unikalnymi ID | `tests/simulation/run_playability_acceptance_112_tests.gd` | Kontrolowane, stałe populacje oraz horyzont finansowy 180 dni; dzień 181 dla LARGE jest mierzony bez doliczania go do salda. Liczby i audyt w [raporcie](PLAYABILITY_POLAND_112.md). |
| Cel sześciu miesięcy bez decyzji oraz trzy strategie A/B/C przez 24 miesiące | `tests/simulation/run_playability_acceptance_112_tests.gd`; `tests/simulation/run_development_program_tests.gd` | Automatyczny wynik opisuje stan symulacji; nie ocenia przyjemności z gry. |
| Zapis, wznowienie i raporty przy 32/48 projektach; aktywny program i raport roczny | `tests/simulation/benchmark_save_stall.gd`; `tests/simulation/run_save_game_tests.gd`; `tests/ui/run_save_game_integration_tests.gd`; `tests/simulation/run_development_program_tests.gd`; `tests/simulation/run_annual_country_report_tests.gd` | Benchmark trwa trzy przebiegi i należy do kosztownej walidacji. Testy automatyczne nie potwierdzają odnajdywalności raportu przez gracza. |
| Zaangażowanie po co najmniej 30 minutach | Ankieta właściciela odnotowała 15–29 min; wynik i pozostałe obserwacje są w [raporcie](PLAYABILITY_POLAND_112.md) | Próg czasu nie został osiągnięty; ankieta nie zastępuje pomiarów UI i zapisu w połowie budowy. |
| Ręczne porównanie dwóch priorytetów #162 przy tej samej skali i wyjaśnienie kompromisu | [PR #171](https://github.com/krisstoof/nations-at-play/pull/171), `tests/ui/run_region_comparison_tests.gd` i [ankieta #112](PLAYABILITY_POLAND_112.md) | Niezweryfikowane: testy potwierdzają implementację; ankieta nie potwierdza porównania dwóch priorytetów ani wyjaśnienia kompromisu. |

## Macierz eksperymentu inwestycji #174

| Kryterium | Pokrywające testy | Ograniczenie |
| --- | --- | --- |
| A/B dla SMALL, MEDIUM i LARGE w Polsce; cele +10 przy dniach 150, 180 i 210; sekwencje mieszane; ograniczone i nieograniczone wydatki; dodatni i ujemny bilans regionalny; widoczna prognoza kosztu, czasu, efektu i utrzymania | `tests/simulation/run_investment_balance_experiment_174_tests.gd`; `tests/ui/run_game_hud_tests.gd`; [raport i tabela](INVESTMENT_BALANCE_174.md); [pełny JSON](../../artifacts/pr-174-investment-balance/experiment.json) | Testy automatyczne nie mierzą zrozumienia gracza. Właściciel ocenił decyzje jako mało jasne i przejrzyste. Nie zmieniono domyślnych parametrów. |
| Sześć miesięcy bez decyzji oraz odczyt zapisu podczas budowy między A i B | `tests/simulation/run_investment_balance_experiment_174_tests.gd`; [raport](INVESTMENT_BALANCE_174.md) | Potwierdzono sumy modelu i kontrakty zapisu. Próba właściciela nie wskazała odrzuconej skali ani jej kompromisu. |
