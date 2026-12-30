# Zapis i odczyt kampanii

Aktualne zasady katalogu zapisów znajdują się w [SAVE_CATALOG.md](SAVE_CATALOG.md).

## Zakres i granice

Zapis kampanii jest niezależnym od scen formatem danych. `SimulationEngine.export_save_state()` udostępnia kontrolowaną migawkę, a `restore_save_state()` waliduje i zatwierdza pełną paczkę aktywnych regionów. `SaveGameSnapshot`, `SaveGameCodec`, `SaveGameValidator`, `SaveGameRepository` i `SaveGameService` rozdzielają przygotowanie danych, kodowanie, walidację, pliki i koordynację. UI nie odczytuje pól prywatnych silnika.

Nie zapisuje się katalogu świata, geometrii, siatek, scen, węzłów, sygnałów, rendererów ani obiektów Godota. Bazowa geografia i historyczne migawki ludności pozostają niezmienione. Dynamiczne stany regionów są wiązane ze stabilnym `region_id`; nieaktywne ADM2 nie są odtwarzane.

Stan terytorium w każdym aktywnym regionie zapisuje osobno właściciela, faktycznego kontrolera i oznaczenie sporu. `territorial_control_history` przechowuje uporządkowane zmiany z datą, stabilnym `reason_id` oraz poprzednim i nowym stanem. Odczyt sprawdza ciągłość historii od stanu początkowego scenariusza do stanu bieżącego przed zatwierdzeniem całej paczki regionów. Granice i ludność nie są przenoszone przez zmianę kontroli.

Zapis sprzed #23 bez historii i pola sporu odtwarza brak sporu oraz pustą historię, jeżeli właściciel i kontroler każdego aktywnego regionu nadal odpowiadają stanowi początkowemu scenariusza. Zapis z nieudokumentowaną zmianą własności lub kontroli jest jawnie odrzucany bez częściowego odtworzenia.

## Format v1 i precyzja

Plik ma rozszerzenie `.napsave`, jest tekstem JSON UTF-8 i zawiera `format_version`, `metadata`, `compatibility`, `payload` i `checksum`. Wersja v1 nie wykonuje fikcyjnych migracji; nieznana wersja zwraca `UNSUPPORTED_VERSION`. Jeden punkt (`SaveGameService`) będzie właścicielem przyszłych migracji.

Metadane zawierają ID i nazwę zapisu, wersję formatu i aplikacji, scenariusz, kraj, datę i krok gry oraz znaczniki UTC utworzenia i modyfikacji. Nowe zapisy dodają opcjonalne `modified_utc_usec`: 20-cyfrowy, uzupełniony zerami znacznik UTC w mikrosekundach, który porządkuje zapisy utworzone w tej samej sekundzie. Starsze zapisy v1 bez tego pola pozostają poprawne; pole wpływa wyłącznie na kolejność katalogu i nie trafia do stanu symulacji. Czas systemowy nie trafia do symulacji.

Każda wartość typu `int` w payloadzie jest kodowana jako obiekt `{"$int64":"-123"}`. Parser sprawdza kanoniczny zapis dziesiętny oraz zakres signed int64 przed konwersją. Zapobiega to pośredniemu zaokrągleniu liczb powyżej 2^53. Ułamkowa reszta zegara pozostaje skończonym `float`, gdyż jest wielkością ułamkową. Klucze słowników są sortowane do kanonicznej reprezentacji; kolejność tablic, m.in. regionów i zleceń, jest stabilna.

SHA-256 obejmuje kanoniczny dokument bez pola `checksum`. Zapis liczy sumę z wartości odczytanych z JSON, których użyje także późniejsza weryfikacja. Dzięki temu różnica zaokrąglenia ułamka mikrosekundy zegara nie unieważnia świeżo zapisanego pliku. Najpierw weryfikowana jest integralność, potem struktura, zgodność danych i semantyka domenowa. Hash wykrywa przypadkowe uszkodzenie, nie jest ochroną przed edycją zapisu przez gracza. Plik jest ograniczony do 64 MiB i 1 000 000 elementów.

## Zgodność zestawu danych

Fingerprint uwzględnia scenariusz i kraj, `dataset_id`, wersję schematu, datę referencyjną podziału, jawne ID datasetu populacyjnego, wersję oraz fingerprint domyślnych reguł symulacji, posortowaną listę aktywnych regionów oraz SHA-256 bazowych stanów populacji (ID, dostępność, wartość, źródło i data). Fingerprint reguł obejmuje centralny katalog typów, skal i efektów inwestycji. Zmiana efektów podnosi wersję reguł do `m3-2026-12-27`; walidator zachowuje zgodność z poprzednim fingerprintem M3 oraz trzema dokładnymi fingerprintami poprzedniej wersji M2, obejmującymi jej katalog inwestycji i obsługiwane warianty konfiguracji migracji. Nieznane fingerprinty nadal zwracają niezgodność zamiast pomijać kontrolę. Fingerprint nie zależy od ścieżek lokalnych, etykiet, stylu mapy, LOD ani geometrii renderowanej. Wersję reguł należy podnieść przy zmianie znaczenia zapisywanego stanu.

Właściciel i kontrolujący zapisani są oddzielnie od bazowego katalogu. Zapis przeznaczony dla innego fingerprintu nie jest odtwarzany.

Widok mapy jest stanem interfejsu poza fingerprintem. Nowsze zapisy zawierają CRS widoku; starsze zapisy Polski pozostają zgodne, ale przy wczytaniu do mapy EPSG:3035 kamera wraca nad Polskę z zachowaniem zoomu, ponieważ stare współrzędne ekranu używały innych granic i projekcji mapy.

## Trwały i pochodny stan

Silnik eksportuje datę scenariusza, datę bieżącą, indeks kroku, częściowy okres, ostatnie podsumowanie, kraj i saldo, licznik ID, aktywne inwestycje, finanse bieżącego i ostatniego okresu, konfiguracje gospodarki, utrzymania i migracji, ostatnie raporty migracji, historyczne raporty ukończonych i anulowanych inwestycji oraz aktywne regiony. Region przechowuje `employment_bonus_bps`; jego brak w starszym zapisie jest normalizowany do zera, a istniejąca pojemność mieszkaniowa pozostaje zachowana. Zlecenia i raporty inwestycji przechowują oddzielnie `investment_type_id` i `investment_scale`. Raport ukończenia przechowuje stabilne ID zlecenia, region, typ i skalę, daty, faktycznie pobrany koszt, populację używaną w obliczeniu, infrastrukturę, bonus zatrudnienia, pojemność mieszkaniową, atrakcyjność, wartości gospodarcze oraz dzienny koszt utrzymania przed i po efekcie. Raport anulowania zachowuje ID zlecenia, region, typ i skalę, datę startu i anulowania, koszt, zwrot, koszt netto oraz postęp. Typ projektu znajduje się także we wpisach projektów raportu miesięcznego i rocznego. Raporty są migawkami prymitywnych danych bez referencji do mutowalnego regionu i tekstów UI. Przy odczycie są walidowane i nie naliczają ponownie żadnych wartości.

Konfiguracja migracji v2 zawiera `spontaneous_min_bps` i `spontaneous_max_bps` obok dotychczasowych ustawień mieszkaniowych i ekonomicznych. Starsza konfiguracja z dokładnie czterema polami jest odczytywana z domyślnym zakresem 1–2 bps dla następnych zamknięć miesiąca. Zapis z poprzednim fingerprintem domyślnych reguł pozostaje zgodny tylko wtedy, gdy pozostałe pola zgodności są identyczne; po odczycie czteropolowa konfiguracja zostaje znormalizowana do v2. Istniejący raport miesiąca nie jest ponownie liczony ani uzupełniany wartościami typu migracji. Raport migracji v2 zapisuje przepływy ekonomiczne i spontaniczne osobno; historyczny raport v1 bez tego podziału pozostaje zgodny i wyświetla brak dostępnych danych historycznych o typie.

Klucze `investment_completion_reports` i `investment_cancellation_reports` są opcjonalne przy odczycie. Starszy zapis bez tych kluczy pozostaje zgodny i dostaje puste historie; brakujących raportów ani danych ekonomicznych nie odtwarza się wstecz. Nowe zapisy zachowują raporty przy dalszym odczycie i zapisie. Pole `investment_refunds_pln` w bieżącym i ostatnim okresie również jest opcjonalne dla starszych zapisów i jest normalizowane do zera. Konfiguracja `infrastructure_maintenance_config` zawiera wersję, indeks bazowy i koszt dzienny za punkt powyżej bazy. Księga `finance_ledger_version=3` zapisuje koszty dyplomatyczne oraz utrzymanie należne, zapłacone i niezapłacone; walidacja uzgadnia koszty z bilansem, a należność utrzymania z zapłatą i niedoborem. Starszy zapis bez konfiguracji przyjmuje bieżące domyślne parametry dla następnych kroków; nie dopisuje utrzymania do historii. Starszy okres bez księgi utrzymania lub kosztów dyplomatycznych normalizuje brakujące kwoty do zera. Region przechowuje właściciela, kontrolującego, infrastrukturę, znaną lub nieznaną populację, pokrycie zdolności pracy, rezerwacje, powiązane aktywne zlecenia i aktualną pojemność mieszkaniową. Populacja zero pozostaje różna od braku pomiaru.

Dziennik nie dodaje osobnego, pochodnego rejestru. Po wczytaniu interfejs odtwarza wpisy, nazwy regionów, skróty i sortowanie z raportów ukończenia i anulowania oraz bieżącego katalogu regionów. Wyszukiwanie, filtry, sort, strona, fokus, zaznaczenie i otwarty raport są stanem tymczasowym interfejsu; przy zmianie kampanii dziennik jest konfigurowany od nowa i nie zachowuje selekcji z poprzedniego zapisu.

Aktywne inwestycje odtwarzane są jako zapisane zlecenia. Jawne migracje starszych danych ustawiają brakujący `investment_type_id` na `TRANSPORT`, w tym dla aktywnych zleceń i raportów ukończenia/anulowania oraz wpisów raportów miesięcznych i rocznych. Odczyt nie wykonuje komendy zakupu, nie pobiera ponownie kosztu, nie resetuje postępu i nie nakłada efektu. Utrwalony koszt, czas trwania i efekt pozostają kontraktem zlecenia, także gdy domyślne parametry katalogu zostały później zmienione. Nieznany typ lub znany, lecz niedostępny typ projektu powoduje odrzucenie danych. `WorldState.initialize()` nadal odrzuca zlecenia w nowym scenariuszu; kontrolowane odtworzenie waliduje regiony i zlecenia, a następnie używa batchowego `replace_region_states()` przed oddaniem stanu UI.

Finanse v3 walidują saldo otwarcia plus zmianę netto równe saldu zamknięcia, wpływy inwestycyjne plus zwroty minus koszt projektów, koszty dyplomatyczne i zapłacone utrzymanie równe zmianie netto oraz należność utrzymania równą zapłacie plus niedoborowi. Zwrot jest księgowany wyłącznie przy skutecznym anulowaniu, utrzymanie najwyżej do dostępnego salda po dziennym wpływie, a żadna z kwot nie jest ponownie naliczana przy odczycie. Starsze finanse bez pól utrzymania lub kosztów dyplomatycznych są odczytywane z historycznymi zerami. Zamknięte dni nie są księgowane przy odczycie. Pochodne prognozy ekonomiczne wylicza istniejący kalkulator.

Zegar przechowuje wersję konfiguracji, pauzę z migawki, poziom prędkości, mikrosekundy długości dnia, akumulator, signed fractional remainder i limit kroków. Konfiguracja v4 używa stałego dnia o długości 1 000 000 mikrosekund i temp `0,25`, `0,5`, `1` oraz `3` dni/s. Migawki v1 bez pola `config_version` mapują dawne tempa `0,5`, `1` i `2` dni/s na poziomy v4 `2`, `3` i `4`, skalując ułamek dnia. Migawki v2 mapują zapisane poziomy `1`, `2`, `3`, `4`, `5` (odpowiednio `1`, `3`, `7`, `15`, `30` dni/s) na v4 `3`, `4`, `4`, `4`, `4`. Migawki v3 mapują poziomy `1`, `2`, `3` (`1`, `3`, `7` dni/s) na v4 `3`, `4`, `4`; data, długość dnia, akumulator i reszta pozostają bez zmian. Po wczytaniu zegar jest bezpiecznie zatrzymany, jak w dotychczasowym przepływie; następne wznowienie kontynuuje zachowany akumulator. Przewijanie do wydarzenia jest stanem tymczasowego sterownika i nie trafia do zapisu.

Pozycja i przybliżenie kamery, tryb mapy, wybrany aktywny region i stan legendy są osobną częścią `payload.view`. Węzły, animacje, tooltipy, tymczasowe powiadomienia i formularze nie są odtwarzane.

Format v1 akceptuje `map_mode: 2` dla warstwy **Zmiana ludności** i `map_mode: 3` dla **Kontroli terytorium**. Starsze zapisy z trybem 0 lub 1 pozostają zgodne. Warstwa kontroli koloruje aktywne obszary według faktycznego kontrolera; spór, mieszana kontrola ADM1 i brak stanu kampanii mają osobne oznaczenia. Wersje sprzed #79 nie rozpoznają trybu 2, a wersje sprzed #23 nie rozpoznają trybu 3.

Migawka raportu miesięcznego zapisywana jest w opcjonalnym polu `monthly_report_state`: wersja schematu, liczba dni, kompletność regionalnych liczników produkcji oraz ukończenia projektów z bieżącego miesiąca. Przy odczycie walidowane są regiony, daty, sumy gospodarki i powiązania projektu. Brak tego pola w starszym zapisie pozostaje zgodny; przy wznowieniu środka miesiąca brakujące wcześniejsze liczniki oznaczają niepełny następny raport. Zamknięte raporty zachowują własną migawkę i nie są odtwarzane z ograniczonego dziennika.

Roczny raport używa opcjonalnego pola `annual_report_state` w wersji schematu 1. Zawiera wyłącznie akumulator bieżącego roku i ostatnie zamknięte rozliczenie. Akumulator przechowuje sumy zamkniętych ksiąg miesięcznych, początkową i końcową migawkę regionów oraz skrócone odnośniki do ukończonych projektów; nie powiela raportów inwestycji ani pełnej historii świata. Zapis po zmianie roku zachowuje ostatni raport i rozpoczyna pusty akumulator 1 stycznia. Starszy zapis bez tego pola rozpoczyna oznaczony jako niepełny okres bez odtwarzania poprzednich miesięcy i bez porównania z nieznaną migawką początkową.

## Bezpieczny zapis i kopie

Pliki legacy w katalogu user://saves/: slot_01, slot_02, slot_03 i quicksave nadal są rozpoznawane wraz z kopiami .bak. Nowe kampanie ręczne i autosave’y opisuje [SAVE_CATALOG.md](SAVE_CATALOG.md); nazwa kampanii nie tworzy ścieżki.

Repository zapisuje plik `.tmp` w tym samym katalogu, zamyka go, ponownie parsuje i sprawdza checksumę. Dopiero wtedy kopiuje poprzedni poprawny plik do `.bak`, zastępuje plik główny i weryfikuje wynik. Zapis przez `SaveGameService` sprawdza przed kopiowaniem również semantykę stanu na odizolowanym silniku; strukturalnie poprawny, lecz domenowo błędny plik nie nadpisze backupu. Wadliwy plik główny nie zastępuje poprawnego backupu. Odczyt najpierw sprawdza dokument główny oraz kopię, a gdy może użyć backupu, pokazuje jego metadane i wymaga świadomego potwierdzenia gracza. Brak lub uszkodzenie pliku głównego nie powoduje automatycznego odtworzenia backupu. Operacje używają `DirAccess` i ścieżek absolutnych Godota, także na Windows.

## Bezpieczne wczytywanie i błędy

Ręczne nadpisanie istniejącego slotu wymaga niepustej nazwy kampanii. Po otwarciu menu fokus trafia do pola nazwy, a próba zapisu pustej wartości pokazuje walidację i przywraca fokus bez zmiany zapisu. Potwierdzenie wskazuje nazwę i datę kampanii, która zostanie zastąpiona; `Enter` zatwierdza, a `Escape` lub **Anuluj** pozostawia slot bez zmian. Udany zapis tworzy `.bak` z poprzedniej kampanii. Błąd zapisu jest komunikowany osobno i nie usuwa dostępnej kampanii ani jej kopii. Zasady te dotyczą slotów `slot_01`–`slot_03`; ich liczba i format zapisu nie zmieniają się.

Etap przygotowania odczytuje ograniczony plik, sprawdza JSON, checksumę, wersję, metadane, kompatybilność, zegar oraz pełny stan domenowy w odizolowanej instancji silnika. Weryfikowane są wymagane pola, zachowanie znanych populacji, bilans ludności, kalendarz okresu bieżącego i ostatniego, ciągłość sald, migracje, regiony i zlecenia. Silnik buduje wszystkie `RegionState` i zlecenia w pamięci i weryfikuje relacje ID oraz równania księgowe. Dopiero pełny sukces zatwierdza stany jedną operacją świata. Niepoprawny odczyt nie zmienia bieżącej kampanii. Po zatwierdzeniu UI odświeża mapę, legendę, wybór, finanse, inwestycje, datę i zegar; reader zachowuje ten sam obiekt świata i silnika, więc nie dubluje sygnałów.

Warstwy zwracają jawne kody, m.in. `FILE_NOT_FOUND`, `FILE_TOO_LARGE`, `FILE_READ_FAILED`, `FILE_WRITE_FAILED`, `INVALID_JSON`, `INVALID_FORMAT`, `UNSUPPORTED_VERSION`, `CHECKSUM_MISMATCH`, `INCOMPATIBLE_DATASET`, `INVALID_VIEW_STATE`, `INVALID_CLOCK` i `RESTORE_FAILED`. UI wyświetla krótkie komunikaty po polsku, bez stack trace.

## Przykład syntetyczny

```json
{
  "format_version": {"$int64": "1"},
  "metadata": {"save_id": "fixture-1", "save_name": "Test", "country_id": "PL"},
  "compatibility": {"scenario_id": "test", "fingerprint": "..."},
  "payload": {
    "simulation": {"current_date": "2025-01-01", "step_index": {"$int64": "0"}, "regions": []},
    "clock": {"paused": true, "speed": {"$int64": "1"}},
    "view": {"camera_x": 0.0, "camera_y": 0.0, "zoom": 1.0}
  },
  "checksum": {"algorithm": "SHA-256", "value": "..."}
}
```

Przykład pokazuje kodowanie typu int; pełny plik zawiera wszystkie wymagane metadane i pola regionów.

## Weryfikacja

```sh
godot --headless --path . --script res://tests/simulation/run_save_game_tests.gd
godot --headless --path . --script res://tests/ui/run_save_game_integration_tests.gd
godot --headless --path . --script res://tests/simulation/benchmark_save_game.gd
```

Testy używają wyłącznie izolowanych katalogów `.godot/` i nie otwierają slotów gracza. Benchmark osobno mierzy przygotowanie migawki, serializację, SHA-256, zapis, odczyt, parsowanie/walidację i odtworzenie dla 16, 380 i 1000 regionów. Tworzy wyłącznie scenariusze syntetyczne. Sprawdza też, że payload nie zawiera geometrii ani siatek. Synchronizacja asynchroniczna nie jest potrzebna bez pomiarów wskazujących problem responsywności.

Pojedynczy przebieg Godot 4.8 (syntetyczna kampania z zamkniętym miesiącem, przepływami migracji i jedną aktywną inwestycją) zmierzył:

| Aktywne regiony | Rozmiar | Migawka | Serializacja | SHA-256 | Zapis | Odczyt | Parsowanie | Walidacja | Odtworzenie |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 16 | 24 633 B | 4 179 µs | 3 012 µs | 72 µs | 379 µs | 433 µs | 2 662 µs | 33 µs | 958 µs |
| 380 | 4 155 552 B | 1 257 239 µs | 1 144 600 µs | 13 115 µs | 3 486 µs | 3 604 µs | 966 079 µs | 283 µs | 414 573 µs |
| 1000 | 10 945 607 B | 3 176 831 µs | 2 980 470 µs | 33 240 µs | 8 732 µs | 9 318 µs | 2 473 271 µs | 421 µs | 1 324 821 µs |

To pojedyncze pomiary headless, nie profilowanie wielu rozgrzanych iteracji. Koszt wzrasta przez szczegółowe przepływy migracji; nie uzasadnia to jeszcze pracy asynchronicznej przy polskiej mapie (16 regionów). Syntetyczny przypadek 1000 regionów zajmuje ok. 10,9 MB i pozostaje poniżej limitu pliku.

Ręcznie: uruchomić scenę z danymi PRG, zapisać kampanię do pustego slotu, rozpocząć inwestycję, wykonać część dni, zmienić tryb mapy i zaznaczenie, zapisać ponownie, zamknąć i otworzyć grę, a następnie wczytać slot. Sprawdzić stan zlecenia, budżet, datę, populację/migracje, widok mapy i pauzę. F5 nadpisuje szybki zapis, F9 prosi o potwierdzenie, Menu/Escape otwiera okno slotów.
