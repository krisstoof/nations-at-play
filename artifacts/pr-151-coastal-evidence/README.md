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

Dodatkowa próba zbliżenia dla przekopu przy skali około 63 m/px. [1600×900](after-151/1600x900/vistula_spit_canal-trial-63m-per-px.png) · [1920×1080](after-151/1920x1080/vistula_spit_canal-trial-63m-per-px.png)

### Czerwony pas na Mierzei Wiślanej

| Widok przy 63 m/px | PR #214 przed poprawką szwu (8a7ea5a) | PR #214 po poprawce |
| --- | --- | --- |
| 1600×900 | [PNG](before-seam-fix/1600x900/vistula_spit_seam-trial-63m-per-px.png) | [PNG](after-151/1600x900/vistula_spit_seam-trial-63m-per-px.png) |
| 1920×1080 | [PNG](before-seam-fix/1920x1080/vistula_spit_seam-trial-63m-per-px.png) | [PNG](after-151/1920x1080/vistula_spit_seam-trial-63m-per-px.png) |

Ujęcia „przed poprawką szwu” wczytują zachowany pakiet z rewizji `8a7ea5a` w aktualnym rendererze, przez ścieżkę zgodności starszych pakietów.

Natural Earth i PRG prowadzą linię brzegową Mierzei w różnych miejscach. Pas o powierzchni ok. 9,75 km² wypadł poza polski ląd PRG i zaliczał się w Natural Earth do Polski. Algorytm zszywania dopisywał całą tę różnicę do `ADM0-RU`. Wystarczył kontakt z Rosją na jednym końcu, a krawędzie powstałe podczas cięcia do PRG również mogły zostać policzone jako wspólna granica. W punkcie 19.517603°E, 54.410849°N test przed poprawką rzeczywiście zwracał `ADM0-RU`.

Przy tej samej pozycji kamery próbka na środku obszaru mapy zmienia kolor z czerwonego RGB (199, 142, 142) na kolor wody RGB (17, 27, 41) w obu rozdzielczościach.

Budowa mierzy teraz kontakt z oryginalnymi wspólnymi krawędziami Natural Earth, z tolerancją 1 cm na błędy obliczeń przecięcia. Pas z większym kontaktem z linią brzegową niż z granicą lądową pozostaje wodą w widoku gry. Audyt pokrycia wykazał spadek obszaru dopisanego do sąsiadów o 9 750 691 m². W tym samym oknie aktywne lądy PRG i Natural Earth zastępują szare tło z niezależnie uproszczonego źródła. Linie powiatów w tym oknie są przycinane do wyświetlanego lądu. GIS sprawdza cztery punkty dawnego pasa, kanał, polski i rosyjski ląd oraz brak tła w oknie wybrzeża. Punkty testowe na granicach lądowych z Czechami, Słowacją i Niemcami zachowują przypisania.

### Obrysy polityczne i hydrografia

W pierwszej rewizji renderer deduplikował wszystkie pierścienie lądu, łącznie z krawędziami i otworami po odjęciu wód BDOT10k. Budował z nich zwykłe linie państw i obrysy zaznaczenia. Stąd wzrost z 78 840 do 234 276 segmentów. Obecnie obrys państw ma 83 314 segmentów. Plik `map_polish_outlines.json` zawiera oddzielne linie polityczne oraz 5 528, 10 496 i 40 208 segmentów hydrografii dla kolejnych LOD. Przy progach 4× i 8× włączają się LOD 1 i 2, z istniejącą histerezą. Uproszczenie linii hydrografii (300, 80 i 10 m) dotyczy obrysu. Wszystkie 16 wielokątów województw było identycznych w pakietach bezpośrednio przed poprawką szwu i po niej. Próby UI przechodzą przez wszystkie poziomy i wracają do LOD 0. Ciągłość obu półwyspów, polski ląd i przekop sprawdzają testy GIS.

## Geometria i wybór regionów

- Punkt kanału przy 19.312°E, 54.357°N jest pokryty przez poligon wody BDOT10k. W pakiecie bazowym hit-test zwracał `PL-ADM1-22`; po odjęciu wody nie zwraca regionu lądu.
- Półwysep Helski pozostaje w jednej składowej lądu między Władysławowem, Jastarnią i końcem Helu.
- Mierzeja Wiślana zachowuje ciągłość po obu stronach przekopu: odcinek zachodni obejmuje punkty w rejonie Sztutowa i Kątów Rybackich, a wschodni Krynicę Morską i Piaski. Kanał stanowi przerwę wodną między tymi odcinkami.
- Punkty w Zatoce Puckiej, Zalewie Wiślanym, przy przekopie i przy ujściu Wisły nie trafiają w ląd; Frombork pozostaje w `PL-ADM1-28`, a Hel w `PL-ADM1-22`.
- Test UI klika punkt w każdym z dwóch województw i sprawdza ID wybranego regionu. Test GIS dodatkowo sprawdza niezmienione powierzchnie administracyjne PRG, otwory w geometrii oraz komponenty obu półwyspów.

Wyniki są w `tests/gis/test_europe_game_map.py` oraz `tests/ui/check_country_map_lod_real.gd`.

## Skala mapy

Przy `meters_per_map_unit = 1000` i `camera_base_scale = 0.1665048896 px/map unit` kamera zachowuje logiczny viewport 1600×836 px w obu oknach, zgodnie z manifestem trasy #204 i `canvas_items` stretch. Maksymalny produkcyjny zoom 24× daje **250.243 m/px logicznego viewportu**; widoczny obszar ma ok. 400.4×209.2 km. W pliku 1920×1080 treść jest skalowana 1,2×, więc skala wynosi **208.536 m na piksel PNG**, przy tym samym obszarze geograficznym. Próbę **63.000 m/px logicznego viewportu** wykonano przez testowe ustawienie zoomu 95.3306×; widoczny obszar ma ok. 100.8×52.7 km, a w PNG 1920×1080 odpowiada to 52.500 m/px. `MapCameraState.MAX_ZOOM` w kodzie produkcyjnym nadal wynosi 24.

## Profil wydajności przed poprawką szwu

Użyto `tests/map/profile_adm0_runtime.gd` i zapisanej trasy [PR #204](../../artifacts/pr-28-map-performance/map-route.json): Europa 1×, Polska 3×, Zalew Wiślany 4,5×, Półwysep Helski 6×, Tatry 9× i Sudety 5×. Odtwarzane są zapisane bezwzględne punkty EPSG:3035. Profil obejmuje 6 widoków, 3 powtórzenia, 2 rozdzielczości, 8500 ms pomiaru, 180 klatek rozgrzewki, 60 klatek stabilizacji, aktywne geometrie runtime i etykiety, zegar x4 oraz zamknięty panel porównania. Oba profile wykonano na Godot 4.8, OpenGL Compatibility, NVIDIA RTX 5060 Laptop GPU, VSync 144 Hz i fokusu okna. Surowe przebiegi to [`before-151.jsonl`](performance/before-151.jsonl) i [`after-151.jsonl`](performance/after-151.jsonl); agregaty są w [`summary.json`](performance/summary.json).

| Rozdzielczość | FPS przed → po | P95 ms przed → po | P99 ms przed → po | RAM Godota MiB przed → po | VRAM MiB przed → po |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1600×900 | 144.11 → 144.13 | 7.019 → 7.098 | 7.522 → 7.723 | 198.4 → 230.2 | 46.1 → 55.9 |
| 1920×1080 | 144.12 → 144.13 | 7.018 → 7.101 | 7.579 → 7.706 | 201.3 → 233.1 | 53.7 → 63.6 |

Czas inicjalizacji mapy wzrósł z 7532 do 11019 ms. Najdroższe przejście przy pierwszym budowaniu LOD 1→2 wzrosło z 375.8 do 442.2 ms; 0→1 z 123.2 do 133.2 ms. Po zbudowaniu cache mediana synchronicznego przejścia LOD mieściła się w przedziale 0.007–0.030 ms. Te pierwsze koszty powstają przed pomiarem stabilnego widoku, tak jak w metodologii #204.

Suma niekompresowanych plików mapy z allowlisty release PCK (bez metadanych kompozytu) wzrosła z **57,249,505 B (57.25 MB)** do **71,930,906 B (71.93 MB)**, czyli o 14,681,401 B. Po doliczeniu metadanych kompozytu i manifestu BDOT10k payload mapy w PCK ma **71,938,426 B (71.94 MB)**. Cały wygenerowany katalog pakietu wraz ze źródłami i manifestami wzrósł z **78,049,885 B (78.05 MB)** do **108,781,595 B (108.78 MB)**, czyli o 30,731,710 B. Osobny, 18,193,442-bajtowy wyciąg BDOT10k służy jako wejście budowania; nie jest umieszczony w pakiecie runtime. CI zapisuje też skompresowany rozmiar końcowego Windows PCK w podsumowaniu walidacji.

Metryka RAM odpowiada pomiarowi alokacji statycznej Godota używanemu w #204. Pełny zestaw surowych prób zachowuje zakresy, maksymalne klatki i koszty poszczególnych przejść LOD. Dla każdej z tych dwóch wcześniejszych wersji 36 pomiarów pochodzi z jednego uruchomienia procesu, więc czasy zimnego startu i pierwszego wejścia LOD mają po jednej obserwacji.

## Profil wydajności po poprawce szwu

Trzy procesy Godota wykonują po jednym powtórzeniu trasy #204, obejmującym po sześć odcinków w obu rozdzielczościach. Razem daje to po trzy próbki dla widoku i rozdzielczości oraz trzy niezależne starty procesu z pustym cache'em LOD. W pomiarze pozostawiono pamięć podręczną systemu operacyjnego. Każdy proces zaczyna od 1600×900, więc pierwsze wejścia LOD 1 i 2 są mierzone w tej rozdzielczości. Pomiary 1920×1080 zaczynają się po rozgrzaniu LOD. Poniższe polecenie odtwarza pojedynczy proces.

```powershell
& $godot --path . --script res://tests/map/profile_adm0_runtime.gd -- --suite=route --route_repeats=1 --width=1600 --height=900 --output=res://artifacts/pr-151-coastal-evidence/performance/seam-fix-cold-1.jsonl
```

Wyniki 3 zimnych procesów zawierają [surowe przebiegi 1](performance/seam-fix-cold-1.jsonl), [2](performance/seam-fix-cold-2.jsonl) i [3](performance/seam-fix-cold-3.jsonl) oraz [podsumowanie z medianami i zakresem](performance/seam-fix-summary.json).

| Metryka | Przed #151 (1 start) | Przed poprawką szwu (1 start) | Po poprawce (mediana i zakres 3 startów) |
| --- | ---: | ---: | ---: |
| Inicjalizacja mapy | 7,53 s | 11,02 s | 4,40 s (4,33–4,51 s) |
| Szczyt alokacji Godota w procesie | 732,3 MiB | 1 067,5 MiB | 419,5 MiB we wszystkich trzech próbach |
| Pierwsze przejście LOD 0→1 | 123,2 ms | 133,2 ms | 38,2 ms (34,0–45,5 ms) |
| Pierwsze przejście LOD 1→2 | 375,8 ms | 442,2 ms | 106,3 ms (102,4–106,9 ms) |

| Stabilny widok | FPS przed → po | P95 ms przed → po | P99 ms przed → po | RAM Godota MiB przed → po | VRAM MiB przed → po |
| --- | ---: | ---: | ---: | ---: | ---: |
| 1600×900 | 144,13 → 144,11 | 7,098 → 7,030 | 7,723 → 7,335 | 230,2 → 229,9 | 55,9 → 41,6 |
| 1920×1080 | 144,13 → 144,14 | 7,101 → 7,033 | 7,706 → 7,324 | 233,1 → 234,1 | 63,6 → 50,5 |

Tabela stabilnych widoków porównuje mediany z 18 próbek na rozdzielczość dla rewizji przed poprawką szwu i po niej. FPS dochodzi do limitu VSync 144 Hz. Główna poprawa dotyczy szczytu pamięci, ładowania i pierwszych przejść LOD. W 12 zmierzonych przejściach po rozgrzaniu cache'u koszt synchroniczny wynosił 0,030–0,079 ms, z medianą 0,032 ms. RAM po rozgrzaniu jest zbliżony. Pierwsze wejście LOD 2 nadal przekracza 100 ms i pozostaje kosztem do ograniczenia w #28.

W przygotowaniu mapy ograniczono pracę na tablicach i słownikach. Polskie linie są wyprowadzane przy imporcie, klucze odcinków kraju i powiatów to wektory zamiast ciągów znaków, a indeksowanie wierzchołków siatek korzysta z upakowanej tablicy. Po walidacji regionu loader zwalnia jego surowe bufory JSON. Pierwsze wejście LOD nadal obejmuje parsowanie i walidację oddzielnego pliku ADM2 oraz budowę siatki. Pomiar zmian łącznie nie izoluje wpływu każdego z tych kroków.

Dodatkowy log ze zrzutów porównuje oba pakiety w jednym uruchomieniu aktualnego silnika. Wczytanie i walidacja trwały 2,42 s dla pakietu sprzed poprawki szwu i 2,54 s dla końcowego. Budowa warstw i konfiguracja sceny trwały odpowiednio 4,93 s i 1,87 s. Ten pomiar pomocniczy ma inną kolejność i warunki niż trasa #204. Wskazuje, że największy zysk na starcie przypada na budowę sceny. Szczegółowe wypełnienia nadal trzeba odczytać z JSON.

Nowy plik obrysów ma 3 325 113 B. Łączna wielkość niekompresowanych danych mapy z allowlisty PCK rośnie z 71 938 426 do 75 262 797 B, a cały katalog generowanych plików z 108 781 595 do 112 105 966 B. To koszt przeniesienia pracy z uruchomienia gry na import. Porównanie obejmuje metadane kompozytu i manifest BDOT10k.

## Testy i ograniczenia

Test GIS pakietu kompozytowego przeszedł 11/11 kontroli. Test wybrzeża `check_country_map_lod_real.gd --coast-only` przeszedł 53/53 kontroli w obu rozdzielczościach. Sprawdza obie strony granicy państwowej, wodę przy Mierzei, kliknięcia obu województw, budżet segmentów i zmianę widocznego LOD. Manifest potwierdza wymiary wszystkich 26 plików PNG oraz produkcyjny limit 24×.

Pełna walidacja `tools/run_tests.py --map-data data/generated/europe-game-5.1.1-prg-2025` zakończyła się wynikiem 51 PASS, 0 FAIL, 0 SKIP, w tym 60 testów runnera Python i 108 testów GIS.

Pełny realny test UI dał 211 PASS i 13 FAIL. Wszystkie niepowodzenia dotyczą istniejących problemów z zawieraniem etykiet państw w granicach i widocznością nazw miast na zbliżeniu. Poprzednia rewizja PR miała te same 13 niepowodzeń. W pierwotnym pakiecie sprzed #151 występował dodatkowy błąd koloru warstwy ludności przy zbliżeniu.

## Źródło i wydanie

Wyciąg pochodzi z warstwy BDOT10k `OT_PTWP_A` GUGiK, oryginalny układ EPSG:2180. Data `Last-Modified` pliku źródłowego: 2026-12-23; pełny SHA-256: `0b9150db9a1832b1aa68fce2a44426dfb9e0b3612298f8ad484f8831578da142`. Plik wyciągu ma 58 022 obiekty i SHA-256 `2cfc02206df65538b0021df65d0d4f528eebbb8a27afbd74f047856962c4df0a`. W PCK dołączony jest manifest `source/bdot10k/manifest.json` (1 662 B), z warunkami wykorzystania i atrybucją; sam plik wyciągu pozostaje wejściem budowania. Rejestr licencji i atrybucję opisują [`DATA_LICENSING.md`](../../docs/data/DATA_LICENSING.md) i [`ATTRIBUTIONS.md`](../../ATTRIBUTIONS.md). Test PCK weryfikuje manifest źródła, licencję, atrybucję i zgodność SHA z maską w metadanych kompozytu.

## Dalsze prace w #28, #206 i #208

- **#28.** Rozbić inicjalizację na odczyt, parsowanie, walidację, budowę siatek i przesłanie do GPU. Zmierzyć working set procesu obok alokacji raportowanych przez Godota. Sprawdzić doczytanie ADM2 przed wejściem na próg, unieważnienie pracy po szybkim oddaleniu oraz zwalnianie cache'u. Rozszerzyć trasę o szybkie przejścia LOD i ruch wzdłuż brzegu, z pomiarem czasu pierwszej widocznej klatki.
- **#206.** Zdefiniować osobne rekordy dla administracji, powierzchni lądu do hit-testów, obrysów politycznych i hydrografii na każdym LOD. Zapisywać wspólne krawędzie raz z kierunkowymi odwołaniami. Zmierzyć błąd kwantyzacji i zweryfikować szwy, otwory, wyspy, przecięcia z linią brzegową oraz dostępność każdego poziomu bez parsowania całego JSON. Punktem odniesienia jest 75,26 MB niekompresowanego payloadu mapy i pomiary zimnych startów w tym raporcie.
- **#208.** Powtórzyć próby dla Polski, Niemiec, Japonii, USA z Alaską i południkiem 180°, Indonezji oraz Monako, z odpowiednimi projekcjami lokalnymi. Zbierać rozmiary źródeł, przyrost PCK, liczbę jednostek i złożoność geometrii osobno dla warstw i LOD. Zmierzyć szczyt pamięci, koszt pierwszego odczytu i skalowanie cache'u przed podaniem przedziału dla celu 3–5 GB i pułapu 8 GB. Europejska próbka 66 regionów i dwóch szczegółowych województw jest tylko punktem odniesienia dla pilotażu.
