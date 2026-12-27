# Doradca inwestycyjny · #175

## Zakres

Domyślny tryb automatyczny wycenia wszystkie trzy typy i trzy skale osobno w każdym województwie. Tryb ręczny zachowuje dotychczasowe porównanie wspólnego celu, typu i skali. Doradca korzysta z istniejących danych symulacji, regionalnych sygnałów #110, wycen silnika oraz modelu migracji. Zmiany są pochodnym stanem interfejsu. Nie zmieniają katalogu efektów, kosztów, czasu, utrzymania ani balansu gospodarki.

## Jawne reguły automatyczne

1. **Pilny · mieszkalnictwo.** Bieżące dane regionu wystarczą bez zamkniętego miesiąca: wolna pojemność wynosi `0` osób lub mniej, a atrakcyjność regionu jest co najmniej o `1` pkt wyższa niż w innym regionie o znanej atrakcyjności. Projekt musi zwiększyć pojemność i zostawić dodatnie wolne miejsca. Wśród dostępnych kompletnych wycen pierwszeństwo ma nieujemna dzienna zmiana netto, następnie niższy koszt, krótszy czas i mniejsze utrzymanie. Miejsca są pojemnością, nie liczbą migrantów.
2. **Wysoki · transport.** Bieżąca infrastruktura regionu leży co najmniej `10 pkt` poniżej średniej co najmniej dwóch regionów ze znaną infrastrukturą. Minimalna poprawa projektu wynosi `max(2 pkt, ceil(10% zmierzonej luki))`. Wybór preferuje nieujemną zmianę netto, niższy koszt, krótszy czas, mniejsze utrzymanie i większą poprawę. Diagnoza działa także pierwszego dnia kampanii.
3. **Obserwacja · ujemne saldo migracji.** Sygnał jest świeży tylko wtedy, gdy raport najnowszego zamkniętego miesiąca jest kompletny, jego data końcowa zgadza się z `evaluation_date` i `period_end_date` sygnału, bieżąca data nie poprzedza tego raportu, a rekord nadal jest potwierdzony i nierozwiązany. Sam sygnał nie dowodzi przyczyny. Projekt kwalifikuje się tylko wtedy, gdy istniejący model przewiduje co najmniej o jeden więcej zgodny region źródłowy po projekcie oraz pozostaje wolna pojemność. Odrzucane są warianty dające mniej niż `75%` najlepszego przewidywanego wzrostu liczby źródeł. Wynik pokazuje potencjał modelu, nigdy liczbę migrantów. Po rozwiązaniu potrzeby sygnał przestaje kwalifikować się do rekomendacji.
4. **Możliwość · tereny inwestycyjne.** Kompletna wycena musi pokazać wzrost modelowych pracujących o co najmniej 0,5% znanej dostępnej siły roboczej, wzrost produkcji i nieujemną dzienną zmianę netto. Doradca nie szacuje bezrobocia.

Hierarchia potrzeb jest jawna i nie łączy punktów, osób oraz PLN w nieczytelny wynik. Po odrzuceniu wariantów niespełniających progu skutku doradca preferuje nieujemną dzienną zmianę netto, niższy koszt, krótszy czas, mniejsze utrzymanie i większą zmierzoną poprawę. Remis rozstrzyga kolejność typów Transport, Tereny inwestycyjne, Mieszkalnictwo, następnie skala Mała, Średnia, Duża, a region po stabilnym ID. Bez potwierdzonej potrzeby lub dodatniego skutku modelowego nie ma rekomendacji. Sygnał krajowy o niepokrytym utrzymaniu nie jest przypisywany regionowi.

Wynik diagnostyczny regionu rozróżnia `confirmed_problem`, `opportunity`, `missing_data` i `no_need`. Brak znanej siły roboczej oznacza brak danych o możliwości terenów inwestycyjnych; nie potwierdza ani nie wyklucza bezrobocia. Modelowy efekt zatrudnienia jest podpisany jako modelowy. Sygnał migracyjny może uzasadnić typ projektu przez przewidywaną zmianę liczby zgodnych regionów źródłowych bez twierdzenia, że zna rzeczywistą liczbę wolnych pracowników.

Gdy potrzeba jest potwierdzona, lecz wycena wskazuje niedostępność, wiersz zachowuje ten sam typ i skalę oraz pokazuje przyczynę, np. brak środków, aktywny projekt lub limit. Przycisk „Sprawdź” przekazuje dokładnie ten wybór do istniejącego okna. Nie podstawia zamiennika. Dostępny projekt po kliknięciu jest ponownie wyceniany; gracz sam zatwierdza wydatek.

## Pokrycie testami

`tests/ui/run_region_comparison_tests.gd` sprawdza:

- 9 wycen osobno dla każdego z 16 regionów oraz zachowanie trybu ręcznego;
- wybór mieszkalnictwa przy zerowej wolnej pojemności, średniej i dużej skali transportu dla różnych progów luki, materialnego progu terenów inwestycyjnych oraz skali zachowującej co najmniej 75% najlepszego potencjału migracyjnego;
- poprawę modelowego potencjału migracyjnego i wyraźne rozróżnienie jej od liczby migrantów oraz przyczynowości;
- brak środków, aktywne zlecenie, niekompletne dane i brak domysłu o zatrudnieniu;
- niezależną od miesiąca diagnozę infrastruktury i mieszkań, pierwszy dzień kampanii, wygaszenie starego sygnału po ustąpieniu warunku i odświeżenie typu/skali;
- cache wycen i prognoz, brak przeliczenia wariantów po samej zmianie dnia w tym samym miesiącu oraz ponowne wyceny tylko po przekroczeniu progów dostępności budżetowej;
- ponowne otwarcie po kilku dniach aktualizuje terminy wszystkich wycen z cache, bez liczenia od nowa 144 wariantów ani prognoz migracyjnych;
- prawdziwy polski scenariusz, pierwszy dzień, zamknięcia miesięcy, ukończenie rzeczywistego projektu i działanie zegara przy najwyższej prędkości;
- utrzymanie otwartych szczegółów po aktualizacji tabeli;
- przekazanie regionu, typu i skali z automatycznego wiersza do istniejącego przepływu inwestycji oraz ponowną wycenę w oknie;
- brak wydatku przed zatwierdzeniem przez gracza, układ przy 1600×900 i 1920×1080 oraz rozwijane prognozy.

## Zrzuty ekranu

- [1600 × 900](../../artifacts/pr-175-investment-advisor/1600x900.png)
- [1920 × 1080](../../artifacts/pr-175-investment-advisor/1920x1080.png)

Pliki są bezpośrednimi zrzutami renderowania Godota przy lokalnych danych polskiego scenariusza i końcowym stanie testu po zamknięciach miesięcy. Rekomendacje terenów inwestycyjnych wynikają z rzeczywistego raportu migracji i prognozy silnika. Zrzut 1600 × 900 pokazuje dodatkowo rzeczywistą wycenę mieszkalnictwa dla regionu, którego pojemność wizualny test ustawia równo z jego bieżącą ludnością; nie zmienia to produkcyjnych danych ani plików kampanii. W zrzutach nie ma fikcyjnych danych o bezrobociu. Pierwszy dzień pozostaje osobno zweryfikowany bez wymogu raportu miesięcznego.

## Odbiór z graczem

Automatyzacja potwierdza tekst, wybór, odświeżanie i routing. Nie zastępuje obserwacji gracza dotyczącej zrozumienia priorytetu, utrzymania, kompromisów i kolejnej decyzji. Odbiór z graczem pozostaje do wykonania.
