# Nawigacja HUD · #182

## Zakres

Górny pasek zachowuje datę, nazwę państwa, finanse i prognozę oraz sterowanie zegarem. Przycisk **Panele** znajduje się w lewej grupie przy nazwie państwa. Otwiera kompaktowe menu o szerokości około 340 px przy skali 1,0, podzielone na państwo, regiony i raporty. Nagłówki i wiersze mają wspólne krawędzie, a panel zachowuje równe marginesy po 12 px. Tekst pozycji zaczyna się na wspólnej osi. **Menu gry** pozostaje po prawej stronie.

Cele rozwoju, ocena polityki, inwestycje, porównanie regionów i dziennik otwierają dotychczasowe panele. Aktywne inwestycje pokazują licznik na przycisku i w wierszu menu. Gdy istnieje nadchodzące zakończenie inwestycji, wiersz dziennika pokazuje liczbę oraz datę w podpowiedzi. Skrót J nadal otwiera dziennik.

Menu zamyka się po wyborze pozycji, kliknięciu poza nim i Escape. Obsługa kliknięcia poza menu kończy zdarzenie wejściowe w `_input`, więc nie trafia ono do mapy. Escape zamyka menu przed pozostałymi warstwami modalnymi. Sterowanie czasem i skróty mapy zachowują dotychczasową kolejność obsługi.

## Porównanie układu

Porównanie używa tej samej kamery, okna i syntetycznego fixture mapy. Przy 1600×900 i skali 1,0 bezpośrednie przyciski paneli od **Dziennik** do **Polityka** zajmowały około 369 px. Przycisk **Panele** zajmuje około 111 px, czyli o około 258 px mniej. Dostęp do panelu wymaga teraz dwóch kliknięć zamiast jednego. Menu gry nadal otwiera się jednym kliknięciem.

| Widok | Przed zmianą | Pasek po zmianie | Rozwinięte menu |
| --- | --- | --- | --- |
| 1600×900 · 0,8 | [PNG](../../artifacts/pr-182-hud-navigation/before/hud-1600x900-ui-0.8.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/hud-1600x900-ui-0.8.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/panels-1600x900-ui-0.8.png) |
| 1600×900 · 1,0 | [PNG](../../artifacts/pr-182-hud-navigation/before/hud-1600x900-ui-1.0.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/hud-1600x900-ui-1.0.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/panels-1600x900-ui-1.0.png) |
| 1600×900 · 1,2 | [PNG](../../artifacts/pr-182-hud-navigation/before/hud-1600x900-ui-1.2.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/hud-1600x900-ui-1.2.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/panels-1600x900-ui-1.2.png) |
| 1920×1080 · 0,8 | [PNG](../../artifacts/pr-182-hud-navigation/before/hud-1920x1080-ui-0.8.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/hud-1920x1080-ui-0.8.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/panels-1920x1080-ui-0.8.png) |
| 1920×1080 · 1,0 | [PNG](../../artifacts/pr-182-hud-navigation/before/hud-1920x1080-ui-1.0.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/hud-1920x1080-ui-1.0.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/panels-1920x1080-ui-1.0.png) |
| 1920×1080 · 1,2 | [PNG](../../artifacts/pr-182-hud-navigation/before/hud-1920x1080-ui-1.2.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/hud-1920x1080-ui-1.2.png) | [PNG](../../artifacts/pr-182-hud-navigation/after/panels-1920x1080-ui-1.2.png) |

## Weryfikacja

`tests/ui/run_hud_navigation_tests.gd` sprawdza widoczność i kolizje kontrolek, położenie po lewej, rozmiar rozwijanego menu, liczniki, status celu rozwoju, tooltip oceny polityki, Escape, klik poza menu, brak zmiany selekcji lub kamery, J, Space oraz rzeczywiste kliknięcie przycisku i pozycji menu. Używa `Viewport.push_input` na fixture testowym.

Widoki używają syntetycznej geometrii testowej, więc nie są zrzutami kampanii z lokalnych danych GIS. Nie wykonywano ręcznego testu myszą w uruchomionej kampanii.
