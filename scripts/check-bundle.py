#!/usr/bin/env python3
"""Validate the installed bundle, including helper execution after relocation."""
from datetime import datetime
from zoneinfo import ZoneInfo
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

app = Path(sys.argv[1]).resolve()
resources = app / 'Contents/Resources'
helper = app / 'Contents/Helpers/astrolog'
assert not (resources / 'interpretations-txt3.json').exists(), 'Retired Txt3 corpus must not ship'
assert helper.is_file() and os.access(helper, os.X_OK), 'Astrolog helper must be executable'
assert os.access(app / 'Contents/MacOS/AstraGlass', os.X_OK), 'App must be executable'
zic = app / 'Contents/Helpers/zic'
assert os.access(zic, os.X_OK), 'Bundled compiler must be executable'
tz_version = (resources / 'TimeZones/version').read_text().strip()
assert '2026f' == tz_version and tz_version in subprocess.check_output([zic, '--version'], text=True)
for zone in ['Europe/Moscow', 'America/New_York', 'Australia/Lord_Howe', 'Asia/Kolkata']:
    assert (resources / 'TimeZones/zoneinfo' / zone).read_bytes()[:4] == b'TZif'
for zone, data in {
        'Europe/Moscow': [(1985, 1, 3), (1985, 7, 4), (2026, 7, 3)],
        'America/New_York': [(2399, 1, -5), (2399, 7, -4)]}.items():
    with (resources / 'TimeZones/zoneinfo' / zone).open('rb') as handle:
        bundled_zone = ZoneInfo.from_file(handle)
    for year, month, expected_hours in data:
        assert datetime(year, month, 15, 12, tzinfo=bundled_zone).utcoffset().total_seconds() == 3600 * expected_hours
for name in ['Engine/atlas.as', 'Engine/timezone.as', 'Engine/astrolog.as',
             'Engine/ephem/seas_18.se1', 'Engine/ephem/LICENSE-Swiss-Ephemeris.txt',
             'Fonts/AstraGlassAstrology.ttf', 'Fonts/LICENSE-Astronomicon.txt', 'Fonts/DejaVuSans.ttf', 'Fonts/LICENSE-DejaVu.txt',
             'en.lproj/Localizable.strings', 'ru.lproj/Localizable.strings', 'Robson1923.json']:
    assert (resources / name).is_file(), 'Missing resource: ' + name

robson = resources / 'Robson1923.json'
expected = Path(__file__).resolve().parents[1] / 'Resources/Robson1923.json'
assert hashlib.sha256(robson.read_bytes()).digest() == hashlib.sha256(expected.read_bytes()).digest(), 'Bundled Robson index changed'
robson_data = json.loads(robson.read_text())
assert len(robson_data['records']) == 333 and robson_data['sources'][0]['publicationYear'] == 1923

assert hashlib.sha256((resources / 'Engine/ephem/seas_18.se1').read_bytes()).hexdigest() == (
    '911a60ed2d706049dab426c03ebc58978fbef20ffd22f9ad957daa2a721e7d89'), 'Bundled asteroid ephemeris changed'

with tempfile.TemporaryDirectory(prefix='AstraGlass relocated ') as folder:
    relocated = Path(folder) / 'AstraGlass.app'
    shutil.copytree(app, relocated)
    engine = relocated / 'Contents/Helpers/astrolog'
    env = dict(os.environ, ASTROLOG=str(relocated / 'Contents/Resources/Engine'))
    args = ['-qb', '1', '1', '2000', '12:00', '0', '-3', '-37.6173', '55.7558', '_k', '_k0']
    result = subprocess.run([str(engine), '--json', *args], cwd=folder, env=env,
                            capture_output=True, text=True, timeout=20, check=True)
    chart = json.loads(result.stdout[result.stdout.index('{'):result.stdout.rindex('}') + 1])
    assert len(chart['positions']) >= 10 and len(chart['houseCusps']) == 12
    # Run the same way as the Swift app: use the bundle Engine directory as
    # cwd with relative Swiss Ephemeris paths, even after relocation.
    engine_resources = relocated / 'Contents/Resources/Engine'
    chiron = subprocess.run(
        [str(engine), '--json', *args, '=b', '-R0', '1', '11', '-RT0', '1', '11'],
        cwd=engine_resources, env=dict(os.environ, ASTROLOG='.:./ephem'),
        capture_output=True, text=True, timeout=20, check=True)
    data = json.loads(chiron.stdout[chiron.stdout.index('{'):chiron.stdout.rindex('}') + 1])
    assert 11 not in data['unavailableObjects'] and any(spot['id'] == 11 and 0 < spot['longitude'] < 360
                                                       for spot in data['positions']), 'Chiron missing after relocation'
    second = ['-qb2', '6', '1', '2000', '12:00', '0', '-3', '-37.6173', '55.7558']
    report = subprocess.run([str(engine), *args, *second, '-r0', 'nul', 'nul', '-a'],
                            cwd=folder, env=env, capture_output=True, timeout=30, check=True)
    assert len(report.stdout) > 100, 'Empty synastry report'
    for mode in ['-r0', '-rt']:
        comparison = subprocess.run([str(engine), '--comparison-json', *args, *second, mode, 'nul', 'nul'],
                                    cwd=folder, env=env, capture_output=True, text=True, timeout=20, check=True)
        grid = json.loads(comparison.stdout[comparison.stdout.index('{'):comparison.stdout.rindex('}') + 1])
        assert grid['aspects'], 'Empty native comparison grid'
        assert any(a['first'] == 1 and a['second'] == 3 and a['kind'] == 2 for a in grid['aspects']), 'Missing Sun-Mercury cross-chart opposition'
    bitmap = Path(folder) / 'relocated.bmp'
    subprocess.run([str(engine), *args, '-v', '-Xw', '600', '600', '-Xbb', '-Xo', str(bitmap)],
                   cwd=folder, env=env, capture_output=True, timeout=40, check=True)
    assert bitmap.read_bytes()[:2] == b'BM', 'Invalid graphics output'
print('Bundle verified: resources, executable permissions, relocated natal/comparison grids/reports/graphics')
