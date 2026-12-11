# Bundled Swiss Ephemeris data

`seas_18.se1` is the unmodified Swiss Ephemeris main asteroid file for
the 1800–2399 series. The same file provides Chiron, Pholus, Ceres, Pallas,
Juno and Vesta; AstraGlass computes positions with its embedded Astrolog
engine, not approximate display values. Dates outside the bundled
segment need an additional matching ephemeris file; the engine marks
unavailable objects rather than displaying zero-degree positions.

- Upstream: [official Swiss Ephemeris repository, pinned revision](https://github.com/aloistr/swisseph/blob/bab4682a1822be3c107b0d671aeabd0f1d832dc6/ephe/seas_18.se1).
- SHA-256: `911a60ed2d706049dab426c03ebc58978fbef20ffd22f9ad957daa2a721e7d89`.
- The file header identifies DE441-based data created on November 18, 2026.
- AstraGlass redistributes this file under the AGPL option. See the [Swiss Ephemeris notices](LICENSE-Swiss-Ephemeris.txt) and the project LICENSE.
