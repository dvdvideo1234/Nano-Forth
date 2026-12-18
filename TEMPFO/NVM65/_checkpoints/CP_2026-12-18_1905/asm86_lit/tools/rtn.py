import json,sys,re,time
sys.path.insert(0,'/home/claude/c4f_run')
from dosrun import run
items=json.load(open('dis_npn.json'))
lines=[]; owner=[]
for k,(h,srcs,parts) in enumerate(items):
    for s in srcs: lines.append(s); owner.append(k)
pre=('-ASM\rONLY FORTH DEFINITIONS\r'+open('/tmp/npnpre.txt').read().replace('\n','\r')+'USING NPNL.SCR\r86 101 THRU\rONLY FORTH DEFINITIONS\r'
     ': .B BASE @ >R DECIMAL DUP IF 0 DO DUP I + C@ . LOOP ELSE DROP THEN DROP R> BASE ! ;\r'
     ': {{ CR ." [[" . ONLY FORTH ASM DECIMAL HERE ;\r'
     ': }} HERE OVER - 2DUP .B ." ]]" NIP NEGATE ALLOT PREVIOUS ;\r')
a,b=int(sys.argv[1]),int(sys.argv[2])
keys=pre+''.join('%d {{ %s }}\r'%(i,lines[i]) for i in range(a,min(b,len(lines))))
t=time.time()
o,d=run('/tmp/f1/FORTH.COM',keys,'/tmp/f1',maxins=4000000000)
res={}
for m in re.finditer(r'\[\[(\d+)\s+([\d ]*?)\s*\]\]',o.replace('\r',' ').replace('\n',' ')):
    res[int(m.group(1))]=bytes(int(x) for x in m.group(2).split()).hex()
json.dump(res,open('rtn_%d.json'%a,'w')); open('rtn_%d.txt'%a,'w').write(o)
print(a,b,'резултати:',len(res),'от',min(b,len(lines))-a,'време %.0fs'%(time.time()-t),'чака:',d.waiting,d.unimpl[:2])
