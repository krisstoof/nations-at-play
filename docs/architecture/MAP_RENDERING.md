# Mapa Europy i granice ADM0–ADM2

Scena [main.tscn](../../scenes/main.tscn) pokazuje wypełnienia 16 województw, a przy większym zoomie dodatkową warstwę wewnętrznych granic powiatów. Zachowuje ostrzeżenie `source_review_required` o różnicy A00/A01. Paleta ADM1 tylko rozróżnia województwa i nie oznacza wartości statystycznych. Widok kraju stosuje wspólny kolor wypełnienia dla każdego kraju. Stopka podaje źródła i datę podziału, nieznana data geometrii pozostaje null. Zobacz [atrybucje](../../ATTRIBUTIONS.md) i [format danych](../data/MAP_DATA_FORMAT.md).

W composite Europe pakiecie te same produkty pokazują również 50 granic ADM0. W widoku kraju wypełnienia województw Polski używają wspólnego koloru kraju, a renderowane granice województw i powiatów są ukryte. Przełączanie widoku nie zmienia źródeł, geometrii ani zestawu 16 aktywnych regionów symulacji.

## Kontekst geograficzny i zasięg kamery

`map_geometry.json` nadal zawiera wyłącznie aktywne geometrie, a `map_bounds` pozostaje ich prostokątem. `MapContextDataLoader` wczytuje osobny `map_context_meshes.json`, sprawdza jego Natural Earth manifest, SHA-256 źródła i zgodność geometrii aktywnej, CRS, originu oraz skali. `ContextLandLayer` tworzy wyłącznie neutralne siatki lądów pod istniejącymi regionami. Nie rejestruje ID, nie trafia do `RegionHitTester` i nie uczestniczy w zmianach symulacji ani zapisach.

Trójkąty kontekstu obejmują bufor 6000 km w pełnym zakresie długości geograficznej i są grupowane według kafla 2048 jednostek mapy. Każdy kafel ma lokalny origin i jedną indeksowaną siatkę, co łączy tysiące wysp w ograniczoną liczbę wywołań rysowania, zachowując culling przestrzenny przy większym zoomie.

`map_geometry.json` przechowuje obwód aktywnego zasięgu przycięcia. `CountryBorderLayer` pomija jego odcinki, aby krawędzie ograniczające aktywną Europę nie wyglądały jak prawdziwe granice państw. Zaznaczenie kraju korzysta z przygotowanej siatki granic po tym samym filtrze.

`MapCameraState.map_bounds` zachowuje zakres geometrii aktywnej. `camera_bounds` steruje panoramowaniem i minimalnym zoomem. Minimalny zoom jest stosunkiem skali dopasowania kontekstu do bazowej skali aktywnej mapy; po zmianie `fit_rect` przelicza się ponownie, więc panel informacji jest uwzględniony. Bazowa skala regionów i progi LOD pozostają związane z aktywnym zakresem. Widok kontekstu jest generowany offline z Natural Earth 5.1.1 w EPSG:3035 i używa tego samego originu, skali oraz osi Y co mapa gry.

## Budowanie siatek offline

[Importer](../../tools/gis/import_prg.py) po walidacji geograficznej przekazuje odczytany map_geometry.json i SHA-256 jego bajtów do [mesh_builder.py](../../tools/gis/mesh_builder.py). Każdy Polygon, również każdą część MultiPolygon, przetwarza osobno z jej własnymi otworami. [Triangulacja Delaunaya z ograniczeniami](https://shapely.readthedocs.io/en/stable/reference/shapely.constrained_delaunay_triangles.html) respektuje krawędzie pierścieni, w tym wklęsłości i otwory. Nie łączy rozłącznych części. Brak wsparcia tej operacji lub walidacji pokrycia kończy import błędem.

Wierzchołki sortujemy według X i Y. Współdzielimy tylko dokładnie równe pozycje. Powtórzenie pierwszego punktu na końcu pierścienia nie tworzy kolejnego wierzchołka. Dodatni iloczyn wektorowy w zapisanych współrzędnych oznacza na ekranie z Y w dół obieg zgodny z ruchem wskazówek zegara. Trójki indeksów obracamy do najmniejszego indeksu na początku i sortujemy przed podziałem na bufory.

Po indeksacji odtwarzamy trójkąty. Sprawdzamy skończoność, indeksy, orientację i poprawność figur. GEOS przez `coverage_is_valid` sprawdza brak nakładania i dopasowanie krawędzi. Dopiero wtedy wykonujemy `coverage_union_all`. Unia musi być pojedynczym poprawnym wielokątem o tej samej liczbie otworów. Pole różnicy symetrycznej ze źródłem wykrywa także ubytki, wyjście poza obrys i wejście w otwory. Niezależnie porównujemy sumę pól trójkątów z polem części. Limit obu odchyleń to 10⁻⁷ km² (0,1 m²) na część, zgodny z budżetem błędu arytmetyki double importera dla sumowania wielu pól. Największe odchylenie w PRG wyniosło 0,000284 m². Kontrole dotyczą geometrii przed rasteryzacją.

## Kontrakt map_meshes.json

- `mesh_schema_version` i `geometry_schema_version` są niezależne, obecnie obie mają wartość 1.
- Wspólne pola to dataset_id, source_archive_sha256, source_crs, administrative_reference_date, geometry_snapshot_date, projected_crs, meters_per_map_unit, origin_easting_m, origin_northing_m i map_bounds. Dodatkowy source_geometry_sha256 wiąże siatkę z konkretnym plikiem, również przy niezmienionym ID zbioru.
- Tablica regions jest sortowana po region_id. Kolejność components odpowiada polygons w geometrii. component_index liczymy od zera. vertices to płaskie [x0, y0, x1, y1, …] w układzie mapy, indices zawiera kolejne trójki całkowitych indeksów tej części.
- Opcjonalne batches dzielą indices kolejno na bloki długości index_count. Każdy ma origin [x,y]. Suma długości musi odpowiadać całej tablicy. Bez batches obowiązuje jeden blok z początkiem [0,0].

Po ponownym odczycie wynik porównujemy z zatwierdzonymi buforami. Błąd zatrzymuje publikację całego zestawu. W razie braku siatek, także dla starszych danych, uruchomić `python tools/gis/import_prg.py --download` lub skorzystać z [procedury offline](../../tools/gis/README.md).

## Precyzja i granice

Bezpośredni zapis globalnych pozycji w float32 na tej mapie powodował 50 kolizji wierzchołków w obrębie części. 767 trójkątów wymagało przeniesienia do innych buforów z powodu kolizji, utraty pola lub zmiany orientacji. Pierwszy blok zachowuje bezpieczne trójkąty. Dla pozostałych wybieramy początek przy środku pierwszego oczekującego trójkąta, reprezentowalny w float32. Powtarzamy kontrolę lokalnych pozycji i orientacji w float32 oraz po odczycie tych wartości do double. Brak postępu przerywa import.

Loader odejmuje początek przed utworzeniem Vector2, odtwarza lokalne indeksy i sprawdza orientację każdej ściany. Pozycja MeshInstance2D przywraca przesunięcie. Pułap błędu pozycji 5 cm wynika z połowy odstępu float32 na każdej osi dla zakresu do 1024 km (około 4,32 cm po przekątnej z niewielkim zapasem). Dla nowego zasięgu trzeba ponownie sprawdzić ten budżet. Maksimum zmierzone po kwantyzacji buforów wyniosło 4,272 cm, poniżej 0,0001 piksela przy testowanym dopasowaniu. Ten limit dotyczy buforów przed macierzą GPU. Pole pojedynczego długiego trójkąta po kwantyzacji zmieniło się maksymalnie o około 2332 m². Nie jest to miara ubytku mapy. Do pomiarów i późniejszego wyboru obszarów należy używać geometrii źródłowej.

Obrysy ADM0 i ADM1 powstają z oryginalnych pierścieni, które domykamy oddzielnie. `BorderMeshTiles` umieszcza kompletne odcinki w siatkach kafli po 1024 jednostki mapy. Każda siatka ma własne granice, więc Godot może odrzucić linie daleko poza widokiem. Odcinki nie są przycinane ani upraszczane, a dane pierścieni pozostają nienaruszone. Wspólne krawędzie mogą być powtórzone; ich jednolita nieprzezroczysta barwa zapobiega kumulacji krycia. Na tej skali bardzo bliskie punkty mogą trafić w ten sam piksel lub Vector2, a część otworów nie jest rozróżnialna w widoku kraju.

## Scena i cykl życia

[Kontroler](../../scripts/main.gd) najpierw wyświetla stan ładowania. MapDataLoader buduje zamknięty WorldCatalog, zachowuje geometrię i skrót pliku. [MapMeshLoader](../../scripts/data/map_mesh_loader.gd) weryfikuje nagłówki, skrót rzeczywistego pliku, identyfikatory, części i bufory. Nieudana próba nie zastępuje poprawnych danych. Komunikat startowy podaje polecenie generowania, a dziennik zawiera przyczynę. Godot nie uruchamia Pythona i nie korzysta z sieci.

- Main zawiera Background z ramką atlasu i atrybucją, MapArea z [MapRoot](../../scenes/map/map_view.tscn) oraz StatusOverlay.
- [MapRenderer](../../scripts/map/map_renderer.gd) buduje warstwę poza drzewem. Po sukcesie podmienia poprzednią. [RegionMapView](../../scripts/map/region_map_view.gd) wiąże stabilne ID z buforami. Każdy blok ma osobny [ArrayMesh](https://docs.godotengine.org/en/stable/classes/class_arraymesh.html) z PackedVector2Array, PackedInt32Array i flagą ARRAY_FLAG_USE_2D_VERTICES. Kolejność posortowanych ID wyznacza kolory. Zmiana koloru modyfikuje tylko modulate.
- Małe bufory sąsiednich wysp tego samego regionu łączymy w jednej siatce, jeśli zachowują wspólny początek i mieszczą się w lokalnym kaflu 512 jednostek mapy. Bufory ponad 256 wierzchołków pozostają osobne. Zmiana indeksów nie zmienia współrzędnych ani trójkątów, a granice kafli zachowują ciasne obszary odrzucania poza kadrem.
- Dla marginesu M = 24 i wymiarów obszaru W, H jednolita skala wynosi `min((W−2M)/Mw, (H−2M)/Mh)`. Pozycja to środek obszaru minus przeskalowany środek prostokąta mapy. Przy braku miejsca widok jest ukryty. Zmiana rozmiaru nie buduje zasobów od nowa. Ustawienia projektu zachowują proporcje logicznego widoku 1600×900, więc przy innych proporcjach okna mogą wystąpić pasy.
- Kamera przekształca `MapRoot` według [oddzielnej matematyki stanu](MAP_CAMERA.md); nie używa drugiej transformacji `Camera2D`. Wybór regionu używa lokalnej pozycji MapArea i oryginalnych pierścieni z otworami; szczegóły opisuje [architektura selekcji](REGION_SELECTION.md).

## Granice ADM2 i przełączanie LOD

W widoku ADM0 paleta wybiera kolejny kolor z przygaszonych, stonowanych barw politycznych na podstawie już przypisanych sąsiadów z siatki granic państw. Dobór zachowuje kontrast między sąsiednimi krajami, a stabilne ID kraju niezależnie od kolejności źródła przypisuje ten sam kolor. Ten sam kolor trafia do wszystkich regionów renderowanych w granicach kraju. Zaznaczenie w widoku kraju podświetla jego wypełnienia i pokazuje złoty obrys ADM0; po przekroczeniu progu ADM1 kliknięcie wybiera konkretną jednostkę widoczną na mapie. Polska ma w widoku kraju token selekcji `ADM0-PL`, mimo że jej renderowane i symulowane regiony nadal są województwami.

`CountryBorderLayer` buduje jeden statyczny mesh granic ADM0 z istniejących pierścieni `map_geometry.json`. Odcinki współdzielone przez regiony tego samego państwa są pomijane, a krawędź między dwoma państwami trafia do siatki raz. Klucze końców są kwantowane do 1 m wyłącznie na potrzeby deduplikacji renderowanej linii; wejściowe pierścienie i wypełnienia pozostają bez zmian. Krótkie poprawne odcinki są zachowywane, a dokładnie powtórzone kolejne punkty pomijane.

`MapLodState` włącza widok kraju do 1,45× i wraca do ADM1 powyżej 1,65×. Niższe warstwy granic i etykiet są wtedy ukryte. Tryb administracyjny nadaje wszystkim regionom danego kraju ten sam kolor. Tryby ludności i zmiany ludności nie pokazują kolorów ADM1 jako agregatu kraju; legenda wyjaśnia brak wartości na tym poziomie. Zaznaczenie regionu Polski pozostaje w stanie selekcji, jego obrys znika w widoku kraju i wraca po przybliżeniu.

`Adm2DataLoader` weryfikuje trzy opcjonalne produkty ADM2 jako całość, a dopiero po ich poprawnej walidacji atomowo dodaje 380 definicji do niezapieczętowanego `WorldCatalog`. Brak lub błąd produktu zachowuje działanie istniejącej mapy ADM1; ostrzeżenie o wyłączonej warstwie powiatów jest łączone z komunikatem o etykietach w tym samym pasku statusu. Geometria ADM2 nie trafia do hit-testów ani do zestawu wypełnień regionów.

`Adm2BorderLayer` buduje dwa indeksowane `ArrayMesh` raz podczas inicjalizacji mapy. Pojedyncza instancja warstwy trzyma oba bufory, lecz pokazuje najwyżej jeden wariant. Przełączanie aktualizuje `visible`; nie importuje JSON, nie tworzy segmentowych węzłów i nie przebudowuje siatek ADM1. Linie z produktów zawierają wyłącznie granice wspólne powiatów tego samego ADM1, więc nie dublują zewnętrznych obrysów województw. Warstwa jest dodana pod liniami ADM1, zachowując ich mocniejszą hierarchię.

`MapLodState` czyta mnożnik `MapCameraState.zoom`, niezależnie od rozdzielczości lub efektywnej skali w pikselach. LOD1 włącza się przy 4× i wyłącza poniżej 3,5×; LOD2 włącza się przy 8× i wraca do LOD1 poniżej 7×. Wielokrotne przewinięcie bezpośrednio aktualizuje ten sam stan, a histereza stabilizuje wartości na progach. Zmiana LOD nie modyfikuje kamery, selekcji, trybu mapy, panelu ani kotwic etykiet.

Importer zapisuje w `import_report.json` liczbę wierzchołków źródłowych i uproszczonych, procent redukcji, tolerancję, maksymalne odchylenie, błędy pokrycia, liczbę segmentów i rozmiar. Pełne czasy ładowania i zużycie pamięci wymagają przebiegu na kompletnym pakiecie oraz pomiaru graficznego; testy headless nie stanowią pomiaru GPU.

## Pomiar przełączeń LOD — #120

Uruchom `godot --headless --path . --script res://tests/map/run_country_lod_benchmark.gd`. Test używa domyślnego pakietu Europy (baseline przed #220: 66 geometrii renderowanych, 78 924 segmenty ADM0 i 25 760 segmentów ADM2 LOD1), tej samej sekwencji zoomu dla obu przebiegów, 80 000 aktualizacji na próbkę i trzech próbek. Baseline odtwarza poprzednią ścieżkę `MapLodState.update_zoom()` oraz `Adm2BorderLayer.set_active_lod()`; nowa ścieżka używa `MapRenderer.set_lod_zoom()`. Tabela podaje medianę z trzech niezależnych uruchomień; zakres dotyczy ich median.

Windows, Godot 4.8 headless, 20.12.2026:

| Ścieżka | Mediana 80 tys. aktualizacji | Zakres median 3 uruchomień |
| --- | ---: | ---: |
| Baseline ADM2 | 61,355 ms | 60,485–62,644 ms |
| Kraj + ADM1 + ADM2 | 95,809 ms | 94,915–97,447 ms |

Różnica median wyniosła 34,454 ms na 80 000 aktualizacji, czyli około 0,43 µs na wywołanie; względny wzrost tego izolowanego testu wyniósł 56,2%. Pomiar obejmuje kod CPU przełączania stanów i widoczności warstw, bez renderowania klatek. Nie określa FPS ani pamięci GPU; pełny pomiar trasy mapy pozostaje zakresem #28.

## Pomiary 15.12.2026 — wariant ADM1

Windows 10.0.26300, AMD Ryzen 9 8940HX, NVIDIA GeForce RTX 5060 Laptop GPU, sterownik 621.40. Python 3.12.14, pyshp 3.2.0, pyproj 3.8.0, PROJ 9.8.1, Shapely 2.2.0, GEOS 3.14.1 i NumPy 2.5.5. Godot 4.8.stable.steam.6b1d9928d, GL Compatibility, OpenGL 3.3.

| Pomiar | Wynik |
| --- | --- |
| Import z pamięci podręcznej / offline do raportu | 37,83 s / 38,39 s |
| Generowanie siatki w drugim przebiegu | 22,15 s, w tym CDT 3,08 s i walidacja wraz z indeksowaniem 18,66 s |
| Zapis siatki | 22 147 106 B, SHA-256 `3162aebff434eb5d55cc102851ce9373cd124e594aee05c1d1f6354b15d9745e` |
| 16 regionów, 18 części, 2 otwory | 414 595 pozycji pierścieni, 414 575 wierzchołków unikalnych w obrębie części, 414 543 trójkąty i 1 243 629 indeksów |
| Okno 1920×1080 | Odczyt i walidacja 1430 ms, budowa 183 ms, pierwsza klatka mapy 1675 ms od rozpoczęcia tworzenia sceny |
| Drzewo i geometria | 77 węzłów z korzeniem, 53 powierzchnie wypełnienia i 1 obrysów |
| Stabilny widok | Około 144 FPS na 120 klatkach po 90 rozgrzewkowych, 113 wywołań rysowania całej sceny w próbkowanej klatce |
| Liczniki Godota | Pamięć statyczna około 58,7 MB, szczyt 280,2 MB, pamięć wideo 38,3 MB. Nie jest to pełny pomiar pamięci procesu. |

Cztery produkty miały identyczne skróty w obu przebiegach. Pomiary dotyczą jednego urządzenia i statycznej mapy. Parsowanie JSON i budowanie zasobów odbywa się jednorazowo na głównym wątku. W tym czasie interfejs czeka na wynik. Nie wykonujemy tych operacji w każdej klatce.

## Testy i kontrola ręczna

Uruchomić [testy GIS, domeny i loaderów](../../tools/gis/README.md). Następnie w katalogu projektu wykonać

```sh
godot --headless --path . --script res://tests/map/run_map_render_tests.gd
godot --headless --path . --script res://tests/map/run_map_render_tests.gd -- --real
godot --path . --resolution 1600x900 --script res://tests/map/capture_map.gd -- --fixture
godot --path . --resolution 1920x1080 --script res://tests/map/capture_map.gd
godot --path .
```

1. Tryb headless sprawdza dane, bufory, ponowne dopasowanie i zachowanie widoku po błędzie. Nie bada pikseli.
2. Graficzny test syntetyczny zapisuje `.godot/mesh-fixture.png` i porównuje piksele tła, otworu, przerwy oraz obu części. Czerwony trójkąt potwierdza odczyt indeksów 65535–65537 przez GPU.
3. Sprawdzić `.godot/poland.png` i `.godot/poland-resized.png`. Na północy powinno być wybrzeże, po zachodniej stronie województwo lubuskie. Policz 16 pól barwnych, sprawdź obrysy i brak linii triangulacji. Zmień rozmiar okna, sprawdź centrowanie, proporcje, skalę i stopkę. Zrzuty są lokalne i nie trafiają do Git.
4. W czystej kopii bez data/generated sprawdzić czytelny komunikat z poleceniem importu i brak zastępczej mapy.
