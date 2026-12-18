import sys,json,re,subprocess
sys.path.insert(0,'.'); sys.path.insert(0,'/home/claude/c4f_run')
from suite import S
from dosrun import run
pre=': .B BASE @ >R DECIMAL DUP IF 0 DO DUP I + C@ . LOOP ELSE DROP THEN DROP R> BASE ! ;\r'
lines=[pre]
for i,(n,p) in enumerate(S):
    if p is None: continue
    lines.append('ONLY FORTH ASM DECIMAL .( [[%d ) HERE %s HERE OVER - .B .( ]] ) PREVIOUS\r'%(i,p))
o,d=run('/tmp/f1/FORTH.COM',''.join(lines),'/tmp/f1',maxins=200000000)
open('glv_out.txt','w').write(o)
res={}
for m in re.finditer(r'\[\[(\d+)\s*\)?\s*([\d ]*?)\s*\]\]',o.replace('\r',' ').replace('\n',' ')):
    res[int(m.group(1))]=bytes(int(x) for x in m.group(2).split())
json.dump({k:v.hex() for k,v in res.items()},open('glv_res.json','w'))
print(len(res),'резултата; неподдържани:',d.unimpl[:3],'чака:',d.waiting)
