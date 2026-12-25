#!/usr/bin/env python3
"""Qt 6 desktop frontend for AstraGlass; no Apple frameworks or web view."""
from __future__ import annotations
import argparse, datetime as dt, json, math, os, sys, threading, uuid
from pathlib import Path
from PyQt6.QtCore import Qt, QPointF, QRectF, QTimer, QObject, QRunnable, QThreadPool, pyqtSignal, QLocale
from PyQt6.QtGui import QColor, QFont, QFontDatabase, QPainter, QPen, QBrush, QImage, QPixmap, QAction, QKeySequence, QPdfWriter, QPageSize, QRawFont
from PyQt6.QtWidgets import *
import core as C

RU=os.environ.get('ASTRAGLASS_LANGUAGE', 'ru' if QLocale.system().language()==QLocale.Language.Russian else 'en')=='ru'
def tr(ru,en): return ru if RU else en
P=C.PLANETS if RU else C.PLANETS_EN; A=C.ASPECTS if RU else C.ASPECTS_EN; S=C.SIGN_NAMES if RU else C.SIGN_NAMES_EN
HOUSE_RU=['Плацидус','Кох','Равнодомная','Кампано','Меридианная','Региомонтан','Порфирий','Морин','Топоцентрическая','Алькабициус','Крусинский','Равнодомная (MC)','Пуллен (S.Ratio)','Пуллен (S.Delta)','Целые знаки','Ведическая','Шрипати','Горизонтальная','APC','Картер','Sunshine','Савар A','Без домов','Целые знаки (MC)','Ведическая (MC)','Равнодомная (сбаланс.)','Целые знаки (сбаланс.)','Ведическая (сбаланс.)','Равнодомная (EP)','Целые знаки (EP)','Ведическая (EP)','Равнодомная (Антивертекс)','Целые знаки (Антивертекс)','Ведическая (Антивертекс)','Порфирий (EP)','Порфирий (Антивертекс)','Пуллен (SR, EP)','Пуллен (SR, Антивертекс)','Пуллен (SD, EP)','Пуллен (SD, Антивертекс)']
HOUSE_EN=['Placidus','Koch','Equal','Campanus','Meridian','Regiomontanus','Porphyry','Morinus','Topocentric','Alcabitius','Krusinski','Equal (MC)','Pullen (S.Ratio)','Pullen (S.Delta)','Whole signs','Vedic','Sripati','Horizon','APC','Carter','Sunshine','Savard A','No houses','Whole signs (MC)','Vedic (MC)','Equal (balanced)','Whole signs (balanced)','Vedic (balanced)','Equal (EP)','Whole signs (EP)','Vedic (EP)','Equal (Antivertex)','Whole signs (Antivertex)','Vedic (Antivertex)','Porphyry (EP)','Porphyry (Antivertex)','Pullen (SR, EP)','Pullen (SR, Antivertex)','Pullen (SD, EP)','Pullen (SD, Antivertex)']; H=HOUSE_RU if RU else HOUSE_EN
# Astrolog 8.0: astrolog.as -YkA/-YkO/-YkC, data.cpp ruler1/kAspA,
# xdata.cpp rgbbmpDef (dark) and rgbbmpDef2 (light alternative palette).
ASTRO_DARK={'Red':'#ff0000','Yel':'#ffff00','Gre':'#00ff00','Blu':'#0000ff','Cya':'#00ffff','Mag':'#ff00ff','Mai':'#7f7f00','Mar':'#7f0000','DkG':'#007f00','DkC':'#007f7f','Pur':'#7f007f'}
ASTRO_LIGHT=ASTRO_DARK|{'Yel':'#9f9f00','Gre':'#009f00','Cya':'#009f9f','Pur':'#9f009f','Mar':'#9f0000'}
E_KEYS=['Red','Yel','Gre','Blu'];OBJ_KEYS=['Yel','Red','Blu','Gre','Gre','Red','Red','Yel','Gre','Blu','Blu']+['Mag']*5+['DkC']*6
ASP_KEYS=['Yel','Blu','Red','Gre','Cya','Mag','Mag','Mai','Mai','DkC','DkC','DkC','Mar','Pur','Pur','Mar','Mar','Pur','DkC']+['DkG']*5
RULER=[5,4,3,2,1,3,4,10,6,7,8,9]
def palette_for(widget):return ASTRO_DARK if widget.palette().base().color().lightness()<128 else ASTRO_LIGHT

def register_ui_font(resources):
    # FreeBSD minimal desktops can have no system font with Cyrillic glyphs.
    # Our redistributable bundled DejaVu Sans covers both interface languages.
    app=QApplication.instance();font_id=QFontDatabase.addApplicationFont(str(resources/'Fonts'/'DejaVuSans.ttf'))
    if font_id<0:raise C.PortError('Bundled interface font is missing or invalid')
    family=QFontDatabase.applicationFontFamilies(font_id)[0];font=QFont(family,10)
    app.setFont(font);raw=QRawFont.fromFont(font)
    if not raw.isValid() or not all(raw.supportsCharacter(ord(c)) for c in 'АЯаяЁёAa'):
        raise C.PortError('Bundled interface font lacks required Cyrillic glyphs')
    return family

def aspect_keys(a):
    angle=round(a['angle']);i,j=a['first'],a['second']
    return [f'aspect-pair:{angle}:{min(i,j)}:{max(i,j)}',f'aspect-planet:{angle}:{i}',f'aspect-planet:{angle}:{j}',f'aspect:{angle}']

def aspect_reference(a):
    kind=a['kind'];angle=float(a['angle']);orb=float(a['orb'])
    brief={1:tr('Близость положений в одном участке эклиптики. В традиционной астрологии обозначает сочетание символических качеств объектов.','Nearby ecliptic positions; traditionally symbolizes a combination of the objects’ symbolic qualities.'),2:tr('Противоположные положения на эклиптике. В традиционной астрологии связывается с противопоставлением и необходимостью согласования.','Opposite ecliptic positions; traditionally associated with contrasting qualities and balance.'),3:tr('Четверть круга. В традиционной астрологии связывается с напряжением и необходимостью действия.','A quarter-circle separation; traditionally associated with tension and action.'),4:tr('Треть круга. В традиционной астрологии связывается с гармоничным взаимодействием.','A third-circle separation; traditionally associated with harmonious interaction.'),5:tr('Шестая часть круга. В традиционной астрологии связывается с возможностью сотрудничества.','A sixth-circle separation; traditionally associated with opportunities for cooperation.')}.get(kind,tr('Угловое отношение объектов по традиционной классификации аспектов.','An angular relationship in the traditional classification of aspects.'))
    return f"{planet(a['first'])} · {aspect(kind)} · {planet(a['second'])}\n{tr('Точный угол','Exact angle')}: {angle:.2f}° · {tr('Орбис','Orb')}: {orb:+.2f}°\n\n{tr('Справка об аспекте (не текст Подводного)','Aspect reference (not Podvodny’s text)')}\n{brief}"

def deg(l):return f'{int(l%30):02}° {int((l%1)*60):02}′ {C.SIGNS[int(l%360/30)]}\ufe0e'
def planet(n):return P[n] if 0<=n<len(P) else str(n)
def aspect(n):return A[n-1] if 1<=n<=len(A) else str(n)
def utc(v):return f"UTC{v['utcOffset']:+.2f}"
def localtime(v):return f"{v['year']:04}-{v['month']:02}-{v['day']:02} {v['hour']:02}:{v['minute']:02} {utc(v)}"

def table(headers):
    t=QTableWidget(0,len(headers));t.setHorizontalHeaderLabels(headers);t.setSelectionBehavior(QAbstractItemView.SelectionBehavior.SelectRows);t.setEditTriggers(QAbstractItemView.EditTrigger.NoEditTriggers);t.verticalHeader().hide();t.horizontalHeader().setSectionResizeMode(QHeaderView.ResizeMode.ResizeToContents);t.horizontalHeader().setStretchLastSection(True);t.setAlternatingRowColors(True);t.verticalHeader().setMinimumSectionSize(17);t.verticalHeader().setDefaultSectionSize(20);t.setShowGrid(False);return t

def fill(t,rows):
    t.setSortingEnabled(False);t.setRowCount(len(rows))
    for i,row in enumerate(rows):
        for j,value in enumerate(row):t.setItem(i,j,QTableWidgetItem(str(value)))

def button(text,action):
    b=QPushButton(text);b.clicked.connect(action);return b

class ChartEditor(QDialog):
    def __init__(self,parent,chart,cities):
        super().__init__(parent);self.setWindowTitle(tr('Данные карты','Chart data'));self.chart=C.check_chart(chart);self.cities=cities; v=self.chart['input'];self.setMinimumWidth(440)
        layout=QVBoxLayout(self); f=QFormLayout();layout.addLayout(f);self.title=QLineEdit(chart['title']);self.place=QLineEdit(chart['place']);f.addRow(tr('Название','Title'),self.title);f.addRow(tr('Место','Place'),self.place)
        self.city_query=QLineEdit(); self.city_query.setPlaceholderText(tr('Поиск города (атлас)','Search offline atlas')); self.city_results=QComboBox();self.city_query.textChanged.connect(self.search);self.city_results.activated.connect(self.select_city);f.addRow(self.city_query,self.city_results)
        self.fields={}
        for key,label,lo,hi in [('year',tr('Год','Year'),-3000,3000),('month',tr('Месяц','Month'),1,12),('day',tr('День','Day'),1,31),('hour',tr('Час','Hour'),0,23),('minute',tr('Минута','Minute'),0,59)]:
            b=QSpinBox();b.setRange(lo,hi);b.setValue(v[key]);self.fields[key]=b;f.addRow(label,b)
        for key,label,lo,hi,precision in [('utcOffset',tr('Смещение UTC (часы)','UTC offset (hours)'),-14,14,6),('longitude',tr('Долгота (восток +)','Longitude (east +)'),-180,180,4),('latitude',tr('Широта (север +)','Latitude (north +)'),-89.999,89.999,4)]:
            b=QDoubleSpinBox();b.setDecimals(precision);b.setRange(lo,hi);b.setValue(v[key]);self.fields[key]=b;f.addRow(label,b)
        self.automatic=QCheckBox(tr('Исторический часовой пояс IANA','Historical IANA timezone'));self.automatic.setChecked(bool(v.get('usesAutomaticTimeZone'))); self.zone=QLineEdit(v.get('timeZoneIdentifier') or 'Europe/Moscow'); self.dst=QCheckBox(tr('Учитывать летнее время','Include daylight saving'));self.dst.setChecked(v.get('accountsForDaylightSavingTime',True));f.addRow(self.automatic,self.zone);f.addRow(self.dst)
        self.houses=QComboBox();self.houses.addItems(H);self.houses.setCurrentIndex(v['houseSystem']);f.addRow(tr('Система домов','House system'),self.houses);self.sidereal=QCheckBox(tr('Сидерический зодиак','Sidereal zodiac'));self.sidereal.setChecked(v['sidereal']);f.addRow(self.sidereal)
        box=QDialogButtonBox(QDialogButtonBox.StandardButton.Ok|QDialogButtonBox.StandardButton.Cancel);box.accepted.connect(self.accept_chart);box.rejected.connect(self.reject);layout.addWidget(box)
    def search(self,text):
        self.city_results.clear();needle=C.norm(text.strip());aliases={'москва':'moscow','санкт-петербург':'saint petersburg','лондон':'london','киев':'kiev','минск':'minsk','белград':'belgrade'};needle=aliases.get(needle,needle)
        if not needle:return
        for row in [c for c in self.cities if needle in C.norm(c[0]+' '+c[1])][:80]:self.city_results.addItem(f'{row[0]} · {row[1]} · {row[4]}',row)
        self.city_results.setCurrentIndex(-1)
    def select_city(self,_):
        c=self.city_results.currentData()
        if not c:return
        self.place.setText(c[0]);self.fields['longitude'].setValue(c[3]);self.fields['latitude'].setValue(c[2]);self.zone.setText(c[4]);self.automatic.setChecked(True)
    def accept_chart(self):
        try:
            v=self.chart['input']|{k:x.value() for k,x in self.fields.items()};v.update(houseSystem=self.houses.currentIndex(),sidereal=self.sidereal.isChecked(),usesAutomaticTimeZone=self.automatic.isChecked(),timeZoneIdentifier=self.zone.text().strip() or None,accountsForDaylightSavingTime=self.dst.isChecked())
            v=C.validate(v)
            if v['usesAutomaticTimeZone']:
                offsets=C.wall_offsets(v,v['timeZoneIdentifier'])
                if len(offsets)>1:
                    choice,ok=QInputDialog.getItem(self,tr('Повторяющийся час','Ambiguous local time'),tr('Выбери смещение UTC','Select UTC offset'),[str(o) for o in offsets],0,False)
                    if not ok:return
                    v['utcOffset']=float(choice)
                else:v['utcOffset']=offsets[0]
            self.chart=C.saved_chart(self.title.text() or tr('Карта','Chart'),self.place.text(),v);self.accept()
        except Exception as e: QMessageBox.warning(self,tr('Проверь данные','Check input'),str(e))

class Wheel(QWidget):
    selected=pyqtSignal(list)
    aspect_selected=pyqtSignal(dict)
    def __init__(self,font):
        super().__init__();self.setMinimumSize(360,360);self.data=None;self.second=None;self.rel=None;self.font=font;self.hits=[];self.aspect_hits=[];self.setAccessibleName(tr('Натальная карта','Natal chart'))
    def set_chart(self,d,other=None,rel=None):self.data=d;self.second=other;self.rel=rel;self.update()
    def paintEvent(self,event):
        q=QPainter(self);self.draw(q,QRectF(self.rect()),hits=True);q.end()
    def draw(self,q,rect,hits=False):
        q.save();q.setRenderHint(QPainter.RenderHint.Antialiasing);base=self.palette().base().color();fg=self.palette().text().color();q.fillRect(rect,base)
        if hits:self.hits=[];self.aspect_hits=[]
        pal=palette_for(self);COLORS=[pal[x] for x in OBJ_KEYS];AS_COL=[pal[x] for x in ASP_KEYS];E_COL=[pal[x] for x in E_KEYS]
        if not self.data:q.setPen(fg);q.drawText(rect,Qt.AlignmentFlag.AlignCenter,tr('Рассчитай карту','Calculate chart'));q.restore();return
        d=self.data;center=rect.center();r=min(rect.width(),rect.height())*.465;asc=d.get('ascendant') if d.get('ascendant') is not None else d['houseCusps'][0]
        def pt(l,f=1.):
            a=math.radians(l-asc);return QPointF(center.x()-math.cos(a)*r*f,center.y()+math.sin(a)*r*f)
        def line(a,b,color,width=1):q.setPen(QPen(QColor(color) if isinstance(color,str) else color,width));q.drawLine(a,b)
        def circle(f,color,width=1):q.setPen(QPen(color,width));q.setBrush(Qt.BrushStyle.NoBrush);q.drawEllipse(center,r*f,r*f)
        def glyph(p,t,color,size,astro=True):
            f=QFont(self.font if astro else self.font);f.setPixelSize(max(8,int(size)));q.setFont(f);q.setPen(QColor(color) if isinstance(color,str) else color);q.drawText(QRectF(p.x()-size,p.y()-size,size*2,size*2),Qt.AlignmentFlag.AlignCenter,t)
        border=QColor(fg);border.setAlpha(150)
        for x in (1,.84,.78,.68):circle(x,border,1.3)
        for i in range(12):
            l=i*30; line(pt(l,1),pt(l,.84),border);co=E_COL[i%4];glyph(pt(l+17,.92),C.SIGNS[i],co,r*.093);glyph(pt(l+7,.92),C.GLYPHS[RULER[i]],COLORS[RULER[i]],r*.062)
            if hits:self.hits.append((pt(l+15,.92),r*.13,[f'sign:{i}']))
        for i in range(360):line(pt(i,.84),pt(i,.78 if i%10==0 else .805 if i%5==0 else .824),border,.9 if i%5 else 1.2)
        for i,l in enumerate(d['houseCusps']):
            end=d['houseCusps'][(i+1)%12];mid=l+(end-l)%360/2;line(pt(l,.78),pt(l,.68),border,1.2);glyph(pt(mid,.73),str(i+1),E_COL[int(l%360/30)%4],r*.055,False)
            if hits:self.hits.append((pt(mid,.73),r*.042,[f'house-sign:{i+1}:{int(l%360/30)}',f'house:{i+1}']))
        for label,l in [('AC',asc),('DC',asc+180),('MC',d.get('midheaven') if d.get('midheaven') is not None else d['houseCusps'][9]),('IC',(d.get('midheaven') if d.get('midheaven') is not None else d['houseCusps'][9])+180)]:glyph(pt(l,.805),label,fg,r*.042,False)
        aa={p['id']:p for p in d['positions']};bb={p['id']:p for p in (self.second or d)['positions']};aspects=self.rel if self.second else d['aspects']
        for x in aspects or []:
            if x['first'] in aa and x['second'] in bb:
                start=pt(aa[x['first']]['longitude'],.37);end=pt(bb[x['second']]['longitude'],.30 if self.second else .37);line(start,end,AS_COL[x['kind']-1],1.2)
                if hits:self.aspect_hits.append((start,end,x))
        for idx,snapshot in enumerate([d]+([self.second] if self.second else [])):
            placed=[];lane=.59 if not self.second or idx==0 else .44;size=max(12,r*.077)
            for p in sorted(snapshot['positions'],key=lambda x:x['longitude']):
                l=p['longitude'];i=p['id'];candidates=[pt(l+k,lane) for n in range(0,181,3) for k in ([0] if n==0 else [n,-n])];p0=next((x for x in candidates if all(math.hypot(x.x()-y.x(),x.y()-y.y())>=size*1.25 for y in placed)),candidates[0]);placed.append(p0);line(p0,pt(l,.30 if idx else .37),COLORS[i],.8);glyph(p0,C.GLYPHS[i],COLORS[i],size)
                if p['speed']<0:glyph(p0+QPointF(size*.5,size*.5),'R',fg,size*.42,False)
                if hits:self.hits.append((p0,size*.75,[f"planet-sign:{i}:{int(l%360/30)}",f"planet-house:{i}:{p['house']}",f'planet:{i}']))
        q.restore()
    def mousePressEvent(self,e):
        p=e.position(); candidates=[(math.hypot(p.x()-c.x(),p.y()-c.y()),keys) for c,r,keys in self.hits if math.hypot(p.x()-c.x(),p.y()-c.y())<=r]
        if candidates:self.selected.emit(min(candidates,key=lambda x:x[0])[1]);return
        hits=[]
        for start,end,a in self.aspect_hits:
            dx=end.x()-start.x();dy=end.y()-start.y();denom=dx*dx+dy*dy;t=max(0.,min(1.,((p.x()-start.x())*dx+(p.y()-start.y())*dy)/denom)) if denom else 0.
            distance=math.hypot(p.x()-(start.x()+t*dx),p.y()-(start.y()+t*dy))
            if distance<=7:hits.append((distance,a))
        if hits:self.aspect_selected.emit(min(hits,key=lambda x:x[0])[1])
    def image(self):
        img=QImage(1600,1600,QImage.Format.Format_ARGB32_Premultiplied);q=QPainter(img);self.draw(q,QRectF(0,0,1600,1600));q.end();return img

class Signals(QObject):
    done=pyqtSignal(int,object,object)
class Task(QRunnable):
    def __init__(self,id,operation):super().__init__();self.id=id;self.operation=operation;self.signal=Signals();self.cancelled=threading.Event()
    def run(self):
        try:self.signal.done.emit(self.id,self.operation(self.cancelled.is_set),None)
        except Exception as e:self.signal.done.emit(self.id,None,e)

class Main(QMainWindow):
    def __init__(self,engine,resources,folder):
        super().__init__();self.engine=engine;self.resources=resources;self.folder=folder;folder.mkdir(parents=True,exist_ok=True,mode=0o700);self.dbpath=folder/'charts.json';self.corpuspath=folder/'interpretations.json';self.current=C.saved_chart(tr('Пример · 1 января 2000','Example · January 1, 2000'),'Moscow',C.DEFAULT_INPUT);self.other=C.saved_chart(tr('Вторая карта','Second chart'),'Moscow',C.DEFAULT_INPUT|{'year':2026,'month':1,'day':1});self.current_id=None;self.cities=C.atlas(resources/'Engine'/'atlas.as');self.corpus=[];self.objects=set(C.DEFAULT_OBJECTS);self.aspects=set(C.DEFAULT_ASPECTS);self.settingspath=folder/'preferences.json';
        if self.settingspath.exists():
            try:
                saved=C.load_json(self.settingspath,65536);self.objects={x for x in saved['objects'] if type(x) is int and 1<=x<=21};self.aspects={x for x in saved['aspects'] if type(x) is int and 1<=x<=24}
            except Exception:pass
        self.generation=0;self.worker=None;self.pool=QThreadPool(self);self.pool.setMaxThreadCount(1);self.data=None;self.rendered_input=None;self.aspect_key=None;self.aspect_open=True;self.comparison=None;self.graphic=None;self.events=[];self.direction=0;self.step='hour';self.timer=QTimer(self);self.timer.timeout.connect(self.play_tick);self.timer.setInterval(500)
        self.font='DejaVu Sans';font_id=QFontDatabase.addApplicationFont(str(resources/'Fonts'/'AstraGlassAstrology.ttf'))
        if font_id>=0:self.font=QFontDatabase.applicationFontFamilies(font_id)[0]
        self.setWindowTitle('AstraGlass · Qt 6 / FreeBSD preview');self.resize(1450,900);self.setMinimumSize(840,600)
        self.sections=[(tr('Мои карты','My charts'),self.catalog_page()),(tr('Карта','Chart'),self.chart_page()),(tr('Планеты','Planets'),self.planet_page()),(tr('Аспекты','Aspects'),self.aspect_page()),(tr('Синастрия','Synastry'),self.relation_page(False)),(tr('Транзиты','Transits'),self.relation_page(True)),(tr('Отчёты','Reports'),self.report_page()),(tr('Графика','Graphics'),self.graphics_page()),(tr('Библиотека','Library'),self.library_page())]
        self.nav=QListWidget();self.nav.setMinimumWidth(145);self.nav.setMaximumWidth(260);self.nav.setSpacing(3);self.nav.setStyleSheet('QListWidget{border:0;background:transparent;} QListWidget::item{padding:9px 10px;border-radius:6px;} QListWidget::item:selected{background:#7561ca;color:white;}');self.stack=QStackedWidget()
        for label,page in self.sections:self.nav.addItem(label);self.stack.addWidget(page)
        left=QWidget();ll=QVBoxLayout(left);brand=QLabel('✦  AstraGlass');brand.setStyleSheet('font-size: 19px;font-weight:600; color:#8e7ada;');ll.addWidget(brand);ll.addWidget(self.nav);ll.addWidget(QLabel('Astrolog 8.0 · Qt 6'))
        self.sidebar=QSplitter();self.sidebar.addWidget(left);self.sidebar.addWidget(self.stack);self.sidebar.setStretchFactor(1,1);self.sidebar.setSizes([205,1245]);self.setCentralWidget(self.sidebar);self.nav.currentRowChanged.connect(self.select_page);self.nav.setCurrentRow(1)
        tb=self.addToolBar(tr('Карта','Chart'));tb.setMovable(False);self.title_label=QLabel();tb.addWidget(self.title_label);tb.addSeparator();tb.addAction(tr('Данные…','Edit…'),self.edit_primary);tb.addAction(tr('Рассчитать','Calculate'),self.calculate);tb.addAction(tr('Отмена','Cancel'),self.stop_task);tb.addAction(tr('Настройки','Settings'),self.preferences);self.statusBar().showMessage(tr('Готово','Ready'));self.menu();self.refresh_catalog();self.reload_corpus();self.update_header();QTimer.singleShot(0,self.calculate)
    def menu(self):
        m=self.menuBar().addMenu(tr('Файл','File'));m.addAction(tr('Открыть карту…','Open chart…'),self.open_chart);m.addAction(tr('Сохранить карту…','Save chart…'),self.save_chart);m.addAction(tr('Экспорт PNG…','Export PNG…'),self.export_png);m.addAction(tr('Экспорт PDF…','Export PDF…'),self.export_pdf);m.addAction(tr('Выход','Quit'),self.close)
        m=self.menuBar().addMenu(tr('Время','Time'))
        for x,r,e in [('minute','Минута','Minute'),('hour','Час','Hour'),('day','Сутки','Day'),('month','Месяц','Month')]:m.addAction(tr(r,e),lambda checked=False,x=x:setattr(self,'step',x))
        for r,e,s,d in [('Назад','Back','-',-1),('Вперёд','Forward','+',1)]:a=m.addAction(tr(r,e),lambda checked=False,d=d:self.advance(d));a.setShortcut(QKeySequence(s))
        m.addAction(tr('Воспроизведение назад','Play backward'),lambda:self.play(-1));m.addAction(tr('Воспроизведение вперёд','Play forward'),lambda:self.play(1));m.addAction(tr('Пауза','Pause'),self.pause)
        v=self.menuBar().addMenu(tr('Вид','View'));v.addAction(tr('Системное оформление','System theme'),lambda:self.setStyleSheet(''));v.addAction(tr('Тёмное оформление','Dark theme'),lambda:self.setStyleSheet('QWidget{background:#242429;color:#e5e5e9;} QLineEdit,QTextEdit,QTableWidget,QListWidget,QComboBox{background:#2b2b31;} QPushButton{padding:5px;border:1px solid #44444d;border-radius:4px;} QPushButton:hover{background:#494055;}'))
    def select_page(self,i):self.pause();self.stop_task();self.stack.setCurrentIndex(i)
    def update_header(self):
        if hasattr(self,'title_label'):self.title_label.setText(self.current['title']+'  ·  '+localtime(self.current['input']))
    def launch(self,operation,callback):
        self.stop_task();self.generation+=1;t=Task(self.generation,operation);self.worker=t;self.callback=callback;t.signal.done.connect(self.completed);self.statusBar().showMessage(tr('Вычисление…','Calculating…'));self.pool.start(t)
    def stop_task(self):
        if self.worker:self.worker.cancelled.set();self.worker=None;self.generation+=1
    def completed(self,id,value,error):
        if id!=self.generation:return
        self.worker=None
        if error:self.pause();self.statusBar().showMessage(str(error));return
        try:self.callback(value);self.statusBar().showMessage(tr('Готово','Ready'))
        except Exception as e:self.pause();self.statusBar().showMessage(str(e))
    def calculate(self):
        v=dict(self.current['input']);o=set(self.objects);a=set(self.aspects);self.rendered_input=None
        if self.data is not None:self.info.setText(tr('Предыдущая карта · вычисление новых данных','Previous chart · calculating new data'))
        self.events=[];self.comparison=None;self.graphic=None
        if hasattr(self,'events_table'):
            self.events_table.setRowCount(0);self.relation_wheel.set_chart(None);self.transit_wheel.set_chart(None);self.relation_table.setRowCount(0);self.transit_table.setRowCount(0);self.relation_data=self.transit_data=None;self.relation_interp.clear();self.transit_interp.clear();self.graphic_label.clear();self.report.clear()
        self.launch(lambda cancel:self.engine.chart(v,o,a,cancel),lambda d:self.show_chart(d,v))
    def show_chart(self,d,v):
        if v!=self.current['input']:return
        self.data=d;self.rendered_input=dict(v);self.wheel.set_chart(d);self.info.setText(self.current['place']+' · '+localtime(v)+'\n'+H[v['houseSystem']]+' · '+tr('Сидерический','Sidereal') if v['sidereal'] else self.current['place']+' · '+localtime(v)+'\n'+H[v['houseSystem']]+' · '+tr('Тропический','Tropical'));self.info.setText(self.info.text()+' · JD '+f"{d['julianDay']:.5f}"+f"\n{v['latitude']:.4f}°, {v['longitude']:.4f}°")
        self.houses_data=[[i+1,deg(x)] for i,x in enumerate(d['houseCusps'])];fill(self.cusps,self.houses_data)
        self.planet_data=[[planet(p['id']),deg(p['longitude']),f"{p['latitude']:+.2f}°",p['house'],'R' if p['speed']<0 else ''] for p in d['positions']];fill(self.planets,self.planet_data);fill(self.summary_planets,[[row[0],row[1],row[-1]] for row in self.planet_data]);self.aspect_rows=d['aspects'];data=[[planet(a['first']),aspect(a['kind']),planet(a['second']),f"{a['orb']:+.2f}°"] for a in self.aspect_rows];fill(self.aspect_table,data);fill(self.summary_aspects,data)
        count=[0]*4
        for p in d['positions']:count[int(p['longitude']%360/30)%4]+=1
        qualities=[0]*3;polar=[0]*2;house=[0]*3
        for p in d['positions']:
            sign=int(p['longitude']%360/30);qualities[sign%3]+=1;polar[sign%2]+=1
            if 1<=p['house']<=12:house[(p['house']-1)%3]+=1
        self.distribution.setText(tr('Огонь / Земля / Воздух / Вода','Fire / Earth / Air / Water')+'  '+ ' / '.join(map(str,count))+'\n'+tr('Кардин. / Фикс. / Мут.','Cardinal / Fixed / Mutable')+'  '+' / '.join(map(str,qualities))+'\n'+tr('Ян / Инь · Угл. / Послед. / Падающ.','Yang / Yin · Angular / Succedent / Cadent')+'  '+' / '.join(map(str,polar))+' · '+' / '.join(map(str,house)))
        self.unavailable.setText(tr('Недоступны: ','Unavailable: ')+', '.join(planet(x) for x in d['unavailableObjects']) if d['unavailableObjects'] else '')
        self.color_aspects(self.summary_aspects,self.aspect_rows);self.color_aspects(self.aspect_table,self.aspect_rows)
        if self.aspect_rows:
            chosen=next((x for x in self.aspect_rows if (x['first'],x['second'],x['kind'])==self.aspect_key),self.aspect_rows[0])
            if self.aspect_open:self.show_aspect(chosen)
            else:self.interpret.hide();self.back_interp.hide()
        else:self.interpret.clear();self.interpret.hide();self.back_interp.hide()
    def chart_page(self):
        page=QWidget();layout=QHBoxLayout(page);split=QSplitter();self.wheel=Wheel(self.font);self.wheel.selected.connect(self.show_interpretation);self.wheel.aspect_selected.connect(self.show_aspect);split.addWidget(self.wheel)
        panel=QWidget();p=QVBoxLayout(panel);self.info=QLabel();self.info.setWordWrap(True);p.addWidget(self.info);vs=QSplitter(Qt.Orientation.Vertical)
        upper=QWidget();u=QVBoxLayout(upper);self.cusps=table([tr('Дом','House'),tr('Куспид','Cusp')]);self.summary_planets=table([tr('Объект','Object'),tr('Положение','Position'),'R']);self.summary_planets.horizontalHeader().setSectionResizeMode(0,QHeaderView.ResizeMode.Stretch);self.summary_planets.horizontalHeader().setStretchLastSection(False);h=QSplitter();h.addWidget(self.cusps);h.addWidget(self.summary_planets);u.addWidget(h,1);self.distribution=QLabel();self.distribution.setWordWrap(True);self.unavailable=QLabel();self.unavailable.setWordWrap(True);u.addWidget(self.distribution);u.addWidget(self.unavailable);group=QGroupBox(tr('Данные карты','Chart summary'));group.setCheckable(True);group.setChecked(True);g=QVBoxLayout(group);g.addWidget(upper);group.toggled.connect(upper.setVisible);vs.addWidget(group)
        lower=QWidget();l=QVBoxLayout(lower);self.summary_aspects=table([tr('Объект','Object'),tr('Аспект','Aspect'),tr('Объект','Object'),tr('Орбис','Orb')]);l.addWidget(QLabel(tr('Аспекты','Aspects')));l.addWidget(self.summary_aspects);self.interpret=QTextEdit();self.interpret.setReadOnly(True);self.interpret.setPlaceholderText(tr('Выбери объект, дом или аспект','Select an object, house or aspect'));self.back_interp=button(tr('К списку аспектов','Back to aspects'),self.hide_interpretation);l.addWidget(self.back_interp);l.addWidget(self.interpret);self.interpret.hide();self.back_interp.hide();vs.addWidget(lower);vs.setSizes([400,340]);p.addWidget(vs);split.addWidget(panel);split.setSizes([760,460]);split.setStretchFactor(0,1);panel.setMinimumWidth(300);self.cusps.cellClicked.connect(self.house_clicked);self.summary_planets.cellClicked.connect(self.planet_clicked);self.summary_aspects.cellClicked.connect(self.aspect_clicked);layout.addWidget(split);return page
    def planet_page(self):
        w=QWidget();l=QVBoxLayout(w);self.planets=table([tr('Объект','Object'),tr('Положение','Position'),tr('Широта','Latitude'),tr('Дом','House'),'R']);l.addWidget(self.planets);self.planets.cellClicked.connect(self.planet_clicked);return w
    def aspect_page(self):
        w=QWidget();l=QVBoxLayout(w);self.aspect_table=table([tr('Объект','Object'),tr('Аспект','Aspect'),tr('Объект','Object'),tr('Орбис','Orb')]);self.aspect_table.cellClicked.connect(self.aspect_clicked);l.addWidget(self.aspect_table);return w
    def planet_clicked(self,row,col=0):
        if not self.data or row>=len(self.data['positions']):return
        p=self.data['positions'][row];self.show_interpretation([f"planet-sign:{p['id']}:{int(p['longitude']%360/30)}",f"planet-house:{p['id']}:{p['house']}",f"planet:{p['id']}"]);self.nav.setCurrentRow(1)
    def house_clicked(self,row,col=0):
        if self.data:self.show_interpretation([f"house-sign:{row+1}:{int(self.data['houseCusps'][row]%360/30)}",f'house:{row+1}'])
    def aspect_clicked(self,row,col=0):
        if not self.data or row>=len(self.data['aspects']):return
        self.show_aspect(self.data['aspects'][row]);self.nav.setCurrentRow(1)
    def color_aspects(self,t,rows):
        pal=palette_for(t)
        for i,a in enumerate(rows):
            if t.item(i,1):t.item(i,1).setForeground(QColor(pal[ASP_KEYS[a['kind']-1]]))
    def interpretation_text(self,keys):
        found=[];ids=set()
        for key in keys:
            for x in self.corpus:
                if key in x['bindings'] and x['id'] not in ids:found.append(x);ids.add(x['id'])
        return '\n\n'.join(x['title']+'\n'+x['sourceTitle']+' · '+x['source']+'\n\n'+x['body'] for x in found) if found else tr('Авторский раздел не подключён или отсутствует. Импортируй локальную библиотеку Подводного.','The authored section is not installed or is unavailable. Import your local Podvodny library.')
    def hide_interpretation(self):
        self.aspect_open=False;self.interpret.hide();self.back_interp.hide()
    def show_interpretation(self,keys):
        self.aspect_open=False;self.interpret.show();self.back_interp.show();self.interpret.setPlainText(self.interpretation_text(keys))
    def show_aspect(self,a):
        self.aspect_open=True;self.aspect_key=(a['first'],a['second'],a['kind']);self.interpret.show();self.back_interp.show();self.interpret.setPlainText(aspect_reference(a)+'\n\n'+self.interpretation_text(aspect_keys(a)))
        if self.data:
            for i,x in enumerate(self.data['aspects']):
                if x==a:self.summary_aspects.selectRow(i);break
    def compare_aspect(self,a,transit):
        target=self.transit_interp if transit else self.relation_interp
        target.setPlainText(aspect_reference(a)+'\n\n'+self.interpretation_text(aspect_keys(a)))
    def compare_row(self,row,transit):
        data=self.transit_data if transit else self.relation_data
        if data and 0<=row<len(data['aspects']):self.compare_aspect(data['aspects'][row],transit)
    def relation_page(self,transit):
        w=QWidget();l=QVBoxLayout(w);tools=QHBoxLayout();tools.addWidget(button(tr('Вторая карта…','Second chart…'),lambda:self.edit_secondary()));tools.addWidget(button(tr('Рассчитать','Calculate'),lambda:self.compute_relationship(transit)))
        if transit:tools.addWidget(button(tr('События месяца','Monthly events'),self.monthly));tools.addWidget(button(tr('Экспорт ICS','Export ICS'),self.export_ics))
        tools.addStretch();l.addLayout(tools);split=QSplitter();wheel=Wheel(self.font);split.addWidget(wheel);t=table([tr('Первая','Primary'),tr('Аспект','Aspect'),tr('Вторая','Secondary'),tr('Орбис','Orb')]);right=QSplitter(Qt.Orientation.Vertical);right.addWidget(t);detail=QTextEdit();detail.setReadOnly(True);detail.setPlaceholderText(tr('Выбери аспект','Select an aspect'));right.addWidget(detail);right.setSizes([260,220]);split.addWidget(right);wheel.aspect_selected.connect(lambda a:self.compare_aspect(a,transit));t.cellClicked.connect(lambda row,col:self.compare_row(row,transit));split.setSizes([700,450]);l.addWidget(split)
        if transit:
            self.transit_wheel,self.transit_table,self.transit_interp,self.transit_data=wheel,t,detail,None;self.events_table=table([tr('Приблизительное местное время','Approximate local time'),tr('Первая','Primary'),tr('Аспект','Aspect'),tr('Транзитная','Transit')]);l.addWidget(self.events_table);self.events_table.cellDoubleClicked.connect(self.choose_event)
        else:self.relation_wheel,self.relation_table,self.relation_interp,self.relation_data=wheel,t,detail,None
        return w
    def compute_relationship(self,transit):
        v=dict(self.current['input']);w=dict(self.other['input']);o=set(self.objects);a=set(self.aspects)
        def show(d):
            self.comparison=d;wheel,t=(self.transit_wheel,self.transit_table) if transit else (self.relation_wheel,self.relation_table);wheel.set_chart(d['primary'],d['secondary'],d['aspects']);fill(t,[[planet(x['first']),aspect(x['kind']),planet(x['second']),f"{x['orb']:+.2f}°"] for x in d['aspects']]);self.color_aspects(t,d['aspects'])
            if transit:self.transit_data=d
            else:self.relation_data=d
            if d['aspects']:self.compare_aspect(d['aspects'][0],transit);t.selectRow(0)
        self.launch(lambda cancel:self.engine.comparison(v,w,transit,o,a,cancel),show)
    def monthly(self):
        v=dict(self.current['input']);w=dict(self.other['input']);o=set(self.objects);a=set(self.aspects)
        def show(events):self.events=events;self.events_offset=w['utcOffset'];fill(self.events_table,[[x[0].strftime('%Y-%m-%d %H:%M'),planet(x[1]),aspect(x[3]),planet(x[2])] for x in events])
        self.launch(lambda cancel:self.engine.transits(v,w,o,a,cancel),show)
    def choose_event(self,row,col):
        if row>=len(self.events):return
        when=self.events[row][0];v=self.other['input']|dict(year=when.year,month=when.month,day=when.day,hour=when.hour,minute=when.minute,utcOffset=self.events_offset,usesAutomaticTimeZone=False);self.other=C.saved_chart(self.other['title'],self.other['place'],v);self.compute_relationship(True)
    def export_ics(self):
        if not self.events:return
        name,_=QFileDialog.getSaveFileName(self,tr('Экспорт событий','Export events'),'transits.ics','Calendar (*.ics)')
        if not name:return
        lines=['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//AstraGlass//Transits//EN']
        for when,n,t,a in self.events:
            instant=when-dt.timedelta(hours=self.events_offset);title=f'{planet(n)} - {aspect(a)} - {planet(t)} (approx.)';title=title.replace('\\','\\\\').replace(';','\\;').replace(',','\\,').replace('\n','\\n');lines+=['BEGIN:VEVENT','UID:'+str(uuid.uuid4())+'@astraglass','DTSTAMP:'+dt.datetime.now(dt.timezone.utc).strftime('%Y%m%dT%H%M%SZ'),'DTSTART:'+instant.strftime('%Y%m%dT%H%M%SZ'),'SUMMARY:'+title,'END:VEVENT']
        lines+=['END:VCALENDAR'];Path(name).write_bytes(('\r\n'.join(lines)+'\r\n').encode())
    def report_page(self):
        w=QWidget();l=QVBoxLayout(w);self.report_kind=QComboBox();self.report_kind.addItems([x[0 if RU else 1] for x in C.REPORTS]);l.addWidget(self.report_kind);l.addWidget(button(tr('Построить','Generate'),self.generate_report));self.report=QTextEdit();self.report.setReadOnly(True);l.addWidget(self.report);l.addWidget(button(tr('Сохранить отчёт','Save report'),self.save_report));return w
    def generate_report(self):
        v=dict(self.current['input']);i=self.report_kind.currentIndex();o=set(self.objects);a=set(self.aspects);self.launch(lambda cancel:self.engine.report(v,i,o,a,cancel),self.report.setPlainText)
    def save_report(self):
        name,_=QFileDialog.getSaveFileName(self,tr('Сохранить отчёт','Save report'),'report.txt','Text (*.txt)')
        if name:Path(name).write_text(self.report.toPlainText(),encoding='utf-8')
    def graphics_page(self):
        w=QWidget();l=QVBoxLayout(w);self.graphic_kind=QComboBox();self.graphic_kind.addItems([x[0 if RU else 1] for x in C.GRAPHICS]);l.addWidget(self.graphic_kind);l.addWidget(button(tr('Построить','Generate'),self.generate_graphic));self.graphic_label=QLabel();self.graphic_label.setAlignment(Qt.AlignmentFlag.AlignCenter);area=QScrollArea();area.setWidgetResizable(True);area.setWidget(self.graphic_label);l.addWidget(area);l.addWidget(button(tr('Сохранить графику','Save graphic'),self.save_graphic));return w
    def generate_graphic(self):
        v=dict(self.current['input']);w=dict(self.other['input']);i=self.graphic_kind.currentIndex();o=set(self.objects);a=set(self.aspects)
        def show(data):
            image=QImage.fromData(data);self.graphic=image;self.graphic_label.setPixmap(QPixmap.fromImage(image).scaled(750,650,Qt.AspectRatioMode.KeepAspectRatio,Qt.TransformationMode.SmoothTransformation))
        self.launch(lambda cancel:self.engine.graphic(v,w,i,o,a,cancel),show)
    def save_graphic(self):
        if self.graphic is None:return
        name,_=QFileDialog.getSaveFileName(self,tr('Сохранить','Save'),'astrolog.png','PNG (*.png);;BMP (*.bmp)')
        if name and not self.graphic.save(name):QMessageBox.warning(self,'AstraGlass',tr('Ошибка записи','Write error'))
    def catalog_page(self):
        w=QWidget();l=QVBoxLayout(w);tools=QHBoxLayout();tools.addWidget(button(tr('Добавить текущую карту','Save current'),self.catalog_save));tools.addWidget(button(tr('Избранное ★','Toggle favorite'),self.favorite));tools.addWidget(button(tr('Категория','Category'),self.category));tools.addWidget(button(tr('Как вторую карту','Use as second'),self.catalog_second));l.addLayout(tools);self.catalog=table([tr('Название','Title'),tr('Место','Place'),tr('Дата','Date'),tr('Категория','Category'),'★']);self.catalog.cellDoubleClicked.connect(self.catalog_open);l.addWidget(self.catalog);return w
    def refresh_catalog(self):
        try:self.records=C.database(self.dbpath)['charts'];fill(self.catalog,[[r['chart']['title'],r['chart']['place'],localtime(r['chart']['input']),r.get('category',''),'★' if r.get('favorite') else ''] for r in self.records])
        except Exception as e:self.records=[];self.statusBar().showMessage(str(e))
    def selected_record(self):
        i=self.catalog.currentRow();return self.records[i] if 0<=i<len(self.records) else None
    def update_db(self,d):
        existing=C.database(self.dbpath)
        if self.dbpath.exists():C.atomic_json(self.dbpath.with_suffix('.last-good.json'),existing)
        C.atomic_json(self.dbpath,d);self.refresh_catalog()
    def catalog_save(self):
        try:
            d=C.database(self.dbpath);r=next((x for x in d['charts'] if x['id']==self.current_id),None);now=dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00','Z')
            if r:r.update(chart=self.current,updatedAt=now)
            else:r=dict(id=str(uuid.uuid4()).upper(),createdAt=now,updatedAt=now,chart=self.current,category='person',favorite=False);d['charts'].insert(0,r);self.current_id=r['id']
            self.update_db(d)
        except Exception as e:QMessageBox.warning(self,'AstraGlass',str(e))
    def favorite(self):
        self.modify_record('favorite',lambda x:not x)
    def category(self):self.modify_record('category',lambda x:'event' if x=='person' else 'person')
    def modify_record(self,key,fn):
        r=self.selected_record()
        if not r:return
        try:
            d=C.database(self.dbpath);x=next(y for y in d['charts'] if y['id']==r['id']);x[key]=fn(x.get(key));x['updatedAt']=dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds').replace('+00:00','Z');self.update_db(d)
        except Exception as e:QMessageBox.warning(self,'AstraGlass',str(e))
    def catalog_open(self,row,col=0):
        if 0<=row<len(self.records):self.current=C.check_chart(self.records[row]['chart']);self.current_id=self.records[row]['id'];self.update_header();self.nav.setCurrentRow(1);self.calculate()
    def catalog_second(self):
        r=self.selected_record()
        if r:self.other=C.check_chart(r['chart']);self.nav.setCurrentRow(4);self.compute_relationship(False)
    def library_page(self):
        w=QWidget();l=QVBoxLayout(w);l.addWidget(button(tr('Импорт индекса JSON…','Import JSON index…'),self.import_corpus));self.query=QLineEdit();self.query.setPlaceholderText(tr('Поиск по текстам','Search interpretations'));self.query.textChanged.connect(self.search_corpus);l.addWidget(self.query);split=QSplitter();self.library_list=QListWidget();self.library_body=QTextEdit();self.library_body.setReadOnly(True);self.library_list.currentRowChanged.connect(self.library_selected);split.addWidget(self.library_list);split.addWidget(self.library_body);split.setSizes([350,680]);l.addWidget(split);return w
    def reload_corpus(self):
        if self.corpuspath.exists():
            try:self.corpus=C.read_corpus(self.corpuspath)
            except Exception as e:self.statusBar().showMessage(str(e))
        self.search_corpus(self.query.text())
    def import_corpus(self):
        name,_=QFileDialog.getOpenFileName(self,tr('Индекс трактовок','Interpretation index'),'','JSON (*.json)')
        if not name:return
        try:
            records=C.read_corpus(name)
            if not records:raise C.PortError('No Russian interpretation records')
            C.atomic_json(self.corpuspath,C.load_json(name,256_000_000));self.reload_corpus()
        except Exception as e:QMessageBox.warning(self,'AstraGlass',str(e))
    def search_corpus(self,text):
        query=C.norm(text);self.matches=[r for r in self.corpus if query in C.norm(r['title']+' '+r['body'])][:500];self.library_list.clear();self.library_list.addItems([r['title'] for r in self.matches])
    def library_selected(self,i):
        if 0<=i<len(self.matches):x=self.matches[i];self.library_body.setPlainText(x['sourceTitle']+' · '+x['source']+'\n\n'+x['body'])
    def edit_primary(self):
        self.pause();d=ChartEditor(self,self.current,self.cities)
        if d.exec()==QDialog.DialogCode.Accepted:self.current=d.chart;self.update_header();self.nav.setCurrentRow(1);self.calculate()
    def edit_secondary(self):
        self.pause();self.stop_task();d=ChartEditor(self,self.other,self.cities)
        if d.exec()==QDialog.DialogCode.Accepted:self.other=d.chart;self.events=[];self.events_table.setRowCount(0);self.comparison=None;self.graphic=None
    def preferences(self):
        d=QDialog(self);d.setWindowTitle(tr('Настройки расчёта','Calculation settings'));l=QVBoxLayout(d);o=QListWidget();a=QListWidget()
        for widget,ids,names,checked in [(o,range(1,22),P,self.objects),(a,range(1,25),['']+A,self.aspects)]:
            for i in ids:
                item=QListWidgetItem(names[i]);item.setData(Qt.ItemDataRole.UserRole,i);item.setFlags(item.flags()|Qt.ItemFlag.ItemIsUserCheckable);item.setCheckState(Qt.CheckState.Checked if i in checked else Qt.CheckState.Unchecked);widget.addItem(item)
        pair=QSplitter();pair.addWidget(o);pair.addWidget(a);l.addWidget(pair);box=QDialogButtonBox(QDialogButtonBox.StandardButton.Ok|QDialogButtonBox.StandardButton.Cancel);box.accepted.connect(d.accept);box.rejected.connect(d.reject);l.addWidget(box);d.resize(650,600)
        if d.exec()==QDialog.DialogCode.Accepted:
            self.objects={o.item(i).data(Qt.ItemDataRole.UserRole) for i in range(o.count()) if o.item(i).checkState()==Qt.CheckState.Checked};self.aspects={a.item(i).data(Qt.ItemDataRole.UserRole) for i in range(a.count()) if a.item(i).checkState()==Qt.CheckState.Checked};C.atomic_json(self.settingspath,{'objects':sorted(self.objects),'aspects':sorted(self.aspects)});self.calculate()
    def open_chart(self):
        name,_=QFileDialog.getOpenFileName(self,tr('Открыть карту','Open chart'),'','JSON (*.json)')
        if name:
            try:self.current=C.check_chart(C.load_json(name));self.current_id=None;self.update_header();self.nav.setCurrentRow(1);self.calculate()
            except Exception as e:QMessageBox.warning(self,'AstraGlass',str(e))
    def save_chart(self):
        name,_=QFileDialog.getSaveFileName(self,tr('Сохранить карту','Save chart'),'chart.json','JSON (*.json)')
        if name:
            try:C.atomic_json(name,self.current)
            except Exception as e:QMessageBox.warning(self,'AstraGlass',str(e))
    def export_png(self):
        if not self.data or self.rendered_input!=self.current['input']:return
        name,_=QFileDialog.getSaveFileName(self,tr('Экспорт PNG','Export PNG'),'chart.png','PNG (*.png)')
        if name and not self.wheel.image().save(name):QMessageBox.warning(self,'AstraGlass','Write error')
    def export_pdf(self):
        if not self.data or self.rendered_input!=self.current['input']:return
        name,_=QFileDialog.getSaveFileName(self,tr('Экспорт PDF','Export PDF'),'chart.pdf','PDF (*.pdf)')
        if not name:return
        try:self.write_pdf(name)
        except Exception as e:QMessageBox.warning(self,'AstraGlass',str(e))
    def write_pdf(self,name):
        if not self.data or self.rendered_input!=self.current['input']:raise C.PortError('No current chart')
        family=QApplication.font().family();writer=QPdfWriter(str(name));writer.setPageSize(QPageSize(QPageSize.PageSizeId.A4));writer.setResolution(150);writer.setTitle(self.current['title']);p=QPainter(writer)
        if not p.isActive():raise C.PortError('Cannot write PDF')
        r=QRectF(p.viewport());head=QRectF(r.x(),r.y(),r.width(),100);p.setPen(QColor('black'));p.setFont(QFont(family,12));p.drawText(head,Qt.AlignmentFlag.AlignCenter|Qt.TextFlag.TextWordWrap,self.current['title']+' · '+localtime(self.current['input']));rect=QRectF(r.x(),r.y()+110,r.width(),r.width());self.wheel.draw(p,rect);writer.newPage();p.setPen(QColor('black'));p.setFont(QFont(family,11));r=QRectF(p.viewport());y=35
        for title,rows in [(tr('Положения объектов','Object positions'),self.planet_data),(tr('Куспиды домов','House cusps'),self.houses_data),(tr('Аспекты','Aspects'),[[planet(a['first']),aspect(a['kind']),planet(a['second']),f"{a['orb']:+.2f}°"] for a in self.aspect_rows])]:
            if y+90>r.height():writer.newPage();y=35
            p.setFont(QFont(family,13, QFont.Weight.Bold));p.drawText(QRectF(25,y,r.width()-50,40),Qt.AlignmentFlag.AlignLeft,title);y+=43;p.setFont(QFont(family,9))
            for row in rows:
                if y+32>r.height():writer.newPage();y=35
                p.drawText(QRectF(25,y,r.width()-50,32),Qt.AlignmentFlag.AlignLeft,'    '.join(map(str,row)));y+=32
            y+=20
        p.end()
    def advance(self,sign):
        if self.worker:return
        v=dict(self.current['input'])
        try:
            t=dt.datetime(v['year'],v['month'],v['day'],v['hour'],v['minute'])
            if self.step=='month':n=t.year*12+t.month-1+sign;y,m=divmod(n,12);t=t.replace(year=y,month=m+1,day=min(t.day, __import__('calendar').monthrange(y,m+1)[1]))
            else:t+=dt.timedelta(**{self.step+'s':sign})
            v.update(year=t.year,month=t.month,day=t.day,hour=t.hour,minute=t.minute)
            if v.get('usesAutomaticTimeZone'):
                offsets=C.wall_offsets(v,v.get('timeZoneIdentifier'));v['utcOffset']=v['utcOffset'] if v['utcOffset'] in offsets else offsets[0]
            self.current=C.saved_chart(self.current['title'],self.current['place'],v);self.update_header();self.calculate()
        except Exception as e:self.pause();self.statusBar().showMessage(str(e))
    def play(self,d):self.direction=d;self.timer.start()
    def pause(self):self.timer.stop();self.direction=0
    def play_tick(self):
        if self.direction and not self.worker:self.advance(self.direction)
    def closeEvent(self,event):self.pause();self.stop_task();self.pool.waitForDone(3000);event.accept()

def main():
    ap=argparse.ArgumentParser();ap.add_argument('--resources',type=Path);ap.add_argument('--engine',type=Path);ap.add_argument('--data-dir',type=Path);ap.add_argument('--smoke',action='store_true');ap.add_argument('--dark',action='store_true');ap.add_argument('--screenshot',type=Path);ap.add_argument('--smoke-pdf',type=Path);opts=ap.parse_args()
    if opts.smoke_pdf and not opts.smoke:ap.error('--smoke-pdf requires --smoke')
    local=Path(__file__).resolve().parents[2];resources=opts.resources or Path('/usr/local/share/astraglass');engine=opts.engine or Path('/usr/local/libexec/astraglass/astrolog');data=opts.data_dir or Path(os.environ.get('XDG_DATA_HOME',Path.home()/'.local/share'))/'astraglass';app=QApplication(sys.argv[:1]);app.setApplicationName('AstraGlass');app.setStyle('Fusion');register_ui_font(resources);
    if opts.dark:
        from PyQt6.QtGui import QPalette
        pal=app.palette()
        for role,hexcolor in [(QPalette.ColorRole.Window,'#232326'),(QPalette.ColorRole.WindowText,'#e8e8ec'),(QPalette.ColorRole.Base,'#1b1b1e'),(QPalette.ColorRole.AlternateBase,'#25252a'),(QPalette.ColorRole.Text,'#e8e8ec'),(QPalette.ColorRole.Button,'#34343a'),(QPalette.ColorRole.ButtonText,'#ededf0'),(QPalette.ColorRole.Highlight,'#7561ca'),(QPalette.ColorRole.HighlightedText,'#ffffff'),(QPalette.ColorRole.PlaceholderText,'#a5a5aa')]:pal.setColor(role,QColor(hexcolor))
        app.setPalette(pal)
    w=Main(C.Engine(engine,resources/'Engine'),resources,data)
    w.show()
    if opts.smoke:
        start=dt.datetime.now()
        def check():
            if w.data and not w.worker:
                if opts.screenshot:w.grab().save(str(opts.screenshot))
                if opts.smoke_pdf:w.write_pdf(opts.smoke_pdf)
                raw=QRawFont.fromFont(w.nav.font())
                assert raw.isValid() and all(raw.supportsCharacter(ord(c)) for c in 'АЯаяЁёAa'), 'Missing visible Cyrillic UI glyphs'
                print('Bundled interface font:',raw.familyName(),'Cyrillic verified')
                assert len(w.data['houseCusps'])==12 and len(w.data['positions'])>=10
                print('Qt 6 native chart window rendered');w.close();app.exit(0)
            elif (dt.datetime.now()-start).total_seconds()>30:print('GUI smoke timeout:',w.statusBar().currentMessage(),file=sys.stderr);w.close();app.exit(2)
        timer=QTimer();timer.timeout.connect(check);timer.start(100)
    return app.exec()
if __name__=='__main__':sys.exit(main())
