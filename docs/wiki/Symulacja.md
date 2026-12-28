# Gospodarka i ludność

## Tempo i wydarzenia

Nowa kampania zaczyna się na pauzie na poziomie 1. Cztery poziomy wykonują odpowiednio 0,25, 0,5, 1 lub 3 pełne dni na sekundę. Na pasku widać numer poziomu; najedź na niego, aby zobaczyć tempo i skrót klawiszowy. Przyciski „−” i „+” zmieniają poziom bez wznawiania. Zmiana zachowuje datę i ułamek aktualnego dnia. Zegar nie pomija kroków.

Wybierz **Do wydarzenia** albo naciśnij E, aby przewinąć do najbliższego ukończenia inwestycji. Status pokazuje datę, pozostałe dni i liczbę projektów; tooltip statusu lub przycisku podaje regiony. Przy wąskim pasku szczegóły pozostają w tooltipie przycisku. Wszystkie zlecenia kończące się tego dnia są rozliczane razem, a przewijanie zatrzymuje się po utworzeniu raportów. Space, ponowne E, **Zatrzymaj**, wybór zwykłej szybkości, menu zapisu, wczytanie gry i utrata fokusu zatrzymują przewijanie. Każdy wykonany dzień pozostaje w stanie kampanii.

## Finanse państwa

Górny pasek rozróżnia środki dostępne na nowe inwestycje, wynik netto od początku miesiąca oraz prognozowany dzienny wpływ. Prognoza nie jest zaksięgowanym przychodem i może się zmienić. Gwiazdka oznacza niepełne dane regionalne. Brak danych nie jest zerem.

Panel pokazuje stan otwarcia, przekazane środki, wydatki, stan bieżący i poprzednie rozliczenie. Dostępne środki to stan otwarcia plus przekazany wkład minus wydatki. Całkowity podatek jest informacyjny; do budżetu inwestycyjnego trafia jego część. Koszt projektu jest pobierany przy zatwierdzeniu, także podczas pauzy.

## Raport ukończenia inwestycji

Po zastosowaniu efektu projektu silnik zapisuje niezmienny raport. Raport porównuje stan regionu bezpośrednio przed i po zmianie, przy tej samej populacji, dostępnej sile roboczej i konfiguracji kalkulatora. Nie księguje ponownie produkcji, podatków ani wpływów. Nowy bonus zatrudnienia wpływa na dzienny model gospodarki od następnego kroku; migracja pozostaje rozliczana na granicy miesiąca.

Raport podaje faktycznie pobrany koszt i daty oraz efekt właściwy dla projektu: poziom infrastruktury, bonus zatrudnienia albo pojemność mieszkaniową. Pokazuje również atrakcyjność migracyjną oraz dzienną produkcję, podatki i wkład do budżetu inwestycyjnego. Wartości modelowe nie gwarantują przyszłego dochodu. Jeżeli populacja jest nieznana, wynik gospodarczy pozostaje nieznany. Przyciskiem **Dziennik** lub skrótem J otworzysz historię zakończonych inwestycji; powiadomienie o ukończeniu prowadzi bezpośrednio do konkretnego raportu. W dzienniku możesz wyszukiwać region bez względu na wielkość liter i polskie znaki, filtrować region, skalę i okres względem daty kampanii, sortować oraz przechodzić po 100 wpisów. **Pokaż region** zaznacza region i otwiera jego panel. Historia raportów pozostaje częścią zapisu kampanii.

Przykład przy populacji 100 000: infrastruktura 25 → 27, produkcja 9 000 000 → 9 090 000 PLN/d, podatki rosną o 9 000 PLN/d, a wkład do budżetu inwestycyjnego o 90 PLN/d. To prognoza wynikająca z parametrów modelu przy stałej populacji, nie gwarantowana kwota przyszłych wpływów.

## Co daje inwestycja

W zakładce **Rozwój** wybierasz jeden z trzech osobnych kafelków: transport, teren inwestycyjny albo mieszkania. Potem wybierasz skalę. W prototypie państwo zaczyna z budżetem inwestycyjnym 5 mld PLN, a region z infrastrukturą 25/100. To ustawienia balansu gry. Źródłowe dane ludności GUS mają datę 31.12.2024.

| Projekt | Mały | Średni | Duży |
|---|---:|---:|---:|
| Transport | +2 pkt infrastruktury | +5 pkt | +10 pkt |
| Teren inwestycyjny | +25 pb bonusu zatrudnienia | +50 pb | +100 pb |
| Mieszkania | +500 miejsc | +2 000 miejsc | +5 000 miejsc |

Wszystkie projekty używają tych samych cen i czasów realizacji:

| Skala | Koszt | Czas gry |
|---|---:|---:|
| Mały | 50 mln PLN | 30 dni |
| Średni | 200 mln PLN | 90 dni |
| Duży | 500 mln PLN | 180 dni |

Bonus zatrudnienia ma limit 1000 pb. Kalkulator ogranicza modelowaną liczbę pracujących populacją i znaną dostępną siłą roboczą po odjęciu rezerwacji pracowników. Projekt mieszkaniowy zwiększa pojemność, ale nie tworzy mieszkańców; nieznana pojemność nie jest traktowana jak zero. W regionie może trwać tylko jeden projekt naraz.

Atrakcyjność migracyjna wynosi `floor(infrastruktura / 2) + floor(bonus zatrudnienia / 20)`, w zakresie 0–100. Migracja działa przy zamknięciu miesiąca, a wolna pojemność mieszkań ogranicza przyjęcia.

**Przykład transportu na danych testowych.** W regionie o 100 000 mieszkańców model zakłada 45 000 pracujących. Przy indeksie 25 dzienna produkcja modelowa wynosi 9 mln PLN. Mały projekt podnosi indeks do 27. Przy tej samej populacji produkcja rośnie do 9,09 mln PLN. Podatki rosną o 9 000 PLN, a dzienny wkład do budżetu inwestycyjnego o 90 PLN. Pozostałe regiony również zasilają budżet.

## Dlaczego prognoza może różnić się od wyniku

Prognoza zmienia efekt wybranego projektu i zachowuje pozostałe warunki. Rozliczenie używa stanu z początku dnia. W trakcie projektu liczba mieszkańców mogła się zmienić, a przy zatrudnieniu może też ograniczać ją dostępna siła robocza po rezerwacjach. Porównaj datę, populację i wynik pierwszego pełnego dnia z nowym indeksem, bonusem albo pojemnością. Dzienna produkcja modelowa, podatki i pieniądze na inwestycje to trzy różne wartości.

## Jak odczytać migrację

### Bieżące sygnały regionalne

Po zamknięciu miesiąca dziennik i porównanie regionów pokazują sygnały modelu: ujemne saldo migracji, brak wolnych miejsc w atrakcyjniejszym regionie, infrastrukturę co najmniej 10 punktów poniżej średniej znanych regionów oraz niepokryty koszt utrzymania na poziomie kraju. Braki danych nie tworzą nowego sygnału; gdy uniemożliwiają ocenę już aktywnego warunku, dziennik pokazuje brak danych zamiast fałszywego ustąpienia. Sygnał mieszkaniowy nie dowodzi przyczyny odpływu, a koszt kraju nie wskazuje regionu. Utrzymujący się warunek aktualizuje jeden wpis; potwierdzone ustąpienie go zamyka, a późniejszy powrót rozpoczyna nowe wystąpienie. Sygnały nie uruchamiają wydatków ani pauzy. Projekt mieszkaniowy może zwiększyć znaną pojemność regionu; migracja nadal zależy również od atrakcyjności i wolnych miejsc. Szczegóły opisuje [kontrakt sygnałów regionalnych](../architecture/REGIONAL_PROBLEM_SIGNALS.md).

Wybierz **Zmiana ludności**, aby porównać otwarcie i zamknięcie ostatniego rozliczonego miesiąca. Strzałki ▲ i ▼ oznaczają wzrost i spadek, = oznacza zero, a kreska oznacza brak danych. Daty w legendzie obejmują faktyczne dni porównania. Na początku kampanii porównanie pojawi się po pierwszym zamknięciu miesiąca.

Na granicy miesiąca mieszkańcy mogą przenieść się do atrakcyjniejszego regionu z wolnymi mieszkaniami. Przeniesienie 100 osób pomiędzy regionami daje zmiany −100 i +100. Suma krajowa pozostaje taka sama. Historyczny pomiar GUS pozostaje punktem odniesienia. Powiatów nie dodajemy do sumy ich województwa. Brak danych nie oznacza zera.

Przez około 6 sekund po ukończeniu inwestycji mapa pokazuje wyróżniony obrys i efekt wybranego projektu: zmianę infrastruktury, bonusu zatrudnienia albo pojemności mieszkaniowej. W ustawieniu **Animacje** można wyłączyć płynne przejścia. Po wygaśnięciu otwórz **Dziennik**, wybierz raport i kliknij **Pokaż region**, aby ponownie zobaczyć jego efekt. Automatyczne wyróżnienie zostawia kamerę, wybór i zegar tam, gdzie były.

[Inwestycje](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/INFRASTRUCTURE_INVESTMENTS.md) · [Wzory i jednostki](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/REGIONAL_ECONOMY.md) · [Migracje](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/REGIONAL_MIGRATION.md)

---

[Start](Home.md) · [Kampania](Pierwsza-kampania.md) · [Symulacja](Symulacja.md) · [Wydania](Wydania.md) · [Rozwój](Rozwoj.md) · [Pomoc](Pomoc.md)
