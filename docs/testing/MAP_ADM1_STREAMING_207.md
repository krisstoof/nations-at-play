# Strumieniowanie ADM1 w tle · #207

## Zakres

Mapa wybiera państwa ADM1 przecinające widoczny prostokąt poszerzony o 5%. Wątek roboczy odczytuje pliki offline, sprawdza SHA-256 i proweniencję, dekoduje siatki oraz przygotowuje struktury hit-testu i sąsiedztwa granic. Główny wątek tworzy widoki regionów i siatki granic etapami. Do atomowej aktywacji szczegółów pozostaje widoczny i wybieralny obrys ADM0.

Zmiana widoku lub trybu warstwy podnosi generację żądania. Wynik z poprzedniej generacji jest odrzucany. Powtórne żądanie tego samego zestawu państw nie duplikuje pracy. Przy presji pamięci zwalniany jest najmniej używany kraj spoza bieżącego widoku i bieżącego wyboru. Po zwolnieniu wraca jego render i hit-test ADM0. Brak lub błąd fragmentu emituje ostrzeżenie i zachowuje ADM0.

Budżet cache wynosi 128 MiB. Rozliczenie rezydentne szacuje koszt jako czterokrotność pliku geometrii, dwukrotność pliku siatek, dwukrotność zdekodowanych buforów siatek oraz 16 bajtów na wierzchołek granic ADM1. Szczyt pakietu dodaje szacowane kopie tymczasowe. Rezerwacja przed odczytem używa sześciokrotności pliku geometrii i dziesięciokrotności pliku siatek. Są to szacunki licznika cache. Nie mierzą dokładnego RSS procesu ani VRAM. Test Niemiec potwierdza, że rezerwacja przekroczyła zmierzony szczyt tego pakietu.

Odcinek budowania widoków na klatkę ma cel 3 ms, a granice są grupowane i wysyłane porcjami do 2048 wierzchołków. Pojedynczy widok regionu może przekroczyć cel odcinka, ponieważ jego utworzenia nie da się przerwać w połowie. Diagnostyka raportuje najdłuższe rzeczywiste wywołanie przetwarzania strumienia.

## Testy i zachowanie

Test `tests/data/run_composite_map_runtime_tests.gd` działa na wygenerowanym pakiecie Europy PRG 2025 i sprawdza, że:

- ADM0 pozostaje renderowany i wybieralny podczas pracy wątku.
- powtórne żądania oraz zmiana warstwy nie duplikują kolejki.
- szybki wyjazd kamery unieważnia wynik, a powrót rozpoczyna świeże ładowanie.
- zapis silnika i zegara wykonany podczas doczytywania odpowiada zapisowi po jego zakończeniu.
- dziesięć powrotów do odwiedzonego kraju trafia do cache bez przyrostu jego rozliczenia.
- presja bajtowa usuwa ADM1 i odtwarza ADM0.
- brak geometrii zgłasza błąd i zachowuje ADM0.
- rezerwacja obejmuje zmierzony szczyt przygotowania pakietu, a najdłuższy odcinek pozostaje poniżej 16,7 ms.

Probe wyeksportowanego PCK w `tests/exported_pck_probe.gd` również czeka na gotowość Niemiec. Najpierw sprawdza kliknięcie ADM0 podczas oczekiwania, a po aktywacji paczki wybór Berlina na poziomie ADM1.

Trzy uruchomienia tego testu wykazały następujące wartości dla Niemiec.

| Miernik | Mediana | Zakres |
|---|---:|---:|
| Czas samego żądania w głównym wątku | 1,770 ms | 1,720–1,822 ms |
| Oczekiwanie na pierwsze skuteczne ADM1 | 216,674 ms | 216,006–216,802 ms |
| Klatki do gotowości ADM1 | 30 | 30–30 |
| Najdłuższy odcinek pracy strumienia na klatkę | 3,654 ms | 3,571–3,856 ms |
| Mediana dziesięciu ciepłych powrotów w jednym przebiegu | 0,762 ms | 0,720–0,842 ms |

Ładunek rezydentny Niemiec wyniósł 4 530 120 B, a szczyt przygotowania 7 919 452 B. Rezerwacja przed odczytem wyniosła 10 918 912 B. Trzy przebiegi zachowały tę samą opłatę rezydentną przez dziesięć powrotów. W każdym teście zapis symulacji i zegara przed oraz po ładowaniu był identyczny.

## Trasa wydajnościowa

Trasa używa sześciu zapisanych widoków od Europy przez Polskę i wybrzeże do Tatr oraz Sudetów. Wykonano po trzy powtórzenia przy 1600×900 i 1920×1080 na Godot 4.8, OpenGL Compatibility, AMD Ryzen 9 8940HX i NVIDIA GeForce RTX 5060 Laptop GPU. Każdy punkt miał 180 klatek rozgrzewki, 60 klatek stabilizacji i 1 s pomiaru.

| Rozdzielczość | Rekordy | Mediana średniego FPS | Mediana P95 klatki | Mediana P99 klatki | Maksymalny synchroniczny czas do pierwszego renderu | Klatki powyżej 16 ms / 50 ms |
|---|---:|---:|---:|---:|---:|---:|
| 1600×900 | 18 | 145,139 | 7,015 ms | 7,440 ms | 7,039 ms | 0 / 0 |
| 1920×1080 | 18 | 145,071 | 6,998 ms | 7,273 ms | 6,980 ms | 0 / 0 |

Przy pierwszym wejściu w Zalew Wiślany po stabilizacji były gotowe cztery paczki państw. Przy następnym widoku wybrzeża cache zawierał siedem paczek. Szczyt rozliczenia cache na trasie wyniósł 45 588 795 B, a rozliczenie rezydentne na końcu trasy wyniosło 34 148 630 B. Najdłuższy odcinek przetwarzania strumienia wyniósł 6,198 ms przy 1600×900 i 7,192 ms przy 1920×1080. Żadna zmierzona klatka nie przekroczyła 16 ms.

To profil ukierunkowany na doczytywanie, z pomiarem trwającym 1 s na punkt. Nie zastępuje pełnego protokołu #28, w którym punkt trwa 8,5 s. Nie wykonano porównania bazowej rewizji, testu na słabszym sprzęcie ani pomiaru całkowitego working set procesu. Stabilna liczba FPS w tabeli nie opisuje czasu oczekiwania na gotowość nowego szczegółu. Ten osobny czas wyniósł około 217 ms w teście runtime.

## Powtórzenie

Test integracyjny i pozostałe celowane testy uruchamia runner projektu.

```powershell
.\.venv\Scripts\python.exe tools/run_tests.py --suite tests/data/run_composite_map_runtime_tests.gd --suite tests/map/run_map_lod_tests.gd --suite tests/map/run_region_selection_tests.gd --suite tests/map/run_map_profile_argument_tests.gd
```

Trzy wyniki testu runtime zapisano w [adm1-runtime-3runs.jsonl](../../artifacts/pr-207-adm1-streaming/adm1-runtime-3runs.jsonl). Surowa trasa 1600×900 jest w [map-route-1600-3repeats.jsonl](../../artifacts/pr-207-adm1-streaming/map-route-1600-3repeats.jsonl), a 1920×1080 w [map-route-1920-3repeats.jsonl](../../artifacts/pr-207-adm1-streaming/map-route-1920-3repeats.jsonl).

`Godot --headless` zgłosił brak możliwości zapisu do `user://logs/godot.log`, ale test runtime zakończył się wynikiem PASS. Profil graficzny zgłosił brak katalogu cache shaderów w `user://`. Oba ostrzeżenia dotyczą lokalizacji użytkownika Godota i nie zmieniły kodu wyjścia testów.
