# Warsztat programisty

## Start z repozytorium

W katalogu głównym użyj Godota 4.8 i Pythona 3.12. Pracuj w środowisku wirtualnym. W PowerShell aktywuj je przez `.venv\\Scripts\\Activate.ps1`, na Linuksie przez `. .venv/bin/activate`.

~~~sh
python -m venv .venv
~~~

Po aktywacji uruchom:

~~~sh
python -m pip install -r tools/gis/requirements.txt
python tools/gis/import_prg.py --download --adm1-only
godot --headless --path . --editor --import --quit
godot --headless --path . --quit-after 120
godot --path .
~~~

Sprawdź w logu komunikat `Map load:`. Opcja ADM1 generuje 16 województw. Powiaty wymagają osobnego archiwum TERC zgodnego z [instrukcją GIS](https://github.com/krisstoof/nations-at-play/blob/main/tools/gis/README.md). Dane wygenerowane lokalnie pozostają poza repozytorium.

## Gdzie wprowadzać zmiany

- [Model świata](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/WORLD_DOMAIN_MODEL.md) rozdziela dane geograficzne od stanu gry. Do identyfikacji używaj stałych ID regionów.
- [Silnik symulacji](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/SIMULATION_CORE.md) przyjmuje polecenia. [Zegar](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/SIMULATION_CLOCK.md) steruje wykonaniem kolejnych dni. Logika symulacji pozostaje niezależna od liczby klatek.
- [Interfejs](https://github.com/krisstoof/nations-at-play/blob/main/docs/architecture/GAME_HUD.md) odczytuje wyniki. Po zmianie stanu sprawdź odczyt starego zapisu i opisz zgodność.

## Szybka regresja

~~~sh
godot --headless --path . --script res://tests/simulation/run_economy_tests.gd
godot --headless --path . --script res://tests/simulation/run_migration_tests.gd
godot --headless --path . --script res://tests/simulation/run_save_game_tests.gd
~~~

Przed PR przeczytaj [AGENTS.md](https://github.com/krisstoof/nations-at-play/blob/main/AGENTS.md), zadanie i jego kryteria. Podaj wykonane komendy, wynik, zakres danych i ograniczenia. Źródła i daty danych opisuje [ATTRIBUTIONS.md](https://github.com/krisstoof/nations-at-play/blob/main/ATTRIBUTIONS.md).

---

[Start](Home.md) · [Kampania](Pierwsza-kampania.md) · [Symulacja](Symulacja.md) · [Wydania](Wydania.md) · [Rozwój](Rozwoj.md) · [Pomoc](Pomoc.md)
