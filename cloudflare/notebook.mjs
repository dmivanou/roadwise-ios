import {ApiError,readBody} from './auth.mjs';
const countries=new Set(['DE','BY','KZ','PL','GB','RU','UZ']);
const skills=new Set(['Подготовка к поездке','Наблюдение и зеркала','Повороты и перекрёстки','Перестроение','Парковка','Движение задним ходом']);
const uuid=s=>typeof s==='string'&&/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(s);
const string=(s,n)=>typeof s==='string'&&[...s].length<=n;
const date=n=>Number.isFinite(n)&&Math.abs(n)<1e11;
const duration=n=>Number.isInteger(n)&&n>=5&&n<=240;
export function validNotebook(v){
 if(!v||typeof v!=='object'||Array.isArray(v)||Object.keys(v).some(k=>!['notes','skills','favorites','appointments'].includes(k)))return false;
 const items=(a,max,check)=>Array.isArray(a)&&a.length<=max&&new Set(a.map(x=>x?.id)).size===a.length&&a.every(x=>x&&uuid(x.id)&&check(x));
 return items(v.notes,1000,x=>date(x.date)&&duration(x.minutes)&&string(x.text,4000)&&string(x.question,1000)&&typeof x.answered==='boolean')&&
 items(v.appointments,500,x=>date(x.date)&&duration(x.minutes)&&string(x.location,300)&&string(x.focus,1000)&&typeof x.completed==='boolean')&&
 v.skills&&typeof v.skills==='object'&&!Array.isArray(v.skills)&&Object.entries(v.skills).every(([k,n])=>skills.has(k)&&Number.isInteger(n)&&n>=0&&n<=2)&&
 Array.isArray(v.favorites)&&v.favorites.length<=500&&new Set(v.favorites).size===v.favorites.length&&v.favorites.every(x=>string(x,120));
}
export async function notebookRequest(request,db,auth){
 const session=await auth.sessionFor(request);await auth.limit('notebook:'+session.user_id,60);
 const country=new URL(request.url).searchParams.get('country');
 if(!countries.has(country))throw new ApiError(400,'invalid_country','Страна не поддерживается.');
 if(request.method==='GET'){
  const row=await db.prepare('SELECT revision,payload FROM notebooks WHERE user_id=? AND country=?').bind(session.user_id,country).first();
  return {data:{revision:row?.revision??0,notebook:row?JSON.parse(row.payload):null}};
 }
 if(request.method!=='POST')throw new ApiError(405,'method_not_allowed','Метод не поддерживается.');
 const body=await readBody(request,900000);
 if(!Number.isSafeInteger(body.revision)||body.revision<0||!validNotebook(body.notebook))throw new ApiError(400,'invalid_notebook','Проверьте записи автошколы.');
 const payload=JSON.stringify(body.notebook);
 const row=body.revision===0?
 await db.prepare('INSERT INTO notebooks(user_id,country,revision,payload) VALUES(?,?,1,?) ON CONFLICT(user_id,country) DO NOTHING RETURNING revision').bind(session.user_id,country,payload).first():
 await db.prepare('UPDATE notebooks SET payload=?,revision=revision+1 WHERE user_id=? AND country=? AND revision=? RETURNING revision').bind(payload,session.user_id,country,body.revision).first();
 if(!row)throw new ApiError(409,'notebook_conflict','В облаке есть другая версия. Сначала сравните записи.');
 return {data:{revision:row.revision,notebook:body.notebook}};
}
