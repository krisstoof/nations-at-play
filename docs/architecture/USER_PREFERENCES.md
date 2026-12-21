# Preferencje użytkownika

## Zakres i zapis

`UserPreferences` przechowuje preferencje poza kampanią w `user://user_preferences.cfg`. Plik zawiera ustawienia ekranu i grafiki, mapy, sterowania oraz automatycznych pauz. Żaden z tych pól nie należy do `SaveGameSnapshot`, fingerprintu ani stanu symulacji. Ustawienia są wczytywane przy uruchomieniu, więc obowiązują w menu głównym i w każdej kampanii.

Przy braku pliku używane są wartości domyślne. Niepoprawny plik albo pole pozostawia bezpieczną wartość domyślną i wyświetla komunikat w ustawieniach; nie blokuje startu gry. Zmiana pojedynczej preferencji jest zapisywana od razu. Operacje, które nie zapiszą się poprawnie, przywracają poprzednią wartość w pamięci.

## Ekran

Ustawienia obejmują tryb okna, rozdzielczość okna, VSync, limit FPS, skalę interfejsu i filtrowanie tekstur. Rozdzielczości okna są ograniczone do rozmiarów mieszczących się na aktualnym ekranie. Pełny ekran używa bieżącego natywnego rozmiaru monitora, a tryb bezramkowy zajmuje cały ekran.

Zmiana trybu lub rozdzielczości najpierw działa jako podgląd. Przez 15 sekund gracz może ją zachować albo cofnąć. Timer działa również przy zapauzowanej kampanii. Po upływie czasu okno wraca do ostatniego potwierdzonego trybu i rozmiaru. Ustawienia są zatwierdzane w pliku dopiero po potwierdzeniu podglądu.

Filtrowanie tekstur udostępnia wariant liniowy i najbliższego piksela. Pozostałe efekty jakości obrazu nie są pokazywane, jeśli aktualny renderer ich nie obsługuje.

## Mapa, sterowanie i pauzy

Widoczność etykiet, efekty mapy i animacje są ustawieniami prezentacji. Domyślne skróty można zmienić w zakładce Sterowanie. Jedno działanie może mieć jeden klawisz, a zajęte lub zastrzeżone klawisze są odrzucane z komunikatem; Escape anuluje przechwytywanie. Tekst wpisywany w polu edycji nie uruchamia akcji mapy ani symulacji.

Automatyczne pauzy dotyczą utraty fokusu, ukończenia inwestycji i rozpoczęcia nowego miesiąca. Każdy typ jest niezależnie włączany. Przywracanie wszystkich wartości wymaga potwierdzenia; skróty mają też osobny przycisk przywracania.

## Weryfikacja

Test `tests/settings/run_user_preferences_tests.gd` sprawdza wartości domyślne, zapis i ponowne wczytanie przez nowy obiekt, walidację konfliktów skrótów, aktywny `InputMap`, reset oraz bezpieczny odczyt uszkodzonej konfiguracji. Test przepływu UI sprawdza zakładki Ekran, Mapa, Sterowanie i Pauzy, potwierdzanie oraz cofanie podglądu trybu ekranu, zachowanie preferencji przy wczytaniu innego zapisu kampanii, a także obecność skrótów i typów pauz.
