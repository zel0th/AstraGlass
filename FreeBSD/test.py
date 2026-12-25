import datetime as dt, json, os, pathlib, sys, tempfile, subprocess, time, re
ROOT=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'FreeBSD/qt6'));import core as C
engine=C.Engine(ROOT/'Engine/bin/astrolog',ROOT/'Upstream/Astrolog');v=C.DEFAULT_INPUT;w=v|{'year':2026};results=[]
def check(name,condition):assert condition,name;results.append(name);print('PASS',name)
d=engine.chart(v);check('JD and 12 real house cusps',abs(d['julianDay']-2451544.875)<1e-8 and len(d['houseCusps'])==12)
shift=engine.chart(v|{'hour':9,'utcOffset':0});check('equivalent instant UTC',[x['longitude'] for x in d['positions']]==[x['longitude'] for x in shift['positions']]);check('filtered objects',set(x['id'] for x in engine.chart(v,{1,2},{1})['positions'])=={1,2});check('comparison engine',len(engine.comparison(v,w,False)['aspects'])>0);check('transit comparison',len(engine.comparison(v,w,True)['aspects'])>0)
for i in range(len(C.GRAPHICS)):check('graphics '+str(i),engine.graphic(v,w,i,C.DEFAULT_OBJECTS,C.DEFAULT_ASPECTS)[:2]==b'BM')
for i in range(len(C.REPORTS)):
    started=time.monotonic();report=engine.report(v,i,C.DEFAULT_OBJECTS,C.DEFAULT_ASPECTS)
    check('report '+str(i),len(report)>20)
    if C.REPORTS[i][2]=='-L':
        print('Astrocartography elapsed seconds:',round(time.monotonic()-started,2),flush=True)
        check('full astrocartography crossings and atlas cities',report.count('crosses')>=300 and 'Zenith' in report and bool(re.search(r'\d+ (?:km|mi): ',report)))
check('monthly events',len(engine.transits(v,w,{1,2},{1}))>0);check('offline atlas',len(C.atlas(ROOT/'Upstream/Astrolog/atlas.as'))==33702)
check('IANA Moscow',C.wall_offsets(v,'Europe/Moscow')==[3.0]);check('IANA fold',len(C.wall_offsets(v|{'year':2024,'month':11,'day':3,'hour':1,'minute':30},'America/New_York'))==2)
for bad in (v|{'month':13},v|{'utcOffset':float('nan')},v|{'day':32}):
    try:C.validate(bad);raise AssertionError('accepted invalid input')
    except C.PortError:check('invalid rejected',True)
try:C.wall_offsets(v|{'year':2024,'month':3,'day':10,'hour':2,'minute':30},'America/New_York');raise AssertionError('accepted gap')
except C.PortError:check('DST gap rejected',True)
try:engine.chart(v,cancel=lambda:True);raise AssertionError('cancel ignored')
except C.Cancelled:check('cancellation',True)
with tempfile.TemporaryDirectory() as tmp:
    p=pathlib.Path(tmp)/'chart.json';chart=C.saved_chart('Synthetic','Test',v);C.atomic_json(p,chart);check('compatible chart file',C.check_chart(C.load_json(p))==chart)
    p=pathlib.Path(tmp)/'charts.json';C.atomic_json(p,{'format':'AstraGlass.database.v1','charts':[]});check('catalog format',C.database(p)['charts']==[])
    p=pathlib.Path(tmp)/'index.json';C.atomic_json(p,{'schemaVersion':1,'sources':[],'records':[{'id':'synthetic','title':'Пример','body':'Синтетический текст','source':'test','sourceTitle':'Тест','bindings':['planet:1']}]});check('local source index',len(C.read_corpus(p))==1)
print(f'{len(results)} core checks passed');
