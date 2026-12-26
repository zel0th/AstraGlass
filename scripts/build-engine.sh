#!/bin/bash
set -eo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
BUILD="$ROOT/.build/engine"
mkdir -p "$BUILD/source" "$BUILD/obj" "$ROOT/Engine/bin"
cp "$ROOT"/Upstream/Astrolog/*.{cpp,h} "$BUILD/source/"
# X11 is the only platform frontend removed. File graphics remain enabled.
python3 - "$BUILD/source/astrolog.h" <<'PYHEADER'
import pathlib, sys
p = pathlib.Path(sys.argv[1]); p.write_text(p.read_text().replace("#define X11 ", "//#define X11 "))
PYHEADER
CXX="${CXX:-$(command -v clang++ || command -v g++)}"
PLATFORM_FLAGS=()
if [[ "$(uname -s)" == Darwin ]]; then
  PLATFORM_FLAGS=(-arch arm64 -mmacosx-version-min=27.0)
fi
# Never reuse ELF objects in a Mach-O build (or vice versa), even after copying
# a working directory between Linux validation and the user's Mac.
TARGET="$(uname -s)-$(uname -m)-${PLATFORM_FLAGS[*]}-$($CXX --version | head -n 1)"
if [[ ! -f "$BUILD/target.txt" || "$(cat "$BUILD/target.txt")" != "$TARGET" ]]; then
  rm -f "$BUILD"/obj/*.o
  printf '%s\n' "$TARGET" > "$BUILD/target.txt"
fi
# A failed ephemeris lookup must never appear as a valid 0-degree planet.
# Apply only to the build copy, preserving the upstream distribution verbatim.
python3 - "$BUILD/source/calc.cpp" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
old = '    if (!fRet)\n      continue;\n\n    // Store positions and velocities in object array.'
new = '    if (!fRet) {\n      // South Node is derived below, not requested from Swiss Ephemeris.\n      if (i != oSou) ignore[i] = ignore2[i] = fTrue;\n      if (i == oNod) ignore[oSou] = ignore2[oSou] = fTrue;\n      continue;\n    }\n\n    // Store positions and velocities in object array.'
assert old in s, 'Astrolog source changed: inspect ephemeris failure handling'
s = s.replace(old, new, 1)
# The Swiss fixed-star API signals failed lookup with a negative return code.
# Upstream's standard-star loop did not test it (zero/old coordinates could
# otherwise be emitted as if calculated). Preserve the matrix implementation.
s = s.replace('#include "astrolog.h"', '#include "astrolog.h"\n#include <cmath>', 1)
old_star = '    swe_fixstar2(sz, jd, iflag, xx, serr);\n    if (!fInitBright) {'
new_star = ('    if (swe_fixstar2(sz, jd, iflag, xx, serr) < 0 ||\n'
            '        !std::isfinite(xx[0]) || !std::isfinite(xx[1]) || !std::isfinite(xx[3])) {\n'
            '      if (fInitBright) {\n'
            '        rStarBrightDef[i] = rStarBright[i] = rStarNot;\n'
            '        rStarBrightDistDef[i] = 0.0;\n'
            '      } else ignore[oNorm+i] = ignore2[oNorm+i] = fTrue;\n'
            '      continue;\n'
            '    }\n'
            '    if (!fInitBright) {')
assert s.count(old_star) == 1, 'Astrolog fixed-star computation changed'
s = s.replace(old_star, new_star, 1)
old_mag = '      swe_fixstar2_mag(sz, &mag, serr);\n      rStarBrightDef[i] = rStarBright[i] = mag;'
new_mag = ('      if (swe_fixstar2_mag(sz, &mag, serr) < 0 || !std::isfinite(mag))\n'
           '        mag = rStarNot;\n'
           '      rStarBrightDef[i] = rStarBright[i] = mag;')
assert s.count(old_mag) == 1, 'Astrolog fixed-star magnitude computation changed'
p.write_text(s.replace(old_mag, new_mag, 1))
PY
# Serialize genuine transit-search results using an opt-in bridge callback.
# Do not alter the committed upstream distribution or ordinary report output.
python3 - "$BUILD/source/charts3.cpp" <<'PYTRANSIT'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
s = p.read_text()
signature = "void ChartTransitSearch(flag fProg)"
assert s.count(signature) == 1
s = s.replace(signature, "extern void AstraGlassTransitEvent(int, int, int, double, int, int, int);\n"
              "extern void AstraGlassTransitFinished();\n\n" + signature)
old = '        ciSave = ciCast;\n#ifdef GRAPH'
new = ('        ciSave = ciCast;\n'
       '        AstraGlassTransitEvent(ciCast.mon, ciCast.day, ciCast.yea, ciCast.tim,\n'
       '          pti->source, pti->aspect, pti->dest);\n#ifdef GRAPH')
assert s.count(old) == 1, "Transit event emission location changed"
s = s.replace(old, new)
old_end = '  if (counttotal == 0 && fPrint)\n    PrintSz("No transits found.\\n");'
assert s.count(old_end) == 1
p.write_text(s.replace(old_end, old_end + "\n  AstraGlassTransitFinished();"))
PYTRANSIT
SOURCES=(astrolog atlas calc charts0 charts1 charts2 charts3 data express general intrpret io matrix placalc placalc2 xdata xgeneral xdevice xcharts0 xcharts1 xcharts2 xscreen swecl swedate swehouse swejpl swemmoon swemplan sweph swephlib)
for source in "${SOURCES[@]}"; do
  extra=()
  if [[ "$source" = astrolog ]]; then extra=(-Dmain=AstrologMain); fi
  if [[ ! -f "$BUILD/obj/$source.o" || "$ROOT/Upstream/Astrolog/$source.cpp" -nt "$BUILD/obj/$source.o" || "$ROOT/scripts/build-engine.sh" -nt "$BUILD/obj/$source.o" ]]; then
    "$CXX" "${PLATFORM_FLAGS[@]}" -std=c++11 -O2 -Wno-write-strings -Wno-narrowing -Wno-comment -Wno-deprecated-declarations -Wno-format-security "${extra[@]}" -c "$BUILD/source/$source.cpp" -o "$BUILD/obj/$source.o"
  fi
done
"$CXX" "${PLATFORM_FLAGS[@]}" -std=c++11 -O2 -I"$BUILD/source" -Wno-write-strings -Wno-narrowing -c "$ROOT/Engine/Bridge.cpp" -o "$BUILD/obj/Bridge.o"
"$CXX" "${PLATFORM_FLAGS[@]}" "$BUILD"/obj/*.o -o "$ROOT/Engine/bin/astrolog" -lm
chmod 755 "$ROOT/Engine/bin/astrolog"
echo "$ROOT/Engine/bin/astrolog"
