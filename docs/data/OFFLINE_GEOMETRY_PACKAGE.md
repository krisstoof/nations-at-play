# Prototyp binarnego pakietu geometrii offline

`tools/gis/geometry_package.py` pakuje wygenerowane produkty geometrii do jednego strumienia bajtów oraz manifestu JSON. Każdy fragment ma osobny strumień gzip (DEFLATE), sumę kontrolną, zakres bajtów, identyfikator warstwy, LOD, produkt źródłowy i zasięg mapy. Czytnik Pythona i runtime Godota przechodzą do wybranego fragmentu i rozpakowują jego zawartość. Odrzucają nieobsługiwaną wersję pakietu lub manifestu, brakujący fragment, niepoprawny zakres, błąd dekompresji i niezgodną sumę kontrolną. `read_chunk_or_lower_lod` próbuje najwyższego dostępnego LOD nie większego od żądanego.

Manifest zapisuje projekcję, jawną kolejność osi east/north, kierunek osi Y mapy, metry na jednostkę mapy, lokalny początek, metadane produktów źródłowych, rozmiar i skrót kanonicznego JSON, rozmiar i skrót pakietu oraz rozmiary skompresowane i rozpakowane i SHA-256 każdego fragmentu. Zawartość fragmentu to w tej wersji kanoniczny JSON UTF-8. Nagłówek binarny ma bajty `NAPGEO1\0`, po których następuje 32-bitowa wersja schematu little-endian. Offsety w manifeście są bezwzględnymi pozycjami w pliku.

## Wspólne krawędzie administracyjne

Dla produktów wielokątowych `shared_boundaries` kwantyzuje współrzędne mapy do całkowitych wielokrotności `1e-6` jednostki mapy, zapisuje każdy nieukierunkowany odcinek pierścienia raz i dodaje skierowane odwołania z ID regionu, wielokąta, pierścienia, indeksu odcinka i kierunku. Indeks obejmuje pierścienie zewnętrzne i otwory. Przy obecnej skali 1000 m na jednostkę mapy krok kwantyzacji wynosi 1 mm. Ładunek zapisuje maksymalny zmierzony błąd kwantyzacji w jednostkach mapy i metrach oraz liczbę wejściowych wierzchołków, unikalnych krawędzi i krawędzi wspólnych. Wspólny odcinek ma dwa skierowane odwołania, a odcinek z jednym odwołaniem należy do zewnętrznej granicy.

Aby ograniczyć rozmiar pojedynczego odczytu, odcinki trafiają do przestrzennych komórek o boku 500 jednostek mapy, według środka odcinka. Każda komórka jest niezależnym fragmentem.

Algorytm rozpoznaje wyłącznie odcinki, których końce zgadzają się po kwantyzacji. Nie dzieli długiego odcinka, aby dopasować go do kilku krótszych odcinków sąsiada, ani nie naprawia szczelin źródłowych. Podział przestrzenny geometrii bazuje na regionie i komponencie siatki; wypełnienie kontekstu oraz produkty obrysów i poziomów LOD mają osobne fragmenty. Próbka mierzy więc współdzielenie szwów tylko tam, gdzie źródłowe odcinki mają zgodne podziały.

## Budowa i odczyt

```powershell
$source = 'data/generated/europe-game-5.1.1-prg-2025'
$map = Get-Content (Join-Path $source 'map_geometry.json') -Raw | ConvertFrom-Json
python tools/gis/geometry_package.py `
  --input-dir $source `
  --output $env:TEMP/nap-geometry.bin `
  --manifest $env:TEMP/nap-geometry-manifest.json `
  --projected-crs $map.projected_crs `
  --origin-easting-m $map.origin_easting_m `
  --origin-northing-m $map.origin_northing_m `
  --meters-per-map-unit $map.meters_per_map_unit
```

Prototyp sprawdzono na zainstalowanym kompozycie Europy po #151. Wykorzystano `map_geometry.json`, `map_meshes.json`, `map_context_meshes.json`, `map_polish_outlines.json` oraz dwa produkty ADM2 LOD. Źródła to PRG 2025 i Natural Earth 5.1.1 w EPSG:3035 ze wspólnym początkiem i skalą 1000 m na jednostkę mapy. Powstało 14 005 niezależnie kompresowanych fragmentów, w tym 76 komórek wspólnych krawędzi. Strumień geometrii ma 36 362 864 B, a manifest 4 648 092 B. Sześć wejściowych produktów JSON ma łącznie 75 087 914 B. SHA-256 strumienia: `ec643b1f4234b58945486c15e25a60102bab01384d0c6f2fd977b56186dceb4b`.

Wspólna sieć ma 653 888 wejściowych wierzchołków, 411 666 unikalnych odcinków i 240 409 odcinków z dwiema referencjami. Przy kroku `1e-6` jednostki mapy zmierzony maksymalny błąd kwantyzacji wyniósł `7.0674337e-7` jednostki mapy, czyli `0.000706744 m`.

To nie jest porównanie eksportów: obecna allowlista JSON w PCK ma 75 262 797 B i obejmuje również produkty, których prototyp jeszcze nie pakuje. Jednorazowy odczyt i dekodowanie pojedynczego fragmentu przez Pythona trwało około 0,6 ms po otwarciu manifestu. Nie jest to pomiar Godota ani PCK. Nie wykonano porównania Windows PCK, startu mapy, pierwszego LOD ani szczytowej pamięci procesu.

Testy prototypu: `python -m unittest tests.gis.test_geometry_package -v`.

## Stan

Builder mapy Europy generuje obok produktów JSON także pakiet. Loadery geometrii wybierają go, gdy manifest jest dostępny; w przeciwnym razie zachowują ścieżkę JSON. Preset eksportu Windows dołącza pakiet i wyklucza zduplikowane produkty geometrii JSON oraz ich pliki LOD. Test Godota sprawdza zgodność gzip pakowacza Pythona, odczyt wybranego fragmentu, rekonstrukcję produktu i wykrycie uszkodzenia. Nie zmierzono jednak rozmiaru zbudowanego PCK, czasu startu mapy, pierwszego LOD ani szczytowej pamięci procesu.

Format nie obejmuje jeszcze lekkiego rejestru państw ani etykiet. Próby szwów i topologii nie obejmują jeszcze otworów, małych wysp, Helu i Mierzei Wiślanej, szwów kafli, południka 180°, stabilności przynależności punktów ani krawędzi widocznych w rendererze. Przed odbiorem #206 trzeba jeszcze sprawdzić PCK, porównać eksporty JSON i binarny z tych samych danych, zmierzyć czasy i pamięć oraz potwierdzić odtwarzalność importu.
