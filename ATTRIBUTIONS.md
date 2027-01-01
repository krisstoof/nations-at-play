# Nations at Play — źródła danych mapy Polski

## Granice administracyjne

Źródło danych: **Główny Urząd Geodezji i Kartografii (GUGiK)**, [Państwowy Rejestr Granic (PRG)](https://www.geoportal.gov.pl/pl/dane/panstwowy-rejestr-granic-prg/), [edycja 2025](https://opendata.geoportal.gov.pl/prg/granice_archiwalne/PRG_jednostki_administracyjne_2025.zip). Stan podziału administracyjnego na **01.01.2025**. Dane pozyskano 14.12.2026. Pliki województw w archiwum mają datę 09.12.2025. Dokładna data odwzorowania geometrii jest nieznana.

Na potrzeby Nations at Play wybraliśmy województwa (A01), porównaliśmy ich zasięg z granicą kraju (A00) i dopasowaliśmy kody TERYT. Przekształciliśmy współrzędne z ETRS89 (EPSG:4258) do WGS84 w GeoJSON, uporządkowaliśmy kierunki pierścieni i wykonaliśmy projekcję do EPSG:2180. Lokalna mapa ma początek w lewym górnym rogu zasięgu, oś Y skierowaną w dół i skalę 1000 metrów w odwzorowaniu na jednostkę. Zachowaliśmy wszystkie części i otwory bez upraszczania granic.

Zasięg województw różni się od zasięgu kraju już w źródle. Pełne pokrycie kraju nie zostało potwierdzone. Przyczyna rozbieżności pozostaje niewyjaśniona.

[Warunki GUGiK](https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego) wymagają wskazania urzędu, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu. Przy publikowaniu opracowań należy podać źródło zgodnie z [art. 40c ust. 3 Prawa geodezyjnego i kartograficznego](https://eli.gov.pl/api/acts/DU/2026/1389/text.pdf). Gdy ma to zastosowanie, należy również wskazać znanego twórcę.

## Wody przy polskim wybrzeżu

Źródło: **BDOT10k, Główny Urząd Geodezji i Kartografii (GUGiK)**, warstwa `OT_PTWP_A` w [GeoParquet](https://opendata.geoportal.gov.pl/bdot10k/schemat2021/GeoParquet/OT_PTWP_A.parquet). Rejestr wskazuje wydanie pliku z 23.12.2026 na podstawie jego daty `Last-Modified`; źródło nie podaje dokładnej daty migawki geometrii. Używamy wyciągu z okna 18.0–20.2°E, 54.0–55.0°N. Zachowuje on WKB i EPSG:2180; manifest zapisuje pełny SHA-256 źródła, skrót wyciągu, warunki ponownego użycia i atrybucję.

Projekt odejmuje od rysowanych powierzchni województw poligony wód BDOT10k o powierzchni co najmniej 1 ha, upraszcza ich krawędzie o 1 m z zachowaniem topologii i wyklucza je spod lądu kontekstowego. Geometria źródłowa PRG, powierzchnia administracyjna, identyfikatory i wybór regionów pozostają zachowane. GUGiK opisuje BDOT10k jako dane do dowolnego wykorzystania; zapisujemy atrybucję **„BDOT10k, Główny Urząd Geodezji i Kartografii”** i wskazujemy przetworzenie przez Nations at Play. Manifest wydania i weryfikowane skróty są w [`data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json`](data/manifests/bdot10k-ot-ptwp-a-2026-12-23.json); kopia manifestu źródła znajduje się także w pakiecie gry pod `source/bdot10k/manifest.json`.

## Geografia Europy i lądy kontekstu

Źródło danych: **Natural Earth**, [wydanie 5.1.1](https://www.naturalearthdata.com/), archiwum `ne_10m_admin_0_countries.zip`. Projekt wykorzystuje geometrię państw Europy oraz uproszczone lądy w otoczeniu Europy. Warstwa kontekstu jest różnicą lądów Natural Earth i aktywnej geometrii Europy; nie zawiera regionów ani danych symulacji. Geometrie są rzutowane z EPSG:4326 do EPSG:3035, a kontekst upraszczamy z tolerancją 12 km. Gra korzysta wyłącznie z wygenerowanych danych lokalnych; nie pobiera mapy w czasie działania. Dane Natural Earth są w domenie publicznej, a projekt zachowuje dobrowolną atrybucję: *Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com.* [Warunki Natural Earth](https://www.naturalearthdata.com/about/terms-of-use/).

Warstwa hydrografii korzysta z **Natural Earth 5.0.0**, archiwów rzek, osi rzek i jezior oraz uzupełnień europejskich. Dane są w domenie publicznej. Uzupełnienia europejskie podają jako współźródło bazę European Commission JRC CCM 2.1 z lipca 2008. Atrybucja w manifeście: *Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com.* Jeziora Mazur pochodzą z nazwanych powierzchni BDOT10k `OT_PTWP_A`, dla których projekt zachowuje atrybucję **„BDOT10k, Główny Urząd Geodezji i Kartografii”**. Wersje, skróty archiwów i warunki dystrybucji zapisuje [`manifest hydrografii`](data/manifests/natural-earth-europe-hydrography-5.0.0.json) oraz manifest BDOT10k.

## Regiony sąsiednich państw

Geometrie ADM1 Niemiec, Czech i Słowacji pochodzą z **Natural Earth**, stany i prowincje 1:10m, wydanie 5.1.1. Dane są w domenie publicznej, także do użytku komercyjnego; zachowujemy zalecaną atrybucję *Made with Natural Earth. Free vector and raster map data @ naturalearthdata.com.* Archiwum źródłowe nie jest częścią pakietu gry. Metadane znajdują się w [`natural-earth-admin1-5.1.1.json`](data/manifests/natural-earth-admin1-5.1.1.json).

Identyfikatory i lokalne nazwy regionów sprawdzamy na podstawie wybranych rekordów tabeli atrybutów **Eurostat NUTS 2024**, obowiązującej od 2024-01-01. Jej geometria nie jest używana. W katalogu zachowujemy tylko kody i nazwy 16 regionów niemieckich, 14 czeskich i 8 słowackich. Eurostat zezwala na ponowne użycie danych statystycznych z podaniem źródła. Szczegóły: [`nuts-2024-adm1-register.json`](data/manifests/nuts-2024-adm1-register.json), [warunki Eurostat](https://ec.europa.eu/eurostat/web/main/help/copyright-notice).

## Cieniowanie terenu

Raster przeglądowy pochodzi z Natural Earth Shaded Relief Basic 1:50m, wydanie 3.2.0 w domenie publicznej. Szczegóły Alp i Karpat powstały z publicznych przeglądów Copernicus GLO-30, wydanie AWS 2021. Gra używa pochodnych rastrowych w EPSG:3035. Zasięg, import oraz wymagane noty do dystrybucji offline opisano w [dokumentacji reliefu](docs/data/TERRAIN_RELIEF.md) i w [notach dołączonych do produktu](data/relief/NOTICE.txt).

## Kody i nazwy województw

Źródło danych: **Główny Urząd Statystyczny (GUS)**, [Krajowy Rejestr Urzędowy Podziału Terytorialnego Kraju TERYT](https://eteryt.stat.gov.pl/), system TERC, [pełny plik urzędowy](https://eteryt.stat.gov.pl/eTeryt/rejestr_teryt/udostepnianie_danych/baza_teryt/uzytkownicy_indywidualni/pobieranie/pliki_pelne.aspx) `TERC_Urzedowy_2025-01-01.csv`. Stan na **01.01.2025**, data pliku w archiwum 15.10.2025, pozyskano 14.12.2026.

Wybraliśmy 16 województw, zachowaliśmy dwucyfrowe kody i zapisaliśmy nazwy małymi literami. Dodaliśmy identyfikatory gry, kod kraju i poziom administracyjny. Porównaliśmy wpisy z PRG. Za to opracowanie odpowiada projekt Nations at Play. [Zasady GUS](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/) wymagają podania źródła, czasu wytworzenia i pozyskania oraz wskazania przetworzenia.

Daty plików pochodzą z metadanych ZIP. Dostępne materiały nie potwierdzają osobno dokładnego dnia wytworzenia informacji. Przy dalszym wykorzystaniu należy zachować informacje o pochodzeniu i opisać własne zmiany.

Przed publicznym wydaniem należy także umieścić wymagane oznaczenia w grze, w tym bezpośrednio na mapie, jeśli wymagają tego warunki dostawcy.

## Ludność województw

Źródło: **Główny Urząd Statystyczny**, [*Rocznik Demograficzny 2025*](https://stat.gov.pl/files/gfx/portalinformacyjny/pl/defaultaktualnosci/5515/3/19/1/rocznik_demograficzny_2025_pl.pdf), tablica II, strona 34. Wartości przedstawiają ludność na **31.12.2024**, jednostka: osoby; użyty podział administracyjny: **01.01.2025**. Dane pozyskano i opracowano w projekcie 15.12.2026. Projekt przepisał 16 wartości wojewódzkich, przypisał kody TERYT i identyfikatory regionów oraz zapisał wynik w CSV i deterministycznym JSON; wartości nie były estymowane ani modyfikowane. Suma sprawdzona z tabelą GUS: 37 489 087.

GUS wymaga podania źródła, czasu wytworzenia i pozyskania oraz informacji o przetworzeniu i nie odpowiada za wynik przetworzenia. Nie deklarujemy licencji CC dla tej publikacji. [Metadane i skróty SHA-256](data/population/pl-adm1-2024/metadata.json) identyfikują użyte pliki. Szczegóły: [format danych ludności](docs/data/POPULATION_DATA_FORMAT.md) i [zasady ponownego wykorzystania GUS](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/).

## Muzyka, efekty i animowane tło menu

Na potrzeby Nations at Play wygenerowano w OpenAI Sound trzy instrumentalne utwory. „Południk” gra w menu, a „Gabinet” i „Porozumienie” podczas kampanii. Wyrównano głośność, wygaszono końcówki i zakodowano nagrania do Ogg Vorbis. Sześć efektów WAV pochodzi z prototypu audio Nations at Play z 20 grudnia 2026 r. Powstały przez syntezę bez zewnętrznych sampli.

Made with Natural Earth. Maska globu w menu korzysta z [Admin 0 – Countries 5.1.1](data/manifests/natural-earth-context-5.1.1.json) oraz [Populated Places Simple 5.1.2](https://naturalearth.s3.amazonaws.com/10m_cultural/ne_10m_populated_places_simple.zip) ([domena publiczna](https://www.naturalearthdata.com/about/terms-of-use/)). SHA-256 drugiego archiwum wynosi `2963ee08f7743f13f37d5243acd77a2f7a510e26a36c7e04b920f1b381f2b251`.

W pliku `assets/ui/earth_mask.png` kanał czerwony zawiera lądy, zielony punkty miejscowości, a niebieski ich poświatę. Dane zrasteryzowano w EPSG:4326 na siatce 4096 × 2048. Światła są stylizowane i nie odwzorowują pomiarów oświetlenia ani stanu symulacji.

## Nazwy i pozycje miast

Źródło: **Główny Urząd Geodezji i Kartografii**, [Państwowy Rejestr Nazw Geograficznych (PRNG)](https://www.geoportal.gov.pl/pl/dane/panstwowy-rejestr-nazw-geograficznych-prng/), warstwa urzędowych nazw miejscowości `M1_UrzedoweNazwyMiejscowosci`, udostępniana przez [WFS PRNG](https://mapy.geoportal.gov.pl/wss/service/PZGiK/PRNG/WFS/GeographicalNames). Wyciąg 18 stolic pobrano 15.12.2026. GUGiK opisuje dane jako bezpłatne i do dowolnego wykorzystania. Zachowujemy ID PRNG i SIMC, identyfikator obiektu, adres usługi, czas pozyskania i SHA-256 odpowiedzi w [`PRNG_CAPITALS.json`](docs/data/PRNG_CAPITALS.json). Dane są w EPSG:2180; Nations at Play przelicza je do lokalnego układu mapy, nie zmieniając współrzędnych wejściowych.

## Statystyki ludności Europy

**Eurostat, DEMO_R_PJANAGGR3.** Wykorzystano wartości ludności na 2025-01-01 dla Niemiec, Czech i Słowacji, pobrane 2027-01-01. Dane ADM1 są zgodne z NUTS 2024 i istniejącym rejestrem tożsamości. Wymagana atrybucja: **Eurostat, DEMO_R_PJANAGGR3**. Warunki: https://ec.europa.eu/eurostat/web/main/help/copyright-notice.

**World Bank, World Development Indicators, SP.POP.TOTL.** Użyto rocznej estymacji za 2024 dla 43 pozycji katalogu ADM0. To wartość roczna, a nie dokładna obserwacja z końca roku. Wymagana atrybucja: **World Bank, World Development Indicators, SP.POP.TOTL, accessed 2027-01-01**. Licencja CC BY 4.0: https://datacatalog.worldbank.org/public-licenses#cc-by. Pięć państw katalogu nie ma wartości w pobranej serii i pozostaje oznaczonych `no_data`.
