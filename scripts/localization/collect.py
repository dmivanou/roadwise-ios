"""Collect exact source strings. Does not mutate legal content or answer keys."""
import argparse,json,re
from pathlib import Path
parser=argparse.ArgumentParser()
parser.add_argument('--rewrite',action='store_true',help='Explicitly wrap literal UI strings in rwText.')
args=parser.parse_args()
root=Path(__file__).resolve().parents[2]
ui=set();templates=set()
def decoded(s):
 try:return json.loads('"'+s+'"')
 except ValueError:return s.replace('\\n','\n').replace('\\"','"')
def string_end(s,start):
 i=start+1;parts=[];begin=i;exprs=[]
 while i<len(s):
  if s[i]=='"':parts.append(s[begin:i]);return i+1,parts,exprs
  if s[i]=='\\':
   if s[i:i+2]=='\\(':
    parts.append(s[begin:i]);j=i+2;depth=1
    while j<len(s) and depth:
     if s[j]=='"':j=string_end(s,j)[0];continue
     if s[j]=='(':depth+=1
     if s[j]==')':depth-=1
     j+=1
    exprs.append(s[i+2:j-1]);i=j;begin=i;continue
   i+=2;continue
  i+=1
 raise ValueError('Unclosed Swift string')
def walk(s,patch=False):
 i=0;out=[]
 while i<len(s):
  if s[i:i+2]=='//':
   end=s.find('\n',i);end=len(s) if end<0 else end;out.append(s[i:end]);i=end;continue
  if s[i:i+2]=='/*':
   end=s.find('*/',i)+2;out.append(s[i:end]);i=end;continue
  if s[i]!='"':out.append(s[i]);i+=1;continue
  end,parts,exprs=string_end(s,i)
  text=''.join(decoded(p)+(f'⟦{n}⟧' if n<len(exprs) else '') for n,p in enumerate(parts))
  if re.search('[А-Яа-яЁё]',text):
   (templates if exprs else ui).add(text)
  literal='"'+''.join(part+('\\('+walk(exprs[n],patch)+')' if n<len(exprs) else '') for n,part in enumerate(parts))+'"'
  wrapped=s[:i].rstrip().endswith(('rwText(','L('))
  if patch and re.search('[А-Яа-яЁё]',text) and not wrapped:literal='rwText('+literal+')'
  out.append(literal);i=end
 return ''.join(out)
for p in (root/'native/Roadwise/Sources').glob('*.swift'):
 data=p.read_text();updated=walk(data,patch=args.rewrite and p.name!='Onboarding.swift')
 if args.rewrite:p.write_text(updated)
# Runtime server errors and model-generated provider notes are also visible UI.
for core in (root/'native/Roadwise/Core').glob('*.swift'):walk(core.read_text(),patch=False)
for file in (root/'cloudflare').glob('*.mjs'):
 for value in re.findall(r"'([^'\n]*[А-Яа-яЁё][^'\n]*)'",file.read_text()):ui.add(value)
ui.add('Face ID открывает Roadwise и защищает вход в твой аккаунт.')
ui.update(['Показать исходный текст','Машинный перевод · не проверен редактором','Перевод вопросов','Язык приложения','Правила выбранной страны'])
ui={s for s in ui if not s.startswith('(?') and s not in {'Русский','Беларуская','Қазақша'}}
strings=set(ui)
for snapshot in json.loads((root/'src/content/source-snapshots.json').read_text()):
 for key in ['title','coverage']:strings.add(snapshot[key])
for d in json.loads((root/'src/content/authored/authored-countries.json').read_text()):
 strings.add(d['name']);bank=json.loads((root/'src/content/authored'/f"{d['filename']}.json").read_text())
 for q in bank['questions']:
  strings.add(q['original']['prompt']);strings.update(o['label'] for o in q['original']['options']);strings.add(q['explanation'])
 for l in bank['lessons']:
  strings.update([l['title'],l['subtitle']]);strings.update(l['theory'])
 strings.update(bank.get('coverageNotes',[]))
germany=json.loads((root/'src/content/germany-module.json').read_text())
for lesson in germany['lessons']:
 strings.update([lesson['title'],lesson['subtitle'],lesson['termRu']]);strings.update(lesson['theory'])
 for q in lesson['exercises']:
  strings.update([q['title'],q['prompt'],q['explanation']]);strings.update(o['label'] for o in q['options'])
polish=json.loads((root/'src/content/question-banks/poland-b.ru.json').read_text())
for q in polish['questions'].values():strings.add(q['prompt']);strings.update(o['label'] for o in q['options'])
strings={s for s in strings if s and re.search('[А-Яа-яЁё]',s)}
dest=root/'content-authoring/localization';dest.mkdir(parents=True,exist_ok=True)
(dest/'source-ui.json').write_text(json.dumps({'strings':sorted(ui),'templates':sorted(templates)},ensure_ascii=False,indent=2)+'\n')
(dest/'source-content.json').write_text(json.dumps({'strings':sorted(strings-ui),'templates':[]},ensure_ascii=False,indent=2)+'\n')
(dest/'source-all.json').write_text(json.dumps({'strings':sorted(strings),'templates':sorted(templates)},ensure_ascii=False,indent=2)+'\n')
print(len(ui),'UI strings;',len(templates),'UI formats;',len(strings),'total distinct strings')
