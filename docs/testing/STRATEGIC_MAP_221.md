# Zagraniczne regiony ADM1 · #221

Widok administracyjny korzysta ze wspólnego stanu LOD opartego na metrach na piksel. Przy wejściu w szczegół widać ADM1 dostępnych państw, a brak gotowego pakietu ADM1 pozostawia widoczne ADM0. Zaznaczenie regionu, obrys rodzica, etykiety, granice i cele kliknięć korzystają z tego samego stanu.

## Progi dla pakietu europejskiego

Próg wejścia do ADM1 wynika ze skali mapy i fizycznego rozmiaru widocznego okna. Powrót do ADM0 następuje przy 18% większej liczbie metrów na piksel, co utrzymuje histerezę także podczas odtwarzania widoku.

| Okno | ADM1 wchodzi przy | ADM0 wraca przy |
|---|---:|---:|
| 1600×900 | < 1906,613 m/px | ≥ 2249,803 m/px |
| 1920×1080 | < 1552,077 m/px | ≥ 1831,451 m/px |

Wartości pochodzą z aktywnego pakietu mapy i kamery. Testy obejmują zmianę rozmiaru, przesuwanie, zapis i odczyt widoku oraz oscylacje w paśmie histerezy.

## Kadry

`before` pokazuje stan ADM0 przy zbliżeniu 3,0×, `after` stan ADM1 przy 3,2×, a `close` widok 8×.

| Widok | Przed, 1600×900 | Przed, 1920×1080 | ADM1, 1600×900 | ADM1, 1920×1080 | Blisko, 1600×900 | Blisko, 1920×1080 |
|---|---|---|---|---|---|---|
| Europa | [PNG](../../artifacts/pr-221-foreign-adm1/europe-before-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/europe-before-1920x1080.png) | [PNG](../../artifacts/pr-221-foreign-adm1/europe-after-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/europe-after-1920x1080.png) | [PNG](../../artifacts/pr-221-foreign-adm1/europe-close-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/europe-close-1920x1080.png) |
| Granica PL–DE | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-border-before-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-border-before-1920x1080.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-border-after-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-border-after-1920x1080.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-border-close-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-border-close-1920x1080.png) |
| Styk PL–DE–CZ | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-cz-tripoint-before-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-cz-tripoint-before-1920x1080.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-cz-tripoint-after-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-cz-tripoint-after-1920x1080.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-cz-tripoint-close-1600x900.png) | [PNG](../../artifacts/pr-221-foreign-adm1/pl-de-cz-tripoint-close-1920x1080.png) |

## Trasa wydajnościowa względem #28

Ponownie użyto trasy `m3-world-map-performance-v1`: sześć zapisanych widoków, trzy powtórzenia, dwa rozmiary okna i 8,5 s pomiaru na widok (36 przypadków). Profil obecny i archiwalny #28 działały na Godot 4.8, Ryzen 9 8940HX i RTX 5060 Laptop GPU. Tabela pokazuje mediany sześciu widoków, a nawiasy zakres tych median.

| Okno | P95 klatki #28 → bieżący | P99 klatki #28 → bieżący | Pamięć statyczna Godota #28 → bieżąca | VRAM #28 → bieżąca |
|---|---:|---:|---:|---:|
| 1600×900 | 6,995 (6,991–6,995) → 6,984 (6,980–7,000) ms | 7,349 (7,265–7,419) → 7,426 (7,222–7,484) ms | 200,4 → 213,1 MiB (+6,3%) | 46,1 → 49,3 MiB (+6,9%) |
| 1920×1080 | 6,990 (6,987–6,994) → 6,986 (6,984–6,993) ms | 7,330 (7,257–7,439) → 7,271 (7,215–7,571) ms | 203,2 → 215,9 MiB (+6,2%) | 53,7 → 56,9 MiB (+5,9%) |

Mediana synchronizacji przejścia LOD wyniosła 0,018 ms przy obu rozmiarach. W 36 przypadkach wybór nie przebudował siatki zaznaczenia ani razu. Pojawiła się jedna klatka ponad 16 ms; archiwum #28 miało jedną taką klatkę również w całej trasie.

Pakiet i kod bieżący zawierają nowszą geometrię, sąsiednie ADM1 i relief, więc różnica pamięci obejmuje te zmiany. Profil wykonano na zintegrowanym drzewie roboczym podczas równoległej pracy #25; zgłoszenie #221 ma osobny commit bez zmian dyplomacji. Surowe wyniki: [#28](../../artifacts/pr-28-map-performance/map-route-baseline.jsonl) · [bieżąca trasa](../../artifacts/pr-221-foreign-adm1/route-current-8500.jsonl).

## Wyniki lokalnych testów

- `tests/map/run_map_render_tests.gd`: 50 zaliczonych, 0 błędów.
- `tests/ui/run_save_game_integration_tests.gd`: 269 zaliczonych, 0 błędów. Testy przywracają widoczność warstwy etykiet po zmianie LOD, dzięki czemu sprawdzają tekst i układ markerów zamiast odwoływać się do zwolnionych węzłów.

## Sprawdzenia integracyjne

- Funkcja stylu rozpoznaje kraj kampanii po ID rodzica regionu. Zagraniczny kolor kraju ma nasycenie zmniejszone o 30%, a kolor regionu miesza 75% tego tonu z 25% przygaszonego odcienia regionu. Stabilne ID i sąsiedztwo wyznaczają warianty jasności.
- Własne i zagraniczne kolory zmieniają się poprawnie po przełączeniu PL/DE w teście. Własne granice ADM1 są pełne, zagraniczne mają połowę alfa. Przełączenie stylu nie przebudowuje siatek.
- Kliknięcie obcego ADM1 otwiera podgląd bez akcji inwestycyjnych. Kliknięcie w ADM0 wybiera kraj. Zmiana skali zachowuje wcześniejsze ADM1 i podświetla kraj nadrzędny; po powrocie do szczegółu przywraca obrys regionu.
- Warstwy ludności i zmian zachowują własne kolory, legendy i oznaczenia braku danych. Podgląd i zmiana widoku nie zmieniają kraju kampanii, regionów aktywnych ani budżetu.
- Testy sprawdzają oba kierunki przejścia, pas histerezy, powtarzane oscylacje, zmianę rozmiaru okna, przywracanie widoku, stabilność celów kliknięć i brak podwójnych obrysów.
