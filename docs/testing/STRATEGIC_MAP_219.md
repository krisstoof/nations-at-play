# Mapa strategiczna ADM0 i ADM1 · #219

Baza `281f53e617e42b6459e275056c964a74237d62e6`. Oba warianty korzystają z Natural Earth 5.1.1, PRG 2025 i maski wody BDOT10k z 23.12.2026. Środowisko porównawcze to Windows, Godot `4.8.stable.steam.6b1d9928d`, OpenGL Compatibility, Ryzen 9 8940HX i GeForce RTX 5060 Laptop GPU.

## Geometria

| Tolerancja GEOS w EPSG:3035 | Wierzchołki po uproszczeniu | Górna granica błędu ekranowego przy 24× |
|---:|---:|---:|
| 20 m | 313 094 | 0,22 px (53,65 m) |
| **35 m** | **270 024** | **0,44 px (108,60 m)** |

Przed uproszczeniem sieć miała 654 324 wierzchołki. Skala referencyjna przy 24× to 250,2 m/px w obu oknach. Łączna powierzchnia aktywnych jednostek po obu uproszczeniach wynosi 9 725 167 374 610,322 m², a różnica symetryczna całego pokrycia wynosi 0 m². Uzgodnienie węzłów przed uproszczeniem, ze snapem 0,00001 m na potrzeby domknięcia szwów overlay, zmieniło łącznie około 0,0000067 m². Obrys Polski w ADM0 powstaje z tych samych wielokątów co w ADM1. Testy obejmują styki, oba wnętrza sąsiadów, punkt na krawędzi, otwory, wyspy, enklawę, Hel, otwartą wodę, Mierzeję i Zalew Wiślany.

Dwa lokalne importy Europy dały identyczne SHA-256 dla wszystkich 66 plików. Geometria gry ma SHA-256 `0c7971560617c2affa50571b4324f0fb8fe2191a0a42d7d4f0b2e0a545e15c14`. Niezależny audyt źródłowego PRG nadal wykazuje około 8777 km² obszaru A00 poza sumą źródłowych województw A01. Widok ADM0 gry zachowuje definicję Polski opartą na sumie powierzchni ADM1 z maską wody. Porównanie to nie zmienia źródeł administracyjnych.

## Start i rozmiar

| Miernik | Przed | Po |
|---|---:|---:|
| Czas od utworzenia sceny do gotowej mapy, mediana 3 prób | 5,229 s | 2,416 s |
| Zakres trzech startów | 4,960–5,235 s | 2,369–2,685 s |
| Szczyt alokacji statycznych Godota przy starcie, mediana | 422,7 MiB | 216,8 MiB |
| Wygenerowane dane kompozytowe wraz z kopiami źródłowymi | 112,11 MB | 69,47 MB |
| PCK Windows | 106,97 MB | 43,41 MB |

Próby uruchamiały świeży proces przy 1600×900. Alokacje Godota są odczytem silnika. Pomiar nie obejmuje szczytu pamięci procesu Windows, wymuszonego opróżniania pamięci podręcznej systemu ani słabszego sprzętu. Surowe wyniki startu są dostępne [przed zmianą](../../artifacts/pr-219-strategic-map/before-startup.jsonl) i [po zmianie](../../artifacts/pr-219-strategic-map/after-startup.jsonl). Ostateczny PCK uruchomił się z pustego katalogu. Próba potwierdziła 66 rysowanych geometrii, 16 regionów symulacji, wybór Niemiec, Berlin, kontekst oraz pochodzenie maski BDOT10k. Pakiet zawiera dane mapy ADM0 i ADM1.

Trasa #28 obejmowała sześć widoków, po trzy przebiegi dla każdego widoku i okna. Pomiar zbierał klatki przez 1 s po rozgrzewce i stabilizacji kamery. Okno zachowało fokus we wszystkich 36 próbach każdej wersji. Zakresy w tabeli obejmują mediany po widokach.

| Okno | P95 klatki przed → po | P99 klatki przed → po | Alokacje Godota na trasie przed → po |
|---|---:|---:|---:|
| 1600×900 | 7,03–7,06 → 7,03–7,07 ms | 7,10–7,90 → 7,23–7,79 ms | 234,4 → 161,3 MiB |
| 1920×1080 | 7,05–7,08 → 7,04–7,06 ms | 7,19–7,71 → 7,12–7,78 ms | 236,4–237,3 → 163,3–164,2 MiB |

Największy wzrost mediany P99 wyniósł około 9,8% przy Zalewie Wiślanym w 1600×900. Liczba zmierzonych klatek ponad 16 ms spadła z jednej do zera. Dane zawierają też koszt zmiany widoku, krok symulacji i VRAM. [Trasa przed](../../artifacts/pr-219-strategic-map/before.jsonl) · [Trasa po](../../artifacts/pr-219-strategic-map/after.jsonl)

## Kadry porównawcze

| Widok | 1600×900 | 1920×1080 |
|---|---|---|
| Europa, maksymalne oddalenie | [Przed](../../artifacts/pr-219-strategic-map/before/max-zoom-1600x900.png) · [Po](../../artifacts/pr-219-strategic-map/after/max-zoom-1600x900.png) | [Przed](../../artifacts/pr-219-strategic-map/before/max-zoom-1920x1080.png) · [Po](../../artifacts/pr-219-strategic-map/after/max-zoom-1920x1080.png) |
| Polska, 5× | [Przed](../../artifacts/pr-219-strategic-map/before/poland-closeup-1600x900.png) · [Po](../../artifacts/pr-219-strategic-map/after/poland-closeup-1600x900.png) | [Przed](../../artifacts/pr-219-strategic-map/before/poland-closeup-1920x1080.png) · [Po](../../artifacts/pr-219-strategic-map/after/poland-closeup-1920x1080.png) |
| Hel, 24× | [Przed](../../artifacts/pr-219-strategic-map/before/hel-1600x900.png) · [Po](../../artifacts/pr-219-strategic-map/after/hel-1600x900.png) | [Przed](../../artifacts/pr-219-strategic-map/before/hel-1920x1080.png) · [Po](../../artifacts/pr-219-strategic-map/after/hel-1920x1080.png) |
| Mierzeja Wiślana, 24× | [Przed](../../artifacts/pr-219-strategic-map/before/vistula-spit-1600x900.png) · [Po](../../artifacts/pr-219-strategic-map/after/vistula-spit-1600x900.png) | [Przed](../../artifacts/pr-219-strategic-map/before/vistula-spit-1920x1080.png) · [Po](../../artifacts/pr-219-strategic-map/after/vistula-spit-1920x1080.png) |

Kadry uruchamiają tę samą scenę gry i te same kamery w obu pakietach. Ujęcia wybrzeża pokazują ląd i wodę przy największym obsługiwanym zbliżeniu. Cienka linia granicy administracyjnej na wodzie jest widoczna również w bazie.

## Weryfikacja kampanii

Test kompozytu uruchamia scenę, przechodzi przez próg ADM0/ADM1 w obu kierunkach, zmienia tryb i zleca inwestycję w województwie. Odczyt zapisu ze starszym widokiem bez pola `map_crs` przywraca ID województwa, 16 regionów, datę, saldo i inwestycję. Wycofane ID powiatu pozostawia pusty wybór.

Długa próba na rzeczywistych danych po uzgodnieniu budżetu otwarcia w fixture kończy wszystkie 80 dużych inwestycji w bazie oraz w tej zmianie. Oba przebiegi mają te same 23 niezaliczone asercje dotyczące układu dziennika, liczników odświeżeń i wygaszania znaczników. `run_game_hud_tests.gd --real` kończy się kodem Windows `3221225477` w obu wersjach. Dodatkowy `check_finance_real.gd` w obu wersjach odwołuje się do nieobecnej kontrolki postępu. Te trzy próby odnotowano oddzielnie od przechodzących testów mapy, trybów, zapisu i PCK.

## Odtworzenie

```powershell
python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --output-dir data/generated/prg-pl-2025-strategic
python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025-strategic --europe-dir data/generated/europe-5.1.1 --output-dir data/generated/europe-game-strategic
python tools/run_tests.py --real --benchmarks --prg-data data/generated/prg-pl-2025-strategic --map-data data/generated/europe-game-strategic
godot --path . --script res://tests/map/profile_adm0_runtime.gd -- --suite=route --route_duration_ms=1000 --revision=<sha> --output=<jsonl>
godot --path . --script res://tests/map/capture_context_map.gd -- --strategic=on --output=<katalog>
```

Do prób graficznych i eksportu umieść wybrany pakiet w `data/generated/europe-game-5.1.1-prg-2025` w izolowanym projekcie testowym. W eksporcie użyj `tools/release/windows.cfg` i `godot --headless --path . --export-pack "Windows Desktop" <plik.pck>`. Z pustego katalogu uruchom `godot --headless --main-pack <plik.pck> --script <ścieżka-do>/tests/exported_pck_probe.gd`.
