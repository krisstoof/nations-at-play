# Przewodnik pierwszych decyzji · #183

## Zakres

Opcjonalne wprowadzenie nowej kampanii prowadzi przez istniejące odczyty kraju i regionu, sygnały, wycenę, decyzję o zleceniu, postęp i raport miesiąca. Przewodnik jest dostępny ponownie z **Panele → Pierwsze decyzje**. Nie steruje zegarem ani nie wykonuje decyzji gracza.

Integracja z wyceną #210 odczytuje aktualny snapshot z `InfrastructurePanel`; nie powiela obliczeń. Przycisk akcji przechodzi do istniejących ekranów. Wyniki automatycznej wyceny ani testów nie są dowodem, że gracz rozumie decyzję. Wymagane obserwacje zachowania gracza pozostają osobnym testem ręcznym powiązanym z #176 i #54.

Zakres odpowiada GDD §02 („Pierwsze 30 minut”), §03.10 (decyzje 3 i 7: opcjonalny przewodnik, rozdzielenie informacji od zatwierdzenia) oraz §07 T21 (czytelna decyzja i historia).

## Automatyczne dowody

| Kryterium | Wynik | Dowód |
| --- | --- | --- |
| Wprowadzenie można pominąć i otworzyć ponownie | PASS | `tests/ui/run_game_flow_tests.gd`: nowa kampania, jawne pominięcie, wejście do menu Panele i ponowne otwarcie. |
| Treść korzysta z danych stanu oraz rozróżnia braki | PASS | `tests/ui/run_decision_guide_tests.gd`: region, sygnał, wycena, środki, blokada, aktywne zlecenie, raport i „Brak danych”. |
| Przewodnik nie wykonuje wyboru ani nie zmienia czasu | PASS | Akcja porównania emituje wyłącznie żądanie istniejącego panelu; test nowej kampanii sprawdza niezmienioną pauzę i tempo. |
| Dostęp przez menu i bezkolizyjny Escape | PASS | `tests/ui/run_hud_navigation_tests.gd`: otwarcie z menu, zamknięcie Escape, kontrola pauzy, daty i środka mapy. |
| Układ 1600×900 i 1920×1080 przy skalach 0,8/1,0/1,2 | PASS | Ten sam test sprawdza, czy przewodnik mieści się pod TopBar i w obrębie widoku na wszystkich sześciu kombinacjach. |
| Wczytanie zapisu bez wymuszenia przewodnika | PASS | Wczytanie nie wywołuje `show_decision_guide_introduction()`; widoczność panelu nie jest zapisywana w stanie kampanii. |
| 10–15-minutowa obserwacja gracza / wariant A/B z #176 | SKIP | Nie przeprowadzono sesji z graczem. Nie przypisujemy jej wyniku automatyzacji. |

### Testy uruchomione podczas implementacji

```text
python tools/run_tests.py --suite tests/ui/run_decision_guide_tests.gd --suite tests/ui/run_hud_navigation_tests.gd --suite tests/ui/run_game_flow_tests.gd
PASS: 4/4 (import oraz trzy zestawy), 0 błędów testów

python tools/run_tests.py
PASS: 52, FAIL: 0, SKIP: 0
```

Godot podczas importu zgłaszał ostrzeżenia Windows dotyczące systemowego magazynu certyfikatów i brakującego obrazu w komunikacie rich text. Import zakończył się kodem 0; nie były to błędy testów przewodnika.

Test HUD może zapisać zrzuty przewodnika przy bazowej skali 1,0 poleceniem `godot --path . --script res://tests/ui/run_hud_navigation_tests.gd -- --capture-guide`; obrazy trafiają do `artifacts/pr-183-decision-guide/`. Dane mapy w tym teście są fixture syntetycznym i służą tylko do sprawdzenia układu.

Zrzuty po przeglądzie układu: [1600×900](../../artifacts/pr-183-decision-guide/guide-1600x900.png) i [1920×1080](../../artifacts/pr-183-decision-guide/guide-1920x1080.png). Oba pokazują krok startowy i bazową skalę 1,0; treść mapy/państwa pochodzi z syntetycznego fixture.

## Sesja ręczna do wykonania

1. Uruchom nową kampanię, przeczytaj wprowadzenie i pomiń je. Otwórz ponownie przewodnik z menu Panele.
2. Obejrzyj dane kraju i regionu, w tym jawne braki. Sprawdź sygnał i oceń samodzielnie, czy uzasadnia dalsze porównanie.
3. Porównaj regiony. Otwórz wycenę i sprawdź koszt, termin, efekt, podatki, wpływ do puli, utrzymanie, zmianę netto oraz blokadę, jeżeli występuje. Sam zdecyduj, czy zatwierdzić, odrzucić czy wrócić.
4. Jeżeli zlecenie jest aktywne, sprawdź typ, skalę i postęp w istniejącym panelu. Możesz użyć przewodnika, dziennika lub kontynuować bez przewodnika.
5. Otwórz pierwszy dostępny raport miesiąca i wybierz następny krok według własnej oceny. Zakończenie wcześniej jest dobrowolne; przewodnik nie wymaga czekania.

Przeprowadź sesję samodzielną, bez prowadzącego; jeśli to możliwe, porównaj ją z wariantem bez przewodnika zgodnie z #176. Zapisz, czy gracz potrafił wskazać: (a) stan regionu i brakujące dane, (b) znaczenie sygnału bez przypisywania mu niepotwierdzonej przyczyny, (c) koszt i przewidywane skutki wobec puli i ograniczeń, (d) własną decyzję o zatwierdzeniu lub odmowie oraz (e) wynik/postęp i kolejny krok. Nie prowadź gracza do konkretnego projektu i nie traktuj testów #210 jako obserwacji decyzji gracza.
