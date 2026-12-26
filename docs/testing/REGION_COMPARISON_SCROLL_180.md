# Przewijanie tabeli porównania · #180

Data próby: 2026-12-26. Silnik: Godot 4.8.stable.steam.6b1d9928d. Dane rzeczywiste: lokalne dane Polski w repozytorium, 16 województw ADM1.

## Ustalenie i poprawka

Zmiana wspiera porównanie lokalizacji z [GDD](../GDD.md) §02 (minuta 5–10) i tabelę porównawczą z §03.10 (decyzja 8). Zmienia wyłącznie dostępność istniejącej tabeli.

Odbiornikiem zdarzenia był `ComparisonScroll`, czyli `ScrollContainer` tabeli. Próba bazowa z jednym wierszem, poziomym przepełnieniem i pustym zakresem pionowym odtworzyła poziomy ruch przy zwykłym kółku. W tym stanie wbudowana obsługa `ScrollContainer` przekazywała kółko do dostępnego paska poziomego.

W tabeli z 16 rzeczywistymi województwami zakres pionowy i poziomy był dodatni w obu wymaganych rozdzielczościach i przy każdej obsługiwanej skali. Zwykłe kółko kieruję teraz pionowo przed obsługą kontrolek i mapy. Shift+kółko daje świadomy ruch poziomy. Zdarzenie nad tabelą jest konsumowane także wtedy, gdy wybrana oś nie ma zakresu, więc nie zmienia mapy pod panelem. Zmiana dotyczy UI; nie modyfikuje danych ani stanu zapisu kampanii.

## Weryfikacja

| Rozdzielczość | Skala UI | Zakres pionowy | Zakres poziomy | Wynik |
| --- | ---: | ---: | ---: | --- |
| 1600×900 | 0,8 | 498 px | 81 px | PASS |
| 1600×900 | 1,0 | 566 px | 113 px | PASS |
| 1600×900 | 1,2 | 710 px | 375 px | PASS |
| 1920×1080 | 0,8 | 498 px | 81 px | PASS |
| 1920×1080 | 1,0 | 498 px | 81 px | PASS |
| 1920×1080 | 1,2 | 560 px | 108 px | PASS |

- Dane rzeczywiste, renderujący test `run_region_comparison_tests.gd --real --capture`: 16 regionów, test zdarzeń w każdej kombinacji macierzy, krańce listy, gest poziomy, kamera, zaznaczenie, sortowanie i pozycja scrolla. Wynik końcowy: 182 sprawdzenia, 0 błędów, w tym zapis zrzutów poniżej.
- Dane syntetyczne, ten sam test bez `--real`: zamknięty panel nie odczytuje danych po zdarzeniu kółka. Wynik końcowy: 201 sprawdzeń, 0 błędów.
- Regresja `run_game_flow_tests.gd`: otwarta tabela regionów → TopBar Menu → Wczytaj. Przy nałożeniu listy zapisów na tabelę kółko przewija listę, a pozycja tabeli zostaje bez zmian. Wynik: 586 sprawdzeń, 0 błędów.
- Test ruchu w górę porównuje pozycję przewijania bezpośrednio przed i po zdarzeniu, po wcześniejszym przewinięciu w dół.
- Obsługa kółka sprawdza kontrolkę pod kursorem. Zdarzenie jest przechwytywane tylko wtedy, gdy ta kontrolka należy do widocznego panelu regionów; menu nad tabelą odbiera kółko samodzielnie.
- Przed poprawką minimalny przypadek jednego wiersza zawiódł: zwykłe kółko zmieniło pozycję poziomą mimo braku pionowego przepełnienia. Po poprawce kółko nie zmienia żadnej osi, a Shift+kółko nadal przewija poziomo.
- Pełny `tools/run_tests.py` lokalnie nie doszedł do suite: import edytora Godota zgłosił błąd odczytu systemowego magazynu certyfikatów oraz wtórne błędy RichTextLabel. Proces zatrzymałem po pozostaniu na imporcie; kierunkowe testy UI przeszły bez tego importu.
- Zrzuty wykonano rendererem Godota dla danych rzeczywistych:
  - [1600×900 · początek tabeli](../../artifacts/pr-180-comparison-scroll/table-1600x900-top.png)
  - [1600×900 · dół tabeli](../../artifacts/pr-180-comparison-scroll/table-1600x900-bottom.png)
  - [1920×1080 · początek tabeli](../../artifacts/pr-180-comparison-scroll/table-1920x1080-top.png)
  - [1920×1080 · dół tabeli](../../artifacts/pr-180-comparison-scroll/table-1920x1080-bottom.png)

Polecenia użyte do odtworzenia:

```powershell
$env:GODOT_BIN = "C:\Program Files (x86)\Steam\steamapps\common\Godot Engine\godot.windows.opt.tools.64.exe"
& $env:GODOT_BIN --headless --path . --script res://tests/ui/run_region_comparison_tests.gd
& $env:GODOT_BIN --path . --script res://tests/ui/run_region_comparison_tests.gd -- --real --capture
& $env:GODOT_BIN --headless --path . --script res://tests/ui/run_game_flow_tests.gd
```

Próba wejścia używa `InputEventMouseButton` przekazanego do `SubViewport.push_input`; nie była to ręczna sesja gracza. Zrzuty pokazują rzeczywisty widok tabeli z działającymi pionowym i poziomym paskiem.
