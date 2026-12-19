# -*- coding: cp1251 -*-
# Reference NVM emulator (exact semantics of N65FORTH.ASM)
M16=0xffff
def sx(v,b): return v-(1<<b) if v&(1<<(b-1)) else v
class NVM:
    def __init__(s,mem,hr=None,hw=None,bios=None,biosxt=None,native=None):
        s.native=native or {}; s.m=mem; s.ds=[]; s.rs=[]; s.A=0; s.pc=0; s.hr=hr or {}; s.hw=hw or {}; s.steps=0; s.bios=bios; s.biosxt=biosxt
    def rb(s,a):
        a&=M16
        return s.hr[a]() if a in s.hr else s.m[a]
    def wb(s,a,v):
        a&=M16
        if a in s.hw: s.hw[a](v&255)
        else: s.m[a]=v&255
    def rw(s,a): return s.rb(a)|s.rb(a+1)<<8
    def ww(s,a,v): s.wb(a,v&255); s.wb(a+1,v>>8)
    def branch(s,k,cl):
        if k==0: return
        off=sx(cl&0xfff,12) if k==3 else sx(cl&0xff,8) if k==2 else sx(cl&0xf,4)
        s.pc=(s.pc+off)&M16
    def step(s):
        s.steps+=1
        c=s.rw(s.pc); s.pc=(s.pc+2)&M16
        if not c&1:
            if c in s.native: s.native[c](s); return   # CODE> дума: машинният й код - тук на Python
            if c==s.biosxt:                          # BIOS ( ay adr -- ay' ) : машинният код на tobios - тук от хоста
                adr=s.ds.pop(); ay=s.ds.pop(); s.ds.append(s.bios(adr,ay)&0xFFFF); return
            s.rs.append(s.pc); s.pc=c; return
        cl=c-1
        for k in (3,2,1,0):
            op=(cl>>(4*k))&15; ds=s.ds
            if op==0: s.branch(k,cl); return
            elif op==1:
                t=ds.pop(); t2=ds[-1]; sm=t+t2; ds[-1]=sm&M16; ds.append(sm>>1)
            elif op==2: ds.pop()                      # QDROP
            elif op==3:
                t=ds.pop(); ds[-1]=~(ds[-1]&t)&M16
            elif op==4 and k==0: raise Exception('машинен код на $%04X (IF в слот 0, токен $6655) - NVM не го изпълнява'%s.pc)
            elif op==4:
                if ds.pop()==0: s.branch(k,cl)
                return
            elif op==5: t=ds.pop(); ds[-1]^=t         # QXOR
            elif op==6: ds.append(ds[-1] if ds else 0)
            elif op==7: ds.append(s.rs.pop())
            elif op==8:
                ds[-1]=(ds[-1]-1)&M16
                if ds[-1]<0x8000: s.branch(k,cl)
                return
            elif op==9:
                s.ww(s.rs[-1],ds.pop()); s.rs[-1]=(s.rs[-1]+2)&M16
            elif op==10: s.rs.append(ds.pop())
            elif op==11:
                ds.append(s.rw(s.rs[-1])); s.rs[-1]=(s.rs[-1]+2)&M16
            elif op==12:
                if k==0: s.pc=s.rs.pop(); return
                w=4*k-1; f=sx((cl&((1<<(4*k))-1))>>1,w)
                if f==0: s.pc=s.rs.pop(); return
                lo=-4 if k==1 else -13
                if lo<=f<=3: s.ext(f+13 if f<0 else f+12)
                else: ds.append(((f+18) if f<=-14 else (f+1))&M16)
                return
            elif op==13: t=ds.pop(); ds.append(s.rs[-1]); s.rs[-1]=t
            elif op==14: ds[-1]=(ds[-1]+1)&M16         # Q1+
            elif op==15: s.rs.pop()                   # QRDROP

    def ext(s,i):
        ds=s.ds
        if i==13:                                 # +*  ( nxt top count -- )
            cnt=ds.pop()&31
            for _ in range(cnt):
                top=ds[-1]; nxt=ds[-2]; c_=0
                if nxt&1: top+=s.A; c_=top>>16; top&=M16
                ds[-2]=(nxt>>1)|((top&1)<<15); ds[-1]=(top>>1)|(c_<<15)
        elif i==15:                               # -/
            cnt=ds.pop()&31
            for _ in range(cnt):
                top=ds[-1]; nxt=ds[-2]
                nx=nxt<<1; cn=nx>>16; nx&=M16
                tp=(top<<1)|cn; c_=tp>>16; tp&=M16
                if c_ or tp>=s.A: tp=(tp-s.A)&M16; nx|=1
                ds[-2]=nx; ds[-1]=tp
        elif i==3:                                # CMOVE ( src dst n -- dst+n )
            n=ds.pop(); d=ds.pop(); sr=ds.pop()
            for q in range(n): s.wb(d+q,s.rb(sr+q))
            ds.append((d+n)&M16)
        elif i==2:                                # CMOVE> ( src dst_end n -- dst' )  dst' = dst_end-n, отгоре надолу (PUSHMEM)
            n=ds.pop(); e=ds.pop(); sr=ds.pop(); d=(e-n)&M16
            for q in range(n-1,-1,-1): s.wb(d+q,s.rb(sr+q))
            ds.append(d)
        elif i==6: s.pc,s.rs[-1]=s.rs[-1],s.pc    # EX: exchange pc (already at the next cell) with the top of the R-stack
        elif i==10: ds.append(s.rs[-3])           # K = третият елемент на R-стека
        elif i==12:                               # C@R+
            a=s.rs[-1]; ds.append(s.rb(a)); s.rs[-1]=(a+1)&M16
        elif i==11:                               # C!R+
            a=s.rs[-1]; s.wb(a,ds.pop()); s.rs[-1]=(a+1)&M16
        elif i==9:                                # C!R-  (pre-decrement: R-=1, then store at [R])
            a=(s.rs[-1]-1)&M16; s.rs[-1]=a; s.wb(a,ds.pop())
        elif i==14:                               # !R-   (pre-decrement: R-=2, then store at [R])
            a=(s.rs[-1]-2)&M16; s.rs[-1]=a; s.ww(a,ds.pop())
        elif i==4: ds.append(s.A)                 # A@
        elif i==5: s.A=ds.pop()                   # A!
        elif i==7: b=ds.pop(); a=ds.pop(); ds.append(M16 if a<b else 0)   # U<
        elif i==8: s.find()                       # FIND ( s t r -- h f | s 0 )  виж find()
        elif i==1:                                # CMP ( a1 a2 n -- 0 | a )  a = адресът в a2 на първата разлика
            n=ds.pop(); a2=ds.pop(); a1=ds.pop(); r=0
            for q in range(n):
                if s.rb(a1+q)!=s.rb(a2+q): r=(a2+q)&M16; break
            ds.append(r)
        elif i==0:                                # PARS ( delim start len -- adr toklen rest )  A = the first unread byte
            rem=ds.pop(); p=ds.pop(); d=ds.pop()&255
            while rem>0 and s.rb(p)==d: p+=1; rem-=1
            ts=p; tl=0
            while rem>0 and s.rb(p)!=d: p+=1; rem-=1; tl+=1
            if rem>0: p+=1; rem-=1
            ds+= [ts&M16, tl, rem]; s.A=p&M16
        else: raise Exception('extended command %d not implemented'%i)

    def find(s):      # FIND ( s t r -- h f | s 0 )  както x_find в N65FORTH.src
        ds=s.ds; r=ds.pop(); a=ds.pop(); sa=ds.pop(); rh=r>>8; rl=r&255
        nxt=lambda a: (a+1+(s.rb(a)&7)+(s.rb(a)>>3))&M16
        def byname(a,key):               # -> (h, True) или (0-та, False); A = след името / 0-та
            while True:
                h=s.rb(a)
                if h==0: s.A=a; return a,False
                n=h&7
                if n==s.rb(key) and all(s.rb(a+1+i)==s.rb(key+1+i) for i in range(n)): s.A=(a+1+n)&M16; return a,True
                a=nxt(a)
        def out(h,ok,f=1,nf=0):
            if ok: ds.append(h); ds.append(f)
            else: ds.append(sa); ds.append(nf)
        if rh==255:                      # компилиране: най-новото име е скрито; "име`", после "име"
            if s.rb(a)==0: s.A=a; return out(0,False,1,2)
            a=nxt(a)
            c=s.rb(sa); s.wb(sa,c+1); h,ok=byname(a,sa); s.wb(sa,c)
            if ok: return out(h,True,1)
            h,ok=byname(a,sa); return out(h,ok,3,2)
        if rh:                           # подминава до rh записа: ( s+n f ) f=0 има още / 2 край; A = мястото
            k=0
            while k<rh and s.rb(a): a=nxt(a); k+=1
            s.A=a; ds.append((sa+k)&M16); ds.append(2 if s.rb(a)==0 else 0); return
        typ=((rl<<3)&255) if rl&0x80 else 0; n=rl&0x7F
        if n==0:
            h,ok=byname(a,sa); return out(h,ok)
        if n<3: key=[sa&255,sa>>8]
        elif n<5: x=ds.pop(); key=[sa&255,sa>>8,x&255,x>>8]
        else: key=[s.rb(sa+i) for i in range(n)]
        while True:
            h=s.rb(a)
            if h==0: s.A=a; return out(0,False)
            L=h&7; S=h>>3
            if (not typ or (h&0xF8)==typ) and S>=n and all(s.rb(a+1+L+i)==key[i] for i in range(n)):
                s.A=(a+1+L)&M16; return out(a,True)
            a=nxt(a)

def findx(s):        # (FINDX) ( s t m -- h 1 | s 0 ): ключът s = n байта (n = старшия байт на m), сравнени с n-те байта след името; A = след името / 0-та
    n=s.ds.pop()>>8; a=s.ds.pop(); sa=s.ds.pop()
    while True:
        h=s.rb(a)
        if h==0: s.A=a; s.ds.append(sa); s.ds.append(0); return
        p=a+1+(h&7)
        if all(s.rb(p+i)==s.rb(sa+i) for i in range(n)): s.A=p&M16; s.ds.append(a); s.ds.append(1); return
        a=(p+(h>>3))&M16
NATIVE={}                                         # CODE> думи, изпълнявани тук на Python (засега няма)
def natives(x): return {x.words[k].xt:f for k,f in NATIVE.items() if k in x.words}
