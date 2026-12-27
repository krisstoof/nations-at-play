# Tempo symulacji #181

## Zakres i decyzja

Wersja bazowa przed #181 oferowała poziomy `1`, `3` i `7` dni/s. Kandydaci #181 to `0,25`, `0,5`, `1` i `3` dni/s. Właściciel projektu wybrał start nowej kampanii na pauzie, na poziomie 1 (`0,25 dnia/s`). HUD pokazuje poziom 1–4, a tooltip poziomu podaje tempo i skrót. Zmiana poziomu nadal zachowuje pauzę; skróty 1–4 wybierają poziom i wznawiają zegar.

## Oczekiwany czas symulacji

Poniższe wartości są arytmetycznym przeliczeniem liczby dni, nie wynikiem pomiaru czasu wykonania silnika. Horyzont 1461 dni obejmuje cztery lata z rokiem przestępnym.

| Wariant | Poziom | Dni/s | Czas na 1461 dni |
|---|---:|---:|---:|
| Bazowy | 1 | 1 | 24 min 21 s |
| Bazowy | 2 | 3 | 8 min 07 s |
| Bazowy | 3 | 7 | 3 min 29 s |
| Kandydat | 1 | 0,25 | 97 min 24 s |
| Kandydat | 2 | 0,5 | 48 min 42 s |
| Wspólny | 3 | 1 | 24 min 21 s |
| Wspólny | 4 | 3 | 8 min 07 s |

## Pomiar czasu rzeczywistego

Benchmark `tests/simulation/benchmark_simulation_speed.gd --post-real` wykonuje po jednym przebiegu bez inwestycji i trzy przebiegi z małą inwestycją dla każdego unikalnego tempa bazowego lub kandydata. Każdy przebieg dochodzi do 30 dni symulacji i sprawdza datę `31.01.2025`; przebiegi inwestycyjne sprawdzają też ukończenie inwestycji. Dla bazowego tempa `7 dni/s` zegar przyjmuje delta przeliczoną z istniejącego poziomu 4; pozostałe tempa korzystają bezpośrednio z poziomów kandydujących.

| Wariant | Dni/s | Bez inwestycji: mediana / zakres | Mała inwestycja: mediana / zakres | FPS medianowy przy inwestycji |
|---|---:|---:|---:|---:|
| Bazowy | 7 | 4,293 s / 4,293–4,293 s | 4,296 s / 4,289–4,301 s | 128,50 |
| Wspólny | 3 | 10,016 s / 10,016–10,016 s | 10,014 s / 10,014–10,014 s | 128,22 |
| Wspólny | 1 | 30,005 s / 30,005–30,005 s | 30,015 s / 30,012–30,016 s | 128,27 |
| Kandydat | 0,5 | 60,007 s / 60,007–60,007 s | 60,007 s / 60,001–60,007 s | 128,49 |
| Kandydat | 0,25 | 120,002 s / 120,002–120,002 s | 120,003 s / 120,001–120,006 s | 138,33 |

Skrypt używa syntetycznego fixture M2, bez renderowania mapy. Pomiary wykonano na Windows, AMD Ryzen 9 8940HX z grafiką Radeon, Godot 4.8 stable (Steam); test wizualny użył NVIDIA GeForce RTX 5060 Laptop GPU. `await process_frame` obejmuje zegar systemowy i ograniczenia liczby klatek, dlatego wyników nie należy porównywać między różnymi komputerami jako czystego kosztu CPU. Nie mierzy też czasu reakcji gracza ani jakości decyzji. Surowe logi: [post-real-benchmark.log](../../artifacts/pr-181-simulation-tempo/post-real-benchmark.log).

## Odbiór pętli decyzji

Nie wykonano sesji A/B z graczem. Nie ma obserwacji dotyczących zrozumienia decyzji, liczby podjętych decyzji ani odczucia tempa po 10–15 minutach gry. Wyniki automatyczne nie zastępują tej oceny. Przed zmianą domyślnego poziomu w kolejnej iteracji należy porównać pętlę decyzji gracza z bazowym tempem oraz sprawdzić, czy potrzebne są dalsze elementy z #104–106 i #24.

## Zrzuty HUD

Zrzuty po zmianie poziomu i przewijania zdarzeń, zrzut ekranu 1600×900:

- [Pauza, poziom 1](../../artifacts/pr-181-simulation-tempo/01-paused-no-events-1600x900.png)
- [Poziom 2](../../artifacts/pr-181-simulation-tempo/03-speed-0.5-1600x900.png)
- [Poziom 3](../../artifacts/pr-181-simulation-tempo/04-speed-1-1600x900.png)
- [Poziom 4](../../artifacts/pr-181-simulation-tempo/05-speed-3-1600x900.png)
- [Przewijanie do wydarzenia](../../artifacts/pr-181-simulation-tempo/04-concurrent-scrolling-1600x900.png)
