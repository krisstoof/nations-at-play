# Profil rozmieszczania etykiet

Pomiary z 20.12.2026 wykonano na Windows, Godot 4.8, OpenGL 3.3, NVIDIA GeForce RTX 5060 Laptop GPU. Każdy przebieg używał sceny gry i danych Europy `data/generated/europe-game-5.1.1-prg-2025`, okna 1600×900 oraz 60 mierzonych klatek na fazę. Przesuwanie wykonywało małe zmiany pozycji przy zoomie 1,5×. Druga faza przechodziła równomiernie od 1,0× do 2,0×. Przed każdą fazą scena była stabilizowana; po niej czekano na zakończenie debounce.

`FPS` oznacza tu `1000 / średni zmierzony czas klatki`. Czas klatki obejmuje zmianę kamery i następną klatkę Godota; nie jest to pomiar czasu samego solvera. Tabele pokazują medianę z trzech uruchomień i zakres wyników tych uruchomień.

## Wyniki

### Przesuwanie przy 1,5×

| Wersja | FPS (mediana) | Średni czas klatki | Mediana czasu klatki | p95 czasu klatki | Pełne układy / 60 klatek |
| --- | ---: | ---: | ---: | ---: | ---: |
| Przed, SHA `9aef6c8` | 144,00 (143,99–144,03) | 6,944 ms (6,943–6,945) | 6,953 ms (6,938–6,953) | 7,096 ms (7,058–7,192) | 60 |
| Po | 144,01 (144,01–144,05) | 6,944 ms (6,942–6,944) | 6,944 ms (6,944–6,948) | 7,022 ms (7,020–7,115) | 1 |

Widoczny FPS pozostaje ograniczony odświeżaniem ekranu do około 144 Hz. Warstwa etykiet przestała jednak rozwiązywać układ w każdej klatce przesuwania; jeden układ jest wykonywany po zakończeniu ruchu.

### Zoom od 1,0× do 2,0×

| Wersja | FPS (mediana) | Średni czas klatki | Mediana czasu klatki | p95 czasu klatki | Pełne układy / 60 klatek |
| --- | ---: | ---: | ---: | ---: | ---: |
| Przed, SHA `9aef6c8` | 3,23 (3,20–3,24) | 309,845 ms (308,688–312,739) | 425,076 ms (424,642–430,634) | 585,551 ms (572,709–596,956) | 61 |
| Po | 98,20 (98,06–99,31) | 10,183 ms (10,069–10,198) | 6,940 ms (6,939–6,943) | 8,700 ms (7,062–19,722) | 3 |

Mediana średniego czasu klatki spadła o 96,7%, a równoważny FPS wzrósł 30,4×. Trzy końcowe p99/maksymalne czasy po zmianie wyniosły 77,972–86,253 ms; odpowiadają rzadkim klatkom z pełnym układem przy przejściu widoczności etykiet. Wyniki bazowe nie zawierały p99 ani maksimum.

## Zakres zmian i kontrola poprawności

- Etykiety zachowują środek w przestrzeni mapy; przesuwanie i typowy zoom aktualizują ich współrzędne ekranowe bez pełnego solve.
- Układ jest ponawiany po zmianie zestawu widocznych etykiet, zmianie rozmiaru lub 140 ms bezczynności. Kontrola granic krajów w trakcie przybliżania odbywa się co 0,18×, a podczas oddalania przy każdej transformacji.
- Test rzeczywistych danych sprawdza zawieranie etykiet krajów i brak kolizji przy zoomie 1,0–2,0× w rozdzielczościach 1600×900 i 1920×1080.
- Test UI potwierdza, że font może zostać zmniejszony, a pozycjonowanie i collision bounds uwzględniają faktyczny rozmiar kontrolki Godota.
