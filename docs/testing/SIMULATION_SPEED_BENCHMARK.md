# Benchmark szybkości symulacji

Pomiary wykonano 18.12.2026 w Godot `4.8.stable.steam` (`6b1d9928daae3867beddb1110a99468b4b09cf34`) na lokalnym Windows. Każdy syntetyczny przypadek ma trzy przebiegi; tabela podaje medianę i pełny zakres. Wyniki opisują tę maszynę, nie stanowią limitów wydajności dla innych urządzeń.

## Czas inwestycji w czasie rzeczywistym

Ten sam fixture M2, projekt SMALL, 30 kolejnych dni i zegar aktualizowany rzeczywistą deltą procesu w pętli klatek:

| Wersja zegara | Poziom | Dni na sekundę | Przebiegi | Mediana | Zakres |
|---|---:|---:|---:|---:|---:|
| Bazowa `origin/main` `170accc9087aff9db9fedf4c991e390398cf5f60` | dawny 4× | 2 | 3 | 15,003 s | 15,001–15,007 s |
| #80 | 5 | 30 | 3 | 1,001 s | 1,000–1,003 s |

Wartość bazowa odpowiada poprzedniej konfiguracji: 1× wykonywało 0,5 dnia/s, więc dawny poziom 4× dawał 2 dni/s. Obecny poziom 5 daje 30 dni/s. Oba pomiary potwierdziły dokładnie 30 dni i zakończenie inwestycji 31.01.2025. Różne tempo jest intencją #80; test potwierdza pełne kroki i poprawny raport, nie równoważność czasów.

## Koszt kroków i dłuższych przebiegów

Headless CPU, bez renderowania. Dla każdej wartości wykonano trzy przebiegi.

| Przypadek | Regiony | Mediana | Zakres |
|---|---:|---:|---:|
| Zwykły dzień | 16 | 155 µs | 155–185 µs |
| Zamknięcie miesiąca | 16 | 548 µs | 511–575 µs |
| Zamknięcie roku | 16 | 522 µs | 521–556 µs |
| Zwykły dzień | 380 | 3 161 µs | 3 137–3 169 µs |
| Zamknięcie miesiąca | 380 | 61 402 µs | 58 018–61 561 µs |
| Zamknięcie roku | 380 | 59 051 µs | 58 309–59 986 µs |
| Zwykły dzień | 1 000 | 8 534 µs | 8 360–8 899 µs |
| Zamknięcie miesiąca | 1 000 | 375 386 µs | 374 328–383 233 µs |
| Zamknięcie roku | 1 000 | 380 958 µs | 374 828–394 030 µs |
| 30 dni | 16 | 4 792 µs | 4 740–4 797 µs |
| 90 dni | 16 | 14 795 µs | 14 280–14 972 µs |
| 180 dni | 16 | 29 541 µs | 27 371–32 501 µs |
| 365 dni | 16 | 60 472 µs | 59 590–78 579 µs |
| Dzień ukończenia 1 inwestycji | 16 | 213 µs | 203–226 µs |
| Dzień ukończenia 16 inwestycji | 16 | 895 µs | 865–907 µs |
| Przewijanie do dwóch raportów | 3 | 1 264 µs | 1 254–1 458 µs |

W scenariuszach 380 i 1 000 regionów zamknięcie miesiąca/roku przekracza budżet jednej klatki 5 ms, ale krok pozostaje atomowy. Zegar kończy ten pełny dzień, a następnie oddaje sterowanie. Pojedynczy przebieg zamknięcia nie jest dzielony ani pomijany.

## Próbki zegara przy nominalnym FPS

Test podaje syntetyczne delty 1/FPS do headless zegara przez jedną sekundę, trzy razy na kombinację. To **czas CPU aktualizacji zegara**, nie zmierzony FPS gry, czas GPU ani realne tempo renderowania.

| FPS delty | Poziom | Oczekiwane dni | Mediana CPU/klatkę | Maksimum próbki |
|---:|---:|---:|---:|---:|
| 15 | 1 | 1 | 1 µs | 70 µs |
| 15 | 2 | 3 | 1 µs | 53 µs |
| 15 | 3 | 7 | 2 µs | 51 µs |
| 15 | 4 | 15 | 34 µs | 64 µs |
| 15 | 5 | 30 | 68 µs | 107 µs |
| 30 | 1 | 1 | 1 µs | 49 µs |
| 30 | 2 | 3 | 1 µs | 48 µs |
| 30 | 3 | 7 | 1 µs | 59 µs |
| 30 | 4 | 15 | 17,5 µs | 76 µs |
| 30 | 5 | 30 | 34 µs | 78 µs |
| 60 | 1 | 1 | 1 µs | 49 µs |
| 60 | 2 | 3 | 1 µs | 50 µs |
| 60 | 3 | 7 | 1 µs | 49 µs |
| 60 | 4 | 15 | 1 µs | 50 µs |
| 60 | 5 | 30 | 17,5 µs | 61 µs |
| 120 | 1 | 1 | 1 µs | 54 µs |
| 120 | 2 | 3 | 1 µs | 50 µs |
| 120 | 3 | 7 | 1 µs | 60 µs |
| 120 | 4 | 15 | 1 µs | 64 µs |
| 120 | 5 | 30 | 1 µs | 70 µs |

Najdłuższy zmierzony batch przewijania dwóch ukończeń zajął 0,456 ms przy budżecie 5 ms. Test sprawdza poprawną liczbę dni, dwa raporty i brak dodatkowego kroku. W tym headless benchmarku nie mierzy wejścia myszy, widoczności mapy ani faktycznego opóźnienia klatki.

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
