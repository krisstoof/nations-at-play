# Zasady wykorzystania danych i zasobów

Stan weryfikacji 15.12.2026. Dokument rozdziela ustalenia o źródłach od decyzji projektu. [Atrybucje danych](../../ATTRIBUTIONS.md) i [wykaz oprogramowania](../../THIRD_PARTY_NOTICES.md) służą do przygotowania wydania. Nie stanowią licencji kodu Nations at Play.

## Zakres praw

- **Autorski kod gry, narzędzia i dokumentacja.** Brak pliku LICENSE projektu. Decyzja o licencji pozostaje po stronie właściciela. Sama [publiczna dostępność repozytorium](https://docs.github.com/en/repositories/managing-your-repositorys-settings-and-features/customizing-your-repository/licensing-a-repository) nie nadaje licencji open source.
- **Geografia i demografia.** Dla każdej warstwy i serii statystycznej sprawdzamy osobno prawa do danych, baz i materiałów osób trzecich. Zaimportowano ograniczony zestaw ludności województw z Rocznika Demograficznego GUS 2025; szczegóły opisuje [format danych ludności](POPULATION_DATA_FORMAT.md).
- **Produkty importu.** Wyciąg CSV, GeoJSON, katalog i geometria gry zachowują obowiązki związane z użytymi danymi. Konwersja i ignorowanie pliku przez Git nie znoszą tych obowiązków. Licencje narzędzi nie przechodzą automatycznie na wyniki.
- **Silnik i biblioteki.** Sprawdzamy skład rzeczywiście rozpowszechnianych pakietów, osobno dla Godota i środowiska GIS.
- **Grafika, fonty, nagrania, muzyka i pozostałe zasoby.** Przed użyciem udokumentować autora, źródło oraz prawa do modyfikacji, osadzania, komercyjnej dystrybucji i wymagane podpisy każdego zasobu.

## Rejestr źródeł

ACTIVE oznacza bieżące użycie. CANDIDATE oznacza możliwość późniejszego rozpatrzenia bez zgody na integrację. EXCLUDED oznacza zakaz przyjęty w projekcie. Data przy kandydacie dotyczy przeglądu dokumentacji dostawcy. Nie zatwierdza żadnego niewybranego wydania.

| Dostawca, produkt i typ danych | Status, wersja lub stan, sprawdzono | Podstawa i użycie komercyjne | Zmiany i redystrybucja | Atrybucja, ograniczenia i dalsza weryfikacja |
| --- | --- | --- | --- | --- |
| GUGiK, [PRG](https://www.geoportal.gov.pl/pl/dane/panstwowy-rejestr-granic-prg/), granice | ACTIVE · 2025, 2025-01-01 · 2026-12-15 | [Warunki GUGiK](https://www.gov.pl/web/gugik/ponowne-wykorzystanie-informacji-sektora-publicznego) i przepisy poniżej pozwalają na użycie w płatnej grze | Można przetwarzać i rozpowszechniać opracowaną mapę z informacją o pochodzeniu i zmianach | Pełna nazwa urzędu, czas wytworzenia i pozyskania, przetworzenia, znany twórca gdy dotyczy. Przed wydaniem sprawdzić aktualność warunków oraz oznaczenia konkretnej paczki. |
| GUGiK, [BDOT10k `OT_PTWP_A`](https://www.geoportal.gov.pl/pl/dane/baza-danych-obiektow-topograficznych-bdot10k/), powierzchnie wód | ACTIVE · plik GeoParquet `2026-12-23` (`Last-Modified`) · sprawdzono 2026-12-28 | GUGiK udostępnia BDOT10k do dowolnego wykorzystania, również komercyjnego; nie przypisujemy niewskazanej licencji CC | Oryginalny WKB/EPSG:2180 pozostaje w zatwierdzonym wyciągu 58 022 obiektów; mapa odejmuje wybrane poligony wód od rysowanych powierzchni PRG. Pełny SHA-256 i skrót wyciągu są w manifeście | Atrybucja „BDOT10k, Główny Urząd Geodezji i Kartografii”. Źródło nie podaje dokładnej migawki geometrii. Pakiet gry zawiera `source/bdot10k/manifest.json`; kontrola PCK porównuje jego warunki i hash z metadanymi maski. |
| GUS, [TERYT / TERC](https://eteryt.stat.gov.pl/), nazwy i kody | ACTIVE · urzędowy, 2025-01-01 · 2026-12-15 | [Warunki GUS](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/) obejmują wykorzystanie przez przedsiębiorców w produktach | Dopuszczamy wybór, przetworzenie i dystrybucję 16 par kod–nazwa wraz z opisem opracowania | Wskazać GUS, system, czas wytworzenia i pozyskania oraz zmiany. Sprawdzić warunki ponownie przy zmianie wersji, kanału lub zakresu. |
| GUS, [Rocznik Demograficzny 2025](https://stat.gov.pl/files/gfx/portalinformacyjny/pl/defaultaktualnosci/5515/3/19/1/rocznik_demograficzny_2025_pl.pdf), tablica II, ludność ADM1 | ACTIVE – stan 2024-12-31, podział 2025-01-01 – pozyskano/opracowano 2026-12-15 | [Warunki ponownego wykorzystania GUS](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/); nie przypisujemy publikacji niewskazanej licencji Creative Commons | Projekt przepisał 16 wartości osób z tablicy do CSV, powiązał z ID TERYT i przygotowuje deterministyczny JSON. Nie zmieniano wartości. Wynikiem jest wybór i przetworzenie danych | Podawać GUS, tytuł, tablicę/stronę, daty odniesienia i pozyskania oraz informację o przetworzeniu przez Nations at Play. GUS nie odpowiada za wynik przetworzenia. Ponownie sprawdzić warunki przed zmianą wydania lub dystrybucją. |
| GUS, [Bank Danych Lokalnych](https://bdl.stat.gov.pl/bdl/start), ludność i statystyki regionalne | CANDIDATE · seria niewybrana, #10 · 2026-12-15 | [Zasady GUS](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/) przewidują ponowne użycie komercyjne. Sprawdzić źródło każdej zmiennej | Zweryfikować prawo agregacji i publikacji wartości, jednostki, daty, rewizje i ograniczenia dostawców zewnętrznych | GUS, autor serii, daty, zmiany. [API BDL v1](https://api.stat.gov.pl/Content/files/bdl/Methods_Description_API_BDL_v1.pdf) dopuszcza dostęp anonimowy z limitami, wyższe limity wymagają klucza. Sprawdzić aktualne zasady usługi. |
| Projekt [Natural Earth](https://www.naturalearthdata.com/), granice ADM0, ląd kontekstu i stolice | ACTIVE · #22 · ADM0 i kontekst 5.1.1, stolice 5.1.2 · data snapshotu granic nieopublikowana | [Domena publiczna](https://www.naturalearthdata.com/about/terms-of-use/) dla danych Natural Earth, także komercyjnie | Modyfikowanie i rozpowszechnianie danych jest dozwolone | Atrybucja jest dobrowolna i pozostaje w projekcie. Weryfikować prawa do odrębnych ilustracji, znaków i dodatków. |
| William & Mary geoLab i współtwórcy, [geoBoundaries](https://www.geoboundaries.org/), granice | CANDIDATE · brak kraju, produktu i wersji · 2026-12-15 | [Warunki produktów](https://www.geoboundaries.org/api.html). gbOpen obejmuje warunki zgodne z CC BY 4.0 lub ODbL. SALB (wariant autorytatywny) ograniczony do zastosowań niekomercyjnych | SALB wymaga zgody na zmiany. Wariant humanitarny HDX może mieć CC BY 3.0 IGO i dodatkowe warunki dostawców. Dla każdej warstwy sprawdzić modyfikacje i dalsze udostępnianie | Wskazać geoBoundaries i wymaganych autorów warstwy. Zachować jej metadane, sprawdzić numer wydania i ewentualne obowiązki bazodanowe. Bez zgody wykluczyć SALB z płatnego wydania. |
| University of Southampton, [WorldPop](https://www.worldpop.org/), siatki ludności | CANDIDATE · produkt niewybrany · 2026-12-15 | [FAQ](https://www.worldpop.org/faq/) opisuje CC BY 4.0 z użyciem komercyjnym | Gdy potwierdzi to produkt, można agregować i rozpowszechniać z oznaczeniem zmian | Zweryfikować dokładny produkt, DOI, rok, rozdzielczość i prawa do wejść. Podać autorów, cytowanie zbioru i [licencję](https://creativecommons.org/licenses/by/4.0/). |
| Współtwórcy [OpenStreetMap](https://www.openstreetmap.org/), infrastruktura i geografia | CANDIDATE · wyciąg niewybrany · 2026-12-15 | [ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/) pozwala na użycie komercyjne | Zmiany i dystrybucja pod warunkami ODbL. Zbadać bazę pochodną i udostępnianie na tych samych warunkach | [Uznanie autorstwa](https://www.openstreetmap.org/copyright), dostęp do licencji i weryfikacja sposobu łączenia przed importem. Odrębne ograniczenia usług kafelkowych poniżej. |
| Google, [Google Maps](https://maps.google.com/), mapa, obrazy, interfejs | EXCLUDED · wszystkie wydania · 2026-12-15 | [Warunki dostawcy](https://www.google.com/help/terms_maps/). Projekt wyklucza każde użycie materiałów, w tym komercyjne | Nie kopiować, modyfikować ani rozpowszechniać w projekcie | Podpis nie daje zgody. Brak planowanej integracji. Zmiana polityki wymaga osobnej decyzji i analizy praw. |

## Podstawa dla bieżących danych

[Ustawa o otwartych danych](https://eli.gov.pl/api/acts/DU/2023/1524/text.html), art. 2 pkt 12 i art. 5, obejmuje ponowne użycie informacji w dowolnym celu, także komercyjnym. Obowiązują ograniczenia z art. 6 i warunki konkretnego źródła. Gdy zastosowanie ma tryb wnioskowy z art. 39, w szczególności przy braku informacji o warunkach w innym systemie lub zamiarze użycia na innych warunkach, ustalić tryb z dostawcą przed dystrybucją. Bezpłatny dostęp sam nie przesądza o redystrybucji.

**PRG.** Porównano [tekst z 2024 r.](https://eli.gov.pl/api/acts/DU/2024/1151/text.html) i [tekst jednolity z 2026 r.](https://eli.gov.pl/api/acts/DU/2026/1389/text.pdf) wskazany w [ELI](https://eli.gov.pl/eli/DU/1989/163). Art. 40a ust. 2 pkt 1 lit. a zwalnia udostępnienie PRG z opłaty. Art. 40c ust. 5 wyłącza wydawanie licencji dla tej kategorii. Ust. 3 wymaga wskazania źródła w publikowanych opracowaniach. Nie stwierdzono późniejszej zmiany tych zasad ani szczególnych ograniczeń dla użytej paczki. Nie przypisujemy PRG licencji CC, MIT ani ODbL.

[Archiwum 2025](https://opendata.geoportal.gov.pl/prg/granice_archiwalne/PRG_jednostki_administracyjne_2025.zip) pozyskano 2026-12-14. SHA-256 z [manifestu](../../data/manifests/prg-pl-2025.json) to `dfc0fa754a154940feeaa7a9801075e9b1e8d463450c9c42308bb372c749b0fb`. Data podziału 2025-01-01 jest odrębna od nieznanej daty geometrii. [Importer](../../tools/gis/import_prg.py) wybiera A01, porównuje z A00, dopasowuje identyfikatory TERYT i przekształca EPSG:4258 do GeoJSON WGS84. Porządkuje orientację pierścieni, rzutuje do EPSG:2180 i przelicza na lokalne współrzędne z osią Y w dół, po 1000 m na jednostkę. Nie upraszcza geometrii. Status `source_review_required` dotyczy [rozbieżności A00/A01](MAP_DATA_FORMAT.md). Pełnego pokrycia ADM0 ani przyczyny różnicy nie ustalono. Jest to ograniczenie geograficzne.

**TERC.** GUS oddzielnie opisuje [jawność rejestru i dostęp do plików](https://eteryt.stat.gov.pl/eTeryt/rejestr_teryt/udostepnianie_danych/formy_i_zasady_udostepniania/formy_i_zasady_udostepniania.aspx) oraz [ponowne użycie informacji GUS](https://bip.stat.gov.pl/kontakt/ponowne-wykorzystywanie-informacji-sektora-publicznego/). Na tej podstawie stosujemy warunki GUS do dystrybucji wybranych nazw i identyfikatorów w grze. Nie znaleziono odrębnego zakazu dla tego wyciągu. Źródłem jest `TERC_Urzedowy_2025-01-01.csv` z paczki pozyskanej 2026-12-14. [Rejestr projektu](PL_ADM1_REGISTRY.csv) zawiera wyłącznie 16 wybranych par z nazwami zapisanymi małymi literami i dodanymi polami gry. Pełna baza nie jest częścią wydania. Warunki geodezyjne PRG nie regulują TERC.

Dla obu źródeł podajemy rok wydania, stan danych, datę pozyskania i daty plików z ZIP. Nie potwierdzono odrębnych dokładnych dat wytworzenia informacji. Jeżeli dostawca wymaga dokładniejszego oznaczenia, wyjaśnić je przed publikacją. Przy zmianie paczki zaktualizować te dane w atrybucjach.

## Decyzje projektu dotyczące usług mapowych

**Google Maps.** Wykluczamy kafelki rastrowe i wektorowe, zdjęcia satelitarne, zastrzeżone dane mapowe, logo i branding, zrzuty ekranu jako tekstury, elementy interfejsu oraz API i połączenia z usługą. Przesuwanie, zoom i nawigację administracyjną możemy zaprojektować samodzielnie z własną identyfikacją wizualną.

**OpenStreetMap.** Publiczne serwery kafelków nie mogą obsługiwać mapy gry. Zakazujemy masowego pobierania publicznych kafelków. [Zasady usługi](https://operations.osmfoundation.org/policies/tiles/) nie dają ogólnego prawa do dystrybucji offline. Dla ewentualnego wyciągu sprawdzić [wytyczne OSMF](https://osmfoundation.org/wiki/Licence/Attribution_Guidelines) i widoczne oznaczenie © OpenStreetMap contributors. Rozróżnić utwór wynikowy (Produced Work, np. statyczny obraz) od bazy pochodnej (Derivative Database). Publiczne użycie bazy pochodnej lub utworu z niej może wymagać udostępnienia bazy albo wykazu zmian na warunkach ODbL. Przed połączeniem sprawdzić zgodność licencji i możliwość spełnienia tych obowiązków. ODbL nie obejmuje automatycznie własnego kodu gry.

## Repozytorium, wydanie i napisy

[Reguły Git](../../.gitignore) wyłączają `data/raw/` i `data/generated/`. Surowe archiwa i duże wyniki pozostają poza Git. Można śledzić manifesty, metadane, skróty, skrypty importu, zatwierdzone małe rejestry administracyjne, niewielkie syntetyczne dane testowe i dokumentację licencyjną. Przed dodaniem zbioru do Git sprawdzić też rozmiar i powtarzalność importu. Do wydania trafiają wyłącznie zatwierdzone pliki z wymaganymi informacjami. Pakowanie eksportu Godota pozostaje do realizacji.

Przed publiczną dystrybucją zapewnić dostęp z menu głównego do ekranu źródeł i napisów. Pokazać daty odniesienia, atrybucje danych i informacje o oprogramowaniu z obu plików głównych. Gdy dostawca tego wymaga, umieścić podpis również na mapie. Sprawdzić widoczność w gotowej grze i obecność pełnych wymaganych tekstów w paczce.

## Lista kontroli nowego zbioru

- [ ] Ustalić dostawcę, produkt, zakres i wydanie.
- [ ] Zapisać oficjalne adresy źródła i warunków wykorzystania.
- [ ] Zapisać datę odniesienia, wytworzenia i pozyskania.
- [ ] Potwierdzić możliwość użycia komercyjnego.
- [ ] Zweryfikować modyfikacje, rozpowszechnianie oryginału i wyników.
- [ ] Ustalić treść, miejsce i język atrybucji.
- [ ] Ocenić prawa bazodanowe, współdzielenie i zgodność z pozostałymi warstwami.
- [ ] Zapisać SHA-256 oryginału w manifeście.
- [ ] Udokumentować transformacje, rozmiar i powtarzalny import.
- [ ] Uzupełnić rejestr oraz ATTRIBUTIONS.md po zatwierdzeniu źródła.
- [ ] Sprawdzić zgodność przed publicznym wydaniem, włącznie z zawartością eksportu.

Istotne niewyjaśnione ograniczenie wymaga jawnego przeglądu i decyzji właściciela po wyjaśnieniu praw. Do tego czasu wstrzymać objęte nim użycie lub dystrybucję. Nie podmieniać zbioru bez ponownej weryfikacji.

## Państwowy Rejestr Nazw Geograficznych (PRNG)

GUGiK udostępnia PRNG bezpłatnie i do dowolnego wykorzystania. Źródło i format pobrania opisuje [Geoportal](https://www.geoportal.gov.pl/pl/dane/panstwowy-rejestr-nazw-geograficznych-prng/). Projekt wykorzystuje 18 urzędowych rekordów miast z warstwy M1, odnotowuje datę wyciągu, URL, identyfikatory źródłowe oraz SHA-256 odpowiedzi. Mały wyciąg został zatwierdzony w `docs/data/PRNG_CAPITALS.json`; nie dołączamy pełnej bazy PRNG. Zasady atrybucji i transformację opisuje `ATTRIBUTIONS.md`.
