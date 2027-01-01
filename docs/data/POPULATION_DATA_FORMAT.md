# Dane ludności województw Polski

## Zakres i źródło

Zestaw zawiera 16 wartości populacji województw (ADM1), w osobach, na dzień **2024-12-31**. Źródłem jest Główny Urząd Statystyczny, *Rocznik Demograficzny 2025*, tablica II, drukowana strona 34 ([publikacja PDF](https://stat.gov.pl/files/gfx/portalinformacyjny/pl/defaultaktualnosci/5515/3/19/1/rocznik_demograficzny_2025_pl.pdf)). Podział administracyjny odnosi się do 2025-01-01. Suma krajowa z tabeli, zweryfikowana wobec 16 rekordów, wynosi **37 489 087 osób**.

Wartości zostały przepisane z tabeli i powiązane z dwucyfrowym kodem TERYT oraz stabilnym `region_id`. Dane nie są syntetyczne. Nie wyliczamy danych dla powiatów ani innych dat. Pochodzenie, daty, jednostka, expected aggregate oraz SHA-256 źródła i pliku runtime znajdują się w [metadata.json](../../data/population/pl-adm1-2024/metadata.json).

Zasady GUS dotyczące ponownego wykorzystania wymagają podania źródła, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu. Projekt nie przypisuje publikacji licencji CC. GUS zastrzega brak odpowiedzialności za wyniki przetworzenia. Pełne omówienie znajduje się w [rejestrze licencji i źródeł](DATA_LICENSING.md).

## Produkty i deterministyczne przygotowanie

- `PL_ADM1_POPULATION_2024.csv` jest małym, kanonicznym rejestrem źródłowym z kolumnami `region_id`, `teryt_code`, `population_people`.
- `metadata.json` opisuje publikację, daty, zakres i skróty plików.
- `population.json` jest produktem runtime odczytywanym przez Godot.
- `tools/data/import_gus_population.py` waliduje klucze, komplet 16 województw oraz sumę 37 489 087, a następnie zapisuje stabilnie uporządkowany JSON. Uruchom `python tools/data/import_gus_population.py`; `--check` sprawdza aktualność bez zapisu.

SHA-256 w metadanych obejmuje dokładne bajty CSV i runtime JSON. Loader Godota weryfikuje runtime hash oraz, jeśli CSV jest dostępny (np. uruchomienie z repozytorium), hash CSV. Waliduje też wymagane pola i typy metadanych, komplet rekordów, unikalność ID, zgodność z TERYT, powiązanie z istniejącymi regionami, nieujemne całkowite wartości i sumę krajową. Snapshoty są dopisywane partią do `WorldCatalog` dopiero po zweryfikowaniu wszystkich rekordów, przed zamknięciem katalogu.

## Zachowanie przy braku danych

Mapa pozostaje dostępna, jeżeli plik populacji nie istnieje albo jego walidacja nie przejdzie. Loader zapisuje ostrzeżenie diagnostyczne, nie rejestruje częściowych snapshotów, a panel pokazuje „Brak danych”. Brak wartości nie oznacza zera. Snapshot jest historycznym pomiarem źródłowym; `PopulationState` pozostaje odrębnym, zmiennym stanem symulacji.

`PopulationSnapshot.source_id` przechowuje stabilny identyfikator `GUS-RD-2025-II`; `source_name` dostarcza czytelną nazwę źródła do panelu. `reference_date` pozostaje datą 2024-12-31.

## Import CSV przez Godot

Godot domyślnie może interpretować CSV jako arkusz tłumaczeń. Marker [docs/data/.gdignore](.gdignore) wyłącza skanowanie tego wąskiego katalogu przez importer zasobów. Chroni to zarówno rejestr TERYT, jak i CSV populacji przed generowaniem `.translation` oraz `.csv.import`, nie wyłączając właściwych zasobów lokalizacyjnych w innych katalogach. Pliki w ignorowanym katalogu nadal są śledzone przez Git i czytelne przez `FileAccess` oraz skrypty Pythona. Runtime korzysta z osobnego JSON w `data/population/`.

## Testy

```sh
python -m unittest discover -s tests/gis -v
python tools/data/import_gus_population.py --check
godot --headless --path . --script res://tests/data/run_population_data_tests.gd
godot --headless --path . --script res://tests/domain/run_domain_tests.gd
godot --headless --path . --script res://tests/ui/run_region_info_tests.gd
```

## Zgodność z katalogiem i walidacja CSV

Loader wiąże każdy rekord z `RegionDefinition` z `WorldCatalog`: sprawdza jego ID, kod TERYT, kraj i poziom administracyjny. Wymaga też dokładnego pokrycia wszystkich regionów wskazanego kraju i poziomu. Dodatkowy ADM2 lub region innego kraju nie zmienia kompletności zestawu ADM1; dodatkowy albo brakujący ADM1 w tym samym kraju powoduje odrzucenie bez częściowego zapisu.

Importer odczytuje [PL_ADM1_REGISTRY.csv](PL_ADM1_REGISTRY.csv) jako rejestr oczekiwanych ID i kodów. Sprawdza nagłówek oraz liczbę pól w każdym wierszu, wymagane wartości, ASCII digits dla kodów i populacji, unikalność i zachowanie dwucyfrowych kodów z zerem wiodącym. Niepoprawny wiersz zgłasza numer linii i przerywa przed zapisem któregokolwiek produktu.

Reguły [.gitattributes](../../.gitattributes) wymuszają LF wyłącznie dla kanonicznego CSV populacji, rejestru używanego przez importer oraz runtime JSON tego zestawu. CSV jest odczytywany bez konwersji końców linii, a JSON jest emitowany jako UTF-8 bez BOM z końcowym LF. Skróty SHA-256 są liczone na tych bajtach i nadal weryfikowane podczas generowania oraz w Godocie.

## Wielokrajowy indeks danych M3

`data/population/index.json` wskazuje zestawy przez ich pliki metadanych. Loader sprawdza każdą paczkę na stagingowym `WorldCatalog` i publikuje snapshoty atomowo dopiero po weryfikacji całego indeksu. Starsze metadane Polski pozostają obsługiwane. Schemat 2 dopuszcza źródłowy plik danych inny niż CSV i elastyczne kody administracyjne, z zachowaniem identyfikatora oraz kodu z istniejącego katalogu.

Dane zagraniczne w tej partii pochodzą z Eurostatu za 2025-01-01. Są widoczne w trybie ludności i podglądzie ADM0/ADM1. Wartość źródłowa jest wyświetlana, gdy reader kampanii nie ma stanu dla danego państwa. Nie jest dopisywana do `PopulationState`, finansów, gospodarki modelowej ani migracji. Tryb zmiany ludności nadal wymaga rzeczywistych porównań kampanii.
