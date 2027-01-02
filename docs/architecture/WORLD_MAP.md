# Mapa świata i wybór państwa

**Plan z 28.12.2026 · M3–M11** · [GDD](../GDD.md) · [Roadmapa](../ROADMAP.md) · [Plan wydań #52](https://github.com/krisstoof/nations-at-play/issues/52)

Gracz wybiera dowolne państwo świata i obejmuje w nim rządy. Po rozpoczęciu kampanii może obejrzeć inny kontynent, a następnie wrócić do swojego regionu. Przesunięcie kamery nie zmienia państwa gracza, przebiegu symulacji ani zakresu jego uprawnień.

## Katalog tożsamości i pokrycia

Schemat, źródła, ID zachowane z mapy i bieżący raport dostępności opisuje [katalog krajów M3](COUNTRY_CATALOG.md). Rejestr działa bez wczytywania geometrii. Profile testowe pozostają poza paczką gry.

## Co oznacza grywalny kraj

| Etap | Co widzi i robi gracz | Jak sprawdzamy wynik |
|---|---|---|
| M3 | Ogląda Europę, wybiera kraj do podglądu i rozwija dostępne szczeble administracji. | Katalog wskazuje osobno geometrię, dane symulacji i dostępne tryby. Pilotaż poza Europą pozostaje poza scenariuszem wydania. |
| M3.1 | Wybiera kraj na mapie lub z przeszukiwalnej listy. Polska jest pierwszą pełną kampanią polityczną. | Obie drogi prowadzą do tego samego ID. Zmiana kraju usuwa niezgodne wybory partii i programu. Gracz poznaje przyczynę niedostępności trybu. |
| M11 | Wybiera dowolne państwo i program. Krok partii pojawia się tylko w systemie partyjnym. Może też wybrać grę swobodną. | Każdy kraj przechodzi test uruchomienia kampanii, decyzji, upływu czasu, zapisu i odczytu. Podgląd ani sam sandbox nie spełniają tego kryterium. |

W [profilu rządów](COUNTRY_GOVERNANCE.md) jedna partia oznacza potwierdzenie jedynej opcji, a potwierdzony brak systemu partyjnego pozwala przejść prosto do programu. Nieznany profil pozostaje luką w danych. Brak niższego szczebla administracji nie określa systemu politycznego.

Katalog porównujemy z niezależnym, datowanym wykazem państw. Raport wymienia brakujące pozycje, terytoria zależne i spory oraz dokumentuje przyjętą klasyfikację. Nie wyznaczamy mianownika pokrycia wyłącznie na podstawie udanych importów.

- Kraj, jednostka administracyjna i fragment geometrii mają odrębne identyfikatory. Zachowujemy lokalne nazwy, typy, rodziców i odwzorowanie na wersjonowane źródła. Właściciel, kontroler i spór należą do stanu kampanii.
- Najdokładniejszy wybieralny poziom to ADM1. W Polsce jest to 16 województw, a w innych krajach odpowiadają mu lokalne jednostki. Przy braku zweryfikowanych danych ADM1 pozostaje ADM0. Rozróżniamy brak szczebla, brak danych i potwierdzoną wartość zero.
- Mikropaństwo da się wskazać z listy bez zmiany jego granic. Zaznaczenie regionu, kraj gracza i środek kamery mają osobne pola. Zapis przechowuje stan i stabilne ID, bez kopii siatek i pamięci podręcznej.

## Skala, geometria i wybrzeża

Poziom szczegółowości (LOD) dobieramy do lokalnej skali w metrach na piksel i zmierzonego odchylenia na ekranie. Poniższe zakresy to propozycje tolerancji upraszczania wektorów. Nie określają dokładności pomiaru źródłowego ani rozmiaru komórki rastra. Numery dotyczą docelowych widoków, istniejące nazwy LOD importerów pozostają lokalne.

| Widok | Tolerancja do prób | Co zachować |
|---|---:|---|
| 0 · Glob | 10–25 km | Kontynenty, rozpoznawalne państwa i dostęp do małych krajów |
| 1 · Kontynent | 2–5 km | Granice państw, główne wyspy i cieśniny |
| 2 · Państwo | 250–500 m | Obrys kraju, regiony, główne wody |
| 3 · Region | 50–100 m | Wspólne krawędzie, zatoki i podziały lokalne |
| 4 · Wybrane detale wybrzeża | 5–15 m | Wąskie pasy lądu i przejścia wodne tam, gdzie pozwala źródło |

W [próbie referencyjnej](../../artifacts/pr-28-map-performance/map-route-cold-cache-1920.jsonl) okno 1920×1080 daje obszar mapy 1600×836. Dla tej konfiguracji skala projekcji wynosi około 6006 / zoom m/px. Obecne 24× daje ok. 250 m/px. Cel do testów to ok. 63 m/px (96×), a 31 m/px (192×) pozostaje opcją. Przy zmianie projekcji lub rozmiaru okna przeliczamy skalę lokalnie. Sprawdzamy oba kierunki przejścia z histerezą, aby detal nie migotał wokół progu.

W #219 importer uzgadnia węzły na stykach państw i regionów, a następnie upraszcza każdą wspólną krawędź raz w EPSG:3035. Oba pierścienie używają tej samej linii w przeciwnych kierunkach. Widok ADM0 Polski używa sumy 16 powierzchni ADM1. Wypełnienie, zaznaczenie i trafienia korzystają z tych samych wielokątów. Zmieniane odcinki mierzymy co 25 m w obu kierunkach i do wyniku dodajemy do 12,5 m na odstęp między próbkami. Limit odchylenia to 125 m, czyli około pół piksela przy referencyjnym maksymalnym zbliżeniu 24×. Limit różnicy powierzchni pokrycia wynosi 0,1 m² i uwzględnia błąd numeryczny operacji na całym kontynencie.

W #151 porównujemy dane wejściowe, uproszczenie, triangulację, maskę wody, końcowy obraz i kliknięcia dla Półwyspu Helskiego i Mierzei Wiślanej. Granica prawna może obejmować wodę. Linię brzegu wyznacza osobna warstwa fizyczna. Uproszczenie wspólnych krawędzi w #219 pozostawia zewnętrzne brzegi i otwartą wodę bez przesuwania linii lądu, chroniąc także kanał przez mierzeję. Weryfikujemy topologię danych oraz widoczność w skali pozwalającej rozróżnić obiekt.

## Jak ograniczamy koszt mapy offline

1. **[Katalog i import #205](https://github.com/krisstoof/nations-at-play/issues/205).** Zachowujemy oryginały poza eksportem. Dla każdej warstwy rejestrujemy źródło, datę, wersję, CRS, zakres pokrycia, atrybucję i prawa do redystrybucji. Wymianę globalną opieramy na współrzędnych geograficznych z jawną kolejnością osi. Europejski EPSG:3035 pozostaje projekcją regionalną. Testujemy lokalne początki współrzędnych, bieguny i szwy przy 180°.
2. **Pakiet offline.** #219 używa dotychczasowych produktów JSON. Eksperyment z pakietem binarnym pozostaje zawieszony do wyników pomiaru #28 i pilotażu #208. [#206](https://github.com/krisstoof/nations-at-play/issues/206)
3. **[Doczytywanie #207](https://github.com/krisstoof/nations-at-play/issues/207).** W tle wczytujemy widoczny obszar z marginesem. Do gotowości szczegółów pozostaje spójny widok ogólny. Odrzucamy spóźnione wyniki, ograniczamy pracę głównego wątku na klatkę i zwalniamy nieużywane zasoby według budżetu w bajtach. Uwzględniamy także bufory tymczasowe. Uszkodzenie fragmentu sygnalizujemy i zachowujemy dostępny poziom ogólny.
4. **Symulacja.** Wszystkie państwa pozostają aktywne niezależnie od kamery. Dopuszczalne uproszczenie procesów lokalnych z GDD 9.12 wynika z reguł symulacji. Wczytanie lub usunięcie geometrii nie inicjuje zdarzeń ani ponownego rozliczenia handlu, demografii czy zobowiązań.

Runtime wyznacza paczki ADM1 z widocznego prostokąta i marginesu 5%. Jeden wątek odczytuje oraz weryfikuje sumy kontrolne, dekoduje siatki, przygotowuje hit-test i granice. Zmiana widoku lub warstwy zwiększa generację żądania, więc spóźniona paczka nie zastąpi aktualnego widoku. Na głównym wątku widoki regionów i siatki granic powstają w odcinkach klatkowych. ADM0 pozostaje renderowany i wybieralny aż do atomowej podmiany całego kraju. Błąd paczki utrzymuje ADM0.

Obie ścieżki odczytu stosują `Adm1PackageValidator`. Weryfikują pochodzenie i identyfikatory geometrii, zgodność zbioru regionów z indeksem, `reconciliation.after_reconciliation`, poprawność coverage, różnicę symetryczną do 0,1 m² oraz odległość Hausdorffa do 125 m. Odczyt zapisu unieważnia oczekujące żądania i ponownie zgłasza przywrócony widok. Przebudowa renderera zwiększa generację danych, zwalnia staging, pakiety i kopie geometrii hit testera, a także zeruje kolejkę, sygnaturę, cache oraz liczniki poprzedniego buildu. Wynik starego workera jest odrzucany przed instalacją i nie obciąża liczników nowego zestawu danych.

Budżet podręczny wynosi 128 MiB. Rozliczenie bajtowe szacuje pamięć geometrii, hit-testu, siatek CPU/GPU, granic, obrysów zaznaczenia i kopii tymczasowych. Zwalnianie obejmuje obrysy i liczniki pierścieni najmniej ostatnio używanego kraju spoza widoku i zaznaczenia. Na mapę wraca jego ADM0. Zmiana zaznaczenia, zwolnienie pakietu lub zwiększenie budżetu ponownie kolejkuje zablokowane żądania widocznych krajów. Diagnostyka udostępnia rozmiar i szczyt cache, kolejkę, trafienia, zwolnienia, odrzucone wyniki, błędy oraz czas pracy obu wątków. Wyniki i ograniczenia pomiaru dla #207 opisuje [profil strumieniowania ADM1](../testing/MAP_ADM1_STREAMING_207.md).

W M3 delikatny relief, główne rzeki, charakterystyczne jeziora oraz etykiety regionów i stolic uzupełniają trzy istniejące tryby mapy. Wspólna warstwa hydrografii korzysta z danych Natural Earth i lokalnego zbioru BDOT10k dla Mazur. W trybie administracyjnym najważniejsze rzeki pojawiają się przy skali do 4500 m na piksel, a kolejne regionalne rzeki dochodzą przy 2500 m na piksel. Jeziora są dobierane według rozmiaru. Tryb terenu może wcześniej pokazać rzeki i wybrane jeziora regionalne. Tryb analityczny ogranicza duże wypełnienia jezior. Hydrografia jest rysowana nad lądem i reliefem, pod granicami, zaznaczeniem i etykietami. Nie zmienia geometrii regionów ani symulacji. Późniejsze sieci transportowe obejmują połączenia strategiczne.

## Budżet do zweryfikowania

Jednostki dziesiętne (1 GB = 1000 MB). Poniższe wartości dotyczą zainstalowanych danych geografii całego świata. Nie obejmują archiwów źródłowych, kodu, muzyki ani zapisów. Pełny PCK i rozmiar pobierania raportujemy osobno.

| Warstwa | Przedział roboczy (MB) | Sposób ograniczenia kosztu |
|---|---:|---|
| Glob i państwa | 30–80 | Uproszczone obrysy |
| Regiony ADM1 | 100–250 | Wspólne krawędzie |
| Linia brzegowa | 150–400 | Wysoki detal tylko miejscowo |
| Hydrografia | 150–400 | Linie rzek i powierzchnie zbiorników |
| Rzeźba terenu | 300–1000 | Kafle 500–1000 m z poziomami oddalenia |
| Miasta, stolice i nazwy | 30–100 | Indeks przestrzenny i priorytety |
| Drogi i kolej | 150–500 | Sieć strategiczna |
| **Suma skrajnych wariantów** | **910–2730** | Bez podwójnego liczenia zasobów wspólnych |

Cel to **3–5 GB**, z pułapem planistycznym **8 GB**. Mniejszy rozmiar przy pełnym pokryciu jest korzystny. Suma zakresów wyznacza scenariusze do prób, a nie prognozę statystyczną. Jeżeli pomiar przekroczy cel, identyfikujemy dominującą warstwę i porównujemy lżejszy wariant bez cichego usuwania krajów.

| Miernik | Cel dla wersji globalnej | Metoda |
|---|---|---|
| RAM mapy / VRAM mapy | 500–1000 MB / 256–512 MB | Osobno zasoby mapy, bufory, alokacje Godota i szczyt procesu. Brak licznika oznaczyć jako brak pomiaru. |
| RAM całej gry | do 4 GB | Szczyt procesu również podczas przejść i odczytu |
| Gotowość mapy | poniżej 5 s | Od utworzenia sceny do interaktywnej mapy |
| Start kampanii | poniżej 10 s | Od zatwierdzenia konfiguracji do pierwszej dostępnej decyzji |
| Płynność | co najmniej 60 FPS bez widocznych zatrzymań | Mediana, p95, p99 i najdłuższa klatka, także podczas pierwszego wejścia w LOD |

### Jak zweryfikować założenia

- [Baza #204](../testing/MAP_PERFORMANCE_28.md) dla 1920×1080 daje medianę ładowania 7,64 s i około 124/400 ms synchronicznej pracy przy pierwszym wejściu w kolejne LOD. Wynik około 144 FPS po rozgrzaniu nie obejmuje tych skoków. [PCK #203](https://github.com/krisstoof/nations-at-play/pull/203) ma 87,5 MB dla całej paczki gry. Nie mnożymy tej liczby przez liczbę państw.
- [Pilotaż #208](https://github.com/krisstoof/nations-at-play/issues/208) obejmuje Polskę (wybrzeże), Niemcy (wspólna granica), Japonię (wyspy), USA (duży obszar i Alaska), Indonezję (archipelag) i Monako (mikropaństwo). Dla każdej warstwy podaj pokrycie, liczbę jednostek, wierzchołków i fragmentów, rozmiar przed i po kompresji oraz przyrost eksportu. Szacuj koszt wektorów według złożoności, rastrów według powierzchni i rozdzielczości. Ujawnij braki i niepewność.
- [Profil #28](https://github.com/krisstoof/nations-at-play/issues/28) zachowuje pierwotną trasę. Dodaj ujęcia brzegów, szybkie zmiany skali i co najmniej 10 powrotów między obszarami. Porównaj pustą i rozgrzaną pamięć podręczną, warstwy włączone i wyłączone, 1600×900 i 1920×1080. Wykonaj min. trzy przebiegi na konfigurację, podaj medianę i rozrzut. Zbadaj regresje ponad 10%. Rozdziel czas klatki, czas do pokazania detali i krok symulacji. Podaj sprzęt referencyjny oraz wynik na słabszym sprzęcie lub jawny brak próby.
- W M9 i M11 porównaj te same kroki z identycznym ziarnem i rozkazami przy nieruchomej i ruchomej kamerze, również po zapisie podczas doczytywania. Zweryfikuj AI, stan ludności, gospodarki, kontroli, umów i liczbę rozliczeń. [Odbiór #67](https://github.com/krisstoof/nations-at-play/issues/67) powtarza próby na pełnym świecie offline oraz sprawdza zachowanie środka widoku, wyboru i warstwy przy przejściu glob ↔ 2D.
