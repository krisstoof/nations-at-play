# Pomiar wydajności mapy — zadanie #28

Raport wygenerowany automatycznie przez `tools/map_performance_report.py` z surowych plików JSONL wskazanych w sekcji źródeł. Statystyki stabilnych klatek i przejść są liczone osobno.

## Wyniki według rozdzielczości

| Rozdzielczość | Przebiegi | Wiersze | Powierzchnie początkowe | Maks. powierzchnie | Mediana FPS stabilnego | Mediana P95 klatki | Mediana P99 klatki | Mediana maks. klatki na przebieg | Zatrzymania stabilne >50 ms | Zatrzymania przejść >50 ms | Cel 60 FPS |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 1600x900 | 3 | 108 | 375 | 544 | 144.107 | 6.994 ms | 7.356 ms | 29.304 ms | 9 | 3 | FAIL |
| 1920x1080 | 3 | 108 | 375 | 544 | 144.107 | 6.993 ms | 7.245 ms | 25.755 ms | 0 | 3 | FAIL |

## Wyniki stabilne historycznego przebiegu M3

Te surowe pomiary poprzedzają instrumentację przejść. Statystyki klatek pozostają porównywalne; zatrzymań podczas przejść w nich nie mierzono, więc same nie potwierdzają celu płynności.

| Rozdzielczość | Przebiegi | Wiersze | Powierzchnie początkowe | Maks. powierzchnie | Mediana maks. klatki na przebieg | Zatrzymania stabilne >50 ms | Przejścia zmierzone |
|---|---:|---:|---:|---:|---:|---:|---|
| 1600x900 | 3 | 105 | 375 | 544 | 25.528 ms | 0 | nie |
| 1920x1080 | 3 | 105 | 375 | 544 | 14.996 ms | 0 | nie |

Źródła tej sekcji są wymienione w polu `historical_source_files` podsumowania JSON.

Powierzchnie geometrii: wartość początkowa opisuje pierwszy pomiar trasy; maksimum pochodzi z dowolnego wiersza przebiegu. Mediana maksymalnej klatki na przebieg jest medianą z maksimów obliczonych oddzielnie dla każdego surowego pliku.

## Przejście i stabilizacja

Przejście obejmuje synchroniczną zmianę widoku, LOD i przywrócenie kamery, a następnie oczekiwanie do pierwszej wyrenderowanej klatki. Pomiar stabilny zaczyna się po 60 klatkach stabilizacji. Zatrzymania przejścia nie są ukrywane w metrykach stabilnych.

| Rozdzielczość | Mediana przygotowania widoku źródłowego | Mediana zmiany widoku | Mediana zmiany LOD | Mediana przywrócenia kamery | Mediana pierwszej klatki | Mediana do pierwszego renderu | Maks. do pierwszego renderu | Zatrzymania >50 ms |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 1600x900 | 1666.582 ms | 1.276 ms | 0.022 ms | 0.930 ms | 5.550 ms | 6.877 ms | 2698.485 ms | 3 |
| 1920x1080 | 1666.588 ms | 1.365 ms | 0.022 ms | 1.007 ms | 5.513 ms | 6.882 ms | 2688.894 ms | 3 |

### Pierwsze i ponowne wejście do PL–DE–CZ

| Rozdzielczość | Faza ADM1 | Widok źródłowy | Próbki | Mediana camera restore | Maks. camera restore | Mediana pierwszej klatki | Mediana do pierwszego renderu | Zatrzymania >50 ms |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1600x900 | first-entry | poland | 3 | 2639.334 ms | 2688.490 ms | 4.672 ms | 2644.411 ms | 3 |
| 1600x900 | cached-repeat | map-mode-territorial-control | 3 | 1.279 ms | 1.401 ms | 4.879 ms | 6.888 ms | 0 |
| 1920x1080 | first-entry | poland | 3 | 2673.488 ms | 2683.884 ms | 4.616 ms | 2678.648 ms | 3 |
| 1920x1080 | cached-repeat | map-mode-territorial-control | 3 | 1.111 ms | 1.127 ms | 5.101 ms | 6.886 ms | 0 |

### Etapy ADM1 podczas przygotowania widoku źródłowego i przejść

| Rozdzielczość | Etap | Próbki | Mediana | Maksimum |
|---|---|---:|---:|
| 1600x900 | `adm1_geometry_build_ms` | 3 | 123.646 ms | 126.634 ms |
| 1600x900 | `adm1_geometry_decode_ms` | 3 | 26.315 ms | 28.980 ms |
| 1600x900 | `adm1_geometry_file_io_ms` | 3 | 20.802 ms | 21.177 ms |
| 1600x900 | `adm1_mesh_buffer_decode_ms` | 3 | 153.631 ms | 166.746 ms |
| 1600x900 | `adm1_mesh_decode_ms` | 3 | 171.939 ms | 185.176 ms |
| 1600x900 | `adm1_mesh_file_io_ms` | 3 | 22.806 ms | 23.103 ms |
| 1600x900 | `adm1_mesh_json_parse_ms` | 3 | 18.430 ms | 18.466 ms |
| 1600x900 | `adm1_mesh_validation_ms` | 3 | 4.581 ms | 5.038 ms |
| 1600x900 | `renderer_rebuild_ms` | 3 | 1972.454 ms | 2002.146 ms |
| 1920x1080 | `adm1_geometry_build_ms` | 3 | 131.688 ms | 137.790 ms |
| 1920x1080 | `adm1_geometry_decode_ms` | 3 | 26.743 ms | 28.026 ms |
| 1920x1080 | `adm1_geometry_file_io_ms` | 3 | 21.024 ms | 21.657 ms |
| 1920x1080 | `adm1_mesh_buffer_decode_ms` | 3 | 159.122 ms | 161.817 ms |
| 1920x1080 | `adm1_mesh_decode_ms` | 3 | 178.159 ms | 181.500 ms |
| 1920x1080 | `adm1_mesh_file_io_ms` | 3 | 23.760 ms | 23.940 ms |
| 1920x1080 | `adm1_mesh_json_parse_ms` | 3 | 19.037 ms | 19.683 ms |
| 1920x1080 | `adm1_mesh_validation_ms` | 3 | 4.914 ms | 5.252 ms |
| 1920x1080 | `renderer_rebuild_ms` | 3 | 1988.498 ms | 2010.896 ms |

## Benchmark inwestycji

| Skala | Koszt | Czas kontraktu | Poziom kampanii | Tempo kampanii | Maks. poziom | Maks. tempo | Przebiegi 32→48 | Wynik |
|---|---:|---:|---:|---:|---:|---:|---:|---|
| LARGE | 500,000,000 PLN | 180 dni | 2 | 0.50 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |
| LARGE | 500,000,000 PLN | 180 dni | 4 | 3.00 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |
| SMALL | 50,000,000 PLN | 30 dni | 2 | 0.50 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |
| SMALL | 50,000,000 PLN | 30 dni | 4 | 3.00 dnia/s | 4 | 3.00 dnia/s | 3/3 | PASS |

Logi zachowują konfigurację i przebiegi. W każdym teście sprawdzane są unikalne report_id przed zapisem oraz po odczycie, a checkpoint 32 projektów musi dojść do 48 ukończeń.

Logi benchmarku nie zawierają błędu `user://C:`. Przyczyną była bezwzględna ścieżka Windows przekazana do parametru Godota `--log-file`, który interpretuje wartość jako URI projektu. Runner zapisuje stdout i stderr z procesu bezpośrednio do pliku hosta i nie przekazuje ścieżki Godotowi.

## Diagnoza i decyzja o #207

Profil zapisuje osobno odczyt indeksu/geometrii ADM1, dekodowanie JSON i buforów siatek, budowę geometrii, przebudowę renderera, przygotowanie widoku źródłowego, synchroniczne przejście, LOD, kamerę i pierwszą wyrenderowaną klatkę.

| Rozdzielczość | Renderer rebuild, pierwsze wejście | Geometria ADM1: odczyt / dekodowanie / budowa | Siatki ADM1: odczyt / dekodowanie | Pierwsze camera restore | Powtórne camera restore |
|---|---:|---:|---:|---:|---:|
| 1600x900 | 1972.454 ms | 20.802 ms / 26.315 ms / 123.646 ms | 22.806 ms / 171.939 ms | 2639.334 ms | 1.279 ms |
| 1920x1080 | 1988.498 ms | 21.024 ms / 26.743 ms / 131.688 ms | 23.760 ms / 178.159 ms | 2673.488 ms | 1.111 ms |

Wynik pierwszego wejścia obejmuje stan cache pusty przed przejściem; powtórne wejście ma już załadowane ADM1. Widoki źródłowe są podane w tabeli, a ich przygotowanie jest mierzone oddzielnie. Dane wskazują koszt przebudowy renderera jako dominujący etap pierwszego wejścia. #207 pozostaje osobnym zadaniem do optymalizacji przebudowy i synchronizacji; #28 dostarcza diagnozę bez implementowania #207 ani #206. Cel płynności pozostaje niespełniony, gdy przejścia lub pomiar po stabilizacji zawierają zatrzymania ponad 50 ms.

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
