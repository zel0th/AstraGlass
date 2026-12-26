"""Standard catalog and unavailable ephemeris regression (no private data)."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ENGINE = ROOT / "Engine/bin/astrolog"
ENV = {**os.environ, "ASTROLOG": ".:./ephem", "LC_ALL": "C"}
ENV.pop("ASTR", None)
ENV.pop("ASTR800", None)
STARS = set(range(84, 134))
PLANETS = set(range(1, 11))


def chart(ids, cwd=ROOT / "Upstream/Astrolog", extra=()):
    selection = sorted(map(str, ids), key=int)
    args = ["--json", "-0on~", "-YQ", "0", "-qb", "1", "1", "2000", "12:00",
            "0", "-3", "-37.6173", "55.7558", "-c", "0", "=b", "_k", "_k0",
            "_s", *extra, "_u8", "-R0", *selection, "-RT0", *selection, "-RA0", "1"]
    output = subprocess.check_output([str(ENGINE), *args], cwd=cwd, env=ENV,
                                     text=True, timeout=30)
    return json.JSONDecoder().raw_decode(output[output.index("{"):])[0]


ordinary = chart(PLANETS)
catalog = chart(PLANETS | STARS)
stars = {p["id"]: p for p in catalog["positions"] if p["id"] in STARS}
assert set(stars) == STARS
assert all(p.get("fixedStarName") and 0 <= p["longitude"] < 360 and
           -90 <= p["latitude"] <= 90 and 1 <= p["house"] <= 12 for p in stars.values())
assert stars[84]["fixedStarName"] == "Sirius"
assert abs(stars[84]["longitude"] - 104.0853) < 0.002
assert abs(stars[84]["magnitude"] + 1.46) < 0.02
assert stars[132]["magnitude"] is None and stars[133]["magnitude"] is None
assert ordinary["positions"] == [p for p in catalog["positions"] if p["id"] in PLANETS]
assert ordinary["houseCusps"] == catalog["houseCusps"]
assert chart(PLANETS | {84, 99})["positions"] == [
    p for p in catalog["positions"] if p["id"] in PLANETS | {84, 99}]
with tempfile.TemporaryDirectory() as temporary:
    broken = Path(temporary)
    (broken / "ephem").mkdir()
    (broken / "sefstars.txt").touch()
    missing = chart(PLANETS | STARS, cwd=broken)
    available = {p["id"] for p in missing["positions"] if p["id"] in STARS}
    absent = STARS.intersection(missing["unavailableObjects"])
    # Swiss Ephemeris may have internal fallbacks for some entries.
    assert 84 in absent and len(absent) >= 1
    assert available.isdisjoint(absent) and available | absent == STARS
    assert not any(p["id"] in STARS and p["longitude"] == p["latitude"] == 0
                   for p in missing["positions"])
    assert not any(a["first"] in absent or a["second"] in absent for a in missing["aspects"])
print(json.dumps({"suite": "fixed-star-bridge", "passed": 5, "catalogObjects": len(stars),
                  "missingCatalogUnavailable": len(absent), "missingCatalogBuiltIn": len(available),
                  "siriusMagnitude": stars[84]["magnitude"]}))
