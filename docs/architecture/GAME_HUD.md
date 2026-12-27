# Interfejs gry

Scena `main.tscn` składa mapę z kontrolkami `TopBar`, `MapModeSelector`, `RegionInfoPanel`, `MapScaleOverlay` i `StatusOverlay`. `themes/nations_at_play.tres` definiuje granatowe powierzchnie, złoty stan aktywny, przyciski z obrysem fokusu oraz warianty etykiet. Domyślna czcionka Godota obsługuje polskie znaki i działa offline. Nazwa gry ma 21 px, nazwa regionu 28 px, główny odczyt 24 px, podstawowy tekst 15 px, nagłówki sekcji i informacje pomocnicze 13 px. Ikony SVG w `assets/ui` należą do projektu.

Górny pasek pobiera nazwę państwa z katalogu i datę z silnika symulacji. Data scenariusza jest niezależna od dat odniesienia danych. `SimulationRunner` włącza kontrolki po inicjalizacji i przekazuje intencje do [zegara](SIMULATION_CLOCK.md). Pasek zachowuje budżet państwa, Dziennik, Inwestycje, Menu, datę, ręczny krok i przewijanie do wydarzenia. Panel terytorium nadal korzysta z kontrolera selekcji i modelu prezentacji.

## Układ HUD po #117

```text
┌ tytuł · państwo · Menu · Dziennik · Inwestycje(n) ─── data · || · +1 dzień · − +2 + · wydarzenie · finanse ┐
│ selektor trybu i legenda │ mapa, kompas, region                    panel województwa                    │
│ selektor                 │                                         │ informacje / raport                  │
│                          │ podziałka · zoom · źródła                │                                      │
└──────────────────────────┴─────────── panel województwa · Rozwój → Inwestycje (#106) ───────────────────────────┘
                              modalne okno Inwestycje otwiera się nad mapą
```

Przycisk `▶ Wznów` lub `Ⅱ Wstrzymaj` opisuje działanie także tekstem, a podpowiedź wskazuje skrót Space. Obok zegara stale widać `Pauza · n dni/s` albo `Tempo · n dni/s`, więc wybrana prędkość pozostaje jasna również podczas zatrzymania. Status i kontrolki zachowują wysokość paska, a finanse mieszczą się także na wąskim ekranie. `−` i `+` wybierają poziomy 1/3/7 dni na sekundę. Zmiana poziomu zachowuje bieżącą pauzę, a przy granicach skrajny przycisk jest wyłączony. `+1 dzień` nadal wykonuje dokładnie jeden krok po pauzie. Skróty Space, N, E i 1–5 pozostają dostępne; klawisze 4–5 wskazują teraz najszybszy poziom.

Stały dolny pasek usunięto. `MapScaleOverlay` stoi przy lewym dolnym rogu mapy obok selektora, rysuje podziałkę z efektywnej skali kamery i istniejącego przelicznika jednostek projekcji oraz pokazuje zoom. Podziałka odświeża się po zmianie widoku, a podpis krótko wskazuje GUGiK/PRG i GUS/TERYT; pełna atrybucja jest w podpowiedzi. Prostokąt nakładki jest wykluczony z obszaru etykiet. Legenda nadal mieści się w osobnym selektorze poza mapą. Dolny panel województwa pozostaje wejściem do zarządzania, a formularz inwestycji jest modalny i wyświetla się nad mapą.

Szkic porównawczy powstał przed implementacją. Widoki bazowe i po zmianie zapisano dla [1600×900 przed](../../artifacts/pr-117-hud-redesign/before-1600x900.png), [1600×900 po](../../artifacts/pr-117-hud-redesign/after-1600x900.png), [1920×1080 przed](../../artifacts/pr-117-hud-redesign/before-1920x1080.png) i [1920×1080 po](../../artifacts/pr-117-hud-redesign/after-1920x1080.png); podziałka i elementy TopBar są sprawdzane na obu rozdzielczościach.

Górny pasek pokazuje budżet inwestycyjny państwa i stały przycisk **Inwestycje (n)**. Spełnia to GDD §03, sekcja 10, decyzję 9 o stałym dostępie do informacji o stanie kraju. Przycisk otwiera jeden krajowy panel aktywnych zleceń; pusty panel podaje czytelny stan. Wiersze pochodzą z `WorldStateReader.get_active_investments()`, są sortowane po terminie, nazwie regionu i stabilnych identyfikatorach. Pokazują region, typ/skale, opłacony koszt, dni postępu, pasek postępu i termin z pozostałymi dniami. Pełny koszt jest wykazany przy zleceniu i pomniejsza budżet od razu; panel nie wylicza fikcyjnego kosztu dziennego.

Kliknięcie wiersza zamyka listę i ustawia właściwy region w dolnym oknie akcji. Nie zmienia selekcji mapy ani kamery. Odświeżenie informacji o zaznaczonym regionie nie retargetuje otwartego okna akcji; jawne zaznaczenie regionu lub kliknięcie innego wiersza zmienia jego cel. Przy wczytywaniu kampanii cel pozostaje przypięty, jeśli nadal jest dostępnym regionem; jego dane są odświeżane z nowego stanu.

Panel odświeża się po rozpoczęciu/progresie/ukończeniu/anulowaniu zlecenia, zmianie daty i przywróceniu widoku po wczytaniu kampanii. Aktywne wiersze dają dostęp do potwierdzenia anulowania, które wyświetla aktualną wycenę i wymaga jawnego potwierdzenia. Gdy lista jest otwarta, istniejące wiersze są aktualizowane po ID inwestycji i sortowane bez wymiany zachowanych kontrolek, co utrzymuje fokus. Gdy lista jest zamknięta, odświeża się tylko licznik; zawartość synchronizuje się po otwarciu. Kolejka odświeżeń scala zdarzenia z jednego kroku symulacji; lista nie jest odpytywana w każdej klatce. Zakończone i anulowane zlecenia znikają z tej listy, a ich raporty pozostają w istniejącym [Dzienniku](EVENT_JOURNAL.md) i raporcie inwestycji. Panel nie zapisuje własnego stanu.

Widoki testowe z 16 pozycjami: [1600×900](../../artifacts/pr-119-active-investments/1600x900.png) i [1920×1080](../../artifacts/pr-119-active-investments/1920x1080.png). Obrazy używają jawnie syntetycznych nazw regionów i kwot, nie danych gry.

Potwierdzenie anulowania pokazuje koszt poniesiony, postęp, zwrot i koszt netto. Widoki okna: [1600×900](../../artifacts/pr-121-investment-cancellation/confirmation-1600x900.png) i [1920×1080](../../artifacts/pr-121-investment-cancellation/confirmation-1920x1080.png). Dane pochodzą z syntetycznego scenariusza testowego.

Przycisk **Dziennik** w górnym pasku i klawisz J otwierają historię ukończonych i anulowanych inwestycji. Szczegóły listy, jej filtrów i zachowania fokusu opisuje [architektura dziennika](EVENT_JOURNAL.md). Escape zamyka najpierw aktualnie otwarte raporty lub listę inwestycji, a potem dziennik przed powrotem do menu gry. Skrót J jest pomijany, gdy fokus ma `LineEdit` lub `TextEdit`.

Menu gry otwierane przyciskiem „Menu” zawiera wznowienie oraz cztery sloty zapisu/odczytu. F5 zapisuje kampanię do szybkiego slotu, F9 otwiera potwierdzenie odczytu, a Escape zamyka kolejno potwierdzenie, okno zapisu, raport miesięczny, panel inwestycji, dziennik, finanse i szczegóły regionu, po czym otwiera menu. Przy otwartym menu zegar, klawisze sterowania czasem, przyciski TopBar i interakcje mapy są zablokowane. Escape przywraca wcześniejszy stan zegara tylko wtedy, gdy aplikacja nie utraciła fokusu; po wczytaniu gra pozostaje w pauzie. Gdy plik główny jest uszkodzony, UI pokazuje metadane backupu i prosi o potwierdzenie odzyskiwania. Zapisy i odświeżanie UI opisuje [architektura zapisów](SAVE_GAME.md).

Panel warstw po zwinięciu zachowuje oba tryby i chowa legendę. Legenda zajmuje wysokość treści do limitu dostępnego między górnym paskiem a dolną krawędzią, a po osiągnięciu limitu jest przewijana. Aktualna szerokość selektora wyznacza lewą krawędź `get_camera_fit_rect()`. Otwarty panel terytorium rezerwuje prawą część prostokąta dopasowania kamery bez zmiany rozmiaru MapArea. Kamera przy zmianie obszaru zachowuje logiczny zoom i punkt widoku w granicach dopuszczalnego przesunięcia. Etykiety uwzględniają prostokąty selektora, panelu informacji, podziałki, kompasu i ostrzeżenia w układzie MapArea.

Brak opcjonalnych danych pokazuje ostrzeżenie pod nagłówkiem. Szczegóły są dostępne w dymku oraz logu. Przycisk × zwija ostrzeżenie, a przycisk „Ostrzeżenia” rozwija je ponownie. Błąd wymaganej geometrii wskazuje polecenie regeneracji.

## Stan pauzy i panel regionu

Ikona pauzy zmienia się między `▶` i `||`, a podpowiedź wskazuje bieżącą akcję oraz skrót Space. Zmiana szybkości, ręczny krok i przewijanie do wydarzenia aktualizują ikonę. Utrata fokusu zatrzymuje zegar.

Panel regionu pokazuje podsumowanie i zwijane sekcje informacji. Zakładka **Rozwój** umieszcza **Inwestycje** w prostokątnym, klikalnym kafelku 240 × 128 px z ikoną i nazwą, bez dodatkowego opisu. Kafelki są układane przepływowo, więc kolejne działania można dodać obok albo w następnym wierszu. Przy aktywnym zleceniu kafelek pokazuje typ, termin i postęp z paskiem, a modal udostępnia szczegóły i anulowanie. Nagłówek panelu podaje bieżący bonus zatrudnienia, także gdy brakuje danych populacji. Samo zaznaczenie regionu nie otwiera formularza. Modal pokazuje nazwę województwa, dostępne środki, trzy równorzędne typy projektów, trzy skale z wycenami oraz wspólne podsumowanie wybranej wyceny. Karty skal zawijają pełny tekst kosztu, terminu, efektu i przyczyny niedostępności. Przycisk zatwierdzenia pozostaje w nieprzewijanym wierszu, a koszt, termin, efekt, utrzymanie i prognoza netto mieszczą się bez przewijania przy 1600 × 900 i 1920 × 1080. Produkcja, podatki, wpływ do puli inwestycyjnej, dodatkowe utrzymanie i prognozowana zmiana netto są podpisane osobno; brak danych nie jest pokazywany jako zero. Wycena terenów inwestycyjnych pokazuje modelową liczbę pracujących oraz znany limit dostępnej siły roboczej. Zatwierdzenie ponownie sprawdza polecenie w silniku. Zamykanie okna nie zmienia zaznaczenia, kamery ani pauzy, a skrót pauzy działa także podczas wyboru.

Przycisk panelu regionu, akcja doradcy porównującego skutki transportu i akcja sygnału `#110` otwierają to samo okno i tę samą wycenę. Doradca może wstępnie wskazać transport i skalę. Sygnał braku wolnej pojemności może wskazać mieszkalnictwo, a luka infrastruktury może wskazać transport; ujemne saldo migracji nie jest automatycznie przypisywane konkretnej przyczynie. Żadna z tych akcji nie składa zlecenia. Przy aktywnej inwestycji okno pokazuje jej postęp i prowadzi do istniejącego potwierdzenia anulowania. Raporty ukończenia i historia nadal pochodzą z istniejącego Dziennika.

Raport ma bezpośredni odnośnik do dokładnego wpisu w dzienniku. Powiadomienia zajmują największy wolny obszar między innymi elementami HUD; gdy raport lub inne kontrolki zajmują ekran, powiadomienia są ukrywane. Zmiana ich położenia odświeża wykluczenia etykiet mapy. Escape zamyka najpierw modal inwestycji, następnie pozostałe otwarte raporty, finanse i panel regionu; zamykanie tych okien nie zmienia pauzy ani położenia kamery.

Regional migration is displayed in the region panel alongside the existing population value. The panel distinguishes “Brak zakończonego miesiąca” from missing population data and shows signed inflow, outflow and net balance after a month closes. The map keeps its existing population mode and refreshes it when residents move; migration does not rebuild geometry or reset selection.

The regional comparison ranking adds a row tooltip with the last closed migration period, measured inflow/outflow/net and the constraint supported by that period's stored planner data. Zero net with positive flows is distinct from no flows. Current reports also show the economic and spontaneous components separately; older summaries do not receive invented historical values and are labelled as lacking a historical breakdown. Incomplete reports that lack planner diagnostics are labelled as unexplained. An active investment appears as a separate current note and does not change the historical period's reported attractiveness.

## Investment advice in regional comparison

The existing regional comparison panel keeps its three objectives and adds a shared project-type and scale choice. The three types are Transport, Tereny inwestycyjne and Mieszkalnictwo. All regions are quoted with the same type and scale. Scale controls use the Polish names Mała, Średnia and Duża. A highlighted recommendation tile gives one best region when the selected objective is supported by available quotes. Equal candidates use ascending stable region IDs.

Every region is quoted through `quote_infrastructure_investment()` with the exact selected `investment_type_id`, scale and current campaign budget. Transport can support modelled production growth, migration potential and infrastructure equalization. Investment sites use the quoted employment effect and available workforce when forecasting modelled production. Housing adds capacity and contributes that capacity to the existing migration planner. Housing capacity is not presented as a migrant forecast. Investment sites and housing do not directly equalize the transport infrastructure index, and housing does not directly raise modelled production. Unsupported objectives explain the missing direct effect without swapping in another project type.

The recommendation tile and expandable regional details separate cost, duration, effect, rationale, additional maintenance and net daily funds change. When the economic forecast is complete, modelled production, taxes and investment-pool inflow are shown as separate values. Negative net change is called out. Missing data, measured zero and unavailable command quotes keep separate explanations. A quote blocked by funds, an active order, infrastructure or project limits, control, dates or missing housing data cannot be recommended. The row action still opens the shared investment dialog with that same region, type and scale so its current cause can be shown there.

Migration advice evaluates current regional snapshots through `MigrationPlanner.plan()` for the current calendar month with the chosen quote's infrastructure, employment or housing effect applied. The model's count of compatible source regions and housing capacity remain distinct. The advisor does not predict the number of migrants, promise inflow or attribute spontaneous flows to a project. Missing model inputs produce a reason, and a complete zero remains visible as zero.

The comparison table keeps region, population, infrastructure, objective result and cost/time in its compact view. Expanded details hold the full quote and financial breakdown. The responsive layout avoids horizontal clipping at 1600×900 and 1920×1080. The best project's button and each row's action open the existing `Rozwój` investment dialog with the selected region, type and scale. The dialog obtains a fresh quote and availability state. It never submits the command automatically.

Updates are event-driven. Changing objective, project type or scale recalculates on demand. A date change updates quoted completion dates without reading world state or rebuilding the table. A hidden panel only becomes stale and reads current values on reopen. Investment start, completion or cancellation, a month close, save load and a budget crossing the selected scale's affordability threshold mark the view for refresh. Recommendations are derived UI state and do not change campaign data or save format. Model, dialog routing and layout coverage are documented in [#175 advisor evidence](../testing/INVESTMENT_ADVISOR_175.md).

The monthly country report panel shows economic and spontaneous incoming, outgoing and net population alongside the overall migration total. It labels these figures as model values. The simulation derives spontaneous rates deterministically from the scenario, closed month and stable region IDs; the report displays the configured rate range for that period.

## Weryfikacja

```sh
godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd
godot --headless --path . --script res://tests/ui/run_save_game_integration_tests.gd
godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd -- --real
godot --path . --script res://tests/ui/run_game_hud_tests.gd -- --real --capture-117
```

`--capture-117` zapisuje całą planszę kampanii z wybranym regionem jako `after-1600x900.png` i `after-1920x1080.png` w `artifacts/pr-117-hud-redesign/`. Wariant `--real` wymaga lokalnych danych wygenerowanych zgodnie z instrukcją GIS. Automatyczny test geometrii dodatkowo sprawdza widoczność TopBar, etykiety, selektora, panelu regionu i skali przy pięciu rozmiarach okna.

Zmień rozmiar uruchomionego okna. Przełącz tryb mapy przy otwartym panelu terytorium. Zwiń i rozwiń selektor przy 1× oraz przy 8×, użyj Home i sprawdź dopasowanie kraju. Przy opuszczonym zoomie przesuń mapę PPM i ŚPM. W trybie ludności przewiń legendę po zmniejszeniu wysokości okna. Wybierz warmińsko-mazurskie, wybierz kujawsko-pomorskie, zamknij panel przyciskiem × i otwórz go ponownie. Sprawdź Tab, Escape, pauzę, prędkości, ręczny krok oraz skróty. Utrata fokusu powinna zatrzymać zegar.
