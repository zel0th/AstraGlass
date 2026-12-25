"""Stage only explicit redistributable assets. No private corpus/user data."""
import json, os, re, shutil, subprocess, sys, tempfile
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
VERSION='0.3.13.qt3'
OUT=Path(sys.argv[1]).resolve();OUT.mkdir(parents=True,exist_ok=True)
with tempfile.TemporaryDirectory(prefix='astraglass-stage-',dir=OUT) as tmp:
    stage=Path(tmp)/'stage';prefix=stage/'usr/local';share=prefix/'share/astraglass';qt=share/'qt6';engine=share/'Engine';fonts=share/'Fonts';binary=prefix/'libexec/astraglass';apps=prefix/'share/applications';bin=prefix/'bin';docs=share/'licenses'
    for p in (qt,engine,fonts,binary,apps,bin,docs):p.mkdir(parents=True)
    for f in ('core.py','gui.py'):shutil.copy2(ROOT/'FreeBSD/qt6'/f,qt/f)
    shutil.copy2(ROOT/'Engine/bin/astrolog',binary/'astrolog')
    for f in ('astrolog.as','atlas.as','timezone.as','sefstars.txt','seorbel.txt','astrolog.htm'):shutil.copy2(ROOT/'Upstream/Astrolog'/f,engine/f)
    shutil.copytree(ROOT/'Upstream/Astrolog/ephem',engine/'ephem')
    for f in ('AstraGlassAstrology.ttf','DejaVuSans.ttf','LICENSE-Astronomicon.txt','LICENSE-DejaVu.txt'):shutil.copy2(ROOT/'Resources/Fonts'/f,fonts/f)
    shutil.copy2(ROOT/'LICENSE',docs/'LICENSE');shutil.copy2(ROOT/'Upstream/Astrolog/license.htm',docs/'Astrolog-License.htm');shutil.copy2(ROOT/'scripts/import-interpretations.py',share/'import-interpretations.py');shutil.copy2(ROOT/'Resources/Interpretations.schema.json',share/'Interpretations.schema.json')
    shutil.copy2(ROOT/'FreeBSD/README.md',share/'README.md')
    python=f'/usr/local/bin/python{sys.version_info.major}.{sys.version_info.minor}'
    launcher=bin/'astraglass';launcher.write_text('#!/bin/sh\nexec '+python+' /usr/local/share/astraglass/qt6/gui.py "$@"\n');launcher.chmod(0o755)
    (apps/'astraglass.desktop').write_text('[Desktop Entry]\nType=Application\nName=AstraGlass\nComment=Local astrology workspace\nComment[ru]=Локальный астрологический атлас\nExec=astraglass\nIcon=applications-science\nTerminal=false\nCategories=Education;Science;\n')
    if sys.platform.startswith('freebsd'):
        lines=subprocess.check_output(['pkg','query','-a','%n|%v|%o'],text=True).splitlines();deps={}
        want='py'+str(sys.version_info.major)+str(sys.version_info.minor)+'-qt6-pyqt'
        for line in lines:
            name,version,origin=line.split('|',2)
            if name==want or name==f'python{sys.version_info.major}{sys.version_info.minor}':deps[name]={'version':version,'origin':origin.split('@')[0]}
        if want not in deps:raise SystemExit('Cannot identify native PyQt6 dependency')
        abi=subprocess.check_output(['pkg','config','ABI'],text=True).strip()
        manifest={'name':'astraglass','version':VERSION,'origin':'deskutils/astraglass','comment':'AstraGlass Qt 6 astrology workspace (preview)','desc':'Native Qt 6 frontend to the Astrolog 8.0 engine; user-supplied interpretations only.','maintainer':'zel0th (GitHub)','www':'https://github.com/zel0th/AstraGlass','prefix':'/usr/local','abi':abi,'licenses':['AGPLv3+'],'licenselogic':'single','deps':deps,'files':{'/'+str(p.relative_to(stage)):'-' for p in sorted(stage.rglob('*')) if p.is_file()}}
        mf=Path(tmp)/'+MANIFEST';mf.write_text(json.dumps(manifest));subprocess.run(['pkg','create','-M',str(mf),'-r',str(stage),'-o',str(OUT)],check=True)
    else:
        # Linux validation stage only; intentionally no misleading FreeBSD package.
        prefix_dest=OUT/'linux-validation-stage';shutil.copytree(stage,prefix_dest,dirs_exist_ok=True)
