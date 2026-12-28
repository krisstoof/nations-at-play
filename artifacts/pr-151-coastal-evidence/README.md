# Dowody dla #151 i PR #214

## Metoda i zrzuty

Zrzuty pochodzą bezpośrednio z viewportu sceny głównej Godota 4.8, renderera OpenGL Compatibility. Pakiet „przed” to zapisany produkt PRG sprzed #151, a „po” to pakiet wygenerowany z aktualnego branchu i przypiętego wyciągu BDOT10k. Punkty kamery są stałe w EPSG:3035. Manifest [`capture-manifest.json`](capture-manifest.json) podaje rozmiar obrazu, zoom, aktywny LOD i m/px dla każdego zrzutu.

| Widok | Przed 1600×900 | Po 1600×900 | Przed 1920×1080 | Po 1920×1080 |
| --- | --- | --- | --- | --- |
| Polska | [PNG](before-151/1600x900/poland-zoom3x.png) | [PNG](after-151/1600x900/poland-zoom3x.png) | [PNG](before-151/1920x1080/poland-zoom3x.png) | [PNG](after-151/1920x1080/poland-zoom3x.png) |
| Zatoka Gdańska | [PNG](before-151/1600x900/gdansk_bay-zoom24x.png) | [PNG](after-151/1600x900/gdansk_bay-zoom24x.png) | [PNG](before-151/1920x1080/gdansk_bay-zoom24x.png) | [PNG](after-151/1920x1080/gdansk_bay-zoom24x.png) |
| Mierzeja Wiślana i przekop | [PNG](before-151/1600x900/vistula_spit_canal-zoom24x.png) | [PNG](after-151/1600x900/vistula_spit_canal-zoom24x.png) | [PNG](before-151/1920x1080/vistula_spit_canal-zoom24x.png) | [PNG](after-151/1920x1080/vistula_spit_canal-zoom24x.png) |
| Półwysep Helski | [PNG](before-151/1600x900/hel-zoom24x.png) | [PNG](after-151/1600x900/hel-zoom24x.png) | [PNG](before-151/1920x1080/hel-zoom24x.png) | [PNG](after-151/1920x1080/hel-zoom24x.png) |
| Ujście Wisły | [PNG](before-151/1600x900/vistula_mouth-zoom24x.png) | [PNG](after-151/1600x900/vistula_mouth-zoom24x.png) | [PNG](before-151/1920x1080/vistula_mouth-zoom24x.png) | [PNG](after-151/1920x1080/vistula_mouth-zoom24x.png) |

Dodatkowa próba zbliżenia dla przekopu przy skali około 63 m/px: [1600×900](after-151/1600x900/vistula_spit_canal-trial-63m-per-px.png), [1920×1080](after-151/1920x1080/vistula_spit_canal-trial-63m-per-px.png).

## Geometria i wybór regionów

- Punkt kanału przy 19.312°E, 54.357°N jest pokryty przez poligon wody BDOT10k. W pakiecie bazowym hit-test zwracał `PL-ADM1-22`; po odjęciu wody nie zwraca regionu lądu.
- Półwysep Helski pozostaje w jednej składowej lądu między Władysławowem, Jastarnią i końcem Helu.
- Mierzeja Wiślana zachowuje ciągłość po obu stronach przekopu: odcinek zachodni obejmuje punkty w rejonie Sztutowa i Kątów Rybackich, a wschodni Krynicę Morską i Piaski. Kanał stanowi przerwę wodną między tymi odcinkami.
- Punkty w Zatoce Puckiej, Zalewie Wiślanym, przy przekopie i przy ujściu Wisły nie trafiają w ląd; Frombork pozostaje w `PL-ADM1-28`, a Hel w `PL-ADM1-22`.
- Test UI klika punkt w każdym z dwóch województw i sprawdza ID wybranego regionu. Test GIS dodatkowo sprawdza niezmienione powierzchnie administracyjne PRG, otwory w geometrii oraz komponenty obu półwyspów.

Wyniki są w `tests/gis/test_europe_game_map.py` oraz `tests/ui/check_country_map_lod_real.gd`.

## Skala mapy

Przy `meters_per_map_unit = 1000` i `camera_base_scale = 0.1665048896 px/map unit` kamera zachowuje logiczny viewport 1600×836 px w obu oknach, zgodnie z manifestem trasy #204 i `canvas_items` stretch. Maksymalny produkcyjny zoom 24× daje **250.243 m/px logicznego viewportu**; widoczny obszar ma ok. 400.4×209.2 km. W pliku 1920×1080 treść jest skalowana 1,2×, więc skala wynosi **208.536 m na piksel PNG**, przy tym samym obszarze geograficznym. Próbę **63.000 m/px logicznego viewportu** wykonano przez testowe ustawienie zoomu 95.3306×; widoczny obszar ma ok. 100.8×52.7 km, a w PNG 1920×1080 odpowiada to 52.500 m/px. `MapCameraState.MAX_ZOOM` w kodzie produkcyjnym nadal wynosi 24.

## Profil wydajności

Użyto `tests/map/profile_adm0_runtime.gd` i zapisanej trasy [PR #204](../../artifacts/pr-28-map-performance/map-route.json): Europa 1×, Polska 3×, Zalew Wiślany 4,5×, Półwysep Helski 6×, Tatry 9× i Sudety 5×. Odtwarzane są zapisane bezwzględne punkty EPSG:3035. Profil obejmuje 6 widoków, 3 powtórzenia, 2 rozdzielczości, 8500 ms pomiaru, 180 klatek rozgrzewki, 60 klatek stabilizacji, aktywne geometrie runtime i etykiety, zegar x4 oraz zamknięty panel porównania. Oba profile wykonano na Godot 4.8, OpenGL Compatibility, NVIDIA RTX 5060 Laptop GPU, VSync 144 Hz i fokusu okna. Surowe przebiegi to [`before-151.jsonl`](performance/before-151.jsonl) i [`after-151.jsonl`](performance/after-151.jsonl); agregaty są w [`summary.json`](performance/summary.json).

| Rozdzielczość | FPS przed → po | P95 ms przed → po | P99 ms przed → po | RAM Godota MiB przed → po | VRAM MiB przed → po |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1600×900 | 144.11 → 144.13 | 7.019 → 7.098 | 7.522 → 7.723 | 198.4 → 230.2 | 46.1 → 55.9 |
| 1920×1080 | 144.12 → 144.13 | 7.018 → 7.101 | 7.579 → 7.706 | 201.3 → 233.1 | 53.7 → 63.6 |

Czas inicjalizacji mapy wzrósł z 7532 do 11019 ms. Najdroższe przejście przy pierwszym budowaniu LOD 1→2 wzrosło z 375.8 do 442.2 ms; 0→1 z 123.2 do 133.2 ms. Po zbudowaniu cache mediana synchronicznego przejścia LOD mieściła się w przedziale 0.007–0.030 ms. Te pierwsze koszty powstają przed pomiarem stabilnego widoku, tak jak w metodologii #204.

Suma niekompresowanych plików mapy z allowlisty release PCK (bez metadanych kompozytu) wzrosła z **57,249,505 B (57.25 MB)** do **71,930,906 B (71.93 MB)**, czyli o 14,681,401 B. Po doliczeniu metadanych kompozytu i manifestu BDOT10k payload mapy w PCK ma **71,938,426 B (71.94 MB)**. Cały wygenerowany katalog pakietu wraz ze źródłami i manifestami wzrósł z **78,049,885 B (78.05 MB)** do **108,781,595 B (108.78 MB)**, czyli o 30,731,710 B. Osobny, 18,193,442-bajtowy wyciąg BDOT10k służy jako wejście budowania; nie jest umieszczony w pakiecie runtime. CI zapisuje też skompresowany rozmiar końcowego Windows PCK w podsumowaniu walidacji.

Metryka RAM odpowiada pomiarowi alokacji statycznej Godota używanemu w #204; nie jest to systemowy working set procesu. Pełny zestaw surowych prób zachowuje zakresy, maksymalne klatki i koszty poszczególnych przejść LOD.

## Testy i ograniczenia

`tools/run_tests.py --map-data data/generated/europe-game-5.1.1-prg-2025`: **51 PASS, 0 FAIL, 0 SKIP**; Python runner 60/60 i GIS 106/106. Test realnych punktów wybrzeża po zmianach: 11/11, pakiet bazowy: 11/11. Pełny realny test UI po zmianach: 161 PASS, 13 FAIL; pakiet bazowy: 160 PASS, 14 FAIL. Wszystkie 13 niepowodzeń po zmianach dotyczą istniejącego rozmieszczenia etykiet krajów/miast przy skali Europy. Pakiet bazowy miał dodatkowy błąd koloru warstwy ludności przy zbliżeniu; po zmianach ten test przechodzi. Nie pojawiła się nowa klasa niepowodzeń.

## Źródło i wydanie

Wyciąg pochodzi z warstwy BDOT10k `OT_PTWP_A` GUGiK, oryginalny układ EPSG:2180. Data `Last-Modified` pliku źródłowego: 2026-12-23; pełny SHA-256: `0b9150db9a1832b1aa68fce2a44426dfb9e0b3612298f8ad484f8831578da142`. Plik wyciągu ma 58 022 obiekty i SHA-256 `2cfc02206df65538b0021df65d0d4f528eebbb8a27afbd74f047856962c4df0a`. W PCK dołączony jest manifest `source/bdot10k/manifest.json` (1 662 B), z warunkami wykorzystania i atrybucją; sam plik wyciągu pozostaje wejściem budowania. Rejestr licencji i atrybucję opisują [`DATA_LICENSING.md`](../../docs/data/DATA_LICENSING.md) i [`ATTRIBUTIONS.md`](../../ATTRIBUTIONS.md). Test PCK weryfikuje manifest źródła, licencję, atrybucję i zgodność SHA z maską w metadanych kompozytu.

## Wnioski dla #206 i #208

- **#206:** W tym samym regionie trzeba odróżniać geometrię administracyjną PRG od renderowanej powierzchni lądu po odjęciu wód. Stabilne ID, powierzchnia administracyjna, hit-test i wspólne granice są zachowane, choć maska zmienia liczbę składowych lądu. Wersjonowany format offline powinien zachować tę semantykę, otwory i wyspy, zapisywać wspólne krawędzie raz z kierunkowymi odwołaniami oraz mierzyć błąd kwantyzacji. Testy powinny sprawdzać szwy i szczeliny na granicach niezależnie czytanych fragmentów. Tutaj niekompresowane produkty mapy z allowlisty PCK zajmują 71.93 MB, a pierwsze ładowanie trwało 11.02 s; te wartości są punktem odniesienia dla formatu i pomiarów dekodowania.
- **#208:** 66 renderowanych regionów Europy i szczegółowy brzeg dwóch województw nie dają jeszcze bezpiecznej prognozy dla całego świata. Próbka powinna objąć Niemcy, Japonię, USA z Alaską i południkiem 180°, Indonezję oraz Monako, z odpowiednimi projekcjami lokalnymi. Osobno trzeba zapisać przyrost PCK, pamięć i koszt pierwszego LOD oraz oszacować przedział dla celów 3–5 GB i pułapu planistycznego 8 GB. Przy obecnej bazowej skali 63 m/px wymaga 95.33×; produkcyjny limit pozostaje 24× do osobnej decyzji. Europejski EPSG:3035 nie jest projekcją dla całego świata.
- W tej zmianie nie implementowano kafelkowania. Wyniki opisują pakiet i renderer, które są obecnie w PR #214, oraz kryteria do przyszłych prac #206/#208.
