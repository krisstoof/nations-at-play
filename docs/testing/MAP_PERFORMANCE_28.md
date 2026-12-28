# Profil wydajności mapy i kroku symulacji · #28

## Metoda

Profil mapy używa rzeczywistej sceny głównej z pakietem Europy PRG 2025, Godotem 4.8 i rendererem OpenGL Compatibility. Każdy profil zapisuje wersję, kartę graficzną, procesor, rozdzielczość, VSync, liczbę klatek, średnie FPS, 1% low, P95/P99 i najdłuższą klatkę. Rejestruje też pamięć alokowaną przez Godota, pamięć wideo, geometrię widoczną w danym LOD oraz koszt i liczbę kroków symulacji.

Tryb `comparison-panel` porównuje panel porównania zamknięty i otwarty przy tej samej migawce kampanii, skali 1,5× i prędkości zegara 4. Każdą konfigurację uruchamia trzy razy przy 1600×900 i 1920×1080. Pojedynczy przebieg trwa 8,5 s po 180 klatkach rozgrzewki i 120 klatkach stabilizacji. Oddzielny przypadek otwiera i zamyka porównanie co 2,5 s. Profil mierzy czas synchronicznej akcji otwarcia wraz z odświeżeniem, czas samego `SimulationEngine.step()` oraz czasy klatek HUD osobno.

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
| Mierz symulację niezależnie od FPS | Diagnostyka `SimulationEngine.step()` mierzy zegarem mikrosekundowym czas samego kroku. Profiler mapy zapisuje te wartości obok czasu klatki HUD. `tests/simulation/benchmark_simulation_speed.gd` podaje osobne wyniki headless i nie traktuje harmonogramu delta jako FPS renderowania. |

## Dalszy zakres pomiarów M3

Trasa widoków z Europą, Polską, Zalewem Wiślanym/Mierzeją Wiślaną i Tatrami/Sudetami oraz pomiar każdej dekoracyjnej warstwy pozostają częścią odbioru po wdrożeniu #151 i #191–#195. Te zgłoszenia są otwarte. Profil bazowy mapy #120 i pomiary ruchu kamery #147 pozostają referencją dla tej pracy. Pełny zestaw włączony/wyłączony należy mierzyć na tym samym SHA z tym samym pakietem danych, trasą kamery, zoomem i ustawieniami UI.
