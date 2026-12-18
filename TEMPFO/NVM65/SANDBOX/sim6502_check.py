# 1:1 transliteration of the proposed n_pmul / n_sdiv (X-indexed only) on a byte-level model
import random
from nvm import NVM
class M:
    def __init__(s): s.m=bytearray(65536); s.A=s.X=0; s.S=0xFF; s.C=0; s.Z=0
    def pla(s): s.S=(s.S+1)&255; s.A=s.m[0x100+s.S]; s.Z=s.A==0
    def pha(s): s.m[0x100+s.S]=s.A; s.S=(s.S-1)&255
    def ror(s,a):
        v=s.m[a]; c=v&1; s.m[a]=(v>>1)|(s.C<<7); s.C=c
    def rol(s,a):
        v=s.m[a]; c=v>>7; s.m[a]=((v<<1)&255)|s.C; s.C=c
    def asl(s,a):
        v=s.m[a]; s.C=v>>7; s.m[a]=(v<<1)&255
    def adc(s,v):
        r=s.A+v+s.C; s.C=r>>8; s.A=r&255
    def sbc(s,v):
        r=s.A-v-(1-s.C); s.C=1 if r>=0 else 0; s.A=r&255
    def cmp(s,v): s.C=1 if s.A>=v else 0; s.Z=s.A==v
def pmul(c,ar,tmp):
    c.pla(); c.A&=31; tmp=c.A; c.pla()
    if tmp==0: return
    c.X=(c.S+1)&255
    while True:
        c.A=c.m[0x102+c.X]; c.C=c.A&1; c.A>>=1
        if c.C:                      # bcs -> add
            c.C=0; c.pla(); c.adc(ar&255); c.pha()
            c.A=c.m[0x101+c.X]; c.adc(ar>>8); c.m[0x101+c.X]=c.A
        c.ror(0x101+c.X); c.ror(0x100+c.X); c.ror(0x103+c.X); c.ror(0x102+c.X)
        tmp-=1
        if tmp==0: break
def sdiv(c,ar,tmp):
    c.pla(); c.A&=31; tmp=c.A; c.pla()
    if tmp==0: return
    c.X=(c.S+1)&255
    while True:
        c.asl(0x102+c.X); c.rol(0x103+c.X); c.rol(0x100+c.X); c.rol(0x101+c.X)
        sub=False
        if c.C: sub=True
        else:
            c.A=c.m[0x101+c.X]; c.cmp(ar>>8)
            if c.C==0: pass
            elif not c.Z: sub=True
            else:
                c.A=c.m[0x100+c.X]; c.cmp(ar&255)
                if c.C: sub=True
        if sub:
            c.pla(); c.C=1; c.sbc(ar&255); c.pha()
            c.A=c.m[0x101+c.X]; c.sbc(ar>>8); c.m[0x101+c.X]=c.A
            c.m[0x102+c.X]=(c.m[0x102+c.X]+1)&255
        tmp-=1
        if tmp==0: break
def push(c,v): 
    c.A=v>>8; c.pha(); c.A=v&255; c.pha()
def pop2(c):
    c.pla(); lo=c.A; c.pla(); return lo|c.A<<8
random.seed(1); bad=0
for t in range(4000):
    A=random.choice([0,1,random.randrange(65536)]); nxt=random.randrange(65536); top=random.randrange(65536); cnt=random.choice([0,1,5,16,16,16,31,32,33])
    for kind in ('mul','div'):
        if kind=='div': top=random.randrange(65536)
        # reference
        n=NVM(bytearray(65536)); n.A=A; n.ds=[nxt,top,cnt]
        n.m[0]=0; c=M()
        # run one-op cell via direct op: emulate with cell = op nibble at k=3 -> use step on a cell
        op=2 if kind=='mul' else 15
        cell=(op<<12)|1; n.m[0x1000]=cell&255; n.m[0x1001]=cell>>8; n.pc=0x1000; n.step()
        push(c,nxt); push(c,top); push(c,cnt)
        (pmul if kind=='mul' else sdiv)(c,A,0)
        got=[pop2(c)] ; got=[pop2(c),got[0]]   # top first, then nxt -> reorder
        got=[got[1],got[0]]
        # got = [nxt?]: pop order top then nxt
        ref=n.ds
        if kind=='div' and cnt&31 and A==0: continue
        if [got[0],got[1]]!=[ref[1],ref[0]]: bad+=1; print('MISMATCH',kind,hex(A),hex(nxt),hex(top),cnt,got,ref); break
print('bad',bad)
