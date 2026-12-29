# Katalog krajów i dostępności M3

Plik `data/europe/country_catalog.json` zawiera identyfikatory, źródłowe kody, rodziców i pokrycie danych dla zakresu europejskiego Natural Earth 5.1.1. Rejestr można załadować bez plików geometrii przez `CountryRegistry`. Loader mapy porównuje z nim identyfikatory krajów i regionów, zanim doda geometrię do `WorldCatalog`.

## Identyfikatory

- ID kraju zachowuje używany przez mapę kod ISO alpha-2 znormalizowany przez importer. Wyjątki `FRA → FR`, `NOR → NO` i `KOS → XK` są zapisane w manifeście Natural Earth. Rejestr wskazuje pola importowane `iso_alpha2` i `iso_alpha3` obok każdego kraju.
- ID ADM0 ma postać `ADM0-<country_id>`. ID niższego szczebla ma postać `<country_id>-ADM<level>-<source_code>`. Lokalny kod zawsze jest kwalifikowany krajem i poziomem.
- Powiaty zachowują ID `PL-ADM2-<czterocyfrowy kod TERYT>`, rodzica `PL-ADM1-<dwucyfrowy kod województwa>` i typ `land_county` albo `city_with_county_rights`.

## Pokrycie M3

| Zakres | Dostępność w katalogu | Znaczenie |
|---|---:|---|
| ADM0 | 51 krajów | Obrysy z europejskiego wycinka Natural Earth. |
| ADM1 | Polska, 16 województw | Dla pozostałych 50 pozycji nie ma włączonego źródła ADM1. `no_data` nie oznacza, że szczebel nie istnieje. |
| ADM2 | Polska, 380 powiatów | Dane powiatów i ich rodziców pochodzą z PRG oraz TERYT z datą referencyjną 2025-01-01. |
| Symulacja | Polska, 16 jednostek ADM1 | Populacja GUS ma datę referencyjną 2024-12-31. Wartość zero pozostaje poprawną wartością danych. |
| Sandbox | Polska | Obecny inicjalizator potrafi uruchomić symulację 16 regionów bez profilu politycznego. |
| Kampania polityczna | Brak profilu dla 51 krajów | Brak profilu jest luką. Nie oznacza systemu bezpartyjnego. Interfejs kampanii i procedury należą do kolejnych zadań. |

Status `not_applicable` oznacza potwierdzony brak szczebla i wymaga liczby `0`. `no_data` oznacza nieznaną liczbę i wymaga `null`. `available` może mieć liczbę `0`, jeżeli źródło potwierdza zero. Każdy brak dostępności ma uzasadnienie w katalogu i w raporcie walidatora.

Kategorie polityczno-geograficzne opisują rekordy zakresu gry, nie roszczenia prawne. Katalog odróżnia państwa, terytoria zależne, część zamorską i obszar sporny. Natural Earth opisuje granice według konwencji de facto i nie publikuje dokładnej daty migawki geometrii. Klasyfikację oraz widoczne skutki sporów należy przeglądać wraz z aktualizacją źródła.

## Pochodzenie i prawa

| Zbiór | Wersja i data | CRS | Prawa i atrybucja |
|---|---|---|---|
| Natural Earth, kraje Europy | 5.1.1; źródło nie podaje daty granic ani migawki geometrii | źródło EPSG:4326, produkt regionalny EPSG:3035 | Public domain według warunków Natural Earth. Katalog zachowuje zalecaną atrybucję. |
| GUGiK, PRG Polska | edycja 2025, podział 2025-01-01; dokładna data geometrii nieustalona | EPSG:4258 | Osobna licencja nie jest wskazana w metadanych. Dystrybucja danych pochodnych wymaga atrybucji GUGiK oraz podania daty produkcji, pozyskania i przetworzenia zgodnie z warunkami ponownego użycia. |
| TERYT, powiaty | wydanie 2025-01-01 | brak geometrii, CRS nie dotyczy | Brak osobnej licencji w lokalnym manifeście. Zasady ponownego użycia GUS wymagają wskazania źródła, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu. |
| GUS, Rocznik Demograficzny 2025, tabela II | publikacja 2025; populacja na 2024-12-31, dane pozyskane 2026-12-15 | brak geometrii, CRS nie dotyczy | Zasady GUS wymagają wskazania źródła, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu. Osobna licencja nie jest wskazana w metadanych. |

Warunki GUGiK są zapisane na [stronie ponownego wykorzystania informacji publicznych](https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego). Natural Earth opisuje [public domain i zalecaną atrybucję](https://www.naturalearthdata.com/about/terms-of-use/). GUS publikuje warunki w [BIP](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/).

## Walidacja

Generator czyta wersjonowane manifesty, rejestr 16 województw i zachowane archiwum TERYT. Porównuje sumę archiwum i oczekuje dokładnie 380 powiatów. Raport obejmuje osobno liczbę krajów i jednostek dla ADM0/1/2, symulacji, sandboxu i kampanii.

```powershell
.\.venv\Scripts\python.exe tools\country_catalog.py
.\.venv\Scripts\python.exe tools\country_catalog.py --json
.\.venv\Scripts\python.exe -m unittest discover -s tests\gis -p test_country_catalog.py
.\.venv\Scripts\python.exe tools\run_tests.py --suite tests/data/run_country_registry_tests.gd
```

Profile syntetyczne dla kraju bez ADM1, mikropaństwa, archipelagu, systemu bezpartyjnego z wyborami i jednej partii bez wyborów powszechnych znajdują się wyłącznie w `tests/fixtures/country_profiles_m3.json`. Nie są częścią katalogu eksportowanego do gry.
