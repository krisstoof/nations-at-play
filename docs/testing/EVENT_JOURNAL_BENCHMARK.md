# Benchmark dziennika zdarzeń (#81)

Pomiary wykonano 19.12.2026 w Godot `4.8.stable.steam` (`6b1d9928daae3867beddb1110a99468b4b09cf34`) na lokalnym Windows. Benchmark headless używa syntetycznych raportów i katalogu 16 regionów, bez renderowania mapy. Dla każdej liczby raportów i rozdzielczości wykonał trzy przebiegi; poniżej podano mediany w milisekundach, zaokrąglone do 0,001 ms. Są to wyniki tej maszyny, nie progi wydajności dla innych urządzeń.

Benchmark obejmuje konfigurację panelu, otwarcie, filtr regionu, wyszukiwanie, zmianę sortowania, strony, szczegóły i batch 16 nowych raportów. Sprawdza też 100-elementowy limit widocznej listy, stałe 20 komórek tabeli, poprawną liczbę raportów po batchu oraz powrót liczby węzłów do wartości bazowej po zamknięciu panelu. Pamięć to odczyt `OS.get_static_memory_usage()` procesu Godota.

## Historia 100–5000 wpisów przy 1600×900

| Wpisy | Konfiguracja | Otwieranie | Region | Szukanie | Sort | Strona | Szczegóły | Batch 16 | Pamięć statyczna |
|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| 100 | 3,743 | 0,293 | 0,827 | 0,452 | 0,885 | 0,324 | 0,283 | 1,139 | 50,8 MB |
| 500 | 15,079 | 0,332 | 1,108 | 0,816 | 3,286 | 0,911 | 0,308 | 1,673 | 52,9 MB |
| 1 000 | 30,024 | 0,382 | 1,563 | 1,260 | 7,472 | 0,969 | 0,289 | 2,451 | 55,4 MB |
| 5 000 | 164,180 | 0,380 | 2,845 | 3,605 | 50,747 | 1,074 | 0,278 | 7,672 | 76,3 MB |

Konfiguracja obejmuje zbudowanie modelu i pierwszej strony. Wyszukiwanie i sort działają na całej historii, a renderowanie strony i szczegółów pozostaje ograniczone do bieżącego widoku. Wraz ze wzrostem historii rośnie koszt konfiguracji i sortowania; benchmark nie sugeruje, że te operacje są stałokosztowe.

## Największa historia w trzech rozdzielczościach

Mediany dla 5 000 wpisów; dla każdej kombinacji wykonano trzy przebiegi. Zakres w nawiasie to minimum–maksimum tych przebiegów, w milisekundach.

| Widok | Konfiguracja | Szukanie | Sort | Batch 16 |
|---|---:|---:|---:|---:|
| 1280×720 | 167,374 (165,275–170,097) | 4,285 (4,169–4,705) | 53,765 (51,998–57,477) | 8,770 (7,849–9,189) |
| 1600×900 | 164,180 (163,542–165,623) | 3,605 (3,576–3,934) | 50,747 (50,498–51,074) | 7,672 (7,640–7,856) |
| 1920×1080 | 165,503 (165,413–167,632) | 3,896 (3,837–4,094) | 50,836 (49,058–53,115) | 8,260 (7,722–8,363) |

## Zmiana w trakcie optymalizacji

Porównanie wcześniejszego i końcowego pomiaru tego samego benchmarku w tej gałęzi, dla 5 000 wpisów i 1600×900. Nie jest to porównanie z `main`.

| Operacja | Wcześniejsza mediana | Końcowa mediana | Zmiana |
|---|---:|---:|---:|
| Wyszukiwanie | 21,167 ms | 3,605 ms | −83% |
| Batch 16 raportów | 51,683 ms | 7,672 ms | −85% |

Optymalizacja zachowuje te same wyniki modelu i testy funkcjonalne. Ponieważ test syntetyczny używa headless Godota, czasy nie mierzą opóźnienia klatki z rendererem ani zachowania przy danych i sprzęcie graczy. Zrzuty rzeczywistego UI i automatyczne scenariusze opisano w [dokumentacji dziennika](../architecture/EVENT_JOURNAL.md).

## Aktywny filtr 30 dni podczas upływu symulacji

`tests/simulation/benchmark_event_journal_time_filter.gd` otwiera dziennik, aktywuje filtr 30 dni i podaje daty przez `SimulationClock` na poziomie 3: 7 dni symulacji na sekundę przy delcie 60 FPS. Dla każdej daty zegar wykonuje synchronicznie najwyżej 12 kroków delty 1/60 s; przy tej prędkości pełny dzień wymaga około dziewięciu. Po zmianie daty scenariusz `new_reports` dodaje raport przed oddaniem sterowania, dzięki czemu zmiana daty i raport trafiają do jednego odroczonego odświeżenia. Benchmark czeka trzy klatki procesu, sprawdza jedno odświeżenie filtra i dopiero wtedy odczytuje czas `_last_date_filter_update_usec`; czas oczekiwania na klatki i czas silnika symulacji nie wchodzą do pomiaru. Każdy przebieg obejmuje 30 zmian daty, a końcowa liczba wyników jest sprawdzana.

Przypadki zaczynają się 01.01.2025. `none_expire` ma raporty z 02.01, które wchodzą do 30-dniowego okna i nie wypadają z niego w ciągu przebiegu. `one_expires` dodaje jeden wpis z 03.12.2024, a `many_expire_same_day` umieszcza 20% historii na tej samej granicy. `new_reports` dodaje jeden nowy raport z każdą datą symulacji. Porównanie lokalnych median w ms/dzień:

| Przypadek | Wpisy | Przed optymalizacją | Po optymalizacji | Przyspieszenie |
|---|---:|---:|---:|---:|
| Brak wygaśnięć | 100 | 0,504 | 0,040 | 12,6× |
| Brak wygaśnięć | 1 000 | 4,284 | 0,133 | 32,2× |
| Brak wygaśnięć | 5 000 | 22,155 | 0,410 | 54,0× |
| Jeden wpis wypada | 100 | 0,539 | 0,045 | 12,0× |
| Jeden wpis wypada | 1 000 | 4,315 | 0,145 | 29,8× |
| Jeden wpis wypada | 5 000 | 22,708 | 0,389 | 58,4× |
| Wiele wpisów wypada razem | 100 | 0,595 | 0,041 | 14,5× |
| Wiele wpisów wypada razem | 1 000 | 5,275 | 0,106 | 49,8× |
| Wiele wpisów wypada razem | 5 000 | 27,218 | 0,380 | 71,6× |
| Nowe raporty | 100 | 1,765 | 0,801 | 2,2× |
| Nowe raporty | 1 000 | 9,980 | 0,852 | 11,7× |
| Nowe raporty | 5 000 | 45,784 | 1,184 | 38,7× |

W przyrostowym scenariuszu nowe raporty aktualizują cache wyników, a nie wymuszają parsowania i sprawdzania całej historii. Wynik należy czytać jako koszt ścieżki dziennika, nie koszt symulacji ani miarę FPS.

### Ponowny pomiar po korekcie kolejności

Ponowny pomiar wykonałem 19.12.2026 w Godot `4.8.stable.steam` (`6b1d9928daae3867beddb1110a99468b4b09cf34`) na lokalnym Windows. Każda komórka to mediana z trzech przebiegów, po 30 zmian daty; zakres pokazuje wartości mediany poszczególnych przebiegów. Raport dodawano przed odroczonym odświeżeniem, a czas mierzono po jego zakończeniu.

| Przypadek | Wpisy | Mediana ms/dzień | Zakres ms/dzień |
|---|---:|---:|---:|
| Brak wygaśnięć | 100 | 0,026 | 0,026–0,031 |
| Jeden wpis wypada | 100 | 0,032 | 0,029–0,035 |
| Wiele wpisów wypada razem | 100 | 0,026 | 0,024–0,031 |
| Nowe raporty | 100 | 0,696 | 0,665–0,764 |
| Brak wygaśnięć | 1 000 | 0,084 | 0,072–0,129 |
| Jeden wpis wypada | 1 000 | 0,205 | 0,083–0,292 |
| Wiele wpisów wypada razem | 1 000 | 0,163 | 0,099–0,201 |
| Nowe raporty | 1 000 | 0,727 | 0,723–0,737 |
| Brak wygaśnięć | 5 000 | 0,480 | 0,405–0,682 |
| Jeden wpis wypada | 5 000 | 0,400 | 0,286–0,494 |
| Wiele wpisów wypada razem | 5 000 | 0,243 | 0,204–0,295 |
| Nowe raporty | 5 000 | 0,904 | 0,894–0,925 |

Pierwsza tabela zachowuje wcześniejsze porównanie przed/po optymalizacji. Ta tabela pokazuje świeży wynik po przywróceniu kolejności zmiany daty, dodania raportu i odroczonego odświeżenia.

## Powtórzenie

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
.\.venv\Scripts\python.exe tools/run_tests.py --benchmarks
```
