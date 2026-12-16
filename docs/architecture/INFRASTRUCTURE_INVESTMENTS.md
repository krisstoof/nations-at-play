# Inwestycje infrastrukturalne

Scenariusz używa parametrów balansu, które nie są danymi gospodarczymi: początkowy budżet państwa wynosi 5 mld PLN, a indeks infrastruktury regionu 25/100. Mała inwestycja kosztuje 50 mln PLN, trwa 30 dni i daje +2; średnia 200 mln PLN, 90 dni i +5; duża 500 mln PLN, 180 dni i +10. Kwoty są liczbami całkowitymi w PLN. Definicje skal znajdują się poza UI i są walidowane przy inicjalizacji.

Silnik wykonuje wycenę bez zmiany stanu, a przy zatwierdzeniu ponownie stosuje te same reguły. Odrzuca nieprawidłową komendę, nieaktywny region lub region innego poziomu niż ADM1, brak kontroli, brak środków, istniejącą inwestycję, przekroczenie 100 i datę poza zakresem. Koszt jest pobierany raz ze wspólnej puli państwa. Początek inwestycji nie zmienia daty; ID są deterministyczne, a aktywne ID przechowywane są także w stanie regionu. Czytnik zwraca kopie danych zleceń.

Każdy udany dzienny krok silnika zwiększa postęp, niezależnie od prędkości zegara. Zlecenia są przetwarzane w kolejności ID regionu; po ostatnim dniu usuwane są z aktywnych, zwiększają indeks raz i generują zdarzenie. Efekty dnia wyprzedzają podsumowania okresów. Pauza i ręczny krok korzystają z istniejącego zegara. UI obserwuje postęp bez przebudowy mapy ludności.

Zlecenia nie są obecnie serializowane; #20 może zapisać datę, licznik ID, budżet i aktywne zlecenia. #18 może rozszerzyć państwowy budżet o dochody i wydatki. Podatki, zadłużenie i anulowanie rozpoczętych inwestycji pozostają poza zakresem.

Testy: `godot --headless --path . --script res://tests/simulation/run_investment_tests.gd` oraz `godot --headless --path . --script res://tests/ui/run_game_hud_tests.gd`. Test inwestycji mierzy 20 dni w trakcie realizacji dla 0, 16 i 380 aktywnych zleceń; 380 używa odrębnego syntetycznego katalogu i budżetu.
