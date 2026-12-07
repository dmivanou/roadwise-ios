from pathlib import Path
import json,re,collections,hashlib
from plan import classify
from britain import specialize
R=Path(__file__).resolve().parents[2]
def read(p):return json.loads((R/p).read_text())
plan=read('content-authoring/visuals/visual-plan.json')
# Preserve the original six-country design inventory; append Britain's actual bank.
gbPath='src/content/authored/britain-b-authored.json'
for q in read(gbPath)['questions']:
 row={'id':q['id'],'country':'GB','bankKind':'roadwise-authored','sourcePath':gbPath,'prompt':q['original']['prompt'],'topic':q['topic'],'sourceQuestionSHA256':hashlib.sha256(json.dumps(q,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()).hexdigest()}
 row['family']=classify({**row,'topic':{'control':'mechanics','vulnerable':'other-road-users','security':'eco-hazard','navigation':'eco-hazard'}.get(q['topic'],q['topic'])})[0]
 plan['questions'].append(row)
plan['countries'].append('GB')
scenes={s['question']['id'] for s in read('src/content/visuals/question-scenes.json')['scenes']}
# These are concept illustrations, not reconstructed road layouts or official sign replicas.
# Every evidence span comes from the condition; after-answer figures only use source text.
RULES=[
 ('regulator',r'\bрегулировщик'),
 ('door',r'\bдвер|\bзамок|\bзамки'),
 ('camera',r'\bкамера заднего|\bкамеру заднего'),
 ('gearbox',r'\bпередач|\bна механике'),
 ('barrier',r'\bограждени|\bперекрывает участок'),
 ('tyre',r'\bшин|\bпротектор|\bкол[её]с'),
 ('seatbelt',r'\bрем[её]н|\bремн|\bприст[её]г'),
 ('childSeat',r'\bдетск.*кресл|\bреб[её]нок|\bреб[её]нка|\bреб[её]нку|\bдетей'),
 ('trailer',r'\bприцеп|\bбуксир|\bсцепк|\bсцепное'),
 ('cargo',r'\bгруз|\bбагаж|\bкоробк|\bбокс на крыше|\bпредмет выступает'),
 ('mirror',r'\bзеркал|\bслеп.*зон'),
 ('wiper',r'\bстеклоочист|\bстеклоомывател|\bомывател'),
 ('brakes',r'\bтормоз|\bABS\b|\bASR\b'),
 ('engine',r'\bдвигател|\bмасл|\bтоплив|\bаккумулятор|\bвыброс|\bвыпуск|\bперегрев|\bэлектропровод'),
 ('phone',r'\bтелефон|\bпереписк|\bпесню|\bзвонок'),
 ('attention',r'\bустал|\bсон|\bвнимани|\bреакци|\bлекарств'),
 ('headlights',r'\bфар|\bфонар|\bогн|\bосвещени|\bсветовозвращ|\bдальним светом|\bдальний свет|\bближний свет|\bближнего света'),
 ('beacon',r'\bмая[кч]|\bсирен'),
 ('signal',r'\bсветофор|\b(?:зел[её]н|ж[её]лт|красн)[а-я]*\s+(?:транспортн[а-я]*\s+)?сигнал|\bдополнительн.*секц|\bосновной зел[её]н|\b[ут] (?:тебя|тебе) зел[её]н|\bзагорелся.*зел[её]н'),
 ('gate',r'\bшлагбаум|\bжелезнодорож|\bжелезной|\bпереезд|\bпоезд(?:а|у|ом|ы)?\b'),
 ('bicycle',r'\bвелосипед|\bсамокат|\bмопед'),
 ('pedestrian',r'\bпешеход|\bтрость|\bтростью|\bподвижности'),
 ('bus',r'\bавтобус|\bтрамвай|\bмаршрутн'),
 ('speed',r'\bскорост|\bпредел|\bкм/ч|\bкм в час|\bmph'),
 ('interval',r'\bдистанц|\bинтервал|\bрасстоян'),
 ('visibility',r'\bвидимост|\bобзор|\bтуман|\bдожд|\bснег|\bскольз|\bл[её]д|\bветер|\bветра'),
 ('roadLine',r'\bразметк|\bсплошн|\bпрерывист|\bштрих|\bстоп-линия|\bстоп-линии'),
 ('parking',r'\bпарков|\bстоянк|\bостанов|\bобочин'),
 ('roundabout',r'\bкругов|\bкруге|\bкруга|\bперед кругом'),
 ('lanes',r'\bполос|\bперестро|\bперестра'),
 ('sign',r'\bзнак|\bтабличк|\bSTOP\b|\bтреугольник|\bромб|\bсиний круг|\bкрасный круг'),
 ('steering',r'\bрул|\bпедал|\bсцеплен'),
 ('vehicle',r'\bвыезж|\bвъех|\bвъезж|\bсъезд|\bприлегающ|\bавтомобил|\bмашин|\bводител|\bтранспорт|\bезд|\bпроезд|\bпроех|\bвъезд|\bвыезд|\bман[её]вр|\bповорот|\bповорач|\bобгон|\bразворот|\bуступ|\bпреимущ|\bперекр[её]ст'),
 ('safety',r'\bопасн|\bбезопасн|\bавари|\bДТП\b|\bстолкнов|\bживотн')]
# Sign artwork only for unambiguous names/descriptions present in the condition.
# All other sign questions get a neutral sign concept; not a guessed national sign.
SIGN=[('stop',r'\bSTOP\b|красный восьмиуголь'),('yield',r'знак [«\"]Уступите дорогу|красно-белый перев[её]рнутый треугольник'),('noEntry',r'знак [«\"]Въезд запрещ[её]н|красный круг с белой горизонтальной полосой'),('noStopping',r'знак[а-я\s«\"]{0,15}Остановка запрещена|синий круг с красным крестом'),('noParking',r'знак[а-я\s«\"]{0,15}Стоянка запрещена[»\"]|синий круг с одной красной диагональю'),('priority',r'ж[её]лтый ромб с белой каймой')]
metrics=re.compile(r'(?<![\w.])\d+(?:[.,]\d+)?\s*(?:mph|миль/ч|миль в час|км/ч|км в час|мм|см|м(?![\w])|тонн[а-я]*|т(?![\w])|кг|с(?![\w])|секунд[а-я]*|минут[а-я]*|час[а-я]*|%)(?![\w])',re.I)
translations=read('src/content/question-banks/poland-b.ru.json')['questions']
cache={};decisions=[]
for row in plan['questions']:
 p=row['sourcePath']
 if p not in cache:cache[p]=read(p)
 data=cache[p]
 if row['bankKind']=='interactive':
  q=next(q for lesson in data['lessons'] for q in lesson['exercises'] if q['id']==row['id'])
 else:q=next(q for q in data['questions'] if q['id']==row['id'])
 d={'id':row['id'],'country':row['country'],'sourcePath':p,'sourceQuestionSHA256':row['sourceQuestionSHA256'],'question':q if row['bankKind']!='interactive' else None,'exercise':q if row['bankKind']=='interactive' else None,'family':row['family'],'translation':translations.get(q['sourceId']) if row['bankKind']=='official-text-extract' else None}
 if row['id'] in scenes:d.update(mode='scene',reason='Exact native scene binding; existing renderer.')
 elif row['bankKind']=='interactive':d.update(mode='interactive',reason='Existing interactive road scene; no duplicate visual.')
 elif row['family']=='plain-text':d.update(mode='text',reason='Legal or abstract recall; no useful graphical condition.')
 elif row['family']=='first-aid':d.update(mode='text',reason='No unreviewed medical technique illustrations; source text retained.')
 else:
  prompt=row['prompt'];subject='rule';evidence=[];variant=None
  for focus,pattern in RULES:
   if focus=='childSeat' and row['family']!='passengers' and not re.search(r'кресл|удержива|перевоз|пассажир|сидень',prompt,re.I):continue
   m=re.search(pattern,prompt,re.I)
   if m:subject=focus;evidence=[m.group()];break
  # Exclude color words that refer to markings, vegetation or a sign illustration.
  if re.search(r'\bразметк|\b(?:сплошн|прерывист)[а-я]* линия',prompt,re.I):
   subject='roadLine';evidence=[re.search(r'\bразметк|\b(?:сплошн|прерывист)[а-я]* линия',prompt,re.I).group()]
  if re.search(r'\bшлагбаум|\bпереезд|\bжелезнодорож',prompt,re.I):
   subject='gate';evidence=[re.search(r'\bшлагбаум|\bпереезд|\bжелезнодорож',prompt,re.I).group()]
  if row['family']=='signs' and re.search(r'\bзнак|\bтабличк',prompt,re.I):
   subject='sign';evidence=[re.search(r'\bзнак|\bтабличк',prompt,re.I).group()]
  # Explicit basic sign shape beats generic object, but is always AFTER answering.
  for symbol,pattern in SIGN:
   m=re.search(pattern,prompt,re.I)
   if m and row['family']=='signs':subject='sign';variant=symbol;evidence=[m.group()];break
  signal=None;lineStyle=None;lineColor=None;gateState=None;beaconColor=None;laneCount=None;towType=None;cycleType=None;transportType=None;lampSide=None;regulatorFacing=None;regulatorArms=None
  if subject=='signal':
   lower=prompt.lower().replace('ё','е')
   colors=[name for name,stem in [('red','красн'),('yellow','желт'),('green','зелен')] if stem in lower]
   if len(colors)==1:signal=colors[0]
   if 'одновременно' in lower and colors==['red','yellow']:signal='redYellow'
   if len(colors)==1 and 'мига' in lower and colors[0] in ['green','yellow']:signal='flashing'+colors[0].title()
   if set(colors)=={'green','yellow'} and re.search(r'сменил|сменяет|сменится',lower):signal='greenToYellow'
   # Complex or disabled signal geometry is not reconstructed from color keywords.
   if re.search(r'стрелк|крест|реверсив|дополнительн|выключен|не горит|не горят|погас|регулировщик',lower):signal=None
  if subject=='roadLine':
   lower=prompt.lower().replace('ё','е')
   if 'сплошн' in lower and 'прерывист' not in lower:lineStyle='doubleSolid' if 'двойн' in lower else 'solid'
   elif 'прерывист' in lower and 'сплошн' not in lower:lineStyle='doubleBroken' if 'двойн' in lower else 'broken'
   if 'стоп-линия' in lower or 'стоп-линии' in lower:lineStyle='stopLine'
   if 'заштрих' in lower:lineStyle='hatch'
  lower=prompt.lower().replace('ё','е')
  if subject=='roadLine':
   lineColor='yellow' if 'желт' in lower else 'white' if 'бел' in lower else None
  if subject=='gate':
   if re.search(r'шлагбаум[а-я\s]{0,18}(?:открыт|поднят)',lower):gateState='raised'
   if re.search(r'шлагбаум[а-я\s]{0,18}(?:закрыт|опущен)',lower):gateState='closed'
   if re.search(r'шлагбаум[а-я\s]{0,18}опуска',lower):gateState='closing'
  if subject=='beacon':
   colors=[name for name,stem in [('blue','син'),('amber','желт'),('red','красн')] if re.search(r'\b'+stem,lower)]
   if len(colors)==1:beaconColor=colors[0]
   elif set(colors)=={'blue','red'}:beaconColor='blueRed'
  if subject=='lanes':
   m=re.search(r'\b(две|двух|2|три|трех|3|четыре|четырех|4)\s+(?:[а-я]+\s+){0,2}полос',lower)
   if m:laneCount={'две':2,'двух':2,'2':2,'три':3,'трех':3,'3':3,'четыре':4,'четырех':4,'4':4}[m[1]]
  if subject=='trailer':towType='mechanical' if 'буксир' in lower and 'прицеп' not in lower else 'trailer'
  if subject=='bicycle':cycleType='bicycle' if 'велосипед' in lower else 'scooter' if 'самокат' in lower else 'moped'
  if subject=='bus':transportType='tram' if 'трамва' in lower else 'bus'
  if subject=='headlights':lampSide='rear' if 'задн' in lower else 'front' if re.search(r'\bфар|\bпередн',lower) else None
  if subject=='regulator':
   if 'спиной' in lower:regulatorFacing='back'
   elif 'грудью' in lower:regulatorFacing='front'
   elif 'левым боком' in lower:regulatorFacing='left'
   elif 'правым боком' in lower:regulatorFacing='right'
   if 'руки опущены' in lower:regulatorArms='down'
   elif re.search(r'руки (?:вытянуты )?в стороны',lower):regulatorArms='sides'
   elif re.search(r'прав[а-я]* рука (?:вытянута )?вперед',lower):regulatorArms='rightForward'
   elif re.search(r'рук[а-я\s]{0,16}вверх',lower):regulatorArms='up'
  d.update(mode='memo',reason='After-answer concept illustration; no reconstruction of unspecified participants or priority.',diagram={'subject':subject,'variant':variant,'signal':signal,'lineStyle':lineStyle,'lineColor':lineColor,'gateState':gateState,'beaconColor':beaconColor,'laneCount':laneCount,'towType':towType,'cycleType':cycleType,'transportType':transportType,'lampSide':lampSide,'regulatorFacing':regulatorFacing,'regulatorArms':regulatorArms,'evidence':evidence,'condition':prompt,'beforeAnswer':False,'metrics':list(dict.fromkeys(metrics.findall(prompt))), 'scale':'symbolic-not-to-scale'})
 if row['country']=='GB':specialize(d)
 decisions.append(d)
assert len(decisions)==1952 and len({d['id'] for d in decisions})==1952
out={'version':1,'excludedCountries':[],'decisions':decisions}
(R/'src/content/visuals/question-visual-coverage.json').write_text(json.dumps(out,ensure_ascii=False,indent=2)+'\n')
report={'total':len(decisions),'countries':{},'modes':dict(collections.Counter(d['mode'] for d in decisions)),'subjects':dict(collections.Counter(d.get('diagram',{}).get('subject') for d in decisions if d['mode']=='memo')),'stage':'Implemented concept illustrations; not1952 bespoke animated road scenes. Art/instructor/device acceptance pending.'}
for c in plan['countries']:report['countries'][c]=dict(collections.Counter(d['mode'] for d in decisions if d['country']==c))
(R/'content-authoring/visuals/full-bank-coverage.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(report,ensure_ascii=False,indent=2))
