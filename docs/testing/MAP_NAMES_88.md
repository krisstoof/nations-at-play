# Nazwy mapy · #88

## Lokalizacja i pokrycie

Raport nazw w [MAP_NAMES_88_REPORT.json](MAP_NAMES_88_REPORT.json) jest generowany lokalnie na podstawie `data/generated/europe-5.1.1/countries.json`, czyli pliku wyjściowego importera Natural Earth używanego przez budowniczy mapy. Dla każdej nazwy porównuje źródłowe pole `ADMIN` z wartością faktycznie wybraną przez `CountryDisplayNames` dla gry. Jawne formy identyczne ze źródłem są wskazane w danych języka przez `same_as_source`.

Aktualny raport ma 51/51 nazw krajów i 190/190 nazw ADM1 bez brakujących wartości. AX jest lokalizowane jako `Wyspy Alandzkie`. GG, GI, JE, LI i SM zachowują zgodne z polskim użyciem formy źródłowe `Guernsey`, `Gibraltar`, `Jersey`, `Liechtenstein` i `San Marino`. Dla miast raport zapisuje wybraną nazwę, ID i źródłowe pole. Polski pozostaje bieżącym językiem interfejsu, a resolver nazw regionów i krajów przyjmuje kody języków z danych.

Odtworzenie raportu po imporcie Natural Earth:

```powershell
.\.venv\Scripts\python.exe tools\gis\report_map_name_coverage.py --europe-dir data\generated\europe-5.1.1 --output docs\testing\MAP_NAMES_88_REPORT.json
```

## Streaming etykiet ADM1

`main.gd::_refresh_after_adm1_country_change` unieważnia układ po zdarzeniu załadowania lub usunięcia geometrii. `MapLabelLayer.invalidate_layout()` korzysta z istniejącego timera debounce. Żądanie tego samego widoku próbuje ponownie załadować brakującą geometrię, jeśli nie jest już w kolejce lub aktywnym zadaniu.

`tests/ui/check_country_map_lod_real.gd -- --stream-refresh-only` przechodzi 13/13. Kamera pozostaje w miejscu przy zoomie 5×, początkowo Niemcy mają tylko ADM0, po doładowaniu pojawia się Bawaria, po usunięciu geometrii znika, a ponowne żądanie bez ruchu kamery przywraca etykietę. Każda zmiana geometrii wywołuje dokładnie jeden odświeżony układ po debounce.

## Pomiar kosztu etykiet według #28

Właściwy pomiar ruchu używa istniejącego scenariusza `label-motion` na Godot 4.8, RTX 5060 Laptop GPU, VSync 144 Hz i pakiecie Europy PRG 2025. Obejmuje pan i zoom z etykietami włączonymi i wyłączonymi, trzy próby każdej kombinacji przy 1600×900 i 1920×1080. Każda próba trwa 4,5 s po rozgrzewce. Zoom korzysta z naturalnych zdarzeń kamery i nie resetuje stanu LOD.

W komórkach P95 i P99 podano medianę z trzech prób. Maksymalna klatka i maksymalny koszt callbacku to najgorszy wynik z trzech prób. Liczba przebudów układu jest medianą z prób, z zakresem w nawiasie.

| Rozdzielczość | Ruch | Etykiety | Klatka P95 | Klatka P99 | Maks. klatka | Callback średnio | Callback P95 | Callback P99 | Maks. callback | Callbacki | Przebudowy układu |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 1600×900 | pan | off | 6,987 ms | 7,145 ms | 8,117 ms | 0 ms | 0 ms | 0 ms | 0 ms | 0 | 0 |
| 1600×900 | pan | on | 6,977 ms | 7,200 ms | 18,418 ms | 0,737 ms | 0,940 ms | 1,120 ms | 4,431 ms | 649 | 0 (0–0) |
| 1600×900 | zoom | off | 6,987 ms | 7,195 ms | 34,139 ms | 0 ms | 0 ms | 0 ms | 0 ms | 0 | 3 (3–3) |
| 1600×900 | zoom | on | 6,978 ms | 7,104 ms | 15,505 ms | 0,283 ms | 0,675 ms | 0,786 ms | 4,212 ms | 1297 | 0 (0–0) |
| 1920×1080 | pan | off | 6,979 ms | 7,146 ms | 7,701 ms | 0 ms | 0 ms | 0 ms | 0 ms | 0 | 0 |
| 1920×1080 | pan | on | 6,986 ms | 7,211 ms | 13,889 ms | 0,745 ms | 0,961 ms | 1,236 ms | 5,525 ms | 649 | 0 (0–0) |
| 1920×1080 | zoom | off | 6,982 ms | 7,125 ms | 35,198 ms | 0 ms | 0 ms | 0 ms | 0 ms | 0 | 3 (3–3) |
| 1920×1080 | zoom | on | 6,986 ms | 7,161 ms | 10,228 ms | 0,285 ms | 0,696 ms | 0,865 ms | 2,932 ms | 1297 | 0 (0–0) |

Próby `zoom/off` miały po trzy wywołania układu i pojedynczą klatkę około 34–35 ms podczas naturalnej zmiany LOD. Przy etykietach włączonych liczba pełnych układów wyniosła zero w każdym przebiegu. Callbacki etykiet działały 649 razy dla pan i 1297 razy dla zoom na 4,5 s. Ich czas nie jest równy całemu czasowi klatki, dlatego raport pokazuje obie metryki oddzielnie.

Poprzednie pliki `profile-1600-labels-*.jsonl` i `profile-1920-labels-*.jsonl` zawierają po 18 punktów `route-static`, czyli sześć nieruchomych widoków pomnożonych przez trzy powtórzenia. Nie mierzą pan ani zoom i nie uzasadniają wniosków o koszcie ruchu. Zachowano je jako wcześniejszy pomiar postoju.

- [24 surowe przebiegi label-motion](../../artifacts/pr-238-map-names/label-motion.jsonl)
- [Podsumowanie label-motion](../../artifacts/pr-238-map-names/label-motion-summary.json)
- [Poprzedni pomiar postoju 1600×900 z etykietami](../../artifacts/pr-238-map-names/profile-1600-labels-on.jsonl)
- [Poprzedni pomiar postoju 1600×900 bez etykiet](../../artifacts/pr-238-map-names/profile-1600-labels-off.jsonl)
- [Poprzedni pomiar postoju 1920×1080 z etykietami](../../artifacts/pr-238-map-names/profile-1920-labels-on.jsonl)
- [Poprzedni pomiar postoju 1920×1080 bez etykiet](../../artifacts/pr-238-map-names/profile-1920-labels-off.jsonl)

## Zrzuty progów i granicy PL–DE–CZ

Dowody przejścia są wykonywane bez resetowania histerezy przez `restore_view`. Po ustawieniu widoku startowego kamera przechodzi przez ADM0 → ADM1 → ADM0 przez `zoom_at`. Warunki są wyznaczone z `MapLodState.COUNTRY_EXIT_ZOOM`, `COUNTRY_MPP_EXIT_RATIO` i pomiaru `get_meters_per_pixel`.

| Rozdzielczość | Granica ADM1 | Granica powrotu ADM0 | Zrzut ADM1 | Zrzut ADM0 |
|---|---:|---:|---:|---:|
| 1600×900 | poniżej 1906,613 m/px | co najmniej 2249,803 m/px | 1894,584 m/px | 2266,786 m/px |
| 1920×1080 | poniżej 1552,077 m/px | co najmniej 1831,451 m/px | 1542,285 m/px | 1845,276 m/px |

Każda rozdzielczość zaczyna od wyczyszczonego zaznaczenia i zamkniętego panelu regionu. Test potwierdza zamknięty panel przed każdym zrzutem oznaczonym bez panelu. Obie strony progu mają wariant bez panelu i z otwartym panelem Bawarii. Wszystkie pliki mają sprawdzone wymiary PNG.

| Widok | 1600×900 | 1920×1080 |
|---|---|---|
| ADM0 poniżej progu | [bez panelu](../../artifacts/pr-238-map-names/adm0-below-threshold-1600x900.png), [z panelem](../../artifacts/pr-238-map-names/adm0-below-threshold-panel-1600x900.png) | [bez panelu](../../artifacts/pr-238-map-names/adm0-below-threshold-1920x1080.png), [z panelem](../../artifacts/pr-238-map-names/adm0-below-threshold-panel-1920x1080.png) |
| ADM1 powyżej progu | [bez panelu](../../artifacts/pr-238-map-names/adm1-above-threshold-1600x900.png), [z panelem](../../artifacts/pr-238-map-names/adm1-above-threshold-panel-1600x900.png) | [bez panelu](../../artifacts/pr-238-map-names/adm1-above-threshold-1920x1080.png), [z panelem](../../artifacts/pr-238-map-names/adm1-above-threshold-panel-1920x1080.png) |

Scenariusz granicy PL–DE i trójstyku PL–DE–CZ przechodzi 82/82 kontroli przy obu rozdzielczościach. Zrzuty przed, po i zbliżenie znajdują się w [`artifacts/pr-221-foreign-adm1`](../../artifacts/pr-221-foreign-adm1). Tryb populacji, zmiany populacji i kontroli regionu oraz save/load są też sprawdzone przez `tools/run_tests.py --include-generated`.

## Walidacja

- `tests/gis.test_map_labels`: 13 testów, 2 pominięte bez opcjonalnych wygenerowanych danych.
- `tests/ui/check_country_map_lod_real.gd -- --stream-refresh-only`: 13/13.
- `tests/ui/check_country_map_lod_real.gd -- --88-capture-only`: 44/44; odświeżono osiem zrzutów 1600×900 i 1920×1080. Każdy kadr czeka na zakończenie animacji kamery i debounce układu etykiet; kadr ADM0 bez panelu używa wyliczonego `overview_zoom`.
- `tools/run_tests.py --include-generated --suite tests/data/run_composite_map_runtime_tests.gd`: PASS; obejmuje blokadę pamięci, zachowanie aktywnego workera i ponowienie po zwolnieniu budżetu.
- `label-motion`: 24 przebiegi, po trzy próby dla pan/zoom, etykiet on/off i obu rozdzielczości; podsumowanie zapisano w `artifacts/pr-238-map-names/label-motion-summary.json`.
- `tests/ui/check_country_map_lod_real.gd -- --221-capture-only`: 82/82.
- `tests/ui/check_country_map_lod_real.gd` headless: 297/297.
- `tools/run_tests.py --include-generated`: 63 PASS, 0 FAIL, 0 SKIP.
- Pełna budowa kompozytowej mapy po importerze PRG zakończona pomyślnie. Dane PRG zgłaszają ostrzeżenie `source_review_required` dla pokrycia A00/A01. Nie jest ono przedstawiane jako pełne potwierdzenie pokrycia kraju.
- Workflow PR validation #253 zakończył się sukcesem dla commitu `f80c1f2`. Eksport Windows PCK miał 64 524 044 B. Oba probe’y potwierdziły mapę EPSG:3035, 208 regionów, zasoby ośmiu krajów ADM1, metryki populacji oraz nazwę Bawaria.
- Wymagania lokalnego runnera i eksport PCK przeszły w CI. Eksport uruchomiony bezpośrednio w lokalnym checkoutcie zawiesił się przy pakowaniu, więc lokalny preset eksportu został zachowany bez zmian.

Godot zgłasza ostrzeżenia środowiska Windows dotyczące magazynu certyfikatów i brakującego obrazu w jednej ścieżce importu. Import zakończył się kodem 0.
