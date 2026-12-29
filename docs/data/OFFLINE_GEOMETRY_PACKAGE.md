# Pakiet geometrii offline

`tools/gis/geometry_package.py` buduje wersjonowany strumień `NAPGEO2\0` i manifest JSON. Każdy chunk jest niezależnie kompresowany gzip i ma offset, rozmiar, warstwę, LOD, zasięg oraz SHA-256 przed i po kompresji. Manifest przechowuje kanoniczne sumy SHA-256 produktów źródłowych. Builder odrzuca produkt zależny, którego zapisany hash geometrii nie odpowiada wejściowemu `map_geometry.json`; czytnik zachowuje te hashe i weryfikuje linki przy otwarciu manifestu.

Python oraz Godot tworzą indeksy chunków i LOD podczas otwarcia manifestu. Odczyt chunka korzysta z klucza indeksu, sprawdza jego zakres i sumy kontrolne, a następnie dekompresuje wyłącznie żądany payload. Przy uszkodzeniu lub braku żądanego LOD Python może zwrócić dostępny niższy poziom.

## Współdzielone krawędzie

Administracyjne wielokąty przechowują wyłącznie skierowane odwołania do wspólnego rejestru krawędzi. Pełne współrzędne pierścieni nie są kopiowane do chunków regionów. Każda krawędź jest zapisana raz; kierunek i kolejność odwołań odtwarzają pierścienie zewnętrzne oraz otwory przy odczycie.

Builder dzieli współliniowe nakładające się odcinki na atomowe części w każdym wierzchołku wejściowym. W ten sposób długi odcinek sąsiada odpowiada kilku krótszym odcinkom na tej samej granicy. Identyfikator krawędzi jest stabilnym BLAKE2b-128 z kanonicznych końców. Kwantyzacja ma krok `1e-12` jednostki mapy; na zainstalowanym kompozycie wszystkie wspólne wierzchołki były zgodne, a zmierzony błąd wyniósł 0 jednostek mapy. Unikalne odcinki są dzielone na kafle 500 jednostek mapy i porcje po maksymalnie 2048 krawędzi. ID chunków zawierają produkt, warstwę, LOD oraz lokalny identyfikator.

Maska wody pozostaje osobną warstwą produktów źródłowych i nie jest zapisywana jako granica administracyjna.

## Mapa Europy i testy

Rzeczywisty pakiet powstał z sześciu produktów kompozytu Europy w EPSG:3035: PRG 2025, Natural Earth 5.1.1 oraz ADM2 LOD1 i LOD2. Zachowano metadane pochodzenia i warunki redystrybucji: GUGiK dla PRG i BDOT10k, Natural Earth jako public domain. Odczyt i topologia przeszły na wszystkich 66 regionach, 901 otworach i 380 powiatach. Testy sprawdziły Hel, zachodni i wschodni koniec Mierzei Wiślanej, Frombork, Bornholm, Gotland, obszar zalewu w otworze, oba LOD-y, kompletność komponentów oraz zgodność współdzielonych referencji. Dodatkowe przypadki syntetyczne sprawdzają różne podziały krawędzi, szew kafla i południk 180°.

Wynik bieżącego kompozytu: 14 132 chunki, 411 667 unikalnych krawędzi i 240 409 wspólnych krawędzi; `geometry.bin` ma 49 012 012 B, a manifest 6 913 291 B. Produkty źródłowe geometrii JSON mają łącznie 75 087 914 B.

Polecenia testowe na Windows:

```powershell
.\.venv\Scripts\python.exe -X utf8 -m unittest tests.gis.test_geometry_package -v
.\.venv\Scripts\python.exe -X utf8 -m unittest tests.gis.test_geometry_package_real_data -v
.\.venv\Scripts\python.exe -X utf8 tools/run_tests.py --include-generated --suite tests/map/run_real_geometry_package_tests.gd
.\.venv\Scripts\python.exe -X utf8 tools/release/profile_geometry_pck.py --godot <godot-4.8> --project (Get-Location).Path --output-dir $env:TEMP --runs 3
```

Profil PCK eksportuje Windows Desktop z tego samego kompozytu, montuje każdy PCK offline i sprawdza, że jego wariant nie zawiera drugiej reprezentacji geometrii. Pomiar trzech prób na Godot 4.8.stable.steam.6b1d9928d:

| Pomiar | Pakiet binarny | JSON |
| --- | ---: | ---: |
| Rozmiar PCK | 359 084 312 B | 378 247 392 B |
| Start mapy (mediana, zakres) | 19,26 s (18,65–19,41 s) | 6,19 s (5,96–6,47 s) |
| Odczyt LOD1 (mediana, zakres) | 43,2 ms (41,8–43,5 ms) | 34,3 ms (33,4–36,5 ms) |
| Odczyt LOD2 (mediana, zakres) | 133,7 ms (130,1–134,1 ms) | 109,2 ms (104,9–115,5 ms) |
| Szczyt alokacji statycznych Godota | 766 456 086 B | 562 321 040 B |

Eksport binarny jest o 19 163 080 B (5,07%) mniejszy. Na tej maszynie start, LOD i szczyt alokacji wypadają gorzej z powodu dekompresji i odtworzenia wielokątów. W CI profil zbiera dodatkowo szczyt RSS procesu przez `/usr/bin/time`. Profil używa dokładnie tych samych produktów Europy i wyklucza surowe archiwa.

Implementacja dotyczy synchronicznego formatu i odczytu z #206. Nie uruchamia asynchronicznego doczytywania z #207.
