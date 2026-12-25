"""Synthetic Qt native widget interaction; run QT_QPA_PLATFORM=offscreen."""
import os, pathlib, sys, tempfile, time
ROOT=pathlib.Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT/'FreeBSD/qt6'))
from PyQt6.QtWidgets import QApplication
from PyQt6.QtGui import QImage
import gui,core as C
app=QApplication([]);results=[]
def check(name,condition):assert condition,name;results.append(name);print('PASS',name)
def until(predicate,seconds=15):
    start=time.monotonic()
    while not predicate() and time.monotonic()-start<seconds:app.processEvents();time.sleep(.02)
    assert predicate(),w.statusBar().currentMessage()
with tempfile.TemporaryDirectory() as tmp:
    folder=pathlib.Path(tmp);res=folder/'resources';res.mkdir();(res/'Engine').symlink_to(ROOT/'Upstream/Astrolog',target_is_directory=True);(res/'Fonts').symlink_to(ROOT/'Resources/Fonts',target_is_directory=True)
    w=gui.Main(C.Engine(ROOT/'Engine/bin/astrolog',ROOT/'Upstream/Astrolog'),res,folder/'data');w.show();until(lambda:w.data is not None and w.worker is None);check('real natal chart',len(w.data['positions'])==12);check('right panel',w.cusps.rowCount()==12 and w.summary_aspects.rowCount()>0)
    w.resize(840,600);app.processEvents();check('small window',w.wheel.width()>0 and w.summary_aspects.height()>0);w.resize(1450,900);app.processEvents()
    w.catalog_save();check('saved compatible database',len(C.database(w.dbpath)['charts'])==1);w.catalog_save();check('update does not duplicate chart',len(C.database(w.dbpath)['charts'])==1);check('last good backup',w.dbpath.with_suffix('.last-good.json').is_file())
    C.atomic_json(w.corpuspath,{'schemaVersion':1,'sources':[],'records':[{'id':'synthetic','title':'Пример','body':'Синтетический тестовый текст','source':'fixture','sourceTitle':'Синтетический источник','bindings':['planet:1']}]});w.reload_corpus();w.show_interpretation(['planet:1']);check('local interpretation lookup','Синтетический тестовый текст' in w.interpret.toPlainText());w.back_interp.click();check('return to aspects',w.interpret.isHidden())
    w.nav.setCurrentRow(4);w.compute_relationship(False);until(lambda:w.comparison is not None and w.worker is None);check('native comparison',w.relation_table.rowCount()>0);w.nav.setCurrentRow(7);w.generate_graphic();until(lambda:w.graphic is not None and w.worker is None);check('native bitmap',not w.graphic.isNull());w.nav.setCurrentRow(6);w.generate_report();until(lambda:bool(w.report.toPlainText()) and w.worker is None);check('native report',len(w.report.toPlainText())>100)
    w.nav.setCurrentRow(1);w.advance(1);until(lambda:w.rendered_input==w.current['input'] and w.worker is None);check('time navigation',w.current['input']['hour']==13);check('chart image',not w.wheel.image().isNull());w.close();app.processEvents()
print(f'{len(results)} Qt widget checks passed')
