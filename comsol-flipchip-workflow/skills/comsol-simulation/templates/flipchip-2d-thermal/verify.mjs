// Independent reread of the committed evidence. No writes to model or evidence.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {spawnSync} from 'node:child_process';
import {digest,read,here,parseCase} from './prepare.mjs';
import {pathToFileURL} from 'node:url';
const expect=(a,b,why,tol=1e-9)=>assert(Number.isFinite(a)&&Number.isFinite(b)&&Math.abs(a-b)<tol,why+' '+a+' vs '+b);
const csv=text=>{
 const [h,...rows]=text.trimEnd().split(/\r?\n/),names=h.split(',');
 assert.equal(new Set(names).size,names.length);
 return rows.map(row=>{
   const cols=row.split(',');assert.equal(cols.length,names.length);
   return Object.fromEntries(names.map((k,i)=>{
     if(k==='stage_id'||k==='inverted_check_status')return [k,cols[i]];
     assert(cols[i].trim()&&Number.isFinite(Number(cols[i])),k);return [k,Number(cols[i])];
   }));
 });
};
function params(text){
 const map=new Map();
 for(const row of text.trim().split(/\r?\n/).slice(1)){
   const [name,expr,value,unit]=row.split(',');
   assert(name&&expr&&value.trim()&&unit&&!map.has(name)&&Number.isFinite(+value),'bad parameter '+name);
   map.set(name,{expr,value:+value,unit});
 }
 return map;
}
export function verify(root,tag,pin,receipt) {
 const file=k=>path.join(root,k), ev=k=>file('evidence/pack01/'+k), raw=k=>read(ev(k)), obj=k=>JSON.parse(raw(k));
 const external=JSON.parse(read(file('reports/launcher.json')));
 assert.deepEqual(external,{tag,policy:pin,launcher_exit:0,receipt});
 assert.equal(digest(file('runs/pack01/process_receipt.json')),receipt);
 const p0=path.join(here,'../../scripts/check_evidence.mjs');
 const id='04fa5638e86b15d99aca715b1e72a2528db0b704dcc57dfc17f55bd7ab69a3d6';
 assert.equal(digest(p0),id,'unexpected P0 version');
 const rules=file('specs/thresholds.json');
 const run=spawnSync(process.execPath,[p0,root,rules,pin,id,tag,receipt],{encoding:'utf8',windowsHide:true});
 assert.equal(run.status,0,run.stdout+run.stderr);
 const pre=JSON.parse(run.stdout);assert.equal(pre.review_allowed,true);
 const {frozen,...actual}=JSON.parse(read(rules));
 assert.equal(digest(path.join(here,'specs/thresholds.json')),'9e060309c944f505abf0914f328ae94b7314a10bebba115b4acf7bd08198ad21','template limits drift');
 assert.deepEqual(actual,JSON.parse(read(path.join(here,'specs/thresholds.json'))));
 for(const folder of ['src','specs'])for(const name of fs.readdirSync(path.join(here,folder))){
   if(name==='thresholds.json')continue;
   const rel=folder+'/'+name;
   assert.equal(frozen[rel],digest(path.join(here,rel)),rel);
 }
 const input=read(file('specs/input.json'));
 const d=parseCase(input,JSON.parse(input).case_id==='baseline');
 assert.deepEqual(d,JSON.parse(read(file('specs/resolved.json'))));
 const H=d.H, y=Number((H+.22).toFixed(9));
 const b=obj('balance_check.json'),m=obj('meta.json'),z=obj('zero_load_check.json'),mesh=obj('mesh_stats.json'),rm=obj('run_manifest.json');
 const manifest=new Map(raw('manifest.sha256').trim().split(/\r?\n/).map(l=>[l.slice(66),l.slice(0,64)]));
 for(const k of ['specs/input.json','specs/resolved.json','evidence/pack01/figures/flipchip_mesh_and_chord.png','runs/pack01/flipchip_pack01.mph','runs/pack01/process_receipt.json'])assert(manifest.has(k),k);
 for(const rec of [...rm.inputs.input_files,...rm.outputs.result_files])assert.equal(manifest.get(rec.path),rec.sha256,rec.path);
 assert.equal(rm.run_id,'PACK01-'+tag);assert.equal(m.case_id,d.case_id);assert.equal(m.H_sub_mm,H);
 assert.equal(m.claimed_stage,'L3');assert.equal(m.target_stage,'L3');
 assert.equal(m.result_label,'RAN_TWO_GRID_ESTIMATE');assert.equal(rm.result_label,m.result_label);
 assert(!rm.convergence_and_gates.gates_passed.includes('axial_force_balance'));
 assert(m.comsol_version.includes('6.4')&&m.comsol_version.includes('293')&&m.matlab_version.includes('26.1.0.3203278'));
 const expected=params(read(file('specs/reference_params_materials.csv'))),measured=params(raw('params_materials.csv'));
 const changed={H_sub:H,y_inter_min:H,y_die_min:H+.12,y_die_max:H+.32,y_sample:y};
 assert.equal(expected.size,measured.size);
 for(const [k,v] of expected){
   const a=measured.get(k);assert.equal(a.unit,v.unit,k);
   if(Object.hasOwn(changed,k))expect(a.value*1e3,changed[k],k);
   else assert.deepEqual(a,v,k);
 }
 const audit=raw('selections_audit.txt');
 assert(/total_geometry_2d_domains = 13 /.test(audit)&&/form_union_action = union/.test(audit));
 const row=k=>audit.split(/\r?\n/).find(l=>l.split('|')[0].trim().replace(/\s+/g,' ')===k);
 const ids=k=>row(k).split('entities=')[1].match(/\d+/g).map(Number).sort((a,b)=>a-b);
 const full=[],thin=[];
 for(const [k,area] of Object.entries({sel_substrate:10*H,sel_die:1.6,sel_solder:.144,sel_underfill:.816})){
   assert(row(k).includes('dim=2'));expect(Number(row(k).match(/area=([\d.]+) mm\^2/)[1]),area,k,1e-8);
   full.push(...ids(k));if(k!=='sel_substrate')thin.push(...ids(k));
 }
 const sort=a=>a.sort((x,y)=>x-y);
 assert.deepEqual(sort(full),Array.from({length:13},(_,i)=>i+1));
 for(const k of ['solid (SolidMechanics, PlaneStress)','solid/lemm1 (LinearElasticModel)'])assert.deepEqual(ids(k),full);
 assert.deepEqual(ids('mesh1/size_thin -> sel_thin_layers'),sort(thin));
 const clamp=row('solid/left_clamp -> sel_left_clamp');
 assert(clamp.includes('dim=1')&&row('sel_left_clamp').includes('dim=1'));
 expect(+clamp.match(/length=([\d.]+) mm/)[1],H,'fixed length',1e-8);
 expect(+clamp.match(/max_abs_x=([^ ]+)/)[1],0,'clamp x');
 expect(b.selection_partition_audit.area_total_mm2,10*H+2.56,'area',1e-8);
 assert.equal(b.retained_T_ref,'125[degC]');assert.equal(b.retained_T_load,'25[degC]');
 assert.equal(b.temperature_change_K,-100);assert.equal(z.dT_K,0);assert.equal(z.T_load_expr,z.T_ref_expr);assert.equal(z.T_ref_expr,b.retained_T_ref);
 expect(b.sampling_definition.y_mm,y,'sample height');
 const rows=csv(raw('displacement_samples.csv')),levels=csv(raw('mesh_convergence.csv'));
 const refs=csv(read(file('specs/reference_mesh_convergence.csv')));
 assert.equal(rows.length,9);assert.equal(levels.length,3);
 const chords={},grids={},residuals={};
 for(const [stage,lv,dt,f] of [['coarse_cooling','coarse',-100,'coarse'],['fine_zeroload','fine',0,'zeroload'],['fine_cooling','fine',-100,'fine']]){
   const log=raw('solver_'+f+'.log').trim();
   assert(log.startsWith('=== STAGE: '+stage+' ')&&log.endsWith(actual.terminal)&&raw('solver.log').includes(log),'incomplete log '+stage);
   const iterations=log.split('LinRes').at(-1).trim().split(/\r?\n/).filter(l=>/^\s*\d+\s+[-.\d]/.test(l));
   residuals[f]=Number(iterations.at(-1).trim().split(/\s+/).at(-1));
   assert(Number.isFinite(residuals[f])&&residuals[f]>=0&&residuals[f]<=actual.residual_limit);
   assert.equal(residuals[f],b.linres[f]);
   const g=levels.find(t=>t.stage_id===stage),ref=refs.find(t=>t.stage_id===stage),a=dt?b[stage]:z,level=mesh.levels[lv];
   assert.equal(g.dT_K,dt);assert.equal(g.inverted_check_status,'measured');assert.equal(g.inverted_count,0);
   assert(g.min_reldetjac>0&&g.min_quality>0&&g.readback_max_err_x_m<1e-12);
   const h=lv==='coarse'?[.045,.12]:[.025,.07];
   expect(g.h_thin_mm,h[0],'thin hmax');expect(g.h_outer_mm,h[1],'outer hmax');
   for(const k of ['h_thin_mm','h_outer_mm','total_elements_all_dim','domain_tri_elements','dof','min_quality','min_reldetjac']){
     expect(g[k],level[k],k);
     if(H===.4)expect(g[k],ref[k],'baseline '+k);
     if(lv==='fine'&&k in mesh)expect(g[k],mesh[k],'mesh '+k);
     if(k in a)expect(g[k],a[k],'report '+k);
   }
   grids[stage]={tri:g.domain_tri_elements,dof:g.dof,min_quality:g.min_quality,min_jacobian:g.min_reldetjac,inverted:g.inverted_count};
   const sample=rows.filter(t=>t.stage_id===stage).sort((a,b)=>a.point_index-b.point_index);
   assert.equal(sample.length,3);
   const v=sample.map((r,i)=>{
     const x=[2,5,8][i];assert.equal(r.point_index,i+1);
     for(const [k,value] of [['x',x],['y',y]]){
       expect(r['input_'+k+'_mm'],value,'sampling '+k);
       expect(r['readback_'+k+'_mm'],value,'readback '+k);
       expect(r['readback_'+k+'_m']*1e3,value,'scale '+k);
     }
     const u=r.raw_v_m*1e6;
     for(const n of [r.v_um,a.raw_v_m[i]*1e6,a.v_um[i],g['v'+x+'_raw_m']*1e6,g['v'+x+'_um']])expect(u,n,'v units');
     return u;
   });
   const c=(v[0]+v[2])/2-v[1];chords[stage]=c;
   for(const n of [g.signed_chord_um,g.signed_chord_m*1e6,a.signed_chord_um])expect(c,n,'chord');
   if(H===.4)expect(c,ref.signed_chord_um,'baseline bow',1e-6);
 }
 const fine=chords.fine_cooling,diff=Math.abs(fine-chords.coarse_cooling),limit=Math.max(.05,.05*Math.abs(fine));
 assert(diff<=limit&&Math.abs(chords.fine_zeroload)<=.001);
 expect(b.two_mesh_comparison.spec_tolerance_um,limit,'tolerance');expect(b.two_mesh_comparison.chord_diff_abs_um,diff,'difference');
 assert.equal(z.tolerance_um,.001);assert.equal(b.zero_load_consistency.tolerance_um,.001);
 assert.equal(b.residual,Math.max(...Object.values(residuals)));
 assert(grids.fine_cooling.tri>grids.coarse_cooling.tri&&grids.fine_cooling.dof>grids.coarse_cooling.dof);
 assert.equal(b.mph_reopen_check.verified,true);assert.equal(b.mph_reopen_check.n_domains,13);
 assert.equal(b.mph_reopen_check.retained_T_load,'25[degC]');expect(b.mph_reopen_check.reopened_chord_um,fine,'reopened');
 assert.equal(b.mph_reopen_check.file_bytes,fs.statSync(file('runs/pack01/flipchip_pack01.mph')).size);
 // The older builder suppressed thickness-property exceptions. Check the saved
 // physics node itself before releasing any result with that builder.
 const inspection=spawnSync('pwsh.exe',[
   '-NoProfile','-File',path.join(here,'inspect_saved.ps1'),'-Model',file('runs/pack01/flipchip_pack01.mph'),
 ],{encoding:'utf8',windowsHide:true});
 assert.equal(inspection.status,0,inspection.stderr||inspection.error?.message);
 const saved=JSON.parse(inspection.stdout);
 assert.deepEqual(saved,{
   H_sub:H+'[mm]',y_sample:y+'[mm]',T_load:'25[degC]',T_ref:'125[degC]',d_plane:'1[m]',
   d:"1|1,'d_plane'",order_displacement:"1|1,'2s'",Type2D:"1|1,'PlaneStress'",
 },'saved physics settings');
 const old=csv(read(file('specs/reference_displacement_profile.csv'))),profile=csv(raw('displacement_profile.csv'));
 assert.equal(profile.length,161);assert.equal(old.length,161);
 let max=0;
 profile.forEach((pt,i)=>{
   expect(pt.x_mm,1+.05*i,'profile x');expect(pt.y_mm,y,'profile y');
   for(const k of ['u','v']){
     expect(pt[k+'_raw_m']*1e6,pt[k+'_um'],'profile units');
     max=Math.max(max,Math.abs(pt[k+'_raw_m']-old[i][k+'_raw_m'])*1e6);
   }
 });
 if(H===.4)assert(max<1e-6,'baseline profile drift');
 expect((profile[20].v_um+profile[140].v_um)/2-profile[80].v_um,fine,'profile bow');
 return {case_id:d.case_id,run_tag:tag,policy_sha256:pin,manifest_sha256:digest(ev('manifest.sha256')),verified_files:pre.verified_files,
  status:'PASS_FOR_REVIEW',ceiling:m.result_label,H_mm:H,clamp_mm:H,sample_y_mm:y,area_mm2:b.selection_partition_audit.area_total_mm2,
  grids,chords_um:chords,delta_um:diff,limit_um:limit,zero_limit_um:.001,linres:residuals,points:profile.length,
  baseline_profile_max_error_um:H===.4?max:null,section_force_unrated:b.fine_cooling.axial_balance_rel,
  saved_physics:saved,independent_physical_validation:false};
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const a=process.argv.slice(2);assert.equal(a.length,4,'verify.mjs ROOT TAG FROZEN_SHA256 RECEIPT_SHA256');
  console.log(JSON.stringify(verify(...a),null,2));
}
