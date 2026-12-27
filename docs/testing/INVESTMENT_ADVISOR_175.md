# Doradca inwestycyjny · #175

## Zakres

Doradca porównuje dostępność i przewidywane skutki jednego typu oraz jednej skali we wszystkich widocznych województwach. Używa istniejącej wyceny silnika i modelu migracji. Zmiana dotyczy pochodnego stanu interfejsu. Nie zmienia katalogu efektów, kosztów, czasu, utrzymania ani mechaniki gospodarczej.

Panel ma osobny kafel najlepszej rekomendacji. Zwięzła lista pokazuje województwo, ludność, infrastrukturę, wynik wybranego celu oraz koszt i czas. Rozwijane szczegóły pokazują efekt, przyczynę, koszt, termin, produkcję, podatki, wpływ do puli inwestycyjnej, utrzymanie i zmianę netto. Skale są podpisane jako Mała, Średnia i Duża.

Tereny inwestycyjne opierają prognozę produkcji na dostępnym limicie siły roboczej. Mieszkalnictwo dodaje pojemność do istniejącego modelu migracji. Pojemność nie jest prognozą migrantów. Brak bezpośredniego związku typu z celem jest wyjaśniany w wierszu. Panel nie podstawia innego typu.

## Przejście do działania

Przycisk „Inwestuj” otwiera istniejące okno „Rozwój” z tym samym województwem, typem i skalą. Formularz wykonuje ponowną wycenę i sprawdza dostępność. Ostateczne zatwierdzenie pozostaje po stronie gracza. Przy niedostępnym projekcie formularz pokazuje przyczynę i nie wybiera zamiennika.

## Weryfikacja

Automatyczna regresja: `tests/ui/run_region_comparison_tests.gd`.

Test obejmuje każdy z dziewięciu typów i skal, stabilność rekomendacji, remis, brak środków, aktywne zlecenie, pełne mieszkania, dostępność siły roboczej, brak danych oraz zmianę typu i skali przy przejściu do istniejącego formularza. Sprawdza brak automatycznego wydania środków, odświeżanie po dacie, budżecie, anulowaniu, zamknięciu miesiąca i odczycie zapisu, a także przewijanie i układ.

## Zrzuty ekranu

- [1600 × 900](../../artifacts/pr-175-investment-advisor/1600x900.png)
- [1920 × 1080](../../artifacts/pr-175-investment-advisor/1920x1080.png)

Zrzuty pochodzą z renderowania Godota istniejącego panelu w rzeczywistym oknie gry, z wygenerowanymi danymi scenariusza. Test routingu uruchamia istniejący formularz i wycenę silnika.

## Odbiór z graczem

Test techniczny potwierdza tekst, wybór i zachowanie formularza. Nie zastępuje obserwacji gracza dotyczącej wyboru i powodu, zauważenia utrzymania, wskazania kompromisu ani kolejnej decyzji. Te obserwacje wymagają osobnej sesji odbiorowej.
