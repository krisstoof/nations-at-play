# Powiaty ADM2 i szczegółowość granic

## Zakres danych i hierarchia

Importer rozszerza PRG 2025 z warstwy `A02_Granice_powiatow` o 380 jednostek: 314 powiatów ziemskich i 66 miast na prawach powiatu. Zestaw jest sprawdzany względem oficjalnego TERC z `STAN_NA=2025-01-01`. Kod TERYT zostaje tekstem, np. `"0201"`; stabilne ID to `PL-ADM2-0201`. Rodzaj pochodzi z `NAZWA_DOD`, a nie z tekstu nazwy. Warszawa (`1465`) jest niezależnym ADM2 pod `PL-ADM1-14`.

`RegionDefinition` przechowuje rodzaj jednostki w `administrative_unit_type`; pozostała hierarchia nadal korzysta z istniejących `WorldCatalog`, `get_children()`, `get_parent_id()` i `get_region_ids_at_level()`. ADM1 jest rejestrowany jako pierwszy. `WorldCatalog.add_regions()` waliduje całą partię przed zmianą indeksów, dzięki czemu uszkodzony pakiet nie zostawia dzieci ADM2 osieroconych w katalogu. `WorldState` nadal aktywuje wyłącznie 16 województw.

## Produkty offline

Pakiet ADM2 ma trzy pliki:

- `adm2_region_catalog.json` — metadane 380 jednostek, rodziców i rodzajów TERC, bez kopii geometrii.
- `adm2_borders_lod1.json` — wewnętrzne granice z tolerancją uproszczenia 200 m.
- `adm2_borders_lod2.json` — dokładniejszy wariant z tolerancją 35 m.

Tolerancje LOD1 i LOD2 wynoszą odpowiednio 200 m i 35 m. Importer sprawdza poprawność pokrycia powiatów w ramach każdego ADM1, wyznacza wspólne krawędzie sąsiadów, scala je i usuwa duplikaty. Próba uproszczenia wielokątów przez `coverage_simplify` dawała na PRG odchylenia większe od tolerancji, więc importer nie używa jej wyniku. Zamiast tego upraszcza raz scaloną sieć wewnętrznych linii przez `simplify(preserve_topology=True)` i sprawdza odchylenie Hausdorffa względem oryginalnych linii. Gdy pokrycie źródłowe jest niepoprawne albo walidacja linii zawiedzie, grupa zachowuje oryginalne linie i raportuje powód. Zewnętrzne krawędzie ADM1 nie trafiają do produktów ADM2, a poligony źródłowe, ich otwory, wyspy i granice nadrzędne pozostają niezmienione.

Współrzędne są w EPSG:2180, lecz zapisane w istniejącym lokalnym układzie ADM1:

```text
x = (E - origin_easting_m) / meters_per_map_unit
y = (origin_northing_m - N) / meters_per_map_unit
```

Wszystkie produkty powtarzają metadane PRG, TERC, CRS, parametry transformacji i `map_bounds`. `source_geometry_sha256` wiąże je z dokładnymi bajtami `map_geometry.json`; produkty linii wiążą się też z SHA-256 katalogu ADM2. Dzięki temu granice województw i powiatów mają wspólny origin i orientację osi Y.

## Cykl wczytania i renderowania

`MapDataLoader` najpierw rygorystycznie waliduje wymagane produkty ADM1. Następnie próbuje załadować wszystkie trzy pliki ADM2 jako pakiet opcjonalny. Brak plików lub niezgodność schematu, hashy, hierarchii albo segmentów wyłącza wyłącznie warstwę powiatów. Po poprawnym sprawdzeniu katalog jest atomowo rejestrowany przed `catalog.seal()`. Komunikat o braku ADM2 jest łączony z ostrzeżeniem o etykietach w jednym pasku statusu.

`MapRenderer` nadal tworzy wypełnienia i przebiegi ADM1 bez zmian. `Adm2BorderLayer` tworzy dwa `ArrayMesh` raz, przechowuje je w dwóch stałych `MeshInstance2D`, a widoczny pozostaje najwyżej jeden wariant. Przełączenie LOD zmienia wyłącznie widoczność instancji. Warstwa leży pod obrysami ADM1 i nie tworzy węzłów dla segmentów. Hit-testing, zaznaczenie, kolory choroplety i etykiety pozostają ADM1.

## Przełączanie LOD

`MapLodState` używa mnożnika `MapCameraState.zoom`; liczba pikseli i rozdzielczość nie wpływają na poziom logiczny.

| Zmiana | Próg |
| --- | ---: |
| LOD0 → LOD1 | 4,0× |
| LOD1 → LOD0 | poniżej 3,5× |
| LOD1 → LOD2 | 8,0× |
| LOD2 → LOD1 | poniżej 7,0× |

Pojedynczy przebieg aktualizacji obsługuje skoki 1×→16× i 16×→1×. Histereza zapobiega migotaniu na progach. Zmiana LOD nie zmienia kamery, stanu wyboru, trybu mapy, panelu ani kotwic etykiet. Ludność pozostaje przypisana do 16 elementów ADM1; loader ludności i etykiet filtruje katalog przez `get_region_ids_at_level(country_id, 1)`.

## Testy i pomiary

Syntetyczne testy nie wymagają danych PRG:

```sh
godot --headless --path . --script res://tests/data/run_adm2_data_tests.gd
godot --headless --path . --script res://tests/map/run_map_lod_tests.gd
godot --headless --path . --script res://tests/domain/run_domain_tests.gd
```

Testy GIS i import rzeczywisty korzystają z lokalnego archiwum PRG oraz zweryfikowanego TERC. Powtórz import do osobnych katalogów i porównaj SHA-256 produktów:

```sh
python -m unittest discover -s tests/gis -v
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --terc-archive data/raw/terc --output-dir .godot/issue13-run-1
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --terc-archive data/raw/terc --output-dir .godot/issue13-run-2
```

Na lokalnym PRG 2025 wszystkie 16 grup ADM1 przeszło walidację pokrycia. LOD1 redukuje sieć wspólnych granic z 882 080 do 25 699 wierzchołków (97,1%), z 24 867 segmentami i maksymalnym odchyleniem 199,992 m. LOD2 redukuje ją do 80 503 wierzchołków (90,9%), z 79 671 segmentami i odchyleniem 35,000 m. Produkty zajmują około 1,83 MB (LOD1), 5,84 MB (LOD2) i 128 KB (katalog); raport nie wykazał błędów topologicznych. Pierwsze pełne uruchomienie importera zajęło 176,8 s na tej maszynie (wraz z dotychczasową triangulacją ADM1); pełny test uruchomił go dwukrotnie. Test porównał SHA-256 wszystkich ośmiu produktów importera i nie wykrył różnic. W środowisku headless nie wykonujemy pomiaru GPU ani pamięci GPU; czasy przełączania LOD z automatycznych testów nie są traktowane jako wynik renderingu. Dotychczasowe pomiary bazowe ADM1 znajdują się w [MAP_RENDERING.md](MAP_RENDERING.md).

Ręcznie sprawdź mapę w 1280×720, 1600×900 i 1920×1080; przy 1×, 2×, 3,5×, 4×, 6×, 7×, 8×, 12× i 16×; w obu trybach i z otwartym/zamkniętym panelem. Zweryfikuj, że województwa pozostają czytelniejsze, LOD0 nie rysuje powiatów, dwa LOD nigdy nie są aktywne równocześnie, a zoom, pan, Home, Escape, resize, selekcja i panel nie zmieniają się przy przełączaniu szczegółowości.
