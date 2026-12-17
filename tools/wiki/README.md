# Aktualizowanie wiki

Źródło stanowi [docs/wiki/Home.md](../../docs/wiki/Home.md). Edytuj pliki w docs/wiki w PR. Wszystkie strony są dostępne w repozytorium nawet bez GitHub Wiki.

Jeżeli GitHub wymaga inicjalizacji, w zakładce Wiki utwórz pierwszą stronę Home o treści wyłącznie `NAP-WIKI-START`. Po scaleniu uruchom w Actions „Publish project wiki” na main. Kolejne zmiany stron na main uruchomią publikację automatycznie.

Synchronizacja nie usuwa stron. Chroni zastane pliki oraz ręczne zmiany przez porównanie skrótu treści. Jeśli pojawi się konflikt, porównaj obie wersje i zachowaj ręczne zmiany w źródle. Przenieś kolidującą stronę wiki pod inną nazwę po sprawdzeniu kopii. Ponów publikację. Usuwanie lub zmiana nazwy w źródle nie kasuje starszej strony w Wiki.
