# Porównanie balansu inwestycji · #174

## Zakres i odtwarzalność

Pomiar porównuje bieżące wartości A z eksperymentalną konfiguracją B. Nie zmienia domyślnych parametrów, formatu zapisów ani istniejących kontraktów inwestycyjnych.

- Pomiar wykonano 2026-12-27 na Godot `4.8.stable.steam.6b1d9928d`.
- Gałąź bazowa przed eksperymentem wskazywała SHA `e0293bf40ac50b38cddfeb9101f544670d3a2ed7`.
- Referencją historyczną jest raport #112 z pomiaru na `d27082b3b1bb7256e6adeeccb17e6d7af9ed2735`.
- Scenariusz ma ID `poland-playability-112-baseline`, 16 województw, populację `37 489 087` z 2024-12-31, datę startu 2025-01-01, indeks infrastruktury 25 w regionie oraz budżet `5 000 000 000 PLN`.
- Koszt jest pobierany przy przyjęciu zlecenia. Efekt produkcyjny pojawia się w pierwszym kroku po ukończeniu. Utrzymanie nalicza się za każdy dzień z ukończoną infrastrukturą.
- Zestaw A/B używa danych i parametrów tego samego przebiegu. Dni 150, 180 i 210 są liczone od 2025-01-01.

Test i artefakt można odtworzyć poleceniami:

```powershell
.\.venv\Scripts\python.exe tools/run_tests.py --suite tests/simulation/run_investment_balance_experiment_174_tests.gd

$appData = Join-Path (Get-Location) '.godot\issue174-appdata'
$localAppData = Join-Path (Get-Location) '.godot\issue174-localappdata'
New-Item -ItemType Directory -Force -Path $appData,$localAppData | Out-Null
$env:APPDATA = $appData
$env:LOCALAPPDATA = $localAppData
& 'C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe' --headless --path . --script res://tests/simulation/run_investment_balance_experiment_174_tests.gd
```

Pełny pomiar maszynowy jest w [`artifacts/pr-174-investment-balance/experiment.json`](../../artifacts/pr-174-investment-balance/experiment.json). Zawiera też wersję silnika, konfiguracje, karty decyzji, checkpointy, baseline, zapisy pośrodku budowy i ograniczenia testu.

## Konfiguracje

| Skala | A · bieżąca | B · eksperymentalna | Efekt infrastruktury |
| --- | --- | --- | ---: |
| SMALL | 50 mln PLN, 30 dni | 50 mln PLN, 30 dni | +2 |
| MEDIUM | 200 mln PLN, 90 dni | 120 mln PLN, 95 dni | +5 |
| LARGE | 500 mln PLN, 180 dni | 220 mln PLN, 210 dni | +10 |

Panel inwestycji już pokazuje koszt, termin, efekt, produkcję, podatki, wpływ do puli, utrzymanie i dzienną zmianę netto. Test `tests/ui/run_game_hud_tests.gd` sprawdza prognozę dla wszystkich skal, jej kompletność i układ przy 1600×900 oraz 1920×1080. Karty w tym eksperymencie podają liczby A/B dla regionów o dodatnim i ujemnym bilansie. Test UI oraz test symulacji nie mierzą, czy gracz zauważył i zrozumiał kompromis.

| Region i skala | Koszt i ukończenie A | Koszt i ukończenie B | Zmiana dziennej produkcji | Zmiana dziennej puli inwestycji | Utrzymanie po efekcie | Bilans dzienny po utrzymaniu |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| warmińsko-mazurskie · SMALL | 50 mln · 30 d | 50 mln · 30 d | +1 214 254 PLN | +1 214 PLN | 2 000 PLN | −786 PLN |
| warmińsko-mazurskie · MEDIUM | 200 mln · 90 d | 120 mln · 95 d | +3 035 635 PLN | +3 036 PLN | 5 000 PLN | −1 964 PLN |
| warmińsko-mazurskie · LARGE | 500 mln · 180 d | 220 mln · 210 d | +6 071 270 PLN | +6 071 PLN | 10 000 PLN | −3 929 PLN |
| mazowieckie · SMALL | 50 mln · 30 d | 50 mln · 30 d | +4 957 488 PLN | +4 958 PLN | 2 000 PLN | +2 958 PLN |
| mazowieckie · MEDIUM | 200 mln · 90 d | 120 mln · 95 d | +12 393 720 PLN | +12 394 PLN | 5 000 PLN | +7 394 PLN |
| mazowieckie · LARGE | 500 mln · 180 d | 220 mln · 210 d | +24 787 440 PLN | +24 788 PLN | 10 000 PLN | +14 788 PLN |

## Kontrola względem #112

Ponowny pomiar A zgadza się z #112 dla kosztów budowy, liczby ukończeń, infrastruktury, terminu pierwszego efektu i zapłaconego utrzymania. Suma wpływów i saldo końcowe są niższe o `1 377 PLN` dla pięciu SMALL oraz o `763 PLN` dla dwóch MEDIUM. Trasa jednego LARGE zgadza się w całości. Raport #112 pochodzi ze starszego pomiaru symulacji, więc tabela A/B używa bieżącego A jako porównywalnej bazy i zachowuje te różnice jako osobną informację.

## Powtarzane trasy do +10 infrastruktury

W kolejnych zleceniach na tym samym regionie dopuszczono najwyżej jeden aktywny projekt. Koszt w tabeli jest sumą zaakceptowanych zleceń. Wartości w kolumnach checkpointu zapisano jako `ukończone / aktywne · wpływ do puli · utrzymanie zapłacone · saldo końcowe`.

| Wariant i skala | Koszt | Pierwszy efekt | Dzień osiągnięcia +10 | Dzień 150 | Dzień 180 | Dzień 210 |
| --- | ---: | ---: | ---: | --- | --- | --- |
| A · 5 × SMALL | 250 mln | 31 | 150 | 5 / 0 · 506,471 mln · 0,600 mln · 5,256 mld | 5 / 0 · 607,877 mln · 0,900 mln · 5,357 mld | 5 / 0 · 709,283 mln · 1,200 mln · 5,458 mld |
| A · 2 × MEDIUM | 400 mln | 91 | 180 | 1 / 1 · 506,286 mln · 0,300 mln · 5,106 mld | 2 / 0 · 607,599 mln · 0,450 mln · 5,207 mld | 2 / 0 · 709,005 mln · 0,750 mln · 5,308 mld |
| A · 1 × LARGE | 500 mln | 181 | 180 | 0 / 1 · 506,101 mln · 0 · 5,006 mld | 1 / 0 · 607,322 mln · 0 · 5,107 mld | 1 / 0 · 708,727 mln · 0,300 mln · 5,208 mld |
| B · 5 × SMALL | 250 mln | 31 | 150 | 5 / 0 · 506,471 mln · 0,600 mln · 5,256 mld | 5 / 0 · 607,877 mln · 0,900 mln · 5,357 mld | 5 / 0 · 709,283 mln · 1,200 mln · 5,458 mld |
| B · 2 × MEDIUM | 240 mln | 96 | 190 | 1 / 1 · 506,269 mln · 0,275 mln · 5,266 mld | 1 / 1 · 607,582 mln · 0,425 mln · 5,367 mld | 2 / 0 · 708,957 mln · 0,675 mln · 5,468 mld |
| B · 1 × LARGE | 220 mln | 211 | 210 | 0 / 1 · 506,101 mln · 0 · 5,286 mld | 0 / 1 · 607,322 mln · 0 · 5,387 mld | 1 / 0 · 708,542 mln · 0 · 5,489 mld |

Pojedyncze MEDIUM w B kosztuje o 80 mln PLN mniej niż w A (120 wobec 200 mln) i trwa o 5 dni dłużej (95 wobec 90 dni). Dwie kolejne inwestycje MEDIUM kosztują łącznie o 160 mln PLN mniej (240 wobec 400 mln) i wydłużają sekwencję o 10 dni (190 wobec 180 dni). Koszt LARGE spada o 280 mln PLN, a ukończenie przesuwa się o 30 dni. Dla LARGE B cel infrastruktury zostaje zaliczony w dniu 210, choć pierwszy wpływ produkcyjny zaczyna się w dniu 211. W horyzoncie 210 dni ten wariant nie uzyskuje jeszcze wpływu ani nie ponosi utrzymania nowej infrastruktury.

Dzień osiągnięcia celu oznacza dzień ukończenia infrastruktury. Wpływ produkcyjny i koszt utrzymania pojawiają się w kolejnym kroku symulacji. Dlatego cel +10 dla A · LARGE przypada w dniu 180, a jego pierwszy efekt jest widoczny w dniu 181.

Sekwencje mieszane również dochodzą do +10. `MEDIUM + 3 × SMALL` i `3 × SMALL + MEDIUM` kosztują po 350 mln PLN w A i osiągają cel w dniu 180. W B kosztują po 270 mln PLN i osiągają cel w dniu 185. Kolejność zmienia pierwszy widoczny efekt oraz naliczone utrzymanie. Pełne przebiegi są w artefakcie.

## Limity wydatków i próby bez sztucznego limitu

Przy limicie budowy `250 mln PLN` cel +10 w 150 dni osiąga trasa pięciu SMALL za 250 mln. Dwa MEDIUM mieszczą się w limicie za 240 mln, ale do dnia 150 ukończony jest jeden projekt i przyrost wynosi +5. LARGE kosztuje 220 mln, lecz jego czas 210 dni nie mieści się w terminie.

Przy limicie `120 mln PLN` i terminie 100 dni pojedyncze MEDIUM osiąga +5 w dniu 95. Dwa SMALL kosztują 100 mln i do terminu dają +4.

Przy limicie `225 mln PLN` i terminie 210 dni LARGE za 220 mln osiąga +10 w dniu 210. Cztery SMALL kosztują 200 mln i dają +8. `MEDIUM + 2 × SMALL` kosztuje 220 mln i daje +9 w dniu 155, po czym limit nie pozwala dodać projektu potrzebnego do +10.

W 12 powtarzanych próbach z pulą 5 mld PLN limit kosztów budowy pozostaje wyłączony (`-1`). Żaden przebieg nie blokuje zlecenia z powodu niewystarczających środków. Po osiągnięciu celu test ponawia zlecenia do końca horyzontu 210 dni, więc łączny koszt obejmuje też kolejne rozpoczęte projekty. Dla B sekwencje MEDIUM i LARGE osiągają +10 odpowiednio w dniu 190 i 210, a łączny koszt po 210 dniach wynosi 360 mln i 440 mln PLN. Nie ma podstaw do wprowadzania limitu wydatków dla tej puli.

## Opóźniony start i program bez decyzji

Przesunięcie pierwszego zlecenia o 30 dni w B przesuwa cel pięciu SMALL z dnia 150 na 180. Do dnia 210 wpływy są niższe o 185 889 PLN, zapłacone utrzymanie jest niższe o 300 000 PLN, a końcowe saldo jest wyższe o 114 111 PLN. MEDIUM osiąga +10 w terminie dnia 190 przy starcie od razu, lecz po opóźnieniu nie osiąga celu do dnia 210. LARGE osiąga cel w dniu 210 przy starcie od razu i nie osiąga go w tym horyzoncie po opóźnieniu.

Sześciomiesięczny program bez decyzji zachowuje wynik bazowy #112. Nie wydano inwestycji. Miesięczne wyniki netto od stycznia do czerwca wynoszą kolejno `104 594 279`, `94 472 308`, `104 594 279`, `101 220 300`, `104 594 341` i `101 220 240 PLN`. Program raportuje sukces 2025-07-01, a saldo końcowe wynosi `5 610 695 747 PLN`.

## Zapis w trakcie budowy

Zlecenia MEDIUM zachowują koszt, czas, pozostałe dni i rezultat z oryginalnego zapisu po przełączeniu konfiguracji.

| Zapis źródłowy → konfiguracja odczytu | Zapisany koszt i czas | Postęp przy zapisie | Pozostało po odczycie | Zwrot po anulowaniu | Ukończenie i efekt |
| --- | ---: | ---: | ---: | ---: | --- |
| A → B | 200 mln · 90 dni | 45 dni | 45 dni | 80 mln | 2025-04-01 · +5 |
| B → A | 120 mln · 95 dni | 47 dni | 48 dni | 48 505 263 PLN | 2025-04-06 · +5 |

Saldo po odczycie zgodne jest z zapisanym saldem w obu kierunkach.

## Odczyt wyniku i dalsza walidacja

Obliczenia pokazują wyraźny kompromis czasu i kosztu. SMALL bez zmian najszybciej osiąga +10. B obniża barierę kosztu dla MEDIUM i LARGE, z opóźnionym efektem dla większej skali. Ujemny bilans dzienny w warmińsko-mazurskim i dodatni w mazowieckim zależą od regionu, więc sama nazwa skali nie określa opłacalności.

### Ręczna próba właściciela

Właściciel podsumował próbę następująco: „to wszystko wciąż jest mało jasne i przejrzyste”. To negatywny wynik oceny przejrzystości decyzji. Odpowiedź nie wskazuje wybranego regionu ani skali, odczytanych wartości, odrzuconej skali i jej kompromisu, odnalezienia efektu po powiadomieniu ani chęci podjęcia kolejnej decyzji. Data sesji nie została podana. Nie dopisuję brakujących szczegółów.

Kryterium wyjaśnienia odrzuconej skali nie zostało zaliczone. Wynik ręcznej próby nie uzasadnia zmiany wartości domyślnych, zgodnie z zakresem #174. Eksperymentalna B pozostaje materiałem do dalszej oceny czytelności decyzji.

Zakres wspiera decyzje GDD w §02 o przewidywalnym koszcie, terminie i wyjaśnieniu skutku oraz rejestr w §03.5.14 i §03.10.7, które opisują utrzymanie infrastruktury oraz informacje o inwestycji w interfejsie. Automatyczny test pokrywa wartości symulacji i zgodność zapisanych kontraktów. Nie zastępuje obserwacji gracza. Wynik należy uwzględnić przy dalszym odbiorze interakcji w #106 i przy porównaniu wariantów decyzji w #175.
