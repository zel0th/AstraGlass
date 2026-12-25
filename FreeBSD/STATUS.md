# Qt 6 port status — 25 Dec 2026

- Base: AstraGlass 0.3.13 build17, commit 9408485479c141730b3982b5a72709e85a402f5e; original C++ calculation engine and macOS code untouched.
- New UI and portable model in `FreeBSD/qt6/`, implemented on native Qt 6 Widgets/PyQt6. No private interpretation texts or personal chart data in source/staging.
- Linux amd64 validation: actual native engine built; 36 core checks (all 11 graphics, 8 reports, comparisons, timezone, cancellation, JSON); Qt 6.8.2 actual offscreen startup/dark and light chart screenshots. Linux validation stage produced, not a FreeBSD binary.
- Native FreeBSD 15.1 amd64 and aarch64 workflow uses an isolated preview branch, sequential VM jobs; no release/main update. Native `.pkg` install and launch must pass before claiming platform support.
- Boundaries of first preview documented in README.md; follow-up improvements required for complete macOS parity. In particular approximate monthly search at a fixed offset, newer time navigation range, catalog merge/restoration UI, update history, expert switches and comparison export.
