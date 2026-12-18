# Reference NVM emulator (exact semantics of N65FORTH.ASM)
M16=0xffff
def sx(v,b): return v-(1<<b) if v&(1<<(b-1)) else v
class NVM:
    def __init__(s,mem,hr=None,hw=None):
        s.m=mem; s.ds=[]; s.rs=[]; s.A=0; s.pc=0; s.hr=hr or {}; s.hw=hw or {}; s.steps=0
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
            s.rs.append(s.pc); s.pc=c; return
        cl=c-1
        for k in (3,2,1,0):
            op=(cl>>(4*k))&15; ds=s.ds
            if op==0: s.branch(k,cl); return
            elif op==1:
                t=ds.pop(); t2=ds[-1]; sm=t+t2; ds[-1]=sm&M16; ds.append(sm>>1)
            elif op==2:
                cnt=ds.pop()&31
                for _ in range(cnt):
                    top=ds[-1]; nxt=ds[-2]; c_=0
                    if nxt&1: top+=s.A; c_=top>>16; top&=M16
                    ds[-2]=(nxt>>1)|((top&1)<<15); ds[-1]=(top>>1)|(c_<<15)
            elif op==3:
                t=ds.pop(); ds[-1]=~(ds[-1]&t)&M16
            elif op==4:
                if ds.pop()==0: s.branch(k,cl)
                return
            elif op==5: ds.append(s.rs[-2])
            elif op==6: ds.append(ds[-1])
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
            elif op==12: s.pc=s.rs.pop(); return
            elif op==13: t=ds.pop(); ds.append(s.rs[-1]); s.rs[-1]=t
            elif op==14: s.rs[-1],s.A=s.A,s.rs[-1]
            elif op==15:
                cnt=ds.pop()&31
                for _ in range(cnt):
                    top=ds[-1]; nxt=ds[-2]
                    nx=nxt<<1; cn=nx>>16; nx&=M16
                    tp=(top<<1)|cn; c_=tp>>16; tp&=M16
                    if c_ or tp>=s.A: tp=(tp-s.A)&M16; nx|=1
                    ds[-2]=nx; ds[-1]=tp
