// Build a compact index from verified evidence only. No solver, no activation of another chat.
import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {digest,read} from './prepare.mjs';
import {verify} from './verify.mjs';
const [op,dir,tag,pin,receipt,...extra]=process.argv.slice(2);
assert(['create','check'].includes(op)&&receipt&&!extra.length,'handoff.mjs create|check ROOT TAG POLICY RECEIPT');
const root=path.resolve(dir), f=k=>path.join(root,k);
const r=verify(root,tag,pin,receipt);
const {case_id:id,H_mm:H,sample_y_mm:y,chords_um:c,run_tag:run}=r;
const result=JSON.parse(read(f('reports/regression.json')));
assert.deepEqual(result,r,'regression report differs from current evidence');
const roadmap=read(f('ROADMAP.md'));
assert(roadmap.includes(run)&&roadmap.includes(id)&&roadmap.includes(r.ceiling),'roadmap does not identify this run');
const refs=['ROADMAP.md','specs/case.md','specs/input.json','specs/thresholds.json','src/run_pack01.m','evidence/pack01/manifest.sha256','runs/pack01/process_receipt.json','reports/regression.json'];
const m=JSON.parse(read(f('evidence/pack01/meta.json')));
const summary=[
 '# 阶段交接 · '+id+' / '+run,
 '合成二维倒装芯片，基板 H='+H+' mm，夹持 x=0 全左边，硅中线 y='+y+' mm。除基板厚度外沿用原输入。禁改材料、物理、网格、温度、阈值和审查程序，禁止复用旧解。',
 m.comsol_version+' / MATLAB '+m.matlab_version+'。求解状态 L3 / '+r.ceiling+'。粗、细、零载弦高依次为 '+[c.coarse_cooling,c.fine_cooling,c.fine_zeroload].join('、')+' µm。',
 '两档差 '+r.delta_um+' µm，上限 '+r.limit_um+' µm。零载上限 0.001 µm。'+(H===.4?'原基准 161 点最大位移分量差 '+r.baseline_profile_max_error_um+' µm。':'变厚工况以本次两档和零载检查验收，不继承原基准位移。'),
 '预检与模板回归通过。截面力无独立阈值，未完成完整数值验证、三网格验证或物理校核。独立审查结论须查路线图及相应报告，不能从预检状态推断。严禁升级为 L4。',
 '回执记录本次进程已退出。启动下一项前核对实际现场和最新路线图，不自动重跑。原始日志、参数、图像及变更说明见 evidence/pack01/，失败记录与当前待办见 ROADMAP.md。',
 '## 续接核验 · SHA-256',
 ...refs.map(k=>'- '+k+'  '+digest(f(k)))
].join('\n\n')+'\n';
if(op==='create')fs.writeFileSync(f('HANDOFF.md'),summary,{flag:'wx'});
else assert.equal(read(f('HANDOFF.md')).replaceAll('\r\n','\n'),summary,'stale or modified handoff, reconcile before continuing');
console.log('HANDOFF '+op+' OK '+id+' '+run);
