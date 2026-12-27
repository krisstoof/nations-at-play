# Odbiór inwestycji regionalnych #106

## Kampanie A–D

Test `tests/simulation/run_investment_scenarios_106_tests.gd` tworzy cztery kopie tej samej kampanii 16 województw. Populacja startowa pochodzi z pliku GUS z datą 2024-12-31, kampania zaczyna się 2025-01-01. Wszystkie zlecenia używają skali SMALL. Pozostałe piętnaście województw nie dostaje inwestycji.

Źródło nie podaje pojemności mieszkaniowej, więc eksperyment jawnie używa kontrolowanego wariantu syntetycznego: początkowa pojemność Warmii jest równa jej populacji, czyli wolne miejsca wynoszą zero. Wariant ten jest identyczny w A, B, C i D. D rozpoczyna projekt mieszkaniowy dopiero po ukończeniu terenów inwestycyjnych.

| Kampania | Projekt i ukończenie | Populacja po ukończeniu | Efekt po ukończeniu | Stan po 12 wspólnych zamknięciach miesięcy |
|---|---|---:|---|---|
| A | Bez inwestycji | — | — | 1 348 819 mieszkańców; saldo migracji −9; 353 wolne miejsca; 606 968 modelowych pracujących; produkcja 121 393 600 zł/d; podatki 12 139 360 zł/d; koszt 0 zł |
| B | Transport SMALL, 2025-01-31 | 1 349 172 | Infrastruktura 25 → 27; modelowi pracujący bez zmiany; utrzymanie +2 000 zł/d | 1 349 038 mieszkańców; saldo migracji +135; 134 wolne miejsca; 607 067 pracujących; produkcja 122 627 534 zł/d; podatki 12 262 753 zł/d; koszt budowy i dodatkowego utrzymania 50 788 000 zł |
| C | Tereny inwestycyjne SMALL, 2025-01-31 | 1 349 172 | Bonus zatrudnienia 0 → 25 pb; pracujący 607 127 → 610 500 | 1 349 038 mieszkańców; saldo migracji +135; 134 wolne miejsca; 610 439 pracujących; produkcja 122 087 800 zł/d; podatki 12 208 780 zł/d; koszt 50 000 000 zł |
| D | Tereny SMALL, 2025-01-31; mieszkalnictwo SMALL, 2025-03-02 | 1 349 172 po pierwszym projekcie; 1 348 903 przy ukończeniu mieszkań | Bonus +25 pb; pojemność przy mieszkaniach 1 349 172 → 1 349 672, czyli +500 miejsc | 1 349 538 mieszkańców; saldo migracji +135; 134 wolne miejsca; 610 665 pracujących; produkcja 122 133 000 zł/d; podatki 12 213 300 zł/d; koszt 100 000 000 zł |

Wyniki odnoszą się do 12 wspólnych miesięcy od 2025-03-01 do 2026-02-28. Pełne miesięczne obserwacje dla każdej kopii obejmują populację, saldo migracji, wolne miejsca, modelowych pracujących, produkcję, podatki i koszt względem A w [surowym raporcie JSON](../../artifacts/pr-106-investment-dialog/investment-scenario-abcd.json).

Transport i tereny inwestycyjne zwiększają atrakcyjność o ten sam 1 punkt w tej konfiguracji, ale dają różne skutki: transport zwiększa infrastrukturę i koszt utrzymania, a teren zwiększa bonus zatrudnienia i liczbę modelowych pracujących. Dlatego podobne salda migracji B i C nie oznaczają równoważności projektów. D pokazuje dodatkowe 500 mieszkańców względem C po rozszerzeniu pojemności, bez zmiany infrastruktury.

## Dowody UI

Test HUD sprawdza widoczność pełnych kart, podsumowania i akcji dla typów oraz skal w 1600×900 i 1920×1080, a także w pięciu rozdzielczościach i trzech skalach UI. Test porównuje każdą z dziewięciu kombinacji typu i skali z wyceną domenową. Karty nie przycinają tekstu, a brak wartości pozostaje odróżniony od wartości zerowej.

Wyrenderowane zrzuty zapisano osobno dla obu rozdzielczości:

- [Kafelek Rozwój 1600×900](../../artifacts/pr-106-investment-dialog/development-tile-after-1600x900.png) · [1920×1080](../../artifacts/pr-106-investment-dialog/development-tile-after-1920x1080.png)
- [Okno inwestycji 1600×900](../../artifacts/pr-106-investment-dialog/investment-dialog-after-1600x900.png) · [1920×1080](../../artifacts/pr-106-investment-dialog/investment-dialog-after-1920x1080.png)
- [Tereny inwestycyjne, średnia skala, limit 50 pracujących](../../artifacts/pr-106-investment-dialog/investment-dialog-choice-after-1600x900.png) · [1920×1080](../../artifacts/pr-106-investment-dialog/investment-dialog-choice-after-1920x1080.png). To kontrolowana wycena HUD z populacją 1 000 000 i znaną pulą 50 dostępnych pracujących.
- [Wycena niedostępna](../../artifacts/pr-106-investment-dialog/investment-dialog-unavailable-after-1600x900.png) · [1920×1080](../../artifacts/pr-106-investment-dialog/investment-dialog-unavailable-after-1920x1080.png)
- [Aktywna inwestycja w oknie](../../artifacts/pr-106-investment-dialog/investment-dialog-active-after-1600x900.png) · [1920×1080](../../artifacts/pr-106-investment-dialog/investment-dialog-active-after-1920x1080.png)
- [Postęp na kafelku Rozwój](../../artifacts/pr-106-investment-dialog/development-active-after-1600x900.png) · [1920×1080](../../artifacts/pr-106-investment-dialog/development-active-after-1920x1080.png)

Poprzedni zrzut przed zmianą pozostaje dostępny jako [1600×900](../../artifacts/pr-106-investment-dialog/investment-dialog-1600x900.png).

## Zakres odbioru

- Zapis i odczyt aktywnych projektów trzech typów oraz identyczność wyniku z ciągłą kampanią obejmują testy domenowe projektów regionalnych.
- Przyspieszone ukończenia i raport historyczny pozostają pokryte testami HUD, dziennika i zapisu. Dziennik pozostaje źródłem historii.
- Wymagany pomiar wydajności dla 16 regionów i 32/48 projektów jest już udokumentowany w [odbiorze #112](PLAYABILITY_POLAND_112.md#zapis-regresja-28-i-windows); nie powielam kosztownego profilera #28.
- Testowe wyniki przejścia 30-minutowego z graczem nie zostały zebrane; grywalność po 30 minutach pozostaje niepotwierdzona.

## Diagnostyka poprzednich asercji zapisu

W wcześniejszych lokalnych pełnych przebiegach pojawiły się dwie asercje zachowania markera i oglądanego raportu w `run_save_game_integration_tests.gd`; trzecia była końcową asercją zbiorczą, bo te dwie nie przeszły. Plik testu nie różni się od `origin/main`. Pełna walidacja bazowej gałęzi PR #105 zakończyła się 46/46.

Diagnoza lokalnego przebiegu: nieudana walidacja działała równolegle z uruchomieniem HUD do zrzutów i pozostawioną instancją Godota z wcześniejszego testu. W logu były równocześnie błędy zapisu `user://` (`FILE_WRITE_FAILED`). Po zakończeniu renderowania i zatrzymaniu starej instancji izolowany test zapisu przeszedł 266/266, a pełny przebieg — gdzie HUD przeszedł bezpośrednio przed zapisem — zakończył się 47 PASS, 0 FAIL, 0 SKIP. Wzorzec wskazuje na lokalne współbieżne użycie Godota i ścieżki zapisu; nie ma trwałej regresji względem `main`. Nie zmieniałem ani nie osłabiałem asercji.

Pełna walidacja użyła Godot 4.8, zakończyła się `PASS 47 | FAIL 0 | SKIP 0`; bezpośredni przebieg HUD z generowaniem zrzutów zakończył się `2957 passed, 0 failed`. Podczas importu Godot wypisał znane komunikaty startowe Windows dotyczące magazynu certyfikatów i pustej tekstury RichTextLabel; runner rozpoznał je jako nieszkodliwy startup diagnostic i import zakończył się powodzeniem. Bezpośredni renderer zapisał PNG-y, ale nie mógł zapisać własnego logu, cache shaderów ani autosave do ograniczonego `user://`.
