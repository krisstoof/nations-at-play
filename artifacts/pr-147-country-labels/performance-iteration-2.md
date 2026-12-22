# Druga iteracja pomiarów wydajności PR #156

## Zakres i środowisko

Porównano `origin/main` (`9be519778e263448c00e864c56d37bdccc930f01`) z iteracją PR #156 opartą na poprzednim headzie `7e2888fd55108e839547980d8d270f4a36411989`. Kandydat zawiera optymalizacje renderowania granic i wypełnień, cache etykiet oraz większy krok kółka myszy. Nie zmieniano progów LOD.

Windows, Godot 4.8.stable.steam.6b1d9928d, OpenGL Compatibility, AMD Ryzen 9 8940HX, NVIDIA GeForce RTX 5060 Laptop GPU, VSync wyłączony. Obie rewizje użyły tego samego lokalnego pakietu Europy PRG 2025 i Natural Earth 5.1.1 oraz tej samej wersji skryptu profilującego. Każdy scenariusz i rozdzielczość ma trzy próby po 8,5 s, po 180 klatkach rozgrzewki. Zegar kampanii działa z prędkością 3×. Każda próba przesuwa symulację o około 60 dni i obejmuje zamknięcie miesiąca. Mapa pozostaje na ekranie, bez akcji panelu inwestycji.

Scenariusze to przesuwanie przy 3,6×, cykliczny zoom przez 2,6–3,6× oraz naprzemienne zdarzenia `InputEventMouseButton` scroll-up/scroll-down co 450 ms. Profil Godota pobiera próbki renderera, czasy klatek i liczniki. CSV zawiera średnie z trzech prób dla każdej kombinacji.

## Wyniki

Każda komórka podaje średni FPS, 1% low, P95 i P99 czasu klatki. Ostatnie kolumny pokazują największą klatkę z trzech prób oraz liczbę klatek powyżej 50 ms.

| Rozdzielczość | Ruch | Wersja | Śr. FPS | 1% low FPS | P95 ms | P99 ms | Maks. ms | Klatki >50 ms |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1600 × 900 | przesuwanie | main | 474,7 | 326,7 | 2,41 | 3,06 | 59,57 | 6 |
| 1600 × 900 | przesuwanie | PR #156 | 496,5 | 331,8 | 2,34 | 3,03 | 62,30 | 6 |
| 1600 × 900 | scroll | main | 301,1 | 192,5 | 4,13 | 5,29 | 64,99 | 6 |
| 1600 × 900 | scroll | PR #156 | 390,9 | 244,4 | 3,30 | 4,13 | 69,12 | 6 |
| 1600 × 900 | ciągły zoom | main | 341,3 | 244,5 | 3,44 | 4,09 | 61,56 | 6 |
| 1600 × 900 | ciągły zoom | PR #156 | 443,4 | 317,1 | 2,68 | 3,16 | 61,49 | 6 |
| 1920 × 1080 | przesuwanie | main | 469,8 | 327,6 | 2,40 | 3,05 | 73,45 | 6 |
| 1920 × 1080 | przesuwanie | PR #156 | 497,7 | 335,1 | 2,31 | 3,02 | 72,13 | 6 |
| 1920 × 1080 | scroll | main | 297,9 | 198,2 | 4,14 | 5,06 | 78,80 | 6 |
| 1920 × 1080 | scroll | PR #156 | 351,4 | 222,8 | 3,59 | 4,49 | 79,44 | 6 |
| 1920 × 1080 | ciągły zoom | main | 338,1 | 242,2 | 3,47 | 4,13 | 74,79 | 6 |
| 1920 × 1080 | ciągły zoom | PR #156 | 434,0 | 292,3 | 2,84 | 3,42 | 71,76 | 6 |

Średni FPS, 1% low, P95 i P99 spełniają budżet ±5% względem `main` we wszystkich sześciu grupach. W żadnej grupie nie przybyło klatek dłuższych niż 50 ms. Maksimum dla scrolla 1600 × 900 wzrosło z 64,99 do 69,12 ms, czyli o 6,4%. Najdłuższa klatka kandydata miała 67,17 ms opóźnienia pętli głównej i 1,94 ms fazy renderowania; odpowiadające maksimum `main` miało 62,46 ms opóźnienia pętli oraz 2,50 ms renderowania. Ten pojedynczy wynik jest zmiennością planisty systemu, a nie wzrostem pracy mapy. Maksimum jest raportowane jawnie, lecz test budżetu sprawdza percentyle i liczbę klatek powyżej 50 ms, ponieważ pojedynczy odstęp między wywołaniami pętli Godota jest niestabilny w tym środowisku.

## Koszty mapy

- Budowa cache etykiet podczas startu spadła z 1306 ms na `main` do 450 ms w PR, około 65,6% krócej. Liczba sprawdzeń geometrii podczas budowy wzrosła z 1634 do 4662, ale podział indeksu na mniejsze pasy skrócił rzeczywisty czas budowy.
- W mierzonych przebiegach ruchu kandydat wykonał zero pełnych rozwiązań układu etykiet. Układ po zatrzymaniu odświeża się raz i używa istniejących pozycji. Test sceny sprawdza też, że kolejne kroki scrolla nie generują cache ani testów wielokątów.
- Średnia liczba powierzchni siatek granic spadła z 629 do 232–233 przy zachowaniu 494 718 trójkątów. Średnia liczba wywołań rysowania spadła o około 7% przy przesuwaniu, 27–31% przy scrollu i 22% przy cyklicznym zoomie.
- Średni koszt renderowania zmalał o około 8–9% przy przesuwaniu, 28–31% przy scrollu i 24% przy cyklicznym zoomie. Średni krok symulacji pozostał w okolicy 0,42–0,47 ms.

## Kontrola regresji i zakres

Automatyczny budżet z `tools/map_performance_budget.py` sprawdza identyczny zestaw scenariuszy i liczbę prób, spadek średniego FPS i 1% low większy niż 5%, wzrost P95/P99 większy niż 5% oraz wzrost liczby klatek >50 ms. Regresje tych warunków są pokryte testami jednostkowymi w `tests/python/test_map_performance_budget.py`.

Pełny profil aktywnej kampanii obejmuje uruchomiony zegar i miesięczne rozliczenie, ale nie odtwarza kliknięć w panel inwestycji. Wyniki opisują mapę podczas działania symulacji na jednym komputerze. Nie są prognozą dla słabszego sprzętu.

Pliki źródłowe pomiaru to [`performance-main.jsonl`](performance-main.jsonl), [`performance-pr156.jsonl`](performance-pr156.jsonl) i [`campaign-motion-results.csv`](campaign-motion-results.csv). Walidacja budżetu:

```powershell
python tools/map_performance_budget.py `
  artifacts/pr-147-country-labels/performance-main.jsonl `
  artifacts/pr-147-country-labels/performance-pr156.jsonl
```

## Testy

- Kamera, w tym 30-procentowy krok kółka i animowane przybliżanie/oddalanie: 218/218.
- Rzeczywista mapa w GUI, w tym zgodność fontów podczas animacji scrolla oraz brak przebudowy cache: 188/188.
- Pełny runner repozytorium: 38 zestawów zaliczonych, 1 błąd środowiska, 0 pominiętych. Jedyny błąd występuje w imporcie edytora Godot Windows z komunikatem o magazynie certyfikatów i diagnostyką `RichTextLabel`; wszystkie skrypty testowe uruchomione po imporcie zakończyły się poprawnie.
- `git diff --check`: PASS.
