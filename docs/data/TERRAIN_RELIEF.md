# Cieniowanie rzeźby terenu

Mapa polityczna zachowuje paletę państw i województw zgodnie z GDD §03.2 i §03.10. Cieniowanie modyfikuje jasność wypełnienia o maksymalnie 18%. Porównałem je z wariantem 30% w tych samych kadrach. Przy 18% widać Alpy, Sudety i łuk Karpat, a stolice, granice i złoty obrys wyboru pozostają czytelne. Wariant 30% mocniej podkreśla zbocza i konkuruje z granicami powiatów. W ustawieniach mapy przełącznik **Cieniowanie terenu** jest domyślnie włączony. Tryby ludności i zmiany ludności używają płaskich kolorów legendy. [Kadry i pomiary](../testing/TERRAIN_RELIEF_191.md).

## Źródła i siatki

| Produkt | Źródło | Właściwości |
| --- | --- | --- |
| 4000 m | [Natural Earth Shaded Relief Basic 1:50m](https://www.naturalearthdata.com/downloads/50m-raster-data/50m-shaded-relief/), 3.2.0 | Domena publiczna. Zweryfikowany GeoTIFF EPSG:4326 i TFW mają zasięg całego świata, 10 800 × 5400 próbek i krok 2′. Przy 50°N to ok. 2,4 × 3,7 km. W zbliżeniu 24× próbka zajęłaby około 9–15 pikseli, więc używamy jej na przeglądzie. |
| 1000 i 500 m | [Copernicus GLO-30 Public, COG w AWS](https://registry.opendata.aws/copernicus-dem/), wydanie 2021 | Publiczny DSM. Natywny krok północ–południe 1″, ok. 31 m. Krok wschód–zachód zależy od szerokości. COG ma EPSG:4326 i wysokości w metrach względem EGM2008. Import obejmuje przegląd ×8, ok. 247 m wzdłuż południka, z 263 geokomórek w oknie 4–28°E, 43–54°N. |

Oś Y mapy Godota jest skierowana w dół. Z mapy EPSG:3035 bierzemy początek `E0, N0` i skalę `s = 1000 m` na jednostkę. Pozycja lokalna punktu to `((E − E0) / s, (N0 − N) / s)`. Tę samą transformację stosujemy do narożnika i wymiarów rastra. Indeks produktów podaje pełne granice EPSG:3035 każdego poziomu. Wyrównanie krawędzi rastra do siatki wynika z jego kroku. [Indeks produktów](../../data/relief/index.json).

Copernicus GLO-30 ma bezpłatną licencję z warunkami dystrybucji. Noty dla zmodyfikowanych danych i informacja o odpowiedzialności są razem z rastrem, również w eksporcie gry. [Licencja Copernicus](https://documentation.dataspace.copernicus.eu/APIs/SentinelHub/Data/DEM/resources/license/License-COPDEM-30.pdf), [warunki Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/), [noty pakietu](../../data/relief/NOTICE.txt).

## Odtworzenie

Poniższe polecenia zakładają katalog główny repozytorium i środowisko z wymaganiami GIS. Pierwsze trzy polecenia wymagają sieci. Po zapisaniu plików wejściowych generator działa offline.

```powershell
.\.venv\Scripts\python.exe -m pip install rasterio==1.5.2
.\.venv\Scripts\python.exe tools/gis/fetch_relief_samples.py
curl.exe -fL https://naturalearth.s3.amazonaws.com/50m_raster/SR_50M.zip -o data/raw/relief/SR_50M.zip
.\.venv\Scripts\python.exe tools/gis/build_terrain_relief.py
.\.venv\Scripts\python.exe tools/gis/build_terrain_relief.py --tiles --output data/generated/terrain-relief-comparison
```

Generator sprawdza SHA-256 archiwum, indeksu i każdej lokalnie zapisanej przeglądówki COG. Łączy próbki w mozaikę przed reprojekcją, uśrednia wysokości na siatkach EPSG:3035 i wylicza nachylenie ze wspólnym oświetleniem z azymutu 315° oraz wysokości 40°. Na skraju poprawnych próbek przechodzi przez pas 16 km do przeglądu Natural Earth. Kanał R zapisuje kontrast z neutralnym 128, G zapisuje wagę pokrycia. Tryb z kaflami dodaje po jednym pikselu z sąsiedniego obszaru, żeby filtrowanie liniowe miało wspólne próbki po obu stronach szwu. [Skróty wejść](../../data/manifests/terrain-relief-inputs.json).

## Renderowanie i budżet

Shader działa wyłącznie na istniejących wypełnieniach lądu aktywnej mapy. Odziedziczone wypełnienie zapewnia maskę piksel po pikselu, także dla otworów, małych wysp oraz poligonów wód wyciętych w #151. Obrysy, warstwa hydrografii i ląd kontekstowy mają własne materiały. Selekcja i sąsiedztwo nadal czytają geometrię mapy, a preferencja należy do ustawień użytkownika.

Przegląd zanika między 7500 a 12 000 m na piksel. Przy 1750 m/px wchodzi produkt 1000 m, a przy 650 m/px produkt 500 m. Na powrocie używamy progów 2000 i 740 m/px. Odległość na piksel uwzględnia rzeczywistą rozdzielczość. Do czasu wczytania detalu pozostaje dotychczasowy raster lub płaski kolor. Niekompletne pokrycie detalu odsłania przegląd, a brak danych obu poziomów daje płaskie wypełnienie.

| Krok | PNG Europejskiego pilota | Produkt kaflowy 256² z ramką | Limit jednej rozpakowanej tekstury RGBA |
| --- | ---: | ---: | ---: |
| 4000 m | 0,99 MB | 30 plików, 0,97 MB | 7,08 MB |
| 1000 m | 1,61 MB | 43 pliki, 1,60 MB | 12,48 MB |
| 500 m | 6,80 MB | 155 plików, 6,66 MB | 49,92 MB |

W grze są trzy rastry o łącznym rozmiarze 9,40 MB w PNG. Rozszerzenie `.png.bin` pozwala dołączyć oryginalne bajty rastra do PCK. Wątek roboczy odczytuje i dekoduje PNG, a wątek główny tworzy teksturę z gotowego obrazu. Warstwa trzyma przegląd i jeden detal. Zwalnia szczegóły po oddaleniu, a oba zasoby po wyłączeniu, przejściu do trybu analitycznego lub na dalszy widok. Opóźniony wynik nie zastępuje nowego poziomu. Podczas zmiany rozdzielczości rastra przez krótki czas mogą współistnieć obie tekstury detalu.

Indeks z `--tiles` przechowuje identyfikator warstwy, CRS, krok, zasięg i dla każdego kafla jego zakres, plik, offset, rozmiary i skrót. To próbka dla #206. Dla #207 odpowiednikiem w dużym pakiecie jest wczytywanie kafli widocznych z marginesem i zwalnianie według budżetu bajtów. Pilot używa wspólnego rastra na poziom, dlatego pełne czytanie kafli z pakietu pozostaje po stronie #206/#207.

Dla #208 przy prostym skalowaniu wyniku obszaru detalu z 3,12 mln km² do 149 mln km² lądów świata otrzymujemy orientacyjnie **76 MB przy 1000 m, 318 MB przy 500 m i 394 MB łącznie** dla dwóch poziomów kaflowych. To ok. 39% górnego pułapu 1000 MB przed przeglądem i indeksem, oraz ponad dolne 300 MB. Wynik przybliżony obejmuje próbkę z terenami górskimi, nizinami i fragmentem morza. #208 ma zweryfikować kompresję i pokrycie na niezależnych próbkach oraz podać przyrost rzeczywistego PCK.
