# Tryby mapy

## Zakres

`MapModeController` koordynuje tryby `ADMINISTRATIVE = 0`, `POPULATION = 1` i `POPULATION_CHANGE = 2`. Na starcie działa tryb administracyjny. Zmiana trybu przygotowuje kolory dla wszystkich istniejących regionów, sprawdza kompletność wyniku, a dopiero potem aktualizuje bazowe kolory `RegionMapView`. Ponowne wybranie bieżącego trybu nie emituje sygnału i nie przemalowuje mapy.

Przepływ danych ludnościowych:

1. `PopulationDataLoader` wczytuje i weryfikuje zestaw Issue #10 podczas inicjalizacji mapy.
2. `PopulationSnapshot` trafia do `WorldCatalog` pod stabilnym `region_id`.
3. `PopulationMapMode` pobiera wartości z katalogu i przekazuje je do czystej klasyfikacji `PopulationColorScale`.
4. `MapModeController` zastosowuje kolor do wszystkich widoków regionów; panel legendy dostaje ten sam opis przedziałów.

Dane nie są ponownie odczytywane z pliku podczas przełączania trybu. Gdy loader nie ma poprawnego zbioru ludnościowego, administracyjny tryb pozostaje dostępny, a tryb ludnościowy używa koloru „Brak danych”.

## Znaczenie kolorów

Mapa pokazuje **całkowitą liczbę mieszkańców jednostki administracyjnej w osobach**, a nie gęstość zaludnienia. Klasy są stałe i nie zależą od widocznych regionów:

| Przedział `population_people` | Kolor |
| --- | --- |
| 0 – poniżej 1 000 000 | `#FFF3D6` |
| 1 000 000 – poniżej 1 500 000 | `#FDD49E` |
| 1 500 000 – poniżej 2 000 000 | `#FDBB84` |
| 2 000 000 – poniżej 3 000 000 | `#FC8D59` |
| 3 000 000 – poniżej 4 000 000 | `#E34A33` |
| 4 000 000 i więcej | `#B30000` |
| Brak migawki | `#687582` |

Dolna granica każdego przedziału jest włączona, górna wyłączona. Zero jest prawidłową wartością i trafia do pierwszej klasy. Wartość ujemna lub niecałkowita jest nieprawidłowa i nie zostaje przedstawiona jako poprawny pomiar.

Tryb administracyjny odtwarza kolor zachowany podczas budowy `RegionMapView`. Kolor administracyjny nie jest wyliczany z koloru aktualnego trybu ani z `MeshInstance2D.modulate`. W trybie ludnościowym siła tintu zaznaczenia jest ograniczona, aby nie sugerować innej klasy; złoty obrys i stan wyboru pozostają niezależne od klasyfikacji. Odznaczenie przywraca dokładnie kolor bieżącego trybu.

## Legenda i porównywalność

`MapLegendPanel` pobiera zakresy i próbki bezpośrednio z `PopulationColorScale`. Pokazuje jednostkę, liczbę dostępnych województw, a gdy katalog zawiera komplet zgodnych migawek ADM1 danego kraju — sumę, nazwę kraju, datę i źródło. Zbiór do agregacji pochodzi z `WorldCatalog.get_region_ids_at_level(country_id, 1)` i jest niezależny od renderowanych regionów. Renderer z jednym województwem nadal może prezentować pełną sumę kraju z kompletnego katalogu. Kolory są przygotowywane wyłącznie dla identyfikatorów renderera. Widok samych jednostek ADM2 nie pokazuje sumy ADM1; dodatkowe ADM2 w widoku zawierającym ADM1 nie są do niej doliczane. Danych różnych krajów nigdy nie sumuje się razem, a dla wielopaństwowego widoku ukrywa się sumę krajową.

Przy brakujących rekordach legenda pokazuje pokrycie (np. 15 z 16 województw), a sumy krajowej nie wyświetla. Brak całego zbioru jest opisany jako „Brak danych ludnościowych”. Jeśli źródła, daty lub oznaczenia danych syntetycznych nie są zgodne, legenda sygnalizuje niejednorodność i ukrywa jedną wspólną sumę, datę i źródło. Dane syntetyczne mają oznaczenie „Dane testowe”.

Suma Polski powstaje wyłącznie z kompletnego zbioru województw `PL`, poziomu ADM1. Dodatkowe regiony, takie jak powiaty ADM2, mogą otrzymać kolor na podstawie własnej migawki, ale nie są doliczane do sumy ADM1.

## Zmiana ludności

`PopulationChangeMapMode` odejmuje liczebność na otwarciu od liczebności na zamknięciu ostatniego okresu. W obecnym modelu różnica jest równa saldu migracji w regionie. Legenda podaje nazwę miesiąca, rok i pierwszą oraz ostatnią datę faktycznie rozliczonego okresu. Przy pierwszym okresie rozpoczętym po pierwszym dniu miesiąca data początkowa odpowiada startowi scenariusza. Przed pierwszym zamknięciem legenda informuje o braku porównania.

Pomarańcz oznacza spadek (▼), błękit i niebieski wzrost (▲), jasna barwa zero (=), a szarość brak danych (—). Progi są stałe i symetryczne. Bezwzględna zmiana 1–99 osób jest mała, 100–999 umiarkowana, od 1 000 duża. W próbnej kampanii z dwoma małymi projektami styczniowe salda migracji sięgały od −1 101 do +3 264 osób, z wieloma spadkami o kilkaset osób. Stałe progi zachowują czytelną skalę również przy jednym wyniku odstającym i pozwalają porównywać kolejne miesiące.

Aktywny tryb przelicza prezentację po `month_closed`, także przy zerowych zmianach, oraz po wczytaniu. Włączenie warstwy odczytuje ostatni zapisany okres. `MapChangeOverlay` używa stałej wielkości etykiet na ekranie i mechanizmu unikania kolizji z etykiet mapy. Przy oddaleniu część etykiet ustępuje miejsca sąsiadom i większe wartości pokazuje w tysiącach osób. Po przybliżeniu pojawia się więcej dokładnych wartości z jednostką.

## Wyróżnienia inwestycji

`MapChangeOverlay` tworzy `MapChangeMarker` z raportu, używając jego identyfikatora oraz różnicy między zapisanymi indeksami infrastruktury. Wyróżnienie korzysta z punktu etykiety, jeżeli trafia on w region, a w pozostałych przypadkach ze środka trójkąta gotowej siatki. Obrys współdzieli siatkę z mechanizmem zaznaczenia i pozostaje wizualnie niezależny od złotej obwódki zaznaczenia.

Efekt trwa 6 sekund rzeczywistego czasu. Przycisk **Animacje** przełącza łagodne pojawianie i wygaszanie na statyczną prezentację o tym samym czasie trwania. Po kliknięciu **Pokaż region** z mapą synchronizowany jest wybrany raport, również gdy dla regionu istnieją nowsze wyniki. Automatyczny efekt nie zmienia widoku ani czasu symulacji.

## UI i integracja

Przełącznik i zwijana legenda dla obu trybów ludnościowych znajdują się po lewej stronie. Ich kontrolki obsługują własne kliknięcia i przewijanie, a oznaczenia bezpośrednio na mapie przepuszczają kliknięcia. Podczas odsłaniania zaznaczonego punktu kamera otrzymuje prostokąty osłonięte przez HUD, przeliczone do lokalnych współrzędnych `MapArea`.

API dla przyszłych trybów może dodać nową wartość enum i osobny moduł przygotowujący mapę `region_id` na kolor oraz opcjonalny model legendy. Zbiór powinien być przygotowany przed modyfikacją widoków. Nowy tryb nie powinien tworzyć kolejnej kopii geometrii ani sterować jej transformacją.

## Testy

Uruchom testy trybów bez pobierania danych PRG:

```sh
godot --headless --path . --script res://tests/map/run_map_mode_tests.gd
```

Testy sprawdzają granice klasyfikacji, produkcyjny zestaw GUS, brakujące i niejednorodne pomiary, pełną sumę katalogową przy częściowo renderowanych ADM1, widok ADM2 i wielu państw, dynamiczną wysokość selektora oraz integrację rzeczywistej sceny `main.tscn` z syntetyczną geometrią i bezpiecznym obszarem kamery.
