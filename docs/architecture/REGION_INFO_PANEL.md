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

Otwarty panel zajmuje prawą stronę między paskiem nagłówka i stopki. `main.gd` rezerwuje jego faktyczną szerokość w `MapCameraState.set_fit_rect()`; rozmiar kontrolki MapArea pozostaje stały, więc samo otwarcie panelu nie wymusza synchronicznego layoutu całego widoku. Kamera zachowuje względny zoom oraz punkt centralny, bez resetu i przebudowy siatek. Panel jest też prostokątem wykluczonym dla etykiet i bezpiecznego położenia zaznaczenia.

Przy kliknięciu `RegionSelectionController` zapisuje wynik `camera.screen_to_map()` wraz z ID regionu, który trafił pod kursor. Gdy układ panelu zostanie zastosowany, `main.gd` po klatce layoutu przelicza ten sam punkt mapy na lokalne współrzędne MapArea i utrzymuje go w bezpiecznym obszarze z marginesem 40 logicznych pikseli. `MapCameraState.keep_point_in_safe_view()` wykonuje minimalne przesunięcie; zwykłe ograniczenia kamery mają pierwszeństwo, więc przy brzegu źródłowej mapy margines może być mniejszy. Zoom i siatki pozostają bez zmian. Jeśli region został wybrany programowo i nie ma kotwicy kliknięcia, fallback `keep_rect_intersecting_view()` zapewnia dodatnie przecięcie jego bounding boxa z widokiem oraz margines, gdy ograniczenia na to pozwalają.

Odroczone przesunięcie ma token layoutu i ID selekcji. Zamknięcie panelu, kolejny resize lub wybór innego regionu unieważnia poprzednie wywołanie, więc nie przesunie ono kamery do nieaktualnego punktu. Widoczność nie jest wymuszana po panowaniu przez gracza; kamera reaguje tylko na zmianę selekcji lub layoutu.

`AtlasOverlay` otrzymuje szerokość zarezerwowaną przez panel i przesuwa kompas do obszaru mapy. Podziałka, mnożnik zoomu i skrócone źródła mapy należą do `MapScaleOverlay` opisanego w [architekturze HUD](GAME_HUD.md). Wymiary i szerokość panelu są wyrażone w logicznych pikselach Godota i respektują `window/stretch/mode = "canvas_items"`.

## Podsumowanie informacji i panel zarządzania

Panel informacji pokazuje nazwę regionu, rodzaj jednostki, kluczowe wskaźniki i aktywny projekt. Populacja i migracje, gospodarka, infrastruktura oraz historia inwestycji są w osobnych zwijanych sekcjach. Ich otwarty lub zwinięty stan trwa podczas zmiany zaznaczenia w bieżącej sesji. Skrót w nagłówku celowo powtarza najważniejsze wartości, a sekcje rozwijają je bez duplikowania szczegółów między sekcjami. Zachowane są jednostki, komunikaty o brakach danych i odnośnik do dokładnego raportu w dzienniku. Historia podaje datę, typ projektu, jego właściwy efekt, koszt oraz różnice dziennej produkcji, podatków i wkładu na inwestycje. Aktywny projekt w podsumowaniu i sekcji infrastruktury pokazuje planowaną datę zakończenia oraz pozostałe dni.

Panel zarządzania regionem pozostaje osobną warstwą przy dolnej krawędzi mapy z rejestracją funkcjonalnych zakładek. Po zaznaczeniu zarządzanego województwa ADM1 otwiera się automatycznie na zakładce „Rozwój”; przycisk „Zarządzaj inwestycją” w panelu informacji również otwiera lub rozwija ten sam panel. Formularz korzysta z istniejącej wyceny i komendy inwestycji. Trzy osobne kafelki wybierają typ projektu: Transport, Teren inwestycyjny lub Mieszkania. Trzy duże kafelki z ikoną wybierają skalę; widoczna wycena pokazuje koszt, termin i zmianę właściwą dla wybranego projektu. Dla transportu pokazuje zmianę infrastruktury, prognoz dziennych środków i wkładu do puli inwestycyjnej; dla terenu inwestycyjnego bonus zatrudnienia; dla mieszkań pojemność. Brak wartości pozostaje „Brak danych”, a znane zero jest wyświetlane jako zero. Aktywne inwestycje są osobnymi, zwartymi kartami z własnym postępem i anulowaniem; kontener układa je obok siebie i zawija kolejne wiersze, gdy jest ich więcej. Zmiana zaznaczenia aktualizuje cel i wycenę; wybór ADM0, nieaktywnego regionu lub brak wyboru ukrywa panel. Zamknięcie panelu lub raportu nie zmienia selekcji i położenia kamery. Raport dziennika i raport miesięczny zamykają panel zarządzania, by nie zasłaniać ich treści.

Escape zamyka otwarte raporty, panel finansów, formularz, okno akcji i szczegóły regionu; dopiero następne użycie otwiera menu. Zamknięcie szczegółów czyści zaznaczenie bez zmiany zegara. Utrata fokusu nadal zatrzymuje zegar. Zmiany dotyczą wyłącznie UI i nie modyfikują formatu ani stanu zapisu kampanii.

## Testowanie

Testy syntetyczne bez danych PRG:

```sh
godot --headless --path . --script res://tests/ui/run_region_info_tests.gd
godot --headless --path . --script res://tests/map/run_region_selection_tests.gd
```

Panel korzysta z tych samych read-only definicji domeny. Testy view modelu budują własny katalog syntetyczny przed jego zamknięciem, aby objąć brak, zero, dużą wartość i jawnie oznaczony pomiar testowy. Test integracyjny obejmuje cykl życia, kamerę, wejście viewportu i stabilność węzłów/cache. Druga część runnera uruchamia rzeczywiste `scenes/main.tscn` z syntetycznym katalogiem i siatkami, testuje kliknięcia z czterech krawędzi przy zoomie 1×, 4×, 8× i 16×, wklęsły region, rozłączną część MultiPolygon, fallback selekcji programowej oraz anulowanie opóźnionych przesunięć.

`tests/ui/run_region_info_tests.gd` sprawdza zachowanie stanu sekcji i dostępność szybkiego przycisku dla ADM1, ADM0 i nieaktywnego regionu. `tests/ui/run_game_hud_tests.gd` sprawdza osobne okno, formularz w trzech intencjonalnych krokach, zmianę celu bez wysłania starej komendy, Escape, pauzę, zoom i brak kolizji z legendą, skalą oraz raportami. Test zrzutów zapisuje panel informacji i okno akcji przy 1600×900 oraz 1920×1080 do `artifacts/pr-118-region-actions/`.
