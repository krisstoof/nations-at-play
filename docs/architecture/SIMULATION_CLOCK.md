# Zegar symulacji

`SimulationEngine` przechowuje datę scenariusza, bieżącą datę i liczbę wykonanych dni. `SimulationCalendar` oblicza kolejny dzień kalendarza gregoriańskiego bez czasu systemowego; po `9999-12-31` krok zwraca błąd bez zmiany stanu. Każdy poprawny krok wywołany przez zegar wykonuje dokładnie jeden `SimulationEngine.step()`. Rozliczenia miesięczne, roczne, finanse i inwestycje pozostają w tej samej kolejności silnika.

## Zwykłe tempo

`SimulationSpeedConfig` jest jedynym źródłem czterech poziomów: `0,25`, `0,5`, `1` i `3` dni symulacji na sekundę. HUD pokazuje poziom 1–4; podpowiedź wskazuje dokładne tempo i skrót klawiszowy. Przyciski wolniej/szybciej zachowują stan pauzy, a na krańcach są wyłączone. Nowa kampania zaczyna się na pauzie na najniższym poziomie 1 (`0,25 dnia/s`). Wielkość kroku zawsze wynosi jeden dzień; gra nie używa `Engine.time_scale`.

Akumulator liczy mikrosekundy symulowanego postępu, zachowuje ułamek konwersji delty i nie gubi nadmiarowych pełnych dni. Zmiana szybkości nie zmienia daty ani części dnia. Pauza nie dodaje czasu ani nie nadrabia klatek spędzonych poza grą. W jednej klatce zegar wykonuje najwyżej osiem dni i sprawdza po każdym pełnym kroku budżet 5 ms. Gdy pojedynczy dzień przekroczy budżet, kończy się cały krok i zegar oddaje sterowanie. Błąd silnika zatrzymuje zegar bez częściowego dnia.

`SimulationRunner` mapuje Space na pauzę/wznowienie, klawisze 1–4 na cztery tempa, a zachowany klawisz 5 na najszybsze tempo. Klawiszowy wybór wznawia kampanię. N wykonuje jeden dzień w pauzie, a E przewija do najbliższego ukończenia inwestycji. Pole tekstowe zachowuje własne skróty. Powtarzane zdarzenia klawiszy są ignorowane. Identyfikatory skrótów z ustawień #87 pozostają stabilne, więc zapisane klawisze użytkownika są zachowane.

## Przewijanie do inwestycji

`NextInvestmentEventResolver` nie zależy od UI. Czyta aktywne zlecenia kraju, waliduje datę ukończenia i wybiera najwcześniejszą. Zlecenia z tej samej daty są sortowane po `order_id`; jeden krok dnia silnika kończy je atomowo i tworzy wszystkie raporty przed zatrzymaniem przewijania. Zwykłe zamknięcia miesięcy i lat nie zatrzymują tego trybu. Nowe zlecenie może zmienić cel na wcześniejszy; zniknięty albo błędny cel jest ponownie rozwiązywany. Błąd kroku lub brak raportu w oczekiwanym dniu zatrzymuje tryb z komunikatem bez wykonywania dodatkowego dnia.

Przewijanie korzysta z osobnego, ograniczonego pętlowania dziennych kroków i tego samego limitu ośmiu kroków oraz 5 ms na klatkę. Nie zmienia wybranego poziomu zwykłej szybkości. Zatrzymuje się po wymaganych raportach i włącza pauzę. Przycisk `Zatrzymaj`, ponowne E, Space, wybór zwykłej szybkości, otwarcie menu zapisu, wczytanie gry, utrata fokusu i nieobsłużony Escape przerywają przewijanie. Wykonane dni nie są cofane. Przewijanie, cel i prezentacja statusu nie należą do stanu zapisu.

Bez aktywnej inwestycji przycisk przewijania jest wyłączony i wyjaśnia przyczynę w podpowiedzi. Podczas pracy pokazuje region, datę, liczbę dni i liczbę równoczesnych projektów. Zmiana czasu nie ustawia kamery, warstwy mapy ani zaznaczenia. Raporty i znaczniki inwestycji używają istniejących sygnałów silnika i niezależnego czasu rzeczywistego.

## Zapis, precyzja i determinizm

Zegar zachowuje wersję konfiguracji, pauzę, poziom, długość dnia w mikrosekundach, limit kroków, akumulator i podpisaną resztę ułamkową. Konfiguracja v4 ma stałą długość dnia 1 000 000 mikrosekund oraz tempa `0,25`, `0,5`, `1` i `3` dni/s. Zapis v1 bez pola wersji mapuje historyczne tempa `0,5`, `1` i `2` dni/s na poziomy v4 `2`, `3` i `4`; akumulator i reszta są skalowane do tego samego ułamka dnia. Zapis v2 mapuje poziomy `1`, `2`, `3`, `4`, `5` (odpowiednio `1`, `3`, `7`, `15`, `30` dni/s) na v4 `3`, `4`, `4`, `4`, `4`. Zapis v3 mapuje `1`, `2`, `3` (odpowiednio `1`, `3`, `7` dni/s) na v4 `3`, `4`, `4`. Wczytanie zachowuje datę, termin zlecenia i częściowy postęp dnia, zatrzymuje zegar i nie wznawia trybu wydarzenia. Nie istnieje osobna preferencja tempa w `UserPreferences`; zachowane preferencje dotyczą klawiszy i pauz.

Konwersja kompensuje błąd reprezentacji w granicy 0,0000001 mikrosekundy (0,1 pikosekundy): korekta jest zachowywana jako podpisana reszta i rozliczana w następnych klatkach. To ogranicza błąd graniczny, nie kumulując przyspieszenia; rozróżnienie czasu poniżej tej tolerancji nie jest gwarantowane.

Wyniki zależą od kolejności kompletnych kroków, nie od szybkości ani częstotliwości renderowania. `tests/simulation/run_clock_tests.gd` porównuje cztery tempa przy 15, 30, 60 i 120 FPS, długie przebiegi, ułamki, jitter delty, pauzę, ręczny krok, backlog oraz migracje zapisów v1–v3. Test zapisu sprawdza również mapowanie v2 i v3 przez istniejący serwis zapisów. `run_event_scroll_tests.gd` sprawdza brak celu, cel pojedynczy, równoczesne raporty, miesiąc/rok/rok przestępny, przerwanie, wznowienie, zmianę celu i zgodność stanu z ręcznym przebiegiem.

Pomiary kosztu pojedynczego kroku w `run_clock_tests.gd` dotyczą syntetycznego katalogu 16 regionów i nie przewidują kosztu gospodarki. Dedykowany [benchmark szybkości symulacji](../testing/SIMULATION_SPEED_BENCHMARK.md) porównuje dzień, granice okresów, ukończenia inwestycji i przewijanie. Pełne benchmarki są oddzielone od szybkiego zestawu regresji.

HUD test przekazuje zdarzenia klawiszy przez `SubViewport.push_input`, sprawdza fokus pól tekstowych oraz zegar przy panelu regionu i mapie ludności. Powiadomienie o utracie fokusu jest w teście symulowane, a nie wywoływane przez przełączanie okien systemu. Wariant `--real` używa lokalnych danych PRG.
