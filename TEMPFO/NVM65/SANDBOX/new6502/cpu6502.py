# cpu6502.py - small 6502 interpreter (the subset used by N65FORTH.src) + runner for N65FORTH.bin
import sys, asm6502
OP={}
for m,t in asm6502.T.items():
    for md,o in t.items(): OP[o]=(m,md)
for m,o in asm6502.IMP.items(): OP[o]=(m,'imp')
for m,o in asm6502.BR.items(): OP[o]=(m,'rel')
OP[0x6C]=('jmpi','ind')
class Done(Exception): pass
class CPU:
    def __init__(s,mem,rd=None,wr=None):
        s.m=mem; s.A=s.X=s.Y=0; s.S=0xFF; s.pc=0; s.C=s.Z=s.N=s.V=0; s.rd=rd or {}; s.wr=wr or {}; s.steps=0
    def r(s,a):
        a&=0xFFFF; return s.rd[a](a) if a in s.rd else s.m[a]
    def w(s,a,v):
        a&=0xFFFF; v&=255
        if a in s.wr: s.wr[a](a,v)
        else: s.m[a]=v
    def f(s,v): s.Z=int(v&255==0); s.N=(v>>7)&1; return v&255
    def fetch(s): v=s.m[s.pc]; s.pc=(s.pc+1)&0xFFFF; return v
    def fetch2(s): return s.fetch()|s.fetch()<<8
    def ea(s,md):
        if md=='zp': return s.fetch()
        if md=='zpx': return (s.fetch()+s.X)&255
        if md=='zpy': return (s.fetch()+s.Y)&255
        if md=='abs': return s.fetch2()
        if md=='absx': return (s.fetch2()+s.X)&0xFFFF
        if md=='absy': return (s.fetch2()+s.Y)&0xFFFF
        if md=='indx': z=(s.fetch()+s.X)&255; return s.m[z]|s.m[(z+1)&255]<<8
        if md=='indy': z=s.fetch(); return ((s.m[z]|s.m[(z+1)&255]<<8)+s.Y)&0xFFFF
    def push(s,v): s.m[0x100+s.S]=v&255; s.S=(s.S-1)&255
    def pull(s): s.S=(s.S+1)&255; return s.m[0x100+s.S]
    def step(s):
        s.steps+=1; o=s.fetch(); mn,md=OP[o]
        if md=='imp':
            if mn=='clc': s.C=0
            elif mn=='sec': s.C=1
            elif mn=='dex': s.X=s.f(s.X-1)
            elif mn=='dey': s.Y=s.f(s.Y-1)
            elif mn=='inx': s.X=s.f(s.X+1)
            elif mn=='iny': s.Y=s.f(s.Y+1)
            elif mn=='pha': s.push(s.A)
            elif mn=='pla': s.A=s.f(s.pull())
            elif mn=='rts': a=s.pull(); s.pc=(a|s.pull()<<8)+1&0xFFFF
            elif mn=='tax': s.X=s.f(s.A)
            elif mn=='tay': s.Y=s.f(s.A)
            elif mn=='tsx': s.X=s.f(s.S)
            elif mn=='txa': s.A=s.f(s.X)
            elif mn=='txs': s.S=s.X
            elif mn=='tya': s.A=s.f(s.Y)
            elif mn=='nop': pass
            else: raise Exception('imp '+mn)
            return
        if md=='rel':
            off=s.fetch(); off-=256 if off>127 else 0
            c={'bcc':not s.C,'bcs':s.C,'beq':s.Z,'bne':not s.Z,'bmi':s.N,'bpl':not s.N,'bvc':not s.V,'bvs':s.V}[mn]
            if c: s.pc=(s.pc+off)&0xFFFF
            return
        if mn=='jmp': s.pc=s.fetch2(); return
        if mn=='jmpi': a=s.fetch2(); s.pc=s.m[a]|s.m[(a+1)&0xFFFF]<<8; return
        if mn=='jsr':
            a=s.fetch2(); r=(s.pc-1)&0xFFFF; s.push(r>>8); s.push(r&255); s.pc=a; return
        if md=='acc':
            a=s.A
            if mn=='asl': s.C=a>>7; s.A=s.f(a<<1)
            elif mn=='lsr': s.C=a&1; s.A=s.f(a>>1)
            elif mn=='rol': c=s.C; s.C=a>>7; s.A=s.f(a<<1|c)
            elif mn=='ror': c=s.C; s.C=a&1; s.A=s.f(a>>1|c<<7)
            return
        if md=='imm': ad=None; v=s.fetch()
        else:
            ad=s.ea(md)
            v=None
        def val(): return v if ad is None else s.r(ad)
        if mn=='lda': s.A=s.f(val())
        elif mn=='ldx': s.X=s.f(val())
        elif mn=='ldy': s.Y=s.f(val())
        elif mn=='sta': s.w(ad,s.A)
        elif mn=='stx': s.w(ad,s.X)
        elif mn=='sty': s.w(ad,s.Y)
        elif mn=='and': s.A=s.f(s.A&val())
        elif mn=='ora': s.A=s.f(s.A|val())
        elif mn=='eor': s.A=s.f(s.A^val())
        elif mn=='adc':
            x=val(); r=s.A+x+s.C; s.V=int(((s.A^r)&(x^r)&0x80)!=0); s.C=r>>8; s.A=s.f(r)
        elif mn=='sbc':
            x=val()^255; r=s.A+x+s.C; s.V=int(((s.A^r)&(x^r)&0x80)!=0); s.C=r>>8; s.A=s.f(r)
        elif mn in('cmp','cpx','cpy'):
            reg={'cmp':s.A,'cpx':s.X,'cpy':s.Y}[mn]; x=val(); s.C=int(reg>=x); s.f(reg-x)
        elif mn=='bit': x=val(); s.Z=int(s.A&x==0); s.N=x>>7; s.V=(x>>6)&1
        elif mn in('asl','lsr','rol','ror','inc','dec'):
            x=s.r(ad)
            if mn=='asl': s.C=x>>7; x=x<<1
            elif mn=='lsr': s.C=x&1; x=x>>1
            elif mn=='rol': c=s.C; s.C=x>>7; x=x<<1|c
            elif mn=='ror': c=s.C; s.C=x&1; x=x>>1|c<<7
            elif mn=='inc': x+=1
            else: x-=1
            s.w(ad,s.f(x))
        else: raise Exception('op '+mn)

def run(binfile,text,files=None,maxsteps=400_000_000,tail=False):
    data=open(binfile,'rb').read(); mem=bytearray(65536); mem[0x300:0x300+len(data)]=data
    inp=list(text.encode()); out=bytearray(); files=files or {}; st={'name':[],'data':[],'status':1}
    def getc(a):
        if not inp: raise Done()
        return inp.pop(0)
    def fw(a,v):
        st['name'].append(v)
        if len(st['name'])==2:
            ad=st['name'][0]|st['name'][1]<<8; st['name']=[]
            nm=bytes(mem[ad+1:ad+1+mem[ad]]).decode('latin1').upper()
            if nm in files: st['data']=list(files[nm].encode()); st['status']=0
            else: st['data']=[]; st['status']=1
    c=CPU(mem,rd={0xF004:getc,0xF008:lambda a:st['status'],0xF00A:lambda a: st['data'].pop(0) if st['data'] else 0},
          wr={0xF001:lambda a,v:out.append(v),0xF008:fw,0xF009:fw})
    c.pc=0x320
    try:
        while c.steps<maxsteps: c.step()
    except Done: pass
    return out.decode('latin1'),c
if __name__=='__main__':
    o,c=run(sys.argv[1],open(sys.argv[2],encoding='cp1251').read()); print(o); print('6502 instructions:',c.steps)
