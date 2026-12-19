# Miesięczny raport państwa

Raport jest zamkniętą, tylko do odczytu migawką okresu symulacji. Silnik publikuje ją raz przy przejściu z ostatniego dnia miesiąca na pierwszy dzień następnego, zanim wyzeruje bieżące liczniki. `period_start_date` uwzględnia dzień rozpoczęcia kampanii, a `end_date` wskazuje ostatni rozliczony dzień. Odczyt przez `WorldStateReader` zwraca kopię i nie zmienia stanu świata.

## Produkcja modelowa

Każdy udany dzienny krok pobiera produkcję regionów z tego samego `RegionalEconomyCalculator`, którego wyniki księguje gospodarka kraju. Liczniki regionalne należą do jednego bieżącego miesiąca i są osobne od dziennika zdarzeń. Migawka utrwala sumę kraju, sumy regionów, liczbę obserwowanych dni oraz kompletność. Źródło raportu oznaczone jako `regional_economy_daily_ledger` jest wynikiem reguł gry; nie jest pomiarem GUS ani rzeczywistą zmianą produkcji.

Zmiany porównują średnią dzienną ostatniego zamkniętego miesiąca ze średnią dzienną miesiąca poprzedniego, zaokrągloną do pełnych PLN na dzień. Taki mianownik obsługuje okresy różnej długości, w tym pierwszy, częściowy miesiąc kampanii. Wzrosty i spadki są sortowane po wielkości zmiany, a remis rozstrzyga rosnący identyfikator regionu. Pierwszy okres, niekompletne liczniki lub brak wspólnych kompletnych regionów wyświetlają powód niedostępności zamiast wyliczać przyczynę.

## Migracje, projekty i środki

Przepływy krajowe i regionalne pochodzą z planu migracji zamkniętego dnia. Raport pokazuje napływ i odpływ brutto, saldo kraju oraz największe regionalne wartości obu kierunków. W migracji wewnętrznej napływ i odpływ brutto mogą być dodatnie przy zerowym saldzie kraju. Brak przepływów jest przedstawiony jako zero, bez sztucznych wyróżnień regionów.

Ukończenia projektów zbierane są do osobnego, ograniczonego do aktualnego miesiąca licznika. Migawka zachowuje identyfikator i datę projektu, koszt oraz zapisane wyniki gospodarcze przed i po zmianie infrastruktury. Wartości przed/po są lokalnym pomiarem projektu. Raport nie przypisuje projektowi całej równoczesnej zmiany produkcji, na którą mogą wpływać populacja, migracja i inne zdarzenia.

Rozliczenie środków sprawdza równania `stan początkowy + zmiana netto = stan końcowy` oraz `wpływy inwestycyjne - wydatki = zmiana netto`. Podatki modelowe są pokazane osobno; wpływają na fundusz inwestycyjny według konfiguracji gospodarki i nie są drugi raz dodawane przy odczycie raportu.

## Interfejs i dostępność

Po pierwszym zamknięciu miesiąca Dziennik udostępnia przycisk raportu. Panel pokazuje okres, kraj i źródło; przy wierszach regionów można otworzyć istniejący panel mapy. Wyświetlanie raportu ani zaznaczenie regionu nie zatrzymują zegara. Escape zamyka raport. Raport pozostaje dostępny po wygaśnięciu powiadomień.

Starszy zapis z wcześniejszym podsumowaniem finansów i migracji nie zawiera kompletnej migawki produkcji i projektów. Nie udostępniamy go jako nowego raportu. Jeżeli starszy zapis został wykonany w środku miesiąca, brakuje wcześniejszych dziennych liczników; kolejny raport oznacza pokrycie jako częściowe i nie porównuje nieudokumentowanego okresu.

## Weryfikacja

- `tests/simulation/run_monthly_country_report_tests.gd` sprawdza pierwszy okres, sumy kraju, przepływ 100 osób przy saldzie 0, zerowy ruch, remisy, migrację starszego zapisu oraz zapis i odczyt na granicy grudnia i stycznia przy szybkości V.
- `tests/ui/run_monthly_country_report_ui_tests.gd` sprawdza otwarcie raportu i regionu bez wymuszania pauzy oraz układ w 1600×900 i 1920×1080.
- Wspólny runner `python tools/run_tests.py` uruchamia oba zestawy offline. Zrzuty przy renderowanym uruchomieniu Godota można wygenerować opcją `--capture` testu HUD raportu; trafiają do `artifacts/pr-82-monthly-report/`.
