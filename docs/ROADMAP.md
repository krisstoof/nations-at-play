# Roadmap — Nations at Play

[GDD](GDD.md) opisuje decyzje projektowe. [Plan wydań #52](https://github.com/krisstoof/nations-at-play/issues/52) określa kolejność prac i terminy przeglądów. Wersje są celami roboczymi. Odbiór wymaga raportu z SHA, wersją silnika, scenariuszem, wynikami, ograniczeniami i zgodnością zapisów.

## Założenia
Celem jest geopolityczna strategia na **prawdziwej Ziemi z wyborem dowolnego państwa**. Docelowo gracz przechodzi z globu do administracyjnego widoku 2D. Mieszkańcy i siły zbrojne reprezentowani są liczbami, a rozkazy wykonują systemy symulacji i autonomiczne instytucje / dowódcy.

### Reguły produktu
- [Wspólne zasady rządzenia](architecture/COUNTRY_GOVERNANCE.md) obowiązują gracza i AI. Wybór partii dotyczy tylko systemu partyjnego. Reguła utraty władzy, kompetencje i cykl wyborczy zależą od profilu kraju.
- Gracz podejmuje decyzje na poziomie regionów, a nie pojedynczych osób.
- Wysoka czytelność mapy, szybkie przesuwanie i płynne przełączanie poziomów szczegółowości.
- Faktyczna geografia oraz podział administracyjny jako **stan początkowy**; data odniesienia danych musi być jawna.
- Własność, kontrola i granice polityczne mogą ulegać zmianie w trakcie symulacji.
- Bez kopiowania map Google i bez obciążania publicznych serwerów kafelków w grze.

## M0 — Fundament (pierwsze kroki)
- [ ] Sprecyzować MVP i dokument modelu regionu, czasu, populacji i decyzji.
- [ ] Wybrać granice administracyjne Polski (województwa), rok i licencję.
- [ ] Przygotować pipeline GeoJSON → dane gry.
- [ ] Skonfigurować prosty test uruchomienia projektu.

**Gotowe, gdy:** dane wejściowe i format mapy są powtarzalne, a projekt otwiera się w Godot 4.

## M1 — Mapa Polski (pierwszy demonstrator)
- [ ] Renderować 16 województw, rzeczywiste linie graniczne.
- [ ] Kamera: zoom, przesuwanie, ograniczenia.
- [ ] Hit testing i zaznaczenie województwa.
- [ ] Nazwy / etykiety zależne od zoomu.
- [ ] Panel regionu: nazwa, populacja, liczba mieszkańców.
- [ ] Tryby widoku: administracyjny i ludność.
- [ ] Umożliwić dodawanie kompletnych pakietów ADM1 dla kolejnych państw.

**Gotowe, gdy:** można płynnie obejrzeć Polskę, kliknąć dowolne województwo i odczytać zagregowaną liczbę mieszkańców z jawnie opisanej wersji danych.

## M2 — Pierwsza grywalna pętla
- [x] Model symulacji oddzielony od GUI.
- [x] Pauza, prędkości i dzienny/miesięczny krok symulacji.
- [x] Zlecenie inwestycji w regionie z kosztem, czasem wykonania i efektem (zob. [architektura](architecture/INFRASTRUCTURE_INVESTMENTS.md)).
- [x] Zmiany populacji / migracje w prostym modelu.
- [x] Podstawowe zależności gospodarcze.
- [x] Zapis i wczytanie stanu gry (wersjonowany format `.napsave`; zob. [architekturę zapisów](architecture/SAVE_GAME.md)).

**Gotowe, gdy:** gracz może wydać decyzję w wybranym województwie, uruchomić czas, zaobserwować skutek i zapisać rozgrywkę.

**Weryfikacja:** headless test pętli M2 odtwarza tę samą pełną symulację przez 180 dni przed i po zapisie, również przy odwrotnej kolejności rejestracji regionów. Wspólny runner testów oraz macierz akceptacji znajdują się w [docs/testing/TESTING.md](testing/TESTING.md). Zestaw podstawowy działa offline; produkcyjne dane GIS i benchmarki są opcjonalne.

**Odbiór v0.1.0** pozostaje otwarty w [#53](https://github.com/krisstoof/nations-at-play/issues/53). Po integracji [#21](https://github.com/krisstoof/nations-at-play/issues/21) sprawdzamy pojedynczy koszt i efekt inwestycji po odczycie, uszkodzony zapis, kamerę i legendę w dwóch rozdzielczościach. Do odbioru potrzebne są również samodzielna sesja gracza przez 30 minut, eksport Windows poza edytorem oraz opis kompilacji, źródeł, licencji i ograniczeń.

## M2.2 — Przebudowa interfejsu · v0.1.2

Kolejność z [planu wydań #52](https://github.com/krisstoof/nations-at-play/issues/52): #117 → #118 → #119; #120 może przebiegać niezależnie.

- [x] [#117](https://github.com/krisstoof/nations-at-play/issues/117) · P0 · Trzy poziomy prędkości i skala mapy
- [x] [#118](https://github.com/krisstoof/nations-at-play/issues/118) · P0 · Zwijane informacje oraz osobne okno akcji regionu
- [x] [#119](https://github.com/krisstoof/nations-at-play/issues/119) · P1 · Centralna lista aktywnych inwestycji
- [x] [#120](https://github.com/krisstoof/nations-at-play/issues/120) · P1 · Nazwy państw i poziomy widoku mapy przy oddaleniu
- [x] [#85](https://github.com/krisstoof/nations-at-play/issues/85) · P1 · Ekran startowy i menu pauzy
- [x] [#86](https://github.com/krisstoof/nations-at-play/issues/86) · P1 · Rozbudowana lista zapisów i rotacja autozapisów
- [x] [#87](https://github.com/krisstoof/nations-at-play/issues/87) · P1 · Ustawienia grafiki, mapy, sterowania i automatycznych pauz

## M2.3 — Grywalność Polski · v0.1.3

Realizacja: #107 → #161 → #165 → #121 → #108 → #109 → #110 → #162 → #111 → #112. M2.3 zachowuje jeden dobrowolny program. Pomiar postępu #109, problemy regionalne #110 i zamknięte okresy #111 posłużą później do rozliczenia obietnic. Bez wyborów i kar politycznych.

Uwaga właściciela: ranking w obecnym stanie gry nie zwiększa grywalności ani istotnie nie wpływa na decyzje. Zachowujemy #107 jako fundament #108–#111, a użyteczność ponownie oceniamy w #112. Nie rozszerzamy #107 o nowe mechaniki gospodarcze, rekomendacje inwestycyjne, sztuczne wskaźniki ani dodatkowe panele.

- [x] [#107](https://github.com/krisstoof/nations-at-play/issues/107) · P1 · Ranking i porównanie województw
- [x] [#161](https://github.com/krisstoof/nations-at-play/issues/161) · P1 · Wyjaśnienie zerowych przepływów na podstawie zamkniętego miesiąca
- [x] [#165](https://github.com/krisstoof/nations-at-play/issues/165) · P1 · Spontaniczna migracja i naturalne fluktuacje ludności
- [x] [#121](https://github.com/krisstoof/nations-at-play/issues/121) · P1 · Anulowanie aktywnej inwestycji i częściowy zwrot
- [x] [#108](https://github.com/krisstoof/nations-at-play/issues/108) · P1 · Koszty utrzymania i bilans środków
- [x] [#109](https://github.com/krisstoof/nations-at-play/issues/109) · P1 · Opcjonalne programy rozwoju
- [x] [#110](https://github.com/krisstoof/nations-at-play/issues/110) · P1 · Sygnały problemów regionalnych
- [ ] [#162](https://github.com/krisstoof/nations-at-play/issues/162) · P1 · Doradca z PR [#171](https://github.com/krisstoof/nations-at-play/pull/171) scalony; ręczne porównanie dwóch priorytetów i wyjaśnienie kompromisu pozostają niezweryfikowane
- [x] [#111](https://github.com/krisstoof/nations-at-play/issues/111) · P1 · Roczny raport państwa
- [x] [#150](https://github.com/krisstoof/nations-at-play/issues/150) · P2 · Dolny panel zarządzania regionem, PR [#173](https://github.com/krisstoof/nations-at-play/pull/173)
- [ ] [#112](https://github.com/krisstoof/nations-at-play/issues/112) · P0 · Odbiór grywalności Polski; automatyczne dowody w raporcie, ręczne kryterium sesji 30 min niezaliczone
- [x] [#180](https://github.com/krisstoof/nations-at-play/issues/180) · P1 · Napraw pionowe przewijanie tabeli regionów

Wydanie [v0.1.3](https://github.com/krisstoof/nations-at-play/releases/tag/v0.1.3) jest dostępne. Otwarte pola przy #112 i #162 oznaczają braki w próbach z graczem. Oba zgłoszenia zamknięto na GitHubie. Ankieta #112: sesja 15–29 min, grywalność 3/10, brak chęci rozpoczęcia kolejnej kampanii; próg 30 minut nie został osiągnięty. Doradca z #171 działa, lecz ankieta nie potwierdza porównania dwóch priorytetów ani wyjaśnienia kompromisu. Szczegółowe dowody automatyczne i jawne luki ręczne są w [raporcie odbioru Polski](testing/PLAYABILITY_POLAND_112.md) oraz [baseline.json](../artifacts/pr-112-playability/baseline.json); test doradcy: [run_region_comparison_tests.gd](../tests/ui/run_region_comparison_tests.gd). Dla #174 zachowujemy bazowe wartości A w baseline bez zmian domyślnych parametrów.

## M3 — Europa i kampania wielopaństwowa · v0.2.0

| Wersja | Zadania | Co sprawdzamy |
|---|---|---|
| v0.2.0-alpha.1 | [#22](https://github.com/krisstoof/nations-at-play/issues/22) i [#28](https://github.com/krisstoof/nations-at-play/issues/28) | Gracz wskazuje europejskie państwo do podglądu nawet przy braku ADM1. Zoom odsłania dostępne poziomy. Import zachowuje lokalne identyfikatory i daty granic. Mierzymy czas kroku, FPS i RAM dla Polski i Europy. |
| v0.2.0-alpha.2 | [#23](https://github.com/krisstoof/nations-at-play/issues/23), [#24](https://github.com/krisstoof/nations-at-play/issues/24), [#25](https://github.com/krisstoof/nations-at-play/issues/25) | Zmiana kontroli zachowuje granice źródłowe. Gracz widzi skutki decyzji wewnętrznej i odpowiedź na ofertę dyplomatyczną. |
| v0.2.0 | [#26](https://github.com/krisstoof/nations-at-play/issues/26), [#27](https://github.com/krisstoof/nations-at-play/issues/27), [#28](https://github.com/krisstoof/nations-at-play/issues/28) i odbiór [#54](https://github.com/krisstoof/nations-at-play/issues/54) | AI podejmuje decyzję, dowódca realizuje delegowany cel, a kontrola i zobowiązania przetrwają zapis. Porównujemy wyniki na tej samej konfiguracji. |

Pierwszy import obejmuje Europę. Pełne kryteria [#22](https://github.com/krisstoof/nations-at-play/issues/22) i [#28](https://github.com/krisstoof/nations-at-play/issues/28) sprawdzamy osobno, w tym ładowanie danych dużego świata na żądanie. Odbiór [#54](https://github.com/krisstoof/nations-at-play/issues/54) wymaga zaakceptowanego M2. Glob i pełne pokrycie świata należą do M11.

W #24 rozróżniamy zadowolenie, ocenę rządu, zaufanie i stabilność. Sprawdzamy przeciwstawne reakcje dwóch grup. Przed #54 integrujemy też trzy typy projektów [#104](https://github.com/krisstoof/nations-at-play/issues/104) → [#105](https://github.com/krisstoof/nations-at-play/issues/105) → [#106](https://github.com/krisstoof/nations-at-play/issues/106) i odbiór Polski [#112](https://github.com/krisstoof/nations-at-play/issues/112).

### Decyzje i administracja

- **M3.** [#210](https://github.com/krisstoof/nations-at-play/issues/210) upraszcza widok wyceny i udostępnia skutki oraz wyliczenia na żądanie. T21 łączymy z #183, #176 i #54. W #26 wykonawca przestrzega limitu. W #205 brak systemu partyjnego odróżniamy od braku danych.
- **M6.** [#211](https://github.com/krisstoof/nations-at-play/issues/211) obsługuje lokalne procedury i utratę władzy (T19). [#212](https://github.com/krisstoof/nations-at-play/issues/212) porównuje delegowanie tego samego celu w małym i dużym kraju (T20). Oba zadania wchodzą do odbioru #62.
- **M9–M12.** #65 sprawdza te same reguły w AI. #66 mierzy obowiązkowe czynności oddzielnie od zaglądania w szczegóły. #67 potwierdza pełną kampanię dla każdego kraju. #68 obejmuje T01–T21.

### Mapa Europy i przygotowanie do skali świata

Po [#22](https://github.com/krisstoof/nations-at-play/issues/22) i pomiarach z PR [#204](https://github.com/krisstoof/nations-at-play/pull/204) prowadzimy dwie ścieżki. [Plan mapy świata](architecture/WORLD_MAP.md) opisuje skalę, pomiary i granice zakresu.

- **Mapa strategiczna.** [#219](https://github.com/krisstoof/nations-at-play/issues/219) upraszcza wspólne granice ADM0 i ADM1. Po oddaleniu mapa pokazuje państwa, po zbliżeniu dostępne regiony ADM1. Polska zachowuje 16 województw. #220–#222 rozszerzają pokrycie ADM1, a #88 porządkuje nazwy regionów i stolic.
- **Wygląd.** [#151](https://github.com/krisstoof/nations-at-play/issues/151) Hel i Mierzeja Wiślana → [#191](https://github.com/krisstoof/nations-at-play/issues/191) rzeźba terenu → [#192](https://github.com/krisstoof/nations-at-play/issues/192) główne rzeki i wybrane jeziora → [#193](https://github.com/krisstoof/nations-at-play/issues/193) delikatne pasma górskie → [#195](https://github.com/krisstoof/nations-at-play/issues/195) integracja. W M3 warstwy uzupełniają trzy istniejące tryby mapy.
- **Dane offline.** [#205](https://github.com/krisstoof/nations-at-play/issues/205) katalog państw → [#206](https://github.com/krisstoof/nations-at-play/issues/206) binarne fragmenty geometrii → [#207](https://github.com/krisstoof/nations-at-play/issues/207) doczytywanie w tle i limit pamięci. Po [#205](https://github.com/krisstoof/nations-at-play/issues/205) zaczynamy próbki do [#208](https://github.com/krisstoof/nations-at-play/issues/208) dla Polski, Niemiec, Japonii, USA, Indonezji i Monako. Po [#207](https://github.com/krisstoof/nations-at-play/issues/207) kończymy pomiary. Pilotaż nie włącza dodatkowych kampanii w wydaniu europejskim.
- **Statystyki M3.** [#226](https://github.com/krisstoof/nations-at-play/issues/226) rozszerza odczyt na wiele datowanych zestawów, zaczynając od ludności ADM0 i zgodnych poziomów ADM1 Niemiec, Czech i Słowacji. Produkcja, status pokrycia i dostępność kampanii pozostają osobnymi danymi. Pierwsza partia i jej luki są opisane w [rejestrze statystyk](data/EUROPE_POPULATION_2025.md).
- **Odbiór.** [#28](https://github.com/krisstoof/nations-at-play/issues/28) mierzy koszty kolejnych warstw i przejść. [#54](https://github.com/krisstoof/nations-at-play/issues/54) sprawdza Europę, zgodność zapisów i raport skalowania. Cel 3–5 GB geografii offline i pułap planistyczny 8 GB dotyczą świata. M3 dostarcza prognozę z zakresem niepewności.

## M3.1 — Pierwsza kadencja · v0.2.1

Po #54 sprawdzamy na Polsce, czy program wyborczy zmienia decyzje gracza. Konfigurator #128 wykorzystuje katalog #205. W T18 po wyborze państwa i trybu gracz wybiera partię, potwierdza jedyną dostępną albo przechodzi bez partii do programu. Kreator zależy od uprawnień. Poza Polską na tym etapie wystarczają profile testowe. Mapa i przeszukiwalna lista prowadzą do tego samego państwa i pokazują dostępne tryby. Kampania polityczna będzie domyślna w obsługiwanych scenariuszach. Sandbox zachowa dobrowolne cele i zgodność ze starszymi zapisami.

- [ ] [#128](https://github.com/krisstoof/nations-at-play/issues/128) · P0 · Konfigurator nowej kampanii i wybór państwa
- [ ] [#129](https://github.com/krisstoof/nations-at-play/issues/129) · P0 · Model fikcyjnych partii i poparcia w kraju
- [ ] [#130](https://github.com/krisstoof/nations-at-play/issues/130) · P0 · Wybór istniejącej partii i porównanie elektoratów
- [ ] [#131](https://github.com/krisstoof/nations-at-play/issues/131) · P0 · Kreator własnej partii i określanie poglądów
- [ ] [#132](https://github.com/krisstoof/nations-at-play/issues/132) · P0 · Program wyborczy i zatwierdzenie obietnic
- [ ] [#133](https://github.com/krisstoof/nations-at-play/issues/133) · P0 · Kadencja, kalendarz wyborczy i zapis kampanii
- [ ] [#134](https://github.com/krisstoof/nations-at-play/issues/134) · P0 · Wpływ obietnic i warunków życia na zaufanie i poparcie
- [ ] [#135](https://github.com/krisstoof/nations-at-play/issues/135) · P1 · Sondaże i historia poparcia
- [ ] [#136](https://github.com/krisstoof/nations-at-play/issues/136) · P0 · Uproszczone wybory krajowe
- [ ] [#137](https://github.com/krisstoof/nations-at-play/issues/137) · P0 · Kolejna kadencja lub zakończenie kampanii
- [ ] [#138](https://github.com/krisstoof/nations-at-play/issues/138) · P1 · Podsumowanie rządów i historia kadencji
- [ ] [#139](https://github.com/krisstoof/nations-at-play/issues/139) · P0 · Odbiór „Pierwszej kadencji” w Polsce

**Odbiór przed M4.** W próbach T13–T15 porównujemy wygraną mimo częściowego wykonania programu i porażkę mimo spełnienia obietnic. Powtarzamy głosowanie po odczycie, sprawdzamy drugą kadencję oraz zakończenie kampanii. W T18 powtarzamy konfigurację na profilach z wieloma partiami, jedną partią, bez partii oraz z niepełnymi danymi. W osobnej sesji gracz wyjaśnia wynik i ocenia, czy chce grać dalej.

## M4 — Produkcja i finanse · v0.3.0

Po zbilansowaniu zasobów i towarów ([#55](https://github.com/krisstoof/nations-at-play/issues/55)) obliczamy energię, przyłącza i transport ([#56](https://github.com/krisstoof/nations-at-play/issues/56)), a następnie zatrudnienie, płace i wynik producentów ([#57](https://github.com/krisstoof/nations-at-play/issues/57)). Po [#55](https://github.com/krisstoof/nations-at-play/issues/55) można równolegle wdrożyć budżet, podatki, inflację i dług ([#58](https://github.com/krisstoof/nations-at-play/issues/58)). Łączymy finanse z wynikiem producentów przed strefami ekonomicznymi i inwestorami ([#59](https://github.com/krisstoof/nations-at-play/issues/59)).

**Odbiór [#60](https://github.com/krisstoof/nations-at-play/issues/60).** Gracz porównuje prognozę dla śląskiej kopalni z wynikiem po uruchomieniu produkcji i sprzedaży. Może wyjaśnić różnicę za pomocą kosztów i przychodów. Porównujemy rentowność z wykonaniem obietnicy zatrudnienia i oceną wyborców. W #58 dodajemy cele podatkowe i związane z długiem.

## M5 — Ludność, miasta i praca · v0.4.0

**Odbiór [#61](https://github.com/krisstoof/nations-at-play/issues/61).** W programie rozwoju regionu ADM1 gracz odróżnia wzrost zatrudnienia od spadku bezrobocia wskutek wyjazdów. Sprawdzamy kompletność danych, budżety miast i agregację bez podwójnego liczenia mieszkańców. Grupy ludności zastępują testowe grupy wyborców. Na wynik wpływają ich preferencje i udział w głosowaniu.

## M6 — Rząd i administracja · v0.5.0

**Odbiór [#62](https://github.com/krisstoof/nations-at-play/issues/62).** Rozwijamy wybory z M3.1 o ordynacje, progi, mandaty, opozycję, koalicje, wotum nieufności i wybory przedterminowe. W polskim scenariuszu o dalszej grze decyduje możliwość utworzenia rządu. Inne profile stosują własne warunki utrzymania władzy. Gracz negocjuje koalicję i przeprowadza reformę szkolnictwa. Można prześledzić głosowanie, finansowanie oraz realizację obietnic.

## M7 — Handel i dyplomacja · v0.6.0

**Odbiór [#63](https://github.com/krisstoof/nations-at-play/issues/63).** Gracz zawiera kontrakt eksportowy ze Śląska, reaguje na zakłócenie dostaw i ocenia wpływ cen, ceł, rezerw oraz zaufania partnera. Sprawdzamy reakcje wyborców na ceny i zatrudnienie.

## M8 — Konflikty i pokój · v0.7.0

**Odbiór [#64](https://github.com/krisstoof/nations-at-play/issues/64).** Szef rządu podejmuje decyzje o obronie i kosztach działań. Sprawdzamy pauzę przy ataku, głosowanie w sprawie pomocy sojusznikowi i regionalne skutki pokoju oraz wpływ kosztów wojny i bezpieczeństwa na poparcie.

## M9 — AI państw · v0.8.0

**Odbiór [#65](https://github.com/krisstoof/nations-at-play/issues/65).** W 20-letniej symulacji bez ingerencji gracza analizujemy roczne plany państw, ciągłość strategii i reakcje na zagrożenia. Po zmianie władzy sprawdzamy zmianę priorytetów rządzących przy zachowaniu umów państwa. Wynik kampanii musi dać się wyjaśnić na podstawie decyzji i dostępnych informacji. Porównujemy stan świata przy identycznym ziarnie i rozkazach dla różnych tras kamery (część symulacyjna T17).

## M10 — Interfejs i historia kampanii · v0.9.0

**Odbiór [#66](https://github.com/krisstoof/nations-at-play/issues/66).** Podczas pierwszych 30 minut gracz wybiera działanie, odczytuje jego skutki i po przerwie odnajduje sprawy wymagające uwagi. Sprawdzamy wprowadzenie, historię kampanii i legendę poza mapą.

## M11 — Świat i glob · v0.10.0-beta.1

**Odbiór [#67](https://github.com/krisstoof/nations-at-play/issues/67).** Gracz może objąć rządy w każdym państwie świata. Z mapy lub listy przechodzi do lokalnej kampanii. Dla każdego państwa sprawdzamy rozpoczęcie kampanii politycznej, decyzję, upływ czasu, zapis i odczyt (T16). Sprawdzamy też zgodność wyboru partii oraz zasad utrzymania władzy z profilem (T18–T19). Powtarzamy pilotaż #208 i test #65 na globalnej paczce offline, w tym przejścia glob ↔ 2D i zmianę kontynentu (T17). Prognozę rozmiaru zastępujemy pomiarem. Weryfikujemy zasięg, wydajność, lokalne nazewnictwo, daty i licencje źródeł. Brak danych pozostaje odróżnialny od zera.

## M12 — Kandydat do premiery · v1.0.0-rc.1 → v1.0.0

**Odbiór [#68](https://github.com/krisstoof/nations-at-play/issues/68).** Porównujemy wydanie ze 150 bazowymi decyzjami GDD i późniejszymi uzupełnieniami. Dokumentujemy odroczenia i ryzyka, sprawdzamy role, cele, warunki przegranej, kampanię swobodną, zapis i paczkę Windows. Po regresji i rozliczeniu błędów blokujących właściciel podejmuje osobną decyzję o publikacji.

## Zasoby / ryzyka
- Nierówna jakość i szczegółowość granic między państwami, różne daty danych.
- Populacja wg granic administracyjnych ≠ populacja w siatce (odmienne lata i niepewność).
- Duże zbiory wymagają preprocessing, uproszczeń geometrii i streamingu.
- Licencje / atrybucje źródeł (szczególnie OSM ODbL, WorldPop i inne warunki specyficzne dla zbioru).
- Nie zakładać dostępności ani automatycznej redystrybucji zewnętrznych danych w repo.

Szczegóły i kryteria akceptacji: [GitHub Issues](https://github.com/krisstoof/nations-at-play/issues).
