#!/bin/bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INPUT="$ROOT/Upstream/IANA-tz"
DEST="$(cd "$1" && pwd)"
HELPERS="$DEST/Contents/Helpers"
RESOURCES="$DEST/Contents/Resources/TimeZones"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/AstraGlass-timezones.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

VERSION="$(tr -d '\r\n' < "$INPUT/version")"
case "$VERSION" in 2026f) ;; *) echo "Unexpected IANA compiler version" >&2; exit 1 ;; esac
ARCHIVE="$INPUT/tzdata2026f-core.tar.gz"
echo "ed77e381d54edf4407f1aa42056d2cf2526d274a9175bd693028652b04b5e2d6  $ARCHIVE" | shasum -a 256 -c
cat > "$WORK/tzdir.h" <<'HEADER'
#define TZDEFAULT "/etc/localtime"
#define TZDIR "/usr/share/zoneinfo"
HEADER
cat > "$WORK/version.h" <<HEADER
static char const PKGVERSION[] = "(IANA tzcode) ";
static char const TZVERSION[] = "$VERSION";
static char const REPORT_BUGS_TO[] = "tz@iana.org";
HEADER

mkdir -p "$HELPERS" "$RESOURCES"
PLATFORM_FLAGS=()
if [[ "$(uname -s)" == Darwin ]]; then
  PLATFORM_FLAGS=(-arch arm64 -mmacosx-version-min=27.0)
fi
"${CC:-cc}" "${PLATFORM_FLAGS[@]}" -O2 -std=gnu17 -DHAVE_GETTEXT=0 -I"$WORK" "$INPUT/zic.c" -o "$HELPERS/zic"

# Treat only the pinned IANA archive as build input. Do not unpack paths
# from it; copy the data files we need into a disposable working directory.
FILES=(africa antarctica asia australasia europe northamerica southamerica etcetera factory backward)
for file in "${FILES[@]}"; do
  tar -xOzf "$ARCHIVE" "$file" > "$WORK/$file"
done
(
  cd "$WORK"
  LC_ALL=C "$HELPERS/zic" -b fat -R @13601088000 -d "$WORK/zoneinfo" "${FILES[@]}"
)
test -s "$WORK/zoneinfo/Europe/Moscow"
test -s "$WORK/zoneinfo/America/New_York"
rm -rf "$RESOURCES/zoneinfo"
mv "$WORK/zoneinfo" "$RESOURCES/zoneinfo"
cp "$INPUT/version" "$RESOURCES/version"
cp "$INPUT/LICENSE" "$RESOURCES/LICENSE-IANA.txt"
