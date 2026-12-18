# -*- coding: cp1251 -*-
# Тактов модел на NVM65 като процесор (ниво на NVM): 1 такт на клетка, 1 на нибъл, +1 на достъп до паметта;
#   simple = без припокриване, (FIND) побайтово; lvl2_32 = преходите без CALL са скрити, 32-битова шина, хардуерен (FIND)
import sys, os, collections as C, bisect
D=os.environ.get('NVM65') or os.path.join(os.path.dirname(os.path.abspath(__file__)),'..','new6502_2026-12-18'); sys.path.insert(0,D)
import nvm, nibforth, host, asm6502
MEMOP={9,11}
MEMEXT={0,1,2,3,8,11,12}          # 9 = 1-, 14 = R2@ не ползват паметта
class HW(nvm.NVM):
    mem=0; counting=False; reads=None; prev=None; why=None; prevbusy=False
    def rb(s,a):
        if s.counting: s.mem+=1
        if s.reads is not None: s.reads.append(a&0xFFFF)
        return nvm.NVM.rb(s,a)
    def wb(s,a,v):
        if s.counting: s.mem+=1
        return nvm.NVM.wb(s,a,v)
    def rw(s,a):
        c=s.counting; s.counting=False; r=s.reads; s.reads=None; v=nvm.NVM.rw(s,a); s.counting=c; s.reads=r
        if c: s.mem+=1
        return v
    def ww(s,a,v):
        c=s.counting; s.counting=False; nvm.NVM.ww(s,a,v); s.counting=c
        if c: s.mem+=1
    def nxt(s,a): b=nvm.NVM.rb(s,a); return (a+1+(b&7)+(b>>3))&0xFFFF
    def ext(s,i):
        s.lastext=i
        if i in (13,15): T['+* -/ стъпки']+=s.ds[-1]&31
        if i!=8: return nvm.NVM.ext(s,i)
        # (FIND): софтуерно = всеки байт; хардуерно = 1 достъп на запис + 1 на всеки 2 сравнени байта от името/ключа
        t=s.ds[-2]; hdr=[]; a=t
        while nvm.NVM.rb(s,a): hdr.append(a); a=s.nxt(a)
        hdr.append(a); hs=set(hdr)
        s.reads=[]; m0=s.mem; nvm.NVM.ext(s,i); rd=s.reads; s.reads=None
        T['FIND софтуерно']+=s.mem-m0
        per=C.Counter(); visited=set()
        import bisect
        for x in rd:
            if x in hs: visited.add(x); continue
            j=bisect.bisect_right(hdr,x)-1
            if 0<=j<len(hdr)-1 and x<hdr[j+1]: per[hdr[j]]+=1
        hwc=len(visited)+sum((n+1)//2 for n in per.values())
        T['FIND хардуерно']+=hwc
    def step(s):
        pc=s.pc; c=nvm.NVM.rw(s,pc)
        seq = (s.prev is not None and pc==s.prev)
        if not (c&1):
            CALLS[c]+=1
            # 32-битова шина: клетката с CALL е 2-рата в 32-битовата дума и е дошла с предишната клетка ->
            # портът е свободен в последния нибъл на предишната клетка -> целта се чете тогава
            if seq and (pc&3)==2 and not s.prevbusy: T['CALL скрити при 32-битова шина']+=1       # следващата клетка подред -> може да е извлечена предварително
        T['клетки']+=1
        last=None; prevop=None; k_last=None; cl=0
        if c&1:
            cl=c-1; n=0; pad=0
            for k in (3,2,1,0):
                o=(cl>>(4*k))&15; n+=1; prevop=last; last=o; k_last=k
                if o in (0,4,8,12):
                    if o==0 and (cl&((1<<(4*k))-1))==0: pad=1
                    break
            T['нибли']+=n-pad
        s.lastext=None
        s.counting=True; m0=s.mem
        try: nvm.NVM.step(s)
        finally:
            s.counting=False
            d=s.mem-m0
            if s.lastext==8: d-= (d)          # (FIND) се брои отделно
            T['памет']+=d
        # извличане: без припокриване - винаги 1; с припокриване - 1 само ако не е подред,
        # или ако последният нибъл е ползвал паметта (един порт)
        T['извличане (просто)']+=1
        busy = (last in MEMOP) or (last==12 and s.lastext in MEMEXT)
        if not seq or busy: T['извличане (с припокриване)']+=1
        if not seq:
            T['извличания след преход']+=1
            T['след: '+(s.why or 'друго')]+=1
        elif busy: T['извличания при зает порт']+=1
        # защо следващата клетка няма да е подред
        if not (c&1): s.why='CALL'
        elif last==12 and s.lastext is None and (k_last==0 or (cl&((1<<(4*k_last))-1))==0):
            if k_last==3: s.why='RET (EXIT е 1-ви нибъл)'
            elif prevop in MEMOP: s.why='RET (предишният нибъл е с памет)'
            else: s.why='RET (не е 1-ви нибъл, предишният без памет)'
        elif last in (0,4,8): s.why='скок / IF / NEXT'
        else: s.why='разширена (EX и др.) / литерал'
        s.prev=(pc+2)&0xFFFF; s.prevbusy=busy

def model(img_x, text):
    global T, CALLS
    T=C.Counter(); CALLS=C.Counter()
    img_x.vmsyms(); mem=bytearray(65536); img=img_x.image(); mem[img_x.base:img_x.base+len(img)]=img
    h=host.Host(mem,text+'\n')
    n=HW(mem,bios=h.bios,biosxt=img_x.vmsym['bios'],native=nvm.natives(img_x)); n.rs=[0xFFFE]; n.pc=img_x.base
    try:
        while n.steps<400_000_000: n.step()
    except host.Done: pass
    base=T['нибли']+T['памет']+T['+* -/ стъпки']
    lvl2=T['след: CALL']+T['след: разширена (EX и др.) / литерал']+T['след: друго']+T['извличания при зает порт']
    return dict(simple=base+T['извличане (просто)']+T['FIND софтуерно'],
                lvl2_32=base+lvl2-T['CALL скрити при 32-битова шина']+T['FIND хардуерно'],
                val=mem[0x5FF0]|mem[0x5FF1]<<8, T=dict(T))
