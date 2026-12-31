# Pomiar wydajności mapy — zadanie #28

Raport wygenerowany automatycznie przez `tools/map_performance_report.py` z surowych plików JSONL wskazanych w sekcji źródeł. Statystyki stabilnych klatek i przejść są liczone osobno.

## Wyniki według rozdzielczości

| Rozdzielczość | Przebiegi | Wiersze | Powierzchnie początkowe | Maks. powierzchnie | Mediana FPS stabilnego | Mediana P95 klatki | Mediana P99 klatki | Mediana maks. klatki na przebieg | Zatrzymania stabilne >50 ms | Zatrzymania przejść >50 ms | Cel 60 FPS |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 1600x900 | 3 | 108 | 375 | 544 | 144.119 | 6.992 ms | 7.361 ms | 18.857 ms | 4 | 3 | FAIL |
| 1920x1080 | 3 | 108 | 375 | 544 | 144.115 | 6.988 ms | 7.210 ms | 16.679 ms | 0 | 3 | FAIL |

## Start i pamięć

Czasy startu są liczone raz na surowy plik. Pamięć Godota oznacza pamięć statyczną silnika; VRAM to wartość raportowana przez renderer. Wartości szczytowe są liczone osobno dla każdego przebiegu.

| Rozdzielczość | Gotowość mapy | Pierwsza klatka interaktywna | Szczyt pamięci Godota przy starcie | Pamięć statyczna Godota, mediana | Szczyt pamięci Godota | Szczyt VRAM |
|---|---:|---:|---:|---:|---:|---:|
| 1600x900 | 4321.642 ms | 4.778 ms | 712.8 MiB | 263.6 MiB | 758.8 MiB | 50.5 MiB |
| 1920x1080 | 4157.081 ms | 3.225 ms | 713.8 MiB | 265.3 MiB | 751.4 MiB | 90.9 MiB |

## Wyniki stabilne historycznego przebiegu M3

Te surowe pomiary poprzedzają instrumentację przejść. Zatrzymań podczas przejść w nich nie mierzono, więc same nie potwierdzają celu płynności.

| Rozdzielczość | Przebiegi | Wiersze | Powierzchnie początkowe | Maks. powierzchnie | Mediana maks. klatki na przebieg | Zatrzymania stabilne >50 ms | Przejścia zmierzone |
|---|---:|---:|---:|---:|---:|---:|---|
| 1600x900 | 3 | 105 | 375 | 544 | 25.528 ms | 0 | nie |
| 1920x1080 | 3 | 105 | 375 | 544 | 14.996 ms | 0 | nie |

W historycznych wejściach brakuje pełnego pomiaru przejść; nie są one dowodem spełnienia celu płynności.

Źródła tej sekcji są wymienione w polu `historical_source_files` podsumowania JSON.

Powierzchnie geometrii: wartość początkowa opisuje pierwszy pomiar trasy; maksimum pochodzi z dowolnego wiersza przebiegu. Mediana maksymalnej klatki na przebieg jest medianą z maksimów obliczonych oddzielnie dla każdego surowego pliku.

## Przejście i stabilizacja

Przejście obejmuje synchroniczną zmianę widoku, LOD i przywrócenie kamery, a następnie oczekiwanie do pierwszej wyrenderowanej klatki. Pomiar stabilny zaczyna się po 60 klatkach stabilizacji. Zatrzymania przejścia nie są ukrywane w metrykach stabilnych.

| Rozdzielczość | Mediana przygotowania widoku źródłowego | Mediana zmiany widoku | Mediana zmiany LOD | Mediana przywrócenia kamery | Mediana pierwszej klatki | Mediana do pierwszego renderu | Maks. do pierwszego renderu | Zatrzymania >50 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1600x900 | 1666.577 ms | 1.301 ms | 0.022 ms | 0.938 ms | 5.574 ms | 6.876 ms | 2990.002 ms | 3 |
| 1920x1080 | 1666.599 ms | 1.393 ms | 0.022 ms | 1.027 ms | 5.474 ms | 6.880 ms | 2731.040 ms | 3 |

### Pierwsze i ponowne wejście do PL–DE–CZ

| Rozdzielczość | Faza ADM1 | Widok źródłowy | Próbki | Mediana camera restore | Maks. camera restore | Mediana pierwszej klatki | Mediana do pierwszego renderu | Zatrzymania >50 ms |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1600x900 | first-entry | poland | 3 | 2733.703 ms | 2979.735 ms | 5.184 ms | 2739.243 ms | 3 |
| 1600x900 | cached-repeat | map-mode-territorial-control | 3 | 1.359 ms | 1.397 ms | 4.707 ms | 6.854 ms | 0 |
| 1920x1080 | first-entry | poland | 3 | 2706.836 ms | 2723.366 ms | 5.159 ms | 2711.899 ms | 3 |
| 1920x1080 | cached-repeat | map-mode-territorial-control | 3 | 1.124 ms | 1.304 ms | 4.984 ms | 6.927 ms | 0 |

### Etapy ADM1 podczas przygotowania widoku źródłowego i przejść

| Rozdzielczość | Etap | Próbki | Mediana | Maksimum |
|---|---|---:|---:|
| 1600x900 | `adm1_geometry_build_ms` | 3 | 131.466 ms | 140.859 ms |
| 1600x900 | `adm1_geometry_decode_ms` | 3 | 29.809 ms | 30.712 ms |
| 1600x900 | `adm1_geometry_file_io_ms` | 3 | 21.727 ms | 23.410 ms |
| 1600x900 | `adm1_mesh_buffer_decode_ms` | 3 | 161.262 ms | 172.061 ms |
| 1600x900 | `adm1_mesh_decode_ms` | 3 | 180.076 ms | 192.725 ms |
| 1600x900 | `adm1_mesh_file_io_ms` | 3 | 24.080 ms | 26.206 ms |
| 1600x900 | `adm1_mesh_json_parse_ms` | 3 | 19.360 ms | 20.664 ms |
| 1600x900 | `adm1_mesh_validation_ms` | 3 | 5.511 ms | 6.086 ms |
| 1600x900 | `renderer_rebuild_ms` | 3 | 2040.813 ms | 2214.185 ms |
| 1920x1080 | `adm1_geometry_build_ms` | 3 | 126.158 ms | 128.908 ms |
| 1920x1080 | `adm1_geometry_decode_ms` | 3 | 27.555 ms | 27.895 ms |
| 1920x1080 | `adm1_geometry_file_io_ms` | 3 | 20.981 ms | 21.045 ms |
| 1920x1080 | `adm1_mesh_buffer_decode_ms` | 3 | 154.466 ms | 157.466 ms |
| 1920x1080 | `adm1_mesh_decode_ms` | 3 | 172.812 ms | 176.205 ms |
| 1920x1080 | `adm1_mesh_file_io_ms` | 3 | 22.812 ms | 23.295 ms |
| 1920x1080 | `adm1_mesh_json_parse_ms` | 3 | 18.346 ms | 18.739 ms |
| 1920x1080 | `adm1_mesh_validation_ms` | 3 | 4.723 ms | 5.016 ms |
| 1920x1080 | `renderer_rebuild_ms` | 3 | 2046.913 ms | 2058.414 ms |

## Benchmark inwestycji

| Skala | Koszt | Czas kontraktu | Poziom kampanii | Tempo kampanii | Maks. poziom | Maks. tempo | Przebiegi 32→48 | Wynik |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| SMALL | 50,000,000 PLN | 30 dni | 2 | 0.50 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |
| SMALL | 50,000,000 PLN | 30 dni | 4 | 3.00 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |
| LARGE | 500,000,000 PLN | 180 dni | 2 | 0.50 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |
| LARGE | 500,000,000 PLN | 180 dni | 4 | 3.00 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |

Zaliczone konfiguracje inwestycji: 4/4.
W przekazanych logach nie znaleziono tekstu błędu `user://C:`.

## Diagnoza i decyzja o #207

Profil zapisuje osobno odczyt indeksu/geometrii ADM1, dekodowanie JSON i buforów siatek, budowę geometrii, przebudowę renderera, przygotowanie widoku źródłowego, synchroniczne przejście, LOD, kamerę i pierwszą wyrenderowaną klatkę.

| Rozdzielczość | Renderer rebuild, pierwsze wejście | Geometria ADM1: odczyt / dekodowanie / budowa | Siatki ADM1: odczyt / dekodowanie | Pierwsze camera restore | Powtórne camera restore |
|---|---:|---:|---:|---:|---:|
| 1600x900 | 2040.813 ms | 21.727 ms / 29.809 ms / 131.466 ms | 24.080 ms / 180.076 ms | 2733.703 ms | 1.359 ms |
| 1920x1080 | 2046.913 ms | 20.981 ms / 27.555 ms / 126.158 ms | 22.812 ms / 172.812 ms | 2706.836 ms | 1.124 ms |

Wynik pierwszego wejścia i powtórnego wejścia wynika z załadowanych identyfikatorów ADM1 przed i po przejściu; widoki źródłowe są mierzone oddzielnie. Najwyższa mediana zmierzonego etapu pierwszego wejścia to `renderer_rebuild_ms` (2046.913 ms).

Dane zawierają 6 zatrzymań przejścia ponad 50 ms; #207 pozostaje uzasadnionym oddzielnym zadaniem diagnostyczno-optymalizacyjnym. #28 dostarcza pomiar bez implementowania #207 ani #206. Cel płynności jest zaliczony tylko wtedy, gdy kompletne pomiary stabilizacji i przejść nie wykazują zatrzymań ponad 50 ms.

## Ograniczenia porównywalności historycznej

Starsze pliki nie zawierają pełnych hashy indeksu i zasobów ADM1 ani konfiguracji reliefu. Porównywarka zachowuje ich odczyt, oznacza te braki ostrzeżeniem i nie traktuje ich jako dowodu zgodności konfiguracji. Porównanie z różnym stanem reliefu albo niezgodnym pakietem danych jest odrzucane.

## Źródła surowe

- `map-route-review-1600-1.jsonl`
- `map-route-review-1600-2.jsonl`
- `map-route-review-1600-3.jsonl`
- `map-route-review-1920-1.jsonl`
- `map-route-review-1920-2.jsonl`
- `map-route-review-1920-3.jsonl`

Źródła historyczne:
- `map-route-m3-main-1600-1.jsonl`
- `map-route-m3-main-1600-2.jsonl`
- `map-route-m3-main-1600-3.jsonl`
- `map-route-m3-main-1920-1.jsonl`
- `map-route-m3-main-1920-2.jsonl`
- `map-route-m3-main-1920-3.jsonl`

Podsumowanie maszynowe: `artifacts/pr-28-map-performance/map-route-review-summary.json`.
