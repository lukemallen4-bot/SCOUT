import { PGlite } from '@electric-sql/pglite';
import fs from 'fs';
const db = new PGlite();
// --- minimal Supabase stand-ins: auth schema, roles, realtime publication
await db.exec(`
create role anon nologin; create role authenticated nologin;
create schema auth;
create table auth.users(id uuid primary key, email text);
create function auth.uid() returns uuid language sql stable as $$ select nullif(current_setting('request.jwt.claim.sub', true),'')::uuid $$;
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims', true),''),'{}')::jsonb $$;
grant usage on schema auth to anon, authenticated; grant execute on all functions in schema auth to anon, authenticated;
grant usage on schema public to anon, authenticated;
create publication supabase_realtime;
`);
await db.exec(fs.readFileSync(new URL('../supabase/schema.sql', import.meta.url),'utf8'));
const U={jane:'11111111-1111-1111-1111-111111111111',bob:'22222222-2222-2222-2222-222222222222',lee:'33333333-3333-3333-3333-333333333333',eve:'44444444-4444-4444-4444-444444444444',mike:'55555555-5555-5555-5555-555555555555',gina:'66666666-6666-6666-6666-666666666666'};
const mail={jane:'jane@acmefoods.com',bob:'bob@acmefoods.com',lee:'lee@acmefoods.com',eve:'eve@rivalco.com',mike:'mike@sparkyelectric.com',gina:'gina@gmail.com'};
for(const k in U) await db.query('insert into auth.users values($1,$2)',[U[k],mail[k]]);
await db.exec(`insert into companies(name,email_domain) values ('Acme Foods','acmefoods.com'),('RivalCo','rivalco.com')`);
let pass=0,fail=0;
const ok=(c,m)=>{c?pass++:fail++;console.log((c?'PASS ':'FAIL ')+m)};
async function as(who, sql, params=[]){
  await db.exec('reset role');
  await db.query(`select set_config('request.jwt.claim.sub',$1,false), set_config('request.jwt.claims',$2,false)`,[who?U[who]:'', who?JSON.stringify({sub:U[who],email:mail[who]}):'']);
  await db.exec(who?'set role authenticated':'set role anon');
  try{ return await db.query(sql,params) } finally { await db.exec('reset role') }
}
const tryq=async(...a)=>{try{return {r:await as(...a)}}catch(e){return {e:e.message}}};

// auto-join by domain
for(const w of ['jane','bob','lee','eve','mike','gina']) await as(w,'select join_my_company() n');
let r=await db.query('select email,role from members order by email');
ok(r.rows.length==4,'domain auto-join: 4 members (jane,bob,lee @acme; eve @rival); mike and gina not joined -> '+r.rows.map(x=>x.email).join(','));
await db.exec(`update members set role='admin' where email='jane@acmefoods.com'; update members set role='lead' where email='lee@acmefoods.com'`);
// public domain blocked
let e=(await db.query(`select 1`)) && await (async()=>{try{await db.exec(`insert into companies(name,email_domain) values('Bad','gmail.com')`);return 'inserted'}catch(x){return 'blocked'}})();
ok(e=='blocked','public email domains (gmail.com) cannot be a company domain');

const acme=(await db.query(`select id from companies where name='Acme Foods'`)).rows[0].id;
const rival=(await db.query(`select id from companies where name='RivalCo'`)).rows[0].id;
// cases
ok(!(await tryq('bob','insert into cases(company_id,id,data) values($1,$2,$3)',[acme,'c1',{equip:'CV-104'}])).e,'tech bob creates a case in his company');
ok(!!(await tryq('bob','insert into cases(company_id,id,data) values($1,$2,$3)',[rival,'x1',{equip:'spy'}])).e,'bob cannot create a case in RivalCo');
ok(!!(await tryq('bob','insert into cases(company_id,id,author_id,data) values($1,$2,$3,$4)',[acme,'c9',U.jane,{}])).e,'bob cannot create a case pretending to be jane');
await as('eve','insert into cases(company_id,id,data) values($1,$2,$3)',[rival,'r1',{equip:'Rival secret'}]);
r=await as('bob','select id from cases'); ok(r.rows.length==1&&r.rows[0].id=='c1','bob sees only Acme cases ('+r.rows.map(x=>x.id)+')');
r=await as('eve','select id from cases'); ok(r.rows.length==1&&r.rows[0].id=='r1','eve sees only RivalCo cases');
r=await as('mike','select id from cases'); ok(r.rows.length==0,'outsider mike (not invited) sees nothing');
r=await tryq(null,'select id from cases'); ok(!!r.e||r.r.rows.length==0,'signed-out visitor sees nothing');
r=await as('lee','select id from cases'); ok(r.rows.length==1,'lead lee sees Acme case');
// edits
await as('jane','insert into cases(company_id,id,data) values($1,$2,$3)',[acme,'c2',{equip:'Jane case'}]);
r=await as('bob',`update cases set data='{"equip":"hacked"}' where id='c2' returning id`); ok(r.rows.length==0,'tech bob cannot edit jane\'s case');
r=await as('bob',`delete from cases where id='c2' returning id`); ok(r.rows.length==0,'tech bob cannot delete jane\'s case');
r=await as('bob',`update cases set data='{"equip":"CV-104 fixed"}' where id='c1' returning id`); ok(r.rows.length==1,'bob edits his own case');
r=await as('lee',`update cases set data='{"equip":"lead edit"}' where id='c1' returning author_id`); ok(r.rows.length==1&&r.rows[0].author_id==U.bob,'lead lee edits bob\'s case; author stays bob');
r=await as('bob',`update cases set author_id=$1 where id='c1' returning author_id`,[U.lee]); ok(r.rows[0]?.author_id==U.bob,'author_id cannot be changed on update');
r=await as('eve',`update cases set data='{}' where id='c1' returning id`); ok(r.rows.length==0,'eve (RivalCo) cannot touch Acme cases');
r=await tryq('bob',`update cases set company_id=$1 where id='c1' returning id`,[rival]); ok(!!r.e||r.r.rows.length==0,'bob cannot move a case to RivalCo');
// members & invites
r=await tryq('bob',`update members set role='admin' where user_id=$1 returning role`,[U.bob]); ok(!!r.e||r.r.rows.length==0,'tech bob cannot promote himself');
r=await tryq('bob',`insert into invites(company_id,email) values($1,'friend@x.com')`,[acme]); ok(!!r.e,'tech bob cannot create invites');
r=await tryq('jane',`insert into invites(company_id,email,role) values($1,'mike@sparkyelectric.com','tech')`,[acme]); ok(!r.e,'admin jane invites contractor mike');
await as('mike','select join_my_company()');
r=await as('mike','select id from cases order by id'); ok(r.rows.length==2,'invited mike now sees Acme cases ('+r.rows.map(x=>x.id)+')');
r=await db.query(`select count(*)::int n from invites`); ok(r.rows[0].n==0,'used invite is removed');
r=await as('eve','select email from members'); ok(r.rows.every(x=>x.email.endsWith('rivalco.com')),'eve sees only RivalCo coworkers');
r=await as('bob','select name from companies'); ok(r.rows.length==1&&r.rows[0].name=='Acme Foods','bob sees only his company record');
r=await tryq('bob','select join_my_company()'); ok(!r.e,'join_my_company is safe to call again');
r=await db.query('select count(*)::int n from members'); ok(r.rows[0].n==5,'no duplicate memberships ('+r.rows[0].n+')');
// invite-only company
await db.exec(`update companies set auto_join=false where name='RivalCo'`);
await db.query('insert into auth.users values($1,$2)',['77777777-7777-7777-7777-777777777777','new@rivalco.com']);
U.newr='77777777-7777-7777-7777-777777777777';mail.newr='new@rivalco.com';
await as('newr','select join_my_company()'); r=await as('newr','select id from cases'); ok(r.rows.length==0,'invite-only company: new domain user does not auto-join');
console.log(`\n${pass} passed, ${fail} failed`);
