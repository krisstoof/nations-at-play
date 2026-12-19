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

## Powtórzenie

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
.\.venv\Scripts\python.exe tools/run_tests.py --benchmarks
```
