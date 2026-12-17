# Zegar symulacji

`SimulationEngine` przechowuje datę rozpoczęcia, bieżącą datę i liczbę wykonanych dni. `SimulationCalendar` oblicza kolejny dzień kalendarza gregoriańskiego bez czasu systemowego; po 9999-12-31 krok zwraca błąd bez zmiany stanu. `WorldStateReader` odczytuje datę i indeks z silnika. Historyczna data pomiaru GUS nie ulega zmianie.

`SimulationClock` jest niezależny od drzewa scen. Domyślnie jeden dzień trwa dwie sekundy przy 1×; prędkości 2× i 4× zwielokrotniają tempo, nie wielkość kroku. Zegar startuje na pauzie. Akumulator przechowuje całkowite mikrosekundy czasu symulacji i ułamkową resztę konwersji delta. Zmiana prędkości, pauza i ręczny krok zachowują dotychczasowy postęp. Pauza nie dodaje czasu ani nie przetwarza zaległości. Maksymalnie osiem kroków przypada na klatkę; reszta pozostaje w akumulatorze. Błąd kroku zatrzymuje zegar.

Konwersja kompensuje błąd reprezentacji w granicy 0,0000001 mikrosekundy (0,1 pikosekundy): wartość bliska całej mikrosekundzie może zostać do niej podniesiona, a poprawka jest zachowana jako ujemna reszta i rozliczana w następnych klatkach. Ogranicza to błąd graniczny, nie kumulując przyspieszenia; rozróżnienie czasu poniżej tej tolerancji nie jest gwarantowane. Pauza włączona przez odbiorcę sygnału w trakcie kroku pozwala zakończyć ten krok, ale wstrzymuje następne i zachowuje zaległość.

Czytnik zachowuje świat przez silną referencję, a silnik przez słabą. Po zwolnieniu silnika `get_current_date()` i `get_step_index()` zwracają `null`; odczyty regionów nadal działają na zachowanym świecie. Nie powstaje cykl silnych referencji.

Przejście do kolejnego miesiąca zwraca podsumowanie kończonego miesiąca: rok, miesiąc, datę końcową, faktyczną liczbę dni i indeks kroku. Przy przejściu roku kolejność sygnałów kalendarza to zmiana daty, zamknięcie miesiąca, zamknięcie roku. Przechowywane jest tylko ostatnie podsumowanie. Dzienne kroki realizują [inwestycje infrastrukturalne](INFRASTRUCTURE_INVESTMENTS.md) przed podsumowaniem okresu.

`SimulationRunner` przekazuje delta i intencje HUD do zegara. Space przełącza pauzę, 1/2/3 wybierają 1×/2×/4× i wznawiają grę, N wykonuje dzień na pauzie. Utrata fokusu włącza pauzę, a powrót nie wznawia gry. Dane zegara obejmują prędkość, pauzę, mikrosekundy długości dnia, akumulator, fractional remainder i limit kroków. Migawka zegara należy do [wersjonowanego zapisu kampanii](SAVE_GAME.md); odtworzenie zachowuje akumulator i prędkość, ale uruchamia zegar na pauzie.

Wyniki zależą od kolejności wykonanych kroków, nie od prędkości ani klatek renderowania. Pomiary testu `run_clock_tests.gd` dotyczą wyłącznie neutralnych kroków na syntetycznym katalogu 16 regionów, nie przewidują kosztu gospodarki.

Test HUD przekazuje zdarzenia klawiszy przez `SubViewport.push_input`, sprawdza fokus przycisku i pól tekstowych oraz zegar przy otwartym panelu i mapie ludności. Sprawdza zachowanie zaznaczenia, przesunięcia i przybliżenia kamery. Wariant `--real` używa lokalnych danych PRG. Powiadomienie o utracie fokusu jest w teście symulowane, a nie wywoływane przez przełączenie okien systemu.

Test zegara obejmuje 600 sekund przy 24, 60, 165 i 240 FPS oraz 4×, w tym granice miesięcy i lat. Reprezentacja ułamkowego czasu klatki może umieścić wynik nieznacznie przed granicą dnia; test wymaga osiągnięcia oczekiwanego kroku po dodatkowej mikrosekundzie czasu rzeczywistego.
