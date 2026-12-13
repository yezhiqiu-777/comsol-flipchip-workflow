// Called by the launcher after the owned solver and MATLAB process have exited.
import fs from 'node:fs';
import assert from 'node:assert/strict';
import path from 'node:path';
const [root,tag]=process.argv.slice(2), ev=path.join(root,'evidence/pack01');
const read=name=>fs.readFileSync(path.join(ev,name),'utf8').replace(/^\uFEFF/,'');
const json=name=>JSON.parse(read(name));
const write=(name,data)=>fs.writeFileSync(path.join(ev,name),JSON.stringify(data,null,2)+'\n');
const r=json('execution_receipt.json'),m=json('meta.json'),b=json('balance_check.json');
assert.equal(m.run_tag,tag);assert.equal(r.run_tag,tag);assert.equal(r.error,null);
assert.equal(r.processes.matlab_exit_code,0);assert.equal(r.processes.matlab_timed_out,false);
assert.equal(r.processes.mphserver_alive_after_cleanup,false);assert.equal(r.processes.matlab_alive_after_cleanup,false);
const residuals={};
for(const key of ['coarse','zeroload','fine']){
  const log=read('solver_'+key+'.log'),rows=log.split(/\r?\n/);
  const header=rows.findLastIndex(l=>/\bLinRes\s*$/.test(l));
  assert(header>=0,'missing LinRes');
  const vals=rows.slice(header+1).filter(l=>/^\s*\d+\s+[-.\d]/.test(l)).map(l=>Number(l.trim().split(/\s+/).at(-1)));
  assert(vals.length&&vals.every(v=>Number.isFinite(v)&&v>=0),'invalid LinRes');
  residuals[key]=vals.at(-1);
}
assert.equal(m.exit_code,null);
m.exit_code=r.processes.matlab_exit_code;
Object.assign(b,{run_tag:tag,reached:b.temperature_change_K,residual:Math.max(...Object.values(residuals)),linres:residuals,
 observables:{chord_um:b.fine_cooling.signed_chord_um,zero_um:b.zero_load_consistency.signed_chord_um,delta_um:b.two_mesh_comparison.chord_diff_abs_um}});
write('meta.json',m);write('balance_check.json',b);
