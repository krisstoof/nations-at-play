# Pomoc i zgłoszenia

| Objaw | Co sprawdzić |
|---|---|
| Brak mapy po sklonowaniu | Repozytorium pomija wygenerowaną geometrię. Wykonaj [import ADM1](Rozwoj.md). |
| Są województwa, brakuje powiatów | Sprawdź, czy import objął TERC. Przy kompletnych danych przybliż mapę do około 4×. |
| Mapa się nie przesuwa | Zacznij przeciąganie prawym lub środkowym przyciskiem nad mapą. Sprawdź, czy problem występuje także po zwinięciu panelu. |
| Po wczytaniu nic się nie zmienia | Wznów czas. Pauza po odczycie jest zamierzona. |
| Nie widzę ukończonej inwestycji | Otwórz **Dziennik** przyciskiem na górnym pasku lub J. Wyczyść filtry; przycisk powiadomienia otwiera dokładny raport także wtedy, gdy aktywne kryteria go ukrywały. |
| Skrót J wpisuje się do wyszukiwarki | Skrót jest wyłączony, gdy fokus ma pole tekstowe. Kliknij mapę lub inną kontrolkę i użyj J, aby przełączyć dziennik. |
| Nie można przewinąć do wydarzenia | Przycisk jest dostępny, gdy kraj ma aktywną inwestycję. Pokaż raport ukończenia albo rozpocznij projekt. |
| Przewijanie do inwestycji zatrzymało się | To może oznaczać ukończenie wszystkich zleceń z tej samej daty, utratę fokusu, ręczne zatrzymanie albo błąd kroku. Sprawdź datę i raporty inwestycji. |
| Koszt pojawił się od razu, produkcja jeszcze nie wzrosła | Koszt rozlicza się przy akceptacji. Sprawdź pozostały czas projektu i kolejny dzień po zakończeniu. |
| Zapis nie daje się wczytać | Zachowaj plik i kopię zapasową. Zapisz dokładny komunikat, wersję gry i identyfikator scenariusza. |

## Zgłoszenie błędu

Najpierw sprawdź [otwarte zgłoszenia](https://github.com/krisstoof/nations-at-play/issues). Jeśli problem jest nowy, [utwórz zgłoszenie](https://github.com/krisstoof/nations-at-play/issues/new) i podaj:

1. Wersję lub SHA, system, wersję Godota i sposób uruchomienia.
2. Scenariusz, region, datę w grze i wariant danych ADM1 lub ADM2.
3. Najkrótszą sekwencję kroków, oczekiwany wynik i to, co się stało.
4. Czy błąd występuje po ponownym wczytaniu. Przy błędach mapy podaj skalę i rozdzielczość.

Usuń dane osobiste i lokalne ścieżki z logów. Do publicznego zgłoszenia najlepiej dołączyć reprodukcję na nowej kampanii.

---

[Start](Home.md) · [Kampania](Pierwsza-kampania.md) · [Symulacja](Symulacja.md) · [Wydania](Wydania.md) · [Rozwój](Rozwoj.md) · [Pomoc](Pomoc.md)
