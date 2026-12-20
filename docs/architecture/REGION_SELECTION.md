# Wybór regionu administracyjnego

## Odpowiedzialności

- `RegionHitTester` (`scripts/map/region_hit_tester.gd`) przygotowuje geometrię raz z `MapDataLoader` i wykonuje zapytania punktowe. Nie zależy od sceny, wejścia ani renderera.
- `RegionSelection` (`scripts/map/region_selection.gd`) przechowuje tylko jedno stabilne ID regionu i emituje `selection_changed(previous_region_id, current_region_id)`. Odrzuca ID spoza skonfigurowanego katalogu.
- `MapCameraController` zgłasza `click_requested` z lokalną pozycją MapArea po krótkim kliknięciu LPM. `RegionSelectionController` przelicza ją przez `screen_to_map`, pyta hit tester i aktualizuje stan.
- `MapRenderer` zachowuje istniejące `RegionMapView` i siatki wypełnienia. Ustawia tint zaznaczonego wypełnienia oraz osobny `RegionSelectionOverlay` nad zwykłymi granicami.

Wybór jest stanem prezentacji. Nie zapisuje się w modelu domenowym, nie zmienia definicji regionów i nie przechowuje referencji do węzłów ani siatek.

## Reprezentacja i hit testing

Znaczenie kliknięcia zależy od widocznego poziomu mapy. Przy widoku kraju kliknięcie dowolnej geometrii kraju wybiera `ADM0-<country_id>`; po przejściu do ADM1 wybiera województwo trafione przez hit tester. Przy widocznych liniach ADM2 klik nadal wskazuje ADM1, ponieważ geometria powiatów służy wyłącznie warstwie granic. Wirtualny token kraju Polski agreguje dostępne dane z województw i nie tworzy dodatkowej jednostki symulacji ani geometrii.

Hit tester kopiuje geometrię źródłową raz podczas inicjalizacji. Zachowuje ID, prostokąt regionu, prostokąty części, pierścienie zewnętrzne oraz otwory. Współrzędne pozostają w jednostkach mapy z `map_geometry.json`; niczego nie upraszczamy. Przy kliknięciu najpierw sprawdzane są globalny zasięg, prostokąt regionu i prostokąty części. Kandydaci przechodzą potem test punktu w pierścieniu. Koszt zależy od regionów i pierścieni zawierających punkt, nie od liczby trójkątów renderera.

Test pierścienia obsługuje wielokąty wklęsłe. Dla każdej części najpierw sprawdza obrys zewnętrzny, a potem jej otwory. MultiPolygon jest trafiony, jeżeli punkt należy do dowolnej części. Wnętrze otworu nie należy do regionu; test kontynuuje dla pozostałych regionów. Jeżeli inny region leży w otworze, jego wnętrze może zostać wybrane.

Prostokąty kandydatów są inkluzywne na każdej krawędzi. Tolerancja numeryczna wynosi `0.0001` jednostki mapy (10 cm przy skali PRG 1000 m/jednostkę). Obejmuje błędy float32 istniejącej ścieżki transformacji, których udokumentowane maksimum jest mniejsze niż 5 cm; nie służy do przesuwania granic. Dokładne wnętrze ma pierwszeństwo przed krawędzią. Gdy kilka regionów jest trafionych wyłącznie na krawędzi, wybierane jest leksykograficznie najmniejsze ID. Dotyczy to wspólnych granic, wierzchołków, granic kraju oraz granic otworów. Pusty otwór nie wybiera regionu, chyba że pokrywa go inny region.

## Wejście i cykl życia

Klik rozpoczyna się i kończy w MapArea. Ruch większy niż 5 pikseli logicznych, przeciąganie PPM/środkowym przyciskiem, utrata fokusu lub wyjście kursora anuluje oczekujący klik. Gdy przeciąganie już trwa, zdarzenia LPM są ignorowane; kliknięcie rozpoczęte przed przeciąganiem również jest anulowane. Dzięki temu kolejność wciśnięcia i zwolnienia LPM oraz PPM/środkowego przycisku nie emituje kliknięcia ani zmiany wyboru w trakcie przesuwania. PPM i środkowy przycisk nadal sterują kamerą. Kółko oraz Home nie zmieniają zaznaczenia. Escape najpierw anuluje aktywny gest; przy braku gestu czyści zaznaczenie. Interaktywne kontrolki UI przejmują zdarzenia przed mapą. Kliknięcie pustego obszaru czyści wybór.

`RegionSelectionController.selection_changed` przekazuje stare i nowe ID, co pozwala późniejszemu panelowi z Issue #9 reagować bez zależności selekcji od panelu. Obecnie nie ma hover, wielokrotnego wyboru ani informacji o ludności.

## Wygląd i wydajność

Wybrane wypełnienie jest wyliczane zawsze z zachowanego koloru bazowego, więc zmiana trybu koloru nie kumuluje tintu. Złoty `#F2C66D` kontur obejmuje każdy pierścień każdej części, również otwory; nie wypełnia otworów ani nie łączy rozłącznych poligonów. Overlay jest dzieckiem MapRoot i podlega przycięciu MapArea.

Obrys to jeden `MeshInstance2D` z trójkątami obwiedni konturu i shaderem GL Compatibility. Wierzchołki oraz miter joins przygotowujemy raz dla regionu; shader używa jednolitego parametru skali, żeby zachować szerokość 3 pikseli logicznych podczas zoomu. Każda klatka animacji zmienia wyłącznie transformację MapRoot i parametr shadera O(1); nie przelicza pierścieni, nie buduje nowego `ArrayMesh` i nie tworzy węzłów. Gotowy mesh obrysu jest cache'owany osobno dla wybranych wcześniej ID. Hit tester przekazuje wartości spakowanych pierścieni ze swojego przygotowanego cache; renderer nie zatrzymuje dodatkowych kopii słowników geometrii źródłowej. Pan i zoom nie przebudowują siatek wypełnienia.

Hit tester przygotowuje niezależny cache pierścieni jednokrotnie przy inicjalizacji, a potem wykonuje test wyłącznie przy kliknięciu. Na obecnych 16 regionach filtrowanie bbox wystarcza; nie dodajemy indeksu przestrzennego.

## Testy i benchmark

Testy syntetyczne bez PRG:

```sh
godot --headless --path . --script res://tests/map/run_region_selection_tests.gd
```

Testy obejmują wklęsłość, bbox, otwory, MultiPolygon, wspólne granice, deterministyczne ID, wejście przez `Viewport.push_input`, mieszane kolejności LPM i przeciągania, zoom/pan, UI, reset, stabilną szerokość shadera, cache meshów i zachowanie referencji ArrayMesh.

Jeśli wygenerowane PRG jest dostępne lokalnie, przygotuj niezależne punkty przez Shapely, a potem uruchom rozszerzony test:

```sh
python tests/gis/generate_region_selection_reference.py data/generated/prg-pl-2025/map_geometry.json .godot/region_selection_reference.json
godot --headless --path . --script res://tests/map/run_region_selection_tests.gd -- --real
```

Przy lokalnym środowisku importera można dodać `data/raw/lib` do `PYTHONPATH`. Plik referencyjny jest lokalnym artefaktem `.godot`, nie trafia do Git. Tryb `--real` sprawdza 16 ID, 18 części, oba otwory, punkty wewnętrzne, wspólne granice i obszar poza zbiorem; następnie raportuje medianę, p95 i maksimum dla próbek wnętrza, zewnętrza, granic i najbardziej złożonej części. Raportuje też czas CPU na pierwsze przygotowanie konturu, ponowne zaznaczenie cache'owanego regionu oraz sekwencję A→B→A. W trybie headless czasy dotyczą wyłącznie przygotowania geometrii CPU i nie są pomiarem GPU ani klatki renderowania. Dla pomiaru interakcji graficznej uruchom projekt z rzeczywistymi danymi, zaznacz jeden złożony region, wykonaj A→B→A i porównaj `Engine.get_frames_per_second()` z widokiem bez zaznaczenia przy 1×, 4×, 8× i 16×. Wartości zależą od sprzętu i wersji Godota.

Jeżeli sandbox Godota nie ma dostępu do lokalnego `data/generated`, skopiuj `region_catalog.json` i `map_geometry.json` do pominiętego przez Git `.godot/real-data-test`, a następnie użyj `-- --real --real-data=res://.godot/real-data-test`.
