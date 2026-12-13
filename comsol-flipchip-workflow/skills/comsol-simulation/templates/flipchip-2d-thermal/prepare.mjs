import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {createHash,randomBytes} from 'node:crypto';
import {pathToFileURL} from 'node:url';
export const here=import.meta.dirname;
export const digest=f=>createHash('sha256').update(fs.readFileSync(f)).digest('hex');
export const read=f=>fs.readFileSync(f,'utf8').replace(/^\uFEFF/,'');
export const save=(f,data)=>fs.writeFileSync(f,JSON.stringify(data,null,2)+'\n',{flag:'wx'});
const exact=(obj,keys)=>assert.deepEqual(Object.keys(obj).sort(),keys.sort(),'unknown or missing case key');
export function parseCase(raw,baseline){
  // No free text objects or expressions: reject duplicate/escaped keys before JSON decoding.
  assert(!raw.includes('\\'),'escape characters forbidden');const keys=[...raw.matchAll(/"([^"]+)"\s*:/g)].map(m=>m[1]);
  assert.equal(new Set(keys).size,keys.length,'duplicate keys');
  const c=JSON.parse(raw);
  exact(c,baseline?['case_id','geometry']:['case_id','geometry','extends']);
  assert(/^[a-z][a-z0-9_]{0,47}$/.test(c.case_id)&&typeof c.case_id==='string');
  if(!baseline)assert(c.extends==='baseline.json'&&c.case_id!=='baseline','single-level baseline only');
  exact(c.geometry,['substrate_thickness']);
  const length=c.geometry.substrate_thickness;
  assert(typeof length==='string'&&/^0\.\d{1,6}\[mm\]$/.test(length),'explicit mm required');
  const H=Number(length.slice(0,-4));
  assert(H>=.4&&H<=.6,'out of scope, new specification and review required');
  if(baseline)assert(H===.4&&c.case_id==='baseline','changed baseline');
  const round=x=>Number(x.toFixed(9));
  return {case_id:c.case_id,H,bottom:round(H+.12),top:round(H+.32),sample:round(H+.22),total:round(10*H+2.56)};
}
export function prepare(input,dir){
  const baseline=path.join(here,'cases/baseline.json');
  parseCase(read(baseline),true);
  const d=parseCase(read(input),fs.realpathSync(input)===fs.realpathSync(baseline));
  const root=path.resolve(dir);
  const driveRe=new RegExp('^'+(process.env.P1_WORK_DRIVE||'[D-Z]')+':\\\\','i');assert(driveRe.test(root)&&!/[\s']/.test(root),'use an isolated non-system drive path (or set P1_WORK_DRIVE) without spaces or quotes');
  assert(!fs.existsSync(root),'only fresh output directories');
  const rules=JSON.parse(read(path.join(here,'specs/thresholds.json')));
  assert(rules.floor_um===.05&&rules.relative===.05&&rules.zero_um===.001&&rules.level===3&&rules.residual_limit===1e-9);
  fs.mkdirSync(root);const dst=k=>path.join(root,k);
  for(const k of ['src','specs','evidence/pack01','reports'])fs.mkdirSync(dst(k),{recursive:true});
  for(const k of ['src','specs'])for(const name of fs.readdirSync(path.join(here,k))){
    if(name!=='thresholds.json')fs.copyFileSync(path.join(here,k,name),dst(k+'/'+name),fs.constants.COPYFILE_EXCL);
  }
  fs.copyFileSync(input,dst('specs/input.json'));fs.copyFileSync(baseline,dst('specs/baseline.json'));
  save(dst('specs/resolved.json'),d);
  rules.frozen={};
  for(const k of ['src','specs'])for(const name of fs.readdirSync(dst(k)))rules.frozen[k+'/'+name]=digest(dst(k+'/'+name));
  fs.writeFileSync(dst('evidence/pack01/choices_delta.md'),[
    '# '+d.case_id+' · P1-B 全量独立求解',
    '仅改变基板厚度 H='+d.H+' mm，对应基准 0.4 mm。未使用旧解。基板单侧固定破坏对称性，保留二维全截面、五个离散焊点和六段底填。全粘结、线弹性、均匀温降、平面应力，未仿真塑性、蠕变及三维效应。',
    '夹持长度 '+d.H+' mm，硅中线 '+d.sample+' mm，截面力积分按界面分段。保持原网格、加载顺序、容差、稳定项与两档/零载判据。附加检查实际日志 LinRes ≤ 1e-9，仅作运行回归，不修改求解器。无截面力独立阈值，禁止提升至 L4。'
  ].join('\n\n')+'\n');
  rules.frozen['evidence/pack01/choices_delta.md']=digest(dst('evidence/pack01/choices_delta.md'));
  save(dst('specs/thresholds.json'),rules);
  const ticket={tag:randomBytes(8).toString('hex'),policy:digest(dst('specs/thresholds.json')),case:d,template_policy:digest(path.join(here,'specs/thresholds.json'))};
  save(dst('reports/launch.json'),ticket);
  return ticket;
}
if(process.argv[1]&&import.meta.url===pathToFileURL(process.argv[1]).href){
  const [input,dir,...rest]=process.argv.slice(2);
  assert(input&&dir&&!rest.length,'node prepare.mjs CASE.json NEW_DIR');
  console.log(JSON.stringify(prepare(input,dir)));
}
