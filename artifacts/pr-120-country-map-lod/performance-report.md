# Profil ADM0 — PR #126 / zadanie #120

## Konfiguracja i metoda

- Godot 4.8.stable.steam, Windows, AMD Ryzen 9 8940HX (32 logiczne procesory), NVIDIA GeForce RTX 5060 Laptop GPU, sterownik 621.47, OpenGL 3.3 Compatibility.
- Monitor 2560×1440, VSync 144 Hz. Testowane okna: 1600×900 i 1920×1080.
- Profil bazowy uruchomiono z `origin/main` (`3f3d26f69206b6307d7756cf95e340853d5f3f74`) i tę samą wygenerowaną mapą co PR. Dane źródłowe nie były zmieniane.
- Macierz końcowa: 100 przypadków, 30 s pomiaru po 180 klatkach rozgrzewki i 60 klatkach stabilizacji. Obejmuje zoom 1,0×, 1,2×, 1,5×, 2,0× i 3,0×; mapę nieruchomą, pan, zoom, wybór państw i panele; czas zatrzymany i uruchomiony.
- Czas klatki mierzono każdą klatkę. Liczniki RenderingServer (GPU, CPU renderera, draw calls i prymitywy) pobierano co 10 klatek, ponieważ ich odczyt może sam zatrzymywać renderowanie. Profile powtórzeń `main`/PR mają po trzy 30-sekundowe przebiegi dla statycznej mapy i pan przy zoomie 1,0× i 1,5×, 1600×900, czas zatrzymany.

## Wynik pełnej macierzy PR

| Metryka | Wynik |
|---|---:|
| Przypadki / zmierzone klatki | 100 / 432 050 |
| Średnia FPS ze 100 przypadków | 144,00 (minimum 143,23) |
| Najniższe 1% low w przypadku | 127,57 FPS |
| Najgorsze p95 / p99 czasu klatki | 7,03 / 7,84 ms |
| Najdłuższa klatka | 51,09 ms |
| Klatki >16 ms / >50 ms | 13 / 2 w 6 przypadkach |
| Maks. main thread / próbkowany GPU | 3,82 / 1,88 ms |
| Maks. p99 draw calls / p95 prymitywów Canvas | 822 / 1 018 090 |
| Pełne układy etykiet / ukryte aktywne procesy | 252 / 0 |

Wszystkie przebiegi miały pełne 30 s. W aktywnym czasie gry każdy przypadek wykonał 30 kroków symulacji; przy pauzie liczba kroków wyniosła 0. Pan i zoom korzystają z pozycji etykiet zapisanych w przestrzeni mapy; pełny układ nie jest uruchamiany w każdej klatce.

## Porównanie z `main`

Poniżej FPS to średnia z trzech powtórzeń. P99 i maksimum podają najgorszy z trzech przebiegów, a liczba klatek >16 ms jest sumą powtórzeń.

| Zoom / scenariusz | `main`: FPS / p99 / max / >16 ms | PR: FPS / p99 / max / >16 ms |
|---|---:|---:|
| 1,0×, statyczna | 143,94 / 7,70 / 30,18 ms / 2 | 144,03 / 7,70 / 13,23 ms / 0 |
| 1,0×, pan | 144,03 / 7,70 / 13,95 ms / 0 | 143,53 / 9,60 / 69,24 ms / 7 |
| 1,5×, statyczna | 143,74 / 8,19 / 34,78 ms / 8 | 142,54 / 10,93 / 149,98 ms / 24 |
| 1,5×, pan | 144,04 / 7,63 / 13,64 ms / 0 | 144,03 / 7,59 / 13,99 ms / 0 |

Ekstremalny przebieg PR przy 1,5× był pojedynczym skupiskiem przerw: callback etykiet miał 0 ms, maksimum odstępu głównej pętli wyniosło 76,17 ms, a fazy renderowania 141,59 ms. Dodatkowe 30 s statycznego pomiaru 1,5× zakończyło się maksimum 15,73 ms i bez klatek ponad 16 ms. Zdarzenie jest więc niepowtarzalne w zebranych powtórzeniach i nie wskazuje na ponowne układanie etykiet, ale pozostaje niewyjaśnionym długim ogonem renderowania/systemu. Nie przedstawiam go jako usuniętego problemu.

## Diagnoza i zakres poprawki

Wczesne krótkie profile wykazały koszt geometrii kraju liczony przy zmianach kamery i ponowne układanie etykiet, w tym przebiegi pan z etykietami przekraczające 450 ms. Odczyty RenderingServer wykonywane wówczas każdą klatkę zniekształcały pomiar, więc nie używam tamtych czasów jako bezpośredniego porównania. Po korekcie profilera i buforowaniu etykiet pełna macierz ma p99 poniżej 8 ms; rzadkie wolne klatki nie korelują z callbackiem etykiet. Ukryte warstwy nie mają aktywnych procesów.

Wczesna diagnostyka wariantów etykiet i geometrii trwała 1 s na przypadek i służy wyłącznie do identyfikacji kosztów, nie jako dowód kryterium 30 s. Pełna końcowa macierz używała runtime LOD z etykietami włączonymi; wartości z 1-sekundowych wariantów „pełna/uproszczona” nie są porównywalne z przebiegami 30 s.

Zmiany renderują uproszczoną geometrię na ADM0, przełączają z powrotem dokładną geometrię dla poziomów administracyjnych i nie zmieniają źródłowych danych geograficznych, regionów symulacji ani formatu zapisów.

## Surowe wyniki

- `core-30s-final-v7.jsonl` — pełna macierz 100 × 30 s.
- `main-repeats-sampled.jsonl` i `pr-repeats-sampled.jsonl` — porównanie po 12 × 30 s.
- `pr-static15-followup-1.jsonl` — dodatkowy 30-sekundowy przebieg bez klatek >16 ms.
- `isolation-smoke.jsonl`, `geometry-full-smoke.jsonl`, `geometry-simplified-smoke.jsonl` — krótkie sondy diagnostyczne, nie kryterium akceptacji.

## Testy i ograniczenia

- Po ostatniej zmianie: test etykiet mapy 152/152 oraz graficzny test rzeczywistej mapy 143/143 przy 1600×900 i 1920×1080.
- Końcowe `tools/run_tests.py --benchmarks` lokalnie przerwano po błędzie dostępu Godota do systemowego magazynu certyfikatów i długotrwałym procesie testowym. Ten przebieg nie jest oznaczony jako zaliczony. Wcześniejszy pełny przebieg offline miał 36/36 zaliczonych testów; wymagane potwierdzenie finalnej rewizji zapewni kontrola CI po pushu.
- Zaktualizowane zrzuty widoku ADM0, wyboru Polski, ADM1 i miast są w tym katalogu artefaktów.
