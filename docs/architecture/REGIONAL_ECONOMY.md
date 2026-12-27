# Uproszczona gospodarka regionalna

Wartości ekonomiczne są parametrami balansu gry, a nie statystykami GUS. `EconomyConfig` centralizuje współczynniki w punktach bazowych (10 000 = 100%). Populacja pochodzi z bieżącego `PopulationState`; brak pomiaru pozostaje brakiem danych, a populacja zero jest prawidłową wartością.

`RegionalEconomyCalculator` działa jako czysty moduł bez zależności od scen. Oblicza pracujących jako `min(floor(populacja × (4500 + bonus zatrudnienia) / 10000), dostępna zdolność zatrudnienia)`. Bonus jest mierzony w punktach bazowych i ograniczony do 1000 pb; nieznana zdolność zatrudnienia nie jest zamieniana na zero, a znana wartość już uwzględnia zarezerwowanych pracowników. Pozostała populacja nie jest opisywana jako bezrobotna. Produkcja modelowa wynosi `floor(pracujący × 200 PLN × mnożnik produktywności / 10000)`, gdzie mnożnik to `10000 + (infrastruktura − 25) × 50`. Podatki to `floor(produkcja × 1000 / 10000)`, a wkład do wspólnego budżetu inwestycyjnego to `floor(podatki × 100 / 10000)`. Każdy etap zaokrągla w dół do pełnego PLN. Nie jest to PKB, zysk firm ani dochód mieszkańców.

Informacja o regionie pokazuje udział modelowo pracujących jako `pracujący / populacja × 100%`, używając liczby pracujących po zastosowaniu ograniczeń populacji i znanej dostępnej zdolności zatrudnienia. Nieznana zdolność zatrudnienia pozostaje nieograniczona zgodnie z kalkulatorem. Przy braku liczby pracujących, nieznanej lub zerowej populacji albo niespójnych wartościach widok pokazuje brak danych.

Krok silnika wycenia dzień ze stanów na początku dnia. Z dziennego wkładu do wspólnego budżetu inwestycyjnego płaci należne utrzymanie infrastruktury, a potem przygotowuje ukończenia inwestycji i zatwierdza stany regionów. Koszt obowiązujący w tym kroku wynosi `max(0, infrastruktura − 25) × 1000 PLN` na region. Silnik pobiera najwyżej dostępne saldo po wpływie; resztę zapisuje jako niedobór bieżącego okresu bez długu i bez przeniesienia na następny dzień. Dopiero po udanym zatwierdzeniu księguje produkcję, podatki, wkład i utrzymanie. Zlecenie inwestycji nadal pobiera koszt przy zatwierdzeniu jako osobny wydatek; nie zalicza go do utrzymania. Efekt infrastruktury ukończonej na granicy daty zaczyna zwiększać produkcję i koszt utrzymania od następnego dnia.

Reader udostępnia prognozę dzienną osobno od ksiąg okresu oraz zwraca kopie słowników. Agregacja państwa przechodzi wyłącznie po aktywnych regionach, których ID WorldState już nie dopuszcza do równoczesnej aktywacji rodzica i potomka. Niekompletne regiony nie generują fikcyjnego dochodu.

Interfejs finansów odczytuje saldo i księgi z readera oraz pokazuje osobno prognozę dzienną. Czytnik zwraca przy prognozie stan obliczenia oraz liczbę regionów znanych i nieznanych; brak danych nie jest zerem. UI nie księguje podatków ani nie zmienia kolejności kroku. Po wydatku w pauzie odświeżenie następuje po zdarzeniu rozpoczęcia inwestycji, a po kroku po zdarzeniu gospodarki. Format i zawartość zapisów nie zmieniły się.

Okres finansowy obejmuje dni rozliczone przez kroki symulacji. Saldo zamknięcia odzwierciedla saldo początkowe plus wpływy minus wydatki. Przechowywane jest tylko bieżące i ostatnie zamknięte podsumowanie.

## Konfiguracja, źródła i ograniczenia

Bieżące i ostatnie księgi okresów, saldo oraz parametry kalkulatora są przechowywane w [zapisie kampanii](SAVE_GAME.md), aby wznowienie nie naliczało ponownie dochodu za rozliczone dni.

Wartości `employment_rate_bps=4500`, `daily_output_per_worker_pln=200`, `effective_tax_rate_bps=1000`, `investment_allocation_bps=100`, infrastruktura bazowa `25` oraz bonus `50 bps/punkt` są stałymi balansu gry w `scripts/simulation/economy_config.gd`. Parametry utrzymania (`baseline_infrastructure_index=25`, `daily_cost_per_point_pln=1000`, konfiguracja v1) są osobną, wersjonowaną stałą balansu w `scripts/simulation/infrastructure_maintenance_config.gd`. Nie pochodzą z GUS. Populacja pochodzi z istniejącego katalogu scenariusza i jego `PopulationSnapshot`, a potem z mutowalnego `PopulationState`; bieżące obliczenia nie zastępują danych historycznych. Brak populacji nie jest zamieniany na zero; znana infrastruktura nadal wyznacza utrzymanie, a prognoza dochodu pozostaje niedostępna. Dostępne regiony są agregowane bez podwójnego liczenia ADM1/ADM2, a wynik państwa wskazuje niekompletne pokrycie.

Walidator wyznacza produktywność dla obu końców infrastruktury (0 i 100), korzystając z liniowości wzoru. Odrzuca konfigurację, gdy minimum produktywności jest niedodatnie albo maksimum nie mieści się w int64. Kalkulator ponownie odrzuca niedodatnią produktywność przed dzieleniem, niezależnie od walidacji konfiguracji.

Pieniądze są całkowitymi PLN, a stawki punktami bazowymi. Kalkulator dzieli wartości przed mnożeniem, kontroluje granicę iloczynu i zwraca jawny błąd zamiast ograniczać wynik. Agregacja państwa i sumy okresowe sprawdzają dodawanie przed zatwierdzeniem dnia. Dzienna księga rozdziela należność utrzymania, zapłatę i niedobór; saldo zamknięcia to saldo otwarcia + wpływy + zwroty − koszt projektów − zapłacone utrzymanie. Niedobór nie jest przyszłym zobowiązaniem. Zlecenie infrastruktury pobiera koszt przy akceptacji. Wydatek wpływa na miesiąc akceptacji, nawet gdy gra jest zapauzowana; przyspieszenie zegara nie zmienia kwot za jeden dzień symulacji. Wartości miesięczne dotyczą rozliczonych dni, także jeśli pierwszy miesiąc zaczyna się w jego trakcie.

Prognoza w wycenie inwestycji korzysta z tego samego kalkulatora co księgowanie i porównuje stan przed efektem z tym samym stanem po efekcie projektu, przy niezmienionej populacji i zdolności zatrudnienia. Transport zmienia produktywność i koszt utrzymania, teren inwestycyjny zmienia bonus zatrudnienia, a mieszkania zmieniają pojemność demograficzną; UI nie księguje żadnego przychodu. Przy braku populacji inwestycja nadal może być zatwierdzona, ale prognoza ekonomiczna jest pomijana. Nieznana dostępna zdolność zatrudnienia nie jest ograniczeniem kalkulatora, natomiast znana dostępna zdolność zatrudnienia ogranicza pracujących.

## Walidacja i benchmark

Dedykowane testy uruchamia się poleceniem:

```sh
godot --headless --path . --script res://tests/simulation/run_economy_tests.gd
```

Test obejmuje wartości referencyjne, punkty graniczne produktywności, zero i brak populacji, overflow, odczyt tylko do kopii, prognozę inwestycji, naliczenie kosztu, zamknięcia miesiąca/roku oraz równanie salda. Test HUD sprawdza widoczny przycisk finansów, dokładne saldo w tooltipie i Escape. Benchmark syntetyczny (`benchmark_economy.gd`) mierzy kalkulator, pełny krok i zamknięcia miesięcy dla 16/380/1000 regionów i 365/3650 dni oraz aktywną inwestycję. Pomiary nie aktywują ADM2 w polskim scenariuszu.

Migration runs only at month boundaries, after that day's economy has used opening-of-day population and after completed regional projects. The model conserves people within the country, respects housing capacity and leaves unknown population untouched. See [regional migration](REGIONAL_MIGRATION.md).
