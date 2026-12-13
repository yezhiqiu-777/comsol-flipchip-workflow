// node summarize_log.mjs FILE [--exit N | -- executable arg ...]
// Wrapper owns a new, exclusive combined console capture. Never use solver.log as capture.
import fs from 'node:fs';
import {spawn} from 'node:child_process';
import {createInterface} from 'node:readline';
import {once} from 'node:events';
const [file, mode, ...args] = process.argv.slice(2);
if (!file || mode && !['--','--exit'].includes(mode)) throw Error('FILE [--exit N | -- EXE ARG...]');
let code = null;
if (mode==='--') {
  if(!args.length) throw Error('missing executable');
  const fd=fs.openSync(file,'wx');
  try {
    const child=spawn(args[0],args.slice(1),{stdio:['ignore',fd,fd],shell:false,windowsHide:true});
    const [status]=await once(child,'close');
    code=status??1;
  } finally {fs.closeSync(fd)}
} else if(mode==='--exit'){
  if(args.length!==1 || !/^-?\d+$/.test(args[0])) throw Error('invalid exit code');
  code=Number(args[0]);
}
let n=0, errors=0, warnings=0, iterations=0;
const important=[], first=[], last=[], tail=[], info=[], warn=new Map(), head=[];
function ring(a,x,k){a.push(x);if(a.length>k)a.shift()}
for await (const line of createInterface({input:fs.createReadStream(file),crlfDelay:Infinity})){
  n++;
  const s=line.trim();
  if(!s)continue;
  const x=[n,s.length>600?s.slice(0,450)+' … '+s.slice(-120):s];
  ring(tail,x,40);
  if(/(?:\berror\b|caused by:|exception\b|错误|出错|未收敛|失败|failed to converge)/i.test(s) && !/^(?:0 errors?|errors?:\s*0)\b/i.test(s)){
    errors++; if(important.length<40)important.push(x);continue;
  }
  if(/src[\\/].*\.m\b|^出错|\.m[:(]\d+|^Error in /i.test(s)){if(important.length<40)important.push(x);continue}
  if(/\bwarn(?:ing)?\b|警告/i.test(s)){
    warnings++;const key=s.replace(/\s+/g,' ').slice(0,200);
    if(!warn.has(key)&&warn.size<20)warn.set(key,{x,count:0});
    if(warn.has(key))warn.get(key).count++;
    continue;
  }
  if(/当前进度|^\s*[-= ]*\d+\s*%|^Memory:\s*\d+\/|^\s*at\s+[\w.]+\(/i.test(s))continue;
  if(/^\d+\s+[-+.\deE]+(?:\s+[-+.\deE]+){2,}/.test(s)){
    iterations++;if(first.length<3)first.push(x);ring(last,x,10);
  } else if(/DOF|degrees of freedom|自由度|物理内存|内存峰值|memory|容差|toleran|^===|^iter\b|收敛|求解时间|converged|exit.code|LAUNCHER_DONE|solver.*-->|求解器.*-->/i.test(s))ring(info,x,45);
  else if(head.length<5)head.push(x);
}
const failed=errors>0 || (code!==null && code!==0);
const rows=new Map();
const add=(a,cap=78)=>{for(const [i,s] of a)if(rows.size<cap&&!rows.has(i))rows.set(i,s)};
add(important,failed?38:50);
if(failed)add(tail);
add([...warn.values()].map(({x:[i,s],count})=>[i,'[×'+count+'] '+s]));
add(first);add(last);add(info);add(head);
console.log('lines='+n+' exit='+(code??'unknown')+' errors='+errors+' warnings='+warnings+' iterations='+iterations+' preview='+rows.size+' raw='+file);
if(errors>important.length || warnings>0 && warn.size>=20 || rows.size>=78) console.log('预览达到上限，请按行号回查原始日志，不能据摘要判通过。');
for(const [i,s] of [...rows].sort((a,b)=>a[0]-b[0]))console.log('[L'+i+'] '+s);
if(code!==null)process.exitCode=code;
