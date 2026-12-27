# Doradca inwestycyjny · #175

## Zakres

Domyślny tryb automatyczny wycenia wszystkie trzy typy i trzy skale osobno w każdym województwie. Tryb ręczny zachowuje dotychczasowe porównanie wspólnego celu, typu i skali. Doradca korzysta z istniejących danych symulacji, regionalnych sygnałów #110, wycen silnika oraz modelu migracji. Zmiany są pochodnym stanem interfejsu. Nie zmieniają katalogu efektów, kosztów, czasu, utrzymania ani balansu gospodarki.

## Jawne reguły automatyczne

1. **Pilny · mieszkalnictwo.** Działa tylko dla potwierdzonego sygnału `blocked_housing_capacity` o zakresie regionu. Projekt musi dodać miejsca i pozostawić dodatnią wolną pojemność. Wśród dostępnych i kompletnych wycen wybierana jest najtańsza, najkrótsza; najpierw preferowany jest wariant z nieujemną dzienną zmianą netto. Miejsca są pojemnością, nie liczbą migrantów.
2. **Wysoki · transport.** Działa tylko dla potwierdzonego regionalnego `infrastructure_gap`. Minimalna poprawa wynosi `max(2 pkt, ceil(10% zmierzonej luki))`. Wybór preferuje nieujemną zmianę netto, niższy koszt, krótszy czas, mniejsze utrzymanie i większą poprawę.
3. **Obserwacja · ujemne saldo migracji.** Sygnał sam nie dowodzi przyczyny. Projekt kwalifikuje się tylko wtedy, gdy istniejący model dla bieżącego miesiąca przewiduje co najmniej o jeden więcej zgodny region źródłowy po projekcie oraz pozostaje wolna pojemność. Odrzucane są warianty dające mniej niż 75% najlepszego przewidywanego wzrostu liczby źródeł; pozostałe są porównywane według środków netto, kosztu, czasu i utrzymania. Dzięki temu mała skala odpada, gdy jej modelowany efekt jest wyraźnie niższy, a większy projekt nie jest wybierany bez dodatkowego skutku. Wynik pokazuje liczbę źródeł jako potencjał modelu, nigdy liczbę migrantów.
4. **Możliwość · tereny inwestycyjne.** Kompletna wycena musi pokazać wzrost modelowych pracujących o co najmniej 0,5% znanej dostępnej siły roboczej, wzrost produkcji i nieujemną dzienną zmianę netto. Doradca nie szacuje bezrobocia.

Hierarchia potrzeb jest jawna i nie łączy punktów, osób oraz PLN w nieczytelny wynik. Po odrzuceniu wariantów niespełniających progu skutku doradca preferuje nieujemną dzienną zmianę netto, niższy koszt, krótszy czas, mniejsze utrzymanie i większą zmierzoną poprawę. Remis rozstrzyga kolejność typów Transport, Tereny inwestycyjne, Mieszkalnictwo, następnie skala Mała, Średnia, Duża, a region po stabilnym ID. Bez potwierdzonej potrzeby lub dodatniego skutku modelowego nie ma rekomendacji. Sygnał krajowy o niepokrytym utrzymaniu nie jest przypisywany regionowi.

Gdy potrzeba jest potwierdzona, lecz wycena wskazuje niedostępność, wiersz zachowuje ten sam typ i skalę oraz pokazuje przyczynę, np. brak środków, aktywny projekt lub limit. Przycisk „Sprawdź” przekazuje dokładnie ten wybór do istniejącego okna. Nie podstawia zamiennika. Dostępny projekt po kliknięciu jest ponownie wyceniany; gracz sam zatwierdza wydatek.

## Pokrycie testami

`tests/ui/run_region_comparison_tests.gd` sprawdza:

- 9 wycen osobno dla każdego z 16 regionów oraz zachowanie trybu ręcznego;
- wybór mieszkalnictwa przy zerowej wolnej pojemności, średniej i dużej skali transportu dla różnych progów luki, materialnego progu terenów inwestycyjnych oraz skali zachowującej co najmniej 75% najlepszego potencjału migracyjnego;
- poprawę modelowego potencjału migracyjnego i wyraźne rozróżnienie jej od liczby migrantów oraz przyczynowości;
- brak środków, aktywne zlecenie, niekompletne dane i brak domysłu o zatrudnieniu;
- odświeżenie typu i skali po zmianie sygnałów;
- przekazanie regionu, typu i skali z automatycznego wiersza do istniejącego przepływu inwestycji oraz ponowną wycenę w oknie;
- brak wydatku przed zatwierdzeniem przez gracza, układ przy 1600×900 i 1920×1080 oraz rozwijane prognozy.

## Zrzuty ekranu

- [1600 × 900](../../artifacts/pr-175-investment-advisor/1600x900.png)
- [1920 × 1080](../../artifacts/pr-175-investment-advisor/1920x1080.png)

Pliki są bezpośrednimi zrzutami renderowania Godota w oknie z lokalnym scenariuszem startowym. W tym stanie nie ma zamkniętego miesiąca ani kompletnych danych o dostępnej sile roboczej, więc automatyczny tryb nie proponuje inwestycji na podstawie domysłów. Testy kontrolowane osobno sprawdzają różne potrzeby i typy rekomendacji.

## Odbiór z graczem

Automatyzacja potwierdza tekst, wybór, odświeżanie i routing. Nie zastępuje obserwacji gracza dotyczącej zrozumienia priorytetu, utrzymania, kompromisów i kolejnej decyzji. Odbiór z graczem pozostaje do wykonania.
