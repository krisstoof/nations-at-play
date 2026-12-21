# Katalog zapisów kampanii

## Pliki i identyfikatory

Katalog kampanii znajduje się w `user://saves/`. Nowe zapisy ręczne trafiają do `manual/<save_id>.napsave`, autosave’y do `autosaves/<save_id>.napsave`, a miniatury do `thumbnails/<save_id>.png`. `save_id` jest stabilnym identyfikatorem niezależnym od nazwy widocznej dla gracza. Nazwy mogą się powtarzać i nie są używane do budowania ścieżek.

Repository nadal odczytuje pliki starszego układu w katalogu głównym: `slot_01`, `slot_02`, `slot_03` oraz `quicksave`, wraz z ich kopiami `.bak`. Każdy stary slot dostaje katalogowe ID oparte na źródle (`legacy-slot_01` itd.), a stary quicksave ma ID `legacy-quicksave`. Dzięki temu różne stare pliki pozostają odrębnymi kampaniami nawet wtedy, gdy ich metadane zawierają to samo `save_id`. Kopia `.bak` należy do rekordu danego pliku i nie tworzy drugiej pozycji. Odczyt katalogu jest bez zapisu i nie uruchamia kampanii. Powtórne skanowanie nie tworzy duplikatów. Lista jest sortowana malejąco według `modified_utc`, a następnie — gdy znaczniki sekund są równe — malejąco według opcjonalnego `modified_utc_usec`. Zapis z precyzyjnym znacznikiem wyprzedza zapis legacy bez tego pola. Dalsze remisy rozstrzyga `save_id` rosnąco; brak `modified_utc_usec` nie unieważnia starszego zapisu. Rotacja autosave'ów używa tej samej kolejności.

Przy odczycie miniatury dla legacy repository sprawdza kanoniczne ID katalogu, dawną nazwę slotu lub quicksave oraz poprzednie `save_id` z metadanych. Nowe zapisy legacy slotów zapisują `save_id` i ścieżkę miniatury pod kanonicznym ID katalogu.

Każda pozycja pokazuje nazwę kampanii, kraj, datę gry, wersję aplikacji, wersję formatu i czas zapisu. Brak lub uszkodzenie miniatury pokazuje oznaczony podgląd zastępczy. Plik miniatury jest ograniczony do 320 × 180 pikseli i 4 MiB przy odczycie.

## Kopie i autosave’y

Ręczne kampanie nie mają limitu katalogowego. Nadpisanie i usunięcie wymagają potwierdzenia. Udane nadpisanie zachowuje ostatni poprawny zapis jako `.bak`; odczyt kopii wymaga osobnego potwierdzenia. Szybki zapis pozostaje osobnym, nadpisywanym plikiem `quicksave` i nie uczestniczy w rotacji autosave’ów.

Po zamknięciu miesiąca gra zapisuje jeden autosave ze stanem po zakończeniu bieżącej aktualizacji zegara. Limit produkcyjny wynosi 10 pozycji. Repository najpierw zapisuje i weryfikuje nowy plik, a dopiero po sukcesie usuwa najstarszy poprawny autosave razem z jego miniaturą, jeśli limit został przekroczony. Nieudany zapis nie zmienia wcześniejszego zestawu; interfejs pokazuje kod i etap błędu, a następna próba następuje po kolejnym zamknięciu miesiąca. Jeśli zapis się powiedzie, ale rotacja nie, gra pokazuje osobne ostrzeżenie i zachowuje starsze pozycje. Rotacja nie przegląda ani nie usuwa zapisów ręcznych i szybkiego zapisu.

„Zapisz i wyjdź” oraz „Zapisz i wróć” zapisują kampanię do `quicksave`. Każde otwarcie dialogu pozwala potwierdzić zapis jeden raz. Gra kończy proces lub wraca do menu po potwierdzonym zapisie. Gdy zapis się nie powiedzie, kampania pozostaje w menu pauzy z niezapisanymi zmianami i kodem błędu. Gracz może ponownie otworzyć dialog po usunięciu przyczyny.

## Weryfikacja

Testy `run_save_game_tests.gd`, `run_save_game_integration_tests.gd` oraz `run_game_flow_tests.gd` pokrywają cztery zapisy ręczne, powtórzone nazwy z polskimi znakami, sortowanie i skan legacy slotów, uszkodzony plik, miniaturę zastępczą, potwierdzenia nadpisania i usunięcia, rotację N+1, nieudany zapis oraz zachowanie backupu. Testy używają katalogów tymczasowych i izolowanej kopii projektu.
