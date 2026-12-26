# Odbiór grywalności Polski · #112

Data pomiaru: 2026-12-26. Silnik: Godot 4.8.stable.steam.6b1d9928d. Baza gałęzi: `8ce3b41bee2fa10862fc7a187c12ceeeea60617c`.

## Wynik

Automatyczne kryteria symulacji, finansów, raportów, zapisów i regresji 32/48 projektów przeszły. Ankieta właściciela odnotowuje sesję 15–29 minut, grywalność 3/10 i brak chęci rozpoczęcia kolejnej kampanii. Sesja nie osiągnęła progu 30 minut, więc to kryterium nie przeszło. Odpowiedzi ankiety nie zawierają pomiaru części obserwacji wymaganych dla decyzji gracza; luki są wypisane niżej.

Issue #112 był zamknięty w GitHub przed tym pomiarem, choć plan wydania #52 nadal wymienia odbiór jako pracę do wykonania. Raport nie zmienia statusu issue; rozbieżność należy uzgodnić przy ręcznym odbiorze.

## Warunki i dane

- Scenariusz Polski, 16 województw, populacja bazowa `37 489 087` osób z plików `PL_ADM1_REGISTRY.csv` i `PL_ADM1_POPULATION_2024.csv` (stan na 2024-12-31).
- Data startu `2025-01-01`, infrastruktura początkowa 25 w każdym regionie, krajowa pula inwestycji `5 000 000 000 PLN`.
- Jednostki pieniężne: całkowite PLN. Nie ma kredytu. Koszt budowy pobierany jest przy przyjęciu zlecenia. Wpływ nowej infrastruktury zaczyna się dzień po ukończeniu. Utrzymanie sprawdzane jest codziennie.
- Dane i parametry pochodzą z bieżącej konfiguracji symulacji; populacja stałych porównań nie zmienia się. Test nie wyznacza progów akceptowalnej zabawy ani nie zastępuje opinii gracza.

Test źródłowy: `tests/simulation/run_playability_acceptance_112_tests.gd`. Odtwarzalne zestawienie liczb: `artifacts/pr-112-playability/baseline.json`.

## Referencja ekonomiczna

Pula inwestycji w Polsce przy indeksie 25 otrzymuje `3 374 009 PLN/dzień`; bazowe utrzymanie wynosi zero. Przy stałej populacji porównanie 25 → 35 daje:

| Województwo | Mieszkańcy | Produkcja dzienna 25 → 35 | Wpłata do puli 25 → 35 | Utrzymanie przy 35 | Zmiana netto dziennie |
|---|---:|---:|---:|---:|---:|
| warmińsko-mazurskie | 1 349 172 | 121 425 400 → 127 496 670 PLN | 121 425 → 127 496 PLN | 10 000 PLN | −3 929 PLN |
| mazowieckie | 5 508 322 | 495 748 800 → 520 536 240 PLN | 495 748 → 520 536 PLN | 10 000 PLN | +14 788 PLN |

Różnica netto to wzrost wpłaty do puli pomniejszony o dodatkowe utrzymanie. Wynik pokazuje, że ten sam przyrost infrastruktury nie ma identycznego wpływu w regionie o innej populacji.

## Drogi do przyrostu infrastruktury +10

Każda droga startuje od tych samych warunków i kończy po 180 dniach z indeksem 35 w regionie warmińsko-mazurskim.

| Kolejność | Budowy | Koszt budów | Pierwszy dzień skutku (dzień / data) | Przyrost produkcji / dzień | Przyrost wpływu do puli / dzień | Dochód puli w 180 dni | Zapłacone utrzymanie | Saldo końcowe |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| 5 × SMALL | 5 × 50 mln PLN | 250 mln PLN | 31 / 2025-01-31 | 1 214 254 PLN | 1 214 PLN | 607 877 944 PLN | 900 000 PLN | 5 356 977 944 PLN |
| 2 × MEDIUM | 2 × 200 mln PLN | 400 mln PLN | 91 / 2025-04-01 | 3 076 100 PLN | 3 076 PLN | 607 599 718 PLN | 450 000 PLN | 5 207 149 718 PLN |
| 1 × LARGE | 1 × 500 mln PLN | 500 mln PLN | 181 / 2025-06-30 | 6 073 340 PLN | 6 074 PLN | 607 321 739 PLN | 0 PLN | 5 107 321 739 PLN |

Wszystkie drogi zakończyły zaplanowane budowy do dnia 180. Daty ukończeń to odpowiednio: SMALL — 31 stycznia, 2 marca, 1 kwietnia, 1 maja i 31 maja 2025; MEDIUM — 1 kwietnia i 30 czerwca; LARGE — 30 czerwca. Pierwszy efekt zmierzono na rzeczywistym stanie silnika po zmianie infrastruktury, porównując gospodarkę z kontrfaktycznym wynikiem dla tych samych populacji i poprzedniego indeksu. Dzień 181 dla LARGE jest pierwszym dniem naliczenia po ukończeniu na końcu horyzontu; nie dodano dnia 181 do dochodu ani salda bazowego. Każda trasa spełniła równanie salda, nie miała nieopłaconego utrzymania i dała ten sam końcowy indeks. W tym horyzoncie seria SMALL wcześniej podnosi produkcję, ale też wcześniej uruchamia utrzymanie.

## Niezależny audyt ukończeń i identyfikatorów

Licznik ukończeń nie pochodzi z liczby raportów. Test zapisuje identyfikatory przyjętych zleceń, a ukończenie nalicza, gdy identyfikator aktywnej inwestycji znika po kroku symulacji. Osobno sprawdza unikalność ID rozpoczętych, ukończonych i raportowanych zleceń, zgodność zbioru ukończonych ID ze zbiorem raportów oraz równanie `rozpoczęte = ukończone + aktywne`. Każdy raport musi mieć niepuste, unikalne ID.

W próbach 24-miesięcznych wyniki niezależnego audytu to: A `0 / 0 / 0`, B `25 / 24 / 1`, C `149 / 147 / 2` (rozpoczęte / ukończone / aktywne). Liczby raportów wynoszą odpowiednio `0`, `24`, `147`; wszystkie ID są unikalne i raporty odpowiadają niezależnie wykrytym ukończeniom. Dane kontrolne i pola audytu są w [baseline.json](../../artifacts/pr-112-playability/baseline.json).

Baseline zachowuje wszystkie wcześniejsze pola i wartości dla późniejszego eksperymentu [#174](https://github.com/krisstoof/nations-at-play/issues/174). Nowe pola identyfikatorów i faktycznego dnia efektu są dopisane; pomiar nie zmienia domyślnych parametrów.

## Program przez sześć miesięcy bez decyzji

Uruchomiono cel sześciu kolejnych miesięcy z nieujemną zmianą netto, nie przyjęto żadnych inwestycji. Cel osiągnął `SUCCEEDED` po zamknięciu czerwca; sukces stał się widoczny `2025-07-01`.

| Zamknięcie miesiąca | Zmiana netto puli |
|---|---:|
| 2025-01-31 | 104 594 279 PLN |
| 2025-02-28 | 94 472 308 PLN |
| 2025-03-31 | 104 594 279 PLN |
| 2025-04-30 | 101 220 300 PLN |
| 2025-05-31 | 104 594 341 PLN |
| 2025-06-30 | 101 220 240 PLN |

Saldo po sześciu miesiącach wyniosło `5 610 695 747 PLN`. Sprawdzono zamknięcie każdego miesiąca, brak kosztów budowy i warunek celu.

## Porównanie A/B/C przez 24 miesiące

Każda strategia startuje z pulą `5 mld PLN`, symuluje 730 dni i zamyka 24 miesiące. Wszystkie korzystają z tych samych wpływów, populacji i utrzymania, bez długu. A nie buduje. B przyjmuje zlecenia SMALL wyłącznie w warmińsko-mazurskim. C wybiera regiony o najniższym indeksie (remisy rozstrzyga identyfikator regionu) i buduje SMALL, dopóki dostępna pula pozwala przyjąć kolejne zlecenie. W regionie może trwać najwyżej jedno zlecenie.

| Strategia | Rozpoczęte / ukończone / aktywne | Koszt budów | Wpływy do puli | Zapłacone utrzymanie | Saldo końcowe | Indeks min–max | Szczyt aktywnych zleceń |
|---|---:|---:|---:|---:|---:|---:|---:|
| A · bez inwestycji | 0 / 0 / 0 | 0 PLN | 2 463 027 150 PLN | 0 PLN | 7 463 027 150 PLN | 25–25 | 0 |
| B · koncentracja w warmińsko-mazurskim | 25 / 24 / 1 | 1 250 000 000 PLN | 2 473 577 160 PLN | 17 040 000 PLN | 6 206 537 160 PLN | 25–73 | 1 |
| C · wyrównywanie najsłabszych | 149 / 147 / 2 | 7 450 000 000 PLN | 2 626 081 704 PLN | 154 534 000 PLN | 21 547 704 PLN | 43–45 | 16 |

Każda strategia zamknęła 24 miesiące, zachowała łączną populację `37 489 087`, miała nieujemne saldo i dokładnie jeden trwały raport na ukończoną budowę. Nie wystąpił nieopłacony koszt utrzymania ani powtórzony raport lub sygnał. A zostawia największe saldo, B koncentruje inwestycje w jednym regionie, a C daje najwęższy zakres infrastruktury, ale prawie wyczerpuje pulę. To porównanie strategii testowych, nie dowód, która jest najprzyjemniejsza lub najlepsza dla gracza.

## Zapis, regresja #28 i Windows

- Testy zapisów: `run_save_game_tests.gd` — 362 zaliczone, 0 niezaliczonych; `run_save_game_integration_tests.gd` — 266 zaliczonych, 0 niezaliczonych.
- Benchmark `benchmark_save_stall.gd`, trzy przebiegi, 16 regionów i 48 projektów: zapis po 32 ukończeniach odtworzył 16 aktywnych projektów i 32 raporty; kontynuacja nie powtórzyła raportu. Po 48 ukończeniach zapis/wczytanie zachowało datę, saldo i 48 raportów. Mediana zapisu checkpointu 32 projektów: `55,981 ms`; mediana wczytania po 48: `50,518 ms`; mediana zapisu po 48: `54,559 ms`.
- Test odbiorowy #112 wykonał `61 786` asercji bez błędu; test doradcy #162 przeszedł `151/151`. Pełny lokalny offline runner uruchomił scenę główną, wszystkie zestawy Godota, 48 testów runnera Python i 88 testów GIS: `PASS 44 | FAIL 1 | SKIP 0`. Jedyna porażka to headless import Windows (Godot zgłosił niedostępny systemowy magazyn certyfikatów i powiązane błędy RichTextLabel); poza importem scena i wszystkie zestawy przeszły. Runner zwrócił kod 1 z powodu tego błędu importu.
- Istniejący eksport konsolowy Windows uruchomiono poza edytorem w trybie headless na 120 klatek; proces zakończył się kodem 0 bez komunikatów błędu. SHA-256 `Nations at Play.console.exe`: `332EF1557C879F8A9A50025A9093132E66BEAA60C56DB463D53187B012FED6F0`. Plików eksportu nie przebudowywano ani nie dodano do zmian.

## Wyniki ankiety właściciela

| Obszar | Odpowiedź |
|---|---|
| Długość sesji | 15–29 minut; próg 30 minut nie został osiągnięty. |
| Zmiana grywalności względem M2.2 | Trochę lepsza; grywalność 3/10. |
| Istotne decyzje / kolejna kampania | Istotne decyzje czasami; kolejnej kampanii nie chciał rozpocząć („widziałem już wszystko”). |
| Doradca / skale inwestycji | Doradca trochę wpłynął na wybór województwa; skale wybierane przypadkowo. |
| Utrzymanie / migracja | Utrzymania gracz nie zauważył; zmiany ludności odebrał jako naturalne. |
| Program / sygnały / raport roczny | Program nie motywował; sygnały pokazywały problemy, ale brakowało działań; raport roczny nie pomógł ocenić decyzji. |
| Interfejs / stabilność | Dolny panel znacznie lepszy; HUD nadal przypomina aplikację administracyjną; płynność dobra, problemów technicznych nie zgłoszono. Ocena UI 6/10. |
| Oczekiwania wobec M3 | Samouczek lub podpowiedzi; więcej znaczących działań w pierwszych 10–15 minutach. Gracz zgłosił też zbyt szybki upływ kadencji przy maksymalnym tempie. |

## Pięć obserwacji decyzji

| Obserwacja | Wynik / luka |
|---|---|
| Prognoza kosztu i czasu | Ankieta mówi, że skale inwestycji były wybierane przypadkowo; nie odnotowuje odczytu konkretnej prognozy kosztu ani terminu. |
| Widoczny postęp | Brak odpowiedzi o zauważeniu postępu pojedynczego projektu. |
| Ukończenie lub niepowodzenie | Brak obserwacji konkretnego ukończenia projektu albo komunikatu wyniku. |
| Przed/po z jednostką i okresem | Brak zgłoszonego porównania liczbowego przed/po. |
| Przyczyna i następna decyzja | Doradca trochę pomagał wybrać region; utrzymania nie zauważono, raport roczny nie pomógł, sygnały nie prowadziły do dostępnych działań. Gracz nie chciał rozpocząć kolejnej kampanii. |

Ankieta nie sprawdzała odnajdywania wyniku po zniknięciu powiadomienia ani zapisu i odczytu w połowie budowy. Testy automatyczne potwierdzają zachowanie zapisów i trwałych raportów przy 32/48 projektach, lecz nie potwierdzają odnajdywalności wyniku w interfejsie przez gracza. Zgodnie z ankietą dalsze prace powinny sprawdzić tempo (#181), nawigację (#182), wprowadzenie/podpowiedzi (#183) i rzeczywiste działania po sygnałach. Nie oznacza to akceptacji tych rozwiązań ani zmian domyślnego balansu.

## Kryteria pozostające niezweryfikowane

| Kryterium | Status | Istniejący dowód i ograniczenie |
|---|---|---|
| Ręczna sesja bez podpowiedzi przez co najmniej 30 minut oraz chęć dalszej gry | **Niezaliczone** | Ankieta właściciela podaje 15–29 minut i brak chęci rozpoczęcia kolejnej kampanii. Nie ma 30-minutowej obserwacji. |
| Gracz porównuje województwa, wybiera lub świadomie pomija program, podejmuje decyzję i wyjaśnia koszt oraz korzyść | **Niezweryfikowane** | Ankieta mówi, że skale wybierano przypadkowo, utrzymania nie zauważono, a program nie motywował. Nie zapisano konkretnej decyzji ani wyjaśnienia jej liczb. |
| Widoczny postęp, rozpoznanie ukończenia/niepowodzenia oraz porównanie wyniku przed i po z jednostką i okresem | **Niezweryfikowane** | Ankieta nie opisuje obserwacji postępu ani konkretnego ukończenia. Testy potwierdzają stan i trwałe raporty, nie to, że gracz odczytał wynik. |
| Ocenienie sygnału, odnalezienie raportu po zniknięciu powiadomienia i decyzja po odczycie | **Niezweryfikowane** | Gracz widział problemy, ale zgłosił brak działań; raport roczny nie pomógł ocenić decyzji. Sesja nie sprawdzała wyszukania trwałego raportu po powiadomieniu. |
| Ręczne porównanie dwóch priorytetów #162 przy tej samej skali i wyjaśnienie kompromisu | **Niezweryfikowane** | [PR #171](https://github.com/krisstoof/nations-at-play/pull/171) wdraża doradcę, a [test UI](../../tests/ui/run_region_comparison_tests.gd) przechodzi 151 sprawdzeń automatycznych. Ankieta potwierdza tylko niewielki wpływ doradcy na wybór regionu i przypadkowy wybór skali; nie potwierdza porównania dwóch priorytetów ani wyjaśnienia kompromisu. |
| Zapis i odczyt w trakcie budowy, aktywnego programu i okresu rocznego | **Automatycznie sprawdzone; brak obserwacji gracza** | [Test programu](../../tests/simulation/run_development_program_tests.gd), [test raportu rocznego](../../tests/simulation/run_annual_country_report_tests.gd) i benchmark [#28](https://github.com/krisstoof/nations-at-play/issues/28) sprawdzają trwałość danych. Nie zastępuje to ręcznej oceny odnajdywalności wyniku w interfejsie. |

GitHub oznacza #112 i #162 jako zamknięte, natomiast aktualny plan [#52](https://github.com/krisstoof/nations-at-play/issues/52) mówi, że #112 wymaga dołączenia/weryfikacji raportu, a #162 pozostaje otwarte do odbioru konkretnych kryteriów. Roadmapa pozostawia oba odbiory niezaznaczone; statusów zgłoszeń nie zmieniono.
