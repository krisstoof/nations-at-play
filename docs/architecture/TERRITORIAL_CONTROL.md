# Własność i faktyczna kontrola terytorium

## Stan regionu

Geometria ADM0/ADM1 i jej identyfikatory pozostają niezmiennym stanem źródłowym mapy. Aktywna kampania przechowuje przy każdym `region_id` osobno właściciela, faktycznego kontrolera i oznaczenie sporu. Obszar jest okupowany, gdy kontroler różni się od właściciela. Spór może współistnieć z okupacją albo dotyczyć obszaru kontrolowanego przez właściciela.

`TerritorialControl` jest wartością bez setterów. Zmiana trafia przez `SimulationEngine.apply_territorial_control_change()`, który używa bieżącej daty kampanii, a następnie przez `WorldState.apply_territorial_control_change()`. Ta sama walidacja sprawdza aktywny region, znane kraje, datę, stabilny `reason_id`, kolejność zmian oraz brak powtórzenia identycznego stanu. #27 i #64 mogą użyć tej ścieżki dla wyników operacji i rozstrzygnięć.

Każda zaakceptowana zmiana zapisuje region, datę, powód oraz migawkę poprzedniego i nowego stanu. Zmiana stanu regionu zachowuje jego ludność, infrastrukturę, premie i aktywne zlecenia. Nie zmienia kraju kampanii ani geometrii źródłowej.

## Mapa i panel regionu

Tryb **Kontrola** koloruje obszar krajem faktycznego kontrolera. Spór, różni kontrolerzy podregionów ADM1 oraz brak stanu kampanii mają osobne barwy. Na poziomie kraju mapa agreguje aktywne regiony; barwa mieszana oznacza, że ich stan kontroli nie jest jednolity. Podgląd zagranicznej geometrii nie tworzy stanu kampanii i dlatego pokazuje brak danych kontroli.

Panel rozdziela „Państwo mapy”, właściciela i faktycznego kontrolera. Pokazuje też status sporu lub okupacji oraz ostatnią zmianę z datą, powodem i poprzednim stanem. Przy wyborze państwa agreguje stan aktywnych regionów i wskazuje nazwę regionu z ostatnią zmianą.

## Zapis i odczyt

Migawka regionu zapisuje właściciela, kontrolera i `is_disputed`; osobne `territorial_control_history` zapisuje całą chronologiczną historię zmian. Przed zatwierdzeniem odczyt odtwarza łańcuch poprzedni → nowy od scenariuszowego stanu początkowego i porównuje wynik z bieżącym stanem każdego regionu. Nieznany identyfikator, błędna data lub przerwana historia odrzuca cały zapis bez częściowej zmiany kampanii.

Starszy zapis bez `is_disputed` i historii inicjalizuje spór jako fałsz i historię jako pustą, jeżeli właściciel oraz kontroler są zgodni ze scenariuszowym stanem początkowym. Stan z niezapisanym transferem własności lub kontroli jest jawnie odrzucany, bo starszy format nie zawiera informacji pozwalających odtworzyć jego przyczynę ani poprzedni stan.

## Granice modelu

`is_disputed` oznacza nierozstrzygnięty spór, a `reason_id` klasyfikuje przyczynę zmiany. Dokładne roszczenia stron, warunki pokoju i przebieg operacji pozostają danymi systemów dyplomacji i wojny. Nie są częścią geometrii ani migawki ludności.
