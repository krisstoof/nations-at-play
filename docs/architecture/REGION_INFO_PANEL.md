# Panel informacji o regionie

## Moduły i przepływ danych

- `RegionInfoViewModel` (`scripts/ui/region_info_view_model.gd`) jest wartością `RefCounted`, bez `SceneTree`. Buduje teksty prezentacyjne z indeksowanego `WorldCatalog` dla stabilnego `region_id`.
- `RegionInfoController` nasłuchuje `RegionSelectionController.selection_changed`. Przy wyborze tworzy model dla tego regionu, aktualizuje istniejący panel; po wyczyszczeniu selekcji usuwa jego zawartość i go ukrywa.
- `RegionInfoPanel` (`scenes/ui/region_info_panel.tscn`) prezentuje nazwę, rodzaj jednostki, państwo, kod źródłowy, ludność i metadane dostępnego pomiaru. Panel emituje wyłącznie `close_requested`; kontroler czyści wtedy istniejący `RegionSelection`.
- `scripts/main.gd` ładuje jeden `MapDataLoader`, używa jego `WorldCatalog` i jednorazowo konfiguruje kontrolery. Otwieranie panelu nie wczytuje JSON ani geometrii ponownie.

Przepływ to: kliknięcie mapy → `RegionSelectionController` → stabilne ID → `RegionInfoController` → `WorldCatalog.get_region`, `get_country`, `get_population_snapshot` → view model → istniejący panel. Nazwy regionów nie są kluczami.

## Jednostki i wartości opcjonalne

Polski region ADM1 ma etykietę „Województwo”; inne poziomy dostają neutralną etykietę poziomu administracyjnego. `source_code` jest wyświetlany jako tekst, zachowując zera wiodące. Brak kraju lub kodu pokazuje „Brak danych”.

Brak `PopulationSnapshot` daje „Brak danych” oraz puste datę i źródło. Nie jest zamieniany na zero. Dostępny pomiar pokazuje dokładne całkowite `total_population`; znane zero pozostaje „0”. Separator grup to wąska spacja nierozdzielająca. Data źródłowa pozostaje w modelu bez zmian, a tekst prezentacyjny ma format `DD.MM.YYYY`. Opcjonalna data syntetycznego pomiaru może być pusta. Syntetyczna wartość jest jawnie oznaczona „Dane testowe”. Panel używa istniejącego `source_id`; nie tworzy ani nie importuje żadnych danych ludności.

Importer prawdziwych pomiarów i metadane źródeł są zakresem Issue #10. Po jego realizacji wystarczy, że importer zarejestruje `PopulationSnapshot` w katalogu przed `seal()`; panel odczytuje te same indeksy bez zmian modelu.

## Panel, wejście i kamera

Panel jest osobną warstwą UI nad atlasem, poza `MapRoot`. Ma stałą kontrolkę zamknięcia i przewijaną zawartość. `PanelContainer` oraz `ScrollContainer` przechwytują wejście myszy; etykiety przekazują przewijanie do kontenera. Zamykanie przez × wywołuje `clear()` istniejącego stanu selekcji. Escape korzysta z mechanizmu kamery: najpierw anuluje aktywny gest, a kolejne użycie bez aktywnego gestu czyści selekcję. Home resetuje kamerę, ale selekcja i panel pozostają otwarte.

Otwarty panel zajmuje prawą stronę między paskiem nagłówka i stopki. `main.gd` zmniejsza prawą krawędź MapArea o faktyczną szerokość panelu. Dotychczasowy `MapCameraState.set_viewport_size()` przelicza dopasowanie i zachowuje względny zoom oraz punkt centralny, bez resetu i przebudowy siatek. Po układzie kontroler kamery wykonuje wyłącznie test prostokąta zaznaczonego regionu; jeśli cały prostokąt znalazł się poza widokiem, stosuje minimalne przesunięcie, ograniczone granicami mapy. Kolejna selekcja nie centruje mapy.

`AtlasOverlay` otrzymuje szerokość zarezerwowaną przez panel. Przesuwa kompas i podziałkę do obszaru mapy, zachowując stałe położenie nagłówka, stopki i atrybucji. Wymiary i szerokość panelu są wyrażone w logicznych pikselach Godota i respektują `window/stretch/mode = "canvas_items"`.

## Testowanie

Testy syntetyczne bez danych PRG:

```sh
godot --headless --path . --script res://tests/ui/run_region_info_tests.gd
godot --headless --path . --script res://tests/map/run_region_selection_tests.gd
```

Panel korzysta z tych samych read-only definicji domeny. Testy view modelu budują własny katalog syntetyczny przed jego zamknięciem, aby objąć brak, zero, dużą wartość i jawnie oznaczony pomiar testowy. Test integracyjny sprawdza cykl życia, kamerę, wejście viewportu i stabilność węzłów/cache po wielu zmianach ID.
