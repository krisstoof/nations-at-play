# Nations at Play — oprogramowanie zewnętrzne

Przegląd z 15.12.2026 obejmuje silnik i lokalny importer dla Windows x64. Wersje ustalono z [requirements.txt](tools/gis/requirements.txt), plików METADATA i licencji zainstalowanych pakietów, właściwości DLL i raportu importu. Wykaz nie zastępuje pełnych tekstów licencji, zastrzeżeń odpowiedzialności, atrybucji ani wymaganych ofert kodu źródłowego. Gra dołącza plik CA z certifi wskazany poniżej; nie dołącza środowiska Python ani pozostałych narzędzi GIS.

## Silnik i wydanie gry

[Godot Engine](https://godotengine.org/license/) — MIT. Do testów użyto 4.8.stable.steam.6b1d9928d. Edytor jest narzędziem deweloperskim. Eksportowana gra będzie zawierała silnik z wybranego szablonu eksportu. Wersję i skład szablonu trzeba ustalić dla każdej platformy.

- Copyright (c) 2014-present Godot Engine contributors (see AUTHORS.md).
- Copyright (c) 2007-2014 Juan Linietsky, Ariel Manzur.

Przy dystrybucji dołączyć pełny tekst MIT z powyższymi informacjami i zastrzeżeniem odpowiedzialności. Zachować też informacje i teksty licencji bibliotek dołączonych do konkretnej kompilacji, w tym wbudowanych zasobów. Dla 4.8 punktami odniesienia są [LICENSE.txt](https://github.com/godotengine/godot/blob/4.8-stable/LICENSE.txt), [AUTHORS.md](https://github.com/godotengine/godot/blob/4.8-stable/AUTHORS.md), [COPYRIGHT.txt](https://github.com/godotengine/godot/blob/4.8-stable/COPYRIGHT.txt) i [instrukcja Godota](https://docs.godotengine.org/en/stable/about/complying_with_licenses.html). Przy zmianie wersji pobrać odpowiedniki z jej znacznika. Sprawdzić również dodatkowe moduły i biblioteki platformowe. MIT silnika umożliwia płatną dystrybucję przy zachowaniu wymaganych informacji. Decyzja o licencji autorskiego kodu gry pozostaje odrębna.

## Narzędzia deweloperskie GIS

Pozycje w tej sekcji i następnej służą do przygotowania danych lub testów. Gra czyta JSON i nie dostarcza środowiska Python ani narzędzi GIS. Wyjątkiem jest wyłącznie plik PEM z certifi, używany przez Godota jako magazyn zaufanych CA w kompilacjach Windows. Poniższe obowiązki dotyczą sytuacji, w której rozpowszechniamy komponenty lub ich objęte licencją części. Sam wynik obliczeń nie przejmuje automatycznie licencji programu. [Warunki danych](docs/data/DATA_LICENSING.md) sprawdzamy osobno.

| Składnik i wersja | Licencja i autorzy | Warunki dalszego udostępniania |
| --- | --- | --- |
| [CPython](https://www.python.org/) 3.12.14 | [PSF i licencje historyczne](https://github.com/python/cpython/blob/v3.12.14/LICENSE), Python Software Foundation, BeOpen, CNRI, CWI | Dołączyć LICENSE z dokładnej dystrybucji, noty o zmianach i warunki dołączonych bibliotek interpretera. |
| [pyshp](https://github.com/GeospatialPython/pyshp) 3.2.0 | MIT, © 2013 Joel Lawhead | Zachować pełny LICENSE.TXT z prawami, zezwoleniem i wyłączeniem gwarancji. |
| [pyproj](https://github.com/pyproj4/pyproj) 3.8.0 | MIT, © 2006–2018 Jeffrey Whitaker, 2019–2024 Open source contributors | Dołączyć LICENSE oraz odrębny LICENSE_proj i informacje o DLL. |
| [Shapely](https://github.com/shapely/shapely) 2.2.0 | BSD-3-Clause, © 2007 Sean C. Gillies, 2019 Casper van der Wel, 2007–2022 Shapely Contributors | Zachować LICENSE.txt, LICENSE_GEOS i LICENSE_win32. Uwzględnić warunki GEOS poniżej. |
| [NumPy](https://numpy.org/) 2.5.5 | © 2005–2025 NumPy Developers. METADATA podaje BSD-3-Clause AND 0BSD AND MIT AND Zlib AND CC0-1.0 | Dołączyć pełne drzewo licenses, także noty podmodułów, generatorów losowych, FFT i bibliotek numerycznych. |
| [certifi 2026.11.20](https://github.com/certifi/python-certifi/tree/2026.11.20) | [MPL-2.0](https://www.mozilla.org/en-US/MPL/2.0/), pakiet z opracowaniem zbioru certyfikatów Mozilla NSS | Niezmieniony plik [`cacert.pem`](third_party/certifi/cacert.pem) jest używany w Windows jako magazyn CA. Dołączać go oraz pełny tekst licencji [`LICENSE`](third_party/certifi/LICENSE); plik PEM jest też źródłem dostępnym w tym wydaniu certifi. |

Dla BSD-3-Clause zachować prawa autorskie, warunki i wyłączenia odpowiedzialności w źródłach, a przy binariach w dokumentacji lub materiałach dystrybucji. Nie sugerować poparcia autorów. Licencja certifi znajduje się w `third_party/certifi/LICENSE`; pozostałe teksty licencji pakietów są w katalogach `*.dist-info/licenses/` instalacji.

## Komponenty natywne w sprawdzonych paczkach

Wersja paczki nadrzędnej identyfikuje zestaw, gdy nie ustalono wersji pojedynczego składnika. Nazwy i wersje DLL mogą się różnić na innych platformach. Uwzględnić także kod połączony statycznie.

| Składnik i pochodzenie | Ustalenie i obowiązki przy dalszym udostępnianiu |
| --- | --- |
| [PROJ](https://proj.org/) 9.8.1 w pyproj | MIT według LICENSE_proj, © 2000 Frank Warmerdam. Dołączyć pełną notę. Osobno sprawdzić [źródła bazy definicji](https://github.com/OSGeo/PROJ/blob/master/data/sql/README.md), EPSG i ewentualnych siatek przed dołączeniem plików danych. |
| [GEOS](https://libgeos.org/) 3.14.1, geos i geos_c w Shapely | [LGPL 2.1](https://github.com/libgeos/geos/blob/3.14.1/COPYING) według LICENSE_GEOS. Zachować noty autorów GEOS oraz tekst LGPL. W razie dystrybucji biblioteki zapewnić odpowiadające źródła z modyfikacjami zgodnie z LGPL, możliwość wymiany lub ponownego połączenia i dopuszczenie analizy do debugowania zmian. Sprawdzić konkretny sposób linkowania. |
| [OpenBLAS](https://github.com/OpenMathLib/OpenBLAS/) w libscipy_openblas64 z NumPy 2.5.5 | BSD-3-Clause, © 2011–2014 The OpenBLAS Project. Zachować pełną sekcję OpenBLAS z LICENSE.txt NumPy. |
| [LAPACK](https://www.netlib.org/lapack/) w tej samej DLL | BSD-3-Clause-Open-MPI. Zachować sekcję LAPACK, w tym noty University of Tennessee, University of Tennessee Research Foundation, University of California Berkeley i University of Colorado Denver zgodnie z tekstem paczki. |
| [GCC runtime](https://gcc.gnu.org/onlinedocs/libstdc++/manual/license.html) w tej samej DLL | © 2002–2017 Free Software Foundation, GPL-3.0-or-later WITH GCC-exception-3.1. Zachować teksty GPL i wyjątku. Sprawdzić warunki wyjątku dla kompilacji i obowiązki źródłowe dla samej biblioteki. |
| [libjpeg-turbo](https://raw.githubusercontent.com/libjpeg-turbo/libjpeg-turbo/3.1.4.1/LICENSE.md) 3.1.4.1, jpeg62 w pyproj | © 1991–2026 The libjpeg-turbo Project i inni. IJG, zmodyfikowana BSD i zlib zależnie od części. Do dokumentacji binariów włączyć „This software is based in part on the work of the Independent JPEG Group.” Sprawdzić dodatkowe noty dla TurboJPEG i kodu SIMD. |
| [libcurl](https://curl.se/docs/copyright.html) 8.19.0 w pyproj | Licencja curl, Daniel Stenberg i współtwórcy. Zachować copyright i zezwolenie, nie używać nazwiska do promocji. Zweryfikować zależności kompilacji. |
| [liblzma](https://raw.githubusercontent.com/tukaani-project/xz/v5.8.3/COPYING) 5.8.3 w pyproj | 0BSD dla biblioteki XZ Utils, bez wymogu atrybucji. Nie rozszerzać tego ustalenia na narzędzia wiersza poleceń. |
| [SQLite](https://www.sqlite.org/copyright.html) 3.53.0 w pyproj | Rdzeń oddany do domeny publicznej, bez obowiązkowego podpisu. Osobno sprawdzić ewentualne rozszerzenia i zawartość baz. |
| [LibTIFF](https://libtiff.gitlab.io/libtiff/project/license.html) 4.7.1 w pyproj | Licencja LibTIFF, © 1988–1997 Sam Leffler i 1991–1997 Silicon Graphics, Inc. Zachować noty, warunki oraz ograniczenie wykorzystywania nazw w reklamie. |
| [zlib](https://zlib.net/zlib_license.html) 1.3.1 w pyproj | Zlib, Jean-loup Gailly i Mark Adler. Zachować notę w źródłach, zaznaczyć zmiany, nie przypisywać sobie autorstwa. |
| [Microsoft Visual C++ Runtime](https://learn.microsoft.com/en-us/cpp/windows/redistributing-visual-cpp-files) msvcp140 z NumPy, pyproj i Shapely | © Microsoft Corporation. Wykryte wersje 14.40.33810.0, 14.51.36247.0 i 14.44.35229.0. Własnościowe warunki Microsoft. Sprawdzić LICENSE_win32, uprawnienie do redystrybucji, właściwą listę REDIST i wymagane noty. Samo posiadanie DLL nie potwierdza prawa do jej osobnego rozpowszechniania. |

## Kontrola przed wydaniem

1. Spisać konkretne pliki eksportu dla danej platformy, wersje, zależności statyczne, zasoby i właścicieli praw. Zestawić z szablonem Godota. Nie pakować katalogów roboczych ani środowiska GIS.
2. Dołączyć pełne wymagane teksty, informacje o autorach, ewentualne źródła lub dopuszczalne oferty ich udostępnienia. Zapewnić dostęp do informacji w grze oraz do [atrybucji danych](ATTRIBUTIONS.md).
3. Jeśli narzędzia mają być dystrybuowane osobno, powtórzyć audyt dla dokładnych archiwów i binariów, także ich zależności przechodnich. Wstrzymać dystrybucję składnika z nieustalonym prawem do przekazania. Ten wykaz nie zatwierdza dystrybucji instalacji Pythona ani nie przesądza składu przyszłej gry.
