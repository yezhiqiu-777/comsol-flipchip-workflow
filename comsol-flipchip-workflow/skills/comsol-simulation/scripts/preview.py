"""Read-only numeric CSV or selection audit preview; raw evidence is never rewritten."""
import re,sys,math,json,csv,statistics
from pathlib import Path
p=Path(sys.argv[1])
if p.suffix.lower()=='.csv':
    with p.open(encoding='utf-8-sig',newline='') as f:
        r=csv.reader(f)
        names=next(r)
        if len(names)!=len(set(names)): raise ValueError('duplicate columns')
        chosen=sys.argv[2:] or names
        data={k:[] for k in chosen}
        idx={k:names.index(k) for k in chosen}
        count=0
        for row in r:
            count+=1
            if len(row)!=len(names): raise ValueError('bad row '+str(count+1))
            for k,i in idx.items():
                try: v=float(row[i])
                except ValueError: continue
                if math.isfinite(v):data[k].append(v)
    out={'rows':count,'p95_method':'nearest rank','columns':{}}
    for k,a in data.items():
        stats={'numeric':len(a),'missing_or_non_numeric':count-len(a)}
        if a:
            stats.update(min=min(a),max=max(a),mean=statistics.fmean(a),
                p95=sorted(a)[math.ceil(.95*len(a))-1],
                first_to_last_relative=(a[-1]-a[0])/abs(a[0]) if a[0] and len(a)==count else None)
        out['columns'][k]=stats
    print(json.dumps(out,allow_nan=False,ensure_ascii=False,indent=2))
else:
    def fold(m):
        ids=list(map(int,re.findall(r'\d+',m[1])))
        if not ids:return 'entities=[]'
        parts=[]; start=end=ids[0]
        for x in ids[1:]+[None]:
            if x==end+1:end=x;continue
            parts.append(str(start) if start==end else f'{start}..{end}')
            start=end=x
        return 'entities=['+', '.join(parts)+f'] (count={len(ids)})'
    rows=[]
    for i,s in enumerate(p.read_text(encoding='utf-8-sig').splitlines(),1):
        if not s.strip():continue
        bad=bool(re.search(r'count\s*[:=]\s*0\b|entities\s*[:=]\s*\[\s*\]',s,re.I))
        s=re.sub(r'entities\s*=\s*\[([\d, \t]*)\]',fold,s,flags=re.I)
        rows.append((not bad,i,('!! EMPTY ' if bad else '')+f'[L{i}] '+s))
    for _,_,s in sorted(rows): print(s)
