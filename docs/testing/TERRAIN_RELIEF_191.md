# Odbiór reliefu mapy #191

## Kadry z gry

Scena główna w Godot 4.8 Compatibility, lokalna mapa Europy po #151. W każdej parze pozycja kamery i zoom są takie same. Cienie wyłączone, wariant 18% i wariant 30% pokazują, ile detalu pozostaje czytelne przy etykietach i granicach. Przełącznik w grze włącza 18%.

| Widok | 1600×900 | 1920×1080 |
| --- | --- | --- |
| Alpy i Europa | [wył.](../../artifacts/pr-191-relief/1600x900/alps-off.png) · [18%](../../artifacts/pr-191-relief/1600x900/alps-subtle.png) · [30%](../../artifacts/pr-191-relief/1600x900/alps-strong.png) | [wył.](../../artifacts/pr-191-relief/1920x1080/alps-off.png) · [18%](../../artifacts/pr-191-relief/1920x1080/alps-subtle.png) · [30%](../../artifacts/pr-191-relief/1920x1080/alps-strong.png) |
| Polska, Sudety i Tatry | [wył.](../../artifacts/pr-191-relief/1600x900/poland-off.png) · [18%](../../artifacts/pr-191-relief/1600x900/poland-subtle.png) · [30%](../../artifacts/pr-191-relief/1600x900/poland-strong.png) | [wył.](../../artifacts/pr-191-relief/1920x1080/poland-off.png) · [18%](../../artifacts/pr-191-relief/1920x1080/poland-subtle.png) · [30%](../../artifacts/pr-191-relief/1920x1080/poland-strong.png) |
| Małopolskie i Tatry | [wył.](../../artifacts/pr-191-relief/1600x900/malopolskie-off.png) · [18% 500 m](../../artifacts/pr-191-relief/1600x900/malopolskie-subtle.png) · [18% 1000 m](../../artifacts/pr-191-relief/1600x900/malopolskie-subtle-1000m.png) · [30%](../../artifacts/pr-191-relief/1600x900/malopolskie-strong.png) | [wył.](../../artifacts/pr-191-relief/1920x1080/malopolskie-off.png) · [18% 500 m](../../artifacts/pr-191-relief/1920x1080/malopolskie-subtle.png) · [18% 1000 m](../../artifacts/pr-191-relief/1920x1080/malopolskie-subtle-1000m.png) · [30%](../../artifacts/pr-191-relief/1920x1080/malopolskie-strong.png) |
| Mierzeja Wiślana | [wył.](../../artifacts/pr-191-relief/1600x900/vistula-spit-off.png) · [wł.](../../artifacts/pr-191-relief/1600x900/vistula-spit-subtle.png) | [wył.](../../artifacts/pr-191-relief/1920x1080/vistula-spit-off.png) · [wł.](../../artifacts/pr-191-relief/1920x1080/vistula-spit-subtle.png) |

Odtworzenie przez Godota z aktywnym rendererem graficznym:

```powershell
godot --path . --script res://tests/map/capture_terrain_relief.gd
```

Przebieg graficzny sprawdził rejestrację rastra po przesunięciu kamery, zachowanie zaznaczenia, płaską warstwę ludności, brak źródła i dziesięć powrotów 24× → 1× → 24×. Próbki Zalewu Wiślanego i Bałtyku zachowały te same piksele po włączeniu reliefu i zwracały pusty wynik hit testu lądu.

Import offline odtworzył skróty wszystkich trzech rastrów. Piksele w dwóch kolumnach lub wierszach wspólnego marginesu zgadzały się na 49 stykach kafli 4000 m, 72 stykach 1000 m i 283 stykach 500 m. Wyeksportowany lokalnie Windows PCK miał 106 578 868 bajtów. Sonda uruchomiona z PCK odczytała indeks, notę i nagłówki trzech rastrów oraz uruchomiła mapę.

Końcowy `tools/run_tests.py --include-generated` dał 51 PASS, 0 FAIL, 0 SKIP, w tym 110 testów GIS. Test zapisu i odczytu przeszedł 269 sprawdzeń. Przed poprawką ten test odtworzył błąd zaokrąglenia przy wygaśnięciu znacznika po dokładnie 6 sekundach. Osobny przebieg z `--real` pominął siedem starszych testów wymagających pakietu PRG.

## Wydajność

Ta sama trasa #28, pakiet Europy po #151, AMD Ryzen 9 8940HX, NVIDIA GeForce RTX 5060 Laptop GPU, OpenGL Compatibility, VSync 144 Hz. Sześć punktów kamery w obu rozdzielczościach, trzy próby na każdy punkt i rozdzielczość dla każdego ustawienia. Końcowe porównanie używa 2,5 s na próbę ze zwykłą stabilizacją z profilu #28. Profil pauzuje zegar na przejściach i przywraca ten sam stan startowy. Odczyty pamięci statycznej Godota i VRAM pochodzą z liczników silnika.

```powershell
godot --path . --script res://tests/map/profile_adm0_runtime.gd -- --suite=route --relief=off --route_duration_ms=2500 --output=res://artifacts/pr-191-relief/route-off.jsonl --revision=191-threaded
godot --path . --script res://tests/map/profile_adm0_runtime.gd -- --suite=route --relief=on --route_duration_ms=2500 --output=res://artifacts/pr-191-relief/route-on.jsonl --revision=191-threaded
```

[Pomiar bez reliefu](../../artifacts/pr-191-relief/route-off.jsonl) · [pomiar z reliefem](../../artifacts/pr-191-relief/route-on.jsonl) · [metryka i trasa #28](MAP_PERFORMANCE_28.md).

Mediany z trzech powtórzeń. Pary w tabeli pokazują wartości bez reliefu i z reliefem.

| Okno | Widok | Raster (m) | FPS | P95 (ms) | P99 (ms) | RAM Godota (MB) | VRAM (MB) |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 1600×900 | Europa | 4000 | 144.58 → 144.38 | 6.98 → 6.99 | 7.09 → 7.08 | 242.61 → 242.61 | 44.91 → 51.98 |
| 1600×900 | Polska | 4000 | 144.40 → 144.45 | 6.98 → 6.98 | 7.32 → 7.23 | 242.67 → 242.67 | 44.95 → 52.03 |
| 1600×900 | Zalew Wiślany | 1000 | 144.38 → 144.27 | 6.97 → 7.00 | 7.10 → 7.35 | 242.66 → 242.67 | 44.92 → 64.48 |
| 1600×900 | Półwysep Helski | 1000 | 144.60 → 144.38 | 6.98 → 6.99 | 7.04 → 7.04 | 242.66 → 242.66 | 44.92 → 64.47 |
| 1600×900 | Tatry | 1000 | 144.62 → 144.31 | 6.98 → 6.99 | 7.34 → 7.15 | 242.66 → 242.66 | 44.91 → 64.47 |
| 1600×900 | Sudety | 1000 | 144.53 → 144.39 | 6.97 → 6.98 | 7.44 → 7.47 | 242.66 → 242.67 | 44.92 → 64.48 |
| 1920×1080 | Europa | 4000 | 144.52 → 144.32 | 6.99 → 6.98 | 7.29 → 7.36 | 244.76 → 244.77 | 52.16 → 59.24 |
| 1920×1080 | Polska | 1000 | 144.43 → 144.48 | 6.99 → 6.99 | 7.32 → 7.38 | 245.64 → 245.65 | 52.99 → 72.54 |
| 1920×1080 | Zalew Wiślany | 1000 | 144.45 → 144.53 | 6.97 → 6.99 | 7.25 → 7.47 | 245.63 → 245.64 | 52.96 → 72.52 |
| 1920×1080 | Półwysep Helski | 1000 | 144.57 → 144.63 | 7.00 → 6.99 | 7.38 → 7.04 | 245.63 → 245.64 | 52.96 → 72.51 |
| 1920×1080 | Tatry | 500 | 144.38 → 144.43 | 6.98 → 6.98 | 7.25 → 7.25 | 245.63 → 245.63 | 52.95 → 109.95 |
| 1920×1080 | Sudety | 1000 | 144.48 → 144.39 | 6.98 → 7.00 | 7.26 → 7.30 | 245.64 → 245.64 | 52.96 → 72.52 |

Największa zmiana mediany P95 wyniosła +0.36%.
Bez reliefu średni FPS pojedynczej próby mieścił się w zakresie 143.31–144.65. Najdłuższa klatka w pomiarze to 22.00 ms (Europa), a najdłuższa pierwsza klatka po przejściu miała 6.85 ms.
Z reliefem średni FPS pojedynczej próby mieścił się w zakresie 143.17–144.65. Najdłuższa klatka w pomiarze to 27.44 ms (Europa), a najdłuższa pierwsza klatka po przejściu miała 6.88 ms.

VSync ogranicza FPS do możliwości monitora. RAM w tabeli to alokacje statyczne Godota, bez pomiaru całego zbioru roboczego procesu. Przyrost VRAM odpowiada pełnym teksturom przeglądu i detalu. Porównanie obejmuje rozgrzane kadry tej trasy, z pierwszą klatką przejścia odnotowaną osobno.

W każdym wariancie jedna klatka przekroczyła 16 ms. Oba zdarzenia były pierwszą klatką pomiaru Europy, a pomiary przypisały większość czasu do przerwy głównej pętli (20,07 i 25,18 ms). W tych klatkach profiler nie próbkował GPU, więc wyniki nie rozstrzygają przyczyny. W żadnej próbie nie było klatki powyżej 50 ms. Wszystkie trzy powtórzenia każdego kadru z reliefem użyły tego samego oczekiwanego poziomu.
