# Model domenowy świata

Cykl życia sesji, inicjalizację scenariusza, kroki i interfejs odczytu opisuje [rdzeń symulacji](SIMULATION_CORE.md).

Model [MVP](../MVP.md) działa bez drzewa scen, renderera i autoloadów. Skrypty w `scripts/domain/` dziedziczą po `RefCounted`. Kod wywołujący ładuje je przez `preload`, również przed pierwszym importem edytora.

```mermaid
classDiagram
    WorldState --> WorldCatalog : zamrożony katalog
    WorldCatalog --> CountryDefinition
    WorldCatalog --> RegionDefinition
    WorldCatalog --> PopulationSnapshot : opcjonalnie
    RegionDefinition --> GeometryReference
    WorldState --> RegionState : aktywne regiony
    WorldState --> TerritorialControl : stan początkowy
    RegionState --> TerritorialControl : stan bieżący
    RegionState --> PopulationState : opcjonalnie
```

## Definicje i źródła

- `CountryDefinition(id, name, source_code)` jest jedynym korzeniem ADM0 kraju. Polska ma ID i kod kraju `PL`. Kod obiektu A00 w PRG to osobny identyfikator źródłowy `0`.
- `RegionDefinition(id, name, country_id, parent_id, admin_level, source_code, geometry_reference, administrative_unit_type)` opisuje jednostkę źródłową. ADM1 wskazuje kraj, każdy następny poziom wskazuje region o jeden poziom wyżej w tym samym kraju. Pole rodzaju jednostki jest używane dla ADM2, np. `land_county` lub `city_with_county_rights`. Rejestracja rodzica przed dzieckiem i unikalne ID wykluczają cykle.
- `WorldCatalog` indeksuje kraje, regiony, dzieci i po jednym opcjonalnym pomiarze ludności na region. `get_children` zwraca bezpośrednie dzieci, a `get_region_ids` wszystkie poziomy kraju. `get_region_ids_at_level` filtruje po poziomie administracyjnym i służy między innymi do odrębnego zestawu 16 ADM1. `add_regions` sprawdza całą partię przed zmianą indeksów, co pozwala atomowo dodać opcjonalne ADM2. Listy są kopiowane i sortowane leksykograficznie. `get_parent_id` zwraca pusty tekst dla korzenia lub nieznanego ID. Zapytania o brakujący obiekt zwracają `null`.
- ID są tekstowe i niezależne od nazw oraz polityki. Przykładowa ścieżka to `PL` → `PL-ADM1-14` → `PL-ADM2-1412` → `PL-ADM3-1412011`. Oryginalny kod, np. `"02"`, pozostaje tekstem. Format TERYT dotyczy polskiego scenariusza. Podziały i połączenia wymagają jawnej migracji ID między wersjami danych.

### Kontrakt importera #4 i pakiet ADM2

Na podstawie [dokumentacji PRG](../data/ADMINISTRATIVE_BOUNDARIES.md) importer sprawdza [manifest](../../data/manifests/prg-pl-2025.json), dopasowuje 16 par A01 do rejestru projektu, a następnie dopasowuje 380 par kodów A02 do urzędowego TERC z tą samą datą. Kody powiatów pozostają tekstami, a pola rodzajów pochodzą z `NAZWA_DOD`. Kraj i wszystkie ADM1 muszą być zarejestrowane przed atomową partią ADM2. `GeometryReference` zachowuje identyfikator zbioru, klucz `JPT_KOD_JE`, źródłowy CRS, datę podziału i opcjonalną datę geometrii. Współrzędne, części wielokątów, otwory i uproszczone linie pozostają poza domeną. Nie zmieniać źródłowego CRS po konwersji.

## Ludność i kontrola

`PopulationSnapshot(region_id, total_population, source_id, reference_date, is_synthetic, source_name)` zachowuje historyczny pomiar i opcjonalną etykietę źródła do prezentacji. Dla rzeczywistych danych wymagana jest data, preferowana w MVP to 2024-12-31. `DomainDate` sprawdza istniejący dzień kalendarza w formacie YYYY-MM-DD. Tylko jawnie syntetyczny pomiar może pomijać datę. `WorldCatalog.add_population_snapshots()` weryfikuje całą partię przed atomowym dopisaniem jej do niezapieczętowanego katalogu. Scenariusz przekazuje liczbę osób do nowego `PopulationState`. Aktualizacje nie zmieniają pomiaru.

Liczby osób są całkowite. Obowiązuje `0 ≤ reserved_workforce ≤ workforce_capacity ≤ total_population`. Przy `workforce_known = true` dostępność jest różnicą pojemności i rezerwacji. Przy `false` oba pola muszą wynosić zero, a `available_workforce` zwraca `null`. Nie szacujemy pracowników z liczby mieszkańców. Brak `PopulationState` oznacza brak pomiaru, a `PopulationState.new(0)` znane zero mieszkańców.

`TerritorialControl(owner_country_id, controller_country_id)` rozdziela właściciela i faktycznego kontrolera. Obaj muszą istnieć w katalogu. Zmiana jednego z nich zachowuje źródłowe `country_id`, hierarchię i geometrię. `get_initial_territorial_control` zachowuje wartość z inicjalizacji.

## Inicjalizacja i zmiany

Konstruktory tworzą kandydatów. `is_valid()` sprawdza lokalne warunki, katalog i świat dodatkowo weryfikują powiązania. Operacje zapisujące zwracają `Error`. Wynik inny niż `OK` pozostawia poprzedni stan. Po udanym `initialize` katalog jest zamknięty dla dalszych wpisów, także dla innych użytkowników tej samej instancji. Można utworzyć kolejny świat na tym katalogu. Dany świat można zainicjalizować tylko raz.

Stan regionu zmienia się przez wymianę całej wartości w `WorldState`. `replace_region_state` przyjmuje indeks infrastruktury 0–100 i listę unikalnych, niepustych ID zleceń. Przy starcie lista musi być pusta. Indeks jest parametrem gry. `update_population` i `update_territorial_control` zachowują pozostałe pola. Wcześniej pobrana wartość pozostaje historycznym odczytem. Po zmianie trzeba ponownie wywołać `get_region_state`.

Pola publiczne wartości odrzucają bezpośrednie przypisanie. Tablice wejściowe i wyjściowe są kopiowane. GDScript nie wymusza prywatności pól z prefiksem `_`. Bezpośrednie zmiany takich pól, ponowne wywołanie `_init` i manipulacja skryptem są poza kontraktem API.

### Przykład jednego regionu z syntetyczną ludnością

Przykład zakłada aliasy `preload` jak w [testach](../../tests/domain/run_domain_tests.gd).

```gdscript
func start_example(world: WorldState) -> Error:
	var catalog := WorldCatalog.new()
	var id := "PL-ADM1-14"
	var geo := GeometryReference.new("prg-pl-2025", "14", "EPSG:4258", "2025-01-01", "")
	var region := RegionDefinition.new(id, "mazowieckie", "PL", "PL", 1, "14", geo)
	var snapshot := PopulationSnapshot.new(id, 100, "fixture", "2024-12-31", true)
	var err := catalog.add_country(CountryDefinition.new("PL", "Polska", "PL"))
	if err != OK:
		return err
	err = catalog.add_region(region)
	if err != OK:
		return err
	err = catalog.add_population_snapshot(snapshot)
	if err != OK:
		return err
	var population := PopulationState.new(snapshot.total_population)
	var state := RegionState.new(id, TerritorialControl.new("PL", "PL"), 25, population)
	return world.initialize(catalog, [id], [state])
```

## Stały podział symulacji i agregacja

W MVP aktywnych jest 16 województw. Każdy aktywny region wymaga dokładnie jednego stanu. Nie wolno jednocześnie aktywować przodka i potomka. `get_active_region_ids()` zwraca posortowaną kopię kluczy. Załadowanie definicji powiatu nie aktywuje go.

`world.aggregate_population("PL")` przechodzi w dół hierarchii źródłowej do pierwszego aktywnego regionu każdej gałęzi. Tam dodaje bieżącą ludność i kończy tę gałąź. Zapytanie o nieaktywnego potomka aktywnego regionu nie dzieli ludności przodka. Zmiany polityczne nie zmieniają zakresu sumy.

| Pole wyniku | Interpretacja |
| --- | --- |
| `found` | ID istnieje w katalogu świata |
| `subtotal` | Suma wyłącznie znanych wartości, również przy niepełnych danych |
| `known_regions`, `unknown_regions` | Liczby aktywnych regionów z pomiarem i bez pomiaru |
| `coverage_complete` | Każda załadowana gałąź obszaru ma aktywnego reprezentanta |
| `complete` | Pełne pokrycie i brak nieznanych wartości |
| `total_population` | Pełny wynik albo `null` przy braku danych, pokrycia lub ID |

Kompletność dotyczy tylko katalogu. Przykład z jednym regionem nie potwierdza pełnego pokrycia Polski. Za zgodność z rzeczywistym terytorium odpowiada scenariusz. Model nie zmienia poziomu symulacji podczas gry, nie importuje demografii i nie wykonuje zleceń.

## Testy

W katalogu projektu wykonać polecenie z lokalnym plikiem wykonywalnym Godot 4.

```sh
godot --headless --path . --script res://tests/domain/run_domain_tests.gd
```

Runner odczytuje CSV wyłącznie jako dane testowe hierarchii. Wszystkie wartości ludności są syntetyczne. Wypisuje liczbę udanych i nieudanych sprawdzeń i zwraca niezerowy kod przy błędzie. Nie wymaga wtyczek ani surowego archiwum PRG.
