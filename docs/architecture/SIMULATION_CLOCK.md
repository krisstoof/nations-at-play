# Zegar symulacji

`SimulationEngine` przechowuje datę scenariusza, bieżącą datę i liczbę wykonanych dni. `SimulationCalendar` oblicza kolejny dzień kalendarza gregoriańskiego bez czasu systemowego; po `9999-12-31` krok zwraca błąd bez zmiany stanu. Każdy poprawny krok wywołany przez zegar wykonuje dokładnie jeden `SimulationEngine.step()`. Rozliczenia miesięczne, roczne, finanse i inwestycje pozostają w tej samej kolejności silnika.

## Zwykłe tempo

`SimulationSpeedConfig` jest jedynym źródłem pięciu poziomów sterowania: 1, 3, 7, 15 i 30 dni symulacji na sekundę. Etykieta `1×`–`5×` oznacza wybrany poziom; podpowiedź pokazuje rzeczywistą liczbę dni na sekundę. Kampania zaczyna się na pauzie i poziomie 1. Wielkość kroku zawsze wynosi jeden dzień; gra nie używa `Engine.time_scale`.

Akumulator liczy mikrosekundy symulowanego postępu, zachowuje ułamek konwersji delty i nie gubi nadmiarowych pełnych dni. Zmiana szybkości nie zmienia daty ani części dnia. Pauza nie dodaje czasu ani nie nadrabia klatek spędzonych poza grą. W jednej klatce zegar wykonuje najwyżej osiem dni i sprawdza po każdym pełnym kroku budżet 5 ms. Gdy pojedynczy dzień przekroczy budżet, kończy się cały krok i zegar oddaje sterowanie. Błąd silnika zatrzymuje zegar bez częściowego dnia.

`SimulationRunner` mapuje Space na pauzę/wznowienie, klawisze 1–5 na zwykłe szybkości, N na pojedynczy dzień w pauzie i E na przewijanie do najbliższego ukończenia inwestycji. Pole tekstowe zachowuje własne skróty. Powtarzane zdarzenia klawiszy są ignorowane.

## Przewijanie do inwestycji

`NextInvestmentEventResolver` nie zależy od UI. Czyta aktywne zlecenia kraju, waliduje datę ukończenia i wybiera najwcześniejszą. Zlecenia z tej samej daty są sortowane po `order_id`; jeden krok dnia silnika kończy je atomowo i tworzy wszystkie raporty przed zatrzymaniem przewijania. Zwykłe zamknięcia miesięcy i lat nie zatrzymują tego trybu. Nowe zlecenie może zmienić cel na wcześniejszy; zniknięty albo błędny cel jest ponownie rozwiązywany. Błąd kroku lub brak raportu w oczekiwanym dniu zatrzymuje tryb z komunikatem bez wykonywania dodatkowego dnia.

Przewijanie korzysta z osobnego, ograniczonego pętlowania dziennych kroków i tego samego limitu ośmiu kroków oraz 5 ms na klatkę. Nie zmienia wybranego poziomu zwykłej szybkości. Zatrzymuje się po wymaganych raportach i włącza pauzę. Przycisk `Zatrzymaj`, ponowne E, Space, wybór zwykłej szybkości, otwarcie menu zapisu, wczytanie gry, utrata fokusu i nieobsłużony Escape przerywają przewijanie. Wykonane dni nie są cofane. Przewijanie, cel i prezentacja statusu nie należą do stanu zapisu.

Bez aktywnej inwestycji przycisk przewijania jest wyłączony i wyjaśnia przyczynę w podpowiedzi. Podczas pracy pokazuje region, datę, liczbę dni i liczbę równoczesnych projektów. Zmiana czasu nie ustawia kamery, warstwy mapy ani zaznaczenia. Raporty i znaczniki inwestycji używają istniejących sygnałów silnika i niezależnego czasu rzeczywistego.

## Zapis, precyzja i determinizm

Zegar zachowuje wersję konfiguracji, pauzę, poziom, długość dnia w mikrosekundach, limit kroków, akumulator i signed fractional remainder. Nowa konfiguracja ma wersję 2 i stałą długość dnia 1 000 000 mikrosekund. Zapis wersji 1 bez pola wersji jawnie mapuje poziomy 1→1, 2→2, 4→3; akumulator i reszta są skalowane do tego samego ułamka dnia. Wczytanie zawsze zatrzymuje zegar, zachowuje zaległość i nie wznawia trybu wydarzenia.

Konwersja kompensuje błąd reprezentacji w granicy 0,0000001 mikrosekundy (0,1 pikosekundy): korekta jest zachowywana jako signed remainder i rozliczana w następnych klatkach. To ogranicza błąd graniczny, nie kumulując przyspieszenia; rozróżnienie czasu poniżej tej tolerancji nie jest gwarantowane.

Wyniki zależą od kolejności kompletnych kroków, nie od szybkości ani częstotliwości renderowania. `tests/simulation/run_clock_tests.gd` porównuje pięć poziomów przy 15, 30, 60 i 120 FPS, długie przebiegi, ułamki, jitter delty, pauzę, ręczny krok, backlog i migrację starych zapisów. `run_event_scroll_tests.gd` sprawdza brak celu, cel pojedynczy, równoczesne raporty, miesiąc/rok/rok przestępny, przerwanie, wznowienie, zmianę celu i zgodność stanu z ręcznym przebiegiem.

Pomiary kosztu pojedynczego kroku w `run_clock_tests.gd` dotyczą syntetycznego katalogu 16 regionów i nie przewidują kosztu gospodarki. Dedykowany [benchmark szybkości symulacji](../testing/SIMULATION_SPEED_BENCHMARK.md) porównuje dzień, granice okresów, ukończenia inwestycji i przewijanie. Pełne benchmarki są oddzielone od szybkiego zestawu regresji.

HUD test przekazuje zdarzenia klawiszy przez `SubViewport.push_input`, sprawdza fokus pól tekstowych oraz zegar przy panelu regionu i mapie ludności. Powiadomienie o utracie fokusu jest w teście symulowane, a nie wywoływane przez przełączanie okien systemu. Wariant `--real` używa lokalnych danych PRG.
