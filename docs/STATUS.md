# AstraGlass — continuation checkpoint

Updated 25 December 2026 (Moscow) · **chart inspector CI preview 0.3.13 (build 17); not released**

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
- Responsive ChartDashboardLayout, proportional glyph scaling, bottom summary strip; native chart inspector ideal 460, other sections 800, resizable 360–1200.

## Robson fixed-star historical collection (staged, not released)
- Independent, Russian public-domain 1923 Cecil Palmer index: 333 verified entries, 31 of 50 catalog objects, 213 exact one-planet conjunctions. Printed pages, author and source SHA-256 retained. Missing printed pp.120/135 disclosed; conditional entries search-only, no invented text. Alcyone/Pleiades distinction, M31/Vertex distinction, historical warnings explicit.
- Native library picker, automatic exact star supplement independent of active private corpus, no overwrite or generic substitution. Public and personal package carry only the explicitly whitelisted Robson resource in addition to preexisting private-corpus policy. Source audit: docs/ROBSON-1923.md. Native workspace test and package checks added; macOS GUI not yet tested.

## Native fixed-star research and optional chart layer (staged, not released)
- Independent Research → Stars table. Astrolog 8.00's 50 standard catalog entries (IDs 84–133, including three special objects), actual per-chart ecliptic longitude/latitude, house, apparent magnitude or unknown; missing catalog entries are explicitly unavailable, not zero positions.
- Default conjunctions with enabled planets/points only (ecliptic longitude, 1° orb adjustable 0.1–3°); separate searchable/sortable all-positions mode. Settings opt in to distinct selectable star layer; legacy preferences remain off. Native natal and comparison wheels render compact clickable star markers without recalculating planet placement. Planet distribution remains independent. Legacy engine textual reports, graphics and monthly transit search retain previous options.
- No star passages are included in the repository. Existing connected author library has no explicit fixed-star sections; show missing interpretation honestly. Future library files may provide exact `star:<id>` or `star-conjunction:<minID>:<maxID>` bindings. No generic fallback.
- Linux: actual bridge 50/50; missing-star fixture rejects 48 unavailable objects, retains 2 real Swiss Ephemeris built-ins; legacy graphics 7/7, transit bridge 5/5, Swift core 19/19, 325 RU/EN keys, all Swift files parsed. Native workspace and resource tests added but not executed on Linux.
- Native acceptance: build/test/workspace/resource/PDF on macOS only once prior CI completes; verify RU/EN settings and restart persistence, research modes and selected rows, missing interpretation, 0/1/50 selected entries, natal/synastry/transit marker density at minimum and maximized sizes, PDF output and keyboard selection. No public release before native checks.

## Compact chart inspector milestone (0.3.13, not released)
- Baseline is the green native CI preview 0.3.12, commit 295f03852018a66fa10cace4ca5223c5f1716461; stable main/release unchanged.
- Native natal chart inspector only: current filtered snapshot and matching input metadata, selectable cusps and objects, longitude/latitude/motion, visible-object element/modality/polarity/house-quality totals. Includes enabled calculated points, excludes invalid/hidden/unavailable positions; not a claim of identical Astrolog legacy counts.
- Summary and groups can collapse; compact rows; scrollable upper content is bounded to 52% of available height (44% when reading details) including header, for normal window sizes. Other sections retain their aspect grids and interpretation views with no natal fallback.
- Added real-engine and synthetic data/classification, selection, stale input, section isolation and height-budget tests in WorkspaceTests. Local Linux Astrolog build, TransitBridgeTests 5/5, engine preferences/graphics 7/7, localization (302 keys) and Swift tree-sitter parse (no new errors) passed; these do not establish native UI layout. Verify at 360/460/800 pt and min-height/maximized windows, both languages, enabled minor bodies, and absent interpretations on native macOS. Isolated preview branch codex/chart-inspector-0.3.13, artifact astraglass-preview-0.3.13. No native 0.3.13 CI yet.

## Staged time navigation and transit search (not released)
- Time menu: +/- and a persisted one-minute/hour/civil-day/calendar-month step. The natal sections change the primary chart; synastry/transits change only the working second chart. Bare keys and keypad keys are scoped to the active chart window; editing fields/sheets are excluded.
- Calendar month clamps the day; fixed offsets use Astrolog's Julian/Gregorian switch. Automatic minutes/hours follow elapsed UTC across DST; civil day/month retain local time and reject gaps.
- Transits: day slider, step controls and opt-in monthly event search. Typed candidates come from Astrolog's own transit search (2880 segments); a chosen event is re-evaluated with the actual ephemeris and refined to the best supported minute. IANA conversion uses the existing history policy; candidate search is Gregorian from 1583.
- Cancelled/stale tasks cannot publish; no repeated search while idle; explicit playback described below. Successful jump selects the matching directed aspect.
- Cloud Linux: compiled Astrolog, passed TransitBridgeTests.py 5/5, engine preferences/graphics 7/7, localization 302 keys; Jan 6 2000 synthetic conjunction candidate 07:23:57 UTC refined to 07:24 (orb 0.0003289°), adjacent minutes further away. Default 143-event search took ~0.67 s (single synthetic test, not a GUI benchmark).
- The 0.3.12 macOS SwiftUI CI build passed; manual keyboard/slider/focus behavior remains unverified; added native workspace tests for DST, navigation, month boundaries, actual event jump and stale cancellation. Run `.github/workflows/public-macos-release.yml` on the isolated preview branch (not main; push or manual dispatch; publish job is main-only) after prior CI completes. Test manually on a separate instance: +/− and keypad, text fields, repeated steps, persistence, DST fold and monthly jump. The earlier preview was 0.3.12/16; stable release links and publishing guard remain at 0.3.11.

## 0.3.11
- New and reopened charts show the right-hand aspect list. Rows follow the active wheel, ordered by absolute orb. Synastry and transits use their directed comparison grids.
- Row and wheel selections share the same interpretation lookup. Back to aspects is available above details, including missing libraries or passages. The ruler and sign palettes are unchanged.
- Run bash scripts/test-workspace.sh for navigation, filtering and synthetic library checks. No private interpretation data is needed.
## Staged library, playback and report milestone (not released)
- Animation in chart/synastry/transits: forward/back, pause (⌘⇧P), persisted maximum 1/2/4 steps per second and existing minute/hour/day/month step. The current frame and date remain visible until a new real Astrolog result is ready. Requests are sequential; pause, section/input/settings change, explicit calculation and loss of active scene cancel pending work. A played date is a working copy, not an edit of a stored record.
- Local database v1 preserves optional person/event and favorite fields, filters and date search. Select a primary record and then Compare on another; use existing directed synastry without saving either. Older JSON still decodes; metadata survives date/title edits and whole-database merge. Revision timestamps remain distinct even for edits within a second.
- Recovery is explicit with a confirmation dialog, validates the prior backup, preserves any current bytes under a separate unique file (even corrupt JSON) and never overwrites the backup. No automatic restore.
- Transit calendar exports the current month's **approximate** Astrolog candidates as private UTC VEVENTs (.ics, UTF-8/CRLF, octet folding, text escaped); no calendar access, reminders, account or event insertion. For nearest-minute verification select a row in AstraGlass. The comparison PDF's biwheel, two sets of positions and directed aspect orbs are read from the same real comparison snapshot; no author texts are included in this new report.
- Help → Check for updates on GitHub opens the official release page only, no automatic network check or downloads. Keyboard scope, stored playback settings, local recovery and one-frame-in-flight design improve consistency and memory bounds. No new GUI CPU/RSS measurement; do not claim a performance improvement without native profiling.
- Linux: Astrolog build; TransitBridgeTests 5/5, engine preferences/graphics 7/7, localization 302 keys; changed Swift files parse (syntax-only). Native workspace/database/PDF tests added for DST fold playback/cancellation, saved-chart comparison, backward compatibility, corrupt-file recovery, UTC ICS/escaping/folding and directed comparison PDF. Native CI 0.3.12 compilation and PDF checks passed; GUI playback/frame pacing still needs manual verification; do not publish stable release until reviewed. Workflow runs these tests on pushes exclusively to the named preview branch (or manual dispatch), with artifact astraglass-preview-0.3.12 and version 0.3.12 build 16. The existing stable publishing job requires main and 0.3.11; do not merge this preview or change the publishing guard until review.

## Previous milestones
- 0.3.10–0.3.4: native wheel ruler symbols, true axes, selectable houses and aspects, comparison grids, explicit UTC offsets, ephemeris data and local interpretation preservation. Prior inspection details are available in git history and release notes.
- macOS 27.2.1 native prior baseline: Core 19, atlas 27, workspace 17 groups, bundled engine, database, resources, localization and PDF passed; this is not evidence that the new milestone builds.
- 0.3.7 public release used public DMG/ZIP, tagged source archive and SHA256SUMS; personal author corpus not published.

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
- Some minor bodies need extra ephemerides; no fabricated positions. Progressions, animated native Astrolog graphics and .as import remain future work.
- Previous performance: 100 calculations, mean 36.53 ms; GUI 182.28 MiB/2.618% CPU exploratory, not controlled idle. See PERFORMANCE.md.
