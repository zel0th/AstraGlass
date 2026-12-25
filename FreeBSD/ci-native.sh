#!/bin/sh
# Same native integration tests in both FreeBSD VM providers.
set -eu
test "$(uname -s)" = FreeBSD
uname -a
py=''
for candidate in /usr/local/bin/python3.[0-9] /usr/local/bin/python3.[0-9][0-9]; do
  if test -x "$candidate" && "$candidate" -c 'from PyQt6.QtCore import QT_VERSION_STR; assert QT_VERSION_STR.startswith("6.")'; then py="$candidate"; break; fi
done
test -n "$py"
export PYTHON="$py"
export QT_QPA_PLATFORM=offscreen
export XDG_CACHE_HOME=/tmp/astfb-cache
sh FreeBSD/build.sh
"$py" FreeBSD/test.py
"$py" Tests/TransitBridgeTests.py
ASTRAGLASS_LANGUAGE=ru "$py" FreeBSD/gui_test.py
ASTRAGLASS_LANGUAGE=en "$py" FreeBSD/gui_test.py
mkdir -p .build/freebsd-dist
package=$(find .build/freebsd-dist -maxdepth 1 -name '*.pkg' -print | head -n 1)
test -n "$package"
if [ "$(id -u)" = 0 ]; then pkg add "$package"; else sudo pkg add "$package"; fi
file /usr/local/libexec/astraglass/astrolog
# Confirm we run the installed application, not the source checkout.
data=$(mktemp -d /tmp/astra-smoke.XXXXXX)
ASTRAGLASS_LANGUAGE=ru astraglass --data-dir "$data" --smoke --dark --screenshot "$PWD/.build/freebsd-dist/preview-ru.png" --smoke-pdf "$PWD/.build/freebsd-dist/chart-ru.pdf"
ASTRAGLASS_LANGUAGE=en astraglass --data-dir "$data" --smoke --screenshot "$PWD/.build/freebsd-dist/preview-en.png" --smoke-pdf "$PWD/.build/freebsd-dist/chart-en.pdf"
# Independent PDF renderer and extractor test Cyrillic and Latin, not merely file creation.
pdftotext .build/freebsd-dist/chart-ru.pdf /tmp/astra-ru.txt
pdftotext .build/freebsd-dist/chart-en.pdf /tmp/astra-en.txt
grep -F 'Пример' /tmp/astra-ru.txt
grep -F 'Положения объектов' /tmp/astra-ru.txt
grep -F 'Куспиды домов' /tmp/astra-ru.txt
grep -F 'Аспекты' /tmp/astra-ru.txt
grep -F 'Example' /tmp/astra-en.txt
grep -F 'Object positions' /tmp/astra-en.txt
for lng in ru en; do
  pdftoppm -f 1 -l 2 -r 120 -png .build/freebsd-dist/chart-$lng.pdf .build/freebsd-dist/pdf-$lng
  test -s .build/freebsd-dist/pdf-$lng-1.png
  test -s .build/freebsd-dist/pdf-$lng-2.png
done
pkg info astraglass
(cd .build/freebsd-dist && sha256 *.pkg > SHA256SUMS.txt)
