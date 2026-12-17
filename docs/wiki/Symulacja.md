# Gospodarka i ludność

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

Na granicy miesiąca mieszkańcy mogą przenieść się do atrakcyjniejszego regionu z wolnymi mieszkaniami. Przeniesienie 100 osób pomiędzy regionami daje zmiany −100 i +100. Suma krajowa pozostaje taka sama. Historyczny pomiar GUS pozostaje punktem odniesienia. Powiatów nie dodajemy do sumy ich województwa. Brak danych nie oznacza zera.

[Inwestycje](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/INFRASTRUCTURE_INVESTMENTS.md) · [Wzory i jednostki](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/REGIONAL_ECONOMY.md) · [Migracje](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/REGIONAL_MIGRATION.md)

---

[Start](Home.md) · [Kampania](Pierwsza-kampania.md) · [Symulacja](Symulacja.md) · [Wydania](Wydania.md) · [Rozwój](Rozwoj.md) · [Pomoc](Pomoc.md)
