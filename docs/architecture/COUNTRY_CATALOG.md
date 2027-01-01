# Katalog krajów i dostępności M3

Plik `data/europe/country_catalog.json` zawiera identyfikatory, źródłowe kody, rodziców i pokrycie danych dla zakresu europejskiego Natural Earth 5.1.1. Rejestr można załadować bez plików geometrii przez `CountryRegistry`. Loader mapy porównuje z nim identyfikatory krajów i regionów, zanim doda geometrię do `WorldCatalog`.

## Identyfikatory

- ID kraju zachowuje używany przez mapę kod ISO alpha-2 znormalizowany przez importer. Wyjątki `FRA → FR`, `NOR → NO` i `KOS → XK` są zapisane w manifeście Natural Earth. Rejestr wskazuje pola importowane `iso_alpha2` i `iso_alpha3` obok każdego kraju.
- ID ADM0 ma postać `ADM0-<country_id>`. ID niższego szczebla ma postać `<country_id>-ADM<level>-<source_code>`. Lokalny kod zawsze jest kwalifikowany krajem i poziomem.
- W danych do przetwarzania offline powiaty zachowują ID `PL-ADM2-<czterocyfrowy kod TERYT>`, rodzica `PL-ADM1-<dwucyfrowy kod województwa>` i typ `land_county` albo `city_with_county_rights`.

## Pokrycie M3

| Zakres | Dostępność w katalogu | Znaczenie |
|---|---:|---|
| ADM0 | 51 krajów | Obrysy z europejskiego wycinka Natural Earth. |
| ADM1 | Polska 16, Niemcy 16, Czechy 14, Słowacja 8 | Pozostałe 47 pozycji mają `no_data`; nie oznacza to, że szczebel nie istnieje. |
| ADM2 | `not_applicable` w katalogu mapy | PRG i TERYT 2025-01-01 pozostają źródłami offline do agregacji. |
| Symulacja | Polska, 16 jednostek ADM1 | Populacja GUS ma datę referencyjną 2024-12-31. Wartość zero pozostaje poprawną wartością danych. |
| Sandbox | Polska | Obecny inicjalizator potrafi uruchomić symulację 16 regionów bez profilu politycznego. |
| Kampania polityczna | Brak profilu dla 51 krajów | Brak profilu jest luką. Nie oznacza systemu bezpartyjnego. Interfejs kampanii i procedury należą do kolejnych zadań. |

Status `not_applicable` oznacza potwierdzony brak szczebla i wymaga liczby `0`. `no_data` oznacza nieznaną liczbę i wymaga `null`. `available` może mieć liczbę `0`, jeżeli źródło potwierdza zero. Każdy brak dostępności ma uzasadnienie w katalogu i w raporcie walidatora.

Kategorie polityczno-geograficzne opisują rekordy zakresu gry, nie roszczenia prawne. Katalog odróżnia państwa, terytoria zależne, część zamorską i obszar sporny. Natural Earth opisuje granice według konwencji de facto i nie publikuje dokładnej daty migawki geometrii. Klasyfikację oraz widoczne skutki sporów należy przeglądać wraz z aktualizacją źródła.

## Pochodzenie i prawa

| Zbiór | Wersja i data | CRS | Prawa i atrybucja |
|---|---|---|---|
| Natural Earth, kraje Europy | 5.1.1; źródło nie podaje daty granic ani migawki geometrii | źródło EPSG:4326, produkt regionalny EPSG:3035 | Public domain według warunków Natural Earth. Katalog zachowuje zalecaną atrybucję. |
| Natural Earth, stany i prowincje | 5.1.1; dokładna data granic i migawki geometrii nieopublikowana | źródło EPSG:4326, produkt EPSG:3035 | Public domain. Rejestr 38 kodów ADM1 łączy geometrię z identyfikatorami NUTS 2024. |
| Eurostat, rejestr NUTS | NUTS 2024, obowiązuje od 2024-01-01 | tabela kodów i nazw; bez geometrii i CRS | Wybrane rekordy DE/CZ/SK służą wyłącznie do identyfikacji i nazw. Atrybucja Eurostat. |
| GUGiK, PRG Polska | edycja 2025, podział 2025-01-01; dokładna data geometrii nieustalona | EPSG:4258 | Osobna licencja nie jest wskazana w metadanych. Dystrybucja danych pochodnych wymaga atrybucji GUGiK oraz podania daty produkcji, pozyskania i przetworzenia zgodnie z warunkami ponownego użycia. |
| TERYT, powiaty | wydanie 2025-01-01 | brak geometrii, CRS nie dotyczy | Brak osobnej licencji w lokalnym manifeście. Zasady ponownego użycia GUS wymagają wskazania źródła, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu. |
| GUS, Rocznik Demograficzny 2025, tabela II | publikacja 2025; populacja na 2024-12-31, dane pozyskane 2026-12-15 | brak geometrii, CRS nie dotyczy | Zasady GUS wymagają wskazania źródła, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu. Osobna licencja nie jest wskazana w metadanych. |

Warunki GUGiK są zapisane na [stronie ponownego wykorzystania informacji publicznych](https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego). Natural Earth opisuje [public domain i zalecaną atrybucję](https://www.naturalearthdata.com/about/terms-of-use/). GUS publikuje warunki w [BIP](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/).

## Walidacja

Generator czyta wersjonowane manifesty oraz rejestry 16 polskich i 38 sąsiednich jednostek ADM1. Osobno raportuje pokrycie ADM0 i ADM1 oraz dostępność symulacji, sandboxu i kampanii. Indeks ADM1 zwraca stabilne ID według państwa bez odczytu geometrii.

Szczegóły importu geometrii Niemiec, Czech i Słowacji, uzgodnienia z ADM0 oraz awaryjnego powrotu do ADM0 opisuje [Neighbor ADM1](NEIGHBOR_ADM1.md).

```powershell
.\.venv\Scripts\python.exe tools\country_catalog.py
.\.venv\Scripts\python.exe tools\country_catalog.py --json
.\.venv\Scripts\python.exe -m unittest discover -s tests\gis -p test_country_catalog.py
.\.venv\Scripts\python.exe tools\run_tests.py --suite tests/data/run_country_registry_tests.gd
```

Profile syntetyczne dla kraju bez ADM1, mikropaństwa, archipelagu, systemu bezpartyjnego z wyborami i jednej partii bez wyborów powszechnych znajdują się wyłącznie w `tests/fixtures/country_profiles_m3.json`. Nie są częścią katalogu eksportowanego do gry.

## Statystyki i gotowość kampanii

`docs/data/EUROPE_STATISTICS_COVERAGE.csv` rozlicza wszystkie 51 pozycji katalogu. Populacja ADM0, populacja ADM1, gotowość modelu gospodarczego i gotowość kampanii są osobnymi polami. Statystyki ADM0 są dostępne dla 46 krajów: trzy obserwacje Eurostatu i 43 estymacje roczne Banku Światowego. Pięć krajów nie ma wartości ADM0. ADM1 jest dostępne dla DE, CZ, SK i PL; Polska zachowuje dotychczasowe 16 obserwacji. Brak zestawu pozostaje `no_data`; nie oznacza zera ani braku szczebla administracyjnego.

Metadane i produkty Eurostatu są opisane w [EUROPE_POPULATION_2025.md](EUROPE_POPULATION_2025.md). Zestaw używa niemieckiego NUTS 1 i czeskiego oraz słowackiego NUTS 3, zgodnych z istniejącymi ADM1. Nie konfiguruje gospodarki modelowej i nie udostępnia kampanii w państwach zagranicznych.
