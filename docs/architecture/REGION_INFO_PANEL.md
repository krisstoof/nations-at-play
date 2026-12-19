# Panel informacji o regionie

## Moduły i przepływ danych

- `RegionInfoViewModel` (`scripts/ui/region_info_view_model.gd`) jest wartością `RefCounted`, bez `SceneTree`. Buduje teksty prezentacyjne z indeksowanego `WorldCatalog` dla stabilnego `region_id`.
- `RegionInfoController` nasłuchuje `RegionSelectionController.selection_changed`. Przy wyborze tworzy model dla tego regionu, aktualizuje istniejący panel; po wyczyszczeniu selekcji usuwa jego zawartość i go ukrywa.
- `RegionInfoPanel` (`scenes/ui/region_info_panel.tscn`) prezentuje nazwę, rodzaj jednostki, państwo, kod źródłowy, ludność i metadane dostępnego pomiaru. Panel emituje `close_requested` oraz `investment_report_requested(report_id)`; kontroler czyści wtedy istniejący `RegionSelection`, a główna scena otwiera wskazany raport w dzienniku.
- `scripts/main.gd` ładuje jeden `MapDataLoader`, używa jego `WorldCatalog` i jednorazowo konfiguruje kontrolery. Otwieranie panelu nie wczytuje JSON ani geometrii ponownie.

Przepływ to: kliknięcie mapy → `RegionSelectionController` → stabilne ID → `RegionInfoController` → `WorldCatalog.get_region`, `get_country`, `get_population_snapshot` → view model → istniejący panel. Nazwy regionów nie są kluczami.

## Jednostki i wartości opcjonalne

Polski region ADM1 ma etykietę „Województwo”; inne poziomy dostają neutralną etykietę poziomu administracyjnego. `source_code` jest wyświetlany jako tekst, zachowując zera wiodące. Brak kraju lub kodu pokazuje „Brak danych”.

Brak `PopulationSnapshot` daje „Brak danych” oraz puste datę i źródło. Nie jest zamieniany na zero. Dostępny pomiar pokazuje dokładne całkowite `total_population`; znane zero pozostaje „0”. Separator grup to wąska spacja nierozdzielająca. Data źródłowa pozostaje w modelu bez zmian, a tekst prezentacyjny ma format `DD.MM.YYYY`. Opcjonalna data syntetycznego pomiaru może być pusta. Syntetyczna wartość jest jawnie oznaczona „Dane testowe”. Panel pokazuje czytelny `source_name`, a gdy go nie podano, używa stabilnego `source_id`.

Loader `PopulationDataLoader` weryfikuje zestaw GUS 2024 i rejestruje snapshoty atomowo w `WorldCatalog` przed `seal()`. Brak lub błąd w opcjonalnym zestawie ludności nie blokuje poprawnej mapy. Szczegóły plików, hashy, źródła i testów opisuje [format danych ludności](../data/POPULATION_DATA_FORMAT.md).

Liczba podległych powiatów pojawia się dla dostępnego ADM2. Udział kraju korzysta z tego samego kompletnego, jednorodnego zbioru ADM1 co legenda. Powierzchnia geometryczna to zaimportowane `projected_area_m2` w EPSG:2180 podzielone przez milion. Gęstość obliczona dzieli liczbę mieszkańców przez tę powierzchnię. Obie wartości są zaokrąglane do jednego miejsca, udział do dwóch.

## Panel, wejście i kamera

Panel jest osobną warstwą UI nad atlasem, poza `MapRoot`. Ma stałą kontrolkę zamknięcia i przewijaną zawartość. `PanelContainer` oraz `ScrollContainer` przechwytują wejście myszy; etykiety przekazują przewijanie do kontenera. Zamykanie przez × wywołuje `clear()` istniejącego stanu selekcji. Escape korzysta z mechanizmu kamery: najpierw anuluje aktywny gest, a kolejne użycie bez aktywnego gestu czyści selekcję. Home resetuje kamerę, ale selekcja i panel pozostają otwarte.

Otwarty panel zajmuje prawą stronę między paskiem nagłówka i stopki. `main.gd` zmniejsza prawą krawędź MapArea o faktyczną szerokość panelu. `MapCameraState.set_viewport_size()` przelicza dopasowanie i zachowuje względny zoom oraz punkt centralny, bez resetu i przebudowy siatek.

Przy kliknięciu `RegionSelectionController` zapisuje wynik `camera.screen_to_map()` wraz z ID regionu, który trafił pod kursor. Gdy układ panelu zostanie zastosowany, `main.gd` po klatce layoutu przelicza ten sam punkt mapy na lokalne współrzędne MapArea i utrzymuje go w bezpiecznym obszarze z marginesem 40 logicznych pikseli. `MapCameraState.keep_point_in_safe_view()` wykonuje minimalne przesunięcie; zwykłe ograniczenia kamery mają pierwszeństwo, więc przy brzegu źródłowej mapy margines może być mniejszy. Zoom i siatki pozostają bez zmian. Jeśli region został wybrany programowo i nie ma kotwicy kliknięcia, fallback `keep_rect_intersecting_view()` zapewnia dodatnie przecięcie jego bounding boxa z widokiem oraz margines, gdy ograniczenia na to pozwalają.

Odroczone przesunięcie ma token layoutu i ID selekcji. Zamknięcie panelu, kolejny resize lub wybór innego regionu unieważnia poprzednie wywołanie, więc nie przesunie ono kamery do nieaktualnego punktu. Widoczność nie jest wymuszana po panowaniu przez gracza; kamera reaguje tylko na zmianę selekcji lub layoutu.

`AtlasOverlay` otrzymuje szerokość zarezerwowaną przez panel i przesuwa kompas do obszaru mapy. Podziałka, mnożnik zoomu i skrócone źródła mapy należą do `MapScaleOverlay` opisanego w [architekturze HUD](GAME_HUD.md). Wymiary i szerokość panelu są wyrażone w logicznych pikselach Godota i respektują `window/stretch/mode = "canvas_items"`.

## Podsumowanie inwestycji i zakładki

Panel ma zakładki „Informacje” i „Zleć inwestycję”. Pierwsza pokazuje najnowszy raport ukończonego projektu w regionie: datę, zmianę indeksu infrastruktury, koszt oraz różnice dziennej produkcji, podatków i wkładu na inwestycje wraz z jednostkami. Przycisk otwiera dokładnie ten raport w dzienniku. Osobno panel podaje planowaną datę zakończenia aktywnej budowy i liczbę pozostałych dni; odświeżenia po postępie dotyczą tylko zaznaczonego regionu i są łączone przez odroczony mechanizm kontrolera. Brak historii raportów i brak aktywnej budowy mają niezależne komunikaty. Druga zakładka mieści wycenę, formularz i postęp budowy; po zmianie regionu otwiera się zakładka informacji. Escape zamyka formularz wyłącznie wtedy, gdy jest widoczny w aktywnej zakładce.

Zamknięcie panelu czyści zaznaczenie bez zmiany zegara. Escape zamyka panel zgodnie z kolejnością pozostałych okien, a utrata fokusu nadal zatrzymuje zegar i pokazuje jego stan tekstem w górnym pasku. Zmiana szerokości mapy przy otwieraniu i zamykaniu panelu zachowuje punkt widoku oraz zoom w granicach ograniczeń kamery.

## Testowanie

Testy syntetyczne bez danych PRG:

```sh
godot --headless --path . --script res://tests/ui/run_region_info_tests.gd
godot --headless --path . --script res://tests/map/run_region_selection_tests.gd
```

Panel korzysta z tych samych read-only definicji domeny. Testy view modelu budują własny katalog syntetyczny przed jego zamknięciem, aby objąć brak, zero, dużą wartość i jawnie oznaczony pomiar testowy. Test integracyjny obejmuje cykl życia, kamerę, wejście viewportu i stabilność węzłów/cache. Druga część runnera uruchamia rzeczywiste `scenes/main.tscn` z syntetycznym katalogiem i siatkami, testuje kliknięcia z czterech krawędzi przy zoomie 1×, 4×, 8× i 16×, wklęsły region, rozłączną część MultiPolygon, fallback selekcji programowej oraz anulowanie opóźnionych przesunięć.
