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

Profil wykorzystuje bieżący pakiet mapy Europy PRG 2025 i sześciopunktową trasę. W każdej konfiguracji zapisano trzy próby dla 1600×900 i 1920×1080, osobno z etykietami włączonymi oraz wyłączonymi. Pliki zawierają po 18 rekordów. Próby mierzą stabilne postoje po rozgrzaniu, dlatego w tych rekordach koszt callbacków etykiet i liczba przebudów układu wynoszą zero. Nie są to pomiary kosztu animacji kamery ani aktywnego przejścia między punktami.

| Rozdzielczość i etykiety | Mediana średniego czasu klatki | Mediana P95 | Mediana P99 | Mediana kosztu callbacku etykiet | Mediana pełnych układów |
|---|---:|---:|---:|---:|---:|
| 1600×900, włączone | 6,944 ms | 7,026 ms | 7,131 ms | 0 ms | 0 |
| 1600×900, wyłączone | 6,944 ms | 7,045 ms | 7,191 ms | 0 ms | 0 |
| 1920×1080, włączone | 6,944 ms | 7,045 ms | 7,182 ms | 0 ms | 0 |
| 1920×1080, wyłączone | 6,944 ms | 7,039 ms | 7,188 ms | 0 ms | 0 |

Różnice P95/P99 poniżej 0,1 ms mieszczą się w szumie pomiaru przy VSync 144 Hz. Wyniki opisują stabilny widok na tej maszynie. Pełny pomiar rozgrzanej trasy z ruchem kamery pozostaje odrębnym pomiarem.

- [1600×900 z etykietami](../../artifacts/pr-238-map-names/profile-1600-labels-on.jsonl)
- [1600×900 bez etykiet](../../artifacts/pr-238-map-names/profile-1600-labels-off.jsonl)
- [1920×1080 z etykietami](../../artifacts/pr-238-map-names/profile-1920-labels-on.jsonl)
- [1920×1080 bez etykiet](../../artifacts/pr-238-map-names/profile-1920-labels-off.jsonl)

## Zrzuty progów i granicy PL–DE–CZ

Dwa progi histerezy mapy kraju to 2,85× i 3,15×. Zrzuty używają 2,83× po stronie ADM0 i 3,17× po stronie ADM1. Każdy wariant ma wersję bez panelu i z otwartym panelem Bawarii. Wszystkie pliki mają sprawdzone wymiary PNG.

| Widok | 1600×900 | 1920×1080 |
|---|---|---|
| ADM0 poniżej progu | [bez panelu](../../artifacts/pr-238-map-names/adm0-below-threshold-1600x900.png), [z panelem](../../artifacts/pr-238-map-names/adm0-below-threshold-panel-1600x900.png) | [bez panelu](../../artifacts/pr-238-map-names/adm0-below-threshold-1920x1080.png), [z panelem](../../artifacts/pr-238-map-names/adm0-below-threshold-panel-1920x1080.png) |
| ADM1 powyżej progu | [bez panelu](../../artifacts/pr-238-map-names/adm1-above-threshold-1600x900.png), [z panelem](../../artifacts/pr-238-map-names/adm1-above-threshold-panel-1600x900.png) | [bez panelu](../../artifacts/pr-238-map-names/adm1-above-threshold-1920x1080.png), [z panelem](../../artifacts/pr-238-map-names/adm1-above-threshold-panel-1920x1080.png) |

Scenariusz granicy PL–DE i trójstyku PL–DE–CZ przechodzi 82/82 kontroli przy obu rozdzielczościach. Zrzuty przed, po i zbliżenie znajdują się w [`artifacts/pr-221-foreign-adm1`](../../artifacts/pr-221-foreign-adm1). Tryb populacji, zmiany populacji i kontroli regionu oraz save/load są też sprawdzone przez `tools/run_tests.py --include-generated`.

## Walidacja

- `tests/gis.test_map_labels`: 13 testów, 2 pominięte bez opcjonalnych wygenerowanych danych.
- `tests/ui/check_country_map_lod_real.gd -- --stream-refresh-only`: 13/13.
- `tests/ui/check_country_map_lod_real.gd -- --221-capture-only`: 82/82.
- `tests/ui/check_country_map_lod_real.gd` headless: 297/297.
- `tools/run_tests.py --include-generated`: 63 PASS, 0 FAIL, 0 SKIP.
- Pełna budowa kompozytowej mapy po importerze PRG zakończona pomyślnie. Dane PRG zgłaszają ostrzeżenie `source_review_required` dla pokrycia A00/A01. Nie jest ono przedstawiane jako pełne potwierdzenie pokrycia kraju.
- Workflow PR validation zakończył się sukcesem dla commitu `039e669`. Eksport Windows PCK miał 64 524 092 B. Oba probe’y potwierdziły mapę EPSG:3035, 208 regionów, zasoby ośmiu krajów ADM1, metryki populacji oraz nazwę Bawaria.
- Wymagania lokalnego runnera i eksport PCK przeszły w CI. Eksport uruchomiony bezpośrednio w lokalnym checkoutcie zawiesił się przy pakowaniu, więc lokalny preset eksportu został zachowany bez zmian.

Godot zgłasza ostrzeżenia środowiska Windows dotyczące magazynu certyfikatów i brakującego obrazu w jednej ścieżce importu. Import zakończył się kodem 0.
