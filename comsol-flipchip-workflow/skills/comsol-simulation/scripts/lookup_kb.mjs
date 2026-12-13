import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import {createInterface} from 'node:readline';
const query=process.argv.slice(2).map(x=>x.toLowerCase().trim()).filter(x=>x.length>=2);
if(!query.length)throw Error('supply API name or error keyword');
const file=process.env.COMSOL_API_KB||path.join(os.homedir(),'.agents','_shared-memory','comsol-api-kb.md');
let active=false,n=0,size=0;
for await (const l of createInterface({input:fs.createReadStream(file),crlfDelay:Infinity})){
  if(l.startsWith('## ')){
    if(n>=3)break;
    active=query.some(k=>l.toLowerCase().includes(k));
    if(active)n++;
  }
  if(active){if((size+=l.length)>2400){console.log('…');break}console.log(l)}
}
if(!n)console.log('无匹配记录，按安装版本核对。');
