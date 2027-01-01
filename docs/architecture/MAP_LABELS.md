# Etykiety mapy

Warstwa etykiet jest niezależna od siatek i obrysów renderera. `MapLabelDataLoader` wczytuje offline wygenerowane definicje, `MapLabelLayer` tworzy stały zestaw ekranowych kontrolek, `MapLabelStyle` określa hierarchię i progi zoomu, a `MapLabelLayout` rozwiązuje kolizje deterministycznie. Współrzędne etykiet regionów pochodzą z importu GIS, a pozycje miast z odrębnego źródła PRNG.

`map_labels.json` jest opcjonalnym produktem. Brak pliku lub jego błędna zawartość pomija wyłącznie warstwę etykiet; mapa, kamera, zaznaczanie, tryby i panel informacji działają dalej, o ile wymagane dane geometrii i siatek są poprawne. Powód i polecenie odtworzenia produktu (`python tools/gis/import_prg.py --download`) są dostępne w dymku kompaktowego ostrzeżenia pod górnym paskiem oraz w logu. Walidacja geometrii pozostaje obowiązkowa.

## Dane i pozycje

`docs/data/PRNG_CAPITALS.json` zawiera kuratorski wyciąg 18 oficjalnych rekordów miast PRNG wraz z ID PRNG/SIMC, identyfikatorem obiektu źródłowego, czasem pozyskania, adresem usługi WFS, CRS i SHA-256 odpowiedzi źródłowej. Odpowiedź GML deklaruje `urn:ogc:def:crs:EPSG::2180`; zgodnie z osiami CRS `gml:pos` zapisuje northing, easting, a ekstraktor normalizuje punkty do `[easting, northing]` i zapisuje oba porządki w metadanych. Plik powstaje poleceniem `tools/gis/extract_prng_capitals.py`; ekstraktor odrzuca części miejscowości i wybiera właściwą miejscowość miejską w wymaganym województwie. Import PRG sprawdza następnie, czy punkt każdego miasta leży w pełnej geometrii przypisanego ADM1. Opracowanie i warunki wykorzystania opisuje [rejestr źródeł](../data/DATA_LICENSING.md) i [atrybucje](../../ATTRIBUTIONS.md).

Importer PRG oblicza punkty kotwiczące dla kraju i 16 województw raz, podczas importu, algorytmem polylabel z tolerancją 1 m. Dla MultiPolygon wybiera największy poprawny fragment. Polylabel uwzględnia otwory i granice. Geometria jest przeliczana do lokalnego układu mapy przed wyznaczeniem kotwicy; jej wynik trafia bez dodatkowego przeliczenia do `map_labels.json`. Nie jest przechowywana ani kopiowana geometria. Znormalizowane współrzędne źródłowe miast są w EPSG:2180 w kolejności easting, northing. Importer wykorzystuje wspólny początek mapy i przelicza je do jednostek mapy:

- `x = (E - origin_easting_m) / meters_per_map_unit`
- `y = (origin_northing_m - N) / meters_per_map_unit`

W grze kotwice mapy są zamieniane na lokalne współrzędne `MapArea` przez `MapCameraController.map_to_screen()`. Warstwa etykiet nie zmienia kamery ani danych domenowych.

## Hierarchia i kolizje

Kandydaci pochodzą z ADM0, ADM1 i danych stolic. Progi bliższego widoku dobierają czytelność etykiet w obrębie ADM1. Warstwa kończy się na etykietach województw i stolic. Tekst wybieramy po rodzaju obiektu, stabilnym ID i języku UI; dla polskiego preferujemy `name_pl`, a brak tłumaczenia zachowuje nazwę lokalną lub źródłową. Powtórzenie tekstu nie oznacza powtórzenia obiektu: etykiety miast są unikalne po ID, więc dwa miasta o tej samej nazwie pozostają odrębne. Jeden rekord miasta z kilkoma rolami ma jeden marker i rolę o najwyższym priorytecie. Pokrycie i pochodzenie nazw opisuje [raport #88](../testing/MAP_NAMES_88.md).

W widoku ADM0 kandydaci etykiety są sprawdzani względem pierścieni źródłowych hit testera. Nazwy głównych państw (DE, ES, FR, GB, IT, NO, PL, RU, SE i UA) mają dodatkowe pozycje centrowane wewnątrz kraju; ich prostokąt tekstu może wychodzić poza granicę, a solver nadal odrzuca każde nałożenie na etykiety i interfejs. Pozostałe nazwy używają wyłącznie pozycji, dla których prostokąt z dwupikselowym marginesem mieści się w kraju. Pozycje przy kotwicy i kandydaci z siatki są sprawdzani w kolejności od najbliższych kotwicy, z fontem do 10 px. Polska używa zapisu „Polska” tym samym fontem co pozostałe nazwy krajów.

Zoom jest ilorazem efektywnej skali kamery i bazowej skali dopasowania. `MapLodState` utrzymuje widok państw do 3,0×, z progami przełączenia 2,85× i 3,15×. Główne państwa są podpisane już przy maksymalnym oddaleniu, a pozostałe nazwy państw mogą pojawić się od 1,65×; województwa i stolice od 1,55×, a pozostałe miasta od 2,65× po przejściu do ADM1. Nazwa państwa ma bazowy font 24 px, a główne etykiety nie schodzą poniżej 14 px. Polska używa zapisu „Polska” takim samym fontem jak pozostałe kraje. Etykiety województw zaczynają się od 17 px i mogą się zmniejszyć do 11 px, gdy nie mieszczą się we własnym ADM1; pozycje, które przekraczają granicę, są odrzucane. Histereza zapobiega migotaniu przy granicach progów. Etykiety kraju i regionów korzystają z nazw katalogu domenowego. Dla krajów katalog mapuje stabilne kody ISO α-2 przez `data/europe/country_names_pl.json`; importer mapy kompozytowej oraz loader gry używają tego samego pliku. Mapa polityczna i panel kraju odczytują nazwę z tego samego `CountryDefinition`. Brak osobnego wpisu zachowuje nazwę źródłową i nie zmienia danych Natural Earth. Prefiks „województwo” jest usuwany z nazwy regionu.

Priorytet kraju wynosi od 50 do 100 zależnie od powierzchni, Warszawy 90, polskich województw 70, zagranicznych ADM1 55, pozostałych stolic 60. Nazwy państw są tworzone z istniejącego katalogu i siatek ADM0; nie powstaje osobny import ani kopia geometrii. W widoku kraju warstwa pomija etykiety regionów i zwykłych miast, pozostawiając nazwy stolic. Etykiety zagranicznych ADM1 ustępują polskim regionom i stolicom przy kolizjach. Od 8× nazwy miast dostają priorytet 80 przed etykietami ADM1. Przy jednakowym priorytecie stabilne ID rozstrzyga kolejność bez zależności od położenia kamery.

Układ mierzy tekst aktywną czcionką Godota i dla kraju lub regionu próbuje sąsiednie pozycje, aby rozwiązać kolizję bez migotania. Marker miasta jest rozpatrywany w kolejności priorytetu, nie może zablokować ważniejszej etykiety. Etykieta o niższym priorytecie znika, jeżeli nie znajdzie wolnego miejsca względem wcześniejszej etykiety, markera lub interfejsu. Prostokąty selektora, kompasu, ostrzeżenia i panelu informacji są pobierane z aktualnego układu UI; panel informacji leży nad mapą i wyklucza etykiety w swoim obszarze.

`MapCameraController.transform_changed` emituje sygnał po zmianie transformacji, również podczas przesuwania. Każda etykieta zachowuje środek w przestrzeni mapy, a jej kontrolka jest dzieckiem wspólnego `MapRoot`. Podczas przesuwania gotowe kontrolki porusza kamera; warstwa aktualizuje tylko ekranowe pozycje markerów i nie zmienia właściwości etykiet. Podczas zoomu wylicza prostokąty ekranowe z buforowanych środków, sprawdza widoczność, wykluczenia UI i kolizje oraz zmienia tylko różniące się właściwości kontrolek.

Przy pełnym układzie warstwa przygotowuje kilka pozycji w przestrzeni mapy dla każdego państwa i rozmiaru czcionki. Weryfikuje je względem geometrii kraju tylko podczas przygotowania, zapisuje dopuszczalne pozycje oraz minimalną efektywną skalę i używa ich ponownie przy kolejnych zoomach i przesunięciach. Minimalną skalę wyznacza do pięciu kroków wyszukiwania binarnego. Podczas ruchu kamery nie wykonuje testów punktów w poligonach. Gdy państwo wchodzi w kadr, warstwa może pokazać jedną z wcześniej przygotowanych pozycji i sprawdzić ją względem bieżących kolizji.

Każda zmiana zoomu od razu przesuwa już widoczne etykiety, a pełny układ jest odraczany do 140 ms po zatrzymaniu kamery. Kolejne kroki animacji restartują ten sam timer, więc ciągły zoom nie wywołuje pełnych układów co klatkę. Przy przesuwaniu widoku ADM1 timer pozwala raz uzupełnić etykiety, które weszły do kadru. Zmiana prostokątów wykluczeń UI natychmiast filtruje zapisane pozycje, bez przeszukiwania geometrii. Zmiana zestawu definicji lub rozmiaru warstwy wymaga nowego pełnego układu.

`RegionHitTester` podczas konfiguracji przygotowuje dla każdego pierścienia indeks poziomych pasów krawędzi. Test punktu sprawdza tylko krawędzie, których zakres Y może zawierać punkt; pełne pierścienie źródłowe pozostają niezmienione. To samo indeksowanie przyspiesza wybór regionu i sprawdzanie położenia etykiet. Solver uwzględnia rzeczywisty, utrzymany rozmiar kontrolki etykiety, także po zmniejszeniu fontu przez Godota. Pomiar tekstu jest buforowany, a węzły etykiet powstają tylko podczas konfiguracji warstwy. Mysz jest ignorowana przez warstwę.

Pełny układ przygotowuje też mapowe pozycje nazw państw poza bieżącym kadrem. Dla widoku Europy oraz zbliżenia regionalnego zapisuje oddzielne punkty, rozmiar i minimalną skalę; kandydat jest sprawdzany w geometrii kraju przed pokazaniem. Przy zbliżeniu priorytet państwa jest niższy od województwa i miasta, więc mniejsze państwa ustępują, gdy tekst nie mieści się bez kolizji. Mapa pozostaje na poziomie państw do zoomu 3,0×: przy oddalaniu włącza ten widok przy 2,85×, a przy zbliżaniu wyłącza go powyżej 3,15×, z histerezą, by zapobiec migotaniu. W tym widoku widać granice i nazwy krajów, bez wypełnień, granic i etykiet województw. ADM1 wraca dopiero przy bliższym widoku. Etykiety ADM1 przy bliskim zoomie używają kandydatów wewnątrz geometrii własnego województwa i kolejnych mniejszych rozmiarów; rozwiązanie jest wykonywane przy pełnym układzie, nie w każdej klatce. Podczas przesuwania warstwa może pokazać przygotowaną etykietę bez ponownego rozwiązywania całego układu. Test graficzny rzeczywistej mapy sprawdza zoom 3× oraz przejazd Hiszpania → Norwegia bez dodatkowego solve.

## Testy

Lista rozmiarów wyświetlania i lista rozmiarów przygotowywanych przez cache mają wspólną podstawę. Przy przekroczeniu progu rozmiaru czcionki kamera wybiera kolejną zapisaną pozycję. Dla krajów z jedną geometrią administracyjną test całego prostokąta certyfikuje też każdy mniejszy prostokąt wokół tego samego środka. Dla krajów złożonych z osobnych jednostek administracyjnych nadal sprawdzamy próbki względem ich sumy. Współrzędne pozycji i minimalne skale są zapisywane w przestrzeni mapy. Jedna generacja cache obejmuje obie typowe rozdzielczości oraz zmiany dopasowania widoku po otwarciu panelu.

Import dostarcza kotwice i geometrię. Dopasowanie prostokątów odbywa się w Godocie, gdzie dostępne są faktyczne wymiary wyświetlanej nazwy. Zapis gotowych pozycji podczas importu wymagałby powiązania danych GIS z konkretnym fontem, językiem i rozmiarami elementów interfejsu. Testy mapy sprawdzają liczbę wywołań układu, testów geometrii i budów cache, a profil graficzny mierzy koszt klatek.

Uruchom syntetyczne testy etykiet i integrację rzeczywistej sceny z poleceniem:

```sh
godot --headless --path . --script res://tests/map/run_map_label_tests.gd
```

Testy GIS sprawdzają polylabel dla Polygon, otworów i MultiPolygon oraz transformację pozycji i kompletny zestaw stolic:

```sh
python -m unittest discover -s tests/gis -v
```

Testy rzeczywistych punktów PRNG i kotwic w wygenerowanych produktach PRG uruchom po imporcie z katalogiem testowym, bez nadpisywania domyślnych danych lokalnych:

```sh
PRG_GENERATED=.godot/issue12-validation python -m unittest tests.gis.test_map_labels -v
godot --headless --path . --script res://tests/map/run_map_label_tests.gd -- --real-data=res://.godot/issue12-validation
```

Zwykły import PRG jest offline względem źródła miast i korzysta z zatwierdzonego wyciągu. Odświeżenie wyciągu wykonuje osobne polecenie pobierające filtr WFS:

```sh
python tools/gis/extract_prng_capitals.py docs/data/PRNG_CAPITALS.json --download
python tools/gis/import_prg.py --download
```

Najpierw przejrzyj zmianę źródła i jej SHA-256. Testy z innym katalogiem danych mogą użyć `--real-data=res://.godot/issue12-validation-1` po separatorze `--`.
