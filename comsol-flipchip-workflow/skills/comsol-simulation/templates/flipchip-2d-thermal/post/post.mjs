import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {createHash,randomBytes} from 'node:crypto';
import {spawnSync} from 'node:child_process';
import {digest,read,save} from '../prepare.mjs';
import {verify} from '../verify.mjs';
import {pathToFileURL} from 'node:url';

const sha = value => createHash('sha256').update(value).digest('hex');
const ev = 'evidence/pack01/';
const model = 'runs/pack01/flipchip_pack01.mph';
const within = (root, other) => {
  const rel = path.relative(root, other);
  return rel === '' || (!rel.startsWith('..'+path.sep) && rel !== '..' && !path.isAbsolute(rel));
};
const json = file => JSON.parse(read(file));
const isHash = value => typeof value === 'string' && /^[a-f0-9]{64}$/.test(value);
const sourceRecords = file => new Map(read(file).trim().split(/\r?\n/).map(l=>[l.slice(66),l.slice(0,64)]));
const immutableTree = root => {
  const inventory = [];
  for (const folder of ['src','specs']){
    const base = path.join(root,folder);
    assert(fs.lstatSync(base).isDirectory() && !fs.lstatSync(base).isSymbolicLink(),'linked input folder');
    for (const file of fs.readdirSync(base).sort()) {
      const item = path.join(base,file);
      assert(fs.lstatSync(item).isFile() && !fs.lstatSync(item).isSymbolicLink(),'unexpected input '+file);
      if (folder !== 'specs' || file !== 'thresholds.json') inventory.push([folder+'/'+file,digest(item)]);
    }
  }
  return inventory;
};
const strictPlan = plan => {
  if(typeof plan?.output!=='string'||!path.isAbsolute(plan.output)){
    throw Object.assign(new Error('use an absolute output path'),{code:'POST_OUTPUT_INVALID'});
  }
  assert.deepEqual(Object.keys(plan).sort(),['export_config','output','source','target']);
  assert.deepEqual(Object.keys(plan.source).sort(),['manifest','policy','receipt','root','tag']);
  assert.deepEqual(Object.keys(plan.target).sort(),['policy','root']);
  assert([plan.source.manifest,plan.source.policy,plan.source.receipt,plan.target.policy].every(isHash),'hash missing');
  assert(typeof plan.source.tag==='string' && /^[a-f0-9]{16}$/.test(plan.source.tag),'invalid source tag');
  for(const p of [plan.source.root,plan.target.root,plan.export_config]){
    assert(typeof p==='string' && path.isAbsolute(p),'use absolute paths');
  }
};
function settings(file){
  const raw = read(file);
  const keys = [...raw.matchAll(/"([^"]+)"\s*:/g)].map(match=>match[1]);
  assert.deepEqual(keys.sort(),['displacement_unit','significant_digits'],'only presentation keys allowed');
  const s = JSON.parse(raw);
  assert(['um','nm','m'].includes(s.displacement_unit),'unsupported export unit');
  assert(Number.isInteger(s.significant_digits) && s.significant_digits>=15 && s.significant_digits<=17,'use 15–17 significant digits');
  return s;
}
export function check(plan,trustedManifest){
  strictPlan(plan);
  assert(isHash(trustedManifest)&&trustedManifest===plan.source.manifest,'independent source manifest pin mismatch');
  const s = fs.realpathSync.native(plan.source.root);
  const t = fs.realpathSync.native(plan.target.root);
  assert(!within(s,t) && !within(t,s),'source and target must be disjoint');
  assert(!fs.existsSync(path.join(t,'runs')),'target must be prepared only');
  const sp=path.join(s,'specs/thresholds.json'),tp=path.join(t,'specs/thresholds.json');
  assert.equal(digest(sp),plan.source.policy,'source policy mismatch');
  assert.equal(digest(tp),plan.target.policy,'target policy mismatch');
  const {frozen:sourcePins,...sourceRules} = json(sp);
  const {frozen:targetPins,...targetRules} = json(tp);
  assert.deepEqual(targetRules,sourceRules,'thresholds changed');
  const from = immutableTree(s);
  const to = immutableTree(t);
  const targetFiles = new Map(to);
  assert.equal(from.length,to.length,'upstream file inventory changed');
  for(const [name,hash] of from){
    assert.equal(hash,sourcePins[name],'source input digest '+name);
    assert.equal(targetFiles.get(name),targetPins[name],'target changed after freeze '+name);
    assert.equal(hash,targetFiles.get(name),'upstream input changed '+name);
  }
  const disclosure='evidence/pack01/choices_delta.md';
  const ticket = json(path.join(t,'reports/launch.json'));
  assert.equal(ticket.policy,plan.target.policy,'target launch ticket mismatch');
  assert.equal(digest(path.join(t,disclosure)),targetPins[disclosure],'frozen target disclosure changed');
  assert.deepEqual(Object.keys(targetPins).sort(),[...to.map(([name])=>name),disclosure].sort(),'unexpected target freeze inventory');
  // Check the historical receipt and files using the unmodified P0/P1-B acceptance checks.
  const manifest = path.join(s,ev+'manifest.sha256');
  assert.equal(digest(manifest),plan.source.manifest,'trusted solution manifest changed');
  const acceptance = verify(s,plan.source.tag,plan.source.policy,plan.source.receipt);
  const manifestItems = sourceRecords(manifest);
  assert.equal(digest(path.join(s,model)),manifestItems.get(model),'solution hash');
  const needed = ['mesh_convergence.csv','displacement_samples.csv','displacement_profile.csv','zero_load_check.json','solver_coarse.log','solver_fine.log','solver_zeroload.log'];
  const originalEvidence = Object.fromEntries(needed.map(name=>{
    const key=ev+name;
    assert(manifestItems.has(key),'missing original evidence '+key);
    return [key,manifestItems.get(key)];
  }));
  const meta = json(path.join(s,ev+'meta.json'));
  const receipt = json(path.join(s,'runs/pack01/process_receipt.json'));
  const versions = {comsol_version:meta.comsol_version,matlab_version:meta.matlab_version};
  const fingerprint = sha(JSON.stringify({version:1,inputs:from,policy:sourceRules,versions}));
  const config = settings(plan.export_config);
  return {s,t,acceptance,versions,receipt,config,fingerprint,originalEvidence,modelHash:manifestItems.get(model)};
}
function requireSameRuntime(env, receipt){
  assert(env.P1_COMSOL_ROOT && env.P1_MATLAB_EXE,'set COMSOL and MATLAB paths');
  const checkPath = (p,q) => assert.equal(fs.realpathSync.native(p).toLowerCase(),fs.realpathSync.native(q).toLowerCase(),'runtime installation changed');
  checkPath(path.join(env.P1_COMSOL_ROOT,'bin/win64/comsolmphserver.exe'),receipt.binaries.comsol_mphserver);
  checkPath(path.join(env.P1_COMSOL_ROOT,'mli'),receipt.binaries.comsol_mli);
  checkPath(env.P1_MATLAB_EXE,receipt.binaries.matlab_exe);
}
function profile(text,separator){
  return text.trimEnd().split(/\r?\n/).map(row=>{
    const fields = row.split(separator);
    assert(fields.length>=4 && fields.slice(0,4).every(x=>x.trim() && Number.isFinite(Number(x))),'invalid profile row');
    return fields.slice(0,4).map(Number);
  });
}
export function validateProfile(rows,original,summary){
  assert.equal(rows.length,161);
  assert.equal(original.length,rows.length);
  let max = 0;
  rows.forEach(([x,y,u,v],i)=>{
    const [x0,y0,u0,v0]=original[i];
    assert(Math.abs(x-x0)<1e-9 && Math.abs(y-y0)<1e-9 && Math.abs(y-summary.sample_y_mm)<1e-9,'profile coordinates differ');
    max=Math.max(max,Math.abs(u-u0)*1e6,Math.abs(v-v0)*1e6);
  });
  assert(max<1e-6,'raw profile differs');
  const chord=((rows[20][3]+rows[140][3])/2-rows[80][3])*1e6;
  assert(Math.abs(chord-summary.chords_um.fine_cooling)<1e-9,'retained fine chord differs');
  return {max_profile_error_um:max,fine_chord_um:chord};
}
function outputDirectory(plan,cache){
  const out=path.resolve(plan.output);
  const realParent=fs.realpathSync.native(path.dirname(out));
  assert.equal(realParent.toLowerCase(),path.dirname(out).toLowerCase(),'linked output parent');
  const driveRe=new RegExp('^'+(process.env.P1_WORK_DRIVE||'[D-Z]')+':\\\\','i');assert(driveRe.test(out) && !/[\s']/.test(out),'use a non-system drive output path (or set P1_WORK_DRIVE) without spaces or quotes');
  assert(!within(cache.s,out) && !within(cache.t,out) && !fs.lstatSync(out,{throwIfNoEntry:false}),'use a new output directory separate from inputs');
  const leaf=path.basename(out);
  assert(!/[. ]$|[<>:"|?*\x00-\x1f]/.test(leaf)&&!/^(con|prn|aux|nul|com[1-9]|lpt[1-9])(?:\.|$)/i.test(leaf),'invalid Windows output name');
  return out;
}
function publish(plan,cache,trustedManifest){
  const out=outputDirectory(plan,cache);
  requireSameRuntime(process.env,cache.receipt);
  // Windows may retain a handle on a solver working directory briefly after
  // shutdown. Create the directory exclusively and commit the receipt last.
  fs.mkdirSync(out);
  const stage = out;
  const scratch = path.join(stage,'scratch');
  const stagedModel = path.join(scratch,'source.mph');
  fs.mkdirSync(scratch);
  fs.copyFileSync(path.join(cache.s,model),stagedModel,fs.constants.COPYFILE_EXCL);
  assert.equal(digest(stagedModel),cache.modelHash,'staging copy changed');
  const id = randomBytes(8).toString('hex');
  const summary = cache.acceptance;
  save(path.join(stage,'request.json'),{post_id:id,H_mm:summary.H_mm,sample_y_mm:summary.sample_y_mm,...cache.versions});
  const shell = path.join(process.env.SystemRoot,'System32/WindowsPowerShell/v1.0');
  const env = {...process.env,PSModulePath:path.join(shell,'Modules'),NODE_OPTIONS:''};
  const worker = spawnSync(path.join(shell,'powershell.exe'),[
    '-NoProfile','-File',path.join(import.meta.dirname,'run_post.ps1'),'-PostRoot',stage,
  ],{env,encoding:'utf8',windowsHide:true});
  fs.writeFileSync(path.join(stage,'launcher.log'),(worker.stdout??'')+(worker.stderr??''));
  assert.equal(worker.status,0,'POST_FAILED. Diagnostics: '+stage);
  const result = json(path.join(stage,'post_process_receipt.json'));
  assert(result.matlab_exit_code===0&&result.matlab_exited&&result.mphserver_exited&&result.matlab_timed_out===false&&result.error===null,'post receipt mismatch');
  assert.equal(digest(stagedModel),cache.modelHash,'renderer modified the solution');
  const rows=profile(read(path.join(scratch,'profile.tsv')),'\t');
  const original=profile(read(path.join(cache.s,ev+'displacement_profile.csv')).split(/\r?\n/).slice(1).join('\n'),',');
  const checkValues=validateProfile(rows,original,summary);
  const after=check(plan,trustedManifest);
  assert(after.fingerprint===cache.fingerprint && after.modelHash===cache.modelHash,'source or target inputs changed during export');
  assert.deepEqual(after.config,cache.config,'export settings changed during export');
  const {displacement_unit:unit,significant_digits:digits}=cache.config;
  const factor={m:1,um:1e6,nm:1e9}[unit];
  const raw='x_mm,y_mm,u_m,v_m\n'+rows.map(r=>r.map(value=>value.toPrecision(17)).join(',')).join('\n')+'\n';
  const view='x_mm,y_mm,u_'+unit+',v_'+unit+'\n'+rows.map(([x,y,u,v])=>[x.toPrecision(17),y.toPrecision(17),(u*factor).toPrecision(digits),(v*factor).toPrecision(digits)].join(',')).join('\n')+'\n';
  fs.writeFileSync(path.join(stage,'profile_raw_si.csv'),raw,{flag:'wx'});
  fs.writeFileSync(path.join(stage,'displacement_export.csv'),view,{flag:'wx'});
  const outputHashes={};
  for(const output of ['profile_raw_si.csv','displacement_export.csv','post_process_receipt.json']){
    outputHashes[output]=digest(path.join(stage,output));
  }
  fs.unlinkSync(stagedModel);
  const report={
    mode:'post_only',status:'EXPORTED',reused_solution:true,new_solver_runs:0,post_id:id,
    source_run_tag:plan.source.tag,source_root:cache.s,source_manifest_sha256:plan.source.manifest,
    source_checkpoint_path:path.join(cache.s,model),checkpoint_sha256:cache.modelHash,
    source_receipt_sha256:plan.source.receipt,upstream_fingerprint_sha256:cache.fingerprint,
    source_scope:'RAN_TWO_GRID_ESTIMATE',source_stage_evidence_sha256:cache.originalEvidence,
    stage_replayed_from_solution:'fine_cooling',other_stages:'coarse_cooling and fine_zeroload retained as historical evidence only',
    source_review_status_inherited:false,post_acceptance:'profile and original thresholds verified',
    ...cache.versions,export:cache.config,observations:checkValues,outputs_sha256:outputHashes,
  };
  save(path.join(stage,'post_receipt.json'),report);
  return report;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const [flag,from,pinFlag,pin,...rest]=process.argv.slice(2);
  const dry=rest[0]==='--check';
  const planFile=dry?rest[1]:rest[0];
  assert(flag==='--from'&&from==='post'&&pinFlag==='--trusted-manifest'&&planFile&&rest.length===(dry?2:1),'post.mjs --from post --trusted-manifest SHA256 [--check] PLAN.json');
  const plan=json(planFile);
  let cache;
  try{cache=check(plan,pin)}catch(err){
    if(err.code==='POST_OUTPUT_INVALID')console.error('POST_OUTPUT_INVALID / fix output path without re-solving: '+err.message);
    else console.error('FULL_SOLVE_REQUIRED / post reuse not authorized: '+err.message);
    process.exit(2);
  }
  try{outputDirectory(plan,cache)}catch(err){
    console.error('POST_OUTPUT_INVALID / fix output path without re-solving: '+err.message);
    process.exit(2);
  }
  const result=dry?{status:'ELIGIBLE_FOR_POST',output_path_checked:true,runtime_checked:false,upstream_fingerprint_sha256:cache.fingerprint}:publish(plan,cache,pin);
  console.log(JSON.stringify(result,null,2));
}
