# Inwestycje infrastrukturalne

Scenariusz używa parametrów balansu, które nie są danymi gospodarczymi: początkowy budżet państwa wynosi 5 mld PLN, a indeks infrastruktury regionu 25/100. Mała inwestycja kosztuje 50 mln PLN, trwa 30 dni i daje +2; średnia 200 mln PLN, 90 dni i +5; duża 500 mln PLN, 180 dni i +10. Kwoty są liczbami całkowitymi w PLN. Definicje skal znajdują się poza UI i są walidowane przy inicjalizacji.

Silnik wykonuje wycenę bez zmiany stanu, a przy zatwierdzeniu ponownie stosuje te same reguły. Odrzuca nieprawidłową komendę, nieaktywny region lub region innego poziomu niż ADM1, brak kontroli, brak środków, istniejącą inwestycję, przekroczenie 100 i datę poza zakresem. Koszt jest pobierany raz ze wspólnej puli państwa. Początek inwestycji nie zmienia daty; ID są deterministyczne, a aktywne ID przechowywane są także w stanie regionu. Czytnik zwraca kopie danych zleceń.

Każdy udany dzienny krok silnika zwiększa postęp, niezależnie od prędkości zegara. Zlecenia są przetwarzane w kolejności ID regionu; po ostatnim dniu usuwane są z aktywnych, zwiększają indeks raz i generują zdarzenie. Efekty dnia wyprzedzają podsumowania okresów. Pauza i ręczny krok korzystają z istniejącego zegara. UI obserwuje postęp bez przebudowy mapy ludności.

Przy ukończeniu, bezpośrednio przed zmianą infrastruktury, silnik używa bieżącej populacji regionu do obliczenia bazowych wskaźników przez `RegionalEconomyCalculator`. Po zastosowaniu efektu wylicza je ponownie przy tej samej populacji i konfiguracji. Raport przechowuje wyłącznie migawkę liczb i identyfikatorów, ma stabilne ID zlecenia i nie zmienia ksiąg. Jeżeli populacji brak, wskaźniki gospodarcze są nieznane. Ponieważ dzienne rozliczenie odbywa się przed efektem, nowa infrastruktura wpływa na nie od następnego dnia; miesięczna migracja z dnia ukończenia nie wchodzi do porównania.

Raporty można otwierać po zniknięciu powiadomienia z trwałego przycisku HUD. Kilka projektów kończących się tego samego dnia zachowuje osobne wyniki. Przejście „Pokaż region” zaznacza właściwy region i otwiera istniejący panel mapy.

Krok przygotowuje kopie zleceń i wszystkie nowe stany regionów, a `WorldState` waliduje całą paczkę przed jej zatwierdzeniem. Nieprawidłowy stan choćby jednego regionu powoduje odrzucenie kroku bez zmiany daty, postępu, budżetu i podsumowań oraz bez zdarzeń sukcesu. Otwarty formularz odświeża wycenę po zmianie daty i budżetu, zachowując skalę i przewijanie; zdarzenia postępu innych regionów nie odświeżają panelu. Osobne, czasowe powiadomienia pozwalają jednocześnie pokazać ukończenie kilku inwestycji.

Aktywne zlecenia, ich licznik ID, postęp i budżet są zapisywane w [wersjonowanym formacie kampanii](SAVE_GAME.md). Podatki, zadłużenie i anulowanie rozpoczętych inwestycji pozostają poza zakresem.

Testy: `godot --headless --path . --script res://tests/simulation/run_investment_tests.gd` oraz `godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd`. Test inwestycji mierzy 20 dni w trakcie realizacji dla 0, 16 i 380 aktywnych zleceń; 380 używa odrębnego syntetycznego katalogu i budżetu.

Wariant graficzny `godot --path . --script res://tests/ui/run_game_hud_tests.gd -- --real --capture` zapisuje zrzuty formularza do `.godot/investment-form-*.png` dla 1280×720, 1366×768, 1600×900 i 1920×1080. Test osadza w rzeczywistym panelu niezależny syntetyczny scenariusz, aby zachować stałą datę regresji; widoczna data i budżet głównego HUD należą do głównej sceny.

Zrzuty raportu w katalogu `artifacts/pr-77-investment-report/` pokazują stan projektu przed ukończeniem oraz panel wyniku w 1280×720, 1600×900 i 1920×1080. Pochodzą z graficznego testu HUD z syntetycznym regionem i nie przedstawiają danych PRG ani rzeczywistej rozgrywki. Weryfikacja rzeczywistej kampanii wymaga lokalnego produktu mapy i osobnej sesji gracza.
