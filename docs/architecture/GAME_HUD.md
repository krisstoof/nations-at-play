# Interfejs gry

Scena `main.tscn` składa mapę z kontrolkami `TopBar`, `MapModeSelector`, `RegionInfoPanel`, `MapScaleOverlay` i `StatusOverlay`. `themes/nations_at_play.tres` definiuje granatowe powierzchnie, złoty stan aktywny, przyciski z obrysem fokusu oraz warianty etykiet. Domyślna czcionka Godota obsługuje polskie znaki i działa offline. Nazwa gry ma 21 px, nazwa regionu 28 px, główny odczyt 24 px, podstawowy tekst 15 px, nagłówki sekcji i informacje pomocnicze 13 px. Ikony SVG w `assets/ui` należą do projektu.

Górny pasek pobiera nazwę państwa z katalogu i datę z silnika symulacji. Data scenariusza jest niezależna od dat odniesienia danych. `SimulationRunner` włącza kontrolki po inicjalizacji i przekazuje intencje do [zegara](SIMULATION_CLOCK.md). Pasek zachowuje budżet państwa, datę, ręczny krok, przewijanie do wydarzenia, przycisk Panele po lewej i Menu gry po prawej. Pozostałe panele otwiera menu Panele. Panel terytorium nadal korzysta z kontrolera selekcji i modelu prezentacji.

## Nawigacja HUD po #182

Przycisk **Panele** w lewej grupie górnego paska prowadzi do istniejących paneli państwa, regionów i raportów. Menu jest zakotwiczone bezpośrednio pod przyciskiem, zachowuje kompaktową szerokość, równe marginesy oraz wspólną szerokość nagłówków i wierszy. Zamyka się po wyborze, kliknięciu poza nim lub Escape. Kliknięcie poza menu jest obsłużone w `Main._input`, zanim zdarzenie może trafić do mapy. Licznik aktywnych inwestycji pozostaje widoczny przy przycisku i w menu. Dostępne zakończenia inwestycji oznaczają wiersz dziennika liczbą, a podpowiedź podaje datę. **Menu gry** pozostaje po prawej stronie. Porównanie sześciu rozmiarów i skal jest w [raporcie #182](../testing/HUD_NAVIGATION_182.md).

## Opcjonalny przewodnik decyzji po #183

Nowa kampania pokazuje krótkie wprowadzenie z przyciskiem **Pomiń wprowadzenie**. W menu **Panele → Pierwsze decyzje** można otworzyć przewodnik ponownie. Wczytanie starszego lub bieżącego zapisu nie otwiera go samo i nie wymaga nowych pól zapisu.

Pięć kroków pokazuje bieżący stan państwa i zaznaczonego regionu, powiązane sygnały, istniejącą wycenę typu i skali, aktywne zlecenia oraz ostatni raport miesięczny i zakończony projekt. Odczyty pochodzą z `WorldStateReader`, `RegionInfoViewModel`, aktualnego snapshotu wyceny i istniejących raportów. Brak danych, blokada lub brak zlecenia pozostają jawne; przewodnik nie wylicza alternatywnej symulacji.

Przyciski przewodnika otwierają istniejące porównanie regionów, wycenę, listę inwestycji, dziennik lub raport. Nie wybierają regionu, typu ani skali, nie zatwierdzają wydatku i nie sterują pauzą ani tempem. Escape zamyka przewodnik. Panel rezerwuje prawą część układu kamery i mapy, a test układu sprawdza 1600×900 i 1920×1080 przy skalach 0,8, 1,0 i 1,2. Scenariusz automatyczny i nierozstrzygnięte obserwacje gracza są w [raporcie #183](../testing/DECISION_GUIDE_183.md).

Jeżeli gracz otworzy wycenę z przewodnika, zamknięcie okna inwestycji wraca do tego samego kroku z ostatnim rzeczywistym snapshotem typu i skali. Pusty snapshot zwalnianego formularza nie nadpisuje go; zmiana regionu albo stanu kampanii czyści cache. Wynik wyceny nadal pochodzi z `InfrastructurePanel`. Reakcje grup pochodzą z `SimulationEngine.get_internal_politics_state()` i są oznaczone jako modelowe. Żądania otwarcia porównania, inwestycji i dziennika pozostają otwarciami, także gdy panel jest już widoczny.

## Układ HUD po #117, przed #182

```text
┌ tytuł · państwo · Menu · Dziennik · Inwestycje(n) ─── data · || · +1 dzień · − +2 + · wydarzenie · finanse ┐
│ selektor trybu i legenda │ mapa, kompas, region                    panel województwa                    │
│ selektor                 │                                         │ informacje / raport                  │
│                          │ podziałka · zoom · źródła                │                                      │
└──────────────────────────┴─────────── panel województwa · Rozwój → Inwestycje (#106) ───────────────────────────┘
                              modalne okno Inwestycje otwiera się nad mapą
```

Przycisk `▶ Wznów` lub `Ⅱ Wstrzymaj` opisuje działanie także tekstem, a podpowiedź wskazuje skrót Space. Obok zegara stale widać stan pauzy/wznowienia i poziom 1–4; podpowiedź podaje dokładne tempo. Nowa kampania zaczyna się na pauzie na najniższym poziomie 1 (`0,25 dnia/s`). Status i kontrolki zachowują wysokość paska, a finanse mieszczą się także na wąskim ekranie. `−` i `+` zmieniają poziom bez zmiany stanu pauzy; podpowiedzi przycisków pokazują tempo poziomu docelowego. `+1 dzień` nadal wykonuje dokładnie jeden krok po pauzie. Skróty Space, N, E i 1–5 pozostają dostępne; klawisze 4–5 wskazują poziom 4.

Stały dolny pasek usunięto. `MapScaleOverlay` stoi przy lewym dolnym rogu mapy obok selektora, rysuje podziałkę z efektywnej skali kamery i istniejącego przelicznika jednostek projekcji oraz pokazuje zoom. Podziałka odświeża się po zmianie widoku, a podpis krótko wskazuje GUGiK/PRG i GUS/TERYT; pełna atrybucja jest w podpowiedzi. Prostokąt nakładki jest wykluczony z obszaru etykiet. Legenda nadal mieści się w osobnym selektorze poza mapą. Dolny panel województwa pozostaje wejściem do zarządzania, a formularz inwestycji jest modalny i wyświetla się nad mapą.

Szkic porównawczy powstał przed implementacją. Widoki bazowe i po zmianie zapisano dla [1600×900 przed](../../artifacts/pr-117-hud-redesign/before-1600x900.png), [1600×900 po](../../artifacts/pr-117-hud-redesign/after-1600x900.png), [1920×1080 przed](../../artifacts/pr-117-hud-redesign/before-1920x1080.png) i [1920×1080 po](../../artifacts/pr-117-hud-redesign/after-1920x1080.png); podziałka i elementy TopBar są sprawdzane na obu rozdzielczościach.

Górny pasek pokazuje budżet inwestycyjny państwa i stały przycisk **Inwestycje (n)**. Spełnia to GDD §03, sekcja 10, decyzję 9 o stałym dostępie do informacji o stanie kraju. Przycisk otwiera jeden krajowy panel aktywnych zleceń; pusty panel podaje czytelny stan. Wiersze pochodzą z `WorldStateReader.get_active_investments()`, są sortowane po terminie, nazwie regionu i stabilnych identyfikatorach. Pokazują region, typ/skale, opłacony koszt, dni postępu, pasek postępu i termin z pozostałymi dniami. Pełny koszt jest wykazany przy zleceniu i pomniejsza budżet od razu; panel nie wylicza fikcyjnego kosztu dziennego.

Kliknięcie wiersza zamyka listę i ustawia właściwy region w dolnym oknie akcji. Nie zmienia selekcji mapy ani kamery. Odświeżenie informacji o zaznaczonym regionie nie retargetuje otwartego okna akcji; jawne zaznaczenie regionu lub kliknięcie innego wiersza zmienia jego cel. Przy wczytywaniu kampanii cel pozostaje przypięty, jeśli nadal jest dostępnym regionem; jego dane są odświeżane z nowego stanu.

Panel odświeża się po rozpoczęciu/progresie/ukończeniu/anulowaniu zlecenia, zmianie daty i przywróceniu widoku po wczytaniu kampanii. Aktywne wiersze dają dostęp do potwierdzenia anulowania, które wyświetla aktualną wycenę i wymaga jawnego potwierdzenia. Gdy lista jest otwarta, istniejące wiersze są aktualizowane po ID inwestycji i sortowane bez wymiany zachowanych kontrolek, co utrzymuje fokus. Gdy lista jest zamknięta, odświeża się tylko licznik; zawartość synchronizuje się po otwarciu. Kolejka odświeżeń scala zdarzenia z jednego kroku symulacji; lista nie jest odpytywana w każdej klatce. Zakończone i anulowane zlecenia znikają z tej listy, a ich raporty pozostają w istniejącym [Dzienniku](EVENT_JOURNAL.md) i raporcie inwestycji. Panel nie zapisuje własnego stanu.

Widoki testowe z 16 pozycjami: [1600×900](../../artifacts/pr-119-active-investments/1600x900.png) i [1920×1080](../../artifacts/pr-119-active-investments/1920x1080.png). Obrazy używają jawnie syntetycznych nazw regionów i kwot, nie danych gry.

Potwierdzenie anulowania pokazuje koszt poniesiony, postęp, zwrot i koszt netto. Widoki okna: [1600×900](../../artifacts/pr-121-investment-cancellation/confirmation-1600x900.png) i [1920×1080](../../artifacts/pr-121-investment-cancellation/confirmation-1920x1080.png). Dane pochodzą z syntetycznego scenariusza testowego.

Pozycja **Dziennik i raporty** w menu Panele oraz klawisz J otwierają historię ukończonych i anulowanych inwestycji. Szczegóły listy, jej filtrów i zachowania fokusu opisuje [architektura dziennika](EVENT_JOURNAL.md). Escape zamyka najpierw aktualnie otwarte raporty lub listę inwestycji, a potem dziennik przed powrotem do menu gry. Skrót J jest pomijany, gdy fokus ma `LineEdit` lub `TextEdit`.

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

Domyślny tryb automatyczny wycenia osobno trzy typy projektów i trzy skale dla każdego aktywnego województwa. Tryb ręczny (zaawansowany) zachowuje dotychczasowe wspólne porównanie celu, typu i skali. Polskie nazwy skal to Mała, Średnia i Duża. Każdy wiersz pokazuje najwyżej jedną lokalną rekomendację, priorytet oraz krótkie uzasadnienie. Osobny kafel podaje najlepszy region, problem, typ i skalę projektu, koszt, czas oraz przewidywany efekt.

Jawna kolejność potrzeb automatycznych:

| Priorytet | Warunek i kwalifikacja | Wybór skali |
| --- | --- | --- |
| Pilny · mieszkalnictwo | Bieżąca wolna pojemność wynosi `0` lub mniej, a atrakcyjność jest o co najmniej `1 pkt` wyższa niż w innym regionie o znanej wartości. Diagnoza nie czeka na zamknięcie miesiąca. Wycena musi zwiększyć pojemność i zostawić dodatnią liczbę wolnych miejsc według istniejącej ludności. | Preferuj nieujemną dzienną zmianę netto, potem niższy koszt, krótszy czas i mniejsze utrzymanie. Pojemność nie jest liczbą migrantów. |
| Wysoki · transport | Bieżący indeks jest co najmniej `10 pkt` poniżej średniej co najmniej dwóch regionów ze znaną infrastrukturą. Skala musi poprawiać indeks o co najmniej `max(2 pkt, ceil(10% zmierzonej luki))`. | Spośród spełniających próg preferuj nieujemną zmianę netto, potem niższy koszt, krótszy czas, mniejsze utrzymanie i większą poprawę. |
| Obserwacja · migracja | Ujemne saldo pochodzi z kompletnego najnowszego zamkniętego miesiąca. Data końcowa raportu musi zgadzać się z datą oceny i końcem okresu sygnału; sygnał ma pozostać potwierdzony i nierozwiązany. Model musi wskazać co najmniej jeden dodatkowy zgodny region źródłowy po projekcie oraz dodatnią wolną pojemność. | Odrzuć warianty dające mniej niż 75% najlepszego przewidywanego wzrostu liczby źródeł. Spośród pozostałych preferuj nieujemną zmianę netto, niższy koszt, krótszy czas i mniejsze utrzymanie. Większa skala jest wybierana tylko wtedy, gdy podnosi modelowany efekt do tego progu. Liczba źródeł to potencjał modelu, nie ludzie ani dowód przyczyny odpływu. |
| Możliwość · tereny inwestycyjne | Kompletna wycena musi wykazać wzrost modelowej liczby pracujących o co najmniej 0,5% znanej dostępnej siły roboczej, wzrost produkcji i nieujemną dzienną zmianę netto. | Spośród kwalifikujących się skal wybierz nieujemną zmianę netto, potem najniższy koszt i krótszy czas. Nie nazywaj dostępnej siły roboczej bezrobociem. |

Porównanie potrzeb stosuje hierarchię tabeli, a nie wspólny wynik mieszający różne jednostki. Najpierw odrzuca warianty niespełniające progu skutku danej potrzeby. W obrębie pozostałych najpierw preferuje nieujemną dzienną zmianę netto, potem niższy rzeczywisty koszt, krótszy czas, mniejsze utrzymanie i większą zmierzoną poprawę. Remis rozstrzyga kolejność typów Transport, Tereny inwestycyjne, Mieszkalnictwo, następnie skala Mała, Średnia, Duża, a przy wyborze regionu stabilne ID. Diagnoza wyraźnie rozróżnia potwierdzony problem, modelową możliwość, brak danych oraz brak potrzeby. Nieznana dostępna siła robocza nie jest podstawą do twierdzenia, że nie ma potrzeby inwestować, i nie jest tłumaczona jako bezrobocie. Krajowe niepokryte utrzymanie nie jest przypisywane województwu. Bez potwierdzonej potrzeby lub dodatniego skutku modelowego panel nie wymusza projektu.

Każda prognoza korzysta z `quote_infrastructure_investment()` dla dokładnej pary typu i skali, z aktualnym budżetem kampanii. Przy niedostępnym projekcie widok zachowuje jego typ i skalę, pokazuje przyczynę z wyceny i nie podmienia projektu. „Inwestuj” otwiera istniejące okno `Rozwój` z rekomendowanym województwem, typem i skalą. Okno ponownie wycenia ten sam wybór; wydatek zatwierdza gracz.

Rozwijane szczegóły pokazują koszt, czas, efekt, uzasadnienie, utrzymanie, zmianę środków netto oraz dostępne prognozy produkcji, podatków, puli inwestycyjnej, modelowych pracujących i siły roboczej. Zmiana pojemności pozostaje odrębna od napływu migracji. Brak danych nie jest pokazywany jako zero.

Okno wykorzystuje dostępną wysokość między paskiem gry a dolną nakładką; tabela przewija się wewnątrz. Układ mieści ludność, nagłówki i przyciski bez przycinania przy 1600×900 i 1920×1080. Cache wycen i prognoz jest per region, typ i skala. Zmiana budżetu przebudowuje rekomendacje tylko po przekroczeniu progu dostępności którejś skali; zmiana daty aktualizuje tylko terminy wycen. Stan regionu, aktywne zlecenia, sygnały, konfiguracja migracji i program rozwoju unieważniają odpowiednie dane, a szczegóły otwartych wierszy pozostają rozwinięte. Ukryty panel odczytuje aktualny stan po ponownym otwarciu. Rekomendacje są pochodnym stanem interfejsu i nie zmieniają balansu, kampanii ani formatu zapisu. Implementacja i dowody #175 są w [raporcie doradcy](../testing/INVESTMENT_ADVISOR_175.md).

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
