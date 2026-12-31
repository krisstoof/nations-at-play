# Operacje wojskowe i generałowie · #27

## Zakres

`OperationalWarfareSystem` obsługuje konflikt skonfigurowany przez scenariusz. Rozkaz obejmuje cel polityczny, region ADM1, dowódcę, liczebność przydziału, osobodni zaopatrzenia i jawne warunki zatrzymania. Stan armii i straty są agregatami liczbowymi; symulacja nie tworzy obiektów żołnierzy.

Scenariusz podaje profil sił gracza, umiejętności dowódców, profile regionów teatru działań i próg kosztu wymagający decyzji rządu. Region teatru musi należeć do katalogu i być kontrolowany przez przeciwnika w chwili wydania rozkazu.

## Konfiguracja scenariusza

Scenariusz wielopaństwowy może wskazać `active_region_ids` oraz opcjonalne `initial_controller_by_region`. W konfiguracji `operational_warfare` wymagane są `conflict_id`, `title`, `opponent_country_id`, `theater_region_ids`, `commanders`, `force_profile`, `regions` i `government_cost_limit_pln`. Każdy profil regionu mapuje się na jeden identyfikator regionu teatru. Brak `operational_warfare` oznacza scenariusz bez aktywnego konfliktu.

Liczebności oznaczają osoby, a zapasy — osobodni, czyli liczbę osób pomnożoną przez dni zaopatrzenia. Wartości zakończone `_bps` są punktami bazowymi: `10 000` odpowiada 100%. Koszty są podawane w złotych. Profil obrońcy jest agregatem regionu, nie listą jednostek.

## Rozkaz i rozstrzygnięcie dnia

Dzienne pokrycie zaopatrzenia wynosi `min(pozostałe_osobodni, liczebność_rozkazu) / liczebność_rozkazu`. Wpływa proporcjonalnie na skuteczność, morale i koszt zużytych zapasów; prognoza używa tej samej reguły co symulacja. Przy zerowym zapasie i `halt_on_supply_exhaustion` rozkaz zatrzymuje się przed walką.

Gracz wycenia rozkaz przed jego wydaniem. Prognoza pokazuje przybliżony czas, koszt, pokrycie zaopatrzeniem i to, czy koszt przekracza limit rządu. Koszt równy limitowi mieści się w limicie. Przekroczenie wstrzymuje rozkaz do jawnej zgody rządu.

Codzienny wynik jest deterministyczny dla stanu kampanii. Siła natarcia zależy od przydzielonych osób, wyposażenia, gotowości, wyszkolenia, morale, umiejętności dowódcy, zapasów i modyfikatora ataku terenu. Siła obrony zależy od liczebności obrońców, wyposażenia, gotowości, wyszkolenia, morale, przygotowania obrony i terenu. Ich stosunek wyznacza dzienny postęp i presję, od której liczone są agregowane straty obu stron. Bez zapasów tempo natarcia spada, a morale szybciej maleje.

Rozkaz zatrzymuje się po przekroczeniu warunku strat, spadku morale do progu, wyczerpaniu zapasów (jeśli gracz wybrał taki warunek), decyzji gracza albo przekroczeniu zatwierdzonego limitu kosztu. Niezależne siły i zapasy niewykorzystane po zatrzymaniu wracają do puli. Przejęcie regionu zmienia wyłącznie jego kontrolę; własność pozostaje bez zmian.

## Cel polityczny i pokój

Odtworzenie zapisanej operacji jest sprawdzane na podstawie historycznej zmiany kontroli z #23. Rozejm sprawdza aktualny kontroler; ponowna utrata regionu przed podpisaniem pozostawia sukces operacyjny w historii, ale wyklucza sukces polityczny.

Osiągnięcie celu „przywrócenie kontroli” kończy operację, ale samo nie zapisuje sukcesu politycznego. Sukces wymaga późniejszego podpisania zawieszenia broni. Zawieszenie podpisane przed odzyskaniem kontroli zatrzymuje aktywną operację i pozostaje wynikiem bez osiągnięcia celu.

Panel „Wojna i generałowie” pokazuje historię rozkazów, pasek postępu, straty, morale, zapasy, koszty, status polityczny i dostępne decyzje. Na mapie region ADM1 teatru otrzymuje osobny kontur: czerwony dla operacji aktywnej, złoty podczas oczekiwania na zgodę rządu i pomarańczowy po zatrzymaniu. Dane ADM1 są wczytywane, gdy front ich wymaga. Przycisk regionu w karcie rozkazu wskazuje ten region na mapie.

## Zapis i granice zakresu

Zapis przechowuje konfigurację konfliktu przez identyfikator scenariusza oraz stan rozkazów, zasobów zbiorczych, kosztów, postępu i wyniku politycznego. Wczytanie waliduje rozkazy i spójność z kontrolą regionów przed zatwierdzeniem stanu świata. Zapis wykonany po zatrzymaniu operacji zachowuje przyczynę zatrzymania i dostępne zasoby.

Ten moduł rozstrzyga kampanię operacyjną i próg wydatków. Nie pobiera kosztów z budżetu państwa ani nie symuluje mobilizacji cywilnej, parlamentu, pełnych warunków traktatu czy pokoju dla całej wojny. Te reguły należą do późniejszych zadań gospodarki, administracji i pokoju.

## Integracja kontroli terytorium i decyzje rządu

Po integracji #23 właściciel regionu i jego kontroler pozostają osobnymi wartościami `TerritorialControl`. Teatr może obejmować region należący do gracza, jeśli kontroluje go przeciwnik. Zmiana po operacji aktualizuje kontrolera w ramach dziennej partii stanów regionów i zachowuje właściciela.

Operacja zachowuje także `is_disputed`; rozstrzygnięcie sporu należy do mechanizmów politycznych. Historia rozkazów jest kompletna, a mapa pokazuje najwyżej jeden bieżący front na region. Rozkaz odrzucony przed startem nie tworzy konturu, zwycięstwo usuwa starszy kontur regionu, a rozejm czyści wszystkie fronty.

Prognozę ponad limit rząd może zatwierdzić albo odrzucić. Odrzucenie kończy oczekujący rozkaz i zwraca pozostałe rezerwy. Flaga `resources_returned` chroni przed ponownym zwrotem.

Rozejm jest stanem całego konfliktu. Jego podpisanie zatrzymuje oczekujące i aktywne rozkazy, usuwa kontury frontu, zachowuje historię i utrwala wynik polityczny. Kolejne rozkazy są blokowane. Podgląd dnia pracuje na kopii `next_state`; właściwy stan zmienia się dopiero przy `apply_preview()`.

Walidator zapisów odtwarza izolowany silnik z konfiguracją scenariusza, aktywnymi regionami, początkowym podziałem kontroli i konfiguracją konfliktu. Zgodność zapisu wskazuje kraj gracza z `SimulationEngine.get_country_id()`, niezależnie od kolejności regionów w świecie.
