# Nations at Play

> **Jak korzystać z GDD w repozytorium**
> Rozdział 03 rozwija 150 bazowych decyzji projektowych. Rozdziały 04, 06 i 08 opisują stan po PR #49, ówczesną kolejność prac i pierwotne zadanie #20. Zapis i odczyt są już w `main`. Bieżące etapy opisuje [roadmapa](ROADMAP.md), a kolejność wydań i kryteria odbioru określa [plan #52](https://github.com/krisstoof/nations-at-play/issues/52).

**Dokument projektu gry · wydanie 1.3 · 28 grudnia 2026**
Projekt jednoosobowej strategii geopolitycznej na PC. Podstawa wydania to 150 odpowiedzi właściciela w dziesięciu etapach i przegląd repozytorium po PR #49. Wersja 1.1 aktualizuje decyzje o roli gracza i warunku porażki zgodnie z koncepcją kadencji. Wersja 1.2 precyzuje wybór państwa, zasięg świata i niezależność symulacji od kamery. Wersja 1.3 określa zasady rządzenia w różnych państwach i zakres delegacji.

> „Po pierwszych 30 minutach mam wciąż ochotę zobaczyć rezultaty kolejnych decyzji. Gra wciąga.”

## 01 · Co ma przyciągnąć gracza

**Jak wyglądałby kraj pod moimi rządami?** Gracz wybiera współczesne państwo, rozpoznaje problem na mapie, zleca działanie i obserwuje jego skutki. Przy następnej decyzji ma już własną historię sukcesów, kosztów i niedotrzymanych obietnic.

### Wspólne zasady dla każdego państwa

**Najpierw wybierasz kraj. Partię wybierasz tylko w systemie partyjnym.** W systemie wielopartyjnym wybierasz jedną z dostępnych partii lub tworzysz własną, jeśli kraj na to pozwala. W jednopartyjnym potwierdzasz jedyną dostępną partię. Bez systemu partyjnego przechodzisz od razu do priorytetów rządu. Wyborów i długości kadencji nie wyprowadzamy z liczby partii.

Gracz ustala cel i granice działania. Administracja prowadzi sprawy rutynowe, a symulacja rozlicza skutki. Koszt, czas, korzyść i istotne ryzyko widać przed decyzją. Wpływ na grupy oraz szczegółowe wyliczenia są dostępne na żądanie. [Zasady rządzenia](architecture/COUNTRY_GOVERNANCE.md) opisują profile krajów, wyjątki i kryteria prostoty obsługi.

### Pierwsza kampania polityczna · Polska w M3.1

1. **Wybierz partię.** Po wskazaniu Polski wybierz jedną z fikcyjnych partii lub załóż własną. Nadaj jej nazwę, kolor i symbol. Określ poglądy gospodarcze i społeczne, rolę państwa oraz stosunek do polityki zagranicznej, migracji i ekologii. Porównaj elektoraty. Gra pokazuje, które poglądy już wpływają na symulację.
2. **Wybierz program.** Zestaw kilka mierzalnych obietnic. Sprawdź sytuację wyjściową, obszar, jednostkę, cel i termin. Po zatwierdzeniu programu obejmujesz rządy bez wyborów wstępnych. Anulowanie inwestycji nie usuwa publicznego zobowiązania.
3. **Rządź i reaguj.** Na przykład po wzroście kosztów utrzymania zdecyduj, czy rozwijać najuboższe regiony kosztem obiecanego bilansu. Raport pokazuje zmianę warunków życia i postęp każdej obietnicy, także częściowy. Sondaż pozwala sprawdzić, które grupy zmieniły zdanie i dlaczego.
4. **Sprawdź wynik wyborów.** Możesz zachować władzę mimo niedotrzymania części obietnic lub stracić ją mimo realizacji programu. O wyniku decydują preferencje wyborców. Po reelekcji wybierasz kolejny program tej samej partii. Brak kolejnej kadencji kończy kampanię i otwiera podsumowanie rządów.

Pierwszy pełny scenariusz to Polska. Kampania polityczna jest domyślna tam, gdzie są dane scenariusza. W grze swobodnej (sandbox) gracz prowadzi państwo z opcjonalnymi celami i może kontynuować po zmianie rządu. Starsze zapisy bez trybu pozostają grą swobodną.

**Decyzje właściciela** zebrano w rozdziale 03. Numer w obrębie sekcji odpowiada numerowi pytania. To zapis sensu odpowiedzi, z zachowaniem wyjątków i wskazaniem nierozstrzygniętych kwestii. Rozdział 04 opisuje stan repozytorium. Przebieg sesji, rozwiązania techniczne, kolejność prac i testy są propozycją wdrożenia. Dokument nie poświadcza wykonania funkcji ani zaliczenia testów.

## 02 · Pierwsze 30 minut

Proponowana sesja testowa dla polskiego prototypu. Podane minuty dotyczą czasu gracza. Zegar świata można przyspieszać. Do próby wystarczą dwa województwa z różnymi prognozami i budżet pozwalający wybrać na początek jeden projekt.

| Czas | Co robi gracz | Co powinna pokazać gra |
|---|---|---|
| 0–5 min | Wybiera opcjonalne wprowadzenie lub samodzielny start. Przesuwa mapę, klika województwo i zmienia warstwę. | Panel szczegółów zachowuje wybór. Legenda zajmuje własne miejsce. |
| 5–10 min | Porównuje dwie lokalizacje dla takiej samej inwestycji. | Koszt, czas i przewidywana zmiana dziennej produkcji oraz wpływów. Przy brakach danych widzi przyczynę braku prognozy. |
| 10–15 min | Wybiera region i zatwierdza zlecenie. | Spadek dostępnego budżetu, rezerwacja zasobów, termin oraz informacja, kiedy oczekiwać efektu. |
| 15–22 min | Przyspiesza czas. Sprawdza postęp, zapisuje i wczytuje kampanię. | Ten sam stan zlecenia. Po zakończeniu krótki komunikat prowadzi do wyniku. |
| 22–30 min | Porównuje prognozę z pierwszym rozliczeniem uwzględniającym inwestycję. Wraca do drugiego regionu. | Widać efekt wybranego projektu i co wynikało z innych zmian. Gracz ma podstawę do kolejnej decyzji. |

**Próba grywalności.** Po pierwszej inwestycji prowadzący przestaje podpowiadać. Zapisuje, czy gracz sam otworzył następną decyzję, jaki efekt chciał zobaczyć i czy potrafił wyjaśnić zmianę budżetu. Po 30 minutach proponuje zakończenie sesji. Najważniejsza jest dobrowolna chęć dalszej gry i konkretny powód. Same kliknięcia ani czas spędzony na szukaniu opcji nie potwierdzają sukcesu.

### Wnioski po wydaniu M2 · v0.1.0

Pierwsza sesja trwała 30–59 minut. Gracz łatwo znalazł inwestycję i rozumiał prognozę. Po ukończeniu prac widział wzrost infrastruktury, ale nie potrafił wyjaśnić zmiany finansów. Po pół godzinie miał poczucie, że widział już wszystko. To obserwacja z jednej sesji.

Każdą istotną decyzję projektujemy tak, żeby gracz mógł odpowiedzieć na pięć pytań.

1. Co przewiduję przed zatwierdzeniem, ile zapłacę i kiedy zobaczę rezultat?
2. Jak sprawdzę postęp i pozostały czas?
3. Skąd dowiem się o zakończeniu, przerwaniu lub niepowodzeniu?
4. Co zmieniło się względem stanu sprzed decyzji i w jakich jednostkach?
5. Którą zmianę spowodowała decyzja, jakie były inne przyczyny i co mogę zrobić dalej?

**Próba odbiorowa.** Zleć projekt, przejdź do innego województwa i przyspiesz czas. Po zniknięciu komunikatu odszukaj wynik bez przeglądania wszystkich paneli. Wyjaśnij różnicę między produkcją, podatkami i kwotą dostępną na inwestycje. Porównaj stan po odczycie z przebiegiem ciągłym. W osobnej sesji po 30 minutach zapytaj gracza, czy chce podjąć kolejną decyzję i dlaczego.

Zakres prac i priorytety zawiera [plan #52](https://github.com/krisstoof/nations-at-play/issues/52). Powyższe kryteria dotyczą projektowania i odbioru kolejnych zmian.

## 03 · Rejestr decyzji projektowych

### 1. Wizja i tożsamość

1. Inspiracje obejmują zarządzanie państwem i ekspansję z Europa Universalis, gospodarkę i społeczeństwo z Victoria 3, geopolitykę z Power & Revolution i reformy z Democracy 4.
2. W kampanii gracz sprawuje władzę zgodnie z kompetencjami urzędu. W systemie partyjnym kieruje też wybraną partią. W sandboxie prowadzi państwo mimo zmian władz.
3. Docelowo gracz może objąć rządy w dowolnym istniejącym państwie świata. Wybiera je na mapie lub z listy. Przed zatwierdzeniem widzi dostępne tryby. Podgląd innego kraju w trakcie kampanii nie zmienia państwa gracza.
4. Realia współczesne.
5. Kampania bez limitu lat.
6. Realizm 4/5. Zachowujemy rzeczywiste ograniczenia i następstwa decyzji. Rutynowe wykonanie można delegować także dla wielu regionów naraz.
7. Gracz ma swobodę inicjowania decyzji. Obowiązują wybrane później reguły finansowania i zatwierdzania.
8. Można ustalać budżet resortu, program krajowy, zadanie regionalne i połączenie miast oraz delegować pracę. Ręczne rysowanie trasy wymaga uzgodnienia z 2.8.
9. Najważniejsze są potęga gospodarcza, sprawne państwo i obserwowanie skutków decyzji.
10. Państwa realizują własne interesy, powstają i upadają.
11. Kampania rozlicza program lub priorytety rządu. W systemach kadencyjnych każda kadencja ma swój program. Sandbox zachowuje opcjonalne cele gracza i cele sytuacyjne.
12. W kampanii politycznej definitywna utrata możliwości dalszego rządzenia kończy grę. Gracz poznaje lokalną regułę przed startem i przyczynę po rozstrzygnięciu. Pozostałe możliwe warunki porażki zależne od roli (utrata całego terytorium, bankructwo, rozpad) wymagają osobnego projektu.
13. Czas ciągły z aktywną pauzą i regulacją prędkości.
14. Odbiorcy to miłośnicy ekonomii, realistycznych symulatorów i geopolityki.
15. Gracz sprawdza, jak wyglądałby świat pod jego rządami.

### 2. Świat i mapa

1. Rola i związane z nią warunki przegranej są wybierane przed kampanią.
2. W docelowej grze inwestycja może ruszyć na kredyt z późniejszymi konsekwencjami.
3. Mapa Europy pokazuje państwa przy oddaleniu, a dostępne regiony ADM1 po zbliżeniu.
4. Docelowo cały świat jest dostępny offline. Glob przechodzi przy zbliżeniu w płaską mapę z zachowaniem środka widoku, zaznaczenia i aktywnej warstwy. Szczegóły widocznego obszaru gra doczytuje niezależnie od wybranego państwa.
5. Najniższą jednostką wyboru i bezpośredniego zarządzania jest ADM1. W Polsce kampania obejmuje 16 województw.
6. Zachowujemy lokalne szczeble i nazwy administracyjne. Przy braku zweryfikowanego podziału ADM1 mapa pokazuje całe państwo. Dostępność kampanii ma osobne kryteria. Odróżniamy brak szczebla, brak danych i wartość zero.
7. Miasto jest punktem orientacyjnym, węzłem przewozów, ośrodkiem pracy i usług, ma własny budżet i zabudowę mogącą przekraczać granice.
8. Gracz zatwierdza trasę proponowaną między wybranymi miastami albo deleguje osiągnięcie celu podróży.
9. Priorytetowe warstwy to gęstość zaludnienia, bezrobocie i produkcja regionalna.
10. Koszt inwestycji zależy od terenu, zabudowy i ceny gruntu.
11. Początkowy podział administracyjny pozostaje stały w zwykłym zarządzaniu.
12. Granica nowego państwa zależy od decyzji lub wydarzenia.
13. Spór terytorialny ma oznaczenie i szczegóły po kliknięciu.
14. Suwak czasu pozwala ocenić zmiany po inwestycji.
15. Kliknięcie i zaznaczenie obszaru otwierają dostęp do inwestycji i mobilizacji.

### 3. Ludność i społeczeństwo

1. Samorządy lokalne realizują cele przypisane przez decyzje dla regionu ADM1.
2. Zaznaczenie fragmentów obejmuje całe regiony ADM1 po potwierdzeniu listy.
3. Trzy grupy wieku obejmują wiek przedprodukcyjny, produkcyjny i poprodukcyjny.
4. Zachowania grup zależą od dochodów, oszczędności, kwalifikacji, wykształcenia, zawodu, branży, rodziny, zdrowia, języka, kultury, poglądów i warunków mieszkaniowych.
5. Regionalne wskaźniki urodzeń pozostają na poziomie początkowym.
6. Długość życia zależy od opieki zdrowotnej, zanieczyszczeń, pracy, ubóstwa, mieszkań, wieku, kryzysów i klęsk.
7. Mieszkańcy liczą się w miejscu zamieszkania, pracujący osobno w miejscu pracy.
8. Kolej wpływa na poszukiwanie pracy, dojazdy, mieszkania, dostęp do szkół i szpitali, zabudowę i przeprowadzki.
9. Głównym bodźcem migracji między regionami ADM1 jest dostępność pracy.
10. Migracje zagraniczne pokazujemy jako saldo kraju.
11. Brak mieszkań przy wzroście zatrudnienia podnosi ceny i czynsze, wydłuża dojazdy i pozostawia wakaty.
12. Pokazujemy średnią, medianę, odsetek gospodarstw bez środków na podstawowe potrzeby i mapę różnic między regionami ADM1.
13. Reakcje obejmują poparcie, protesty, strajki, zaufanie, migracje, pracę, wydatki, petycje i inicjatywy obywatelskie.
14. Historia obejmuje bilans urodzeń, zgonów i przepływów, porównanie roczników, kierunki przeprowadzek oraz oś decyzji i wydarzeń.
15. Pierwszy problem do rozwiązania to brak pracy w słabiej rozwijających się regionach.

### 4. Gospodarka i finanse

1. Praca w sąsiednim mieście to częściowy sukces. Ważne są też lokalne etaty.
2. Agregujemy zatrudnienie i produkcję według branży w powiecie.
3. Gracz wyznacza strefy preferencji podatkowych i negocjuje konkretne inwestycje.
4. Państwo zakłada przedsiębiorstwa wyłącznie w sektorach strategicznych.
5. Niedopasowanie kwalifikacji i niska płaca względem kosztu dojazdu utrudniają zatrudnienie.
6. Płace prywatne wynikają z lokalnej podaży pracy i popytu na pracowników.
7. Jedna ogólna skala podatkowa.
8. Samorządowa część podatku od wynagrodzeń jest dzielona w stałej proporcji między miejsce zamieszkania i pracy.
9. Pierwsze instrumenty to uzbrojenie gruntów, czasowe dopłaty do etatów i ulgi dla inwestorów.
10. Samorządy dostają dotacje celowe i współfinansowanie zgłaszanych projektów.
11. Budżet przypisuje kwoty programom i projektom.
12. Administracja organizuje finansowanie w limicie kosztów ustalonym przez gracza.
13. Jeden krajowy wskaźnik inflacji.
14. Po pięciu latach sprawdzamy lokalne etaty, odpływ ludności, wycofanie z rynku pracy, trwałość etatów po dopłatach i ich jednostkowy koszt publiczny.
15. Gracz rozwija najbardziej opłacalną produkcję w regionie.

### 5. Infrastruktura, surowce i produkcja

1. Opłacalność oznacza roczny zysk producentów po odjęciu kosztów.
2. Przy takim samym wsparciu wygrywa większy zysk, nawet przy mniejszej liczbie miejsc pracy.
3. W obrębie branży stosujemy zbiorczą kategorię produktu.
4. Przewaga wynika z wody, energii, kosztu i kwalifikacji pracy, zakładów, dostawców i technologii.
5. Koszt wydobycia rośnie wraz z wyczerpywaniem zasobu.
6. Łańcuch ma surowiec i wyrób końcowy, np. zboże i pieczywo.
7. Ceny krajowe wynikają z cen początkowych i inflacji.
8. Dostępne trasy drogowe, kolejowe i wodne określają czas i koszt dostawy.
9. Osobno planujemy drogę dojazdową, bocznicę i przyłącze energetyczne.
10. Kraj ma jedną cenę i bilans energii elektrycznej.
11. Sektory strategiczne to energia, wydobycie, transport i logistyka, wodociągi i odpady, telekomunikacja, żywność i leki. Dalszych sektorów nie nazwano.
12. Umowa inwestycyjna może określać liczbę i trwałość etatów, szkolenia mieszkańców i minimalną wartość inwestycji.
13. Firmy automatycznie wybierają dostawców, uwzględniając terminy i ryzyko przerw.
14. Utrzymanie infrastruktury generuje obowiązkowe stałe koszty. W M2.3 parametr balansu wynosi 1000 PLN dziennie za każdy punkt powyżej indeksu bazowego 25. To osobny koszt publiczny, niezależny od podatków, wpływów inwestycyjnych i kosztu budowy; brak środków nie tworzy długu ani degradacji.
15. Pierwsza próba przemysłowa obejmuje śląską kopalnię węgla.

### 6. Polityka i administracja

1. W polskim scenariuszu rozpoczęcie finansowanej z budżetu kopalni wymaga większości w rządzie.
2. Samorząd może postawić wiążące warunki.
3. W Polsce gracz sprawuje funkcję szefa rządu z ramienia wybranej lub utworzonej partii. W kraju bez systemu partyjnego obejmuje urząd bez wyboru partii.
4. Wspólna symulacja korzysta z lokalnych reguł kompetencji, autonomii i odpowiedzialności. Ten sam typ decyzji może wymagać zgody różnych organów.
5. Gracz proponuje zmianę, widzi wymaganą procedurę i jej wynik, w tym głosowanie, jeśli jest wymagane.
6. W systemie partyjnym działają fikcyjne partie o profilach odpowiadających krajowi. Kreator wymaga uprawnienia do założenia partii. Nowe i istniejące partie podlegają tym samym regułom.
7. Negocjacje koalicyjne obejmują ministerstwa, reformy, limity wydatków i zadłużenia oraz inwestycje regionalne.
8. W Polsce M3.1 rozstrzyga krajowe poparcie partii, a od M6 możliwość utworzenia rządu po podziale mandatów i negocjacjach. W pozostałych profilach obowiązuje właściwa procedura utrzymania władzy.
9. Na preferencje wpływają warunki życia, usługi publiczne, zgodność poglądów z programem oraz zaufanie związane z realizacją obietnic. Sam procent wykonania programu nie gwarantuje reelekcji.
10. Zadania otrzymują resorty bez symulacji osób na stanowiskach.
11. Tempo pracy urzędu zależy od liczby spraw na pracownika.
12. Nadzór obejmuje raporty kosztów i terminów, audyty, konflikty interesów, komisje parlamentarne oraz sądowe odwołania obywateli i samorządów.
13. Zmiana rządu zachowuje umowę na budowę kopalni do końca jej okresu.
14. Zysk kopalni i realizacja obietnicy zatrudnienia mają osobne oceny.
15. Pierwsza reforma to zwiększenie liczby nauczycieli i zmiana programu nauczania przy poparciu społecznym.

### 7. Dyplomacja i stosunki międzynarodowe

1. Eksport ogranicza popyt konkretnych osiągalnych odbiorców.
2. Niesprzedana produkcja trafia do magazynów. Do ich zapełnienia wydobycie trwa.
3. Sprzedaż bieżąca ma cenę światową, kontrakty własne stawki. Transport rozliczamy oddzielnie.
4. Cła, limity, wolny handel, kontrakty firm państwowych, rezerwy i wsparcie eksportu można prowadzić osobiście lub delegować.
5. Przy zagrożeniu strategicznej dostawy gra pokazuje alternatywne trasy do wyboru.
6. Relacje obejmują zaufanie, współpracę gospodarczą i bezpieczeństwo.
7. Umowy obejmują infrastrukturę, kwalifikacje zawodowe, naukę i technologię, podróże i pracę, nieagresję, obronę i klimat.
8. Państwo odpowiada na ofertę także kontrofertą.
9. O akceptacji decydują korzyść gospodarcza, bezpieczeństwo i zależność od importu.
10. Organizacje są fikcyjne i odpowiadają realiom scenariusza.
11. W polskim scenariuszu wieloletnie umowy obciążające budżet zatwierdza większość w rządzie. W innych profilach zgodę wydaje właściwy organ.
12. Nowy rząd może wyjść z umowy według jej warunków.
13. Sankcje zmieniają sprzedaż, zyski, braki, dostawców, trasy, koszty, zatrudnienie, reakcje wyborców obu stron i relacje z państwami trzecimi.
14. Pokojowe rozwiązania to negocjacje graniczne, mediacja, arbitraż i podział dochodów z zasobów.
15. Wybór przykładu powierzono asystentowi. Polska i Czechy oraz eksport węgla koleją to propozycja scenariusza. Liczby kontraktu pozostają robocze.

### 8. Konflikty i wojna

1. Mapa pokazuje obszar walk i faktyczną kontrolę regionów.
2. Partnerowi bez sojuszu można odmówić bez zerwania handlu, mediować, pomóc humanitarnie, przyjąć uchodźców, udzielić finansowania lub materiałów, wprowadzić sankcje albo negocjować sojusz.
3. W polskim scenariuszu parlament zatwierdza udział w wojnie po stronie sojusznika. Dla innych profili wymagana zgoda wynika z reguł kraju.
4. Atak na państwo gracza zatrzymuje czas do wyboru ogólnego celu.
5. Po zatwierdzeniu regionów ADM1 gracz określa łączną liczbę osób, administracja rozdziela powołania.
6. Prognoza mobilizacji obejmuje zatrudnienie branżowe, produkcję, usługi, koszt, czas, reakcje społeczne i umowy eksportowe.
7. Gracz zachowuje cel polityczny i warunki zakończenia wojny. Dowódcy kierują działaniami.
8. Region może mieć status spornego do rozstrzygnięcia.
9. Główne czynniki rozstrzygnięcia to liczebność, wyposażenie oraz gotowość i wyszkolenie.
10. Każdy region ma osobne zapasy.
11. Przy zmianie trasy wskutek konfliktu kontrakt obowiązuje, a dodatkowy koszt obciąża dostawcę.
12. Skutki cywilne obejmują straty i strukturę wieku, przesiedlenia, saldo migracji zagranicznej oraz dostęp do szkół i opieki zdrowotnej.
13. Pauzy wywołują wezwanie sojusznicze, rozszerzenie mobilizacji, utrata regionu, zagrożenie strategicznych dostaw i propozycja rozejmu.
14. Pokój może obejmować rozejm bez rozstrzygania granic, powrót do wcześniejszych granic lub ich zmianę, odszkodowania, odbudowę, gwarancje, handel i znoszenie sankcji.
15. Hipotetyczny scenariusz gry obejmuje obronę Polski przed rosyjską agresją i odparcie ataku przy granicy.

### 9. AI i symulacja świata

1. W scenariuszu obrony pełny sukces wymaga zarówno przywrócenia kontroli, jak i rozejmu.
2. Dowódcy wracają do rządu, gdy prognozowany koszt przekroczy jego limit.
3. Państwo ponownie ocenia zagrożoną umowę przez pryzmat zysków, bezpieczeństwa i zależności od dostaw.
4. Rządy różnią się priorytetami, skłonnością do ryzyka i ewentualną umową koalicyjną.
5. Po zmianie rządu pozostaje strategia państwa, zmieniają się bieżące priorytety.
6. AI ma te same raporty i szacunki co gracz w porównywalnej sytuacji.
7. Wyższa trudność oznacza lepsze planowanie przy identycznych zasadach gospodarki.
8. Plan rozwoju gospodarczego podlega ocenie przy każdym budżecie rocznym.
9. Delegowany rozwój regionu uwzględnia zysk producentów, koszt publiczny i usługi publiczne. Wagi pozostają otwarte.
10. Resort edukacji sam przesuwa środki w swoim budżecie, jeśli brakuje pieniędzy na nauczycieli.
11. Wydarzenia wynikają z warunków i działań. Brak niezależnych losowań kryzysów.
12. Wszystkie państwa pozostają aktywne. Symulacja może upraszczać procesy lokalne przy zachowaniu handlu, umów i demografii. Ruch kamery, poziom szczegółowości mapy i zwalnianie geometrii nie zmieniają przebiegu świata.
13. Wyjaśnienie decyzji zawiera główną przyczynę, argumenty za i przeciw oraz możliwe zmiany oferty.
14. Powtórzenie gry po wczytaniu może dać inne decyzje i zdarzenia na zasadzie doprecyzowanej w 10.1.
15. Po 20 latach bez gracza oczekujemy zwykle rozpoznawalnego, stabilnego świata z kilkoma ośrodkami siły.

### 10. Interfejs i grywalność

1. Po wczytaniu AI może losować wyłącznie między równie dobrymi decyzjami. Różnice wynikają z ich następstw.
2. Rzadka dominacja jednego państwa jest dopuszczalna, jeśli można odtworzyć jej przyczyny.
3. Opcjonalne wprowadzenie prowadzi do pierwszej inwestycji.
4. Domyślnie kolorowa mapa polityczna z osobnym kolorem każdego państwa.
5. Legenda zajmuje zwijany panel boczny poza powierzchnią mapy.
6. Wybór grupy przez Shift i kliknięcie, obrys myszą, nazwę albo filtr, np. próg bezrobocia.
7. Panel województwa oddziela informacje od działań. Zakładka Rozwój pokazuje Inwestycje w prostokątnym, klikalnym kafelku z ikoną i nazwą. Układ pozostawia miejsce na kolejne działania. Przy aktywnym zleceniu kafelek pokazuje typ, termin i postęp, a wspólne modalne okno nad mapą prowadzi do szczegółów oraz anulowania. Nagłówek panelu podaje bieżący bonus zatrudnienia. Samo wybranie regionu nie otwiera formularza.
8. Porównanie regionów ADM1 łączy tabelę sortowaną po zysku, koszcie i zatrudnieniu z kolorami i podpowiedziami na mapie.
9. Górny pasek pokazuje datę, dostępny budżet, sterowanie czasem, ludność, saldo budżetu oraz liczbę pilnych decyzji.
10. Prognoza kopalni od razu pokazuje koszt, czas, roczny zysk, etaty, wpływ na budżet i dostępność surowca.
11. Zwykły komunikat pojawia się na chwilę przy krawędzi mapy i pozostaje w dzienniku.
12. Podgląd wybranej daty zamraża symulację do powrotu do teraźniejszości.
13. Skróty klawiaturowe są konfigurowalne.
14. Przy wznowieniu gracz widzi skutki ostatnich decyzji i wyjątki wymagające reakcji. Może przejść od skrótu do konsekwencji dla grup i pełnych wyliczeń.
15. Po pół godzinie gracz chce poznać rezultaty następnych decyzji.
16. W M2.3 gracz może dobrowolnie prowadzić jeden program rozwoju przez 24 miesiące: wzrost modelowej dziennej produkcji kraju o 10%, rozwój trzech najsłabszych regionów o maksymalnie 10 punktów infrastruktury albo sześć kolejnych pełnych miesięcy z nieujemnym wynikiem netto. Wynik jest miernikiem kampanii; jego osiągnięcie ani wygaśnięcie nie zmienia budżetu i nie zatrzymuje czasu.

## 04 · Stan repozytorium i różnice

Przegląd statyczny [main po PR #49](https://github.com/krisstoof/nations-at-play/commit/1bdea20eebd9d84691858a8f3617f2aa811bd01a) z 17 grudnia 2026. Zgłoszenia #1–18 były zamknięte, #19–28 otwarte. Stan zgłoszenia i obecność kodu nie przesądzają o wyniku próby gry. Nie uruchamiano Godota w ramach opracowania GDD.

- [AGENTS.md](https://github.com/krisstoof/nations-at-play/blob/1bdea20eebd9d84691858a8f3617f2aa811bd01a/AGENTS.md), [MVP](https://github.com/krisstoof/nations-at-play/blob/1bdea20eebd9d84691858a8f3617f2aa811bd01a/docs/MVP.md) i [roadmapa](https://github.com/krisstoof/nations-at-play/blob/1bdea20eebd9d84691858a8f3617f2aa811bd01a/docs/ROADMAP.md) ustalają zakres polskiego prototypu. Przyjmujemy 16 województw, mapę 2D i krok dzienny. Zamknięcie #13 nie dowodzi aktywnej symulacji wszystkich powiatów. Glob i Europa są dalszymi etapami.
- [Silnik](https://github.com/krisstoof/nations-at-play/blob/1bdea20eebd9d84691858a8f3617f2aa811bd01a/scripts/simulation/simulation_engine.gd) udostępnia wycenę, polecenia, krok symulacji, stan inwestycji i finanse. [Opis gospodarki](https://github.com/krisstoof/nations-at-play/blob/1bdea20eebd9d84691858a8f3617f2aa811bd01a/docs/architecture/REGIONAL_ECONOMY.md) rozróżnia dzienną prognozę od ksiąg. Koszt inwestycji przypada na akceptację, także podczas pauzy. Bieżące i ostatnie zamknięte podsumowanie nie wystarczą do wieloletniego podglądu mapy.
- [Konfiguracja](https://github.com/krisstoof/nations-at-play/blob/1bdea20eebd9d84691858a8f3617f2aa811bd01a/scripts/simulation/economy_config.gd) zawiera parametry balansu. Współczynnik zatrudnienia nie daje samodzielnie rzeczywistej stopy bezrobocia. Prognoz produkcji i wpływów nie można podpisywać jako zysku producenta. Do tego potrzebne będą przychody ze sprzedaży oraz koszty.
- Priorytet P0 ma [#20](https://github.com/krisstoof/nations-at-play/issues/20). Proponowana kolejność zakłada, że zapis może już dziś przenosić mutowalną populację. Jeżeli w międzyczasie wdrożono #19, należy objąć zapisem także jego rzeczywiste pola.

## 05 · Architektura i reguły spójności

**[Mapa świata i wybór państwa](architecture/WORLD_MAP.md).** W M3 weryfikujemy uproszczone granice państw i regionów (#219–#222), wybrzeża (#151), nazwy regionów i stolice (#88), główne rzeki oraz delikatny relief (#191–#193). Integracja #195 używa czterech bieżących trybów mapy. Granice prawne, linię brzegową i stan kontroli przechowujemy osobno; model i zapis własności, kontroli oraz sporów opisuje [stan terytorium](architecture/TERRITORIAL_CONTROL.md). Katalog, pakiety offline i doczytywanie (#205–#208) sprawdzamy w pilotażu sześciu państw. Pełny zakres globalny odbieramy w M11.

**Kierunek techniczny.** Godot 4 i istniejący renderer. Typowany GDScript. Widok wysyła intencję przez polecenie, silnik sprawdza warunki, przygotowuje zmiany i zatwierdza je razem. Widok odczytuje kopię wyniku. Nie przechowujemy równoległego stanu budżetu w interfejsie.

| Zakres | Reguła projektowa | Przypadek graniczny |
|---|---|---|
| Geografia | Stabilny identyfikator łączy geometrię, hierarchię i zmienny stan. Właściciel i podmiot kontrolujący to osobne pola. | Zmiana kontroli pozostawia źródłowy wielokąt bez zmian. |
| Demografia | Stan końcowy = początkowy + urodzenia − zgony + napływ − odpływ. Transfery policzyć na wspólnym stanie wejściowym. | Dojazd do pracy nie jest przeprowadzką. Nie sumować aktywnego rodzica z jego dziećmi. |
| Finanse | W polskim prototypie całkowite PLN i punkty bazowe. Saldo zamknięcia = otwarcie + wpływy + zwroty − koszty projektów − zapłacone utrzymanie. Odróżnić stan środków od wyniku okresu. | Wydatku zaakceptowanego w pauzie nie księgować drugi raz po wznowieniu; niedobór utrzymania nie staje się długiem. |
| Produkcja | Zapas końcowy = zapas początkowy + produkcja − sprzedaż − zużycie. Zysk producenta liczony od sprzedaży po kosztach. | Niesprzedany zapas nie tworzy przychodu. Brak trasy wyklucza odbiorcę. |
| Okres rządów | Rozlicz cele, warunki życia, zaufanie i ocenę rządu. Preferencje partii tylko tam, gdzie dotyczą scenariusza. | Przeprowadź lokalną procedurę raz. Brak wyborów nie tworzy terminu zastępczego. |
| Ciągłość rządów | Zapisz tryb, kraj, wersję profilu, urząd, cele, delegacje, historię i stan rozstrzygnięcia. Partia i kalendarz wyborczy są warunkowe. | Nowy program ma własne bazy. Poprzedni raport, finanse, inwestycje, umowy i zaufanie przetrwają zmianę rządu. |
| Polityka | Zmiana musi przejść procedurę właściwą dla kraju i rodzaju decyzji. Resort ma limit, samorząd dysponuje własnym budżetem. | Wynik finansowy i wykonanie obietnicy pozostają osobne. |
| AI | Odfiltrować niedozwolone działania, ocenić dostępne opcje, zapisać powód wyboru. Tylko remis dopuszcza losowanie. | Przy jednoznacznym maksimum ponowne wczytanie nie zmienia decyzji. |
| Historia | Propozycja na później obejmuje okresowe migawki agregatów i dziennik zmian między nimi. | Podgląd nie wykonuje kroków i nie nadpisuje stanu bieżącego. |

### Granice decyzji i sprawy otwarte

- **Trasa kolei.** Pierwsza ankieta dopuszczała rysowanie linii. Późniejszy wybór zawęził priorytet do zatwierdzania propozycji i delegowania. Ręczne rysowanie pozostaje opcją do rozważenia.
- **Roczniki.** Trzy grupy wieku wystarczą do głównego panelu. Dokładne porównanie roczników wymaga danych rocznikowych i ich historii. Gdy ich brak, pokazywać trzy grupy z opisem ograniczenia.
- **Migracje.** W #19 atrakcyjność i mieszkania trzeba połączyć z priorytetem pracy. Proponowane rozwiązanie to dostępne miejsca pracy jako bodziec i wolne mieszkania jako ograniczenie przepływu. Przy braku wiarygodnych danych użyć jawnie oznaczonych parametrów scenariusza testowego.
- **Wojna.** #27 wymienia morale, teren, obronę i zaopatrzenie. Ankieta ustala trzy główne czynniki. Propozycja zakłada dodatkowe modyfikatory i automatyczne przypisanie dowódcy oraz sił. Przed #27 doprecyzować kryteria akceptacji.
- **Do ustalenia w balansie.** Proporcja podziału podatku, wagi poparcia, rozstrzyganie remisów, długość kadencji w scenariuszu testowym (roboczo cztery lata w Polsce), warunki przegranej pozostałych ról, zachowanie po zapełnieniu magazynu, wagi oceny projektów oraz progi alarmów. Nie wpisywać przykładowych wartości jako decyzji właściciela.

## 06 · Kolejność wdrażania

**Aktualny plan kampanii.** M2.3 dostarcza mierniki, M3 reakcje grup, a M3.1 pierwsze wybory. M4 rozwija obietnice gospodarcze, M5 elektorat, M6 kompetencje, delegację, lokalne reguły władzy oraz ordynacje i koalicje w odpowiednich profilach. Szczegóły w [roadmapie](ROADMAP.md).

### Historyczny plan po PR #49

| Kolejność | Zakres | Po czym poznać ukończenie |
|---|---|---|
| M2 · #20 | Wersjonowany zapis, odczyt, kontrola błędów. | Dwie kopie tej samej kampanii po tej samej liczbie kroków mają zgodny wynik inwestycji i finanse. |
| M2 · #19 | Migracje między aktywnymi regionami, bilans i dokumentacja. | Przepływ daje się wyjaśnić. Rozszerzenie stanu ma test ponownego wczytania. |
| M2 · #21 | Zebrać testy symulacji, zapisu, agregacji i geometrii. | Testy uruchamiają się bez interfejsu na małych danych. Testów poszczególnych zmian nie odkładać do #21. |
| Próba po M2 | Proponowany pakiet bez numeru obejmuje wprowadzenie, raport skutków i podsumowanie po powrocie. | Sesja z rozdziału 02. Osobno sprawdzić panel legendy i przesuwanie mapy. |
| M3 · #22, #23, #28 | Najpierw Europa na poziomie państw, potem regiony i kontrola terytorium. Profilować od początku. | Działają brakujące poziomy danych, pomiar klatki i kroku jest rozdzielony. |
| M3 · #24–26 | Polityka, dyplomacja, AI. Równolegle zaplanować brakujące zadania produkcji i handlu. | Reforma przechodzi głosowanie, partner składa kontrofertę, gracz widzi uzasadnienie. |
| M3 · #27 | Konflikt z delegowaniem po wdrożeniu kontroli, budżetu i mechanizmu decyzji AI. | Rozejm i kontrola są sprawdzane oddzielnie. Koszty budżetowe wracają do rządu. |
| Dalszy rozwój | Glob, pełna historia, rozszerzenie zasięgu, kolejne role. | Każdy etap ma osobną próbę wydajności i zgodności zapisu. |

## 07 · Testy akceptacyjne

Proponowane scenariusze do wdrożenia. Liczby są danymi testowymi. Oznaczenie T wskazuje test, a liczby po kropce w rejestrze wskazują odpowiedź ankietową.

| Test | Działanie | Oczekiwany wynik |
|---|---|---|
| T01 · #20 | Zapisz inwestycję w połowie, wczytaj i zakończ. Wczytaj też zapis po zakończeniu. | Identyfikator i rezerwacja przetrwały, koszt i efekt naliczono po jednym razie. |
| T02 · #20 | Wczytaj kolejno ucięty plik, nieobsługiwaną wersję i nieznany region. | Czytelny powód odmowy. Bieżąca gra i poprzedni poprawny zapis zachowane. |
| T03 · #20 | Zapisz po wydatku w pauzie w ostatnim dniu miesiąca. Porównaj z sesją bez odczytu po przejściu granicy miesiąca. | Zgodne saldo, daty, finanse obu okresów i stan aktywnych zleceń. |
| T04 · #19 | Przenieś 100 mieszkańców z A do B, przy zerowych pozostałych zmianach. | A traci 100, B zyskuje 100, suma bez zmian. Nikt nie migruje dwa razy w kroku. |
| T05 · #21 | Kliknij wyspę, otwór poligonu, potem zaznacz rodzica i dziecko. | Wyspa należy do regionu, otwór go nie wybiera, brak podwójnego liczenia ludności. |
| T06 · UI | Zwiń legendę podczas zaznaczenia, przesuń mapę i użyj Shift. Włącz datę historyczną. | Wybór pozostaje, obszar mapy reaguje, data bieżąca nie postępuje do powrotu. |
| T07 · Region | Porównaj wariant 80 etatów i 12 mln zysku z 300 etatami i 7 mln przy równym wsparciu. | Sortowanie po zysku wskazuje pierwszy, po zatrudnieniu drugi. Raport ujawnia oba wyniki. |
| T08 · Handel | Wydobycie 3 mln ton, odbiór krajowy 2 mln, eksport 0,7 mln, wolny magazyn i brak innych przepływów. | Zapas rośnie o 0,3 mln ton. Zmiana trasy podnosi koszt dostawcy zgodnie z kontraktem. |
| T09 · Edukacja | Brakuje środków na nauczycieli. Resort przesuwa wydatki, po czym odbywają się wybory. | Suma wydatków pozostaje w limicie. Realizacja obietnicy i jakość usług mają osobne wyniki. |
| T10 · Obrona | Przywróć kontrolę bez rozejmu, następnie zawrzyj rozejm. Przekrocz prognozowany limit kosztów. | Sukces dopiero po obu warunkach. Przekroczenie limitu wymaga decyzji rządu. |
| T11 · AI | Odtwórz wybór z ocenami 9, 9, 7 oraz 9, 8, 7. | Pierwszy dopuszcza tylko dwie najlepsze opcje, drugi tylko pierwszą. Kontrolowane ziarno odtwarza test. |
| T12 · Świat | Uruchom serię 20-letnich prób bez ingerencji. Zapisz koncentrację produkcji, liczbę niezależnych państw, okresy konfliktów i ciągłość handlu. | Wyjaśnij ścieżkę każdej dominacji. Powtarzający się chaos wymaga przeglądu reguł. Rzadki uzasadniony wynik nie wywołuje automatycznego resetu. |
| T13 · Start w Polsce | Wybierz gotową partię, potem stwórz własną i porównaj elektoraty. Zmień kraj przed zatwierdzeniem. | Brak obcych profili i celów. Po zatwierdzeniu dwóch obietnic ich mierniki są niezależne. |
| T14 · Wybory | Porównaj poprawę sytuacji mimo braków w programie i spadek zadowolenia mimo jego wykonania. Wczytaj grę tuż przed wyborami. | Możliwe odpowiednio reelekcja i porażka. Raport pokazuje przyczyny. Wynik przy tych samych decyzjach jest powtarzalny na każdej prędkości. |
| T15 · Ciągłość | Rozpocznij drugą kadencję, odczytaj zapis po przegranej i przekrocz datę wyborów w starym zapisie. | Po wygranej świat trwa z nowym programem. Po porażce pozostaje podsumowanie bez dalszych rozkazów. Sandbox trwa. |
| T16 · Wybór państwa | W M11 uruchom kampanię każdego państwa z datowanego wykazu. Sprawdź mapę i listę, lokalny profil, decyzję, zmianę czasu i odczyt. | Każdy kraj umożliwia objęcie rządów. Mikropaństwo i kraj bez ADM1 zachowują własne dane. Raport ujawnia wszystkie luki. |
| T17 · Kamera i świat | Powtórz rozgrywkę z tym samym ziarnem i rozkazami. Zmieniaj kontynenty, przejdź z globu do 2D i z powrotem. Wczytaj zapis wykonany w trakcie doczytywania. | W tych samych krokach stan świata zgadza się z próbą bez ruchu kamery. Zmiana projekcji zachowuje zaznaczenie i warstwę. Nie ma podwójnych rozliczeń. |
| T18 · Start według profilu | Zmień kraj na wielopartyjny, jednopartyjny i bezpartyjny, a potem na niekompletny. Sprawdź cofanie i odczyt rozpoczętej kampanii. | Wybór, potwierdzenie, pominięcie lub jawny brak danych. Brak odziedziczonej partii, celu i daty wyborów. |
| T19 · Utrata władzy | Porównaj tę samą reformę w dwóch procedurach. Sprawdź również wybory bezpartyjne i zmianę władz bez wyborów. | Odrzucenie ustawy nie jest porażką kampanii. Dopiero ostateczna utrata urzędu kończy kampanię gracza. Odczyt nie powtarza skutku. |
| T20 · Delegacja | Zleć ten sam cel w jednej i wielu jednostkach przy wystarczających zasobach. Powtórz z przekroczeniem limitu. | Jedno zatwierdzenie planu bez potwierdzania każdego regionu. Wspólna przeszkoda daje jeden komunikat, bez podwójnych wydatków. |
| T21 · Czytelność | Porównaj decyzję podjętą ze skrótu z tą samą decyzją po sprawdzeniu skutków i wyliczeń. | Zgodne wyceny i skutki. Widać koszt, termin i ryzyko. Szczegóły są opcjonalne, wynik można odnaleźć w historii. |

## 08 · Instrukcja dla Codexa do pierwszego zadania

**Proponowane zadanie do przekazania po sprawdzeniu aktualnego stanu #20.**

> Przeczytaj AGENTS.md, README, docs/MVP.md, docs/ROADMAP.md, docs/architecture/REGIONAL_ECONOMY.md, treść #20 oraz implementację silnika, inicjalizatora i stanu świata. Sprawdź najnowsze main i aktywne PR-y. Jeśli zadanie jest już wdrożone, porównaj je z T01–T03 zamiast powtarzać implementację.
>
> Dla otwartego #20 przygotuj osobną gałąź od aktualnego main. Zapisz wersję formatu, identyfikator scenariusza i zgodność danych, datę i krok, aktywne identyfikatory regionów, mutowalną ludność i infrastrukturę, finanse, bieżące i ostatnie zamknięte podsumowanie, zlecenia z postępem, rezerwacje i stan nadawania identyfikatorów. Zweryfikuj w kodzie, które wartości są pochodne. Zachowaj dokładność całkowitych kwot. Odwołuj się do katalogu po ID bez kopiowania geometrii.
>
> Odtwarzaj stan tymczasowy bez wykonywania poleceń zakupu. Sprawdź zgodność wersji, kompletność, zakresy, powiązania i unikalność. Podmień grę dopiero po pełnej walidacji. Przy zapisie zachowaj poprzednią poprawną wersję na wypadek błędu. Dodaj minimalną obsługę zapisu i odczytu w istniejącym interfejsie oraz komunikaty błędów. Nie rozszerzaj zakresu o system AI, historię całego świata ani nową gospodarkę.
>
> Wykonaj T01–T03, test zmienionej populacji, próbę zachowania dużych kwot i regresję gospodarki. W opisie PR podaj format, wersję, komendy, wyniki i pozostałe ograniczenia. Zaznacz, co sprawdzono ręcznie.

Komenda istniejącej regresji według dokumentacji repozytorium, do wykonania w katalogu projektu:

~~~sh
godot --headless --path . --script res://tests/simulation/run_economy_tests.gd
~~~

**Zasada dalszych zmian.** Każde zadanie powinno wskazywać decyzję właściciela, obserwowalny rezultat w grze, test i wpływ na starsze zapisy. Przed dodaniem zależności albo zmianą technologii stosować aktualne reguły projektu. Przed nadaniem numeru nowemu zadaniu sprawdzić [bieżące zgłoszenia](https://github.com/krisstoof/nations-at-play/issues).

## M3, odczyt danych referencyjnych państw

Podgląd państwa i regionu pokazuje wartość obserwowaną wraz z datą i źródłem. Dla państw bez stanu kampanii sam podgląd nie inicjalizuje symulacji, budżetu, inwestycji ani migracji. Brak danych, zero, estymacja i wartość obserwowana muszą być rozróżnialne, a populacja ADM0 nie jest sumowana ponownie z ADM1. Pierwszy zakres danych jest opisany w [rejestrze statystyk Europy](data/EUROPE_POPULATION_2025.md).
