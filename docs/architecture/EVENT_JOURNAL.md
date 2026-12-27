# Dziennik zdarzeń

## Zakres

Dziennik daje dostęp do historycznych raportów ukończonych i anulowanych inwestycji. Raport ukończenia pozostaje dostępny po wygaśnięciu krótkiego powiadomienia, a anulowanie pojawia się w dzienniku bez takiego powiadomienia. Obsługuje typy `INVESTMENT_COMPLETED` i `INVESTMENT_CANCELLED`. Anulowanie pokazuje region, datę, skalę, koszt, zwrot, koszt netto i postęp, bez sugerowania efektu infrastrukturalnego. Wspiera decyzję GDD §03.10, pkt 11: krótkie komunikaty mają pozostać dostępne w dzienniku. W pierwszych 30 minutach gracz powinien móc wrócić do wcześniejszego działania i odczytać jego wynik (§02).

## Źródło i model prezentacji

`InvestmentCompletionReport` pozostaje autorytatywnym, niezmiennym zapisem faktów z chwili ukończenia. `EventJournalViewModel` tworzy z niego tymczasowy wpis zawierający typ i stabilne ID `INVESTMENT_COMPLETED:<report_id>`, datę, nazwę aktywnego regionu, skalę, nazwę projektu, jego efekt i referencję do raportu. Wpisy są budowane ponownie z raportów i katalogu po zmianie kampanii. Powtórzone ID w historii deduplikuje się; `configure()` zastępuje cały poprzedni zbiór, dlatego ten sam ID z innego zapisu nie zachowuje starych danych.

Model nie dopisuje kopii danych do silnika ani zapisu. Brakująca nazwa katalogowa ma bezpieczny opis „Nieznany region”. Szczegółowy widok czyta istniejące pola raportu: faktyczny koszt i daty, efekt właściwy dla typu projektu, atrakcyjność migracyjną oraz zapisane wyniki kalkulatora przy stałej populacji. Nie wykonuje obliczeń symulacji i nie dopisuje ekonomicznych skutków.

## Filtry, sortowanie i aktualizacja

`EventJournalFilter` łączy kryteria AND: fragment nazwy regionu, region aktywnego państwa, skala inwestycji i okres. Wyszukiwanie przycina białe znaki, ignoruje wielkość liter i polskie znaki diakrytyczne. Lista regionów pochodzi wyłącznie z aktywnych regionów kraju. Zakresy 30/90/365 dni oraz bieżący rok liczone są względem daty kampanii, nie zegara systemowego. Wpis prezentacji zapamiętuje ordinal Gregorian przy utworzeniu; filtr buduje posortowaną bazę raz, a kolejne daty znajdują zakres binarnie. Gdy granice nie zmieniają zbioru wydarzeń, panel pomija przebudowę listy i szczegółów. Nowe raporty dopisywane są do ciepłego cache bez skanowania starszej historii. Aktualizacje daty i raportów w tej samej klatce łączą się w jedno odświeżenie. „Cała historia” nie jest ponownie filtrowana przy każdym dniu symulacji.

Domyślne sortowanie pokazuje najnowsze zdarzenia. W razie tej samej daty porządek jest deterministyczny: znormalizowana nazwa regionu, ID regionu, a na końcu ID raportu. Zmiana sortu nie usuwa zaznaczenia, jeśli wybrany raport nadal spełnia filtry. Wyniki są dzielone na strony po 100; pusta historia i brak dopasowań mają osobne komunikaty.

Silnik przekazuje zakończone raporty istniejącym batchowym kanałem `investment_report_created` / `_pending_investment_reports`. Panel przyjmuje cały batch przez `add_reports()`, odświeża posortowany cache raz i wstawia nowe pozycje do aktywnej strony, gdy jej dotychczasowe wpisy nadal mieszczą się w wynikach. Lista jest ograniczona do 100 elementów UI, tabela szczegółów używa stale tych samych 20 komórek, a ukryty panel nie renderuje szczegółów. Nie zmieniaj semantyki `_sync_investment_reports` ani kolejki opóźnionego batcha: odczyt zapisu usuwa oczekujące raporty poprzedniej kampanii, a pozostawiony callback nie może dodać ich po odczycie.

## Interakcja i nawigacja

Przycisk **Dziennik** w `TopBar` jest dostępny również przy pustej historii. J przełącza panel, ale nie przechwytuje znaków, gdy fokus ma `LineEdit` lub `TextEdit`; zdarzenia echo są pomijane. Escape zamyka dziennik przed powrotem do menu, a panel przy zamknięciu przywraca poprzedni fokus, jeżeli kontrolka nadal istnieje.

Kliknięcie powiadomienia inwestycji wybiera raport po jego ID i otwiera dziennik. Po ułożeniu listy zaznaczony wpis jest przewijany do viewportu, także gdy jest na dalszej stronie albo ukrywa go aktywny filtr. Ponowne otwarcie przywraca widoczność bieżącego wyboru. Zwykły napływ raportów nie przewija listy, gdy gracz przegląda historię. Jeżeli raport ukrywa bieżący filtr, wybór czyści filtry i wyszukiwanie, aby raport pozostał widoczny. **Pokaż region** przekazuje cały wybrany historyczny raport: UI zamyka dziennik, zaznacza jego region i centruje kamerę. Raport ukończenia odtwarza marker efektu właściwego dla typu projektu. Anulowanie nie odtwarza takiego markera, ponieważ efekt projektu nie został zastosowany. Nawigacja nie szuka ostatniego zdarzenia wyłącznie po ID regionu.

## Zapis i przyszłe zdarzenia

Zapis przechowuje `investment_completion_reports` i `investment_cancellation_reports`; patrz [format kampanii](SAVE_GAME.md). Filtry, sort, strona, fokus, otwarty raport i lista wpisów są pochodnym stanem UI i nie trafiają do pliku. Starszy zapis bez historii nadal otwiera pusty dziennik. Odczyt zapisu z historią zastępuje listę bieżącej kampanii, a markerów nie odtwarza automatycznie.

Przy dodawaniu kolejnego typu zdarzenia trzeba wskazać jego autorytatywne dane źródłowe, stabilny typ/ID i jednoznaczne tłumaczenie; nie dodawać osobnego logu w silniku bez uzasadnienia. Raportowanie kraju i statystyki wymagane przez przyszłe zestawienia należą do osobnego zakresu.

Aktywne sygnały problemów regionalnych również korzystają z widoku dziennika, ale ich źródłem jest monitor miesięcznego stanu symulacji, a nie raport inwestycji. Utrzymujący się warunek odświeża ten sam wpis; po ustąpieniu wpis znika z bieżącej listy, a powrót dostaje nowe ID wystąpienia. Wpisy sygnałów nie trafiają do `get_report_dictionaries()` ani do zapisanych tablic raportów inwestycyjnych. Podsumowanie ostatniego miesiąca jest źródłem zmian rozpoczęcia i ustąpienia dla odbiorców kampanii. Szczegóły progów i cyklu życia opisuje [kontrakt sygnałów regionalnych](REGIONAL_PROBLEM_SIGNALS.md).

## Weryfikacja

- `tests/ui/run_event_journal_model_tests.gd` sprawdza model, filtry, sort, okresy dat, deduplikację i granice paginacji.
- `tests/ui/run_game_hud_tests.gd` sprawdza pustą historię, skrót, Escape, batchowe przyrosty, szczegóły, kliknięcie powiadomienia przy aktywnym filtrze, nawigację, zapis/odczyt i geometrię UI; sprawdza też, że zaznaczony prostokąt jest widoczny po scrollu przy 1280×720 i 1600×900, na dalszej stronie, po ponownym otwarciu i przy nowych raportach.
- `tests/ui/run_save_game_integration_tests.gd` sprawdza wymianę historii oraz opróżnianie callbacka batcha po odczycie innej kampanii.
- `tests/simulation/benchmark_investment_report_ui.gd` zachowuje pomiar batchowego przyjęcia raportów i wpływu historii na symulację.
- `tests/simulation/benchmark_event_journal.gd` mierzy listę 100/500/1000/5000 wpisów w trzech rozdzielczościach, po trzy przebiegi każdej kombinacji.
- `tests/simulation/benchmark_event_journal_time_filter.gd` mierzy odroczone odświeżenie otwartego dziennika z filtrem 30 dni przy poziomie 4 (3 dni/s), dla 100/1000/5000 wpisów oraz wygasania zera, jednego lub wielu raportów i dopływu nowych raportów; zmianę daty i raport łączy przed jednym odświeżeniem UI.
- `artifacts/pr-81-event-journal/selected-last-1280x720.png` pokazuje zaznaczony ostatni raport w widocznym obszarze listy po przewinięciu.
