# Strumieniowanie ADM1 w tle — #207

## Zakres zmian

Pakiety ADM1 są wczytywane przez worker, a geometria widocznego ADM0 pozostaje renderowana i wybieralna do atomowej aktywacji szczegółów. Loader synchroniczny i worker korzystają ze wspólnego walidatora geometrii oraz audytu reconciliation. Błędne metadane, coverage lub geometria pozostawiają aktywny ADM0.

Cache rozlicza pakiety i siatki obrysu zaznaczenia. Eksmisja usuwa geometrię, indeksy hit testera, siatki i liczniki pierścieni, zachowując obrys ADM0. Zablokowane żądanie wraca do kolejki przy zmianie budżetu, wyboru lub zwolnieniu miejsca. Każdy build unieważnia generację workera, staging, kolejkę, sygnaturę, wpisy cache i liczniki, a także zwalnia pakiety należące do poprzedniego buildu.

## Regresje i testy celowane

`tests/data/run_composite_map_tests.gd` sprawdza widoczny i wybieralny ADM0 Berlina podczas ograniczonego oczekiwania na gotowość pakietu. Następnie weryfikuje wybór `DE-ADM1-DE3`. Logiczne zaznaczenie regionu pozostaje zachowane po oddaleniu, zapisie, odczycie i ponownym zbliżeniu kamery.

`tests/data/run_composite_map_runtime_tests.gd` obejmuje odrzucanie `coverage_valid=false`, nadmiernego `symmetric_difference_m2`, Hausdorffa i rozbieżności `identity_dataset_id`, a także pakietów z checksumą poprawną, lecz uszkodzonym nagłówkiem, wierszem lub pierścieniem. Obejmuje kliknięcie ADM0 po odrzuceniu, odblokowanie Czech po odznaczeniu Niemiec bez ruchu kamery, dziesięć cykli eksmisji oraz zwolnienie geometrii renderera, hit testera i siatki zaznaczenia. Testuje ponowny build z aktywnym workerem i stagingiem, brak podwójnego naliczenia DE oraz restart kampanii podczas doczytywania.

Dwie kampanie o identycznym ziarnie, decyzjach i 35 krokach kończą z identycznym pełnym stanem symulacji przy nieruchomej i poruszanej kamerze. Zapis silnika, zegara oraz plik kampanii wykonany podczas doczytywania pozostaje zgodny po aktywacji szczegółów. Porównanie obejmuje gospodarkę, ludność, AI, zobowiązania i kontrolę terytorialną.

Uruchomienie celowane:

```powershell
.\.venv\Scripts\python.exe -u tools/run_tests.py --include-generated `
  --suite tests/data/run_composite_map_runtime_tests.gd `
  --suite tests/map/run_map_profile_argument_tests.gd `
  --suite tests/data/run_composite_map_tests.gd `
  --suite tests/map/run_map_lod_tests.gd `
  --suite tests/map/run_region_selection_tests.gd
```

Końcowy przebieg celowany: `PASS 6 | FAIL 0` wraz z importem. Mapa: 495 zaliczonych asercji, 0 błędów; LOD: 62/0; wybór regionu: 154/0. Runtime, argumenty profilera i import zakończyły się powodzeniem.

Pełna walidacja końcowa `tools/run_tests.py --include-generated --benchmarks`: `PASS 74 | FAIL 0 | SKIP 0`. Zawiera 178 testów symulacji, 85 testów runnera Python, 146 testów GIS i wszystkie benchmarki.

## Trzy pomiary testu runtime

Godot 4.8.stable.steam, wygenerowany pakiet `europe-game-5.1.1-prg-2025`.

| Miernik Niemiec | Mediana | Zakres |
|---|---:|---:|
| Żądanie w głównym wątku | 0,706 ms | 0,667–0,737 ms |
| Oczekiwanie do gotowości ADM1 | 219,951 ms | 214,800–223,024 ms |
| Klatki do gotowości | 31 | 30–31 |
| Suma pracy workera | 112,942 ms | 110,146–114,819 ms |
| Suma pracy głównego wątku | 8,021 ms | 7,912–8,048 ms |
| Najdłuższy odcinek przetwarzania streamu na klatkę | 3,578 ms | 3,575–3,632 ms |
| Najdłuższa klatka w śladzie doczytania | 23,594 ms | 22,040–25,343 ms |
| Ciepły powrót do DE | 0,827 ms | 0,811–0,975 ms |

Każdy z trzech przebiegów wykonał dziesięć cykli eksmisji. Sam pakiet ADM1 Niemiec zajmuje 4 530 120 B. Siatka zaznaczenia DE3 zajmuje dodatkowo 31 104 B, więc pakiet z tą siatką rozlicza 4 561 224 B. Rezerwacja szczytowa wyniosła 10 918 912 B przy zmierzonym szczycie 7 919 452 B. Build z aktywnym workerem odrzucił stary wynik, a ponowne załadowanie DE naliczyło dokładnie 4 530 120 B.

Wyniki źródłowe: [adm1-runtime-3runs.jsonl](../../artifacts/pr-207-adm1-streaming/adm1-runtime-3runs.jsonl).

## Trasa wydajnościowa #28 i PL–DE–CZ

Pomiary wykonano na Godot 4.8, OpenGL Compatibility, AMD Ryzen 9 8940HX i NVIDIA GeForce RTX 5060 Laptop GPU, z VSync 144 Hz. Porównanie wykorzystuje trasę M3 z #28 i bazę PR #233 (`01c34c5`). Każdy z 36 punktów ma 180 klatek rozgrzewki, 60 klatek stabilizacji oraz 8,5 s pomiaru. W każdej rozdzielczości porównano trzy kwalifikowane przebiegi, po 108 rekordów na bazę i zmianę.

| Rozdzielczość | FPS mediana: baza → zmiana | P95 klatki: baza → zmiana | P99 klatki: baza → zmiana | Średni krok symulacji: baza → zmiana | Gotowość mapy: baza → zmiana | Pamięć Godota: baza → zmiana |
|---|---:|---:|---:|---:|---:|---:|
| 1600×900 | 144,119 → 144,079 | 6,992 → 7,000 ms | 7,361 → 7,569 ms (+2,84%) | 0,607 → 0,585 ms | 4 321,642 → 4 079,056 ms | 276 450 041 → 278 353 521 B (+0,69%) |
| 1920×1080 | 144,115 → 144,094 | 6,988 → 6,992 ms | 7,210 → 7,417 ms (+2,86%) | 0,589 → 0,589 ms | 4 157,081 → 4 069,747 ms | 278 177 083 → 280 836 997 B (+0,96%) |

Wzrost każdej mierzonej wartości klatki i pamięci pozostał poniżej 10%. Pełne przebiegi 1600×900 P2/P3/P5 i 1920×1080 P1/P2/P3 zachowały fokus przez wszystkie 36 rekordów. 1600×900 P1 utracił fokus od początku, a P4 po 24 z 36 rekordów; pozostają w katalogu surowych danych, ale nie są częścią porównania.

Dodatkowy manifest z tymi samymi zapisanymi kamerami prowadzi przez Europę, Polskę, zimne `PL-DE-CZ` i powrót po rozgrzaniu cache. Każda z sześciu powtórek wszystkich czterech punktów ma fokus okna. Ślad doczytania zaczyna się przy zmianie widoku i obejmuje wszystkie klatki stabilizacji oraz późniejsze oczekiwanie do gotowości siedmiu żądanych krajów. Po 60 klatkach stabilizacji gotowe były 2–3 kraje; do końca śladu wszystkie siedem miało zapisany czas gotowości. Suma pracy workera odpowiada sumie czasów krajów.

| Rozdzielczość | Zimny cache: oczekiwanie / main / worker / maks. klatki | DE / CZ gotowe | Ciepły cache: oczekiwanie / main / worker / maks. klatki |
|---|---:|---:|---:|
| 1600×900 | 1 675,071 / 61,372 / 908,814 / 28,411 ms | 361,041 / 120,037 ms | 6,832 / 0,513 / 0 / 6,832 ms |
| 1920×1080 | 1 673,621 / 59,055 / 914,368 / 27,227 ms | 354,115 / 113,426 ms | 6,849 / 0,512 / 0 / 6,849 ms |

W śladzie zimnego wejścia wystąpiła po jednej klatce powyżej 16 ms i żadna powyżej 50 ms. Po stabilizacji wszystkie siedem krajów osiągnęło gotowość. Każdy ciepły powrót użył danych z cache bez pracy workera.

Manifest i surowe pomiary: [map-route-keypoints-followup.json](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-followup.json), [1600×900 P1](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-review-1600-1.jsonl), [P2](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-review-1600-2.jsonl), [P3](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-review-1600-3.jsonl), [1920×1080 P1](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-review-1920-1.jsonl), [P2](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-review-1920-2.jsonl), [P3](../../artifacts/pr-207-adm1-streaming/map-route-keypoints-review-1920-3.jsonl). Pełna kwalifikowana trasa: [1600×900 P2](../../artifacts/pr-207-adm1-streaming/map-route-review-1600-2.jsonl), [P3](../../artifacts/pr-207-adm1-streaming/map-route-review-1600-3.jsonl), [P5](../../artifacts/pr-207-adm1-streaming/map-route-review-1600-5.jsonl), [1920×1080 P1](../../artifacts/pr-207-adm1-streaming/map-route-review-1920-1.jsonl), [P2](../../artifacts/pr-207-adm1-streaming/map-route-review-1920-2.jsonl), [P3](../../artifacts/pr-207-adm1-streaming/map-route-review-1920-3.jsonl).

## Powtórzenie pełnej trasy i audyt profilera

Pełną trasę M3 z #28 uruchomiłem ponownie na finalnym profilerze, SHA `67c918851dcf86feb2957768a5bc20a8c7cb4137`: po trzy przebiegi dla 1600×900 i 1920×1080. Każdy przebieg zawiera 36 punktów, 180 klatek rozgrzewki, 60 klatek stabilizacji i 8,5 s pomiaru na punkt. Wszystkie 216 rekordów zachowały fokus. Zimne `PL-DE-CZ` ukończyło doczytywanie w każdym przebiegu, a ślad zawiera 233–239 klatek przy 1600×900 i 235–237 przy 1920×1080. Pomiar zaczyna się przy zmianie widoku, obejmuje stabilizację i trwa do gotowości żądanych krajów.

| Rozdzielczość | Mediana FPS | P95 klatki | P99 klatki | Krok symulacji | Gotowość mapy |
|---|---:|---:|---:|---:|---:|
| 1600×900 | 144,008 | 7,036 ms | 7,150 ms | 0,610 ms | 4 112,935 ms |
| 1920×1080 | 144,008 | 6,988 ms | 7,092 ms | 0,605 ms | 4 201,647 ms |

Statystyki klatek i FPS to mediany ze 108 rekordów punktów trasy na rozdzielczość; gotowość mapy jest medianą z trzech uruchomień.

| Rozdzielczość | `adm1_detail_frame_ms[60]` | Maks. klatka śladu | `_measure_scenario()` setup / gap | Snapshot liczników UI przed / po |
|---|---:|---:|---:|---:|
| 1600×900 | 6,416 (6,267–6,534) ms | 27,559 (27,454–29,772) ms | 0,480 (0,441–0,616) / 0,666 (0,587–0,777) ms | 0,020 (0,020–0,023) / 0,020 (0,019–0,020) ms |
| 1920×1080 | 6,302 (6,290–6,367) ms | 26,691 (26,567–26,851) ms | 0,464 (0,412–0,495) / 0,631 (0,566–0,677) ms | 0,020 (0,019–0,023) / 0,019 (0,018–0,020) ms |

| Rozdzielczość | Zimny cache: oczekiwanie | Praca głównego wątku | Praca workera | Ciepły powrót: oczekiwanie / worker |
|---|---:|---:|---:|---:|
| 1600×900 | 1 660,387 (1 635,663–1 673,623) ms | 59,799 (57,668–60,721) ms | 892,922 (864,825–902,506) ms | 6,782 (6,694–6,914) / 0 ms |
| 1920×1080 | 1 653,294 (1 645,776–1 659,676) ms | 59,984 (56,640–62,190) ms | 889,005 (884,910–890,115) ms | 6,852 (6,767–6,858) / 0 ms |

Rozbieżność wcześniejszych śladów da się rozłożyć na dwie różne wielkości. W sześciu kwalifikowanych, pełnych przebiegach stary zapis ma 543,190–626,849 ms pod indeksem 60; w każdym z nich ta pojedyncza wartość jest też maksimum śladu. Próbki bezpośrednio przed i po niej mieszczą się w ok. 2,7–9,3 ms. W sześciu skróconych przebiegach indeks 60 wynosi 6,913–6,979 ms, a 27,034–28,748 ms to maksimum innej klatki. Wartości 27–29 ms nie były więc pomiarem `[60]`.

Stary JSONL nie rozdzielał przerwy synchronizacji profilera od czasu wyrenderowanej klatki, dlatego dokładnej przyczyny dawnego jednorazowego skoku nie da się odzyskać z jego danych. Jego położenie zaraz po 60 klatkach stabilizacji wskazuje na granicę stabilizacja–pomiar, a nie typową klatkę. Nowy profiler zapisuje osobno setup i przerwę: razem pozostają poniżej 0,8 ms. Pobranie liczników UI zajmuje 0,018–0,023 ms. Te operacje nie tłumaczą dawnego skoku; nie wystąpił on w żadnym z sześciu powtórzeń finalną wersją profilera.

Surowe pomiary finalnego SHA: [1600×900 P1](../../artifacts/pr-207-adm1-streaming/map-route-final-1600-1.jsonl), [P2](../../artifacts/pr-207-adm1-streaming/map-route-final-1600-2.jsonl), [P3](../../artifacts/pr-207-adm1-streaming/map-route-final-1600-3.jsonl), [1920×1080 P1](../../artifacts/pr-207-adm1-streaming/map-route-final-1920-1.jsonl), [P2](../../artifacts/pr-207-adm1-streaming/map-route-final-1920-2.jsonl), [P3](../../artifacts/pr-207-adm1-streaming/map-route-final-1920-3.jsonl).

## Eksport PCK i Berlin offline

Preset `Windows Desktop` wyeksportował PCK o rozmiarze 478 742 668 B. Weryfikacja uruchomiła paczkę z pustego katalogu roboczego, bez dostępu do plików projektu. `tests/exported_pck_probe.gd` kliknął Berlin przy ADM0 i podczas doczytywania, sprawdził wybór `DE-ADM1-DE3` po gotowości oraz powrót do ADM0 po oddaleniu. Wynik `PCK VERIFY: PASS` potwierdził `EPSG:3035`, 200 renderowanych elementów, widoczny kontekst, stolicę Berlina, ADM0 i sąsiedni ADM1. Sprawdzenie potwierdziło też wymagane manifesty/licencje BDOT10k i brak wejściowego ZIP TERC w paczce.
