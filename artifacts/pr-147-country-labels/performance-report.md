# Profil mapy w PR #156

Nowsze porównanie aktywnej kampanii, scrolla oraz cyklicznego zoomu znajduje się w [drugiej iteracji pomiarów](performance-iteration-2.md). Poniższe wyniki dokumentują wcześniejszą rewizję PR.

Zmiana usuwa trwające około sekundy przycięcia z poprzedniej rewizji. Pomiary pokazują też różnicę między przepustowością bez limitu a pracą z domyślną synchronizacją pionową. [Wyniki wszystkich prób](label-motion-profile.csv) zawierają dane CPU/GPU renderera, liczbę wywołań układu i liczniki rysowania.

## Metoda

Windows, Godot 4.8 Steam, OpenGL Compatibility, Ryzen 9 8940HX i GeForce RTX 5060 Laptop GPU. Każdy wariant korzystał z tego samego lokalnego pakietu Europy PRG 2025 i Natural Earth 5.1.1, w trybie administracyjnym z pauzą czasu gry. Profil Godota pobiera czasy klatek i próbki CPU/GPU przez RenderingServer. W każdym scenariuszu były trzy próby po 4,5 s po 240 klatkach rozgrzewki. Kamera przesuwa się wokół Polski na 3,1× lub wykonuje płynny cykl 2,6–3,6× przez progi ADM0/ADM1. Wiersze podają mediany z trzech prób, rozrzut średniego FPS i najdłuższą klatkę ze wszystkich prób. „1% low” w istniejącym profilerze to 1000 dzielone przez P99 czasu klatki. Pomiar obejmuje tę samą trasę na trzech wersjach, włącznie z różnicami LOD wynikającymi z PR.

```powershell
godot --disable-vsync --script tests/map/profile_adm0_runtime.gd -- --suite=label-motion --duration_ms=4500 --output=profil.jsonl
```

Powtórzenie bez flagi `--disable-vsync` używa domyślnego VSync. Kopie testowe `main` i poprzedniego PR używały tego samego skryptu profilującego. Do pomiaru startu dodano w kopiach liczniki i czas wokół istniejących wywołań budujących cache.

## Bez VSync

| Rozdzielczość | Ruch | Wersja | Śr. FPS (zakres) | 1% low FPS | P95 ms | P99 ms | Maks. ms | Callback etykiet ms |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1600 × 900 | Przesuwanie | main `9be5197` | 373.4 (364.4–409.8) | 230.3 | 3.26 | 4.34 | 11.52 | 0.433 |
| 1600 × 900 | Przesuwanie | PR przed `dbfcbd2` | 338.6 (267.7–432.0) | 248.8 | 3.17 | 4.02 | 1073.20 | 0.645 |
| 1600 × 900 | Przesuwanie | PR po poprawce | 307.6 (283.1–411.4) | 189.0 | 4.47 | 5.29 | 31.75 | 0.572 |
| 1600 × 900 | Zoom | main `9be5197` | 319.3 (311.5–322.3) | 194.9 | 3.87 | 5.13 | 12.69 | 0.556 |
| 1600 × 900 | Zoom | PR przed `dbfcbd2` | 296.6 (220.2–370.8) | 195.6 | 4.26 | 5.11 | 1034.58 | 0.757 |
| 1600 × 900 | Zoom | PR po poprawce | 276.0 (264.7–343.0) | 164.6 | 4.74 | 6.08 | 33.25 | 0.664 |
| 1920 × 1080 | Przesuwanie | main `9be5197` | 407.2 (405.7–408.7) | 267.0 | 2.95 | 3.75 | 10.94 | 0.431 |
| 1920 × 1080 | Przesuwanie | PR przed `dbfcbd2` | 332.4 (239.1–345.9) | 205.9 | 3.60 | 4.86 | 1163.61 | 0.688 |
| 1920 × 1080 | Przesuwanie | PR po poprawce | 291.5 (288.7–302.9) | 168.2 | 4.69 | 5.95 | 32.98 | 0.612 |
| 1920 × 1080 | Zoom | main `9be5197` | 319.9 (311.5–336.0) | 185.9 | 4.08 | 5.38 | 12.64 | 0.547 |
| 1920 × 1080 | Zoom | PR przed `dbfcbd2` | 203.4 (200.8–276.6) | 167.8 | 4.58 | 5.96 | 1249.04 | 0.794 |
| 1920 × 1080 | Zoom | PR po poprawce | 254.1 (253.7–270.0) | 158.3 | 5.33 | 6.32 | 34.88 | 0.739 |

## Domyślny VSync

| Rozdzielczość | Ruch | Wersja | Śr. FPS (zakres) | 1% low FPS | P95 ms | P99 ms | Maks. ms | Callback etykiet ms |
|---|---|---|---:|---:|---:|---:|---:|---:|
| 1600 × 900 | Przesuwanie | main `9be5197` | 144.2 (144.1–144.2) | 134.2 | 6.99 | 7.45 | 11.61 | 0.583 |
| 1600 × 900 | Przesuwanie | PR po poprawce | 144.2 (143.2–144.3) | 133.4 | 6.98 | 7.49 | 32.24 | 0.608 |
| 1600 × 900 | Zoom | main `9be5197` | 144.2 (144.1–144.3) | 133.0 | 7.00 | 7.52 | 13.07 | 0.706 |
| 1600 × 900 | Zoom | PR po poprawce | 143.3 (143.3–144.2) | 136.3 | 6.98 | 7.34 | 32.00 | 0.719 |
| 1920 × 1080 | Przesuwanie | main `9be5197` | 144.2 (144.2–144.3) | 133.8 | 6.98 | 7.47 | 11.96 | 0.586 |
| 1920 × 1080 | Przesuwanie | PR po poprawce | 144.1 (143.3–144.3) | 134.2 | 6.98 | 7.45 | 31.98 | 0.629 |
| 1920 × 1080 | Zoom | main `9be5197` | 144.2 (144.1–144.2) | 132.0 | 6.99 | 7.57 | 14.47 | 0.707 |
| 1920 × 1080 | Zoom | PR po poprawce | 144.1 (144.0–144.3) | 136.9 | 6.99 | 7.31 | 13.34 | 0.774 |

## Koszt geometrii i układu

| Wersja | Start sceny ms | Budowa cache ms | Sprawdzenia prostokątów przy starcie |
|---|---:|---:|---:|
| main `9be5197` | 8041.1 | 1385.7 | 1634 |
| PR przed `dbfcbd2` | 15096.2 | 7761.1 | 5130 |
| PR po poprawce | 7513.4 | 490.7 | 4662 |

Budowa cache obejmuje generowanie kandydatów i sprawdzanie geometrii. Zmniejszenie wysokości pasów indeksu krawędzi ograniczyło liczbę krawędzi sprawdzanych w jednej próbie. Wspólne pozycje dla rozmiarów pośrednich wynikają z dwóch sprawdzonych prostokątów referencyjnych, a cache pozycji obowiązuje w obu mierzonych rozdzielczościach.

W aktualizacji kamery odrzucamy kraje spoza kadru oraz liczymy widoczność raz na kategorię etykiet. Markery wykorzystują już obliczone pozycje i gotowy kształt gwiazdy. Testy liczą próby geometrii i budowy cache w trakcie ruchu. Pełny układ zostaje po zatrzymaniu lub zmianie widoku i może jeszcze dać odosobnioną dłuższą klatkę na granicy rozgrzewki i pomiaru.

Rozważono przygotowanie pozycji w importerze GIS. Import nadal dostarcza neutralne kotwice i kontury. Wymiar prostokąta zależy od faktycznej nazwy, fontu i skali, więc Godot przygotowuje cache przy ładowaniu. Test LOD CPU z pakietem Europy wykonał 80 000 przejść na próbkę. Mediana wyniosła 55,16 ms dla samego ADM2 i 89,88 ms dla pełnego przełączania poziomów. To osobny pomiar bez renderowania klatek.

## Wniosek i sprawdzenia

Z domyślnym VSync różnica mediany średniego FPS względem `main` wyniosła najwyżej 0,9 FPS. P99 był w granicach 7,31–7,49 ms po poprawce i 7,45–7,57 ms na `main`. Nadal wystąpiły pojedyncze klatki około 32 ms, podczas gdy maksimum dla `main` z VSync wyniosło 14,47 ms.

Bez VSync najdłuższa klatka skróciła się z 1249,04 do 34,88 ms, a czas budowy cache z 7761,1 do 490,7 ms. Średni FPS nadal jest o 14–28% niższy niż na `main` w zależności od scenariusza. Szybszy cache i usunięcie długich przycięć nie oznaczają pełnej zgodności przepustowości bez limitu.

Zmierzono kod `fc5278f`. Test etykiet zaliczył 175 sprawdzeń, test selekcji 138, test przepływu gry 577, a test graficzny rzeczywistej mapy 182. Lokalny runner zakończył przebieg wynikiem 38 PASS, 1 FAIL, 0 SKIP. Błąd wystąpił w imporcie edytora Godot po komunikatach z magazynu certyfikatów Windows i `RichTextLabel`. Testy uruchamiane po imporcie przeszły. Rozszerzony przebieg przerwano w benchmarkach symulacji po zebraniu wyników zestawów funkcjonalnych. Dedykowane benchmarki mapy ukończono niezależnie.
