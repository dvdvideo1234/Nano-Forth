# -*- coding: cp1251 -*-
import random, json, sys, collections as C
import os, sys
HERE=os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from isa import *
from variants import VARS, S
CUR="+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR 1+ RDROP"
IDI={'[@]':'@','[!]':'!','[C@]':'C@','[C!]':'C!','[SWAP]':'SWAP','[OVER]':'OVER','[+]':'+','[R@]':'R@'}
IDISEQ={'@':">R @R+ R> DROP",'!':">R !R+ R> DROP",'C@':">R C@R+ RDROP",'C!':">R C!R+ RDROP",'SWAP':">R XR R>",'OVER':">R DUP XR R>",'+':"+2/ DROP",'R@':"R> DUP >R"}
SIMPLE=S(CUR)+S("1- A@ A! U< K R2@ C!R+ C@R+")+list(IDISEQ)
LOOPS={'CMOVE':3,'CMOVE>':3,'MEM=':3,'+*':3,'-/':3}
rnd=random.Random(1)
def state(p,n=None):
    mem=bytearray(rnd.randrange(256) for _ in range(65536))
    ds=[rnd.randrange(65536) for _ in range(6)]; rs=[rnd.randrange(0x1000,0xE000) for _ in range(6)]
    if p in ('@','C@'): ds[-1]=rnd.randrange(0x1000,0xE000)
    if p in ('!','C!'): ds[-1]=rnd.randrange(0x1000,0xE000)
    if p in LOOPS:
        n=rnd.randrange(0,9) if n is None else n
        if p in ('+*','-/'): ds[-1]=n
        else:
            ds[-3]=rnd.randrange(0x1000,0x8000); ds[-2]=rnd.randrange(0x1000,0x8000)+ (0x10 if p=='CMOVE>' else 0); ds[-1]=n
            if p=='MEM=' and rnd.random()<0.6:      # често еднакви низове
                for q in range(n): mem[(ds[-2]+q)&M]=mem[(ds[-3]+q)&M]
    if p=='U<' and rnd.random()<0.3: ds[-1]=ds[-2]^rnd.choice([0,1])
    A=rnd.randrange(65536); mem[UA]=A&255; mem[UA+1]=A>>8
    return ds,rs,mem,A
def refrun(p,ds,rs,mem,A):
    if p in IDISEQ:
        v=VM(ds,rs,mem)
        for t in S(IDISEQ[p]): v.prim(t)
        return v.ds,v.rs,v.m,A
    return ref(p,ds,rs,mem,A)
def vrun(var,p,ds,rs,mem):
    vm=VM(ds,rs,mem); run(var,[p],vm); return vm
def check(var,p,N=60,n=None):
    cs=[]
    for _ in range(N):
        ds,rs,mem,A=state(p,n)
        d2,r2,m2,A2=refrun(p,ds,rs,mem,A)
        areg=getattr(var,'areg',False)
        if not areg: m2[UA]=A2&255; m2[UA+1]=A2>>8
        vm=VM(ds,rs,mem); vm.HA=A; run(var,[p],vm)
        if vm.ds!=d2 or vm.rs!=r2 or vm.m!=m2 or (areg and vm.HA!=A2):
            dif=[hex(i) for i in range(65536) if vm.m[i]!=m2[i]][:6]
            raise Exception('%s / %s: грешка\n вход ds=%s rs=%s\n очаквано ds=%s rs=%s\n получено ds=%s rs=%s mem %s'%(var.name,p,[hex(x) for x in ds],[hex(x) for x in rs],[hex(x) for x in d2],[hex(x) for x in r2],[hex(x) for x in vm.ds],[hex(x) for x in vm.rs],dif))
        cs.append(vm.cost)
    return sum(cs)/len(cs)
def seqcost(var,seq,ds,rs,mem):
    vm=VM(ds,rs,mem); run(var,S(seq),vm); return vm
def ent_check(var):
    cs=[]
    for _ in range(40):
        mem=bytearray(65536); a=rnd.randrange(0x1000,0x8000); L=rnd.randrange(1,8); Sx=rnd.randrange(0,32); h=L|Sx<<3
        mem[a]=h; k=(L+rnd.randrange(1,7))%8 or 9
        mem[UA]=0
        vm=VM([k],[a],mem); run(var,['ENT'],vm)
        assert vm.ds==[k] and vm.rs==[(a+1+L+Sx)&M], (var.name,'ENT',vm.ds,vm.rs,a,h)
        cs.append(vm.cost)
    return sum(cs)/len(cs)+FLD          # + скокът назад
def ent2_check(var):
    cs=[]
    for _ in range(40):
        mem=bytearray(65536); a=rnd.randrange(0x1000,0x8000); L=rnd.randrange(1,32); mem[a]=L; k=(L+rnd.randrange(1,30))%32 or 33
        vm=VM([k],[a],mem); vm.HA=7; run(var,['ENT2'],vm)
        assert vm.ds==[k] and vm.rs==[(a+1+L+4)&M], (var.name,'ENT2',vm.ds,vm.rs)
        cs.append(vm.cost)
    return sum(cs)/len(cs)+FLD
def scan_cost(var):
    mem=bytearray(65536); vm=VM([32],[0x2000],mem); mem[0x2000]=65; run(var,['SCAN'],vm); return vm.cost+FLD
COST={}
for var in VARS:
    c={}
    for p in SIMPLE:
        if p in var.NAT: c[p]=OP+(1 if p in ('@R+','!R+','@','!','C@','C!','C@R+','C!R+') else 0); continue
        c[p]=check(var,p)
    for p in LOOPS:
        c0=check(var,p,20,0); c8=check(var,p,20,8)
        c[p]=(c0,(c8-c0)/8)                   # цена = c0 + c1 * (байтове / стъпки)
    c['EX']=CALLC+EXITC+sum(OP if t in var.NAT else 0 for t in var.E.get('EX',('w',S("R> XR >R")))[1])
    # EX: R> XR >R (А,Г) / R> R> SWAP >R >R (Б,В) - цена без проверка (сменя pc)
    exs={'А':"R> XR >R",'Г':"R> XR >R"}.get(var.name[0],"R> R> SWAP >R >R")
    if 'без XR' in var.name: exs="R> R> SWAP >R >R"
    vm=VM([1,2,3],[5,6,7],bytearray(65536)); run(var,S(exs),vm); c['EX']=CALLC+EXITC+vm.cost
    c['ENT']=ent_check(var); c['SCAN']=scan_cost(var); c['ENT2']=ent2_check(var)
    c['FIELD']=getattr(var,'FIELD',{})
    COST[var.name]=c
    print(var.name, {k:(v if isinstance(v,dict) else round(v,2) if not isinstance(v,tuple) else tuple(round(x,2) for x in v)) for k,v in c.items()})
json.dump(COST,open(os.path.join(HERE,'cost.json'),'w',encoding='cp1251'),ensure_ascii=False,indent=1)
print('всички емулации минаха проверката')
