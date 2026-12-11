# IANA Time Zone Database

Public-domain files from the IANA 2026f release (2026-10-27).
From `https://data.iana.org/time-zones/releases/tzcode2026f.tar.gz`
(SHA-256 `5a18da01393679ef2559214dc687563f7f3d05691f6f58b7fbc0166f3e796cd6`):
`zic.c`, `private.h`, `tzfile.h`, `version` and `LICENSE` are unchanged.
`tzdata2026f-core.tar.gz` contains 12 unchanged members selected from
`https://data.iana.org/time-zones/releases/tzdata2026f.tar.gz`
(SHA-256 of original archive `01b4a91cec5167ed48c11e8ab78f2048cead78ce94b0cafcad0ae8c5a3044d3d`).
The subset contains regional source rules, aliases, version and license only.
Its SHA-256 is `ed77e381d54edf4407f1aa42056d2cf2526d274a9175bd693028652b04b5e2d6`.

AstraGlass compiles this subset into a local executable and ships the compiled
rule data. No network is needed for startup, date calculations or builds.
