// Mainline only. Single JSON on stdout. No solver, no automatic retry or reviewer.
import fs from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {isDeepStrictEqual as same} from 'node:util';

const FC='33aafb739e88c8ba1686529896267538c67424f108d3dcc035b0bd950a0edb19';
const STRIP='4be7e7fd6cc87fbc96171b19a6a04887e599408312cd2be44ac3859bc7d26554';
const ENTRY='b43b0044a26af53aaa2d5c455c1b2220161dfe6055f357b1334cf5862ca313e5';
const CHECK='04fa5638e86b15d99aca715b1e72a2528db0b704dcc57dfc17f55bd7ab69a3d6';
const EXTRA='661a488cb3e6278ce523e2a45c2071597aa071205a00388fb9883b10b0c2a54c';
const STRIP_INPUTS='48eeb2aa1e6132a5eb181e9afafe5bcf77fea4df070c7e3a7637e6c6dda3866a';
const bin=import.meta.dirname, args=process.argv.slice(2);
const detail=args.at(-1)==='--detail';
if(detail)args.pop();
const [mode,project,tag,policy,receipt,expected,release]=args;
const digest=x=>typeof x==='string'&&/^[a-f0-9]{64}$/i.test(x);
const clip=(s,n=160)=>String(s).replace(/[\x00-\x1f\x7f]/g,' ').slice(0,n);
let root,stage='arguments',source='CLI',fragment='',problem,claim,diagnostic;
const clean=s=>clip(String(s).replace(/\x1b\[[0-9;]*m/g,'')
 .replace(/(?:[A-Z]:[\\/]Users[\\/])[^\\/]+/gi,'%USERPROFILE%')
 .replace(/(token|password|secret|authorization)\s*[:=]\s*[^\s,]+/gi,'$1=[redacted]'),350);
const stop=(code,actual,want,where=source)=>{
 problem={stage,code,path:clip(where,230),actual:clip(actual),expected:clip(want)};
 throw new Error(code);
};
function eq(actual,want,key,where){
 if(!same(actual,want))stop(key,actual,want,where);
}
function mark(name){source=name;fragment=''}
function local(k,base=root){
 mark(k);
 let f=base;
 for(const part of k.split('/')){
  if(!part||/[\\:\0]|[. ]$/.test(part))stop('PATH',part,'canonical project-relative path');
  f=path.join(f,part);
  if(fs.lstatSync(f).isSymbolicLink())stop('LINK',k,'no links');
 }
 return f;
}
function hash(f){
 const fd=fs.openSync(f,'r'), h=createHash('sha256'),buf=Buffer.alloc(1024*1024);
 try{let n;while((n=fs.readSync(fd,buf))>0)h.update(buf.subarray(0,n));return h.digest('hex')}
 finally{fs.closeSync(fd)}
}
function pinned(k,pin,base=root){
 const f=local(k,base);eq(hash(f),pin.toLowerCase(),'SHA256');return f;
}
function text(k){return fs.readFileSync(local(k),'utf8').replace(/^\uFEFF/,'')}
function json(k){
 const s=text(k);
 try{return JSON.parse(s)}catch(e){
 const at=Number(e.message.match(/position (\d+)/)?.[1]||0);
 fragment=s.slice(Math.max(0,at-75),at+120);
 stop('JSON','invalid near offset '+at,'valid JSON');
 }
}
function compareRecord(k,x,keys){
 for(const [key,y] of Object.entries(keys)){
 if(!Object.hasOwn(x,key)||!same(x[key],y)){
  if(detail)fragment=text(k).split(/\r?\n/).find(l=>l.includes('"'+key+'"'))||'';
  stop(key,x[key],y,k);
 }
 }
}
function inventory(folder){
 const out=[];
 function visit(k){
  const f=local(k),s=fs.statSync(f);
  if(s.isDirectory())for(const item of fs.readdirSync(f))visit(k+'/'+item);
  else if(s.isFile())out.push(k);
  else stop('TYPE',k,'regular file');
 }
 visit(folder);return out.sort();
}
const entry='preflight.ps1',extra='verify_flipchip3d.ps1';
const pw='pwsh.exe', psargs=['-NoProfile','-NonInteractive'];
const ps=(file,...args)=>[...psargs,'-File',file,...args];
function invoke(name,target,exe,av,parse=true){
 stage=name;mark(target);
 const winps=path.join(process.env.SystemRoot,'System32/WindowsPowerShell/v1.0');
 const env={...process.env,NODE_OPTIONS:'',FC_POWERSHELL:path.join(winps,'powershell.exe'),
  PATH:[path.dirname(process.execPath),winps,process.env.PATH].join(';')};
 const child=spawnSync(exe,av,{cwd:bin,env,encoding:'utf8',timeout:120000,maxBuffer:4*1024*1024,windowsHide:true});
 const stdout=child.stdout||'',stderr=child.stderr||'';
 let result;
 if(parse)try{result=JSON.parse(stdout.replace(/^\uFEFF/,''))}catch{}
 const reason=result?.blockers?.[0]||result?.issues?.[0]||child.error?.code||
   stderr.split(/\r?\n/).find(l=>/AssertionError|Error:|Exception|failed|拒绝|失败/i.test(l))||stderr.trim()||stdout.trim();
 if(child.error||child.status!==0||stderr.trim()||(parse&&!result)){
  let diagnosticPath=target;
  fragment=clean(reason);
  // Only examine reports just created by this seal. Never accept a pass from these on error.
  if(claim){
   for(const file of ['reports/L0.json','reports/L0-official-'+tag+'.json','reports/L0-3d-'+tag+'.json']){
    if(!fs.existsSync(path.join(root,file)))continue;
    try{
     const failure=json(file);
     const why=failure.blockers?.[0]||failure.error;
     if(why){diagnosticPath=file;fragment=clean(why);break}
    }catch{/* keep the original child error */}
   }
  }
  if(claim)diagnostic={stdout,stderr,exit:child.status,signal:child.signal};
  stop('GATE','exit='+child.status+' '+(fragment||'check failed'),'exit 0, valid response, no stderr',diagnosticPath);
 }
 return result;
}
function official(r,pin){
 eq(r.status,'PASS_FOR_REVIEW','L0.status');eq(r.review_allowed,true,'L0.review_allowed');
 eq(r.evidence_ok,true,'L0.evidence_ok');eq(r.blockers,[],'L0.blockers');
 eq(r.policy_sha256,pin,'L0.policy');eq(r.script_sha256,CHECK,'L0.script');
 eq(r.run_tag,tag,'L0.tag');
 if(!Number.isSafeInteger(r.verified_files)||r.verified_files<1)stop('L0.files',r.verified_files,'positive');
}
function checkReceipt(run,ev,p,rc,strict){
 const raw=run+'execution_receipt.json';
 pinned(raw,rc);pinned(ev+'execution_receipt.json',rc);
 const r=json(raw);
 compareRecord(raw,r,{run_tag:tag,pack_id:p.project+'/'+p.pack,error:null});
 const checks={[p.engine+'_exit_code']:0,[p.engine+'_timed_out']:false,[p.engine+'_alive_after_cleanup']:false,mphserver_alive_after_cleanup:false};
 compareRecord(raw,r.processes,checks);
 if(!strict)return;
 const cases=p.expected_cases;
 eq(r.requested_cases,cases,'requested_cases');eq(r.cases.map(s=>s.case_id),cases,'case_order');
 pinned('ops/launch.ps1',r.launcher_sha256);
 eq(Object.keys(r.source_sha256).sort(),inventory('src'),'source_set',raw);
 for(const [k,v] of Object.entries(r.source_sha256))pinned(k,v);
 const ids=[],endTimes=new Map();
 for(const s of r.cases){
  const f=run+s.case_id+'/process_receipt.json';
  const c=json(f);compareRecord(f,c,{...checks,error:null});
  eq(c,s,'process_receipt_matches_total');
  if(!(s.elapsed_seconds>0))stop('duration',s.elapsed_seconds,'positive');
  for(const id of [s.matlab_pid,s.mphserver_pid]){
   if(!Number.isSafeInteger(id)||id<=0)stop('PID',id,'positive integer');
   const end=Date.parse(s.completed_utc);
   if(!Number.isFinite(end))stop('completed_utc',s.completed_utc,'valid timestamp');
   ids.push(id);endTimes.set(id,Math.max(end,endTimes.get(id)||0));
  }
 }
 // A later start proves PID reuse. Unknown or overlapping start times block dispatch.
 const result=invoke('processes',raw,pw,[...psargs,'-Command',
  '$ErrorActionPreference="Stop"; $list=@(Get-Process); if($list.Id -notcontains 4 -or $list.Id -notcontains $PID){throw "process list restricted"}; ConvertTo-Json -Compress -Depth 4 -InputObject @{matches=@($list | Where-Object { $_.Id -in '+ids.join(',')+' } | ForEach-Object { @{id=$_.Id;start=([DateTimeOffset]$_.StartTime).ToUnixTimeMilliseconds()} })}']);
 for(const x of result.matches)if(!(x.start>endTimes.get(x.id)))stop('PID_STILL_PRESENT',x.id,'exited or verified PID reuse');
}
function checkListed(man,sha,mandatory){
 stage='manifest';pinned(man,sha);
 const list=text(man).trimEnd().split(/\r?\n/),seen=new Set();
 for(const line of list){
  const m=line.match(/^([a-f0-9]{64}) [ *](.+)$/i);
  if(!m||seen.has(m[2].toLowerCase())||m[2].toLowerCase()===man.toLowerCase())stop('MANIFEST_RECORD','invalid or duplicate','unique hash and path',man);
  seen.add(m[2].toLowerCase());pinned(m[2],m[1]);
 }
 for(const name of mandatory)if(!seen.has(name.toLowerCase()))stop('NOT_LISTED',name,'listed',man);
 return list.length;
}
function runChecks(){
 if(args.length!==7||!['verify','seal','base'].includes(mode)||!path.isAbsolute(project)||
   !/^[A-Za-z0-9_-]{1,100}$/.test(tag)||!digest(policy)||!digest(receipt)||
   (mode==='seal'?expected!=='NEW'||detail:!digest(expected))||release!=='--released'){
   stop('ARGUMENTS','missing or invalid','verify|seal|base PROJECT TAG POLICY_SHA RECEIPT_SHA MANIFEST_SHA|NEW --released [--detail]');
 }
 root=fs.realpathSync.native(project);
 const pin=policy.toLowerCase(),rc=receipt.toLowerCase(),seal=mode==='seal',base=mode==='base';
 const fc=pin===FC,strip=pin===STRIP;
 stage='freeze';
 const spec='specs/thresholds.json';
 pinned(spec,pin);
 const p=json(spec);
 if(p.profile!=='generic_v1'||!Number.isInteger(p.level)||p.level<3||p.level>6||!/^[\w-]+$/.test(p.pack))
   stop('PROFILE',p.profile,'generic_v1 L3-L6');
 if(base?(strip||fc||['array16_3d','flipchip_3d_smoke'].includes(p.project)):(!strip&&!fc))
   stop('COVERAGE',p.project,'approved protocol, never downgrade to base');
 for(const [k,v] of Object.entries(p.frozen))pinned(k,v);
 const run='runs/'+p.pack+'/'+tag+'/',ev='evidence/'+p.pack+'/',man=ev+'manifest.sha256';
 const raw=run+'execution_receipt.json',mandatory=[raw,ev+'execution_receipt.json',spec];
 const trusted=pinned(entry,ENTRY,bin);
 pinned('check_evidence.mjs',CHECK,bin);
 if(!base){
  mandatory.push('reports/modeling.md');
  if(!fs.statSync(local('reports/modeling.md')).size)stop('EMPTY','empty','modeling report');
  for(const id of p.expected_cases)mandatory.push(run+id+'/process_receipt.json');
  if(fc&&!/^[a-z0-9_-]+$/.test(tag))stop('RUN_TAG',tag,'lowercase FC16 tag');
  if(strip){
   // Identical frozen 11-file set, including both project scripts. Also works on the original strip without inputs.sha256.
   const files=['ops/check_3d.ps1','ops/launch.ps1','ops/seal_and_preflight.ps1','specs/case.md',spec,...inventory('src')];
   const body=files.map(k=>hash(local(k))+'  '+k+'\r\n').join('');
   eq(createHash('sha256').update(body).digest('hex'),STRIP_INPUTS,'STRIP_INPUTS','ops + specs + src');
   if(fs.existsSync(path.join(root,'inputs.sha256')))pinned('inputs.sha256',STRIP_INPUTS);
   pinned(extra,EXTRA,bin);
   mandatory.push(...files);
  }
 }
 const gateArgs=['-Project',root,'-FrozenSHA256',pin,'-RunTag',tag,'-ReceiptSHA256',rc];
 const common=['-RunTag',tag,'-ReceiptSHA256',rc];
 const l0=fc?'reports/L0.json':'reports/L0-official-'+tag+'.json';
 const report='reports/L0-3d-'+tag+'.json';
 const script=fc?'ops/seal.mjs':'ops/seal_and_preflight.ps1';
 function fresh(){
  stage='fresh_only';
  for(const file of [man,'reports/L0.json','reports/L0-official-'+tag+'.json',report,'reports/.mainline-'+p.pack+'.failure.json',...(fc?['meta.json','mesh_stats.json','balance_check.json','solver.log','mesh_convergence.csv','params_materials.csv','choices_delta.md','selections_audit.txt'].map(k=>ev+k):[])]){
   if(fs.lstatSync(path.join(root,file),{throwIfNoEntry:false}))stop('EXISTS','present','fresh unsealed package',file);
  }
  // Verify all locations traversed by either original seal script before invoking it.
  for(const dir of ['specs','ops','src',ev.slice(0,-1),run.slice(0,-1),'reports']){
   for(const name of inventory(dir))if(fs.statSync(local(name)).nlink!==1)stop('LINK',name,'single link');
  }
 }
 if(seal)fresh();
 stage='receipt';checkReceipt(run,ev,p,rc,!base);
 const gates=[],summary={mode,run_tag:tag,project:p.project,pack:p.pack,policy_sha256:pin,receipt_sha256:rc,gates};
 let sig=expected.toLowerCase(),count,record;
 if(!seal)count=checkListed(man,sig,mandatory);
 if(base){
  record=invoke('official',ev,pw,ps(trusted,...gateArgs));
  official(record,pin);eq(record.verified_files,count,'file_count');
  pinned(man,sig);pinned(raw,rc);
  return {...summary,status:'BASE_ONLY',review_allowed:false,verified_files:count,manifest_sha256:sig,
    gates:['preflight'],warnings:record.warnings,remaining:'project checks + independent review'};
 }
 // Verify trusted preflight scripts from COMSOL_SKILL_SCRIPTS (defaults to sibling scripts/ directory).
 if(fc||seal){
  const lib=process.env.COMSOL_SKILL_SCRIPTS||bin;
  pinned(entry,ENTRY,lib);pinned('check_evidence.mjs',CHECK,lib);
 }
 if(seal){
  stage='seal_claim';
  const guard='reports/.mainline-'+p.pack+'.claim.json';
  mark(guard);
  fs.writeFileSync(path.join(root,guard),JSON.stringify({tag,pin,rc,started:new Date().toISOString()})+'\n',{flag:'wx'});
  claim=guard;
  fresh();
  pinned(spec,pin);pinned(raw,rc);pinned(ev+'execution_receipt.json',rc);
  pinned(script,fc?p.frozen[script]:'a73148d6d3ea1c3e02d6d0e2a7e1f5c8aa0f82a927c99e79b1a8ecc74e3ef97e');
  if(strip)fs.copyFileSync(local(ev+'meta.json'),path.join(root,'reports','worker-meta-'+tag+'.json'),fs.constants.COPYFILE_EXCL);
 }
 let metrics;
 if(fc){
  const reply=invoke('fc16',script,process.execPath,[local(script),tag,pin,rc,...(seal?[]:['--verify'])]);
  eq(reply.status,'PASS_FOR_REVIEW','fc16.status');
  if(seal)sig=hash(local(man));
  eq(reply.manifest,sig,'fc16.manifest');
  record=json(l0);official(record,pin);
  eq(reply.files,record.verified_files,'fc16.files');
  metrics={fine_um:reply.fine_um,delta_um:reply.delta_um,limit_um:reply.limit_um,zero_um:reply.zero_um};
  gates.push('fc16','preflight');
 }else{
  let result;
  if(seal){
   invoke('strip_seal',script,pw,ps(local(script),...common),false);
   sig=hash(local(man));record=json(l0);official(record,pin);
   result=json(report);
  }else{
   record=invoke('official',ev,pw,ps(trusted,...gateArgs));official(record,pin);
   result=invoke('strip','ops/check_3d.ps1',pw,ps(local('ops/check_3d.ps1'),'-RunTag',tag,'-TrustedReceiptSHA256',rc));
  }
  eq(result.status,'PASS','strip.status');eq(result.run_tag,tag,'strip.tag');
  gates.push('preflight','check_3d');
  const more=invoke('supplement',extra,pw,ps(pinned(extra,EXTRA,bin),'-Project',root,...common,'-ManifestSHA256',sig));
  eq(more.supplemental_pass,true,'supplemental_pass');eq(more.run,tag,'supplement.run');
  eq(more.manifest_sha256,sig,'supplement.manifest');eq(more.receipt_sha256,rc,'supplement.receipt');
  gates.push('verify_flipchip3d');
  metrics={fine_um:result.stages.fine_cooling.signed_chord_um,delta_um:result.coarse_fine_abs_diff_um,
   limit_um:result.coarse_fine_limit_um,zero_um:result.stages.fine_zeroload.signed_chord_um};
 }
 if(seal)count=checkListed(man,sig,mandatory);
 eq(record.verified_files,count,'file_count',man);
 stage='limits';
 const bal=ev+'balance_check.json',residual=json(bal).residual;
 for(const [key,value] of Object.entries({...metrics,residual}))if(!Number.isFinite(value))stop(key,value,'finite',bal);
 if(metrics.delta_um>metrics.limit_um)stop('delta_um',metrics.delta_um,metrics.limit_um,bal);
 if(Math.abs(metrics.zero_um)>p.zero_um)stop('zero_um',metrics.zero_um,p.zero_um,bal);
 if(Math.abs(residual)>p.residual_limit)stop('residual',residual,p.residual_limit,bal);
 stage='final';pinned(man,sig);pinned(raw,rc);pinned(spec,pin);
 return {...summary,status:'PASS_FOR_REVIEW',review_allowed:true,independent_review_required:true,verified_files:count,
  manifest_sha256:sig,manifest:man,cases:p.expected_cases,exit_codes:[0,0,0],cleanup_verified:true,
  metrics:{...metrics,zero_limit_um:p.zero_um,residual,residual_limit:p.residual_limit},warnings:record.warnings};
}
try{
 const result=JSON.stringify(runChecks());
 if(result.length>2048)stop('SUMMARY_LIMIT',result.length,'<=2048; review all warnings locally');
 console.log(result);
}catch(e){
 const err=problem||{stage,code:e.code||'UNVERIFIED',path:clip(source,230),expected:'verified input and complete checks'};
 const report={status:'BLOCKED',review_allowed:false,issue:err};
 if(detail){
  let s=fragment;
  if(!s && err.code==='SHA256' && /^(?:evidence|runs)\/[^:]+\.(?:json|log|txt|csv)$/i.test(err.path)){
   // A digest cannot localize a changed line. Label the bounded sample instead of guessing.
   try{
    const f=local(err.path),fd=fs.openSync(f,'r');
    try{
     const b=Buffer.alloc(512),end=fs.fstatSync(fd).size,pos=Math.max(0,end-b.length);
     const n=fs.readSync(fd,b,0,b.length,pos);
     s=b.subarray(Math.max(0,n-315),n).toString('utf8');
     report.excerpt_scope='tail sample, not a diff';
    }finally{fs.closeSync(fd)}
   }catch{/* preserve original blocker */}
  }
  report.excerpt=clean(s||e.message);
 }
 if(claim){
  report.claim=claim;
  const failure=claim.replace('.claim.', '.failure.');
  try{
   fs.writeFileSync(path.join(root,failure),JSON.stringify({issue:err,detail:e.message,diagnostic},null,2),{flag:'wx'});
   report.diagnostic=failure;
  }catch{report.diagnostic_error='unable to create diagnostic; preserve original evidence'}
 }
 console.log(JSON.stringify(report));process.exitCode=2;
}

