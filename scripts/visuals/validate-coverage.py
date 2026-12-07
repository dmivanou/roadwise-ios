"""Independent identity/coverage checks. Not an instructor approval of generated concept art."""
from pathlib import Path
import json,hashlib,collections
R=Path(__file__).resolve().parents[2]
def read(p):return json.loads((R/p).read_text())
c=read('src/content/visuals/question-visual-coverage.json');plan=read('content-authoring/visuals/visual-plan.json');byid={d['id']:d for d in c['decisions']}
gbPath='src/content/authored/britain-b-authored.json'
for q in read(gbPath)['questions']:
 d=byid[q['id']]
 plan['questions'].append({'id':q['id'],'sourcePath':gbPath,'country':'GB','bankKind':'roadwise-authored','family':d['family'],'prompt':q['original']['prompt'],'sourceQuestionSHA256':hashlib.sha256(json.dumps(q,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()).hexdigest()})
assert c['version']==1 and c['excludedCountries']==[]
assert len(byid)==len(c['decisions'])==1952
assert set(byid)=={q['id'] for q in plan['questions']}
tr=read('src/content/question-banks/poland-b.ru.json')['questions'];sceneids={s['question']['id'] for s in read('src/content/visuals/question-scenes.json')['scenes']};cache={}
for row in plan['questions']:
 d=byid[row['id']];p=row['sourcePath']
 if p not in cache:cache[p]=read(p)
 original=next(q for lesson in cache[p]['lessons'] for q in lesson['exercises'] if q['id']==row['id']) if row['bankKind']=='interactive' else next(q for q in cache[p]['questions'] if q['id']==row['id'])
 q=d['exercise'] if d['mode']=='interactive' else d['question']
 assert q==original,row['id']
 assert d['sourcePath']==p and d['country']==row['country']
 assert d['sourceQuestionSHA256']==row['sourceQuestionSHA256']==hashlib.sha256(json.dumps(q,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()).hexdigest()
 assert d['mode'] in {'scene','interactive','memo','text'}
 assert (d['mode']=='scene')==(d['id'] in sceneids)
 if row['bankKind']=='official-text-extract':
  assert d['translation']==tr[q['sourceId']]
  assert d['translation']['sourceFingerprint']==q['fingerprint']
 if d['mode']=='memo':
  a=d['diagram'];assert a['condition']==row['prompt']
  assert a['beforeAnswer'] is False and a['scale']=='symbolic-not-to-scale'
  assert all(s and s in a['condition'] for s in a['evidence']+a['metrics'])
  assert a['subject']=='rule' or a['evidence']
  assert row['family'] not in ['plain-text','first-aid']
 else:assert 'diagram' not in d
for p,sha in plan['sourceSHA256'].items():assert hashlib.sha256((R/p).read_bytes()).hexdigest()==sha
report={'questions':1952,'modeCounts':dict(collections.Counter(d['mode'] for d in byid.values())),'subjects':len({d['diagram']['subject'] for d in byid.values() if d['mode']=='memo'}),'sourceIdentity':'passed','fingerprintedPolishTranslation':'passed','originalBanksSHA256':'passed','beforeAnswerLeak':'no after-answer memo is rendered before checking','artSemanticAcceptance':'pending; source identity and structural checks do not validate every illustration'}
(R/'content-authoring/visuals/full-bank-validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(report,ensure_ascii=False,indent=2))
