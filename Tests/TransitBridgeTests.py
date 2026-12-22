"""Verify the opt-in typed Astrolog search without SwiftUI or private data."""
from datetime import datetime, timedelta
from pathlib import Path
import json
import os
import subprocess
import time

ROOT = Path(__file__).resolve().parents[1]
ENGINE = ROOT / "Engine/bin/astrolog"
ENV = {**os.environ, "ASTROLOG": ".:./ephem", "LC_ALL": "C"}
ENV.pop("ASTR", None)
ENV.pop("ASTR800", None)
PREFIX = ["-0on~", "-YQ", "0"]
PREFERENCES = ["_u8", "-R0", "1", "2", "-RT0", "1", "2", "-RA0", "1"]
PRIMARY = datetime(2000, 1, 1, 12)


def arguments(dt: datetime, offset: float = 0):
    return ["-qb", str(dt.month), str(dt.day), str(dt.year), dt.strftime("%H:%M"),
            "0", str(-offset), "-37.6173", "55.7558", "-c", "0", "=b", "_k", "_k0", "_s"]


def run(option, args):
    return subprocess.check_output([str(ENGINE)] + ([option] if option else []) + PREFIX + args,
                                   cwd=ROOT / "Upstream/Astrolog", env=ENV, text=True, timeout=60)


def snapshot(instant):
    output = run("--json", arguments(instant) + PREFERENCES)
    return json.JSONDecoder().raw_decode(output[output.index("{"):])[0]


def longitude(instant, body):
    return next(p["longitude"] for p in snapshot(instant)["positions"] if p["id"] == body)


def typed_events(output):
    assert "ASTRAGLASS_TRANSIT_END" in output, "Missing successful search marker"
    assert "Too many transits found." not in output
    result = []
    for line in output.splitlines():
        if line.startswith("ASTRAGLASS_TRANSIT "):
            _, year, month, day, hours, natal, moving, kind = line.split()
            date = datetime(int(year), int(month), int(day)) + timedelta(hours=float(hours))
            result.append((date, int(natal), int(moving), int(kind)))
    return result


def options(date, day_only=False, offset=0):
    secondary = arguments(date, offset)[:9]
    secondary[0] = "-qbt"
    interval = ["-td", str(date.month), str(date.day), str(date.year)] if day_only else ["-t", str(date.month), str(date.year)]
    return ["_d", "96" if day_only else "2880"] + interval + secondary


def main():
    start = time.monotonic()
    query = arguments(PRIMARY) + PREFERENCES + options(datetime(2000, 1, 15))
    events = typed_events(run("--transit-events", query))
    duration = time.monotonic() - start
    assert len(events) == 4 and all(row[1] in (1, 2) and row[2] in (1, 2) and row[3] == 1 for row in events)
    candidate = next(row[0] for row in events if row[1:] == (1, 2, 1))
    # Independent native ephemeris sampling confirms the nearest civil minute.
    reference = longitude(PRIMARY, 1)
    rounded = (candidate + timedelta(seconds=30)).replace(second=0, microsecond=0)

    def orb(date):
        return abs((longitude(date, 2) - reference + 180) % 360 - 180)

    current = orb(rounded)
    assert current < 0.02 and current < orb(rounded - timedelta(minutes=1)) and current < orb(rounded + timedelta(minutes=1))
    day_events = typed_events(run("--transit-events", arguments(PRIMARY) + PREFERENCES + options(datetime(2000, 1, 6), True)))
    assert any(abs((row[0] - candidate).total_seconds()) < 3 and row[1:] == (1, 2, 1) for row in day_events)
    shifted = typed_events(run("--transit-events", arguments(PRIMARY) + PREFERENCES + options(datetime(2000, 1, 15), offset=5.75)))
    shifted_candidate = next(row[0] for row in shifted if row[1:] == (1, 2, 1))
    assert abs((shifted_candidate - timedelta(hours=5.75) - candidate).total_seconds()) < 5, "Transit timezone changed the physical event time"
    assert "ASTRAGLASS_TRANSIT" not in run(None, query), "Ordinary reports must not expose typed marker rows"
    print(json.dumps({"suite": "transit-bridge", "passed": 5, "events": len(events),
                      "searchSeconds": round(duration, 3), "candidate": candidate.isoformat(),
                      "verifiedMinute": rounded.isoformat(), "orbDegrees": current}))


if __name__ == "__main__":
    main()
