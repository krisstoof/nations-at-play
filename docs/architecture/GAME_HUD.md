# Interfejs gry

Scena `main.tscn` składa mapę z osobnymi kontrolkami `TopBar`, `BottomBar`, `MapModeSelector`, `RegionInfoPanel` i `StatusOverlay`. `themes/nations_at_play.tres` definiuje granatowe powierzchnie, złoty stan aktywny, przyciski z obrysem fokusu oraz warianty etykiet. Domyślna czcionka Godota obsługuje polskie znaki i działa offline. Nazwa gry ma 21 px, nazwa regionu 28 px, główny odczyt 24 px, podstawowy tekst 15 px, nagłówki sekcji i informacje pomocnicze 13 px. Ikony SVG w `assets/ui` należą do projektu.

Górny pasek pobiera nazwę państwa z katalogu. Eksportowane `scenario_start_date` ma wartość `2025-01-01`. Data scenariusza jest niezależna od dat odniesienia danych. Kontroler przyszłego zegara (#16) włączy sterowanie przez `set_time_controls_enabled` i obsłuży `pause_requested` oraz `speed_requested`. Stan zegara będzie przekazywany przez `set_game_date`, `set_paused` i `set_speed`. Panel terytorium nadal korzysta z kontrolera selekcji i modelu prezentacji. #15, #17 i #18 mogą podłączyć stan i polecenia przez kontrolery sceny.

Wysokości pasków wynikają z bieżącego układu kontrolek i wyznaczają pionowe granice MapArea oraz panelu terytorium. Panel warstw po zwinięciu zachowuje oba tryby i chowa legendę. Legenda zajmuje wysokość treści do limitu dostępnego między paskami, a po osiągnięciu limitu jest przewijana. Aktualna szerokość selektora wyznacza lewą krawędź `get_camera_fit_rect()`. Otwarty panel terytorium zmniejsza szerokość MapArea. Kamera przy zmianie obszaru zachowuje logiczny zoom i punkt widoku w granicach dopuszczalnego przesunięcia. Etykiety uwzględniają prostokąty selektora, kompasu i ostrzeżenia w układzie MapArea. Dolny pasek skaluje linijkę z efektywnej skali kamery i pokazuje osobno jej mnożnik logiczny.

Brak opcjonalnych danych pokazuje ostrzeżenie pod nagłówkiem. Szczegóły są dostępne w dymku oraz logu. Przycisk × zwija ostrzeżenie, a przycisk „Ostrzeżenia” rozwija je ponownie. Błąd wymaganej geometrii wskazuje polecenie regeneracji.

## Weryfikacja

```sh
godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd
godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd -- --real
godot --path . --script res://tests/ui/run_game_hud_tests.gd -- --real --capture
```

Wariant `--real` wymaga pełnego pakietu PRG z ADM2 i etykietami wygenerowanego zgodnie z instrukcją GIS. Wariant graficzny zapisuje dwanaście zrzutów `.godot/hud-*.png` dla 1600×900 i 1920×1080.

Zmień rozmiar uruchomionego okna. Przełącz tryb mapy przy otwartym panelu terytorium. Zwiń i rozwiń selektor przy 1× oraz przy 8×, użyj Home i sprawdź dopasowanie kraju. Przy opuszczonym zoomie przesuń mapę PPM i ŚPM. W trybie ludności przewiń legendę po zmniejszeniu wysokości okna. Wybierz warmińsko-mazurskie, wybierz kujawsko-pomorskie, zamknij panel przyciskiem × i otwórz go ponownie. Sprawdź Tab, focus, Escape i nieaktywne sterowanie czasem.
