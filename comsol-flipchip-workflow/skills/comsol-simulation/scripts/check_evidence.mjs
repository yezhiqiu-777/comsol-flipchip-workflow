// P0 independent evidence preflight. Trusted entry: preflight.ps1. No dependency outside Node core.
import fs from 'node:fs';
import path from 'node:path';
import {createHash} from 'node:crypto';
import {fileURLToPath} from 'node:url';
const [dir,policyPath,expectedPolicy,expectedScript,expectedRun,expectedReceipt]=process.argv.slice(2);
const sha=data=>createHash('sha256').update(data).digest('hex');
function hash(file){
  const fd=fs.openSync(file,'r'), h=createHash('sha256'), buf=Buffer.alloc(1024*1024);
  try{let n;while((n=fs.readSync(fd,buf))>0)h.update(buf.subarray(0,n));return h.digest('hex')}finally{fs.closeSync(fd)}
}
const script=fileURLToPath(import.meta.url);
const report={status:'BLOCKED',review_allowed:false,script,script_sha256:hash(script),checks:[],metrics:{},blockers:[],warnings:[]};
const requireTrue=(x,m)=>{if(!x)throw Error(m)};
const finite=Number.isFinite, positive=x=>finite(x)&&x>0, count=x=>Number.isSafeInteger(x)&&x>0;
const near=(x,y,tol=1e-9)=>finite(x)&&finite(y)&&Math.abs(x-y)<tol;
function parse(s){
  return JSON.parse(s.replace(/^\uFEFF/,''),(k,v)=>{requireTrue(typeof v!=='number'||finite(v),'nonfinite '+k);return v});
}
function check(name,fn){
  try{fn();report.checks.push(name)}catch(e){report.blockers.push(name+' / '+e.message)}
}
function validateMesh(m){
  requireTrue(m.inverted_check_status==='measured'&&m.inverted_count===0,'unmeasured or inverted');
  requireTrue(positive(m.min_quality)&&m.min_quality<=1 && positive(m.mean_quality)&&m.mean_quality<=1 && m.min_quality<=m.mean_quality,'quality');
  requireTrue(count(m.num_elem??m.domain_tri_elements)&&typeof m.quality_measure==='string'&&m.quality_measure!=='unmeasured','elements/measure');
  if('min_reldetjac' in m)requireTrue(positive(m.min_reldetjac),'nonpositive/unknown Jacobian');
  if(m.min_quality<.01)requireTrue(m.low_quality_location?.trim(),'low quality location missing');
  if(m.levels){requireTrue(Object.keys(m.levels).length>0,'empty mesh levels');Object.values(m.levels).forEach(validateMesh)}
}
function selections(text,rules){
  requireTrue(!/count\s*[:=]\s*0\b|entities\s*[:=]\s*\[\s*\]|(?:non_empty|mutually_exclusive|covers_all\w*|all_checks_passed)\s*=\s*0\b/i.test(text),'empty or failed assignment');
  requireTrue(Object.keys(rules).length>0,'selection policy missing');
  const sets=new Map();
  for(const [tag,want] of Object.entries(rules)){
    requireTrue(count(want),'invalid required count');
    const lines=text.split(/\r?\n/).filter(l=>l.split('|')[0].trim().replace(/\s+/g,' ')===tag);
    requireTrue(lines.length===1,'missing/duplicate '+tag);
    const n=Number(lines[0].match(/\bcount\s*=\s*(\d+)\b/)?.[1]);
    const list=lines[0].match(/\bentities\s*=\s*(\[[\d, \t]+\]|\d+)\s*$/)?.[1];
    const ids=(list?.match(/\d+/g)??[]).map(Number);
    requireTrue(n===want&&ids.length===n&&ids.every(count)&&new Set(ids).size===n,'invalid '+tag);
    sets.set(tag,ids.sort((a,b)=>a-b).join(','));
  }
  return sets;
}
function main(){
  requireTrue(expectedScript===report.script_sha256,'untrusted checker digest');
  const raw=fs.readFileSync(policyPath);
  report.policy_sha256=sha(raw);
  requireTrue(report.policy_sha256===expectedPolicy,'frozen thresholds digest mismatch');
  const p=parse(raw.toString('utf8')), L=p.level, pack=p.pack, legacy=p.profile==='flipchip_native_v1';
  const root=fs.realpathSync.native(dir);
  requireTrue((legacy||p.profile==='generic_v1')&&Number.isInteger(L)&&L>=0&&L<=6&&/^[a-zA-Z0-9_-]+$/.test(pack),'invalid policy');
  report.scope={pack,level:L,profile:p.profile};
  const prefix='evidence/'+pack+'/', manifest=prefix+'manifest.sha256';
  const safe=rel=>{
    requireTrue(typeof rel==='string'&&rel.split('/').every(x=>x&&!/[\\:\0]|[. ]$/.test(x)&&x!=='.'&&x!=='..'),'unsafe path '+rel);
    let f=root;
    for(const part of rel.split('/')){f=path.join(f,part);requireTrue(!fs.lstatSync(f).isSymbolicLink(),'linked path '+rel)}
    requireTrue(fs.statSync(f).isFile()&&fs.realpathSync.native(f).toLowerCase()===f.toLowerCase(),'noncanonical '+rel);
    return f;
  };
  if(!legacy)requireTrue(fs.realpathSync.native(policyPath)===safe('specs/thresholds.json'),'use frozen specs/thresholds.json');
  const lines=fs.readFileSync(safe(manifest),'utf8').replace(/^\uFEFF/,'').trimEnd().split(/\r?\n/);
  const table=new Map(), seen=new Set();
  for(const l of lines){
    const m=l.match(/^([a-fA-F0-9]{64}) [ *](.+)$/);
    requireTrue(m,'bad manifest record');
    const rel=m[2], key=rel.toLowerCase();
    requireTrue(!seen.has(key)&&rel!==manifest,'duplicate/self manifest path');
    seen.add(key);
    const actual=hash(safe(rel));
    requireTrue(actual===m[1].toLowerCase(),'manifest mismatch '+rel);table.set(rel,actual);
  }
  report.verified_files=table.size;
  const must=rel=>{requireTrue(table.has(rel)&&fs.statSync(safe(rel)).size>0,'missing/empty/unlisted '+rel);return safe(rel)};
  const read=name=>{const f=must(prefix+name), data=fs.readFileSync(f);requireTrue(sha(data)===table.get(prefix+name),'changed '+name);return data.toString('utf8').replace(/^\uFEFF/,'')};
  const json=name=>parse(read(name));
  const keys=[...table.keys()];
  const any=(pred,msg)=>{const k=keys.find(pred);requireTrue(k,msg);must(k)};
  requireTrue(Object.keys(p.frozen).some(k=>k.startsWith('specs/')&&k!=='specs/thresholds.json'),'missing trusted spec');
  for(const [rel,digest] of Object.entries(p.frozen)){must(rel);requireTrue(table.get(rel)===digest,'frozen input changed '+rel)}
  for(const name of p.required)must(prefix+name);
  if(!legacy)requireTrue(table.get('specs/thresholds.json')===expectedPolicy,'thresholds absent from manifest');
  if(L===0)any(k=>k.startsWith('reports/'),'missing research report');
  if(L>=1){any(k=>k.startsWith('src/'),'missing source');must(prefix+'choices_delta.md')}
  const meta=json('meta.json');
  requireTrue(meta.pack_id===pack,'pack identity');
  if(L>=2){
    must(prefix+'params_materials.csv');
    any(k=>k.startsWith(prefix+'figures/')&&k.endsWith('.png'),'missing figure');
  }
  if(p.sweep){
    const csv=read('failed_samples.csv').trim().split(/\r?\n/);
    requireTrue(csv[0].trim()&&csv.length-1===meta.failed_count,'sweep count');
  }
  report.checks.push('manifest + mandatory files + frozen inputs');
  let sets,mesh,balance;
  if(L>=2)check('named selections + bindings',()=>{
    sets=selections(read('selections_audit.txt'),p.selections);
    if(!legacy){
      requireTrue(Array.isArray(p.bindings)&&p.bindings.length>0,'declare BC/physics bindings');
      for(const [a,b] of p.bindings)requireTrue(a!==b&&sets.has(a)&&sets.get(a)===sets.get(b),'assignment '+a);
    }
  });
  if(L===2)requireTrue(typeof p.mesh==='boolean','declare mesh scope');
  if(L>=3||L===2&&p.mesh)check('mesh',()=>{
    mesh=json('mesh_stats.json');validateMesh(mesh);
    if(L>=3)requireTrue(count(mesh.dof),'missing dof');
  });
  if(L>=3){
    const receipt=json('execution_receipt.json'), id=receipt.run_tag, proc=receipt.processes;
    report.run_tag=id;
    check('launcher + run identity',()=>{
      requireTrue(typeof id==='string'&&id.length>0&&id===expectedRun&&meta.run_tag===id&&receipt.pack_id===p.project+'/'+pack&&meta.project===p.project,'wrong run or project');
      requireTrue(table.get(prefix+'execution_receipt.json')===expectedReceipt,'independent receipt digest mismatch');
      const engine=p.engine;
      requireTrue(['matlab','python'].includes(engine)&&proc[engine+'_exit_code']===0&&proc[engine+'_timed_out']===false&&proc[engine+'_alive_after_cleanup']===false&&receipt.error===null,'process failure/timeout/cleanup');
      requireTrue(proc.mphserver_alive_after_cleanup===false,'server cleanup missing');
      requireTrue(meta.exit_code===0,'meta disagrees with launcher');
    });
    const log=read('solver.log');
    check('solver termination',()=>{
      requireTrue(!/failed to converge|未收敛|求解失败|^\s*(?:error[: ]|错误[:：]|caused by:)/im.test(log),'solver error');
      requireTrue(typeof p.terminal==='string'&&p.terminal.trim()&&log.includes(p.terminal),'no terminal record');
      if(!legacy)requireTrue(log.trimEnd().endsWith(p.terminal),'incomplete solver tail');
    });
    balance=json('balance_check.json');
    if(!legacy)check('load target + observables',()=>{
      requireTrue(balance.run_tag===id&&finite(p.target)&&balance.reached===p.target,'unreached load');
      requireTrue(finite(p.residual_limit)&&p.residual_limit>=0&&finite(balance.residual)&&Math.abs(balance.residual)<=p.residual_limit,'solver residual');
      requireTrue(p.observables.length>0&&p.observables.every(k=>finite(balance.observables[k])),'missing observation');
    });
  }
  if(L>=4)check('conservation + sensitivity',()=>{
    const sensitivityFile=p.sensitivity_file??'mesh_convergence.csv';
    requireTrue(read(sensitivityFile).trim().split(/\r?\n/).length>=3,'sensitivity rows missing');
    for(const group of ['conservation','sensitivity']){
      requireTrue(Object.keys(p[group]).length>0,'missing '+group+' threshold');
      for(const [k,limit] of Object.entries(p[group])){
        const m=balance[group][k];
        requireTrue(finite(limit)&&limit>=0&&finite(m.residual)&&positive(m.scale)&&Math.abs(m.residual)/m.scale<=limit,group+' '+k);
      }
    }
  });
  if(L>=5)check('physical comparison',()=>{
    const v=json('validation.json');
    requireTrue(['5a','5b','5c'].includes(v.grade)&&[v.reference,v.condition_match,v.supported_conclusion].every(s=>typeof s==='string'&&s.trim())&&finite(v.deviation)&&finite(p.max_deviation)&&Math.abs(v.deviation)<=p.max_deviation,'validation incomplete');
  });
  if(L===6)check('final artifacts',()=>{requireTrue(p.final_files.length>0,'missing final deliverable list');p.final_files.forEach(must)});
  if(legacy){
    requireTrue(L===3&&pack==='pack01'&&p.project==='flipchip_native','legacy scope');
    check('Flip-Chip raw evidence',()=>flip({p,read,json,mesh,sets,b:balance,meta,log:read('solver.log'),table,must}));
  }
  report.evidence_ok=!report.blockers.length;
  check('claim ceiling',()=>{
    const claim=meta.claimed_stage;
    if(L===0)requireTrue(claim==='specs','unknown specification claim');
    else if(legacy)requireTrue(claim==='RAN_TWO_GRID_ESTIMATE'||claim==='L3','legacy L4 claim exceeds RAN_TWO_GRID_ESTIMATE');
    else requireTrue(typeof claim==='string'&&/^L[1-6]$/.test(claim)&&Number(claim[1])<=L,'unknown/excessive level');
  });
  if(!report.blockers.length){report.status='PASS_FOR_REVIEW';report.review_allowed=true}
}

// Frozen historical profile. No reclassification of the old L4 self-report.
function flip({p,read,json,mesh,sets,b,meta,log,table,must}){
  const audit=read('selections_audit.txt'), z=json('zero_load_check.json'), rm=json('run_manifest.json');
  requireTrue(rm.run_id==='PACK01-'+meta.run_tag&&rm.result_label==='已运行','run manifest identity');
  requireTrue(table.get('runs/pack01/process_receipt.json')===table.get('evidence/pack01/execution_receipt.json'),'receipt copies disagree');
  for(const rec of [...rm.inputs.input_files,...rm.outputs.result_files])requireTrue(table.has(rec.path)&&table.get(rec.path)===rec.sha256,'run_manifest '+rec.path);
  requireTrue(meta.comsol_version.includes('6.4')&&meta.comsol_version.includes('293')&&meta.matlab_version.includes('26.1.0.3203278'),'version drift');
  const all=[], thin=[];
  for(const [name,area] of Object.entries(p.areas)){
    const tag='sel_'+name, ids=sets.get(tag);
    requireTrue(ids&&ids===sets.get('mat_'+name+' -> '+tag)&&ids===sets.get('solid/lemm1/te_'+name+' -> '+tag),'binding '+tag);
    const row=audit.split(/\r?\n/).find(l=>l.split('|')[0].trim().replace(/\s+/g,' ')===tag);
    requireTrue(row.includes('dim=2')&&near(Number(row.match(/area=([\d.]+) mm\^2/)?.[1]),area),'area '+tag);
    all.push(...ids.split(',').map(Number));if(name!=='substrate')thin.push(...ids.split(',').map(Number));
  }
  const sorted=a=>a.sort((x,y)=>x-y).join(',');
  const whole=sorted(all);
  requireTrue(whole==='1,2,3,4,5,6,7,8,9,10,11,12,13'&&sets.get('solid (SolidMechanics, PlaneStress)')===whole&&sets.get('solid/lemm1 (LinearElasticModel)')===whole&&sets.get('mesh1/size_thin -> sel_thin_layers')===sorted(thin),'partition/plane stress');
  requireTrue(/form_union_action = union/.test(audit)&&/solid\/left_clamp -> sel_left_clamp\s*\| dim=1 \| count=1 \| length=0\.400000 mm \| mean_x=0 mm/.test(audit),'left clamp 0.4 mm at x=0');
  requireTrue(b.retained_T_ref==='125[degC]'&&b.retained_T_load==='25[degC]'&&b.temperature_change_K===-100&&z.T_ref_expr===z.T_load_expr&&z.T_ref_expr===b.retained_T_ref&&z.dT_K===0,'temperature/reference');
  function csv(name){
    const [h,...rows]=read(name).trimEnd().split(/\r?\n/),cols=h.split(',');
    requireTrue(new Set(cols).size===cols.length,'duplicate headers');
    return rows.map(row=>{
      const a=row.split(',');
      requireTrue(a.length===cols.length&&a.every(v=>v.trim()),'incomplete '+name);
      return Object.fromEntries(cols.map((k,i)=>{
        if(k==='stage_id'||k==='inverted_check_status')return [k,a[i]];
        requireTrue(finite(Number(a[i])),'nonfinite '+name);return [k,Number(a[i])];
      }));
    });
  }
  const points=csv('displacement_samples.csv'), grid=csv('mesh_convergence.csv');
  requireTrue(points.length===9&&grid.length===3,'incomplete sampling');
  const values={};
  for(const [id,level,dt,filename] of [['coarse_cooling','coarse',-100,'coarse'],['fine_zeroload','fine',0,'zeroload'],['fine_cooling','fine',-100,'fine']]){
    const rows=points.filter(x=>x.stage_id===id).sort((a,b)=>a.point_index-b.point_index);
    const g=grid.find(x=>x.stage_id===id), m=mesh.levels[level], a=dt?b[id]:z;
    const part=read('solver_'+filename+'.log').trim();
    requireTrue(log.includes(part)&&part.startsWith('=== STAGE: '+id+' ')&&/稳态求解器 1” -+>$/.test(part)&&/LinRes/.test(part),'missing completed stage '+id);
    requireTrue(rows.length===3&&g.dT_K===dt&&g.inverted_count===0&&g.inverted_check_status==='measured'&&positive(g.min_reldetjac)&&positive(g.min_quality),'stage '+id);
    for(const k of ['domain_tri_elements','total_elements_all_dim','dof','h_thin_mm','h_outer_mm']){
      const v=p.grid[level][k];
      requireTrue(near(g[k],v)&&near(m[k],v)&&(k==='dof'&&!dt||near(a[k],v))&&(level!=='fine'||k.startsWith('h_')||mesh[k]===v),'mesh drift '+id+' '+k);
    }
    const u=rows.map((r,i)=>{
      const x=[2,5,8][i];
      requireTrue(r.point_index===i+1&&r.input_x_mm===x&&r.input_y_mm===.62&&near(r.readback_x_mm,x)&&near(r.readback_y_mm,.62)&&near(r.readback_x_m*1000,x)&&near(r.readback_y_m*1000,.62),'coordinate '+id);
      const v=r.raw_v_m*1e6;
      requireTrue(near(v,r.v_um)&&near(v,a.raw_v_m[i]*1e6)&&near(v,g['v'+x+'_raw_m']*1e6)&&near(v,g['v'+x+'_um']),'unit/value '+id);
      return v;
    });
    const chord=(u[0]+u[2])/2-u[1];
    requireTrue(near(chord,g.signed_chord_um)&&near(chord,a.signed_chord_um)&&near(chord,g.signed_chord_m*1e6),'chord '+id);
    values[id]=chord;
  }
  const fine=values.fine_cooling,diff=Math.abs(values.coarse_cooling-fine),limit=Math.max(p.floor_um,p.relative*Math.abs(fine)), re=b.mph_reopen_check;
  report.metrics={chord_um:values,delta_um:diff,limit_um:limit,zero_limit_um:p.zero_um,axial_rel_unrated:b.fine_cooling.axial_balance_rel};
  requireTrue(diff<=limit&&Math.abs(values.fine_zeroload)<=p.zero_um,'frozen chord limits');
  requireTrue(near(b.two_mesh_comparison.spec_tolerance_um,limit)&&near(b.two_mesh_comparison.chord_diff_abs_um,diff)&&z.tolerance_um===p.zero_um&&b.zero_load_consistency.tolerance_um===p.zero_um,'threshold/summary conflict');
  requireTrue(meta.mph_path==='runs/pack01/flipchip_pack01.mph'&&fs.statSync(must(meta.mph_path)).size===re.file_bytes&&re.verified===true&&re.n_domains===13&&re.retained_T_load==='25[degC]'&&near(re.reopened_chord_um,fine),'reopen check');
  report.warnings.push('RAN_TWO_GRID_ESTIMATE only. No frozen force-balance threshold. No L4 promotion.');
}
try{main()}catch(e){report.blockers.push(e.message)}
if(!report.review_allowed)process.exitCode=2;
console.log(JSON.stringify(report,null,2));
