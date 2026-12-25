#!/bin/sh
# Build and stage the unmodified calculation engine plus the Qt 6 frontend.
set -eu
ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$ROOT"
PYTHON=${PYTHON:-python3}
"$PYTHON" -c 'from PyQt6.QtCore import QT_VERSION_STR; assert QT_VERSION_STR.startswith("6.")'
command -v bash >/dev/null
bash "$ROOT/scripts/build-engine.sh"
OUT=${ASTRAGLASS_FREEBSD_DIST:-"$ROOT/.build/freebsd-dist"}
mkdir -p "$OUT"
"$PYTHON" "$ROOT/FreeBSD/stage.py" "$OUT"
