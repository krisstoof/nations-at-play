# Sąsiednie regiony ADM1

Mapa Europy zawiera 16 województw Polski, 16 landów Niemiec, 14 krajów Czech i 8 krajów Słowacji. Identyfikatory są budowane z kodów NUTS 2024 i kraju, np. `DE-ADM1-DE3`, a nie z nazw ani kolejności źródłowych obiektów. Rekord regionu zachowuje lokalną nazwę, polską nazwę, rodzica, kod Natural Earth i referencje obu rejestrów.

## Źródła

Geometrie pochodzą z Natural Earth Admin 1 1:10m, wydanie 5.1.1. Źródłowy CRS to EPSG:4326, a produkt gry EPSG:3035. Natural Earth nie publikuje dokładnej daty migawki geometrii. Dane są w domenie publicznej; projekt zachowuje zalecaną atrybucję. Manifest i SHA-256 znajdują się w [`natural-earth-admin1-5.1.1.json`](../../data/manifests/natural-earth-admin1-5.1.1.json).

Kody i lokalne nazwy sprawdzamy względem tabeli atrybutów NUTS 2024 obowiązującej od 2024-01-01. Jej geometria nie jest używana. W repozytorium pozostaje wybrany rejestr DE/CZ/SK, nie pełna tabela Eurostat. Warunki ponownego użycia i źródło opisuje [`nuts-2024-adm1-register.json`](../../data/manifests/nuts-2024-adm1-register.json), a powiązania kodów [`NEIGHBOR_ADM1_REGISTRY.csv`](../../docs/data/NEIGHBOR_ADM1_REGISTRY.csv).

## Powtarzalny import

Pobieranie i generowanie geometrii są odrębnymi krokami. Pobieranie sprawdza istniejące pliki albo pobiera przypięte źródła i weryfikuje sumę. Import lokalny sprawdza wersję i skróty, rejestr, liczbę jednostek, kody, kraj, CRS, pokrycie, nakładanie i zgodność z surowym ADM0. Nie wymaga sieci.

```powershell
.\.venv\Scripts\python.exe tools\gis\download_neighbor_adm1_sources.py
.\.venv\Scripts\python.exe tools\gis\import_neighbor_adm1.py --archive data\raw\ne_10m_admin_1_states_provinces.zip --nuts-register data\raw\NUTS_AT_2024.csv --adm0-archive data\raw\ne_10m_admin_0_countries.zip
.\.venv\Scripts\python.exe tools\country_catalog.py --write
.\.venv\Scripts\python.exe tools\gis\build_europe_game_map.py --prg-dir data\generated\prg-pl-2025 --europe-dir data\generated\europe-5.1.1
```

Import tworzy osobny plik geometrii dla każdego kraju w `data/generated/natural-earth-admin1-5.1.1/`. Builder zapisuje w pakiecie gry po jednym pliku geometrii i siatek dla DE, CZ i SK. `adm1_geometry_index.json` przechowuje tylko metadane, stabilne ID, sumy SHA-256 i audyt. Loader wczytuje geometrię danego kraju dopiero po odczytaniu indeksu; indeks nie dekoduje kompletu wielokątów.

## Uzgodnienie i awaria

Import najpierw porównuje połączony ADM1 z surowym ADM0 Natural Earth. Maksymalny dopuszczony błąd to 125 m na krawędzi i `1e-5` pola. Builder następnie porównuje źródło z obecnym ADM0 gry, które używa uproszczonej geometrii LOD1. Przed uzgodnieniem odrzuca różnicę Hausdorffa powyżej 10 km albo różnicę pól powyżej 2% powierzchni ADM0. Audyt zapisuje powierzchnię symetrycznej różnicy i odchylenie Hausdorffa przed uzgodnieniem, a po nim te same pomiary, poprawność pokrycia i powierzchnię szczeliny przypisanej najbliższemu regionowi. Granica ADM0 pozostaje bez zmian. Po uzgodnieniu powierzchnia różnicy musi mieścić się w 0,1 m², a odchylenie krawędzi w 125 m, zgodnie z tolerancją kontroli wspólnych krawędzi.

Loader weryfikuje spójność indeksu, hashe, identyfikatory, rodziców i audyt. Brak lub uszkodzenie geometrii ADM1 pozostawia region ADM0 tego kraju i dodaje diagnostykę. Jeśli uszkodzona jest siatka, loader odtwarza ADM0 i jego siatkę przed renderowaniem.

Warstwy ADM1 są wyłącznie geograficzne. Nie zmieniają 16 symulowanych województw Polski, katalogu ADM2, sandboxu ani profili rządów. Niemieckie, czeskie i słowackie dane ludności pozostają nieznane.

## Przypadki brzegowe

Testy sprawdzają kompletność kodów, Berlin, Pragę i Bratysławę, rozłączne części i otwory, potrójny styk PL-DE-CZ, kolejność i powtarzalność, duplikaty, sieroty, zły kraj, brak jednostki, nakładanie, uszkodzenie pliku i powrót do ADM0. Natural Earth nie reprezentuje Büsingen jako części Niemiec ani w przypiętej geometrii ADM0, ani ADM1; nie dodajemy ręcznie granicy i zachowujemy bieżące ADM0. Niemcy, Czechy i Słowacja korzystają z tych samych granic państw, co obecna mapa.

## Sprawdzenie

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests\gis -p test_neighbor_adm1_import.py -v
.\.venv\Scripts\python.exe -m unittest discover -s tests\gis -p test_europe_game_map.py -v
.\.venv\Scripts\python.exe tools\run_tests.py --include-generated
```

Metryki per kraj, liczba wielokątów, otworów i wierzchołków, bajty plików ADM1 oraz czasy importu i wczytania są zapisywane w raportach wygenerowanych danych. Pakiet gry nie zawiera pobranych archiwów ani pełnej tabeli NUTS.
