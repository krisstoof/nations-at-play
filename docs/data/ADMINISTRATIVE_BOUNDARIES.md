# Granice Polski dla MVP 0.1

Źródłem dla [scenariusza Polski](../MVP.md) jest **Państwowy Rejestr Granic (PRG), wydanie archiwalne 2025**. Główny Urząd Geodezji i Kartografii (GUGiK) publikuje [opis i tabelę archiwów](https://www.geoportal.gov.pl/pl/dane/panstwowy-rejestr-granic-prg/). Używamy wyłącznie [paczki z wiersza 2025](https://opendata.geoportal.gov.pl/prg/granice_archiwalne/PRG_jednostki_administracyjne_2025.zip). W MVP potrzebna jest warstwa A01.

[Manifest](../../data/manifests/prg-pl-2025.json) identyfikuje pobrany 14.12.2026 ZIP o rozmiarze 379 115 303 bajtów. Pełne pobranie i pobranie zakresami dały ten sam SHA-256 `dfc0fa754a154940feeaa7a9801075e9b1e8d463450c9c42308bb372c749b0fb`. Kontrola CRC wszystkich wpisów zakończyła się bez błędów.

## Co oznacza data

GUGiK aktualizuje zasadniczy podział terytorialny według stanu na 1 stycznia. **2025-01-01** oznacza stan podziału w edycji 2025. Zbiory kodów A01–A03 są identyczne z urzędowym TERC GUS na ten dzień. W A01 wszystkie 16 nazw i kodów odpowiada również liście z zadania. [Rejestr województw](PL_ADM1_REGISTRY.csv) zawiera zweryfikowane pary w UTF-8.

Archiwum nie potwierdza dokładnego przebiegu każdej linii w dniu otwarcia scenariusza. W A01 daty `WERSJA_OD` mieszczą się między 28.07 a 08.12.2025, a najpóźniejsze `WAZNY_OD` to 26.09.2012. Wersja rekordu i początek obowiązywania jednostki mają różne znaczenie. Dlatego `geometry_snapshot_date` pozostaje `null`. Data scenariusza nie obejmuje warstw ewidencyjnych A05 i A06, które zawierają też późniejsze zmiany.

## Zawartość ZIP i kontrola geometrii

Katalog `PRG_jednostki_administracyjne_2025/` zawiera 30 plików. Każda warstwa ESRI Shapefile ma geometrię SHP, indeks SHX, atrybuty DBF, definicję CRS PRJ i deklarację kodowania CPG (UTF-8). Zachowano pisownię A05 z ZIP. SHP deklaruje typ POLYGON. Po odtworzeniu pierścieni uzyskano następujące wyniki.

| Warstwa | Znaczenie | Rekordy | Różne kody | Polygon | MultiPolygon | Części | Otwory | Błędne |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `A00_Granice_panstwa` | ADM0 państwo | 1 | 1 | 1 | 0 | 1 | 0 | 0 |
| `A01_Granice_wojewodztw` | ADM1 województwo | 16 | 16 | 15 | 1 | 18 | 2 | 0 |
| `A02_Granice_powiatow` | ADM2 powiat lub miasto na prawach powiatu | 380 | 380 | 364 | 16 | 403 | 45 | 0 |
| `A03_Granice_gmin` | ADM3 gmina | 2479 | 2479 | 2412 | 67 | 2558 | 101 | 0 |
| `A05_Granice_jednostek_ewidnecyjnych` | jednostka ewidencyjna | 3221 | 3221 | 3071 | 150 | 3403 | 522 | 0 |
| `A06_Granice_obrebow_ewidencyjnych` | obręb ewidencyjny | 54256 | 54241 | 53444 | 812 | 55339 | 385 | 27 |

W każdej warstwie stwierdzono zero brakujących i zero pustych geometrii. A00–A03 obejmują łącznie 2876 jednostek na czterech poziomach. A05 i A06 nie są dodatkowymi poziomami ADM. W A06 występują powtórzone kody i 27 błędnych geometrii, m.in. samoprzecięcie pierścienia dla `143802_5.0036`. Nie scalano ani nie naprawiano rekordów. Sprawdzono poprawność pojedynczych obiektów. Szczelność pokrycia i zgodność wspólnych krawędzi wymagają osobnego testu.

## Schemat i klucze

W DBF A01 klucz `JPT_KOD_JE` to tekst C(20), nazwa `JPT_NAZWA_` to C(128), typ `JPT_SJR_KO` to C(3) z wartością WOJ. Zachowujemy też pozostałe pola A01.

- Identyfikacja i wersje obejmują `IIP_PRZEST`, `IIP_IDENTY`, `IIP_WERSJA`, `JPT_ID`, `REGON`, `WERSJA_OD`, `WERSJA_DO`, `WAZNY_OD`, `WAZNY_DO`.
- Pozostałe pola tekstowe to `JPT_ORGAN_`, `JPT_KOD__1`, `JPT_NAZWA1`, `JPT_ORGAN1`, `JPT_WAZNA_`, `JPT_KJ_IIP`, `JPT_KJ_I_1`, `JPT_KJ_I_2`, `JPT_KJ_I_3`, `JPT_SPS_KO`, `JPT_OPIS`.
- Pola liczbowe obejmują `JPT_ID`, `JPT_JOR_ID`, `JPT_POWIER`, `JPT_POWI_1`, `Shape_Leng`, `Shape_Area`. Sprawdzać nagłówek każdej warstwy osobno. A00, A05 i A06 nie mają REGON, a A05 zawiera dodatkowo `Shape_Le_1`.

Wszystkie kody TERYT traktować jako tekst, również przy otwieraniu CSV w arkuszu. Zachować zera wiodące oraz oryginalny identyfikator PRG oddzielnie. Proponowane klucze gry to `PL` (A00 ma kod źródłowy `0`), `PL-ADM1-14`, `PL-ADM2-1412` i `PL-ADM3-1412011`. Są niezależne od nazw i właściciela politycznego. Dla innych krajów używać właściwych rejestrów i poziomów. Zmiana wydania wymaga jawnego mapowania starych i nowych ID, w tym podziałów i połączeń, przed migracją zapisów. Model domeny pozostaje w #3.

## Zalecenia dla importu w #4

1. Weryfikować skrót przed importem. Zachować źródła, metadane, hierarchię i warstwy niższych poziomów. Generować osobny produkt dla A01.
2. Wszystkie PRJ wskazują ETRS89 (GCS_ETRS_1989, GRS 1980), **EPSG:4258**, stopnie. Jawnie przekształcić współrzędne do WGS84 dla [GeoJSON RFC 7946](https://www.rfc-editor.org/rfc/rfc7946), w kolejności długość, szerokość geograficzna. Wymusić kolejność XY na granicy bibliotek GIS.
3. [EPSG:2180](https://epsg.io/2180) zapewnia jeden układ metryczny dla Polski, odpowiedni do rysowania i przybliżonych pomiarów krajowych. Uwzględnić zniekształcenia odwzorowania, do precyzyjnych pomiarów użyć metod geodezyjnych. Nie używać stopni i stopni kwadratowych jako odległości i powierzchni. Po ustaleniu osi wschód E i północ N przyjąć ekranowe X proporcjonalne do E − E_min oraz Y do N_max − N, ze wspólną skalą.
4. Zachować wszystkie części Polygon i MultiPolygon, wyspy, rozłączne terytoria, enklawy i eksklawy. Każdy pierścień zewnętrzny zachowuje własne otwory, wyłączone z wypełnienia i wyboru. Upraszczać wspólne granice razem. Testować szczeliny, nakładanie i liczbę części przed i po konwersji. Błędy raportować z kodem, bez cichego usuwania składowych.

## Wykorzystanie w grze i redystrybucja

Porównano [tekst z 2024 r.](https://eli.gov.pl/api/acts/DU/2024/1151/text.html) z [tekstem jednolitym z 2026 r.](https://eli.gov.pl/api/acts/DU/2026/1389/text.pdf). W zakresie PRG art. 40a ust. 2 pkt 1 lit. a znosi opłatę, art. 40c ust. 5 wyłącza wydawanie licencji, a ust. 3 wymaga wskazania źródła w publikowanym opracowaniu. Nie znaleziono późniejszej zmiany tych zasad ani osobnych warunków w ZIP lub przy odnośniku do edycji.

[Ustawa o otwartych danych](https://eli.gov.pl/api/acts/DU/2023/1524/text.html) w art. 2 pkt 12 i art. 5 przewiduje ponowne wykorzystanie w dowolnym celu. W połączeniu z powyższymi przepisami pozwala to wykorzystać i rozpowszechniać dane oraz opracowaną mapę również w płatnej grze, przy zachowaniu warunków źródłowych. Stosować [warunki GUGiK](https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego) w napisach gry i dokumentacji każdej dystrybucji danych. Podać urząd, czas wytworzenia i pozyskania, rzeczywiste przetworzenia oraz znanego twórcę, jeśli dotyczy. Wydanie określa rok wytworzenia, brak osobnej deklaracji dokładnego dnia produkcji paczki.

> Źródło danych: Główny Urząd Geodezji i Kartografii, Państwowy Rejestr Granic (PRG), stan podziału administracyjnego na 01.01.2025. Edycja 2025, pobrano 14.12.2026. Opracowanie Nations at Play obejmuje wybór województw i zestawienie kodów z TERC GUS na 01.01.2025.

Po konwersji uzupełnić opis o faktyczne transformacje i uproszczenia. Licencja kodu nie obejmuje PRG. Nie przypisujemy danym CC, MIT ani ODbL. Ogólna polityka źródeł zewnętrznych pozostaje w #5.

## Powtórzenie kontroli

1. Pobrać wskazany ZIP do ignorowanego `data/raw/`. Porównać rozmiar i wynik `Get-FileHash -Algorithm SHA256` z manifestem. Sprawdzić CRC przez `python -m zipfile -t data/raw/prg.zip` i rozpakować kopię pod tym samym katalogiem.
2. W [eTERYT GUS](https://eteryt.stat.gov.pl/eTeryt/rejestr_teryt/udostepnianie_danych/baza_teryt/uzytkownicy_indywidualni/pobieranie/pliki_pelne.aspx) wybrać 01 stycznia 2025, TERC, wariant urzędowy, plik pełny. Odczytać `TERC_Urzedowy_2025-01-01.csv` jako UTF-8 z BOM, separator średnik. Sprawdzić STAN_NA i wybrać wiersze z pustym POW. Porównać pary WOJ i NAZWA po zamianie nazwy na małe litery z CSV projektu i polami A01. Wymagać 16 rekordów, 16 różnych dwucyfrowych kodów i identycznych zbiorów par. Dla A02 porównać WOJ + POW przy pustym GMI, dla A03 WOJ + POW + GMI + RODZ przy RODZ równym 1, 2 lub 3.
3. W osobnym środowisku analitycznym użyć pyshp 3.2.0, pyproj 3.8.0 i Shapely 2.2.0. Odczytać CPG, dla każdego PRJ wykonać `pyproj.CRS.from_wkt(wkt).to_epsg()`. W `shapefile.Reader` sprawdzić `fields`, liczbę rekordów i zbiór JPT_KOD_JE. Dla każdego elementu `iterShapeRecords()` policzyć osobno brak kształtu (typ 0) i pustą listę punktów. Pozostałe przekształcić w pamięci przez `shapely.geometry.shape(sr.shape.__geo_interface__)`.
4. Zliczyć `geom_type`, `is_empty` oraz przypadki fałszywego `is_valid`. Zanotować `shapely.is_valid_reason(g)` dla błędów. Zsumować liczbę części z `shapely.get_parts(g)` i długości `interiors` każdej części. Porównać wyniki z tabelą. Narzędzia analityczne nie są zależnościami gry.
