# -*- coding: cp1251 -*-
# Р”РёРЅР°РјРёС‡РµРЅ РїСЂРѕС„РёР» РЅР° СЃРµРіР°С€РЅРёСЏ NVM: Р±СЂРѕР№ РёР·РїСЉР»РЅРµРЅРёСЏ РЅР° РІСЃСЏРєР° РєРѕРјР°РЅРґР°, СЂР°Р·С€РёСЂРµРЅРёРµ Рё РїРѕР»РµРІРѕ СЃСЉР±РёС‚РёРµ,
# РїР»СЋСЃ СЂР°Р±РѕС‚Р° (РїСЂРѕС‡РµС‚РµРЅРё/Р·Р°РїРёСЃР°РЅРё Р±Р°Р№С‚РѕРІРµ, СЃС‚СЉРїРєРё) РЅР° С†РёРєР»РёС‡РЅРёС‚Рµ СЂР°Р·С€РёСЂРµРЅРёСЏ
import sys, os, collections as C, json
import os, sys
HERE=os.path.dirname(os.path.abspath(__file__))
D=os.path.abspath(os.environ.get('NVM65') or os.path.join(HERE,'..','new6502_2026-12-18')); sys.path.insert(0,D); os.chdir(D)
import nvm, nibforth, host, asm6502
NM={1:'+2/',2:'DROP',3:'NAND',5:'XOR',6:'DUP',7:'R>',9:'!R+',10:'>R',11:'@R+',13:'XR',14:'1+',15:'RDROP'}
EX={0:'PARS',1:'MEM=',2:'CMOVE>',3:'CMOVE',4:'A@',5:'A!',6:'EX',7:'U<',8:'FIND',9:'1-',10:'K',11:'C!R+',12:'C@R+',13:'+*',14:'R2@',15:'-/'}
IDI={('>R','@R+','RDROP'):'@',('>R','!R+','RDROP'):'!',('>R','C@R+','RDROP'):'C@',('>R','C!R+','RDROP'):'C!',
     ('>R','XR','R>'):'SWAP',('>R','DUP','XR','R>'):'OVER',('+2/','DROP'):'+',('R>','DUP','>R'):'R@',('>R','@R+','R>','DROP'):'@',('>R','!R+','R>','DROP'):'!'}
class T(nvm.NVM):
    def __init__(s,*a,**k):
        super().__init__(*a,**k); s.N=C.Counter(); s.W=C.Counter(); s.inext=None; s.buf=[]
    def tok(s,t):                       # поток от примитиви: идиомите се броят отделно, останалите поединично
        b=s.buf; b.append(t)
        for L in (4,3,2):
            if len(b)>=L and tuple(b[-L:]) in IDI:
                s.N['['+IDI[tuple(b[-L:])]+']']+=1; del b[-L:]; return
        if len(b)>4: s.N[b.pop(0)]+=1
    def brk(s):
        for t in s.buf: s.N[t]+=1
        s.buf=[]
    def rb(s,a):
        if s.inext is not None: s.W[s.inext+' rd']+=1
        return nvm.NVM.rb(s,a)
    def wb(s,a,v):
        if s.inext is not None: s.W[s.inext+' wr']+=1
        return nvm.NVM.wb(s,a,v)
    def ext(s,i):
        nm=EX[i]; s.tok(nm)
        if nm in ('+*','-/'): s.W[nm+' steps']+=s.ds[-1]&31
        if nm in ('PARS','MEM=','CMOVE','CMOVE>','FIND'): s.inext=nm
        if nm=='FIND':
            r=s.ds[-1]; sa=s.ds[-3]; rh=r>>8; n=r&0x7F
            tok=bytes(nvm.NVM.rb(s,sa+1+i) for i in range(nvm.NVM.rb(s,sa))).decode('latin1') if (rh==255 or (rh==0 and n==0)) else None
            e0=s.W['FIND ent']; l0=s.W['FIND lenok']; c0=s.W['FIND cmp']
            s.cfind(); ok=s.ds[-1]!=0 and not (rh==255 and s.ds[-1]==2)
            cat='typed' if tok is None else ('skip' if rh not in (0,255) else ('num' if isnum(tok.rstrip('`')) else ('numstart' if tok[:1] in '-0123456789$%^#' else 'word')))
            k=cat+(' found' if ok else ' miss')
            s.W['FL '+k+' calls']+=1; s.W['FL '+k+' ent']+=s.W['FIND ent']-e0; s.W['FL '+k+' lenok']+=s.W['FIND lenok']-l0; s.W['FL '+k+' cmp']+=s.W['FIND cmp']-c0
            return
        try: return nvm.NVM.ext(s,i)
        finally: s.inext=None
    def step(s):
        c=nvm.NVM.rw(s,s.pc)
        if not c&1:
            s.brk()
            if c==s.biosxt: s.N['BIOS']+=1
            else: s.N['CALL']+=1
        else:
            cl=c-1
            for k in (3,2,1,0):
                o=(cl>>(4*k))&15
                if o in NM: s.tok(NM[o]); continue
                if o==0: s.brk(); s.N['JMP']+=1
                elif o==4: s.brk(); s.N['IF']+=1
                elif o==8: s.brk(); s.N['NEXT']+=1
                elif o==12:
                    w=4*k-1; f=nvm.sx((cl&((1<<(4*k))-1))>>1,w) if k else 0
                    if f==0: s.N['EXIT']+=1
                    elif not ((-4 if k==1 else -13)<=f<=3): s.brk(); s.N['LIT']+=1
                break
        nvm.NVM.step(s)
def isnum(t):
    u=t[1:] if t[:1]=='-' and len(t)>1 else t
    try:
        if u[:1]=='$': int(u[1:],16); return len(u)>1
        if u[:1]=='%': int(u[1:],2); return len(u)>1
        if u[:1]=='#': int(u[1:],10); return len(u)>1
        if u[:1]=='^': return len(u)==2
        int(u,10); return True
    except ValueError: return False
def cfind(s):
    ds=s.ds; r=ds.pop(); a=ds.pop(); sa=ds.pop(); rh=r>>8; rl=r&255; W=s.W; rb=lambda x: nvm.NVM.rb(s,x)
    def nxt(a): W['FIND ent']+=1; return (a+1+(rb(a)&7)+(rb(a)>>3))&0xFFFF
    def eq(p,q,n):
        for i in range(n):
            W['FIND cmp']+=1
            if rb(p+i)!=rb(q+i): return False
        return True
    def byname(a,key):
        while True:
            h=rb(a)
            if h==0: s.A=a; return a,False
            n=h&7
            if n==rb(key):
                W['FIND lenok']+=1
                if eq(a+1,key+1,n): s.A=(a+1+n)&0xFFFF; return a,True
            a=nxt(a)
    def out(h,ok,f=1,nf=0):
        if ok: ds.append(h); ds.append(f)
        else: ds.append(sa); ds.append(nf)
    if rh==255:
        if rb(a)==0: s.A=a; return out(0,False,1,2)
        a=nxt(a)
        c=rb(sa); nvm.NVM.wb(s,sa,c+1); h,ok=byname(a,sa); nvm.NVM.wb(s,sa,c)
        if ok: return out(h,True,1)
        h,ok=byname(a,sa); return out(h,ok,3,2)
    if rh:
        k=0
        while k<rh and rb(a): a=nxt(a); k+=1
        s.A=a; ds.append((sa+k)&0xFFFF); ds.append(2 if rb(a)==0 else 0); return
    typ=((rl<<3)&255) if rl&0x80 else 0; n=rl&0x7F
    if n==0:
        h,ok=byname(a,sa); return out(h,ok)
    if n<3: key=[sa&255,sa>>8]
    elif n<5: x=ds.pop(); key=[sa&255,sa>>8,x&255,x>>8]
    else: key=[rb(sa+i) for i in range(n)]
    while True:
        h=rb(a)
        if h==0: s.A=a; return out(0,False)
        L=h&7; S=h>>3
        if (not typ or (h&0xF8)==typ) and S>=n:
            W['FIND lenok']+=1
            if all(inc(W) and rb(a+1+L+i)==key[i] for i in range(n)):
                s.A=(a+1+L)&0xFFFF; return out(a,True)
        a=nxt(a)
T.cfind=cfind
def inc(W): W['FIND cmp']+=1; return True
def run(n):
    try:
        while n.steps<400_000_000: n.step()
    except host.Done: pass
    return n
def xcomp():
    src=open('N65FORTH.src',encoding='cp1251').read(); org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
    kern=open('kernel.f',encoding='cp1251').read()
    hx=nibforth.build(kern,base=0x3000,strip=False)
    vms=''.join('$%X VMSYM %s\n'%(v,k.upper()) for k,v in sorted(sym.items()))
    L1=lambda s: s.encode('cp1251').decode('latin1')
    files={'XCOMP.F':L1(open('XCOMP.F',encoding='cp1251').read()),'VMSYMS.F':vms,'KT.F':L1(kern)}
    mem=bytearray(65536); img=hx.image(); mem[hx.base:hx.base+len(img)]=img
    h=host.Host(mem,'LOAD XCOMP.F\nLOAD VMSYMS.F\nXCOMP KT.F\nXIMAGE SAVE OUT.BIN\n',files); hx.vmsyms()
    n=T(mem,bios=h.bios,biosxt=hx.vmsym['bios'],native=nvm.natives(hx)); n.rs=[0xFFFE]; n.pc=hx.base
    run(n); n.brk(); assert len(h.wfiles['OUT.BIN'])>6000
    return n
B=[('Sieve','BSIEVE',1899),('fib(20)','BFIB',6765),('bubble','BBUB',201),('Queens','BQ',92),('Hanoi','BH',16383)]
def bench():
    SRC=open(os.environ.get('BENCH') or os.path.join(HERE,'..','bench','bench.f'),encoding='cp1251').read()
    src=open('N65FORTH.src',encoding='cp1251').read(); org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
    x=nibforth.build(open('kernel.f',encoding='cp1251').read()+'\n'+SRC,base=sym['forth']); x.vmsyms()
    R={}
    for nm,w,exp in B:
        out=[]
        for t in (w,w+' '+w):
            mem=bytearray(65536); img=x.image(); mem[x.base:x.base+len(img)]=img
            h=host.Host(mem,t+'\n'); n=T(mem,bios=h.bios,biosxt=x.vmsym['bios'],native=nvm.natives(x)); n.rs=[0xFFFE]; n.pc=x.base
            run(n); n.brk(); assert mem[0x5FF0]|mem[0x5FF1]<<8==exp; out.append(n)
        R[nm]=dict(N=dict(out[1].N-out[0].N),W=dict(out[1].W-out[0].W))
    return R
if __name__=='__main__':
    R=bench(); n=xcomp(); R['Кроскомпилация']=dict(N=dict(n.N),W=dict(n.W))
    json.dump(R,open(os.path.join(HERE,'trace.json'),'w',encoding='cp1251'),ensure_ascii=False,indent=1)
    for k,v in R.items(): print(k,sorted(v['N'].items(),key=lambda x:-x[1])[:40],v['W'])
