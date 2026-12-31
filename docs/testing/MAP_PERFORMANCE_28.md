# Profil wydajności mapy i kroku symulacji · #28

## Metoda

Profil mapy używa rzeczywistej sceny głównej z pakietem Europy PRG 2025, Godotem 4.8 i rendererem OpenGL Compatibility. Każdy profil zapisuje wersję, kartę graficzną, procesor, rozdzielczość, VSync, liczbę klatek, średnie FPS, 1% low, P95/P99 i najdłuższą klatkę. Rejestruje też pamięć alokowaną przez Godota, pamięć wideo, geometrię widoczną w danym LOD oraz koszt i liczbę kroków symulacji.

Tryb `comparison-panel` porównuje panel porównania zamknięty i otwarty przy tej samej migawce kampanii, skali 1,5× i prędkości zegara 4. Każdą konfigurację uruchamia trzy razy przy 1600×900 i 1920×1080. Pojedynczy przebieg trwa 8,5 s po 180 klatkach rozgrzewki i 60 klatkach stabilizacji. Oddzielny przypadek otwiera i zamyka porównanie co 2,5 s. Profil mierzy czas synchronicznej akcji otwarcia wraz z odświeżeniem oraz czasy klatek HUD. Czas `SimulationEngine.step()` w profilu GUI obejmuje synchroniczne listenery sygnałów, w tym odświeżenia UI. Czysty krok silnika bez grafiki mierzy osobny benchmark headless, bez odbiorców UI.

Uruchomienie na Windows z repozytorium i lokalnymi danymi mapy:

```powershell
& 'C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe' `
  --path . --script res://tests/map/profile_adm0_runtime.gd -- `
  --suite=comparison-panel --duration_ms=8500 `
  --revision=<sha> --output=res://artifacts/pr-28-map-performance/profile.jsonl
```

Wyniki są porównywane konfiguracja po konfiguracji przez `tools/map_performance_budget.py`. Próg regresji tego narzędzia wynosi 5% dla średnich FPS, 1% low, P95 i P99 oraz nie dopuszcza wzrostu liczby klatek dłuższych niż 50 ms. Zgłoszenie #28 wymaga zbadania regresji przekraczających 10%; próg narzędzia jest ostrzejszy.

Pamięć raportowana przez Godota to jego alokacje statyczne wraz z pamięcią wideo używaną przez renderer. Nie jest to pomiar całego systemowego working set procesu. Profil podaje stan fokusu okna, ponieważ profil FPS działający w tle może zostać ograniczony przez Windows.

## Wyniki porównania panelu

Baza `9809d927` na Windows, Godot `4.8.stable.steam.6b1d9928d`, AMD Ryzen 9 8940HX, NVIDIA GeForce RTX 5060 Laptop GPU, VSync 144 Hz. Przebiegi bazowe znajdują się w [comparison-panel-main.jsonl](../../artifacts/pr-28-map-performance/comparison-panel-main.jsonl). Profil obejmuje 18 przypadków.

| Widok | Panel | Średnie FPS, zakres 3 prób: przed → po | 1% low, mediana: przed → po | P95/P99 ms, mediana: przed → po | Maks. klatka ms, mediana: przed → po | Krok symulacji średni/maks. ms: przed → po | RAM Godota / VRAM po poprawce |
|---|---|---:|---:|---:|---:|---:|---:|
| 1600×900 | zamknięty | 144,08–144,19 → 144,09–144,18 | 140,7 → 138,6 | 6,98/7,11 → 7,02/7,22 | 7,96 → 8,35 | 0,568/0,697 → 0,610/0,746 | 207,5/45,2 MiB |
| 1600×900 | otwarty | 131,44–131,78 → 144,02–144,12 | 25,5 → 133,9 | 7,00/39,28 → 7,03/7,47 | 47,92 → 9,09 | 37,484/45,517 → 1,840/2,227 | 207,5/45,1 MiB |
| 1920×1080 | zamknięty | 144,08–144,15 → 144,09–144,14 | 139,3 → 138,2 | 6,99/7,18 → 7,02/7,24 | 8,82 → 7,93 | 0,559/0,806 → 0,588/0,771 | 209,4/52,0 MiB |
| 1920×1080 | otwarty | 131,59–131,83 → 144,09–144,13 | 25,0 → 137,5 | 7,04/40,07 → 7,01/7,28 | 44,50 → 8,16 | 37,447/40,419 → 1,801/2,137 | 209,4/52,0 MiB |

Wartości przed poprawką pochodzą z `comparison-panel-main.jsonl`, a po poprawce z `comparison-panel-after.jsonl`. FPS to zakres średnich z trzech prób. Pozostałe wartości czasu klatki i kroku są medianą trzech prób. Próg porównywarki przeszedł dla wszystkich sześciu grup: bez spadku FPS/1% low ani wzrostu P95/P99 powyżej 5% i bez nowych klatek powyżej 50 ms.

Odświeżenie panelu w scenariuszu otwierania trwało przed poprawką średnio 35,9–48,7 ms na próbę; maksimum wyniosło 57,4 ms. Po poprawce średnie wyniosły 2,01–4,04 ms, maksimum 6,06 ms. W scenariuszu powtarzanego otwierania i zamykania średni krok silnika spadł z 14,30–14,91 ms do 1,04–1,07 ms, a maksymalny z 37,90–43,69 ms do 1,89–2,28 ms. P99 klatki w obu rozdzielczościach wrócił z ok. 38–40 ms do 7,1–7,5 ms. Pamięć Godota i VRAM nie zmieniły się w sposób istotny.

Przy otwartym panelu dzienny sygnał daty przechodził po kolei przez każdy dzień trwania projektu dla głównej wyceny i wariantów. Zastąpiono tę pętlę dodawaniem daty w granicach miesięcy i lat. `DomainDate.add_days()` zachowuje obsługę lat przestępnych oraz odrzuca błędne daty i przepełnienie roku.

Profil po poprawce zapisuje `window_focused=true` dla każdej próby. Starszy profil bazowy nie zawierał pola fokusu, bo dodano je w tej zmianie; dlatego ta informacja nie może być bezpośrednio porównana w plikach JSONL.

## Walidacja

- `tools/map_performance_budget.py comparison-panel-main.jsonl comparison-panel-after.jsonl`: PASS dla wszystkich sześciu grup.
- `.venv\Scripts\python.exe -m unittest tests.python.test_map_performance_budget -v`: 8 testów, PASS.
- `.venv\Scripts\python.exe tools\run_tests.py --suite tests\map\run_map_lod_tests.gd`: 47 PASS, 0 FAIL.
- `.venv\Scripts\python.exe tools\run_tests.py`: 51 PASS, 0 FAIL, 0 SKIP; w tym 56 testów Pythona i 92 testy GIS. Headless import wyświetlił dwa znane ostrzeżenia startowe Windows o magazynie certyfikatów i `RichTextLabel`; import zakończył się kodem 0.
- Porównawczy profiler GUI działał na lokalnym pakiecie Europy PRG 2025 przy 1600×900 i 1920×1080.

## Istniejące LOD i uproszczenie geometrii

| Kryterium | Dowód w kodzie i testach |
|---|---|
| Nie rysuj naraz wszystkich szczegółowych granic | `MapRenderer.set_lod_zoom()` przełącza widoczność państw i ADM1. `Adm2BorderLayer.set_active_lod()` pokazuje najwyżej jeden cache granic powiatów. `tests/map/run_map_lod_tests.gd` sprawdza progi, histerezę i pojedynczy aktywny wariant. |
| Uprość geometrię mapy według skali | Import Europy zapisuje geometrie `lod0`, `lod1` i `lod2` z tolerancjami 20 000 m i 2 500 m oraz szczegółowym poziomem źródłowym. Importer granic ADM2 tworzy dwa współdzielone LOD z tolerancją do 200 m i 35 m. Walidacja sprawdza topologię, odchylenie i zgodność z pokryciem. |
| Mierz symulację niezależnie od FPS | Diagnostyka mierzy `SimulationEngine.step()` razem z synchronicznymi listenerami sygnałów w scenie GUI. `tests/simulation/benchmark_simulation_speed.gd` mierzy silnik bez HUD-u i nie traktuje harmonogramu delta jako FPS renderowania. |

## Bazowa trasa do porównań po #151

Punkt odniesienia zarejestrowano przed zmianami geometrii #151, na rewizji mapy `05080ce6c41b5b1eb24608eba9a35742325a908b`, z pakietem `europe-game-5.1.1-prg-2025`. Trasa obejmuje Europę → Polskę → Zalew Wiślany → Półwysep Helski → Tatry → Sudety. Dla każdego z 6 widoków wykonano 3 próby przy obu rozdzielczościach (36 wierszy w JSONL). Każda próba ustawia widok poprzednika, odczekuje 180 klatek rozgrzewki i 60 stabilizacyjnych, przełącza widok, odczekuje 60 klatek i mierzy 8,5 s.
Powtórzenie bazowej trasy:

```powershell
& 'C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe' `
  --path . --script res://tests/map/profile_adm0_runtime.gd -- `
  --suite=route --duration_ms=8500 --clock_speed=4 `
  --route_manifest=res://artifacts/pr-28-map-performance/map-route.json `
  --revision=05080ce6c41b5b1eb24608eba9a35742325a908b `
  --output=res://artifacts/pr-28-map-performance/map-route-baseline.jsonl
```

Ustawienia wspólne: geometria runtime, etykiety i ich wizualizacje włączone, panel porównania zamknięty, zegar działa na poziomie 4 (3 dni gry/s), stan warstw `baseline`, VSync 1. Okno było aktywne przy wszystkich próbach. Renderowanie używało Godot 4.8.stable.steam.6b1d9928d, OpenGL Compatibility (`opengl3`) i NVIDIA GeForce RTX 5060 Laptop GPU na AMD Ryzen 9 8940HX. Monitor miał 2560×1440 i 144 Hz. Próba zmiany okna z 1600×900 na 1920×1080 potwierdziła rozmiar okna i viewportu 1920×1080; obszar mapy zajmował 1600×836 po uwzględnieniu UI ([probe](../../artifacts/pr-28-map-performance/map-resolution-probe-resized.jsonl)). Godot nie mógł zapisać logu ani cache shaderów w `user://`; uruchomienia mimo to zakończyły się poprawnie. Rozgrzewka poprzedzała pomiary klatek.

| Widok | Rozdzielczość / zoom | FPS mediana (min–maks) | P95 ms mediana (min–maks) / P99 ms mediana (min–maks) | RAM Godota / VRAM MiB mediana (min–maks) | Koszt LOD synchroniczny ms mediana (min–maks) | LOD przed→po | Pierwsza klatka po przejściu ms mediana (min–maks) |
|---|---:|---:|---:|---:|---:|---:|---:|
| Europa | 1600×900, 1,0× | 144,18 (143,83–144,19) | 6,995 (6,988–7,002) / 7,265 (7,252–7,407) | 200,4 (198,1–200,4) / 46,1 (44,2–46,1) | 0,007 (0,007–0,008) | 0->0 | 6,437 (6,341–6,554) |
| Polska | 1600×900, 3,0× | 144,14 (144,09–144,15) | 6,992 (6,989–6,993) / 7,338 (7,274–7,346) | 200,4 (198,1–200,4) / 46,1 (44,3–46,1) | 0,007 (0,007–0,008) | 0->0 | 5,355 (5,153–5,461) |
| Zalew Wiślany | 1600×900, 4,5× | 144,13 (144,10–144,17) | 6,995 (6,990–6,997) / 7,410 (7,410–7,421) | 200,4 (198,7–200,4) / 46,1 (44,9–46,1) | 0,071 (0,067–129,212) | 0->1 | 5,293 (3,467–6,108) |
| Półwysep Helski | 1600×900, 6,0× | 144,13 (144,13–144,19) | 6,994 (6,991–7,017) / 7,360 (7,204–7,425) | 200,4 (198,7–200,4) / 46,1 (44,9–46,1) | 0,007 (0,007–0,008) | 1->1 | 5,662 (5,634–5,666) |
| Tatry | 1600×900, 9,0× | 144,15 (144,11–144,18) | 6,995 (6,994–6,996) / 7,419 (7,278–7,444) | 200,4 (200,3–200,4) / 46,1 (46,1–46,1) | 0,039 (0,024–413,307) | 1->2 | 5,088 (2,015–5,770) |
| Sudety | 1600×900, 5,0× | 144,15 (144,08–144,16) | 6,991 (6,991–6,992) / 7,274 (7,207–7,291) | 200,4 (200,4–200,4) / 46,1 (46,1–46,1) | 0,025 (0,023–0,025) | 2->1 | 5,345 (5,293–5,480) |
| Europa | 1920×1080, 1,0× | 144,13 (144,12–144,13) | 6,990 (6,985–7,002) / 7,439 (7,161–7,513) | 202,4 (202,4–202,4) / 53,0 (53,0–53,0) | 0,007 (0,007–0,008) | 0->0 | 6,400 (6,237–6,481) |
| Polska | 1920×1080, 3,0× | 144,10 (144,10–144,15) | 6,987 (6,986–6,990) / 7,292 (7,047–7,502) | 203,3 (203,3–203,3) / 53,8 (53,8–53,8) | 0,007 (0,007–0,007) | 0->0 | 6,785 (6,142–6,961) |
| Zalew Wiślany | 1920×1080, 4,5× | 144,13 (144,10–144,19) | 6,990 (6,990–6,990) / 7,295 (7,177–7,442) | 203,2 (203,2–203,2) / 53,7 (53,7–53,7) | 0,069 (0,066–0,101) | 0->1 | 5,336 (4,805–5,493) |
| Półwysep Helski | 1920×1080, 6,0× | 144,18 (144,12–144,19) | 6,994 (6,981–6,994) / 7,412 (7,023–7,535) | 203,2 (203,2–203,2) / 53,7 (53,7–53,7) | 0,008 (0,008–0,008) | 1->1 | 5,723 (5,559–5,781) |
| Tatry | 1920×1080, 9,0× | 144,13 (144,11–144,13) | 6,989 (6,989–6,993) / 7,257 (7,198–7,418) | 203,2 (203,2–203,2) / 53,7 (53,7–53,7) | 0,028 (0,024–0,028) | 1->2 | 5,784 (5,705–5,811) |
| Sudety | 1920×1080, 5,0× | 144,18 (144,18–144,19) | 6,991 (6,983–6,996) / 7,365 (7,249–7,390) | 203,3 (203,3–203,3) / 53,8 (53,8–53,8) | 0,029 (0,026–0,030) | 2->1 | 5,405 (5,302–5,534) |

RAM w tabeli to bieżąca alokacja statyczna Godota; maksimum procesu w tych przebiegach wyniosło 732,3 MiB. Koszt LOD mierzy wyłącznie synchroniczne wywołanie `set_lod_zoom`; ustawienie kamery i czas pierwszej klatki zapisano osobno. Trasa nie przełącza dekoracyjnych ani nowych warstw geograficznych.

Pierwsze wejście w niezaładowany LOD buduje cache `ArrayMesh` synchronicznie. W pierwszej trasie przy 1600×900 zmiana 0→1 trwała 129,212 ms, a 1→2 413,307 ms. W dodatkowym świeżym procesie 1920×1080 odpowiednio 124,012 ms i 399,752 ms. Po zbudowaniu cache kolejne przejścia mierzyły około 0,03–0,1 ms. Te skoki wystąpiły przed rozpoczęciem zbierania klatek dla danego widoku, więc P95/P99 w tabeli opisują ustalony stan i ich nie obejmują. Dodatkowy log zimnego cache jest w [map-route-cold-cache-1920.jsonl](../../artifacts/pr-28-map-performance/map-route-cold-cache-1920.jsonl); odtworzony środek kamery różnił się od zapisu o mniej niż 0,001 jednostki mapy.

Czas ładowania oznacza czas od utworzenia sceny głównej do gotowości danych mapy. Zebrano go w trzech niezależnych uruchomieniach dla każdej rozdzielczości:

| Rozdzielczość | Trzy pomiary ms | Mediana i zakres ms |
|---|---:|---:|
| 1600×900 | 7874,570, 7839,878, 7794,773 | 7839,878 ms (7794,773–7874,570) |
| 1920×1080 | 7685,352, 7573,865, 7636,680 | 7636,680 ms (7573,865–7685,352) |

Pozycje trasy zapisano w [manifeście](../../artifacts/pr-28-map-performance/map-route.json). Oprócz semantycznych kotwic EPSG:3035 manifest przechowuje rzeczywisty środek kamery, zoom i pozycję `MapCameraState` dla każdego widoku i rozdzielczości. Po zmianie geometrii profiler odtwarza środek projekcyjny przez origin nowego pakietu danych; nie wyznacza ponownie kotwic z nowych bboxów. Surowe przebiegi są w [map-route-baseline.jsonl](../../artifacts/pr-28-map-performance/map-route-baseline.jsonl), a podsumowanie w [map-route-summary.json](../../artifacts/pr-28-map-performance/map-route-summary.json).

### Czas czystej symulacji i krok z UI

`simulation_step_ui_inclusive_mean_ms` i `simulation_step_ui_inclusive_max_ms` z profilu GUI obejmują `SimulationEngine.step()` oraz synchroniczne listenery podłączone do sygnałów, w tym odświeżenia UI. To nie jest czysty czas silnika. Niezależny benchmark headless tworzy silnik bez HUD-u i mierzy bezpośrednio `engine.step()`; nie raportuje renderowanego FPS. W trzech próbach przy 16 regionach zwykły dzień trwał medianowo 0,327 ms (0,283–0,356), zamknięcie miesiąca 1,835 ms (1,694–2,176), a roku 2,165 ms (2,112–3,035). Przy 380 regionach mediany zamknięcia miesiąca i roku wyniosły 135,750 ms i 148,220 ms. Pełne przebiegi są w [simulation-headless-baseline.txt](../../artifacts/pr-28-map-performance/simulation-headless-baseline.txt).

### Scenariusze 32 i 48 inwestycji

Benchmark `benchmark_save_stall.gd` wykonano trzykrotnie dla każdej skali, headless, przy 3 dniach gry/s. Każdy przebieg obejmuje 48 projektów rozłożonych na rundy w 16 regionach; limit modelu to 16 aktywnych naraz. Checkpoint po 32 ukończeniach zachowuje też 16 aktywnych projektów, a po 48 ukończeniach zapis/odczyt zachowuje datę, budżet i 48 unikalnych raportów. Wariant LARGE używa kontraktu 500 mln PLN/180 dni, SMALL 50 mln PLN/30 dni.

| Skala | Zapis checkpointu 32 ms, mediana (zakres) | Zapis po 48 ms, mediana (zakres) | Odczyt po 48 ms, mediana (zakres) | Maks. krok symulacji ms, mediana (zakres) | Maks. odświeżenie partii raportów UI ms, mediana (zakres) |
|---|---:|---:|---:|---:|---:|
| SMALL | 64,475 (62,888–73,286) | 77,842 (76,246–84,290) | 71,263 (70,584–71,434) | 9,416 (9,368–9,470) | 1,327 (1,276–1,338) |
| LARGE | 91,193 (90,104–97,567) | 77,103 (73,999–95,008) | 71,186 (70,591–73,923) | 10,152 (8,919–11,561) | 1,403 (1,298–2,209) |

Wersja LARGE ujawniła niespójny fixture finansowy: dodatkowe saldo budżetu nie było dopisywane do początkowego salda akumulatora rocznego. Fixture aktualizuje teraz oba rejestry, zgodnie z kontraktem silnika. Obie skale przeszły trzy przebiegi, w tym zapis i odtworzenie checkpointu oraz 48 raportów końcowych. Logi: [SMALL](../../artifacts/pr-28-map-performance/investment-save-stall-small.log), [LARGE](../../artifacts/pr-28-map-performance/investment-save-stall-large.log).

## Dalszy zakres pomiarów M3

Aktualna trasa obejmuje geometrię po #151 i implementację mapy z rewizji pomiarowej `74767bcf0e016ea12309967ecd8cbd929f303f77`. Nie porównuję jej wyników bezpośrednio ze starszym pakietem `europe-game-5.1.1-prg-2025` sprzed #151, bo identyfikator i SHA geometrii się różnią. #195 i #208 nadal pozostają otwarte; po ich integracji trzeba ponownie zmierzyć każdą warstwę dekoracyjną oraz wszystkie warstwy razem, z tym samym pakietem danych i ustawieniami. #28 pozostaje otwarte do tej części.

Porównywarka grupuje środki kamery EPSG:3035 z precyzją 1 mm. Rekord trasy zapisuje współrzędne widoku docelowego i poprzedzającego przejście. Test automatyczny porównuje rekord bazowy Polski 1920×1080 z rzeczywistym rekordem Polski z dodatkowego przebiegu odtworzenia zimnego cache; nie wykonuje ponownie pełnej trasy.

### Aktualna trasa mapy po #223

Pełną trasę wykonano w trzech świeżych procesach na każdą rozdzielczość. Każdy przebieg ma 35 punktów, 180 klatek rozgrzewki, 60 stabilizacyjnych przed i po zmianie widoku oraz 8,5 s pomiaru na punkt. Trasa obejmuje Europę, Polskę, PL–DE–CZ, Mierzeję Wiślaną, Hel, Tatry, Sudety, Monako i Islandię (bez ADM1), pięć cykli progowych 3,0↔4,5 i pięć cykli 5,0↔9,0, ruch panoramujący Europę, przybliżenie Polski oraz tryby administracyjny, populacji, zmiany populacji i kontroli terytorialnej. Wyniki mierzą ustalony stan po przejściu, a pomiar synchronizacji LOD zapisuje się osobno.

Wspólne środowisko: rewizja `74767bcf0e016ea12309967ecd8cbd929f303f77`, Windows, Godot `4.8.stable.steam.6b1d9928d`, OpenGL Compatibility (`opengl3`), AMD Ryzen 9 8940HX, NVIDIA GeForce RTX 5060 Laptop GPU, VSync 144 Hz, aktywne okno. Obie rozdzielczości miały 3 niezależne przebiegi. Identyfikator danych to `prg-pl-2025+natural-earth-europe-5.1.1`; SHA-256 geometrii `934704eca03b6455c6d369a7c6a6b44f102c3230a68efa87fc4caa9e06d02307`, siatki `ab43671f9139239cc4746b92ce1590de2db9b613fa733cf52c6bbea2a3009aae`, kontekstu `98cc71198854f31d5b0f741056c2ebb4606e080fc2dac125776ce93c16e72526`, etykiet `763aae1ad642f0b1591c77431802a7ce7d461f96c61ebf7111e7a95bb6cc4530`.

| Rozdzielczość | Gotowość mapy ms, mediana (zakres) | I/O / JSON / dekodowanie siatki ms, mediany | Budowa sceny / renderer ms, mediany | FPS, mediana (zakres 3 prób) | 1% low FPS, mediana (zakres) | P95 / P99 ms, mediany | Maks. klatka w trasie ms, mediana (zakres) | Klatki >50 ms | RAM statyczny Godota max / VRAM MiB |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1600×900 | 4111,635 (4088,306–4397,993) | 131,406 / 193,263 / 582,053 | 2537,490 / 1941,237 | 144,096 (144,052–144,139) | 136,893 (134,372–137,118) | 6,987 / 7,305 | 25,528 (15,325–26,325) | 0 | 758,7 / 50,5 |
| 1920×1080 | 4135,737 (4092,230–4143,448) | 131,034 / 189,538 / 567,288 | 2562,547 / 1960,760 | 144,124 (144,119–144,126) | 138,122 (137,646–138,160) | 6,978 / 7,240 | 22,418 (14,871–22,418) | 0 | 751,3 / 90,9 |

`Gotowość mapy` to pełny czas od utworzenia sceny do danych gotowych. Pierwsza klatka interaktywna trwała medianowo 3,947 ms przy 1600×900 i 2,072 ms przy 1920×1080. Triangulacja runtime wyniosła 0 ms; scena korzysta z prekomputowanej paczki siatek. `Budowa renderera` jest zawarta w `budowie sceny`, więc wartości tych etapów nie sumują się do całkowitego czasu gotowości. W każdej trasie załadowano 375 powierzchni geometrii, 338 535 trójkątów i 1 206 719 wierzchołków oraz 89 instancji kontekstu, 23 132 trójkąty i 69 396 wierzchołków. Cztery główne pliki źródłowe geometrii, siatek, kontekstu i etykiet zajmują 32 507 129 B; wszystkie 11 plików w katalogu danych zajmują 53 340 135 B. To rozmiar danych źródłowych, nie eksportowanego PCK. Liczniki Godota nie są systemowym working set procesu.

Nowa trasa spełnia lokalny cel gotowości poniżej 5 s i przekracza cel 60 FPS; w zarejestrowanych klatkach nie było przekroczeń 50 ms. Nie wyczyszczono systemowego cache plików, więc świeży proces daje zimny cache aplikacji, ale nie gwarantuje zimnego cache dysku. Nie wykonano próby na słabszym sprzęcie. Przełączanie warstw dekoracyjnych i wszystkich warstw naraz pozostaje pominięte do integracji #195/#208. Pamięć statyczna Godota obejmuje całą grę, a nie samą mapę; profil nie odczytuje systemowego working set procesu.

Między trzema próbami tej samej rewizji mediana FPS różni się najwyżej o 0,23% (1600×900) i 0,18% (1920×1080), a P95 o 0,96% i 0,67%. Per-widokowe 1% low/P99 mają większy rozrzut: maksymalnie 7,38%/7,22% przy 1600×900 i 5,91%/5,58% przy 1920×1080. Żaden odchył per-widokowy nie przekroczył 10%. Porównywarka z progiem 5% oznacza część tych różnic między niezależnymi próbami; to nie jest porównanie regresji między rewizjami. Starszego pomiaru sprzed #151 nie używam jako porównywalnej bazy, bo zmieniły się identyfikator i SHA pakietu danych.

| Przejście LOD | Liczba na przebieg | 1600×900, mediana ms / maksimum | 1920×1080, mediana ms / maksimum |
|---|---:|---:|---:|
| 0→1 | 8 | 0,369 / 0,464 | 0,361 / 0,720 |
| 1→0 | 5 | 0,022 / 0,040 | 0,022 / 0,025 |
| 1→2 | 6 | 0,022 / 0,028 | 0,022 / 0,033 |
| 2→1 | 6 | 0,022 / 0,031 | 0,022 / 0,026 |

Surowe dane: [manifest trasy](../../artifacts/pr-28-map-performance/map-route-m3-followup.json), [1600×900 przebieg 1](../../artifacts/pr-28-map-performance/map-route-m3-main-1600-1.jsonl), [przebieg 2](../../artifacts/pr-28-map-performance/map-route-m3-main-1600-2.jsonl), [przebieg 3](../../artifacts/pr-28-map-performance/map-route-m3-main-1600-3.jsonl), [1920×1080 przebieg 1](../../artifacts/pr-28-map-performance/map-route-m3-main-1920-1.jsonl), [przebieg 2](../../artifacts/pr-28-map-performance/map-route-m3-main-1920-2.jsonl), [przebieg 3](../../artifacts/pr-28-map-performance/map-route-m3-main-1920-3.jsonl).
