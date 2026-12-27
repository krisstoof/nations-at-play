# Nations at Play — specyfikacja MVP 0.1

Pierwszy grywalny prototyp to jednoosobowa strategia typu grand strategy w trybie swobodnym (sandbox). Gracz zarządza terytoriami administracyjnymi, ludnością, zasobami i instytucjami. Wydaje strategiczne polecenia, które instytucje realizują w czasie gry. Pierwszym sprawdzianem jest inwestycja, której efekt gracz widzi w statystykach wybranego województwa także po wczytaniu zapisu.

## Scenariusz i dane

| Parametr | Wartość dla MVP 0.1 |
| --- | --- |
| Platforma | PC z systemem Windows |
| Technologia | Istniejący projekt Godot 4, renderer GL Compatibility, statycznie typowany GDScript |
| Mapa | Polska, 16 województw (ADM1), widok administracyjny 2D z góry |
| Początek scenariusza | 2025-01-01 (proponowana data domyślna) |
| Stan ludności | 2024-12-31 (preferowana data odniesienia) |
| Krok symulacji | Jeden dzień gry |

Rzeczywista geografia Ziemi i podział administracyjny wyznaczają stan początkowy. Dalszy przebieg symulacji może odbiegać od historii. Preferowaną liczbę ludności na koniec roku przyjmujemy jako stan otwarcia kolejnego dnia, zachowując oryginalną datę pomiaru.

Daty są propozycjami. W zadaniach dotyczących danych trzeba potwierdzić dostępność zbiorów, datę obowiązywania granic, zgodność jednostek i identyfikatorów oraz licencje, atrybucję i prawa do redystrybucji. Dla każdej rzeczywistej statystyki demograficznej należy zachować źródło i datę odniesienia. Każdą rozbieżność trzeba opisać wraz ze sposobem uzgodnienia danych przed ich połączeniem. Parametry rozgrywki i dane testowe muszą być wyraźnie oznaczone.

## Pierwsza rozgrywka

1. Gracz rozpoczyna nową grę. Mapa pokazuje granice wszystkich 16 województw. Górny pasek pokazuje datę, dostępny budżet i sterowanie czasem.
2. Gracz przesuwa mapę myszą i zmienia skalę. Punkt pod kursorem pozostaje w miejscu podczas przybliżania i oddalania.
3. Kliknięcie województwa wyróżnia jego obszar i otwiera panel po prawej. Kliknięcie innego zastępuje poprzedni wybór.
4. Gracz sprawdza nazwę, ludność ze źródłem i datą odniesienia, dostępnych pracowników, infrastrukturę i aktywne zlecenia. Po lewej przełącza widok administracyjny na ludnościowy, który pokazuje liczbę mieszkańców każdego województwa. Oba widoki zachowują wybór regionu.
5. Gracz wybiera rozwój infrastruktury i sprawdza wymagany budżet, liczbę pracowników, czas trwania oraz spodziewaną poprawę.
6. Po zatwierdzeniu symulacja sprawdza zasoby i rezerwuje je razem. Panel pokazuje zlecenie i mniejszą liczbę dostępnych pracowników, a pasek pokazuje pomniejszony dostępny budżet.
7. Gracz uruchamia czas. Każdy dzień realizacji zwiększa widoczny postęp o jeden dzień.
8. Po wymaganej liczbie dni symulacja kończy zlecenie, zwalnia pracowników i podnosi wskaźnik infrastruktury w wybranym regionie. Panel pokazuje nową wartość i usuwa zlecenie z listy aktywnych.
9. Gracz zapisuje i wczytuje grę. Wczytanie przywraca datę, budżet, stan regionów, zlecenia, postęp i rezerwacje. Zapis w trakcie inwestycji pozwala ją kontynuować bez ponownego pobrania zasobów. Wczytanie po zakończeniu zachowuje efekt bez ponownego naliczenia.

## Model regionu

Poniższe pola tworzą logiczny opis regionu. Dane pochodzą z oddzielnych warstw połączonych stabilnymi identyfikatorami.

| Pole | Znaczenie |
| --- | --- |
| Identyfikator administracyjny | Stały klucz regionu używany przez mapę, zlecenia i zapisy |
| Nazwa | Nazwa jednostki administracyjnej |
| Identyfikator kraju | Kraj w źródłowej hierarchii administracyjnej |
| Poziom administracyjny | ADM1 dla województwa |
| Odwołanie do geometrii | Klucz do niezmiennych danych granic |
| Ludność ogółem | Nieujemna całkowita liczba mieszkańców |
| Dostępni pracownicy | Nieujemna całkowita liczba osób po odjęciu rezerwacji |
| Wskaźnik infrastruktury | Wartość w przedziale domkniętym 0–100 |
| Aktywne zlecenia | Identyfikatory oczekujących i realizowanych zleceń regionu |

Ludność i pracowników reprezentują zagregowane liczby osób. Przydział do inwestycji zmienia dostępność pracowników, bez zmiany liczby mieszkańców.

## Zlecenie rozwoju infrastruktury

| Pole | Znaczenie |
| --- | --- |
| Identyfikator zlecenia | Unikalny i trwały także po wczytaniu |
| Identyfikator celu | Stabilny identyfikator województwa |
| Przydzieleni pracownicy | Całkowita liczba osób zarezerwowanych dla zlecenia |
| Koszt | Kwota w jednostkach budżetu gry |
| Czas trwania | Wymagana dodatnia liczba pełnych dni |
| Dni realizacji | Początkowo zero, najwyżej tyle, ile wynosi czas trwania |
| Poprawa infrastruktury | Przyrost wskaźnika w punktach |
| Status | Etap realizacji według poniższego cyklu |

Proponowany cykl zlecenia obejmuje cztery statusy.

- **Pending** — zlecenie przyjęte, środki i pracownicy zarezerwowani.
- **In progress** — trwa realizacja, rezerwacje pozostają w mocy.
- **Completed** — w dniu osiągnięcia wymaganego czasu koszt zostaje rozliczony z rezerwacji, pracownicy wracają do dostępnej puli, a efekt zostaje naliczony dokładnie raz.
- **Cancelled** — realizacja przerwana, dalszy postęp ustaje. Warunki anulowania i rozliczenia zasobów pozostają do ustalenia.

Budżet dostępny po rezerwacji musi pozostać nieujemny. Przydział nie może przekroczyć dostępnej siły roboczej regionu. Kolejne zlecenia nie mogą ponownie wykorzystać zarezerwowanych osób ani środków. Jeśli brakuje choć jednego zasobu, polecenie zostaje odrzucone bez zmiany stanu, a gracz widzi przyczynę.

Wskaźnik infrastruktury musi pozostać w zakresie 0–100 po każdej zmianie. Konkretne koszty, czasy, zasady anulowania, obsługę limitu i wzory bilansujące określi zadanie implementacyjne.

## Czas i powtarzalność

Pauza zatrzymuje datę i postęp. Nowa kampania startuje na pauzie na poziomie 1. Cztery poziomy zegara wykonują 0,25, 0,5, 1 lub 3 dni na sekundę; HUD pokazuje poziom, a tooltip dokładne tempo. Każdy krok przesuwa datę o jeden dzień i aktualizuje zlecenia w ustalonej kolejności. Przyspieszenie nie pomija dni.

Przy jednakowym stanie początkowym, tych samych poleceniach w tych samych krokach i tej samej liczbie kroków reguły deterministyczne muszą dać identyczny wynik niezależnie od liczby klatek na sekundę i wybranej prędkości.

## Podział odpowiedzialności

| Warstwa | Odpowiedzialność |
| --- | --- |
| Prezentacja | Rysuje mapę i panele, odczytuje stan i przekazuje intencje gracza. Nie przechowuje nadrzędnego stanu symulacji. |
| Aplikacja | Obsługuje nową grę, przekazuje jawne polecenia, steruje wykonywaniem kroków oraz inicjuje zapis i odczyt. |
| Domena | Definiuje regiony, zasoby, zlecenia i reguły poprawności. Używa stabilnych identyfikatorów zamiast odwołań do węzłów sceny. |
| Symulacja | Wykonuje polecenia i dzienne aktualizacje według reguł opartych na danych. Może działać bez mapy, interfejsu i drzewa scen. |
| Dane geograficzne | Udostępniają niezmienną geometrię źródłową, metadane oraz oddzielną hierarchię administracyjną. |
| Zapis i odczyt | Utrwala i odtwarza stan rozgrywki oraz powiązania z danymi źródłowymi przez identyfikatory. |

Własność i kontrolę polityczną przechowujemy oddzielnie od geometrii, hierarchii i zmiennych statystyk symulacji. Zmiana kontroli nie modyfikuje granic źródłowych. Domena pozostaje niezależna od interfejsu i drzewa scen. Liczba województw i poziom ADM1 wynikają ze scenariusza, dzięki czemu dodanie krajów i poziomów administracyjnych nie wymaga przebudowy modelu symulacji.

## Poza MVP 0.1

- Pełna mapa świata, rozgrywka na poziomie powiatów i gmin, wybór wielu regionów oraz wyznaczanie dowolnych obszarów wielokątem lub odręcznie.
- Tryb wieloosobowy, autonomiczna AI państw i symulacja pojedynczych ludzi jako agentów lub obiektów sceny.
- Walka taktyczna, zaawansowana symulacja wojskowa, partie polityczne, wybory i dyplomacja międzynarodowa.
- Złożony handel światowy, szczegółowy teren 3D, pojedyncze budynki i pojazdy.

[Roadmapa](ROADMAP.md) obejmuje szerszy plan rozwoju. MVP 0.1 wykorzystuje fundamenty M0, mapę M1 i pierwszą pętlę M2. Migracje, szersze zależności gospodarcze i osobny krok miesięczny nie są wymagane do sprawdzenia tej pętli.
