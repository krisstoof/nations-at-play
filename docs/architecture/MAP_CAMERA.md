# Kamera mapy

## Architektura

`MapCameraState` (`scripts/map/map_camera_state.gd`) jest bezstanową wobec sceny klasą `RefCounted`. Przechowuje zasięg mapy, rozmiar `MapArea`, bazową skalę dopasowania, bieżący i docelowy zoom, przesunięcie oraz parametry ograniczeń. Nie czyta wejścia, nie zna renderera ani drzewa sceny. Dzięki temu jej transformacje można testować headless.

`MapCameraController` (`scripts/map/map_camera_controller.gd`) jest skryptem kontrolki `MapArea`. Odbiera gesty wyłącznie w tym obszarze, aktualizuje stan i ustawia pozycję oraz jednolitą skalę istniejącego `MapRoot`. Nie tworzy `Camera2D`. `MapRenderer` nadal jednorazowo buduje węzły i siatki regionów; interakcja zmienia wyłącznie transformację korzenia. Podczas zoomu i przesuwania nie są odczytywane pliki ani przebudowywane siatki.

Kompas jest w przezroczystej kontrolce nad MapArea, a podziałka i mnożnik zoomu znajdują się w przypiętym do mapy `MapScaleOverlay`. Linijka używa efektywnej skali kamery i przelicznika metrów istniejącej projekcji. Prostokąt nakładki jest wyłączony z bezpiecznego obszaru etykiet. Sama mapa jest przycięta do MapArea; legenda pozostaje w osobnym selektorze poza mapą. Tło i dekoracje mają `mouse_filter = IGNORE`, więc gesty mapy nie są przez nie blokowane. Kontroler używa LPM wyłącznie do zgłoszenia krótkiego kliknięcia; stan i hit testing regionu obsługuje [moduł selekcji](REGION_SELECTION.md).

## Układy współrzędnych i API

- **Mapa:** jednostki projekcji przechowywane w węzłach regionów i `map_bounds`.
- **Ekran kamery:** logiczne piksele lokalne względem `MapArea`, przed przekształceniem viewportu.
- **Viewport:** współrzędne płótna viewportu. Kontroler uwzględnia globalną transformację płótna i położenie/skalę UI przy konwersji.

```gdscript
var camera: MapCameraController = $MapArea
var map_point: Vector2 = camera.viewport_to_map(event.position)
var screen_point: Vector2 = camera.map_to_screen(map_point)
var visible: Rect2 = camera.get_visible_map_rect()
```

`screen_to_map()` i `map_to_screen()` przyjmują/oddają współrzędne lokalne MapArea. `viewport_to_map()` i `map_to_viewport()` są mostem dla zdarzeń i punktów w układzie viewportu; uwzględniają skalowanie canvas i przesunięcie kontrolki. W Issue #8 należy przekazać pozycję zdarzenia przez `viewport_to_map()`, a następnie wykonać hit testing na źródłowych pierścieniach regionów. `get_camera_state()` udostępnia stan matematyczny z `configure(bounds, area_size)`, `reset_view()`, `set_viewport_size(size)`, `zoom_at(cursor, factor)`, `pan_by(delta)`, `get_effective_scale()` i `get_visible_map_rect()`.

Przekształcenie jest jednolite:

```text
screen = position + map * (base_scale * zoom)
map = (screen - position) / (base_scale * zoom)
effective_scale = base_scale * zoom
```

Bazowa skala wynosi `min((W - 2M) / bounds.width, (H - 2M) / bounds.height)`, gdzie `M` to margines dopasowania. Pozycja uwzględnia rzeczywisty początek prostokąta mapy, nie zakłada `(0, 0)`. Jedna skala zachowuje proporcje. Przy zoomie 1 mapa mieści się w całości i jest wycentrowana.

## Zoom, przesuwanie i ograniczenia

Kółko przybliża/oddala pod kursorem. Stan zapisuje punkt mapy pod kursorem i jego pozycję lokalną, po czym płynnie interpoluje zoom z wagą `1 - exp(-ZOOM_RESPONSE * delta)`. W każdej klatce pozycja jest wyliczana ponownie z tej kotwicy. Następne zdarzenie kółka oblicza kotwicę z aktualnie widocznego transformu, więc zmiana kierunku i położenia kursora nie powodują skoku. Gdy granice mapy nie pozwalają utrzymać kotwicy, ograniczenia mają pierwszeństwo. Animacja kończy się dokładnie na zoomie docelowym.

Prawy lub środkowy przycisk rozpoczyna przeciąganie. Pozycja mapy podąża o tę samą różnicę ekranową niezależnie od zoomu. Nie ma bezwładności. Start przeciągania zatrzymuje animację na aktualnym zoomie. Zwolnienie przycisku poza MapArea, opuszczenie obszaru, Escape albo utrata fokusu kończy przeciąganie. Home resetuje zoom, położenie, kotwicę i przeciąganie.

Limity kamery w `MapCameraState` to MIN_ZOOM = 1, MAX_ZOOM = 24, ZOOM_STEP = 1.30, ZOOM_RESPONSE = 12, FIT_MARGIN = 24 i ZOOM_EPSILON = 0.0005. Każdy obrót kółka ustala zmianę zoomu o 30%, a kamera nadal płynnie interpoluje przez kolejne klatki. Ograniczenia przesuwania działają osobno dla obu osi. Przy minimalnym zoomie mapa mieści się w obszarze dopasowania, a przy większym zoomie część mapy pozostaje widoczna. Obliczenia korzystają tylko z prostokąta mapy i obszaru dopasowania.

## Zmiana rozmiaru

Przy poprawnym resize stan zapamiętuje punkt mapy w centrum widoku, przelicza bazową skalę, zachowuje bieżący względny zoom i centruje zapamiętany punkt w nowym obszarze, a następnie ponownie ogranicza pozycję. Resize zatrzymuje bieżące wygładzanie na widocznym zoomie, aby zachować spójne centrum. Zerowy lub nieprawidłowy rozmiar oraz dodatni rozmiar, który nie mieści marginesów dopasowania, są ignorowane bez zmian ostatniego poprawnego widoku. Gdy stan nie miał jeszcze poprawnego viewportu, pozostaje gotowy do inicjalizacji przy pierwszym rozmiarze, który pozwala dopasować mapę.

## Podziałka i testy

UI pobiera `meters_per_map_unit` z metadanych loadera. Dla bieżącej skali wybiera odległość typu `1`, `2` lub `5 × 10^n`, rysuje jej rzeczywistą długość i formatuje etykietę w metrach lub kilometrach. Podziałka odświeża się po zmianie zoomu i rozmiaru, a nie podczas samego przesuwania. Jest ukrywana, gdy nie ma metadanych skali.

Testy syntetyczne bez danych PRG:

```sh
godot --headless --path . --script res://tests/map/run_map_camera_tests.gd
```

Weryfikują dopasowanie i proporcje, zoom oraz kotwicę, limity, przesuwanie, konwersję współrzędnych, resize, reset, podziałkę oraz zachowanie referencji do istniejących siatek przy zmianie transformacji. Test mapy PRG i rendererów są opisane w [MAP_RENDERING.md](MAP_RENDERING.md).

## Camera fit area and UI transitions

`MapCameraState.set_fit_rect(rect)` accepts a MapArea-local rectangle in which the full map should fit at zoom 1. The main view derives it from the visible left mode selector and the right edge before the information panel. The camera control keeps its full viewport size while an open panel reserves space inside the fit rectangle, so opening the panel does not force a control-tree resize. Home therefore fits the map between the visible panels.

Pan limits use the same rectangle. At minimum zoom, the map can move through unused space while staying fully inside the fit area. At higher zoom levels, each axis keeps part of the map visible at its pan limits. These calculations use only the map and fit rectangles.

A mode change does not restore a selected point by itself. Before changing the selector layout, the controller records whether the clicked point is visible. After layout settles, it pans only if the new selector or legend actually covers that point. A new manual pan or zoom cancels pending mode correction. Resize preserves the current view center; a new selection or opening the information panel retains its own reveal behavior.

Camera tests cover zoom levels 1x, 2x, 4x, 8x, 16x and the 24x maximum with the information panel open and closed, using fit areas for 1280x720, 1600x900 and 1920x1080.
