# -*- coding: cp1251 -*-
import json, sys
import os, sys
HERE=os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from isa import OP,FLD,CALLC,EXITC
exec(open(os.path.join(HERE,'total.py'),encoding='cp1251').read().split('R={}')[0])
NUMTRY=40     # цена на неуспешен опит за число преди FIND (дума, която започва с цифра)
def var2(c,N,W,mode):
    t=0
    for k,n in N.items():
        if k in COMMON: x=n*c.get('FIELD',{}).get(k,COMMON[k])
        elif k in IDI: x=n*c[IDI[k]]
        elif k in ('CMOVE','CMOVE>'): x=n*c[k][0]+W.get(k+' rd',0)*c[k][1]
        elif k in ('+*','-/'): x=n*c[k][0]+W.get(k+' steps',0)*c[k][1]
        elif k=='PARS': x=n*20+W.get('PARS rd',0)*c['SCAN']
        elif k=='FIND':
            ent,lo,cm,calls=W.get('FIND ent',0),W.get('FIND lenok',0),W.get('FIND cmp',0),n
            if mode>=3:
                ent-=W.get('FL num miss ent',0); lo-=W.get('FL num miss lenok',0); cm-=W.get('FL num miss cmp',0); calls-=W.get('FL num miss calls',0)
            if mode==0: x=calls*1.75+ent+lo+2*cm
            else: x=calls*20+ent*c['ENT' if mode==1 else 'ENT2']+lo*c['MEM='][0]+cm*c['MEM='][1]
            if mode>=3: x+=NUMTRY*(W.get('FL numstart found calls',0)+W.get('FL numstart miss calls',0))
        else: x=n*c[k]
        t+=x
    return t
MODES=['FIND хардуерно','FIND емул., стар речник','FIND емул., нов речник','нов речник + числата първо']
OUT={}
for wl,v in T.items():
    N,W=v['N'],v['W']; b=base(N,W); OUT[wl]={'сега':b}
    for vn,c in COST.items():
        for m,mn in enumerate(MODES): OUT[wl][vn+' | '+mn]=var2(c,N,W,m)
json.dump(OUT,open(os.path.join(HERE,'total2.json'),'w',encoding='cp1251'),ensure_ascii=False,indent=1)
sel=[n for n in COST if n[:1] in 'АГ' and ('XA без XR' not in n and 'XA без XOR' not in n)]
print('сега:',{k:round(v['сега']) for k,v in OUT.items()})
for n in sel:
    print(n)
    for wl,r in OUT.items():
        if wl=='Кроскомпилация':
            print('   %-16s'%wl+''.join('%9.2f'%(r[n+' | '+m]/r['сега']) for m in MODES))
        else: print('   %-16s%9.2f'%(wl,r[n+' | '+MODES[0]]/r['сега']))
