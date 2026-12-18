# Benchmark szybkości symulacji

Pomiary wykonano 18.12.2026 w Godot `4.8.stable.steam` (`6b1d9928daae3867beddb1110a99468b4b09cf34`) na lokalnym Windows. Zwykłe przypadki mają po trzy przebiegi, a pełna ścieżka przewijania i przerwanie po pięć. Wyniki opisują tę maszynę, nie stanowią limitów wydajności dla innych urządzeń.

## Czas inwestycji w czasie rzeczywistym

Ten sam fixture M2, projekt SMALL, 30 kolejnych dni i zegar aktualizowany rzeczywistą deltą procesu w pętli klatek:

| Wersja zegara | Poziom | Dni na sekundę | Przebiegi | Mediana | Zakres |
|---|---:|---:|---:|---:|---:|
| Bazowa `origin/main` `170accc9087aff9db9fedf4c991e390398cf5f60` | dawny 4× | 2 | 3 | 15,003 s | 15,001–15,007 s |
| #80 | 5 | 30 | 3 | 1,001 s | 1,000–1,003 s |

Wartość bazowa odpowiada poprzedniej konfiguracji: 1× wykonywało 0,5 dnia/s, więc dawny poziom 4× dawał 2 dni/s. Obecny poziom 5 daje 30 dni/s. Oba pomiary potwierdziły dokładnie 30 dni i zakończenie inwestycji 31.01.2025. Różne tempo jest intencją #80; test potwierdza pełne kroki i poprawny raport, nie równoważność czasów.

## Pełna ścieżka przewijania wydarzenia

Porównanie pełnego `SimulationRunner` przed i po optymalizacji, po pięć przebiegów na przypadek. Bazę zebrano z kodu rewizji PR `52efb8a` przed zmianą resolvera i runnera; identyczny harness i zakres timera uruchomiono na bazowym oraz bieżącym kodzie w odizolowanych projektach Godot. Projekty trwają 30, 90 lub 180 dni; liczba równoczesnych projektów wynosi 1, 4, 8 lub 16. Pełny pomiar zaczyna się przy żądaniu „Do wydarzenia” i obejmuje wyszukanie celu, początkowy status, kroki SimulationRunner i zegara, sprawdzenie raportów, zatrzymanie i pauzę. Osobny pomiar samego zegara używa równoważnego świeżego silnika i wykonuje te same dni przez `advance_event_days()`. To headless pomiary CPU, bez renderowania.

| Dni projektu | Projekty | Pełna ścieżka przed → po (mediana µs) | Sam zegar przed → po (mediana µs) | Skrócenie pełnej ścieżki |
|---:|---:|---:|---:|---:|
| 30 | 1 | 2 487 → 911 | 867 → 779 | 63% |
| 30 | 4 | 5 826 → 2 112 | 2 404 → 1 925 | 64% |
| 30 | 8 | 10 721 → 3 731 | 3 769 → 3 414 | 65% |
| 30 | 16 | 22 258 → 6 789 | 7 412 → 6 440 | 70% |
| 90 | 1 | 16 230 → 2 562 | 2 958 → 2 229 | 84% |
| 90 | 4 | 35 628 → 5 766 | 6 132 → 5 334 | 84% |
| 90 | 8 | 62 720 → 10 042 | 10 213 → 9 450 | 84% |
| 90 | 16 | 126 732 → 18 805 | 19 592 → 18 216 | 85% |
| 180 | 1 | 69 182 → 5 150 | 6 120 → 4 416 | 93% |
| 180 | 4 | 123 021 → 11 429 | 11 958 → 10 527 | 91% |
| 180 | 8 | 205 543 → 19 570 | 19 168 → 18 466 | 91% |
| 180 | 16 | 397 920 → 36 034 | 37 820 → 35 017 | 91% |

Wartości zegara i pełnej ścieżki są niezależnymi pomiarami, więc rozrzut może odwrócić ich relację przy małych przypadkach. Pełna ścieżka dla 16 projektów skróciła się o 70% dla 30 dni, 85% dla 90 dni i 91% dla 180 dni. W próbie 16 projektów po 180 dni reakcja na przerwanie spadła z mediany 7 771 µs (zakres 7 703–7 963) do 238 µs (235–248).

## Koszt kroków i dłuższych przebiegów

Headless CPU, bez renderowania. Dla każdej wartości wykonano trzy przebiegi.

| Przypadek | Regiony | Mediana | Zakres |
|---|---:|---:|---:|
| Zwykły dzień | 16 | 178 µs | 154–282 µs |
| Zamknięcie miesiąca | 16 | 540 µs | 510–628 µs |
| Zamknięcie roku | 16 | 601 µs | 574–700 µs |
| Zwykły dzień | 380 | 3 238 µs | 3 123–3 247 µs |
| Zamknięcie miesiąca | 380 | 59 337 µs | 57 585–59 890 µs |
| Zamknięcie roku | 380 | 58 592 µs | 58 383–59 092 µs |
| Zwykły dzień | 1 000 | 8 514 µs | 8 440–9 122 µs |
| Zamknięcie miesiąca | 1 000 | 385 800 µs | 376 130–502 715 µs |
| Zamknięcie roku | 1 000 | 373 175 µs | 372 892–386 237 µs |
| 30 dni | 16 | 4 843 µs | 4 745–5 087 µs |
| 90 dni | 16 | 14 900 µs | 14 551–15 101 µs |
| 180 dni | 16 | 29 215 µs | 29 081–29 300 µs |
| 365 dni | 16 | 58 335 µs | 57 976–58 674 µs |
| Dzień ukończenia 1 inwestycji | 16 | 216 µs | 214–240 µs |
| Dzień ukończenia 16 inwestycji | 16 | 903 µs | 899–1 103 µs |
| Przewijanie do dwóch raportów | 3 | 1 360 µs | 1 330–1 620 µs |

W scenariuszach 380 i 1 000 regionów zamknięcie miesiąca/roku przekracza budżet jednej klatki 5 ms, ale krok pozostaje atomowy. Zegar kończy ten pełny dzień, a następnie oddaje sterowanie. Pojedynczy przebieg zamknięcia nie jest dzielony ani pomijany.

## Próbki zegara przy nominalnym FPS

Test podaje syntetyczne delty 1/FPS do headless zegara przez jedną sekundę, trzy razy na kombinację. To **czas CPU aktualizacji zegara**, nie zmierzony FPS gry, czas GPU ani realne tempo renderowania.

| FPS delty | Poziom | Oczekiwane dni | Mediana CPU/klatkę | Maksimum próbki |
|---:|---:|---:|---:|---:|
| 15 | 1 | 1 | 2 µs | 74 µs |
| 15 | 2 | 3 | 2 µs | 79 µs |
| 15 | 3 | 7 | 3 µs | 81 µs |
| 15 | 4 | 15 | 44 µs | 76 µs |
| 15 | 5 | 30 | 70 µs | 141 µs |
| 30 | 1 | 1 | 1 µs | 79 µs |
| 30 | 2 | 3 | 2 µs | 72 µs |
| 30 | 3 | 7 | 2 µs | 157 µs |
| 30 | 4 | 15 | 19 µs | 76 µs |
| 30 | 5 | 30 | 37 µs | 80 µs |
| 60 | 1 | 1 | 2 µs | 81 µs |
| 60 | 2 | 3 | 1 µs | 69 µs |
| 60 | 3 | 7 | 1 µs | 72 µs |
| 60 | 4 | 15 | 1 µs | 87 µs |
| 60 | 5 | 30 | 18,5 µs | 77 µs |
| 120 | 1 | 1 | 1 µs | 77 µs |
| 120 | 2 | 3 | 1 µs | 75 µs |
| 120 | 3 | 7 | 1 µs | 82 µs |
| 120 | 4 | 15 | 1 µs | 64 µs |
| 120 | 5 | 30 | 1 µs | 88 µs |

Najdłuższy zmierzony batch przewijania dwóch ukończeń zajął 0,549 ms przy budżecie 5 ms. Test sprawdza poprawną liczbę dni, dwa raporty i brak dodatkowego kroku. W tym headless benchmarku nie mierzy wejścia myszy, widoczności mapy ani faktycznego opóźnienia klatki.

## Powtórzenie

Pełny zestaw benchmarków uruchamia:

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
.\.venv\Scripts\python.exe tools/run_tests.py --benchmarks
```

Porównywalny pomiar 30-dniowej inwestycji na nowym poziomie 5:

```powershell
& $env:GODOT_BIN --headless --path . --script res://tests/simulation/benchmark_simulation_speed.gd -- --post-real
```
