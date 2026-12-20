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

W widoku ADM0 kandydaci etykiety są sprawdzani względem pierścieni źródłowych hit testera. Prostokąt tekstu z dwupikselowym marginesem musi mieścić się w kraju. Po pozycjach przy kotwicy układ próbuje siatki punktów w ekranowym obwiedzeniu kraju, uporządkowanej od najbliższych kotwicy. Dla każdej pozycji sprawdza kolejno mniejsze rozmiary czcionki do 10 px; etykietę ukrywa dopiero wtedy, gdy żadna pozycja ani rozmiar nie pasują. Etykieta państwa nie przechodzi przez granicę i nie jest przenoszona poza własny obszar. Polska zachowuje odstępy w nazwie, lecz używa mniejszej czcionki bazowej, którą może dodatkowo zmniejszyć do 10 px.

Zoom jest ilorazem efektywnej skali kamery i bazowej skali dopasowania. Domyślne progi z histerezą znajdują się w `map_label_style.gd`: kraj do ok. 1.45x, województwa od 1.55x, stolice od 2.65x. Histereza zapobiega migotaniu przy granicy progów. Etykiety kraju i regionów korzystają z nazw katalogu domenowego. Polska jest zapisana wielkimi literami z odstępem literowym, a prefiks „województwo” jest usuwany z nazwy regionu.

Priorytet kraju wynosi od 50 do 100 zależnie od powierzchni, Warszawy 90, województw 70, pozostałych stolic 60. Nazwy państw są tworzone z istniejącego katalogu i siatek ADM0; nie powstaje osobny import ani kopia geometrii. W widoku kraju warstwa pomija etykiety województw i miast. Etykieta województwa o priorytecie 70 wraca po wyjściu z widoku kraju; od 8× nazwy miast dostają priorytet 80 przed etykietami ADM1. Przy jednakowym priorytecie pierwszeństwo ma etykieta bliżej środka widocznego obszaru.

Układ mierzy tekst aktywną czcionką Godota i dla kraju lub regionu próbuje sąsiednie pozycje, aby rozwiązać kolizję bez migotania. Marker miasta jest rozpatrywany w kolejności priorytetu, nie może zablokować ważniejszej etykiety. Etykieta o niższym priorytecie znika, jeżeli nie znajdzie wolnego miejsca względem wcześniejszej etykiety, markera lub interfejsu. Prostokąty selektora z legendą, kompasu i ostrzeżenia są pobierane z aktualnego układu UI; nagłówek, stopka i panel informacji pozostają poza przycinanym `MapArea`.

`MapCameraController.transform_changed` emituje sygnał po zmianie transformacji, również podczas przesuwania. Warstwa przechowuje środek każdej ułożonej etykiety w przestrzeni mapy. Podczas przesuwania i zoomu przelicza go na współrzędne ekranu, sprawdza widoczność, wykluczenia UI i kolizje, po czym zmienia wyłącznie właściwości, które faktycznie się różnią. Pełne rozmieszczenie wykonuje się przy zmianie widoczności etykiet, zmianie rozmiaru lub po 140 ms bezczynności po zmianie kamery lub wykluczeń. Przy powiększaniu ponowny test granic krajów odbywa się co 0,18×, przy oddalaniu po każdej transformacji, ponieważ tekst zajmuje wtedy większy obszar mapy. Solver uwzględnia rzeczywisty, utrzymany rozmiar kontrolki etykiety, także po zmniejszeniu fontu przez Godota. Pomiar tekstu jest buforowany, a węzły etykiet powstają tylko podczas konfiguracji warstwy. Mysz jest ignorowana przez warstwę.

## Testy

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
