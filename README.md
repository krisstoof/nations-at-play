# Nations at Play

[Wiki projektu](docs/wiki/Home.md) · [Pierwsza kampania](docs/wiki/Pierwsza-kampania.md) · [Plan wydań](https://github.com/krisstoof/nations-at-play/issues/52)

Gra strategiczna (grand strategy / symulator geopolityczny) rozgrywająca się na **rzeczywistej mapie świata w widoku administracyjnym**.

Gracz zarządza terytoriami, ludnością i instytucjami poprzez decyzje strategiczne. Nie kontroluje pojedynczych postaci ani żołnierzy: ludność jest reprezentowana jako **zagregowane dane liczbowe**, a administracja i dowódcy realizują zlecone cele w granicach swoich możliwości.

> **Stan projektu** · Wydano [v0.1.3](https://github.com/krisstoof/nations-at-play/releases/tag/v0.1.3). Trwają prace nad M3. Pierwsza pętla rozgrywki obejmuje zegar, inwestycje, gospodarkę, migrację i wersjonowany zapis kampanii. Wartości balansu pozostają parametrami scenariusza.

## Wizja
- Docelowo wybierzesz dowolne państwo świata. Partię wybierzesz tylko w systemie partyjnym. W kraju bez partii przejdziesz bezpośrednio do priorytetów rządu. [Zasady rządzenia](docs/architecture/COUNTRY_GOVERNANCE.md) określają zakres delegacji i warunki utraty władzy.
- Pierwsza pełna [kampania polityczna M3.1](https://github.com/krisstoof/nations-at-play/issues/139) obejmie Polskę, wybór gotowej lub własnej partii i program. Utrata władzy zakończy kampanię polityczną. Gra swobodna pozwoli kontynuować po zmianie rządu.
- Mapa 2D rzeczywistej Ziemi: państwa → regiony pierwszego poziomu → powiaty / jednostki lokalne (tam, gdzie dane są dostępne).
- Płynny zoom i przesuwanie mapy; wybór obszaru i podgląd liczby mieszkańców oraz statystyk.
- Warstwy tematyczne: administracyjna, ludność, gospodarka, infrastruktura, polityka, dyplomacja, wojna.
- Polecenia dla regionów: rozwój infrastruktury, inwestycje, usługi publiczne, mobilizacja i inne.
- Symulacja świata: migracje, gospodarka, polityka, konflikty i reakcje społeczne.
- Walka na poziomie operacyjnym/strategicznym: wydawanie celów dowódcom, bez mikrozarządzania oddziałami.

## Zakres pierwszego prototypu (MVP)
Pełna [specyfikacja MVP 0.1](docs/MVP.md) opisuje scenariusz, pętlę rozgrywki i zasady symulacji.

1. Uruchamialny projekt **Godot 4**.
2. Mapa Polski z prawdziwymi granicami województw (w kolejnym kroku powiaty).
3. Przesuwanie mapy, zoom, wybór jednostki administracyjnej.
4. Panel regionu oraz warstwy **Ludność** i **Zmiana ludności**. Druga pokazuje saldo w osobach za ostatni zamknięty okres, z datami w legendzie.
5. Kalendarz symulacji i inwestycje infrastrukturalne. Ukończony projekt wyróżnia region na mapie, a szczegóły pozostają w wynikach inwestycji.
6. Zapis i odczyt stanu rozgrywki.

**Poza MVP:** cały świat w wysokiej szczegółowości, zaawansowana wojna, wybory, rozbudowana AI państw, symulacja jednostkowych ludzi.

## Technologia (propozycja)
- Godot 4; początkowo GDScript dla interfejsu i prototypu, możliwość wydzielenia intensywnych obliczeń do C# lub GDExtension później.
- Granice Polski dla MVP pochodzą z [PRG 2025 — źródło, walidacja i warunki wykorzystania](docs/data/ADMINISTRATIVE_BOUNDARIES.md).
- Dane populacji: oficjalne statystyki lub źródła siatkowe (np. WorldPop), z datą i informacją o metodzie agregacji.
- Granice PRG w formacie Shapefile, planowany format pośredni GeoJSON, w grze format zoptymalizowany do renderowania, selekcji i poziomów szczegółowości.

## Zasady architektury
[Model domenowy świata](docs/architecture/WORLD_DOMAIN_MODEL.md) opisuje hierarchię, ludność, kontrolę terytorium, API i testy.

[Inwestycje infrastrukturalne](docs/architecture/INFRASTRUCTURE_INVESTMENTS.md) opisują pierwsze zlecenia regionalne, budżet i parametry balansu scenariusza.

- **Geografia ≠ administracja ≠ stan gry.** Historyczne/aktualne granice administracyjne są danymi początkowymi; w grze własność i kontrola terytorium mogą się zmieniać.
- Symulacja oddzielona od prezentacji; nie tworzymy obiektu dla każdego mieszkańca.
- Działania gracza odbywają się na poziomie regionu / grupy, a nie jednostek fizycznych.
- Traktujemy dane geograficzne i demograficzne jako **przybliżenia z konkretnego roku**, nie jako aktualną „prawdę na żywo”.
- Wykluczamy zasoby i usługi Google Maps oraz korzystanie z publicznych serwerów kafelków OSM jako zaplecza gry.
- Dane mapowe i kod rozdzielone: repozytorium nie musi zawierać dużych plików źródłowych.

## Licencje i źródła
Decyzja o licencji autorskiego kodu gry pozostaje po stronie właściciela. Osobno dokumentujemy prawa do danych, silnika i bibliotek.

- [Rejestr źródeł i zasady dopuszczania danych](docs/data/DATA_LICENSING.md)
- [Źródła i przetworzenia danych wykorzystanych w grze](ATTRIBUTIONS.md)
- [Godot, narzędzia GIS i wymagane informacje o oprogramowaniu](THIRD_PARTY_NOTICES.md)

## Plan
Zobacz [docs/ROADMAP.md](docs/ROADMAP.md) oraz [GitHub Issues](https://github.com/krisstoof/nations-at-play/issues) — zadania zawierają kryteria akceptacji.

## Uruchamianie
Otwórz katalog repozytorium jako projekt w edytorze Godot 4 i uruchom scenę główną. Po wygenerowaniu pakietu kompozytowego scena startuje nad Polską, a ta sama mapa obejmuje sąsiednie państwa i całą Europę. Polska zachowuje 16 województw, warstwę ludności i symulację M2; granice państw pochodzą z Natural Earth i nie dodają niezweryfikowanej ludności. Działa offline. Bez wygenerowanych danych gra podaje polecenia importu.

### Sterowanie mapą

Skrót Home oraz ustawienia mapy są dostępne w **Ustawienia → Sterowanie** i **Ustawienia → Mapa**.

- Kółko myszy przybliża i oddala mapę względem położenia kursora. Widok początkowy skupia się na Polsce; oddal mapę do 1×, by zobaczyć Europę z nazwami państw i zewnętrznymi granicami ADM0. W tym widoku Polska ma jednolite wypełnienie, a granice i nazwy województw oraz powiatów są ukryte. Powyżej 1,65× wracają województwa; od 4× pojawiają się uproszczone granice powiatów, od 8× dokładniejszy wariant i pierwszeństwo nazw miast, a zoom sięga 24×.
- Przytrzymaj prawy lub środkowy przycisk myszy i przeciągnij, aby przesunąć mapę.
- Kliknij region lub państwo lewym przyciskiem, aby je wyróżnić; kliknięcie pustego miejsca czyści wybór. Państwa bez danych ADM1 lub ludności nadal można wybrać.
- Panel po lewej przełącza mapę administracyjną i ludnościową. Widok ludności pokazuje bezwzględną liczbę osób według stałych przedziałów, z legendą i datą źródła; nie przedstawia gęstości zaludnienia.
- Przy oddaleniu warstwy ludności i zmiany ludności nie pokazują wojewódzkich wartości jako agregatu kraju. Legenda wyjaśnia, że brak danych krajowych.
- Zaznaczenie otwiera panel regionu po prawej. Zobaczysz w nim nazwę, państwo, kod TERYT oraz dostępne dane ludnościowe; brakujących wartości panel nie zastępuje zerem.
- Dla 16 województw dostępna jest historyczna liczba ludności GUS na 31.12.2024. Panel podaje datę odniesienia i źródło; zobacz [opis danych i importu](docs/data/POPULATION_DATA_FORMAT.md).
- Przycisk × lub klawisz Escape zamyka panel przez wyczyszczenie zaznaczenia. Home przywraca widok całej Polski i zachowuje otwarty panel.
- Klawisz Home przywraca widok całej Polski.
- Escape anuluje aktywne przeciąganie; przy bezczynnej kamerze czyści zaznaczenie.

### Sterowanie symulacją

Skróty można zmienić w **Ustawienia → Sterowanie**. Preferencje zapisują się osobno od kampanii. Te same ustawienia są dostępne w menu pauzy.

W **Ustawienia → Dźwięk** ustaw osobno głośność muzyki i efektów. Poziom 0% wycisza wybrany kanał. W **Ustawienia → Ekran** możesz wyłączyć obrót globu. Zatwierdź zmiany przyciskiem **Zastosuj**. Po rozpoczęciu lub wczytaniu gry motyw menu ustępuje muzyce kampanii. Otwarcie pauzy nie przerywa utworu.

- **Raport państwa** w Dzienniku pokazuje zamknięty miesiąc oraz ostatni raport roczny z rzeczywiście rozliczonych dni i miesięcy. Raport roczny zestawia migawki regionów, projekty, stan programu i uzgodnioną księgę środków. Podatki modelowe pozostają oddzielone od wpływu przydzielonego do budżetu; oba widoki i przejście do regionu nie wymuszają pauzy. Zasady: [raport roczny państwa](docs/architecture/ANNUAL_COUNTRY_REPORT.md).

- Kampania zaczyna się na pauzie. Space wznawia lub zatrzymuje czas; N wykonuje jeden dzień, gdy gra jest zapauzowana.
- Przyciski „−” i „+” zmieniają prędkość między 1, 3 i 7 dniami na sekundę, nie zmieniając stanu pauzy; Space wznawia lub zatrzymuje czas. Klawisze 1–3 wybierają odpowiedni poziom i wznawiają kampanię, a zachowane skróty 4–5 wybierają najszybszy poziom. Podpowiedź pokazuje tempo.
- E lub **Do wydarzenia** przewija do najbliższego ukończenia inwestycji. Status pokazuje region, datę, dni do końca i liczbę projektów. Space, E, **Zatrzymaj**, wybór szybkości, menu zapisu, wczytanie gry albo utrata fokusu przerywają przewijanie; ukończone dni pozostają w kampanii.
- **Dziennik** w górnym pasku lub J otwiera historię zakończonych inwestycji. Escape zamyka dziennik; J nie przechwytuje tekstu wpisywanego w wyszukiwarkę.

Szczegóły kamery, konwersji współrzędnych i testów opisuje [architektura kamery mapy](docs/architecture/MAP_CAMERA.md).
Szczegóły hit testingu i wyróżnienia regionów opisuje [architektura wyboru regionu](docs/architecture/REGION_SELECTION.md).
Szczegóły panelu i obsługi opcjonalnych pomiarów ludności opisuje [architektura panelu regionu](docs/architecture/REGION_INFO_PANEL.md).
Szczegóły trybu administracyjnego i choroplety ludności opisuje [architektura trybów mapy](docs/architecture/MAP_MODES.md). Hierarchię powiatów i poziomy szczegółowości granic opisuje [architektura ADM2/LOD](docs/architecture/ADM2_MAP_LOD.md).

[Architektura HUD](docs/architecture/GAME_HUD.md) opisuje sterowanie paskiem warstw, układ interfejsu i weryfikację sceny.

[Dziennik zdarzeń](docs/architecture/EVENT_JOURNAL.md) opisuje wyszukiwanie, filtrowanie, sortowanie, paginację i pochodny model wpisów z raportów kampanii.

[Raport miesięczny państwa](docs/architecture/MONTHLY_COUNTRY_REPORT.md) opisuje źródła danych, porównanie produkcji, zachowanie przy brakach i zapis migawki.

[Zapis i odczyt kampanii](docs/architecture/SAVE_GAME.md) opisuje wersjonowany format `.napsave`, zgodność danych, kopie bezpieczeństwa oraz ręczne sloty zapisu.

## Testy

Powtarzalny, offline'owy zestaw testów Godota i GIS opisuje [przewodnik testowania](docs/testing/TESTING.md). Uruchom `python tools/run_tests.py`; ścieżkę do Godota można podać przez `--godot` lub `GODOT_BIN`. Produkcyjne dane GIS i benchmarki są opcjonalne: `--real` oraz `--benchmarks`.

## Granice administracyjne Polski
Starsze zestawy bez `map_meshes.json` wymagają ponownego importu, bo siatki są wymagane do renderowania. Bez opcjonalnych produktów ADM2 mapa województw nadal działa. Po [przygotowaniu środowiska Python](tools/gis/README.md) wygeneruj lokalny zestaw i uruchom testy z katalogu projektu. Pełny import powiatów wymaga pobrania historycznego TERC 2025-01-01 z eTERYT; [instrukcja importu](tools/gis/README.md#terc-2025-i-import-adm1-bez-powiatow) opisuje weryfikację SHA-256. Aby wygenerować mapę województw bez TERC, dodaj `--adm1-only`.

```sh
python tools/gis/import_prg.py --download --adm1-only
python tools/gis/import_europe.py --download
python tools/gis/build_europe_game_map.py --prg-dir data/generated/prg-pl-2025 --europe-dir data/generated/europe-5.1.1
python -m unittest discover -s tests/gis -v
python tools/data/import_gus_population.py --check
godot --headless --path . --script res://tests/data/run_map_data_tests.gd
godot --headless --path . --script res://tests/data/run_population_data_tests.gd
godot --headless --path . --script res://tests/data/run_map_data_tests.gd -- --real
godot --headless --path . --script res://tests/map/run_map_render_tests.gd
godot --headless --path . --script res://tests/map/run_map_render_tests.gd -- --real
godot --headless --path . --script res://tests/map/run_map_camera_tests.gd
godot --headless --path . --script res://tests/map/run_map_label_tests.gd
```

## Europe ADM0 boundaries and main map

The main map combines PRG Poland ADM1 and Natural Earth 5.1.1 ADM0 boundaries in EPSG:3035. PRG's original EPSG:2180 source remains preserved; European original EPSG:4326 geometries remain in the composite package for reprojection. The Natural Earth Poland feature is not rendered over PRG. Country products use the Europe viewport while full source shapes, including overseas territories, remain independent of it. Provenance, scope, limitations and import commands are documented in [European data format](docs/data/EUROPE_DATA_FORMAT.md) and [the GIS import instructions](tools/gis/README.md#composite-europe-game-map).

Jeśli pobrano TERC, pełny import wykonaj przez `python tools/gis/import_prg.py --download --terc-archive data/raw/terc`. W trybie offline użyj `python tools/gis/import_prg.py --archive data/raw/prg-pl-2025.zip --adm1-only`. [Format mapy i API loadera](docs/data/MAP_DATA_FORMAT.md) opisują też wykrytą różnicę pokrycia między granicą kraju a województwami.

## Etykiety mapy

Mapa pokazuje polskie nazwy państw Europy przy maksymalnym oddaleniu i ponownie przy zbliżeniu regionalnym, obok nazw województw i 18 stolic wojewódzkich. Nazwy państw mapują stabilne kody ISO α-2 w `data/europe/country_names_pl.json`; gdy nie ma osobnej polskiej nazwy własnej, pozostaje nazwa źródłowa. Ten sam wpis katalogu zasila mapę i panel państwa. Rozmieszczenie województw powstaje przy imporcie GIS, a pozycje miast pochodzą z PRNG. Szczegóły progów widoczności i kolizji: [architektura etykiet](docs/architecture/MAP_LABELS.md).

## Nazwa
„Nations at Play” jest roboczą nazwą projektu.

## Regional migration

Monthly internal migration changes mutable regional population while conserving country totals. It uses infrastructure attractiveness and housing capacity; missing population remains unknown. See [migration model and validation](docs/architecture/REGIONAL_MIGRATION.md).
