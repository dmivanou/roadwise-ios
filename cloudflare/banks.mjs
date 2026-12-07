import { ApiError, readBody } from './auth.mjs';
import de from '../src/content/authored/germany-b-authored.json' with { type:'json' };
import by from '../src/content/authored/belarus-b.json' with { type:'json' };
import kz from '../src/content/authored/kazakhstan-b-authored.json' with { type:'json' };
import pl from '../src/content/authored/poland-b-authored.json' with { type:'json' };
import gb from '../src/content/authored/britain-b-authored.json' with { type:'json' };
import ru from '../src/content/authored/russia-b-authored.json' with { type:'json' };
import uz from '../src/content/authored/uzbekistan-b-authored.json' with { type:'json' };
import official from '../src/content/question-banks/poland-b.json' with { type:'json' };
import holds from '../src/content/question-banks/holds.json' with { type:'json' };
const banks=[de,by,kz,pl,gb,ru,uz];
const catalog=new Map([...banks.flatMap(b=>b.questions),...official.questions.filter(q=>!q.media&&!holds[q.id])].map(q=>[q.id,q]));
const lessons=new Map(banks.flatMap(b=>b.lessons).map(l=>[l.id,l.questionIDs]));
const fail=()=>new ApiError(400,'invalid_bank_progress','Не удалось прочитать историю тренировок.');
export function normalizeAttempt(value,now=Date.now()) {
 if(!value||typeof value!=='object'||!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value.id)||typeof value.original!=='boolean'||!Number.isFinite(value.completedAt)||value.completedAt<1780000000000||value.completedAt>now+300000||!Array.isArray(value.answers)||!value.answers.length||value.answers.length>2000||new Set(value.answers.map(a=>a?.questionID)).size!==value.answers.length)throw fail();
 if(value.mode!=null&&!['exam','interactive','review'].includes(value.mode))throw fail();
 if(value.totalQuestions!=null&&(!Number.isInteger(value.totalQuestions)||value.totalQuestions!==value.answers.length))throw fail();
 if(value.duration!=null&&(!Number.isFinite(value.duration)||value.duration<0||value.duration>86400))throw fail();
 const answers=value.answers.map(a=>{
  const q=catalog.get(a?.questionID);
  if(!q||typeof a.fingerprint!=='string'||!/^[a-f0-9]{64}$/i.test(a.fingerprint)||typeof a.selected!=='string'||a.selected.length>80||typeof a.correct!=='boolean')throw fail();
  const unanswered=value.mode==='exam'&&a.selected==='__unanswered';
  if(a.fingerprint===q.fingerprint&&((!unanswered&&!q.original.options.some(o=>o.id===a.selected))||a.correct!==(q.correct.length===1&&q.correct[0]===a.selected)))throw fail();
  return {questionID:a.questionID,fingerprint:a.fingerprint,selected:a.selected,correct:a.correct};
 });
 if(value.lessonID!=null){const ids=lessons.get(value.lessonID);if(!ids||ids.length!==answers.length||!ids.every(id=>answers.some(a=>a.questionID===id)))throw fail();}
 return {id:value.id,completedAt:value.completedAt,original:value.original,answers,...(value.lessonID!=null?{lessonID:value.lessonID}:{}),...(value.mode!=null?{mode:value.mode}:{}),...(value.totalQuestions!=null?{totalQuestions:value.totalQuestions}:{}),...(value.duration!=null?{duration:value.duration}:{})};
}
export async function bankRequest(request,db,auth){
 const s=await auth.sessionFor(request);await auth.limit('banks:'+s.user_id,120);
 if(request.method==='POST'){
  const {results}=await readBody(request,262144);
  if(!Array.isArray(results)||results.length!==1)throw fail();
  const result=normalizeAttempt(results[0]),payload=JSON.stringify(result);
  // Immutable client UUID; guard, insert and conflict observation in one transaction.
  const sql=db.prepare('INSERT INTO bank_attempts SELECT ?,?,? WHERE (SELECT count(*) FROM bank_attempts WHERE user_id=?)<1000 ON CONFLICT(user_id,event_id) DO NOTHING').bind(s.user_id,result.id,payload,s.user_id);
  const batch=await db.batch([sql,db.prepare('SELECT payload FROM bank_attempts WHERE user_id=? AND event_id=?').bind(s.user_id,result.id)]);
  const stored=batch[1].results[0];if(!stored)throw new ApiError(409,'history_limit','Достигнут лимит облачной истории.');
  if(stored.payload!==payload)throw new ApiError(409,'history_conflict','Результаты с одинаковым идентификатором различаются. Данные сохранены отдельно.');
  return {data:{results:[JSON.parse(stored.payload)],next:null}};
 }else if(request.method!=='GET')throw new ApiError(405,'method_not_allowed','Метод не поддерживается.');
 const after=new URL(request.url).searchParams.get('after')??'';
 if(after&&!/^[0-9a-f-]{36}$/i.test(after))throw fail();
 const rows=await db.prepare('SELECT event_id,payload FROM bank_attempts WHERE user_id=? AND event_id>? ORDER BY event_id LIMIT 101').bind(s.user_id,after).all();
 const page=rows.results.slice(0,100);
 return {data:{results:page.map(r=>JSON.parse(r.payload)),next:rows.results.length>100?page.at(-1).event_id:null}};
}
