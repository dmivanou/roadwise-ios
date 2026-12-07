"""Independent coverage/source-integrity checks for the draft visual plan."""
import hashlib,json,collections
from pathlib import Path
R=Path(__file__).resolve().parents[2]
def read(p):return json.loads(p.read_text())
d=read(R/'content-authoring/visuals/visual-plan.json');entries=d['questions'];actual={}
for b in read(R/'src/content/authored/authored-countries.json'):
 if b['country']=='GB':continue
 for q in read(R/'src/content/authored'/(b['filename']+'.json'))['questions']:actual[q['id']]=(b['country'],q,q['original']['prompt'])
for lesson in read(R/'src/content/germany-module.json')['lessons']:
 for q in lesson['exercises']:actual[q['id']]=('DE',q,q['prompt'])
tr=read(R/'src/content/question-banks/poland-b.ru.json')['questions'];holds=read(R/'src/content/question-banks/holds.json')
for q in read(R/'src/content/question-banks/poland-b.json')['questions']:
 if q['id'] not in holds and q.get('media') is None:actual[q['id']]=('PL',q,tr[q['sourceId']]['prompt'])
assert len(entries)==1742 and len(actual)==1742
assert len(set(q['id'] for q in entries))==1742
assert set(q['id'] for q in entries)==set(actual)
for row in entries:
 country,q,prompt=actual[row['id']]
 assert row['country']==country and country!='GB'
 assert row['prompt']==prompt and row['fingerprint']==q.get('fingerprint')
 assert row['sourceQuestionSHA256']==hashlib.sha256(json.dumps(q,sort_keys=True,ensure_ascii=False,separators=(',',':')).encode()).hexdigest()
 assert row['family'] in d['families'] and row['mode'] in {'static','animation','text','deferred'}
 assert row['productionReady'] is False and row['beforeAnswerMayRevealCorrectAnswer'] is False
 assert row['reviewGates'] and row['requiredFacts']
for path,sha in d['sourceSHA256'].items():assert hashlib.sha256((R/path).read_bytes()).hexdigest()==sha,path
# Compare canonical bank hashes captured before the preceding localization work.
for path,sha in read(R/'content-authoring/localization/translation-plan.json')['canonicalSHA256'].items():assert hashlib.sha256((R/path).read_bytes()).hexdigest()==sha,path
for scene in read(R/'content-authoring/visuals/storyboards.json')['scenes']:
 country,q,prompt=actual[scene['questionID']]
 assert scene['country']==country and scene['sourcePrompt']==prompt and scene['fingerprint']==q.get('fingerprint')
 assert scene['productionReady'] is False
report={'questions':1742,'countries':['DE','BY','KZ','PL','RU','UZ'],'excludedCountry':'GB','modes':dict(collections.Counter(q['mode'] for q in entries)),'sourceIntegrity':'passed','questionIdentityAndCoverage':'passed','storyboardBindings':6,'semanticArtAcceptance':'pending; structural validation does not approve the illustrations'}
(R/'content-authoring/visuals/validation.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(report,ensure_ascii=False,indent=2))
