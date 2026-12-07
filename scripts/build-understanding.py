#!/usr/bin/env python3
"""Validate source-bound author learning cases and export them, without touching exam banks."""
import argparse,collections,hashlib,json,random,re
from pathlib import Path
ROOT=Path(__file__).resolve().parents[1]
LANGUAGES=['de','pl','en','kk','uz','be']
def read(p): return json.loads(p.read_text())
def numbers(s): return collections.Counter(x.replace(',','.') for x in re.findall(r'\d+(?:[.,]\d+)?',s))
def text_fields(c):
    return [c['prompt'],c['explanation'],c['reasonPrompt']]+[x['label'] for x in c['options']]+[x['label'] for x in c['reasonOptions']]
def validate(course,bank):
    country=course['country'];qs={q['id']:q for q in bank['questions']};groups=collections.defaultdict(list);ids=set()
    assert course['reviewStatus']=='draft-not-expert-reviewed'
    assert course['version'] and course['cases']
    for c in course['cases']:
        assert c['id'].startswith(country.lower()+'-understanding-') and c['id'] not in ids,c['id'];ids.add(c['id'])
        assert c['conceptID'].startswith(country.lower()+'-'),c['id'];groups[c['conceptID']].append(c)
        assert c['baseQuestionID'] in qs and c['baseFingerprint']==qs[c['baseQuestionID']]['fingerprint'],c['id']
        assert c['sourceURL'].startswith('https://') and c['rulePoints'],c['id']
        assert c['role'] in ['worked','practice','transfer'],c['id']
        assert c.get('scene') is None or country!='GB' and c['scene'] in ['right','left'],c['id']
        assert len(c['correct'])==1 and c['correct'][0] in {o['id'] for o in c['options']},c['id']
        assert c['correctReason'] in {o['id'] for o in c['reasonOptions']},c['id']
        for key in ['options','reasonOptions']:
            assert len(c[key])==3 and len({o['id'] for o in c[key]})==3 and len({o['label'].strip().casefold() for o in c[key]})==3,c['id']
        assert all(isinstance(x,str) and x.strip() for x in text_fields(c)),c['id']
        for lang in LANGUAGES:
            t=c['translations'][lang]
            assert [o['id'] for o in t['options']]==[o['id'] for o in c['options']],(c['id'],lang)
            assert [o['id'] for o in t['reasonOptions']]==[o['id'] for o in c['reasonOptions']],(c['id'],lang)
            assert all(isinstance(x,str) and x.strip() for x in text_fields(t)),(c['id'],lang)
            for key in ['options','reasonOptions']:
                assert len({o['label'].strip().casefold() for o in t[key]})==3,(c['id'],lang,key)
            for source,target in zip(text_fields(c),text_fields(t)):
                assert numbers(source)==numbers(target),(c['id'],lang,'number mismatch',source,target)
    for concept,cs in groups.items():
        assert collections.Counter(c['role'] for c in cs)=={'worked':1,'practice':1,'transfer':2},concept
        assert len({c['prompt'] for c in cs})==4,concept
    concepts=course['concepts'];assert {c['id'] for c in concepts}==set(groups) and len(concepts)==len(groups)
    for c in concepts:
        assert c['title'].strip() and set(c['translations'])==set(LANGUAGES),c['id']
        assert all(c['translations'][lang].strip() for lang in LANGUAGES),c['id']
    return len(groups)
def export(course):
    # Reorder presentation by identity, retaining keys and matching every language's IDs.
    course=json.loads(json.dumps(course))
    for c in course['cases']:
        for key in ['options','reasonOptions']:
            order=[o['id'] for o in c[key]]
            random.Random(c['id']+'|'+key).shuffle(order)
            rows=[c]+list(c['translations'].values())
            for row in rows:
                options={o['id']:o for o in row[key]};row[key]=[options[i] for i in order]
    return (json.dumps(course,ensure_ascii=False,indent=2)+'\n').encode()
def main():
    p=argparse.ArgumentParser();p.add_argument('--check',action='store_true');p.add_argument('--partial',action='store_true',help='Development only; final validation requires all seven countries.');a=p.parse_args()
    destination=ROOT/'src/content/understanding';destination.mkdir(exist_ok=True)
    descriptors=read(ROOT/'src/content/authored/authored-countries.json');report=[]
    for descriptor in descriptors:
        country=descriptor['country'];source=ROOT/'content-authoring/pedagogy'/f'{country}.json'
        if a.partial and not source.exists():continue
        course=read(source);assert course['country']==country
        bank=read(ROOT/'src/content/authored'/f"{descriptor['filename']}.json")
        concepts=validate(course,bank);payload=export(course);path=destination/f'understanding-{country.lower()}.json'
        if a.check:assert path.read_bytes()==payload,f'Export differs: {country}'
        else:path.write_bytes(payload)
        report.append({'country':country,'concepts':concepts,'cases':len(course['cases']),'reviewStatus':course['reviewStatus'],'authorSourceSHA256':hashlib.sha256(source.read_bytes()).hexdigest(),'bundledSHA256':hashlib.sha256(payload).hexdigest(),'sourceIdentityCheck':True,'translationStructureAndNumbersCheck':True})
    assert a.partial or len(report)==7
    if not a.check:(ROOT/'content-authoring/pedagogy/validation.json').write_text(json.dumps({'scope':'Structural/source identity checks; not instructor, medical or linguistic approval.','partial':a.partial,'countries':report},ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(report,ensure_ascii=False,indent=2))
if __name__=='__main__':main()
