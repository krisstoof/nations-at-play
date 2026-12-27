# Ocena społeczna i decyzje administracyjne · #24

## Zakres

Pierwszy demonstrator M3 udostępnia jeden wykonalny wybór: projekt mieszkaniowy w regionie A albo zachowanie środków na istniejący projekt transportowy w regionie B. Region A jest kontrolowanym regionem o największym wykorzystaniu znanej pojemności mieszkaniowej. Region B jest innym kontrolowanym regionem o najniższym indeksie infrastruktury. Remisy rozstrzyga identyfikator regionu. Oba projekty muszą przejść istniejącą wycenę inwestycji.

Zatwierdzenie A albo B uruchamia istniejące polecenie `start_infrastructure_investment`. Model polityczny zapisuje wybrany wariant i kontekst polecenia, ale nie obciąża budżetu drugi raz. Odrzucenie propozycji nie mutuje świata. Anulowanie korzysta z istniejącej wyceny i komendy anulowania oraz zachowuje faktyczny zwrot.

Kwoty, terminy i wagi reakcji są **testowymi parametrami balansu**. Projekt A używa `HOUSING / MEDIUM` (200 mln PLN, 90 dni, +2 000 miejsc), a projekt B `TRANSPORT / LARGE` (500 mln PLN, 180 dni, +10 indeksu infrastruktury). UI opisuje reakcje jako skalę demonstracyjną 0–100 pkt, nie sondaż ani rozkład głosów.

## Wskaźniki

Wszystkie wyniki mają jednostkę punktów i zakres 0–100. Nie są głosami wyborczymi.

| Wskaźnik | Obliczenie w demonstratorze | Częstotliwość |
| --- | --- | --- |
| Zadowolenie gospodarstw szukających mieszkań | Wolna pojemność mieszkaniowa ÷ pojemność regionu × 100. | Po zmianie regionu i w każdym udanym kroku. |
| Zadowolenie grupy dojazdów i firm | Bieżący indeks infrastruktury regionu. | Po zmianie regionu i w każdym udanym kroku. |
| Poparcie grupy mieszkaniowej | 50 + 10% odchylenia jej zadowolenia od 50; +6 pkt po zatwierdzeniu A; −6 pkt, gdy wybrany projekt B faktycznie blokuje wcześniej dostępną wycenę A. | Po poleceniu i w każdym udanym kroku. |
| Poparcie grupy dojazdów i firm | 50 + 10% odchylenia zadowolenia od 50; +6 pkt po zatwierdzeniu B; −6 pkt, gdy wybrany projekt A faktycznie blokuje wcześniej dostępną wycenę B. | Po poleceniu i w każdym udanym kroku. |
| Ocena rządu | Średnia poparcia obu grup, z równą wagą. | Po poleceniu i w każdym udanym kroku. |
| Zaufanie | Baza 50 pkt + 5 pkt za każde ukończone zobowiązanie, z limitem 100. Anulowanie nie daje premii i nie nakłada formalnej kary. | Po ukończeniu projektu i w każdym udanym kroku. |
| Stabilność państwa | Baza 70 pkt. Luka poparcia co najmniej 10 pkt tworzy dzień napięcia. Każde 7 kolejnych dni odejmuje 5 pkt; gdy luka znika, licznik napięcia cofa się o 1 dzień na krok. | W każdym udanym dziennym kroku. |

Warunki grup pochodzą z aktywnego `RegionState` i `DemographyState`. Wagi, liczba grup i bazowe oceny są wyłącznie parametrami demonstracyjnymi. Powiadomienia i raporty problemów regionalnych nie naliczają reakcji ponownie; silnik odczytuje stan, a nie sygnał UI.

## Prognoza, wynik i alternatywa

Panel pokazuje stan bieżący, koszt, termin, przewidywaną datę ukończenia obu opcji, zmianę pojemności lub infrastruktury oraz prognozę reakcji grup dla A i B. Wycena jest bez zmian stanu. Po zatwierdzeniu silnik zapisuje datę, autora, wariant, wybrany region, identyfikator istniejącej inwestycji, alternatywny region i projekt, migawkę prognozy oraz wynik. Rozpoczęta alternatywa ma własny identyfikator zlecenia, datę startu, przewidywane ukończenie i status. Ukończenie oraz anulowanie są rozpoznawane po tym identyfikatorze w istniejących raportach; zapis przechowuje także osobną datę wyniku, faktyczny zwrot i koszt netto.

Koszt alternatywny przypisujemy decyzji tylko wtedy, gdy alternatywa była dostępna przed zatwierdzeniem, a koszt wybranego projektu od razu obniża saldo poniżej jej kosztu. Późniejsze, niezwiązane wydatki nie tworzą kosztu wcześniejszego wyboru. Licznik rośnie w udanych krokach, w których istniejąca wycena zablokowanej opcji zwraca `insufficient_funds`. Okres blokady zamyka się, gdy wycena ponownie staje się dostępna, alternatywne zlecenie rusza albo pojawia się inna przyczyna niedostępności. Zakończony okres nie otwiera się ponownie od późniejszego, niezwiązanego wydatku. Kwota zwrotu i data anulowania pochodzą z istniejącego raportu inwestycyjnego.

Ukończenie wybranego projektu zmienia pojemność mieszkaniową albo infrastrukturę przez istniejący efekt inwestycji. Migracje i przepływy księgi nadal rozlicza dotychczasowe zamknięcie miesiąca. Historia decyzji odwołuje się do raportu inwestycji jako źródła; nie powiela kosztu, efektu ani zwrotu. `WorldStateReader.get_internal_politics_state()`, `get_administrative_decision_history()` i `get_last_administrative_decision()` udostępniają ten sam wynik do przyszłej oceny przez #26.

## Zapis i granice zakresu

`SimulationEngine.export_save_state()` zapisuje opcjonalny `political_assessment_state`: regiony grup, bieżące oceny, czas napięcia, sekwencję decyzji i historię. Odczyt waliduje zakresy, daty i regiony. Starszy zapis bez tego pola rozpoczyna demonstracyjny stan od bieżących danych, bez odtwarzania nieistniejącej historii. Jeśli aktywne inwestycje czasowo pozostawiają mniej niż dwa kwalifikujące się regiony, silnik ponawia inicjalizację po zwolnieniu regionu przez projekt.

Ten zakres nie dodaje partii, wyborów, kalendarza wyborczego ani formalnych skutków niespełnionych obietnic. Te reguły pozostają w #62, #134 i #136. Decyzję można odczytać przez reader i panel; otwarcie panelu nie wykonuje kroku ani nie zmienia wyniku.

## Weryfikacja

`tests/simulation/run_political_assessment_tests.gd` sprawdza aktualny stan, wycenę bez mutacji, obie opcje, ograniczony budżet, opóźnienie dostępnej alternatywy, pauzę, pojedyncze księgowanie, anulowanie, ukończenie, źródło raportu i zgodność zapisu. `tests/ui/run_political_assessment_panel_tests.gd` sprawdza treść, dostępność przycisków oraz przejście przez istniejącą komendę inwestycji.
