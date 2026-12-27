# Rdzeń symulacji świata

`SimulationEngine` jest klasą `RefCounted`, bez zależności od drzewa scen, zegara, renderera i kamery. `ScenarioInitializer` przyjmuje zweryfikowany `WorldCatalog` oraz konfigurację scenariusza. Pobiera posortowane identyfikatory jednostek wskazanego poziomu, tworzy niezależne `PopulationState` z dostępnych `PopulationSnapshot` i inicjalizuje istniejący `WorldState`. Brak pomiaru pozostaje wartością null. Katalog zostaje zamknięty przez `WorldState.initialize`.

Konfiguracja polskiego scenariusza w `main.gd` ma ID `poland-2025`, datę 2025-01-01, poziom ADM1 i oczekiwaną liczbę 16 regionów. Indeks infrastruktury 25 jest tymczasowym parametrem gry. Definicje ADM2 mogą istnieć w katalogu, lecz nie są aktywnymi stanami scenariusza. Testy mogą skonfigurować mniejszy katalog i inny kraj. Data scenariusza jest niezależna od daty pomiaru GUS 31.12.2024.

Silnik udostępnia `execute_command({"type": "step"})` i `step()`. Pojedynczy prawidłowy krok przesuwa datę o dzień, zwiększa licznik o jeden i przetwarza aktywne projekty regionalne opisane w [systemie inwestycji](INFRASTRUCTURE_INVESTMENTS.md). Lista zmienionych regionów obejmuje zakończone projekty; sam postęp nie przebudowuje mapy. Błędne polecenie i ponowna inicjalizacja są odrzucane bez zmiany poprzedniego stanu. Krok nie zależy od czasu rzeczywistego. [Zegar symulacji](SIMULATION_CLOCK.md) zarządza pauzą, pięcioma poziomami tempa i osobnym przewijaniem do inwestycji. Niezależnie od trybu zegar zleca wyłącznie pełne dni; projekty z tą samą datą ukończenia są rozliczane atomowo w jednym kroku.

Każdy wynik polecenia zawiera `success`, `error`, `step_index` i `changed_region_ids` typu `Array[String]`, także przy odrzuceniu. Przed inicjalizacją polecenia zwracają `ERR_UNCONFIGURED`; niepoprawne polecenie po inicjalizacji zwraca `ERR_INVALID_PARAMETER`. Niepoprawny typ katalogu również skutkuje `ERR_INVALID_PARAMETER` i nie blokuje kolejnej próby inicjalizacji.

`WorldStateReader` dostarcza odczyt wartości domenowych, kopię listy identyfikatorów oraz wyniki agregacji. Istniejące obiekty domenowe mają publiczne właściwości tylko do odczytu. Agregacja korzysta z hierarchii `WorldState`, zatrzymuje się na aktywnych jednostkach i pokazuje niekompletność danych, gdy brakuje populacji albo pokrycia. UI otrzymuje czytnik, a `main.gd` składa zależności. Wynik zmiany regionów może być przekazany przez sygnał `regions_changed`; pusta lista nie odświeża mapy ani panelu.

Panel, legenda i choroplety czytają bieżącą populację z tego samego czytnika. Dane historyczne opisujące pochodzenie pozostają w katalogu. Gdy wartość odbiega od bazowego pomiaru, panel oznacza ją jako stan symulacji, a legenda nie przypisuje jej daty GUS. Wartości pochodne udziału i gęstości korzystają z bieżącej populacji. Przy braku pełnego agregatu udział kraju nie jest wyświetlany.

Silnik udostępnia `export_save_state()` i kontrolowane, atomowe `restore_save_state()` dla serializacji dynamicznego stanu. Geometria, siatki, zaznaczenie, kamera i LOD nie należą do symulacji; widok jest osobnym fragmentem pliku. Zob. [format zapisów](SAVE_GAME.md).

Uruchom test niezależny od mapy:

```sh
godot --headless --path . --script res://tests/simulation/run_simulation_tests.gd
```

Przykładowy pomiar headless Godot 4.8 na lokalnym komputerze, w mikrosekundach:

| Aktywne regiony | Inicjalizacja | 1000 kroków | Agregacja |
| --- | ---: | ---: | ---: |
| 16 | 177 | 980 | 16 |
| 380 | 3704 | 964 | 353 |
| 1000 | 10066 | 1345 | 1445 |

Są to pojedyncze pomiary syntetyczne. Neutralny krok nie reprezentuje kosztu przyszłych systemów gospodarczych ani demograficznych.

Monthly regional migration is prepared from the candidate state after infrastructure completions, then validated with all other step effects before one atomic world-state replacement. See [REGIONAL_MIGRATION.md](REGIONAL_MIGRATION.md).

Warstwa **Zmiana ludności** korzysta z istniejących danych zamknięcia miesiąca. `WorldStateReader.get_last_population_period()` udostępnia daty porównania na podstawie daty końcowej i liczby rozliczonych dni, a `get_last_region_migration()` udostępnia liczebność na otwarciu i zamknięciu. Prezentacja aktualizuje się na `month_closed` również przy zerowym saldzie migracji i nie tworzy drugiej historii populacji.
