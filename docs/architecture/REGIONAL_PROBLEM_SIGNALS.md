# Regional problem signals

## Zakres i dane

`RegionalProblemSignalMonitor` ocenia rzeczywisty stan aktywnego kraju raz po udanym zamknięciu miesiąca. Korzysta z podsumowania migracji i utrzymania za zamknięty okres oraz wynikowej ludności, pojemności mieszkaniowej i infrastruktury. Nie losuje zdarzeń, nie pauzuje zegara i nie zmienia świata, budżetu, migracji ani księgi utrzymania.

Robocze progi są jawne w `RegionalProblemSignalMonitor.defaults()`:

| Sygnał | Warunek | Zakres |
| --- | --- | --- |
| Ujemne saldo migracji | Kompletne dane regionalne i saldo poniżej 0 osób | Region |
| Brak wolnych mieszkań | Wolna pojemność do 0 osób włącznie oraz atrakcyjność co najmniej o 1 pkt wyższa niż w innym znanym regionie | Region |
| Luka infrastruktury | Infrastruktura co najmniej 10 pkt poniżej średniej regionów ze znaną infrastrukturą | Region |
| Niepokryte utrzymanie | Niezaspokojony koszt utrzymania infrastruktury powyżej 0 PLN | Kraj |

Atrakcyjność odpowiada istniejącemu modelowi migracji: `floor(infrastruktura / 2) + floor(bonus zatrudnienia / 20)`, w granicach 0–100. Pojemność mieszkaniowa obejmuje pojemność scenariusza i ukończone projekty mieszkaniowe pomniejszone o bieżącą ludność. Sygnały pokazują zmierzone warunki; sygnał mieszkaniowy nie stwierdza, że brak pojemności spowodował odpływ. Koszt utrzymania jest raportowany dla kraju i nie wskazuje regionu. Brakujące lub niekompletne wejście nie tworzy sygnału.

## Cykl życia i odbiorcy

Stabilny `signal_id` określa warunek po typie sygnału, regionie (lub zakresie kraju) i kraju. Przy pierwszym spełnieniu warunku silnik tworzy wystąpienie ze stabilnym `event_id`. Kolejne zamknięcia odświeżają wartość, okres i kontekst pod tym samym ID, bez nowej zmiany i powiadomienia. Kompletna ocena potwierdzająca ustąpienie emituje jedną zmianę `resolved` i usuwa sygnał z aktywnej listy. Zmiana zachowuje ostatni pomiar problemu w dotychczasowych polach `metric_value`, `context` i `period_*` oraz oznaczonych `last_confirmed_*`; bieżąca data, okres, wartość i kontekst potwierdzające ustąpienie są osobno w `resolution_*`. Brak lub niekompletność danych nie potwierdza ustąpienia: sygnał pozostaje pod tym samym ID ze statusem niedostępnej oceny, zachowuje ostatni pomiar i nie tworzy przejścia. Po powrocie danych warunek jest ponownie oceniany; potwierdzona kontynuacja zachowuje pierwotne wystąpienie, a potwierdzone ustąpienie emituje pojedyncze `resolved`. Późniejszy powrót po ustąpieniu otrzymuje nową datę i ID wystąpienia.

`SimulationEngine.get_regional_problem_signals()` oraz metoda czytnika zwracają bieżące aktywne rekordy. `get_last_regional_problem_signal_changes()` i pole `regional_problem_signal_changes` ostatniego podsumowania miesiąca udostępniają tylko rozpoczęcia i ustąpienia z tego zamknięcia wraz z regionem lub krajem, metryką, zmierzoną wartością, progiem, okresem i datą zmiany. Odbiorcy kampanii, tacy jak #24 i #134, mogą odczytać te dane bez sprzęgania decyzji z widokiem dziennika. Sygnały są dla tych odbiorców tylko do odczytu.

Istniejący dziennik pokazuje aktywne sygnały, zakres, datę wystąpienia, bieżący oceniany okres, metrykę i kontekst. Zmiana kontekstu lub pomiaru pod tym samym ID odświeża tekst i tooltip bez odtwarzania listy oraz bez utraty zaznaczenia. To bieżący stan symulacji, nie raport inwestycji ani druga zapisywana historia zdarzeń. Model porównania regionów udostępnia te same aktywne rekordy per region. Wyjaśnienie historycznej migracji nadal pochodzi z zapisanych danych planera #161; bieżący sygnał nie jest przedstawiany jako dowiedziona przyczyna historycznego salda.

## Ograniczenia obecnego etapu gry

Pojemność mieszkaniowa pochodzi z parametrów scenariusza i może wzrosnąć po ukończeniu projektu mieszkaniowego. Sygnał braku wolnych miejsc nadal opisuje bieżące ograniczenie migracji, nie dowodzi przyczyny odpływu i nie uruchamia automatycznie wydatków ani decyzji za gracza. Nieznana pojemność pozostaje nieznana i blokuje wycenę projektu mieszkaniowego.

Zapis przechowuje zweryfikowane progi robocze i aktywne sygnały potrzebne do deduplikacji następnego miesiąca. Nie utrwala pełnej historii sygnałów. Ostatnie podsumowanie miesiąca zawiera jedynie zestaw zmian z tego zamknięcia dla dalszych odbiorców. W dostępnych ustawieniach #87 nie ma preferencji powiadomień o sygnałach, dlatego korzystają one z istniejącego dziennika i nie dodają ustawienia ani wymuszonej pauzy.

## Weryfikacja

`tests/simulation/run_regional_problem_signal_tests.gd` sprawdza progi, równoczesne warunki, braki danych, granice miesięcy, wystąpienie/utrzymanie/ustąpienie/powrót, zapis i odczyt oraz brak zmian wyników symulacji. `tests/ui/run_event_journal_model_tests.gd`, `tests/ui/run_game_hud_tests.gd` i `tests/ui/run_region_comparison_tests.gd` sprawdzają prezentację dziennika, nawigację i kontekst porównania.
