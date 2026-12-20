# -*- coding: cp1251 -*-
import json, sys
import os, sys
HERE=os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from isa import OP,FLD,CALLC,EXITC
T=json.load(open(os.path.join(HERE,'trace.json'),encoding='cp1251')); COST=json.load(open(os.path.join(HERE,'cost.json'),encoding='cp1251'))
CUR="+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR 1+ RDROP".split()
IDI={'[@]':'@','[!]':'!','[C@]':'C@','[C!]':'C!','[SWAP]':'SWAP','[OVER]':'OVER','[+]':'+','[R@]':'R@'}
IDIB={'@':6,'!':6,'C@':5.5,'C!':5.5,'SWAP':3.75,'OVER':5,'+':2.5,'R@':3.75}     # сегашната цена на идиомите
EXT1={'1-','K','C!R+','C@R+','R2@','+*','-/'}                                       # разширения с 1 нибъл поле
COMMON={'CALL':CALLC,'BIOS':CALLC,'EXIT':EXITC,'JMP':FLD,'IF':FLD,'NEXT':FLD,'LIT':FLD}
def base(N,W,hwfind=True):
    t=0
    for k,n in N.items():
        if k in COMMON: t+=n*COMMON[k]
        elif k in IDI: t+=n*IDIB[IDI[k]]
        elif k in CUR: t+=n*(OP+(1 if k in ('@R+','!R+') else 0))
        else: t+=n*((1.5 if k in EXT1 else 1.75)+(1 if k in ('C@R+','C!R+') else 0))
    t+=sum(W.get(k,0) for k in ('CMOVE rd','CMOVE wr','CMOVE> rd','CMOVE> wr','PARS rd','+* steps','-/ steps'))
    t+=W.get('FIND ent',0)+W.get('FIND lenok',0)+2*W.get('FIND cmp',0)
    return t
def var(c,N,W,hwfind):
    t=0; part={}
    for k,n in N.items():
        if k in COMMON: x=n*COMMON[k]
        elif k in IDI: x=n*c[IDI[k]]
        elif k in ('CMOVE','CMOVE>'): x=n*c[k][0]+W.get(k+' rd',0)*c[k][1]
        elif k in ('+*','-/'): x=n*c[k][0]+W.get(k+' steps',0)*c[k][1]
        elif k=='PARS': x=n*20+W.get('PARS rd',0)*c['SCAN']
        elif k=='FIND':
            x=(n*1.75+W.get('FIND ent',0)+W.get('FIND lenok',0)+2*W.get('FIND cmp',0)) if hwfind else \
              (n*20+W.get('FIND ent',0)*c['ENT']+W.get('FIND lenok',0)*c['MEM='][0]+W.get('FIND cmp',0)*c['MEM='][1])
        else: x=n*c[k]
        t+=x; part[k]=x
    return t,part
R={}
for wl,v in T.items():
    N,W=v['N'],v['W']; b=base(N,W); R[wl]={'сега':b}
    for vn,c in COST.items():
        R[wl][vn+' | FIND хард.']=var(c,N,W,True)[0]
        R[wl][vn+' | FIND емул.']=var(c,N,W,False)[0]
json.dump(R,open(os.path.join(HERE,'total.json'),'w',encoding='cp1251'),ensure_ascii=False,indent=1)
names=list(COST)
print('%-16s %11s'%('','сега')+''.join('%14s'%n[:1] for n in names))
for wl,r in R.items():
    print('%-16s %11.0f'%(wl,r['сега'])+''.join('%14s'%('%.2fx'%(r[n+' | FIND хард.']/r['сега'])) for n in names))
    if wl.startswith('Крос'):
        print('%-16s %11s'%('  FIND емул.','')+''.join('%14s'%('%.2fx'%(r[n+' | FIND емул.']/r['сега'])) for n in names))
# кои примитиви поскъпват най-много в кроскомпилацията
for vn,c in COST.items():
    N,W=T['Кроскомпилация']['N'],T['Кроскомпилация']['W']
    _,p=var(c,N,W,False); bp={}
    top=sorted(p.items(),key=lambda x:-x[1])[:8]
    print(vn[:1],' '.join('%s=%.1fM'%(k,x/1e6) for k,x in top))
