# Gospodarka i ludność

## Tempo i wydarzenia

Kampania zaczyna się na pauzie. Pięć poziomów szybkości wykonuje odpowiednio 1, 3, 7, 15 lub 30 pełnych dni na sekundę. Zmiana poziomu zachowuje datę i ułamek aktualnego dnia. Zegar nie pomija kroków.

Wybierz **Do wydarzenia** albo naciśnij E, aby przewinąć do najbliższego ukończenia inwestycji. Status pokazuje region (jeżeli wszystkie projekty dotyczą tego samego regionu), datę, pozostałe dni i liczbę projektów. Wszystkie zlecenia kończące się tego dnia są rozliczane razem, a przewijanie zatrzymuje się po utworzeniu raportów. Space, ponowne E, **Zatrzymaj**, wybór zwykłej szybkości, menu zapisu, wczytanie gry i utrata fokusu zatrzymują przewijanie. Każdy wykonany dzień pozostaje w stanie kampanii.

## Finanse państwa

Górny pasek rozróżnia środki dostępne na nowe inwestycje, wynik netto od początku miesiąca oraz prognozowany dzienny wpływ. Prognoza nie jest zaksięgowanym przychodem i może się zmienić. Gwiazdka oznacza niepełne dane regionalne. Brak danych nie jest zerem.

Panel pokazuje stan otwarcia, przekazane środki, wydatki, stan bieżący i poprzednie rozliczenie. Dostępne środki to stan otwarcia plus przekazany wkład minus wydatki. Całkowity podatek jest informacyjny; do budżetu inwestycyjnego trafia jego część. Koszt projektu jest pobierany przy zatwierdzeniu, także podczas pauzy.

## Raport ukończenia inwestycji

Po zastosowaniu efektu infrastruktury silnik zapisuje niezmienny raport projektu. Raport porównuje istniejącym kalkulatorem gospodarki stan regionu bezpośrednio przed zmianą i stan po niej, przy tej samej populacji oraz konfiguracji. Nie księguje ponownie produkcji, podatków ani wpływów. Dzienny model gospodarki korzysta z nowego poziomu infrastruktury od następnego kroku; migracja i zmiana populacji nie są przypisywane efektowi projektu.

Raport podaje faktycznie pobrany koszt i daty, infrastrukturę oraz dzienną produkcję, podatki i wkład do budżetu inwestycyjnego. Wartości modelowe nie gwarantują przyszłego dochodu. Jeżeli populacja jest nieznana, wynik gospodarczy pozostaje nieznany. Przyciskiem **Dziennik** lub skrótem J otworzysz historię zakończonych inwestycji; powiadomienie o ukończeniu prowadzi bezpośrednio do konkretnego raportu. W dzienniku możesz wyszukiwać region bez względu na wielkość liter i polskie znaki, filtrować region, skalę i okres względem daty kampanii, sortować oraz przechodzić po 100 wpisów. **Pokaż region** zaznacza region i otwiera jego panel. Historia raportów pozostaje częścią zapisu kampanii.

Przykład przy populacji 100 000: infrastruktura 25 → 27, produkcja 9 000 000 → 9 090 000 PLN/d, podatki rosną o 9 000 PLN/d, a wkład do budżetu inwestycyjnego o 90 PLN/d. To prognoza wynikająca z parametrów modelu przy stałej populacji, nie gwarantowana kwota przyszłych wpływów.

## Co daje inwestycja

W prototypie państwo zaczyna z budżetem inwestycyjnym 5 mld PLN, a region z infrastrukturą 25/100. To ustawienia balansu gry. Źródłowe dane ludności GUS mają datę 31.12.2024.

| Projekt | Koszt | Czas gry | Wzrost indeksu |
|---|---:|---:|---:|
| Mały | 50 mln PLN | 30 dni | +2 |
| Średni | 200 mln PLN | 90 dni | +5 |
| Duży | 500 mln PLN | 180 dni | +10 |

**Przykład na danych testowych.** W regionie o 100 000 mieszkańców model zakłada 45 000 pracujących. Przy indeksie 25 dzienna produkcja modelowa wynosi 9 mln PLN. Mały projekt podnosi indeks do 27. Przy tej samej populacji produkcja rośnie do 9,09 mln PLN. Podatki rosną o 9 000 PLN, a dzienny wkład do budżetu inwestycyjnego o 90 PLN. Pozostałe regiony również zasilają budżet.

## Dlaczego prognoza może różnić się od wyniku

Prognoza zmienia jeden parametr, infrastrukturę. Rozliczenie używa stanu z początku dnia. W trakcie projektu liczba mieszkańców mogła się zmienić. Porównaj datę, populację i wynik pierwszego pełnego dnia z nowym indeksem. Dzienna produkcja modelowa, podatki i pieniądze na inwestycje to trzy różne wartości.

## Jak odczytać migrację

### Bieżące sygnały regionalne

Po zamknięciu miesiąca dziennik i porównanie regionów pokazują sygnały modelu: ujemne saldo migracji, brak wolnych miejsc w atrakcyjniejszym regionie, infrastrukturę co najmniej 10 punktów poniżej średniej znanych regionów oraz niepokryty koszt utrzymania na poziomie kraju. Braki danych nie tworzą nowego sygnału; gdy uniemożliwiają ocenę już aktywnego warunku, dziennik pokazuje brak danych zamiast fałszywego ustąpienia. Sygnał mieszkaniowy nie dowodzi przyczyny odpływu, a koszt kraju nie wskazuje regionu. Utrzymujący się warunek aktualizuje jeden wpis; potwierdzone ustąpienie go zamyka, a późniejszy powrót rozpoczyna nowe wystąpienie. Sygnały nie uruchamiają wydatków ani pauzy. Na obecnym etapie pojemność mieszkaniowa wynika ze scenariusza i gracz nie może jej bezpośrednio zwiększyć przez budowę mieszkań; dostępne inwestycje rozwijają infrastrukturę. Szczegóły opisuje [kontrakt sygnałów regionalnych](../architecture/REGIONAL_PROBLEM_SIGNALS.md).

Wybierz **Zmiana ludności**, aby porównać otwarcie i zamknięcie ostatniego rozliczonego miesiąca. Strzałki ▲ i ▼ oznaczają wzrost i spadek, = oznacza zero, a kreska oznacza brak danych. Daty w legendzie obejmują faktyczne dni porównania. Na początku kampanii porównanie pojawi się po pierwszym zamknięciu miesiąca.

Na granicy miesiąca mieszkańcy mogą przenieść się do atrakcyjniejszego regionu z wolnymi mieszkaniami. Przeniesienie 100 osób pomiędzy regionami daje zmiany −100 i +100. Suma krajowa pozostaje taka sama. Historyczny pomiar GUS pozostaje punktem odniesienia. Powiatów nie dodajemy do sumy ich województwa. Brak danych nie oznacza zera.

Przez około 6 sekund po ukończeniu inwestycji mapa pokazuje wyróżniony obrys i wzrost infrastruktury w punktach. W ustawieniu **Animacje** można wyłączyć płynne przejścia. Po wygaśnięciu otwórz **Dziennik**, wybierz raport i kliknij **Pokaż region**, aby ponownie zobaczyć jego efekt. Automatyczne wyróżnienie zostawia kamerę, wybór i zegar tam, gdzie były.

[Inwestycje](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/INFRASTRUCTURE_INVESTMENTS.md) · [Wzory i jednostki](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/REGIONAL_ECONOMY.md) · [Migracje](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/REGIONAL_MIGRATION.md)

---

[Start](Home.md) · [Kampania](Pierwsza-kampania.md) · [Symulacja](Symulacja.md) · [Wydania](Wydania.md) · [Rozwój](Rozwoj.md) · [Pomoc](Pomoc.md)
