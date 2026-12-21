# Wydania Nations at Play

[Plan #52](https://github.com/krisstoof/nations-at-play/issues/52) obejmuje M2–M12. Przeglądy gotowości nie publikują wydań. M3 ma dwie alfy w ramach jednego etapu, M12 obejmuje RC i 1.0. Terminy M2–M4 pochodzą z planu. Etapy bez ustalonego dnia nie mają daty.

## Milestones

Plan synchronizacji obejmuje M2.3 „Grywalność Polski” (#107–#112 i #121) oraz M3.1 „Pierwsza kadencja” (#128–#139). Oba etapy pozostają bez daty. Odbiór M3.1 po #54 opisuje [#139](https://github.com/krisstoof/nations-at-play/issues/139).

Po scaleniu zmiany tools/release/milestones.py do main workflow „Synchronizuj milestones” tworzy brakujące etapy i przypisuje wskazane zadania, także ukończone. #52 jest wspólnym indeksem i pozostaje bez przypisania. Skrypt nie przenosi zadań z innych etapów, nie otwiera ponownie zamkniętych etapów i zachowuje ręcznie ustawione terminy spoza poprzedniego planu. Dla aktywnych etapów aktualizuje poprzednie daty M2 i M3 oraz pusty termin M4 zgodnie z #52. Konflikty wymagają przeglądu logu. Ponowienie jest bezpieczne.

W Actions można uruchomić podgląd ręcznie na main. Pole apply włącza zapis z uprawnieniem issues: write. Alternatywnie po zalogowaniu w GitHub CLI uruchom z katalogu repozytorium:

~~~sh
python tools/release/milestones.py
python tools/release/milestones.py --apply
~~~

## Windows x64 · prototyp Polski

1. Po odbiorze #21 i zgodnie z #53 wybierz w Actions „Windows x64 - package or draft”, Run workflow, main. Podaj np. v0.1.0. Pierwszą próbę wykonaj bez draft. Identyfikator wersji jest nazwą kandydata, a SHA w BUILD.txt wskazuje rzeczywisty kod.
2. Pobierz artefakt z przebiegu (14 dni). Rozpakuj zewnętrzne archiwum. Porównaj wynik Get-FileHash dla wewnętrznego ZIP z SHA256SUMS. Rozpakuj grę do nowego folderu. Pliki exe i pck muszą pozostać razem.
3. Na Windows bez edytora sprawdź start, 16 województw, dane ludności, kamerę, legendę i koszt inwestycji po zapisie oraz odczycie. Zapisz wyniki w #53. Sprawdź atrybucje, licencje danych, moduły szablonu i zasady dystrybucji kodu gry. Paczka jest niepodpisana.
4. Zaznaczenie draft przy kolejnym uruchomieniu tworzy wyłącznie szkic GitHub Release z nowo zbudowaną paczką. Workflow wymaga wolnego tagu. Wersje alpha, beta i rc dostają oznaczenie prerelease. Istniejącego wydania nie nadpisujemy.
5. Sprawdź SHA, sumę kontrolną oraz uruchom dokładnie paczkę ze szkicu. Uzupełnij opis zmian, znane ograniczenia i kompatybilność zapisów. Dopiero po akceptacji ręcznie opublikuj wydanie. Jeśli testy nie przejdą, pozostaw szkic bez publikacji. Poprawkę wydaj pod nowym numerem. Zachowaj poprzednią działającą paczkę i kopię zapisów.

## Zakres automatyzacji

Runner używa Pythona 3.12, importera PRG z kontrolą sumy, Godota 4.8 stable i szablonów z [oficjalnego wydania](https://github.com/godotengine/godot-builds/releases/tag/4.8-stable). Pobiera mapę ADM1 bez opcjonalnego TERC/ADM2. Awaria pobierania lub walidacji blokuje paczkę. Przed M3 dostosuj dane i kontrolę startu do scenariusza Europy.

Na czystym runnerze preset z tools/release/windows.cfg jest kopiowany do ignorowanego export_presets.cfg. Nie zastępuj własnych presetów lokalnie. Eksport sprawdza start PCK pod Linuksem, testy mapy i ludności na danych syntetycznych oraz zestawy domeny i symulacji. Ręczna weryfikacja EXE na Windows pozostaje częścią odbioru.

Budowanie ma wyłącznie odczyt zawartości repozytorium. Tylko osobny krok tworzenia szkicu ma uprawnienie contents: write. Workflow nie wymaga prywatnego tokenu ani automatycznego wypychania tagów.
