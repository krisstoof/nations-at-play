# Dane mapy Polski — schemat 1

[Instrukcja importu i testów](../../tools/gis/README.md) opisuje generowanie plików poza grą. [Manifest](../../data/manifests/prg-pl-2025.json) wskazuje archiwum, jego rozmiar, SHA-256, daty i oczekiwane liczności. [Rejestr ADM1](PL_ADM1_REGISTRY.csv) dostarcza klucze i nazwy wyświetlane. Zestaw dotyczy jednego kraju i poziomu ADM1.

## Europejski pakiet kompozytowy

Kontrola źródłowa porównuje ADM1 z Natural Earth Europe LOD1 (10 km Hausdorff, 2% różnicy powierzchni). Osobny próg styku z PRG wynosi 20 km i 2%; po uzgodnieniu odchylenie granicy nie przekracza 125 m.

Małe fragmenty kontekstu poniżej 1 m², których nie da się przedstawić siatką, są pomijane z audytem liczby oraz łącznej powierzchni.

Widok kraju korzysta z istniejących geometrii ADM0, katalogu nazw, wypełnień ADM1 Polski i etykiet. Warstwa granic korzysta z pierścieni załadowanej geometrii lub obrysów wyprowadzonych z tych samych wielokątów. Przełączenie LOD zmienia widoczność gotowych siatek i styl wypełnienia.

Domyślna scena ładuje `data/generated/europe-game-5.1.1-prg-2025/`. Zachowuje sześć pól pochodzenia PRG, a dodatkowe `composite_dataset_id`, `country_source_dataset_id` i `country_source_archive_sha256` opisują źródło granic ADM0. Katalog `countries` zawiera Polskę i państwa Natural Earth. Dla Austrii, Białorusi, Czech, Niemiec, Litwy, Rosji, Słowacji i Ukrainy indeks `adm1_geometry_index.json` wskazuje osobne pliki geometrii oraz siatek ADM1; pozostałe państwa zachowują geometrię ADM0. Dane zagraniczne są przeznaczone do mapy i przeglądania, bez przypisanej ludności ani gotowości kampanii. Szesnaście `PL-ADM1-*` pozostaje jedynymi aktywnymi regionami symulacji.

W composite `map_geometry.json` i `map_meshes.json` używają EPSG:3035 oraz wspólnego początku i skali dla Polski i Europy. `map_bounds` opisuje geometrię aktywnych regionów. Osobny `map_context_meshes.json` zawiera uproszczone lądy wokół Europy i zasięg kamery w `camera_bounds_map_units`. Polska jest sumą 16 województw PRG. Rozbieżności źródeł na granicach lądowych są uzgadniane z sąsiednimi państwami Natural Earth; import zapisuje audyt styku, a potem upraszcza wspólną sieć krawędzi. Każdy pakiet ADM1 przechowuje hash źródła, wersję, kody identyfikacyjne i datę rejestru, jeśli źródło ją publikuje. Woda pozostaje poza geometrią lądową. Kotwice etykiet używają tego samego odwzorowania i początku co mapa. Zestaw gry kończy się na poziomie ADM1.

`docs/data/ADM1_EUROPE_COVERAGE.csv` zawiera jeden wiersz dla każdego z 51 wpisów katalogu. `no_data` oznacza, że w tym pakiecie brak zaakceptowanego zbioru ADM1; nie oznacza braku podziału administracyjnego. W takim przypadku renderer używa granicy ADM0. Rosyjskie geometrie źródłowe zachowują wszystkie 85 jednostek, także poza kadrem Europy; audyt composite zapisuje liczbę widocznych i poza kadrem jednostek. Dwie sporne jednostki zapisane przez Natural Earth pod Rosją mają status `de_facto_disputed`; brak danych symulacji i kampanii pozostaje niezależny od geometrii mapy.

Oryginalny `boundaries.geojson` PRG, jego nieuproszczony rzut do EPSG:2180 w `source/prg/map_geometry.json` oraz `source/natural-earth/geometry/*.json` są zachowywane w folderze importu. `country_spatial_index.json` przechowuje prostokąty ADM0 w lokalnym układzie mapy; runtime buduje z nich indeks kandydatów do hit-testu. Mesh krajów powstaje z krawędzi uzgodnionych z PRG, a mesh kontekstu z globalnego archiwum Natural Earth. Kamera dopasowuje szerszy zasięg kontekstu do dostępnego obszaru mapy, także po otwarciu panelu informacji.

## Źródło i przepływ

Źródło danych: Główny Urząd Geodezji i Kartografii, Państwowy Rejestr Granic (PRG), stan podziału administracyjnego na 01.01.2025. Edycja 2025, pobrano 14.12.2026. Opracowanie Nations at Play obejmuje wybór A01, dopasowanie do TERC, kontrolę względem A00, zmianę układu, orientacji pierścieni, początku i skali. [Warunki wykorzystania PRG](ADMINISTRATIVE_BOUNDARIES.md) obowiązują również przy publikacji mapy.

Importer sprawdza długość i SHA-256 archiwum, ścieżki wpisów i CRC całego ZIP. Tylko pięć składników Shapefile każdej z warstw A00 i A01 trafia do czytnika w pamięci. Sprawdzane są PRJ, CPG, typ jednostki, kod, nazwa i geometria. Nazwy porównujemy po Unicode NFC, usunięciu skrajnych białych znaków i `casefold`, zachowując znaki diakrytyczne. Pozycja w pliku nie ma wpływu na ID. Uproszczenie powstaje w pochodnym produkcie mapy i zachowuje zewnętrzny obrys oraz źródłowe powierzchnie do obliczeń.

### Rejestr CSV w edytorze Godota

Plik `docs/data/.gdignore` wyłącza skanowanie tego katalogu przez importer zasobów Godota. Dzięki temu edytor nie interpretuje kolumn `PL_ADM1_REGISTRY.csv` jako języków i nie generuje plików tłumaczeń ani `.csv.import`. Rejestr pozostaje dostępny bezpośrednio z dysku dla Pythona i testów przez `FileAccess`. Właściwe zasoby lokalizacyjne w innych katalogach są nadal importowane. Gra korzysta z wygenerowanego katalogu JSON.

## Zawartość data/generated/prg-pl-2025/

### Wspólny nagłówek katalogu i geometrii gry

Pliki `region_catalog.json` i `map_geometry.json` muszą mieć identyczne wartości wszystkich sześciu pól. Loader sprawdza obecność, typ i wartość każdego pola przed udostępnieniem zestawu.

| Pole | Wymagana wartość |
| --- | --- |
| `schema_version` | Liczba o wartości całkowitej 1 |
| `dataset_id` | Niepusty tekst, dla tej edycji `prg-pl-2025` |
| `source_crs` | Tekst `EPSG:4258` |
| `source_archive_sha256` | Tekst złożony z 64 cyfr szesnastkowych, skrót źródłowego ZIP |
| `administrative_reference_date` | Data podziału w formacie YYYY-MM-DD, w tej edycji `2025-01-01` |
| `geometry_snapshot_date` | Data w formacie YYYY-MM-DD lub jawne `null`, gdy nieznana jak w PRG 2025 |

Brak pola, nieprawidłowy typ lub rozbieżność powodują odrzucenie pary plików. Poprzedni katalog, geometria i zasięg pozostają dostępne. Starsze zestawy bez skrótu w pliku geometrii należy ponownie wygenerować [importerem](../../tools/gis/README.md). Python weryfikuje skrót ZIP względem manifestu. Godot porównuje nagłówki bez dostępu do archiwum.

### boundaries.geojson

Kolekcja RFC 7946 z 16 obiektami Feature w kolejności rosnących ID. Transformacja z ETRS89 (EPSG:4258) do WGS84 używa `always_xy=True`. Pozycje to [długość, szerokość] w stopniach. Brak pola crs. Polygon zawiera pierścień zewnętrzny przeciwny do ruchu wskazówek zegara i opcjonalne otwory o odwrotnym kierunku. MultiPolygon grupuje takie wielokąty. Każdy pierścień ma co najmniej cztery pozycje z powtórzonym początkiem.

`id` i `properties.region_id` są identyczne. Właściwości obejmują `source_code`, nazwę rejestrową `name`, oryginalną `source_name`, `country_id`, `parent_id`, liczbowy `admin_level`, `dataset_id` i oryginalne pola DBF w `source_attributes`. Kody pozostają tekstem.

### region_catalog.json

Nagłówek zawiera `schema_version`, `dataset_id`, `source_archive_sha256`, `administrative_reference_date`, `geometry_snapshot_date` i `source_crs`. Tablica `countries` zawiera jeden wpis PL, Polska, PL (id, name, source_code). Każdy element `regions` ma id, name, country_id, parent_id, admin_level, source_code oraz geometry_reference. Referencja powtarza dataset_id, source_crs i obie daty, a feature_id odpowiada JPT_KOD_JE. Data geometrii pozostaje null. Kraj jest jedynym korzeniem ADM0.

### map_geometry.json

Nagłówek podaje wersję, zbiór, daty, źródłowy CRS, projected_crs, meters_per_map_unit, origin_easting_m, origin_northing_m i map_bounds. Konwerter czyta zapisany GeoJSON. EPSG:2180 z wymuszonym XY zwraca E na wschód i N na północ w metrach. Początek całej mapy wyznaczają minimalne E i maksymalne N.

- `x = (E − min_E) / 1000`
- `y = (max_N − N) / 1000`

Jedna jednostka mapy odpowiada 1000 m w odwzorowaniu. X rośnie na wschód, Y na południe. Odwrócenie Y daje ujemne pole zorientowane obrysu i dodatnie otworu w liczbowych współrzędnych mapy. Zapis zachowuje precyzję liczb zmiennoprzecinkowych Pythona bez zaokrąglania dziesiętnego.

W `regions` każdy wpis zawiera region_id, source_geometry_type, bbox, projected_area_m2 oraz polygons. Pole w m² jest pomiarem w odwzorowaniu, bez statusu powierzchni ewidencyjnej. Każdy wielokąt ma zamknięty `exterior` i tablicę własnych zamkniętych `holes`. Oba rodzaje prostokątów (bbox i map_bounds) mają kolejność [min_x, min_y, max_x, max_y].

### map_meshes.json

Czwarty produkt to [indeksowane siatki](../architecture/MAP_RENDERING.md) z osobnym `mesh_schema_version = 1`. Pole `geometry_schema_version` odpowiada schema_version geometrii. Plik powtarza metadane pochodzenia, odwzorowania, początku, skali i zasięgu mapy. `source_geometry_sha256` identyfikuje dokładne bajty map_geometry.json. Każdy region ma region_id oraz components. Każda część zawiera component_index, płaskie vertices w układzie mapy, indices i opis kolejnych buforów batches. Importer buduje je dopiero po walidacji geometrii. Wszystkie pięć produktów i raport są publikowane razem. Starszy zestaw bez siatek trzeba wygenerować ponownie.

### map_labels.json

Piąty produkt przechowuje wyłącznie definicje etykiet, bez geometrii. Powtarza sześć pól pochodzenia PRG oraz `projected_crs`, `meters_per_map_unit`, `origin_easting_m` i `origin_northing_m`. `label_schema_version` określa schemat. Tablica `labels` zawiera jedną kotwicę kraju, 16 regionów i 18 miast. Wpisy mają stabilny `id`, `kind`, `country_id`, `region_id`, `map_position` i priorytet. Miasta dodatkowo zawierają nazwę, rolę administracyjną oraz identyfikatory źródłowe PRNG/SIMC. Metadane PRNG zapisują CRS odpowiedzi WFS i kolejność osi GML, a `normalized_coordinate_order` ma wartość `["easting", "northing"]`. Loader sprawdza tę normalizację oraz zgodność metadanych z `map_geometry.json`, unikalność ID, przypisania regionów i skończone współrzędne. Produkt jest opcjonalny dla działania mapy: brakujący lub odrzucony `map_labels.json` wyłącza tylko etykiety, wyświetla powód i polecenie ponownego importu. Geometria i siatki mapy pozostają wymagane i walidowane rygorystycznie.

Kotwice kraju i województw importer wylicza algorytmem polylabel na geometrii w EPSG:2180; w MultiPolygon wybiera największy fragment, a otwory są uwzględniane. Geometria po transformacji do lokalnego układu mapy jest kotwiczona bez ponownego przesunięcia origin/scale. GML PRNG deklaruje osie EPSG:2180 jako northing, easting; ekstraktor normalizuje surowy punkt do `[E, N]`. Współrzędne PRNG przechodzą wspólny origin/scale: `x = (E - origin_easting_m) / meters_per_map_unit`, `y = (origin_northing_m - N) / meters_per_map_unit`. Import odrzuca miasto, którego punkt nie znajduje się w przypisanej geometrii ADM1. Dane i układ opisuje [architektura etykiet](../architecture/MAP_LABELS.md). Wszystkie pięć produktów i raport są publikowane razem.

### import_report.json

Sekcja `mesh` obejmuje czasy, rozmiar i skrót, liczniki, błędy numeryczne, status oraz pomiary per_region. Status triangulacji pozostaje odrębny od oceny pokrycia A00.

Raport zapisuje identyfikatory, skróty wejść (w tym TERC), wersje środowiska, transformacje, atrybucję, tolerancje, liczności, pomiary pokrycia, ostrzeżenia, czas do przygotowania raportu oraz rozmiary i SHA-256 wszystkich produktów. Sekcja ADM2 zawiera pokrycie dla każdego rodzica, tolerancje LOD, wierzchołki wejściowe/wyjściowe, redukcję, odchylenie Hausdorffa, liczbę segmentów i błędy topologiczne. Liczba wierzchołków obejmuje zamknięcia. Raport zawiera zmienny czas wykonania.

## Produkty ADM2 do przetwarzania offline

Jawne `--terc-archive` generuje `adm2_region_catalog.json`, `adm2_borders_lod1.json` i `adm2_borders_lod2.json` do analiz poza grą. Wszystkie trzy pliki wskazują PRG 2025 i TERC 2025-01-01, geometrię ADM1 przez `source_geometry_sha256` oraz wspólny CRS, początek, skalę i `map_bounds`. Dwa pliki granic wiążą się z katalogiem przez `adm2_catalog_sha256`. Grę i PCK zasila wyłącznie mapa strategiczna ADM0 i ADM1.

Katalog ma 380 rekordów i zachowuje kod jako czteroznakowy tekst. `administrative_unit_type` wynika z `NAZWA_DOD` w oficjalnym TERC: 314 jednostek `land_county`, 66 `city_with_county_rights`. Wszystkie są dziećmi właściwego `PL-ADM1-XX`; kod 1465 oznacza Warszawę jako samodzielny powiat pod `PL-ADM1-14`. Brak tej warstwy nie blokuje etykiet, ludności ani zaznaczania województw.

## TERC 2025 i generowanie produktów

GUS udostępnia historyczne rejestry TERC użytkownikom indywidualnym przez [portal eTERYT — Pobieranie](https://eteryt.stat.gov.pl/eTeryt/rejestr_teryt/udostepnianie_danych/baza_teryt/uzytkownicy_indywidualni/pobieranie/pobieranie.aspx). Zweryfikowany ZIP dla stanu 01.01.2025 znajduje się w `data/sources/terc-2025.zip`; manifest PRG podaje jego ścieżkę, nazwę pliku wewnątrz ZIP i SHA-256 `a09fe2ffcf31824e9d3831d7dcdfd2d214302e39602ed5583a329cd67a2fc182`. Portal wymaga ręcznego wyboru historycznego wydania i nie udostępnia stabilnego bezpośredniego URL, dlatego ta kopia pozwala odtwarzać ADM2 bez dodatkowego pobierania.

Importer używa kopii z repozytorium lub innej zweryfikowanej ścieżki podanej przez `--terc-archive`:

```powershell
Get-FileHash data/sources/terc-2025.zip -Algorithm SHA256
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --terc-archive data/sources/terc-2025.zip
```

Mapę ADM1 można wygenerować bez TERC i bez produktów powiatowych przez `python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --adm1-only` (albo `--download --adm1-only`). To zachowuje granice 16 województw i pozostałe podstawowe produkty mapy.

Każda linia wewnętrznej granicy ADM2 jest walidowana względem polygonu nadrzędnego ADM1 i sumy rzeczywistych geometrii ADM2. Raport LOD zawiera `outside_parent_boundary_length_m` i `outside_adm2_coverage_length_m`; oba pomiary powinny wynosić zero. Przy przekroczeniu długości importer próbuje mniejszej tolerancji, a w razie potrzeby zachowuje oryginalną linię. Walidacja obejmuje również otwory, wklęsłe krawędzie oraz odłączone części geometrii.

Pliki LOD przechowują wyłącznie współdzielone krawędzie wewnętrzne, jako pary lokalnych punktów w `vertices`; nie zawierają wypełnień, pełnych wielokątów ani zewnętrznych obrysów ADM1. LOD1 i LOD2 to offline uproszczone sieci linii z tolerancją odpowiednio 200 m i 35 m. Po walidacji pokrycia importer wyznacza i scala wspólne krawędzie, a następnie upraszcza raz każdą sieć przez `simplify(preserve_topology=True)`. Odchylenie Hausdorffa względem oryginalnej sieci nie może przekroczyć tolerancji. Jeśli pokrycie źródłowe jest niepoprawne albo uproszczenie linii nie przejdzie walidacji, dana grupa ADM1 dostaje oryginalną linię, a raport rejestruje powód. Raport zapisuje liczbę wierzchołków granic przed/po, redukcję, maksymalne odchylenie, liczbę segmentów, błędy topologiczne i rozmiar każdego produktu.

## Walidacja topologii

Porównujemy w EPSG:2180 trzy etapy. Pierwszy to bezpośrednio przekształcone A00 i A01. Drugi pochodzi z ponownego odczytu GeoJSON. Trzeci odtwarza współrzędne metryczne z pliku gry przez odwrotność skali i przesunięcia. Na każdym etapie liczymy sumę pól, pole unii, obie różnice względem A00, przecięcia par o dodatnim polu, długości wspólnych krawędzi oraz zgodność pokrycia GEOS. Styki punktowe i liniowe nie są nakładaniem powierzchni.

Porównanie po normalizacji kolejności wymaga tej samej struktury i przesunięcia pozycji najwyżej 10⁻⁷ m. To margines na arytmetykę double przy współrzędnych rzędu miliona metrów. Dla sum długości granic par przyjęto 0,001 m, a dla różnic pól 0,1 m². Są to budżety błędu sumowania setek tysięcy odcinków i odejmowania pól rzędu 10¹¹ m². Nie określają dokładności geodezyjnej. Zmiana liczby części, otworów, wierzchołków, zgodności krawędzi lub przekroczenie tolerancji przerywa import.

**Wynik PRG 2025 wymaga przeglądu źródła** (`source_review_required`). Wszystkie etapy mają 16 obiektów, 18 części, 2 otwory, 414 595 pozycji, 34 pary wspólnych granic i zero nakładających się powierzchni między województwami. Już w źródle A00 poza unią A01 obejmuje 8 777 430 961,72 m², a A01 poza A00 około 489,88 m². Największa część pierwszej różnicy ma zasięg 14,070–19,638°E i 53,912–55,036°N. Nie przypisujemy tych obszarów województwom ani nie deklarujemy pełnego pokrycia kraju. Przyczyna i zakres administracyjny wymagają odrębnej weryfikacji. Konwersja nie wprowadziła różnic przekraczających tolerancje.

Renderer MVP wykorzystuje zweryfikowaną geometrię ADM1. Pełne pokrycie ADM0 nie zostało ustalone. Warstwa A00 służy wyłącznie do porównania i nie uzupełnia granic województw.

## Publikacja i odzyskiwanie

Program przygotowuje zestaw w katalogu tymczasowym obok celu. Po walidacji przenosi stary katalog pod nazwę z końcówką `.previous`, po czym przenosi nowy na miejsce. Błąd drugiej operacji uruchamia przywracanie starego katalogu. Między operacjami istnieje krótka przerwa w dostępności ścieżki. Nie wczytywać ani nie publikować równolegle. Po przerwaniu procesu sprawdzić raport i sumy kontrolne. Jeśli celu brakuje, przywrócić nazwę katalogu `.previous`. Jeśli obie wersje istnieją, zachować poprawną, przenieść drugą poza miejsce publikacji i dopiero wtedy ponowić import. Obecność kopii blokuje następną wymianę.

## Godot i ładowanie danych

[Loader](../../scripts/data/map_data_loader.gd) jest klasą RefCounted, bez sieci i zależności GIS. Przykład w funkcji zwracającej Error

```gdscript
var loader := preload("res://scripts/data/map_data_loader.gd").new()
var status := loader.load_from_directory("res://data/generated/prg-pl-2025")
if status != OK:
    printerr(loader.get_last_error())
    return status
var catalog := loader.get_catalog()
var geometry := loader.get_region_geometry("PL-ADM1-14")
return OK
```

Loader sprawdza oba pliki przed publikacją. Rejestruje kraj przed regionami, zamienia datę null na pusty tekst i zamyka [WorldCatalog](../architecture/WORLD_DOMAIN_MODEL.md). Geometria pozostaje oddzielnie. Brak danych zwraca błąd z instrukcją importu. Nieudana próba zachowuje poprzedni katalog i geometrię. Przed pierwszym sukcesem katalog jest null. `get_region_ids()` zwraca posortowaną kopię ID, `get_map_bounds()` zwraca Rect2, a brakująca geometria daje pusty słownik. Pełna kontrola topologii należy do importera.

[MapMeshLoader](../../scripts/data/map_mesh_loader.gd) weryfikuje powiązanie siatek z geometrią przed budową widoku. Renderer pobiera pierścienie raz na region do obrysów. Pliki nie zawierają ludności ani stanu politycznego. Brak uproszczeń i LOD zwiększa koszt pamięci i wczytywania. Pakowanie danych w eksport gry pozostaje do realizacji.
