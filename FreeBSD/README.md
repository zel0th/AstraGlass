# AstraGlass Qt 6 — FreeBSD preview

An independent desktop port of AstraGlass 0.3.13, targeting FreeBSD 15.1 amd64 and aarch64. The macOS application has not been changed. The actual Astrolog/Swiss Ephemeris C++ executable and its JSON bridge are reused unchanged. The UI is Qt 6 Widgets via PyQt6; neither Python nor Qt is bundled into the package. This is a preview, not a feature-parity claim.

## Build and install

On FreeBSD, install Bash and the native PyQt6 package for an available supported system Python version (`pkg search qt6-pyqt`). Run `PYTHON=python3.11 sh FreeBSD/build.sh` (replace `python3.11` with the interpreter corresponding to the installed PyQt6 flavor). The native `.pkg` is placed in `.build/freebsd-dist/`. Install on a compatible system using `pkg add <file.pkg>` (requires privileges; inspect the package first). Launch `astraglass` or use the desktop application menu. All code is published in this repository under the existing AGPL license.

## Preview scope

- Real native natal chart, aspect lines, zodiac rulers, houses, degree marks, positions, right-hand summary and aspects, collapsible sections, local interpretation lookups.
- Chart input and offline atlas (33,702 cities), manual and system IANA UTC options, DST gap/fold handling; 40 house systems, tropical/sidereal, configurable object/aspect masks.
- Synastry/transit comparison and monthly approximate fixed-offset events with ICS export; all eleven Astrolog graphics; eight text reports.
- JSON chart files and compatible personal database storage, favorites and categories, atomic writes and last-good backup. Local interpretation JSON index compatible with macOS; public builds never include private source texts. To convert your own DOCX corpus, use `python3 /usr/local/share/astraglass/import-interpretations.py /path/to/authorized.zip --output /path/to/interpretations.json` and import the output in the app.
- PNG and PDF chart/table exports, time stepping and playback, system appearance, Russian and English UI. No automatic updates or online services.

## Intentional limitations of first Qt preview

Not full macOS feature parity: custom calendar navigation uses the modern Gregorian datetime range, while manual chart calculation supports the engine's full year range. Monthly events use a fixed explicit UTC offset and are approximate (unlike the macOS nearest-minute refinement); no automatic DST adjustment within that monthly search. Individual chart files are compatible; direct catalog import/merge and backup restoration UI, historical tzdata updater, expert switches, comparison-specific export and exact macOS layout parity are pending. Qt theme and packaging follow FreeBSD, not Liquid Glass. No actual user chart or corpus is required for verification. A build on Linux is not proof of FreeBSD compatibility; the dedicated CI jobs must build, install and test inside native FreeBSD guests for each architecture.

### Aspect inspector and colors

The Qt native chart uses the actual Astrolog 8.0 default color assignments (`astrolog.as`, `data.cpp`, `xdata.cpp`), with its original alternative light-background palette. The first aspect is shown automatically; click a row or a line in the wheel for its exact angle, orb and concise clearly identified reference, including authored interpretation passages when a compatible local index is loaded. Native comparison charts have their own aspect detail pane. The app never fabricates author-specific passages.

The preview package registers its bundled DejaVu Sans for the desktop UI, so a minimal FreeBSD desktop does not need separately installed Cyrillic fonts. Startup verifies Russian and English glyph coverage. Font licensing is included in the package.
