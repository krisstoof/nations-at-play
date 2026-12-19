# Interfejs gry

Scena `main.tscn` składa mapę z osobnymi kontrolkami `TopBar`, `BottomBar`, `MapModeSelector`, `RegionInfoPanel` i `StatusOverlay`. `themes/nations_at_play.tres` definiuje granatowe powierzchnie, złoty stan aktywny, przyciski z obrysem fokusu oraz warianty etykiet. Domyślna czcionka Godota obsługuje polskie znaki i działa offline. Nazwa gry ma 21 px, nazwa regionu 28 px, główny odczyt 24 px, podstawowy tekst 15 px, nagłówki sekcji i informacje pomocnicze 13 px. Ikony SVG w `assets/ui` należą do projektu.

Górny pasek pobiera nazwę państwa z katalogu i datę z silnika symulacji. Data scenariusza jest niezależna od dat odniesienia danych. `SimulationRunner` włącza kontrolki po inicjalizacji i przekazuje intencje do [zegara](SIMULATION_CLOCK.md). Panel terytorium nadal korzysta z kontrolera selekcji i modelu prezentacji.

Górny pasek pokazuje budżet inwestycyjny państwa. Panel aktywnego województwa udostępnia wycenę i uruchomienie inwestycji oraz postęp zlecenia. Zmiana zaznaczenia zamyka formularz; dane i walidacja pochodzą z silnika, zgodnie z [opisem inwestycji](INFRASTRUCTURE_INVESTMENTS.md).

Przycisk **Dziennik** w górnym pasku i klawisz J otwierają historię ukończonych inwestycji. Szczegóły listy, jej filtrów i zachowania fokusu opisuje [architektura dziennika](EVENT_JOURNAL.md). Escape zamyka dziennik przed powrotem do menu gry. Skrót J jest pomijany, gdy fokus ma `LineEdit` lub `TextEdit`.

Menu gry otwierane przyciskiem „Menu” zawiera wznowienie oraz cztery sloty zapisu/odczytu. F5 zapisuje kampanię do szybkiego slotu, F9 otwiera potwierdzenie odczytu, a Escape zamyka kolejno potwierdzenie, okno zapisu, finanse i szczegóły regionu, po czym otwiera menu. Przy otwartym menu zegar, klawisze sterowania czasem, przyciski TopBar i interakcje mapy są zablokowane. Escape przywraca wcześniejszy stan zegara tylko wtedy, gdy aplikacja nie utraciła fokusu; po wczytaniu gra pozostaje w pauzie. Gdy plik główny jest uszkodzony, UI pokazuje metadane backupu i prosi o potwierdzenie odzyskiwania. Zapisy i odświeżanie UI opisuje [architektura zapisów](SAVE_GAME.md).

Wysokości pasków wynikają z bieżącego układu kontrolek i wyznaczają pionowe granice MapArea oraz panelu terytorium. Panel warstw po zwinięciu zachowuje oba tryby i chowa legendę. Legenda zajmuje wysokość treści do limitu dostępnego między paskami, a po osiągnięciu limitu jest przewijana. Aktualna szerokość selektora wyznacza lewą krawędź `get_camera_fit_rect()`. Otwarty panel terytorium zmniejsza szerokość MapArea. Kamera przy zmianie obszaru zachowuje logiczny zoom i punkt widoku w granicach dopuszczalnego przesunięcia. Etykiety uwzględniają prostokąty selektora, kompasu i ostrzeżenia w układzie MapArea. Dolny pasek skaluje linijkę z efektywnej skali kamery i pokazuje osobno jej mnożnik logiczny.

Brak opcjonalnych danych pokazuje ostrzeżenie pod nagłówkiem. Szczegóły są dostępne w dymku oraz logu. Przycisk × zwija ostrzeżenie, a przycisk „Ostrzeżenia” rozwija je ponownie. Błąd wymaganej geometrii wskazuje polecenie regeneracji.

## Stan pauzy i panel regionu

Przycisk zegara w górnym pasku pokazuje bieżący stan „W PAUZIE” albo „W BIEGU”; podpowiedź wskazuje działanie i skrót Space. Wybór prędkości, ręczny krok i przewijanie do wydarzenia aktualizują ten sam stan. Utrata fokusu zatrzymuje zegar.

Panel regionu rozdziela dane i ostatni raport inwestycji od akcji „Zleć inwestycję”. Raport ma bezpośredni odnośnik do dokładnego wpisu w dzienniku, a aktywna budowa pokazuje datę planowanego zakończenia i pozostałe dni. Zmiana regionu wraca do zakładki informacji. Zamykanie szczegółów Escape nie zmienia stanu zegara ani widoku kamery.

## Weryfikacja

```sh
godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd
godot --headless --path . --script res://tests/ui/run_save_game_integration_tests.gd
godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd -- --real
godot --path . --script res://tests/ui/run_game_hud_tests.gd -- --real --capture
```

Wariant `--capture` zapisuje też stan zakładki informacji i zakładki inwestycji dla 1600×900 i 1920×1080 w `artifacts/pr-84-region-info/`.

Wariant `--real` wymaga pełnego pakietu PRG z ADM2 i etykietami wygenerowanego zgodnie z instrukcją GIS. Wariant graficzny zapisuje dwanaście zrzutów `.godot/hud-*.png` dla 1600×900 i 1920×1080.

Zmień rozmiar uruchomionego okna. Przełącz tryb mapy przy otwartym panelu terytorium. Zwiń i rozwiń selektor przy 1× oraz przy 8×, użyj Home i sprawdź dopasowanie kraju. Przy opuszczonym zoomie przesuń mapę PPM i ŚPM. W trybie ludności przewiń legendę po zmniejszeniu wysokości okna. Wybierz warmińsko-mazurskie, wybierz kujawsko-pomorskie, zamknij panel przyciskiem × i otwórz go ponownie. Sprawdź Tab, Escape, pauzę, prędkości i ręczny krok. Utrata fokusu powinna zatrzymać zegar.

Regional migration is displayed in the region panel alongside the existing population value. The panel distinguishes “Brak zakończonego miesiąca” from missing population data and shows signed inflow, outflow and net balance after a month closes. The map keeps its existing population mode and refreshes it when residents move; migration does not rebuild geometry or reset selection.
