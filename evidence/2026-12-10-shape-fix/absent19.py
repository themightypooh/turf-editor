import json, os, glob, sys
ac='library/area-cache'
names=json.load(open(f'{ac}/names.json')); mids=json.load(open(f'{ac}/model_ids.json'))
want=set(sys.argv[1:])
def cache(res): 
    off=res.split('@')[1].split('#')[0]
    return os.path.isfile(f'build/map/cache/{off}.tmc')
hits={}
for f in glob.glob(f'{ac}/blocks/*.jsonl'):
    for line in open(f):
        if not line.strip(): continue
        r=json.loads(line); n=names.get(str(r['archetype']))
        if n is None: continue
        if (want and n in want) or (not want and n.endswith('_hd')):
            hits.setdefault(n,[]).append((r['position'],r['resource']))
for n,v in sorted(hits.items()):
    m=mids.get(n)
    ok = cache(m) if m else None
    if want or not ok:
        print(n, m, 'cache' if ok else 'ABSENT', len(v), [round(c) for c in v[0][0]])
