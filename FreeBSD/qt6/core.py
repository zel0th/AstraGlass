"""Portable AstraGlass adapter. All celestial calculations come from Astrolog."""
from __future__ import annotations
import calendar, datetime as dt, json, math, os, re, subprocess, tempfile, time, unicodedata, uuid
from pathlib import Path
from zoneinfo import ZoneInfo

DEFAULT_INPUT=dict(year=2000,month=1,day=1,hour=12,minute=0,utcOffset=3.,longitude=37.6173,latitude=55.7558,houseSystem=0,sidereal=False,usesAutomaticTimeZone=False,accountsForDaylightSavingTime=True)
DEFAULT_OBJECTS=set(range(1,11))|{16,17}; DEFAULT_ASPECTS=set(range(1,6))
PLANETS=['Земля','Солнце','Луна','Меркурий','Венера','Марс','Юпитер','Сатурн','Уран','Нептун','Плутон','Хирон','Церера','Паллада','Юнона','Веста','Северный узел','Южный узел','Лилит','Парс Фортуны','Вертекс','Восточная точка']
PLANETS_EN=['Earth','Sun','Moon','Mercury','Venus','Mars','Jupiter','Saturn','Uranus','Neptune','Pluto','Chiron','Ceres','Pallas','Juno','Vesta','North Node','South Node','Lilith','Fortune','Vertex','East Point']
GLYPHS=list('♁☉☽☿♀♂♃♄♅♆⯓⚷⚳⚴⚵⚶☊☋⚸⊗')+['\ue001','\ue002'];SIGNS=list('♈♉♊♋♌♍♎♏♐♑♒♓'); SIGN_NAMES='Овен Телец Близнецы Рак Лев Дева Весы Скорпион Стрелец Козерог Водолей Рыбы'.split();SIGN_NAMES_EN='Aries Taurus Gemini Cancer Leo Virgo Libra Scorpio Sagittarius Capricorn Aquarius Pisces'.split()
ASPECTS='Соединение Оппозиция Квадрат Трин Секстиль Квинконс Полусекстиль Полуквадрат Полутораквадрат Квинтиль Биквинтиль Полуквинтиль Септиль Новиль Биновиль Бисептиль Трисептиль Квадроновиль Тридециль Ундециль Биундециль Триундециль Квадроундециль Квинтаундециль'.split()
ASPECTS_EN='Conjunction Opposition Square Trine Sextile Quincunx Semisextile Semisquare Sesquisquare Quintile Biquintile Semiquintile Septile Novile Binovile Biseptile Triseptile Quadranovile Tridecile Undecile Biundecile Triundecile Quadriundecile Quinqueundecile'.split()
ANGLES=[0,180,90,120,60,150,30,45,135,72,144,36,360/7,40,80,720/7,1080/7,160,108,360/11,720/11,1080/11,1440/11,1800/11]
GRAPHICS=[('Натальная карта','Natal chart','-v'),('Двойная карта','Biwheel','-v'),('Композит','Composite','-v'),('Матрица аспектов','Aspect grid','-g'),('Астрокартография','Astrocartography','-L'),('Небесная сфера','Celestial sphere','-XX'),('Местный горизонт','Local horizon','-Z'),('Орбиты планет','Planet orbits','-S'),('Земной глобус','Globe','-XG'),('Эфемериды','Ephemeris','-E'),('Календарь','Calendar','-K')]
REPORTS=[('Положения','Positions','-v'),('Аспекты','Aspects','-a'),('Матрица','Grid','-g'),('Срединные точки','Midpoints','-m'),('Влияния','Influences','-j'),('Эфемериды','Ephemeris','-E'),('Календарь','Calendar','-K'),('Астрокартография','Astrocartography','-L')]
MAX_BYTES=16*1024*1024
class PortError(Exception): pass
class Cancelled(PortError): pass

def validate(values):
    v=DEFAULT_INPUT|dict(values)
    for key,lo,hi in [('year',-3000,3000),('month',1,12),('day',1,31),('hour',0,23),('minute',0,59),('houseSystem',0,39)]:
        if type(v[key]) is not int or not lo<=v[key]<=hi: raise PortError(f'Invalid {key}')
    y,m=v['year'],v['month']; leap=y%4==0 and (y<=1582 or y%100!=0 or y%400==0)
    if v['day']>[31,29 if leap else 28,31,30,31,30,31,31,30,31,30,31][m-1]: raise PortError('Invalid day')
    for key,lo,hi in [('utcOffset',-14,14),('longitude',-180,180),('latitude',-89.999,89.999)]:
        if type(v[key]) not in (int,float) or not math.isfinite(v[key]) or not lo<=v[key]<=hi: raise PortError(f'Invalid {key}')
    if type(v['sidereal']) is not bool: raise PortError('Invalid zodiac')
    return v

def args(v):
    v=validate(v)
    return ['-qb',str(v['month']),str(v['day']),str(v['year']),f"{v['hour']:02}:{v['minute']:02}",'0',str(-v['utcOffset']),str(-v['longitude']),str(v['latitude']),'-c',str(v['houseSystem']),'=b','_k','_k0','=s' if v['sidereal'] else '_s']

def prefs(objects, aspects, principal=False):
    objects=set(objects)&set(range(1,22)); aspects=set(aspects)&set(range(1,25))
    ids=list(map(str,sorted(objects|set(range(1,11)) if principal else objects)))
    return ['_u8','-R0',*ids,'-RT0',*ids,'-RA0',*map(str,sorted(aspects))]

def json_result(text):
    try: return json.JSONDecoder().raw_decode(text[text.index('{'):])[0]
    except (ValueError,TypeError) as e: raise PortError('Invalid JSON from Astrolog') from e

class Engine:
    def __init__(self, executable, resources):
        self.executable=Path(executable).resolve(); self.resources=Path(resources).resolve()
    def run(self, arguments, mode=None, graphic=False, timeout=30, cancel=lambda:False):
        if not self.executable.is_file() or not os.access(self.executable,os.X_OK): raise PortError('Astrolog engine not installed')
        if not (self.resources/'astrolog.as').is_file(): raise PortError('Astrolog data not installed')
        if cancel(): raise Cancelled('Cancelled')
        env=dict(os.environ,ASTROLOG='.:./ephem',LC_ALL='C'); env.pop('ASTR',None);env.pop('ASTR800',None)
        with tempfile.TemporaryDirectory(prefix='astrafbsd-') as name:
            folder=Path(name); out=folder/'out'; err=folder/'err'; bmp=folder/'chart.bmp';
            argv=[str(self.executable)]+([mode] if mode else [])+['-0n~' if graphic else '-0on~','-YQ','0']+list(arguments)
            if graphic: argv+=['-Xbb','-Xo',str(bmp)]
            with out.open('wb') as stdout, err.open('wb') as stderr:
                p=subprocess.Popen(argv,cwd=self.resources,env=env,stdin=subprocess.DEVNULL,stdout=stdout,stderr=stderr)
                deadline=time.monotonic()+timeout
                try:
                    while p.poll() is None:
                        if cancel(): raise Cancelled('Cancelled')
                        if time.monotonic()>deadline: raise PortError('Astrolog timed out')
                        if sum(x.stat().st_size for x in (out,err,bmp) if x.exists())>MAX_BYTES: raise PortError('Output too large')
                        time.sleep(.025)
                finally:
                    if p.poll() is None:
                        p.terminate()
                        try: p.wait(timeout=.5)
                        except subprocess.TimeoutExpired: p.kill();p.wait(timeout=2)
            if cancel(): raise Cancelled('Cancelled')
            if sum(x.stat().st_size for x in (out,err,bmp) if x.exists())>MAX_BYTES: raise PortError('Output too large')
            text=out.read_text(encoding='utf-8',errors='replace')
            if p.returncode!=0: raise PortError('Astrolog: '+(err.read_text(errors='replace')+text)[:1000])
            if graphic:
                data=bmp.read_bytes() if bmp.exists() else b''
                if len(data)<54 or data[:2]!=b'BM': raise PortError('Invalid image')
                return data
            return text
    def chart(self, v, objects=DEFAULT_OBJECTS, aspects=DEFAULT_ASPECTS, cancel=lambda:False):
        d=json_result(self.run(args(v)+prefs(objects,aspects,True),'--json',timeout=20,cancel=cancel))
        try:
            if len(d['houseCusps'])!=12 or len(d['positions'])<10 or any(not math.isfinite(x) for x in d['houseCusps']): raise ValueError()
            if any(not all(math.isfinite(p[k]) for k in ('longitude','latitude','speed')) for p in d['positions']):raise ValueError()
            if not math.isfinite(d['julianDay']): raise ValueError()
            d['positions']=[p for p in d['positions'] if p['id'] in objects]
            ids={p['id'] for p in d['positions']};d['aspects']=[a for a in d['aspects'] if a['first'] in ids and a['second'] in ids and a['kind'] in aspects]
            d['unavailableObjects']=[i for i in d['unavailableObjects'] if i in objects]
        except (ValueError,KeyError,TypeError) as e: raise PortError('Invalid chart') from e
        return d
    def comparison(self,v,w,transit,objects=DEFAULT_OBJECTS,aspects=DEFAULT_ASPECTS,cancel=lambda:False):
        w=validate(w)|{'sidereal':v['sidereal'],'houseSystem':v['houseSystem']}
        p=self.chart(v,objects,aspects,cancel);s=self.chart(w,objects,aspects,cancel)
        second=args(w)[:9];second[0]='-qb2'
        d=json_result(self.run(args(v)+prefs(objects,aspects)+second+['-rt' if transit else '-r0','nul','nul'],'--comparison-json',timeout=20,cancel=cancel))
        a={x['id'] for x in p['positions']}; b={x['id'] for x in s['positions']}
        return {'primary':p,'secondary':s,'aspects':[x for x in d['aspects'] if x['first'] in a and x['second'] in b and x['kind'] in aspects]}
    def graphic(self,v,w,index,objects,aspects,cancel=lambda:False):
        options=args(v)+prefs(objects,aspects)
        if index in (1,2):
            second=args(w)[:9];second[0]='-qb2';options+=second+['-rc' if index==2 else '-r0','nul','nul']
        return self.run(options+[GRAPHICS[index][2],'-Xw','1200','1000','=Xr','-Xs','200'],graphic=True,timeout=40,cancel=cancel)
    def report(self,v,index,objects,aspects,cancel=lambda:False):
        # Astrocartography lists nearby atlas cities for every crossing. A full
        # report may scan 33,702 cities hundreds of times; slow ARM guests
        # need a longer *bounded* budget, while cancellation stays immediate.
        switch=REPORTS[index][2]
        return self.run(args(v)+prefs(objects,aspects)+[switch],timeout=180 if switch=='-L' else 30,cancel=cancel)
    def transits(self,v,w,objects,aspects,cancel=lambda:False):
        w=validate(w)|{'day':1,'hour':0,'minute':0}; second=args(w)[:9];second[0]='-qbt'
        txt=self.run(args(v)+prefs(objects,aspects)+['_d','2880','-t',str(w['month']),str(w['year'])]+second,'--transit-events',timeout=60,cancel=cancel)
        if 'ASTRAGLASS_TRANSIT_END' not in txt or 'Too many transits found.' in txt:raise PortError('Incomplete transit search')
        events=[]
        for line in txt.splitlines():
            if line.startswith('ASTRAGLASS_TRANSIT '):
                _,y,m,d,h,n,t,a=line.split(); when=dt.datetime(int(y),int(m),1)+dt.timedelta(days=int(d)-1,hours=float(h)); events.append((when,int(n),int(t),int(a)))
        return sorted(set(events))

def load_json(path,limit=64*1024*1024):
    if Path(path).stat().st_size>limit: raise PortError('File is too large')
    return json.loads(Path(path).read_text(encoding='utf-8'))
def atomic_json(path,obj):
    path=Path(path);path.parent.mkdir(parents=True,exist_ok=True,mode=0o700)
    with tempfile.NamedTemporaryFile('w',encoding='utf-8',dir=path.parent,delete=False) as f:
        temp=Path(f.name)
        try: json.dump(obj,f,ensure_ascii=False,indent=2,allow_nan=False);f.flush();os.fsync(f.fileno())
        except BaseException: temp.unlink(missing_ok=True);raise
    try: os.replace(temp,path)
    finally:temp.unlink(missing_ok=True)
def saved_chart(title,place,v): return {'format':'AstraGlass.chart.v1','title':title,'place':place,'input':validate(v)}
def check_chart(chart):
    if chart.get('format')!='AstraGlass.chart.v1' or not isinstance(chart.get('title'),str) or not isinstance(chart.get('place'),str):raise PortError('Invalid chart format')
    return saved_chart(chart['title'],chart['place'],chart['input'])
def database(path):
    if not Path(path).exists():return {'format':'AstraGlass.database.v1','charts':[]}
    d=load_json(path)
    if d.get('format')!='AstraGlass.database.v1': raise PortError('Invalid database format')
    ids=set()
    for r in d['charts']:
        uid=uuid.UUID(r['id']);
        if uid in ids: raise PortError('Duplicate ID')
        ids.add(uid);check_chart(r['chart']);dt.datetime.fromisoformat(r['createdAt'].replace('Z','+00:00'));dt.datetime.fromisoformat(r['updatedAt'].replace('Z','+00:00'))
    return d

def norm(s):return ''.join(c for c in unicodedata.normalize('NFKD',s.casefold().replace('ё','е')) if not unicodedata.combining(c))
def atlas(path):
    zone=''; cities=[]
    for line in Path(path).read_text(encoding='utf-8').splitlines():
        f=line.split('\t')
        if len(f)<4:continue
        try:lon=-float(f[0]);lat=float(f[1])
        except ValueError:continue
        if len(f)>=5 and f[4].strip():zone=f[4].strip()
        if zone and -180<=lon<=180 and -90<=lat<=90:cities.append((f[3],f[2],lat,lon,zone))
    return cities

def wall_offsets(v,zone):
    v=validate(v)
    if v['year']<1583: raise PortError('Use manual offset before 1583')
    naive=dt.datetime(v['year'],v['month'],v['day'],v['hour'],v['minute']); tz=ZoneInfo(zone); offsets=[]
    for fold in (0,1):
        value=naive.replace(tzinfo=tz,fold=fold);back=value.astimezone(dt.timezone.utc).astimezone(tz).replace(tzinfo=None)
        if back==naive:
            offset=value.utcoffset()
            if not v.get('accountsForDaylightSavingTime',True):offset-=value.dst() or dt.timedelta()
            n=offset.total_seconds()/3600
            if n not in offsets:offsets.append(n)
    if not offsets:raise PortError('Nonexistent local time (DST transition)')
    return offsets

def read_corpus(path):
    d=load_json(path,256_000_000);r=d.get('records',[])
    if d.get('schemaVersion')!=1 or not isinstance(r,list) or len({x['id'] for x in r})!=len(r):raise PortError('Invalid interpretation index')
    for x in r:
        if not all(isinstance(x.get(k),str) for k in ('title','body','source','sourceTitle')) or not isinstance(x.get('bindings'),list): raise PortError('Invalid interpretation record')
    return [x for x in r if len(re.findall('[А-Яа-яЁё]',x['body']))>=2*len(re.findall('[A-Za-z]',x['body'])) and re.search('[А-Яа-яЁё]',x['title'])]
