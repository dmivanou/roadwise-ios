"""Produce a draft, question-specific visual design inventory. Never changes banks."""
import collections,csv,hashlib,json,re
from pathlib import Path
ROOT=Path(__file__).resolve().parents[2]
OUT=ROOT/'content-authoring/visuals'
def read(p):return json.loads(p.read_text())
# Each family has a purpose, required facts and separate question/explanation stages.
FAMILIES={
'junction':('Приоритет на перекрёстке','animation','Топология перекрёстка, участники, их стороны и намерения, действующие регуляторы','Неподвижные участники; только регуляторы и намерения из условия','Последовательный проезд; ожидающий участник остаётся перед конфликтной областью','Пересечение подтверждённых траекторий; короткая остановка в зоне конфликта'),
'roundabout':('Круговое движение','animation','Знаки при въезде, полосы, положение участников и намерения','Круг и участники без подсказки очередности','Разобрать въезд, движение или выезд по конкретному условию','Конфликт в месте слияния только при подтверждённых маршрутах'),
'lane-change':('Перестроение и выбор полосы','animation','Смежные полосы, попутные участники, заданное направление манёвра','Показать исходные полосы; сигнал только если он указан','Проход участника и перемещение в безопасный промежуток; условный пример пометить','Боковой конфликт только для проверенной пары траекторий'),
'turn-reverse':('Поворот, разворот, задний ход','animation','Разрешённые направления, знаки, положение автомобиля и других участников','Автомобиль в исходном положении; разрешённый путь скрыт','Короткая траектория с фиксацией точки принятия решения','Выделить нарушенный участок; столкновение только при реальном конфликте'),
'overtaking':('Обгон и объезд','animation','Направления, полосы, видимость, транспорт и запреты, прямо заданные текстом','Сохранить видимый участок и участников; не дорисовывать свободную встречную полосу','Последовательность решения и безопасного манёвра; без придуманного запаса дистанции','Показать конфликт или нехватку видимости; не гарантировать аварию'),
'narrow-slope':('Узкий участок и уклон','animation','Направления участников, уклон, знаки и препятствие','Ограниченное пространство, видимый уклон/препятствие из условия','Освобождение участка и последовательный разъезд','Конфликт в узком месте; без добавления знака приоритета'),
'crossings':('Пешеходы и велосипедные пересечения','animation','Тип пересечения, положение и намерения людей, сигналы','Люди и транспорт в заданных местах; без зелёного выделения правильного участника','Пауза автомобиля и проход/проезд по условию','Зона конфликта и остановка; без показа травм'),
'public-transport':('Автобусы и трамваи','animation','Остановка/рельсы, направление, сигнал, положение пассажиров','Не добавлять рельсы или платформу, если их нет в условии','Отдельно показать посадку, старт автобуса или движение трамвая','Закрытый проход или конфликт траекторий, без травм людей'),
'railway':('Железнодорожный переезд','animation','Состояние шлагбаума и сигнала, поезд/затор только если они упомянуты','Показать заданный сигнал/движение шлагбаума без смены его смысла','Остановка перед опасной областью; не открывать автоматически запрещающий сигнал','Въезд в опасную область; поезд не добавлять для эффектной аварии'),
'parking':('Остановка, стоянка, двери','static','Ориентир, сторона, заданное расстояние, знак/исключение','Нейтральная линейка только с расстоянием из вопроса','После ответа показать применимый порог/область из объяснения','Выделить мешающий объект или недопустимое положение'),
'speed-distance':('Скорость, дистанция и расчёт','animation','Данные скорости/дистанции, условия, единицы, явно названная учебная модель','Показать входные данные; ответ и нормативный порог скрыть','Раздельные интервалы реакции/торможения только если они заданы; учебная модель помечена','Не представлять учебную формулу точной физикой реального автомобиля'),
'weather-visibility':('Погода, видимость и сцепление','animation','Названные погодные условия, обзор, опасность','Туман/дождь/ограниченный обзор без скрытых новых участников','Показать уменьшение обзора, безопасное решение, восстановление контроля','Потеря сцепления иллюстративная; не выдавать её за неизбежность'),
'lighting':('Фары и видимость автомобиля','animation','Время суток, дорожная среда, встречный/попутный транспорт, тип света','Обстановка из текста; световой режим не должен заранее дать ответ','Сравнить световые режимы по данному объяснению','Слепящая область только когда ослепление относится к условию'),
'signs':('Дорожный знак крупным планом','static','Страна, точный код/вид и таблички, проверенный официальный образец','Точная форма/цвет/стрелки; без подписи с ответом','Пояснить смысл и зону действия по первоисточнику страны','Выделить элемент знака; не анимировать аварию'),
'markings':('Дорожная разметка','static','Тип и цвет линии, сторона автомобиля, сигналы/знаки если они заданы','Показать разметку и положение машины; разрешённый путь не подсвечивать','Показать пересечение/границу только для конкретного условия','Остановить путь на запрещённой линии'),
'control':('Светофор и регулировщик','animation','Фаза, секция, направление взгляда и тела регулировщика, страна','Сигнал из условия; жест и камера должны совпадать с нормативным описанием','Выделить соответствие направления/сигнала после ответа','Ошибка направления, без придуманного встречного движения'),
'emergency-vehicle':('Спецтранспорт и маячки','animation','Цвет маячка, наличие звука, направление и специальные условия','Не добавлять сирену к одному маячку','Освободить путь установленным способом без новой опасности','Конфликт пространства; не приписывать приоритет любому маячку'),
'breakdown':('Поломка и действия после ДТП','static','Место, вид неисправности/происшествия, наличие людей и опасностей','Обзор места; люди без травм и драматизации','Последовательность мер из объяснения, без дополнительных медицинских действий','Выделить незащищённое место или непринятую меру'),
'passengers':('Пассажиры и детские устройства','static','Возраст/рост, место, устройство и исключения только из условия','Крупный салон и нейтральные размеры/места','Выделить положение/оснащение по объяснению страны','Подсветить неверное размещение; без удара ребёнка'),
'load-tow':('Груз, прицеп и буксировка','static','Массы, размеры, сцепка, состояние буксируемого автомобиля','Силуэты и заданные массы/габариты; не показывать искомый предел','Крепление/геометрия/сумма по конкретному условию','Выделить опасное крепление; не изображать выдуманное падение груза'),
'vehicle-check':('Техническая проверка','static','Конкретная деталь, дефект, показания, проверенный образец индикатора','Макро шины, света, стекла или узла, без подписи правильного вывода','Сравнить состояние с требованием из объяснения','Подсветить дефект; без обязательной аварии'),
'cabin':('Органы управления и приёмы','static','Орган управления/приём, тип автомобиля если указан','Крупный узел или педали, без выдуманной модели автомобиля','Показать взаимосвязь действий, не универсальную инструкцию для любой машины','Выделить неправильное действие; без повреждений машины'),
'first-aid':('Первая помощь','static','Указанные симптомы и действия; медицинская проверка обязательна','Спокойная пиктограмма ситуации; без процедурной демонстрации','Существующий текст/схема решений после проверки инструктором','Нейтральное объяснение; без изображения травм или проигрыша в виде смерти'),
'eco-hazard':('Экономичность и распознавание риска','static','Конкретная опасность/технический приём из вопроса','Смысловой объект крупно; без произвольных процентов экономии','Показать причинную связь, указанную в объяснении','Выделить фактор риска; не приписывать ему гарантированную аварию'),
'plain-text':('Текстовое задание','text','Не требуется дорожная сцена','Читаемый вопрос и варианты','Обычный разбор и источник','Обычная обратная связь без дорожной аварии')
}
ANIMATED={k for k,v in FAMILIES.items() if v[1]=='animation'}
def classify(q):
 t=q.get('topic','').lower();s=q['prompt'].lower()
 if re.search(r'на (рисунк|изображени)|показанн.*знак|этот знак',s) and not re.search(r'[«"]|знак[^.]*\d',s): return 'signs','deferred','Нужна идентификация исходного знака/изображения; не угадывать его по ответам.'
 if re.search(r'компресси|реанимац|искусственн.*дых|жгут|рвот|судорог|ожог|обморож|инородн.*тел|подавил|захлеб|поперх|захлин',s):return 'first-aid','deferred','Медицинская схема/процедура требует отдельной профессиональной проверки.'
 if re.search(r'промилл|алкогол|наркот|опьян|страхов|свидетельств|документ|зарегистрирован|регистрац|удостоверени|стаж|срок.*прав|числ.*балл|штраф|наказан|санкц|техосмотр|собственник|владелец|ответственност',s): return 'plain-text','text','Изображение не помогает проверить сформулированное правовое требование.'
 if t in ['first-aid','firstaid'] or re.search(r'пострадавш|кровотеч|дыхан|сознани|бессознатель|не реагирует|утоплен|отравил|боль в груди',s):return 'first-aid','static','Символическая схема распознавания/вызова помощи; без неподтверждённой техники.'
 if re.search(r'шлагбаум|переезд|поезд|рельс',s) and (t in ['railway','rail','signs','road-signs'] or not t): return 'railway','animation','Движение шлагбаума/сигнала или положение транспорта имеет учебный смысл.'
 if re.search(r'кругов|перед круг|на круге|с круга|кольц',s):return 'roundabout','animation','Нужно видеть положение на круге и место въезда/выезда.'
 if re.search(r'узк|уклон|подъём|спуск',s) and t in ['overtaking','slopes','priority','intersections','junctions']:return 'narrow-slope','animation','Пространственное ограничение влияет на разъезд.'
 if re.search(r'перестра|перестро|полос',s) and t in ['lanes','position','manoeuvres','maneuvers','basics','overtaking']:return 'lane-change','animation','Отношение соседних полос и участников удобно показывать движением.'
 if t.startswith('signs') or t in ['signs','road-signs'] or ('знак' in s and t=='markings' and 'разметк' not in s):
  return 'signs','static','Нужен точный знак страны; семантическая анимация только после ответа.'
 if t in ['marking','markings'] or (not t and re.search(r'разметк|линия.*(сплошн|прерывист)|полос.*размет',s)):return 'markings','static','Точная геометрия линии важнее декоративного движения.'
 if t in ['signals'] or (not t and re.search(r'регулировщик|светофор',s)):return 'control','animation','Значимы состояние сигнала и направления участников.'
 if t in ['special'] or re.search(r'маяч|спецавтом|спецтранспорт|специальн.*сигнал',s):return 'emergency-vehicle','animation','Нужно различать комбинации маячка, звука и специальных условий.'
 if t in ['priority','intersections','junctions']:return 'junction','animation','Очередность и точки конфликта помогают понять приоритет.'
 if t in ['pedestrians','crossings','cyclists','pedestrian-duties','other-road-users'] or (not t and re.search(r'пешеход|велосипед|бел.*трость',s)):return 'crossings','animation','Значимы пути и положение человека/велосипеда.'
 if t in ['railway','rail']:return 'railway','animation','Положение на переезде и сигналы требуют отдельной сцены.'
 if t in ['public-transport','publictransport'] or (not t and re.search(r'трамвай|автобус.*останов',s)):return 'public-transport','animation','Рельсовый/маршрутный транспорт требует своей геометрии.'
 if t in ['parking'] or (not t and re.search(r'останов|стоянк|парков|двер',s)):return 'parking','static','Положение автомобиля и расстояние читаются на спокойной схеме.'
 if t in ['speed','distance','calculations'] or (not t and re.search(r'скорост|тормозн.*путь|дистанц',s)):return 'speed-distance','animation','После ответа можно объяснить интервалы, но не выдумывать физические значения.'
 if t in ['lights','lighting','technical-lights'] or (not t and re.search(r'свет|фар|огн',s)):return 'lighting','animation','Световой режим и его действие хорошо видны при сравнении.'
 if t in ['weather'] or (not t and re.search(r'туман|снег|занос|дожд|акваплан|скольз',s)):return 'weather-visibility','animation','Видимость/сцепление можно показать без лишних объектов.'
 if t in ['maneuvers','manoeuvres']:return 'turn-reverse','animation','Манёвр требует точной траектории и дорожной геометрии.'
 if t in ['overtaking']:return 'overtaking','animation','Важны последовательность манёвра и встречное пространство.'
 if t in ['passengers','passenger-duties','children'] or (not t and re.search(r'ребён|ребен|детск|ремн|пассажир',s)):return 'passengers','static','Крупный салон объясняет устройство и размещение.'
 if t in ['cargo','loads','towing'] or (not t and re.search(r'прицеп|буксир|груз|масса|массы|массой',s)):return 'load-tow','static','Массы, размеры и соединение лучше видны на предметной схеме.'
 if t.startswith('technical') or t in ['technical','maintenance'] or (not t and re.search(r'шин|протектор|неисправ|индикатор|масл|омывател|стеклоочист',s)):return 'vehicle-check','static','Нужна конкретная деталь крупно, а не общий перекрёсток.'
 if t in ['mechanics']:return 'cabin','static','Органы управления и последовательность действий показываются отдельно.'
 if t in ['eco-hazard','hazards','environment','ecology','warning','column','motorway','motorways','highway','residential','basics','obligations','duties','emergency','crash','accidents','incidents','learning','training','accessibility','licence']:
  if t in ['licence','learning','training','accessibility']:
   if re.search(r'прицеп|масс|кресл|ремн|перевоз',s):return 'load-tow' if 'прицеп' in s else 'passengers','static','Предметная схема уместна для указанных размеров/оснащения.'
   return 'plain-text','text','Текстовое знание/условие допуска; декоративная сцена увеличит высоту вопроса.'
  if t in ['crash','accidents','incidents','emergency']:return 'breakdown','static','Обзор места и мер безопасности вместо выдуманной аварии.'
  if re.search(r'перекрёст|перекрест|приоритет|уступ',s):return 'junction','animation','Нужен отдельный разбор приоритета с проверкой участников.'
  if re.search(r'полос|правая|правую|левую|левый|левая',s):return 'lane-change','animation','Положение относительно полос требует наглядной схемы.'
  if re.search(r'скорост|тормозн|дистанц',s):return 'speed-distance','animation','Пояснить скорость и пространство по данным условия.'
  return 'eco-hazard','static','Смысловая иллюстрация фактора риска; при отсутствии полезной детали оставить текст.'
 if not t:
  if re.search(r'педал|сцеплен|рул|зеркал|троган|двигател',s):return 'cabin','static','Крупный узел помогает распознать предмет вопроса.'
  if re.search(r'категор|право.*управл|лет|возраст',s):return 'plain-text','text','Не нужно показывать картинку с подсказкой категории/возраста.'
 return 'plain-text','text','Изображение не добавляет полезного пространственного условия.'
def build():
 sourcepaths=[];questions=[]
 def add(path,country,kind,q,prompt,explanation='',topic=''):
  questions.append({'id':q['id'],'country':country,'bankKind':kind,'fingerprint':q.get('fingerprint'),'sourceQuestionSHA256':hashlib.sha256(json.dumps(q,sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()).hexdigest(),'promptLanguage':'ru','promptSourcePath':'src/content/question-banks/poland-b.ru.json' if kind=='official-text-extract' else str(path.relative_to(ROOT)),'originalPrompt':q.get('original',{}).get('prompt',prompt),'prompt':prompt,'explanation':explanation,'topic':topic,'sourcePath':str(path.relative_to(ROOT)),'rulePoints':q.get('rulePoints',q.get('sourceIds',[])),'originalLanguage':q.get('originalLanguage'),'sourceURL':q.get('sourceURL')})
 for d in read(ROOT/'src/content/authored/authored-countries.json'):
  if d['country']=='GB':continue
  p=ROOT/'src/content/authored'/(d['filename']+'.json');sourcepaths.append(p)
  for q in read(p)['questions']:add(p,d['country'],'roadwise-authored',q,q['original']['prompt'],q.get('explanation',''),q['topic'])
 p=ROOT/'src/content/germany-module.json';sourcepaths.append(p)
 for lesson in read(p)['lessons']:
  for q in lesson['exercises']:add(p,'DE','interactive',q,q['prompt'],q['explanation'],'priority')
 p=ROOT/'src/content/question-banks/poland-b.json';tr=ROOT/'src/content/question-banks/poland-b.ru.json';holds=ROOT/'src/content/question-banks/holds.json';sourcepaths.extend([p,tr,holds]);translations=read(tr)['questions'];held=read(holds)
 for q in read(p)['questions']:
  if q['id'] in held or q.get('media') is not None:continue
  row=translations.get(q['sourceId'])
  assert row and row['sourceFingerprint']==q['fingerprint'],q['id']
  add(p,'PL','official-text-extract',q,row['prompt'])
 result=[]
 for q in questions:
  family,mode,reason=classify(q);f=FAMILIES[family]
  review=['condition-layout-review']
  if family in ['signs','control','markings'] or re.search(r'знак|разметк|светофор|регулировщик',q['prompt'].lower()):review.append('country-asset-and-orientation-review')
  if family=='first-aid':review.append('medical-instructor-review')
  if family=='speed-distance':review.append('numeric-model-review')
  if q['bankKind']=='official-text-extract':review.append('original-polish-text-review')
  if mode=='text':review=['text-only-choice-review']
  result.append({**q,'family':family,'mode':mode,'reason':reason,'status':'design-candidate-not-approved','requiredFacts':f[2],'beforeAnswer':f[3],'afterAnswer':f[4],'wrongAnswer':f[5],'reviewGates':review,'givenNumbers':re.findall(r'\d+(?:[.,]\d+)?',q['prompt']),'beforeAnswerMayRevealCorrectAnswer':False,'officialExplanationUnavailable':q['bankKind']=='official-text-extract','productionReady':False})
 summary={c:dict(collections.Counter(q['mode'] for q in result if q['country']==c)) for c in ['DE','BY','KZ','PL','RU','UZ']}
 doc={'schemaVersion':1,'status':'design-candidates-not-production-scenes','excludedCountries':['GB'],'countries':list(summary),'totalQuestions':len(result),'countrySummary':summary,'classification':'Reproducible topic/keyword first pass; requires per-question storyboard and source review. Not human approval of every layout.','sourceSHA256':{str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in sourcepaths},'families':{k:dict(zip(['title','preferredMode','requiredFacts','beforeAnswer','afterAnswer','wrongAnswer'],[v[0],v[1],v[2],v[3],v[4],v[5]])) for k,v in FAMILIES.items()},'questions':result,'licenseNotice':'NOTICE.md; only the Polish official extract-derived entries are subject to the stated CC BY-SA terms.'}
 assert len(result)==1742,len(result);assert len({q['id'] for q in result})==len(result)
 assert all(q['country']!='GB' for q in result)
 OUT.mkdir(exist_ok=True,parents=True);(OUT/'visual-plan.json').write_text(json.dumps(doc,ensure_ascii=False,indent=2)+'\n')
 with (OUT/'question-visuals.csv').open('w') as out:
  fields=['id','country','bankKind','topic','family','mode','reason','prompt','requiredFacts','beforeAnswer','afterAnswer','wrongAnswer','status'];w=csv.DictWriter(out,fieldnames=fields,lineterminator='\n');w.writeheader();w.writerows({k:q[k] for k in fields} for q in result)
 print(json.dumps(summary,ensure_ascii=False,indent=2));print('Total',len(result),'GB excluded; source files read only.')
if __name__=='__main__':build()
