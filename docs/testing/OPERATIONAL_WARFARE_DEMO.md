# Scenariusz odbiorowy #27

Scenariusz demonstracyjny jest opt-in i wymaga danych ADM1 Polski oraz Czech.
Domyślna kampania Polski pozostaje pokojowa.

Uruchom projekt z argumentem Godota:

```powershell
godot --path . -- --scenario=operational-warfare-demo
```

Można też ustawić zmienną środowiskową `NATIONS_GAME_SCENARIO` na
`operational-warfare-demo` przed uruchomieniem gry.

Scenariusz aktywuje regiony ADM1 Polski oraz jeden region Czech. Jeden polski
region zaczyna pod kontrolą Czech. W panelu „Wojna i generałowie” wydaj rozkaz
przywrócenia kontroli, dobierz dowódcę, siły, zapasy i warunki zatrzymania.
Niski limit rządu pozwala sprawdzić zatwierdzenie i odrzucenie prognozy kosztu.
Po postępie operacji sprawdź zachowanie właściciela regionu, podpisz rozejm
i potwierdź utrwalenie wyniku oraz zniknięcie konturu frontu.
