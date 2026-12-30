# Dyplomacja

Zakres wspiera decyzje z [GDD, rozdział 03, §7](../GDD.md) o relacjach bilateralnych, kontrofertach i uzasadnionej akceptacji. Zgodnie z obserwacją po M2, interfejs pokazuje koszt, wynik odpowiedzi i zmianę relacji tak, by gracz mógł wyjaśnić skutek decyzji.

## Zakres

`DiplomacySystem` przechowuje relacje bilateralne, oferty i umowy jako stan domeny kampanii. `SimulationEngine` udostępnia odczyt i przyjmuje polecenia UI; panel nie zmienia stanu samodzielnie. Kraj gracza nie może wysłać oferty do siebie, a odpowiedź może złożyć wyłącznie adresat. Rozstrzygnięta oferta nie przyjmuje drugiej odpowiedzi.

Pierwszy typ umowy to pakt obronny. Umowa zapisuje obie strony, płatnika, koszt jednorazowy, czas trwania, termin wypowiedzenia, zobowiązania, daty wejścia w życie i wygaśnięcia oraz historię. Ten model przechowuje pola wyjścia potrzebne dalszemu rozwojowi M3; nie implementuje jeszcze wystąpienia z umowy ani procedury parlamentu.

## Relacje i decyzje

Relacja przechowuje osobno zaufanie, współpracę gospodarczą i bezpieczeństwo w skali 0–100 oraz datowaną historię powodów i zmian. Nowa para zaczyna od scenariuszowej wartości 50 w każdym wymiarze. Przyjęcie umowy podnosi te wartości odpowiednio o 5, 5 i 10 punktów, odrzucenie obniża zaufanie o 2, a wygaśnięcie obniża bezpieczeństwo o 2. Wartości są ograniczone do zakresu 0–100.

Odpowiedź AI jest deterministyczna i używa tych samych metod odpowiedzi co gracz: odrzuca propozycję przy zaufaniu poniżej 20 lub bezpieczeństwie poniżej 25, odrzuca koszt powyżej 1 mld PLN, a pierwszą ofertę przekraczającą 100 mln PLN, 365 dni albo 90 dni wypowiedzenia kontrowa do 100 mln PLN, 365 dni i 30 dni wypowiedzenia. Pozostałe warunki przyjmuje. UI pokazuje powód, warunki i skutki odpowiedzi.

Koszt pobiera się z budżetu przy wejściu w życie i zapisuje osobno w `diplomatic_expenses_pln` bieżącej oraz zamkniętej księgi finansowej. Odrzucenie i kontrpropozycja nie zmieniają salda. Przyjęcie weryfikuje budżet i uzgodnienie księgi przed zmianą stanu, a raporty miesięczne i roczne sumują koszt bez ponownego naliczania go przy odczycie.

## Mapa i interfejs

Aktywne umowy dostarczają posortowane ID państw sojuszu. Renderer tworzy dla nich osobny obrys państw na wspólnej geometrii granic. Obrys znika, kiedy umowa wygasa; stan UI nie jest źródłem sojuszu. Panel `Panele → Dyplomacja` pokazuje metryki, historię relacji, status ofert, uzasadnienia, warunki kontrpropozycji oraz aktywne i wygasłe umowy.

## Zapis i zgodność

`diplomacy_state` w `SimulationEngine.export_save_state()` zawiera wersję schematu, bieżącą datę, liczniki ID, relacje z historią, oferty i odpowiedzi oraz umowy. Odczyt waliduje całą paczkę przed zatwierdzeniem. Zapis przed odpowiedzią zachowuje oczekującą ofertę, a zapis po akceptacji przywraca umowę i obrys sojuszu. Starsze zapisy bez `diplomacy_state` otrzymują pusty stan; nie dopisuje się im relacji ani kosztów historycznych.

Po odczycie panel udostępnia rozstrzygnięcie oczekującej oferty wychodzącej przez AI odbiorcy. API rekomendacji i odpowiedzi AI odrzuca ofertę, której adresatem jest kraj gracza. Walidator wymaga, by zaakceptowana oferta i umowa miały te same strony, typ, koszt, okres, termin wypowiedzenia i zobowiązania, a płatnikiem był kraj gracza; niespójny stan zostaje odrzucony przed zatwierdzeniem.

Ledger finansowy v3 dodaje `diplomatic_expenses_pln`. Wpisy ledger v2 i starsze podsumowania są normalizowane do v3 z zerowym kosztem dyplomatycznym. Walidacja sprawdza, czy koszty umów zawartych w danym miesiącu odpowiadają kwocie w księdze.

## Weryfikacja

Regresje domenowe są w `tests/simulation/run_diplomacy_tests.gd`, testy panelu w `tests/ui/run_diplomacy_ui_tests.gd`, a obrys na mapie sprawdza `tests/map/run_map_render_tests.gd`. Testy obejmują kontrpropozycję, akceptację, odrzucenie, brak środków, ponowną odpowiedź, zapis i odczyt, wygaśnięcie oraz usunięcie znacznika.
