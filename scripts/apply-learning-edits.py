#!/usr/bin/env python3
"""Apply reviewed wrong-option edits with identity guards and a reproducible audit trail.
No correct keys, conditions, explanations or official catalogue content are changed.
"""
import argparse,copy,hashlib,json,re,collections
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
WORK=ROOT/'content-authoring/pedagogy'
def read(p):return json.loads(p.read_text())
def payload(d):return (json.dumps(d,ensure_ascii=False,indent=2)+'\n').encode()
def digest(d):return hashlib.sha256(json.dumps(d,ensure_ascii=False,sort_keys=True,separators=(',',':')).encode()).hexdigest()
def main():
    parser=argparse.ArgumentParser();parser.add_argument('--check',action='store_true');a=parser.parse_args()
    descriptors={c['country']:c for c in read(ROOT/'src/content/authored/authored-countries.json')}
    edits=[e for p in sorted(WORK.glob('legacy-option-edits-*.json')) for e in read(p)['edits']]
    assert edits,'No editorial edits'
    groups=collections.defaultdict(list)
    for e in edits:groups[(e['country'],e['questionID'])].append(e)
    ledgerPath=WORK/'legacy-edit-ledger.json';oldLedger=read(ledgerPath) if ledgerPath.exists() else {'questions':[]}
    prior={r['questionID']:r for r in oldLedger['questions']}
    banks={country:read(ROOT/'src/content/authored'/(descriptors[country]['filename']+'.json')) for country,_ in groups}
    changedFP={};rows=[];writes={};translations=read(ROOT/'content-authoring/localization/supplemental-ui.json')
    for (country,qid),es in groups.items():
        q=next(q for q in banks[country]['questions'] if q['id']==qid);before=copy.deepcopy(q);originalFP=q['fingerprint']
        expected={e['fingerprint'] for e in es};assert len(expected)==1,qid
        already=qid in prior and originalFP==prior[qid]['newFingerprint'] and digest(q)==prior[qid]['sourceQuestionSHA256After']
        assert originalFP in expected or already,('Source revision changed',qid)
        if qid in prior and not already:assert digest(q)==prior[qid]['sourceQuestionSHA256Before'],('Original source payload changed without a new fingerprint',qid)
        for e in es:
            assert e['sourceURL'].startswith('https://') and e['rulePoints'],qid
            assert e['optionID'] not in q['correct'],('Would modify the key',qid)
            option=next(o for o in q['original']['options'] if o['id']==e['optionID'])
            assert option['label']==(e['newLabel'] if already else e['oldLabel']),('Label changed',qid)
            assert set(e['translations'])=={'de','pl','en','kk','uz','be'},qid
            option['label']=e['newLabel']
            for lang,target in e['translations'].items():
                assert target.strip(),(qid,lang)
                n=lambda s:collections.Counter(x.replace(',','.') for x in re.findall(r'\d+(?:[.,]\d+)?',s))
                assert n(target)==n(e['newLabel']),(qid,lang)
                translations.setdefault(lang,{})[e['newLabel']]=target
        assert len({o['label'].casefold().strip() for o in q['original']['options']})==len(q['original']['options']),qid
        if not already:
            q['fingerprint']=digest({k:v for k,v in q.items() if k not in ['fingerprint','sourceRow']})
        changedFP[qid]=q['fingerprint']
        rows.append({'country':country,'questionID':qid,'oldFingerprint':prior[qid]['oldFingerprint'] if already else originalFP,'newFingerprint':q['fingerprint'],'sourceQuestionSHA256Before':prior[qid]['sourceQuestionSHA256Before'] if already else digest(before),'sourceQuestionSHA256After':digest(q),'editedOptionIDs':[e['optionID'] for e in es],'correct':q['correct'],'policy':'Wrong-option wording only. Correct key, prompt, explanation and rule references retained.'})
    for country,bank in banks.items():
        # This revision is distinct from source retrieval; source dates do not become expert checks.
        if not bank['version'].endswith('-pedagogy-v2'):bank['version']+='-pedagogy-v2'
        p=ROOT/'src/content/authored'/(descriptors[country]['filename']+'.json');writes[p]=payload(bank)
        if country!='BY':
            path=ROOT/'content-authoring/countries'/country/'app.json'
            source=read(path);mapping={q['id']:q for q in bank['questions']};source['questions']=[mapping[q['id']] for q in source['questions']];source['version']=bank['version'];writes[path]=payload(source)
    for source in WORK.glob('??.json'):
        course=read(source)
        for c in course.get('cases',[]):
            if c['baseQuestionID'] in changedFP:c['baseFingerprint']=changedFP[c['baseQuestionID']]
        writes[source]=payload(course)
    # These edits retain the road conditions and correct action. Refresh bound
    # visual identities only under that exact invariant, never for a new scene.
    rowMap={r['questionID']:r for r in rows}
    questionMap={q['id']:q for b in banks.values() for q in b['questions']}
    storyboardPath=ROOT/'content-authoring/visuals/storyboards.json';storyboards=read(storyboardPath)
    for scene in storyboards['scenes']:
        qid=scene['questionID']
        if qid in rowMap:
            row=rowMap[qid];q=questionMap[qid]
            assert scene['fingerprint'] in [row['oldFingerprint'],row['newFingerprint']] and scene['sourcePrompt']==q['original']['prompt'],qid
            scene['fingerprint']=q['fingerprint']
    writes[storyboardPath]=payload(storyboards)
    scenesPath=ROOT/'src/content/visuals/question-scenes.json';scenes=read(scenesPath)
    for scene in scenes['scenes']:
        old=scene['question'];qid=old['id']
        if qid in rowMap:
            row=rowMap[qid];q=questionMap[qid]
            assert old['fingerprint'] in [row['oldFingerprint'],row['newFingerprint']],qid
            assert old['original']['prompt']==q['original']['prompt'] and old['correct']==q['correct'],qid
            scene['question']=q
    writes[scenesPath]=payload(scenes)
    hazardPath=ROOT/'src/content/visuals/hazard-scenes.json';hazards=read(hazardPath)
    for scene in hazards:
        qid=scene['questionID']
        if qid in rowMap:
            row=rowMap[qid]
            assert scene['fingerprint'] in [row['oldFingerprint'],row['newFingerprint']],qid
            scene['fingerprint']=questionMap[qid]['fingerprint']
    writes[hazardPath]=payload(hazards)
    writes[ROOT/'content-authoring/localization/supplemental-ui.json']=payload(translations)
    planPath=ROOT/'content-authoring/localization/translation-plan.json';plan=read(planPath)
    for path,data in list(writes.items()):
        relative=str(path.relative_to(ROOT))
        if relative in plan.get('canonicalSHA256',{}):plan['canonicalSHA256'][relative]=hashlib.sha256(data).hexdigest()
    writes[planPath]=payload(plan)
    ledger={'date':'2026-10-09','scope':'Editorial source-grounded draft; not independent instructor/medical approval.','optionEdits':len(edits),'questions':sorted(rows,key=lambda r:r['questionID'])}
    writes[ledgerPath]=payload(ledger)
    if a.check:
        for p,data in writes.items():assert p.read_bytes()==data,f'Editorial output differs: {p}'
    else:
        for p,data in writes.items():p.write_bytes(data)
    print(f"{'Verified' if a.check else 'Applied'} {len(edits)} wrong-option edits in {len(rows)} questions; keys and conditions retained.")
if __name__=='__main__':main()
