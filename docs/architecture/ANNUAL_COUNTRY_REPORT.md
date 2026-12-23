# Roczny raport państwa

Raport jest migawką ostatniego zamkniętego roku kalendarzowego. Powstaje podczas przejścia z 31 grudnia na 1 stycznia i czyta istniejące raporty miesięczne oraz księgi finansowe. Nie odtwarza roku z ostatniego miesiąca ani z historii zdarzeń.

## Okres i księga

Akumulator bieżącego roku sumuje tylko faktycznie zamknięte miesiące. Zachowuje liczbę rozliczonych dni i miesięcy, łączną produkcję modelową, podatki, wpływ przydzielony do budżetu, zwroty, wydatki budowlane i utrzymanie należne, zapłacone oraz niezaspokojone. Uzgodnienie wynika z księgi:

`saldo otwarcia + wpływ budżetowy + zwroty − wydatki budowlane − zapłacone utrzymanie = saldo zamknięcia`

Podatki modelowe są osobną miarą i nie są ponownie dodawane do wpływu budżetowego. Zwroty z anulowanych inwestycji pochodzą z miesięcznych ksiąg. Niezaspokojone utrzymanie nie staje się długiem.

Pierwszy rok kampanii ma zakres od daty rozpoczęcia i jest oznaczony jako niepełny, jeśli zaczyna się po 1 stycznia. Stan otwarcia jest migawką kampanii w tej dacie. Zapis bez `annual_report_state` rozpoczyna niepełny okres bez wcześniejszych miesięcy i nieznanej migawki początkowej; raport nie pokazuje wówczas zmian wymagających porównania z brakującym stanem.

## Migawki regionów

Migawka początkowa zapisuje ludność, infrastrukturę i dzienną produkcję modelową na mieszkańca. Migawka końcowa powstaje po rozliczeniu grudnia. Produkcja na mieszkańca jest liczona z tego samego modelu regionalnego i zaokrąglana do 0,001 PLN na osobę dziennie. Raport pokazuje największą i najmniejszą zmianę infrastruktury w punktach oraz największą i najmniejszą zmianę produkcji modelowej na mieszkańca z jednostką.

Roczne saldo migracji regionu jest sumą sald ze wszystkich rozliczonych miesięcy. Suma znanych regionalnych sald zachowuje saldo kraju. Nieznana ludność, produkcja albo migracja pozostaje `null`; znane zero pozostaje zerem. Raport nie przypisuje obserwowanej zmiany skutkom gracza. Ukończone projekty są osobną, krótką listą odniesień do istniejących raportów inwestycji.

Migawka programu przechowuje stan na koniec 31 grudnia: ID, rodzaj, bazę, cel, jednostkę, aktualną wartość, postęp, status i datę wyniku. Jest kopiowana przy zamknięciu roku, więc anulowanie programu lub rozpoczęcie następnego nie zmienia wcześniejszego raportu.

## Dostęp i zapis

Raport roczny można otworzyć w panelu raportu państwa z istniejącego przycisku w Dzienniku. Przełącznik miesięczny/roczny nie zmienia kamery ani pauzy. Panel pozostaje dostępny po wygaśnięciu powiadomień.

Zapis kampanii przechowuje jeden akumulator i jeden ostatni raport. Akumulator przechodzi przez zapis w środku roku; po odczycie dalsze sumy są takie same jak w nieprzerwanej kampanii. Na granicy 31 grudnia / 1 stycznia zapis zawiera zamknięty raport i pusty akumulator nowego roku. Szczegóły formatu opisuje [SAVE_GAME.md](SAVE_GAME.md).

## Weryfikacja

- `tests/simulation/run_annual_country_report_tests.gd` sprawdza sumy miesięczne, niepełny rok, księgę budżetu, migracje, brak danych wobec zera, odczyt w środku roku i przy zmianie roku oraz niezmienność migawki programu.
- `tests/ui/run_monthly_country_report_ui_tests.gd` sprawdza dostęp rocznego raportu z Dziennika, powrót do miesięcznego widoku, pracę bez wymuszonej pauzy i granice panelu w 1600×900 oraz 1920×1080.
- Test zapisu kampanii sprawdza zgodność formatu i odczyt stanu silnika. Testy są uruchamiane przez `python tools/run_tests.py`.
