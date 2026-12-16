# AstraGlass — continuation checkpoint

Updated 16 December 2026 (Moscow) · **0.3.11**

## Repository and authorization
- Continue this repository, not the old AstrologMac project.
- Public repository: https://github.com/zel0th/AstraGlass
- User authorized full source and compiled public app/DMG publication; personal author texts stay private.
- No subagents unless explicitly requested. Keep this file below 100 lines.

## Current implementation
- Native macOS 27 SwiftUI app; Astrolog 8.0 in Contents/Helpers with runtime data and licenses.
- Offline atlas: 33,702 cities, filtering from first character, Russian aliases, historical UTC/DST, bundled and updatable IANA tzdb.
- Bundled astrology font including traditional Pluto, explicit object colors (Sun/Mars red), 40 house-system explanations.
- Settings for language, objects/aspects, appearance and installed interpretation collections.
- Atomic versioned JSON chart database with backup, autosave, reopen/edit/second-chart/delete and whole-database merge import/export.
- Local Podvodny corpus: 823 sections / 4 documents. Russian-only lookup/search/PDF; absent custom corpus hidden.
- Txt3 remains retired: hidden from settings, excluded by build whitelist and package validators; original kept only in PrivateCorpus.
- Responsive ChartDashboardLayout, proportional glyph scaling, bottom summary strip; inspector default 800, resizable 360–1200.

## 0.3.11
- New and reopened charts show the right-hand aspect list. Rows follow the active wheel, ordered by absolute orb. Synastry and transits use their directed comparison grids.
- Row and wheel selections share the same interpretation lookup. Back to aspects is available above details, including missing libraries or passages. The ruler and sign palettes are unchanged.
- Run bash scripts/test-workspace.sh for navigation, filtering and synthetic library checks. No private interpretation data is needed.
- Public release workflow verifies release/0.3.11 before main. Verify v0.3.11 downloads and SHA256SUMS, then fast-forward gh-pages with site/ only.

## 0.3.10
- The shared native wheel pairs each sign with its modern ruler at 68% of the sign font size. Both are upright and anchored in the zodiac band independently of calculated objects. The pair selects the sign and names its ruler in RU/EN.
- No changes to inner positions, house sectors, axes, aspects, engine or chart data.
- Resource tests check all twelve rulers at five sizes and five rotations, including sector boundaries and separate click targets.

## 0.3.9
- Real ASC–DSC and MC–IC axes use engine angles, not house cusps. A blue dotted line replaces each conjunction badge; the aspect remains selectable.
- Enlarged natal glyphs and house numbers to similar visual size. Both lunar nodes use Astrolog Dark Cyan. Added bundled Vertex and East Point icons and retired Charon.
- Bundled Swiss Ephemeris asteroid data for 1800–2399; Chiron only appears with data and when enabled.
- New charts default to historical DST; existing charts preserve their offsets. City/date rules use bundled IANA 2026f, updated on demand in Settings. Each chart can override only the seasonal component.
- macOS release workflow runs the real-engine, placement, font, DST, workspace, PDF, and relocated package checks.

## 0.3.8 changes
- Natal wheel uses a single ordered row of smaller unboxed glyphs. Dense placements fan out from true positions while aspect vertices stay unchanged. Conjunction controls keep their size.
- Removed dashboard heading and low-value hints; tighter summary yields more space to the wheel. The built-in font now contains an app-specific Charon mark.
- A personal bundle preserves its corpus in Application Support for upgrades. Public builds remain corpus-free. The inspector can import the index or restore it from an older personal .app.
- Linux: verified localization catalogs, glyph generation and patch whitespace; run `scripts/test-resources.sh`, `scripts/test.sh`, `scripts/test-workspace.sh`, `scripts/test-pdf.sh` and inspect the packaged native UI on macOS 27 before publishing. See RELEASE-0.3.8.md.

## 0.3.7 changes
- The existing comparison cards identify the outer primary and inner second chart or transit date in RU/EN. Planet rendering is unchanged.
- Both saved-chart lists reuse the chart UTC summary. Storage format, calculations and exports are unchanged.
- Workspace regression uses a temporary database and real Astrolog. Both 2014-10-26 01:30 Europe/Moscow occurrences (+04, +03) survive save and reopen. Both modes match the expected Julian days.
- Core 19, atlas 27, workspace 17 groups, bundled engine, database, resources, localization and PDF passed on macOS 27.2.1 arm64.
- Public packaging only. Read-only DMG checks and ZIP verification passed. No install over the user's app.
- GUI from the extracted public ZIP, isolated database: saved both occurrences, quit, reopened them via My Charts and From Library. Synastry and Transits displayed both headings, offsets and two sets of glyphs. Moon positions 26°03′ / 26°36′ Scorpio also matched the transit table.
- English site at https://zel0th.github.io/AstraGlass/ (HTTPS 200, verified byte-for-byte). Publish only site/ to gh-pages. Normal fast-forward updates only.
- Release https://github.com/zel0th/AstraGlass/releases/tag/v0.3.7 uses the public DMG, ZIP, git archive of the tagged source and SHA256SUMS. See docs/validation/distribution-0.3.7.json.

## 0.3.6 changes
- Planet/point leaders and colored dots now share the exact aspect vertex radius and longitude in natal and comparison wheels.
- Removed degrees beside glyphs; retained retrograde marks and precise positions in tables, tooltips and inspector.
- Glyph sizes reduced 25→22 pt (natal), 18→16 pt (comparison); proportional scaling and conservative collision spacing retained.
- Shared ChartWheel also updates native exports. No engine, corpus or chart-database changes.

## 0.3.5 delivered changes
- Native wheel: zodiac .84–1R, 360° scale .78–.84R, house annulus .68–.78R; numbers centered; planets inside .68R.
- Lilac opposition shared by native wheels, tables and natal exports; IC and selectable sectors preserved.
- Typed engine comparison serializes genuine FCreateGridRelation with directed pairs and same-body conjunctions.
- Synastry/transits: native biwheel or localized table. Primary zodiac/houses; secondary bodies have dashed outlines.
- Comparison clears on input/settings changes and cancellation; inspector identifies chart ①/② and generic interpretation scope.
- Core 19 groups and atlas 27 checks passed; GUI verified biwheels/tables, secondary Sun, transitions and lilac opposition.
- Explicit viewport sizing avoids layout feedback; 15 ps samples over 30 s: 0.0% CPU, GUI RSS 181.6–214.6 MiB.
- Final geometry tests pass for 22 clustered bodies in each row, full rectangles contained in the inner field.
- Workspace 16 groups, PDF 18 A4 pages / all 45 paragraphs, localization 302 keys passed. Both packages verified.

## 0.3.4 requested changes
- IC added at MC + 180°, in the shared native wheel and exports.
- Every painted house annulus is a button using the same Path for hit testing; actual unequal cusps and 0° wrap are preserved.
- Selecting a house opens its existing inspector with house/cusp-sign passages and highlights the sector, border and number.
- House buttons are below planets/signs/aspects; their content shape excludes the center and outer zodiac band. VoiceOver labels included.
- Previous 0.3.3: selectable conjunction badges, shared aspect colors, house tints, calendar pickers and saved-chart editor chooser remain.

## Reproduce
```sh
bash scripts/test.sh
bash scripts/test-workspace.sh
bash scripts/test-bundle-engine.sh
bash scripts/test-database.sh
bash scripts/test-resources.sh
bash scripts/test-pdf.sh
python3 scripts/check-localizations.py
bash scripts/package.sh --public
```

## Distribution and boundaries
- Public source/release excludes PrivateCorpus, interpretations*.json, books, personal charts and personal packages.
- Personal DMG includes Podvodny; deliver privately. Both packages embed Astrolog, no Homebrew required.
- hdiutil requires native runtime here; restricted shell cannot configure disk-image device.
- Run packaging modes sequentially: both rebuild the same Engine/bin/astrolog output.
- Ad-hoc signing only, no Developer ID/notarization. No full Astrolog parity; see FEATURES.md.
- Some minor bodies need extra ephemerides; no fabricated positions. Progressions, animation and .as import remain future work.
- Previous performance: 100 calculations, mean 36.53 ms; GUI 182.28 MiB/2.618% CPU exploratory, not controlled idle. See PERFORMANCE.md.
