#!/usr/bin/env python3
"""Validate complete draft translation dictionaries and reproduce bundled packages.
Translation never changes bank IDs, answer keys, provenance or originals.
"""
import argparse, collections, hashlib, json, re
from pathlib import Path
ROOT = Path(__file__).resolve().parents[2]
WORK = ROOT / 'content-authoring/localization'
PAIRS = [('de','pl'), ('kk','uz'), ('en','be')]
def read(path): return json.loads(path.read_text())
def numbers(text):
    # Ignore typography/decimal separator changes, preserve every numeric value.
    return collections.Counter(x.replace(',', '.') for x in re.findall(r'\d+(?:[.,]\d+)?', text))
def main():
    parser=argparse.ArgumentParser()
    parser.add_argument('--progress',action='store_true')
    args=parser.parse_args()
    required=set(read(WORK/'source-bulk.json')['strings'])
    all_strings=set(read(WORK/'source-all.json')['strings'])
    report={'requiredBulkStrings':len(required),'languages':{},'issues':[]}
    for relative,expected in read(WORK/'translation-plan.json').get('canonicalSHA256',{}).items():
        actual=hashlib.sha256((ROOT/relative).read_bytes()).hexdigest()
        if actual!=expected: report['issues'].append(f'Canonical bank changed: {relative}')
    packages={}
    for pair in PAIRS:
        path=WORK/f'bulk-{pair[0]}-{pair[1]}.jsonl'
        rows={}
        fragments=[path]+sorted(path.parent.glob(path.stem+'-*.jsonl'))
        for fragment in fragments:
            if not fragment.exists(): continue
            for index,line in enumerate(fragment.read_text().splitlines(),1):
                try: row=json.loads(line)
                except json.JSONDecodeError:
                    report['issues'].append(f'{fragment.name}:{index}: invalid JSON'); continue
                source=row.get('source')
                if not isinstance(source,str) or source not in required:
                    report['issues'].append(f'{fragment.name}:{index}: unexpected source'); continue
                if source in rows: report['issues'].append(f'{fragment.name}:{index}: duplicate source')
                rows[source]=row
        for language in pair:
            ui=read(WORK/f'ui-{language}.json')
            strings=dict(ui['strings'])
            strings.update(read(WORK/'supplemental-ui.json').get(language,{}))
            for source,target in strings.items():
                if not isinstance(target,str) or not target.strip():
                    report['issues'].append(f'{language}: empty UI translation: {source}')
                elif numbers(source)!=numbers(target):
                    report['issues'].append(f'{language}: UI numbers changed: {source} => {target}')
            valid=0
            for source,row in rows.items():
                target=row.get(language)
                if not isinstance(target,str) or not target.strip():
                    report['issues'].append(f'{language}: empty translation: {source}'); continue
                if numbers(source)!=numbers(target):
                    report['issues'].append(f'{language}: numbers changed: {source} => {target}')
                strings[source]=target; valid+=1
            for template in ui['templates']:
                if numbers(template['source']) != numbers(template['target']):
                    report['issues'].append(f'{language}: template numbers changed: {template["source"]}')
                if collections.Counter(re.findall(r'⟦\d+⟧',template['source'])) != collections.Counter(re.findall(r'⟦\d+⟧',template['target'])):
                    report['issues'].append(f'{language}: template tokens differ: {template["source"]}')
            missing=sorted(all_strings-set(strings))
            report['languages'][language]={'translatedBulk':valid,'missingBulk':len(required-set(rows)), 'missingTotal':len(missing),'totalStrings':len(strings)}
            packages[language]={'language':language,'reviewStatus':'ai-translated-not-expert-reviewed','sourceSHA256':hashlib.sha256((WORK/'source-all.json').read_bytes()).hexdigest(),'strings':strings,'templates':ui['templates'],'officialPolishAttribution':{'publisher':'Ministerstwo Infrastruktury, Republic of Poland','source':'https://www.gov.pl/web/infrastruktura/jak-uzyskac-prawo-jazdy','translationAuthor':'Roadwise, AI assistance, unofficial and not editor-reviewed','notice':'NOTICE.md','scope':'Only entries derived from the extracted Polish official question text; unrelated authored course and UI entries are separate.'}}
    # Validate every translated option set against the unchanged canonical bank.
    banks=list((ROOT/'src/content/authored').glob('*-b*.json'))
    official=ROOT/'src/content/question-banks/poland-b.json'
    polish=ROOT/'src/content/question-banks/poland-b.ru.json'
    polish_rows=read(polish).get('questions',{}) if polish.exists() else {}
    if official.exists(): banks.append(official)
    for bank_path in banks:
        bank=read(bank_path)
        for question in bank.get('questions',[]):
            base=question.get('original',{})
            options=base.get('options',[])
            if bank_path==official:
                row=polish_rows.get(question.get('sourceId',''),{}) if isinstance(polish_rows,dict) else {}
                options=row.get('options',options)
            for language,package in packages.items():
                labels=[package['strings'].get(o['label'],o['label']).casefold().strip() for o in options]
                if len(set(labels))!=len(labels):
                    report['issues'].append(f'{language}: duplicate options: {question["id"]}')
    report_path=WORK/'validation.json'
    report_path.write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
    print(json.dumps(report['languages'],ensure_ascii=False,indent=2))
    print(f'{len(report["issues"])} issues; details in {report_path}')
    if args.progress: return
    if report['issues'] or any(v['missingBulk'] or v['missingTotal'] for v in report['languages'].values()):
        raise SystemExit('Incomplete or invalid translations: no release packages written.')
    destination=ROOT/'src/content/localization'; destination.mkdir(exist_ok=True)
    for language,package in packages.items():
        (destination/f'locale-{language}.json').write_text(json.dumps(package,ensure_ascii=False,indent=2)+'\n')
    print('Six complete packages assembled. Run native/Roadwise/sync-content.py and regenerate project.')
if __name__=='__main__': main()
