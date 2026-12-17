# Uproszczona gospodarka regionalna

Wartości ekonomiczne są parametrami balansu gry, a nie statystykami GUS. `EconomyConfig` centralizuje współczynniki w punktach bazowych (10 000 = 100%). Populacja pochodzi z bieżącego `PopulationState`; brak pomiaru pozostaje brakiem danych, a populacja zero jest prawidłową wartością.

`RegionalEconomyCalculator` działa jako czysty moduł bez zależności od scen. Oblicza pracujących jako `floor(populacja × 4500 / 10000)`. Pozostała populacja nie jest opisywana jako bezrobotna. Produkcja modelowa wynosi `floor(pracujący × 200 PLN × mnożnik produktywności / 10000)`, gdzie mnożnik to `10000 + (infrastruktura − 25) × 50`. Podatki to `floor(produkcja × 1000 / 10000)`, a wkład do wspólnego budżetu inwestycyjnego to `floor(podatki × 100 / 10000)`. Każdy etap zaokrągla w dół do pełnego PLN. Nie jest to PKB, zysk firm ani dochód mieszkańców.

Krok silnika wycenia dzień ze stanów na początku dnia, następnie przygotowuje ukończenia inwestycji i zatwierdza stany regionów. Dopiero po udanym zatwierdzeniu księguje produkcję, podatki i wkład do istniejącego budżetu. Zlecenie inwestycji nadal pobiera koszt przy zatwierdzeniu; wydatek jest przypisany do bieżącego miesiąca i nie jest odejmowany ponownie. Efekt infrastruktury ukończonej na granicy daty zaczyna wpływać na prognozę kolejnego dnia.

Reader udostępnia prognozę dzienną osobno od ksiąg okresu oraz zwraca kopie słowników. Agregacja państwa przechodzi wyłącznie po aktywnych regionach, których ID WorldState już nie dopuszcza do równoczesnej aktywacji rodzica i potomka. Niekompletne regiony nie generują fikcyjnego dochodu.

Okres finansowy obejmuje dni rozliczone przez kroki symulacji. Saldo zamknięcia odzwierciedla saldo początkowe plus wpływy minus wydatki. Przechowywane jest tylko bieżące i ostatnie zamknięte podsumowanie.
