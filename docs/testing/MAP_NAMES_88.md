# Nazwy mapy · #88

Raport nazw w [MAP_NAMES_88_REPORT.json](MAP_NAMES_88_REPORT.json) powstaje lokalnie i offline:

```powershell
.\.venv\Scripts\python.exe tools\gis\report_map_name_coverage.py
```

Raport rozróżnia jawne polskie tłumaczenie ADM1, wartość identyczną ze źródłem oraz brak wpisu. Polskie nazwy ADM1 z PRG są poprawnymi formami źródłowymi; nie potrzebują odrębnego tłumaczenia. AX, GG, GI, JE, LI i SM również zachowują uznane polskie formy identyczne ze źródłem bez osobnej pozycji w słowniku krajów. Dla pozostałych krajów raport zapisuje, czy użyto `country_names_pl.json`, czy nazwy z katalogu i wymaga przeglądu fallbacku. Miasta zachowują stabilne ID, identyfikator PRNG lub Natural Earth i pole źródłowe. Powtórzone teksty są raportowane razem z odrębnymi ID.

Polski jest bieżącym językiem interfejsu. `GeographicNameResolver` udostępnia wybór nazw po języku i wraca do nazwy źródłowej, gdy nie ma tłumaczenia. #88 wymaga również kontroli ekranowej kolizji, kadrowania i progu zoomu. Dołączone starsze pomiary #28 opisują bazowy koszt mapy, a nie koszt tej rewizji etykiet; nowego pomiaru dla produkcyjnej mapy nie zapisano w środowisku bez danych PRG.
