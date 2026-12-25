# Minimal AS65-style 6502 assembler (subset used by N65NIB.ASM) + CPU emulator
import re
OPS = {
 'adc':dict(imm=0x69,zp=0x65,zpx=0x75,abs=0x6d,absx=0x7d,absy=0x79,indx=0x61,indy=0x71),
 'and':dict(imm=0x29,zp=0x25,zpx=0x35,abs=0x2d,absx=0x3d,absy=0x39,indx=0x21,indy=0x31),
 'cmp':dict(imm=0xc9,zp=0xc5,zpx=0xd5,abs=0xcd,absx=0xdd,absy=0xd9,indx=0xc1,indy=0xd1),
 'eor':dict(imm=0x49,zp=0x45,zpx=0x55,abs=0x4d,absx=0x5d,absy=0x59,indx=0x41,indy=0x51),
 'lda':dict(imm=0xa9,zp=0xa5,zpx=0xb5,abs=0xad,absx=0xbd,absy=0xb9,indx=0xa1,indy=0xb1),
 'ora':dict(imm=0x09,zp=0x05,zpx=0x15,abs=0x0d,absx=0x1d,absy=0x19,indx=0x01,indy=0x11),
 'sbc':dict(imm=0xe9,zp=0xe5,zpx=0xf5,abs=0xed,absx=0xfd,absy=0xf9,indx=0xe1,indy=0xf1),
 'sta':dict(zp=0x85,zpx=0x95,abs=0x8d,absx=0x9d,absy=0x99,indx=0x81,indy=0x91),
 'asl':dict(acc=0x0a,zp=0x06,zpx=0x16,abs=0x0e,absx=0x1e),
 'lsr':dict(acc=0x4a,zp=0x46,zpx=0x56,abs=0x4e,absx=0x5e),
 'rol':dict(acc=0x2a,zp=0x26,zpx=0x36,abs=0x2e,absx=0x3e),
 'ror':dict(acc=0x6a,zp=0x66,zpx=0x76,abs=0x6e,absx=0x7e),
 'inc':dict(zp=0xe6,zpx=0xf6,abs=0xee,absx=0xfe),
 'dec':dict(zp=0xc6,zpx=0xd6,abs=0xce,absx=0xde),
 'bit':dict(zp=0x24,abs=0x2c),
 'cpx':dict(imm=0xe0,zp=0xe4,abs=0xec),'cpy':dict(imm=0xc0,zp=0xc4,abs=0xcc),
 'ldx':dict(imm=0xa2,zp=0xa6,zpy=0xb6,abs=0xae,absy=0xbe),
 'ldy':dict(imm=0xa0,zp=0xa4,zpx=0xb4,abs=0xac,absx=0xbc),
 'stx':dict(zp=0x86,zpy=0x96,abs=0x8e),'sty':dict(zp=0x84,zpx=0x94,abs=0x8c),
 'jmp':dict(abs=0x4c,ind=0x6c),'jsr':dict(abs=0x20),
}
IMP={'brk':0,'clc':0x18,'sec':0x38,'cli':0x58,'sei':0x78,'clv':0xb8,'cld':0xd8,'sed':0xf8,
 'dex':0xca,'dey':0x88,'inx':0xe8,'iny':0xc8,'nop':0xea,'pha':0x48,'pla':0x68,'php':0x08,'plp':0x28,
 'rts':0x60,'rti':0x40,'tax':0xaa,'tay':0xa8,'tsx':0xba,'txa':0x8a,'txs':0x9a,'tya':0x98}
BR={'bpl':0x10,'bmi':0x30,'bvc':0x50,'bvs':0x70,'bcc':0x90,'bcs':0xb0,'bne':0xd0,'beq':0xf0}

class Asm:
    def __init__(s): s.mem=bytearray(65536); s.used=set(); s.sym={}
    def ev(s,e,pc,final):
        e=e.strip()
        def tok(m):
            n=m.group(0)
            if n=='*': return str(pc)
            if n in s.sym: return str(s.sym[n])
            if n.lower() in s.sym: return str(s.sym[n.lower()])
            if final: raise Exception('undef '+n)
            return '0'
        e=re.sub(r'\$([0-9a-fA-F]+)',lambda m:str(int(m.group(1),16)),e)
        e=re.sub(r'(?<![\w])>(\w+)',lambda m:'((%s)>>8&255)'%m.group(1),e)
        e=re.sub(r'(?<![\w])<(\w+)',lambda m:'((%s)&255)'%m.group(1),e)
        e=re.sub(r'[A-Za-z_][A-Za-z_0-9]*',tok,e)
        return int(eval(e))
    def run(s,lines):
        for final in (0,1):
            pc=0; s.used=set()
            for ln in lines:
                ln=ln.split(';')[0].rstrip()
                if not ln.strip(): continue
                m=re.match(r'^([A-Za-z_][\w]*)\s*:?(?:\s+|$)(.*)$',ln) if ln[0] not in ' \t' else None
                lab=None; rest=ln.strip()
                if m:
                    lab=m.group(1); rest=m.group(2).strip()
                    if rest.lower().startswith('equ') and (len(rest)==3 or rest[3] in ' \t'):
                        s.sym[lab.lower()]=s.ev(rest[3:],pc,final); continue
                    s.sym[lab.lower()]=pc
                if not rest: continue
                mm=re.match(r'(\w+)\s*(.*)$',rest); op=mm.group(1).lower(); arg=mm.group(2).strip()
                def emit(*b):
                    nonlocal pc
                    for x in b: s.mem[pc&0xffff]=x&255; s.used.add(pc&0xffff); pc+=1
                if op=='org': pc=s.ev(arg,pc,final); continue
                if op=='align':
                    n=s.ev(arg,pc,final)
                    while pc%n: emit(0xff) if False else (setattr(s,'_x',0) or emit(0))
                    continue
                if op=='dw':
                    for a in arg.split(','):
                        v=s.ev(a,pc,final); emit(v&255,v>>8)
                    continue
                if op=='db':
                    for a in arg.split(','):
                        a=a.strip()
                        if a.startswith('#'): a=a[1:]
                        emit(s.ev(a,pc,final))
                    continue
                if op in IMP: emit(IMP[op]); continue
                if op in BR:
                    t=s.ev(arg,pc,final); d=t-(pc+2)
                    if final and not -128<=d<=127: raise Exception('branch range %s at %x'%(rest,pc))
                    emit(BR[op],d); continue
                t=OPS[op]
                if arg.lower()=='a' and 'acc' in t: emit(t['acc']); continue
                if arg.startswith('#'):
                    emit(t['imm'],s.ev(arg[1:],pc,final)); continue
                mi=re.match(r'^\((.*),\s*x\)$',arg,re.I)
                if mi: emit(t['indx'],s.ev(mi.group(1),pc,final)); continue
                mi=re.match(r'^\((.*)\),\s*y$',arg,re.I)
                if mi: emit(t['indy'],s.ev(mi.group(1),pc,final)); continue
                mi=re.match(r'^\((.*)\)$',arg)
                if mi: v=s.ev(mi.group(1),pc,final); emit(t['ind'],v&255,v>>8); continue
                idx=None
                mi=re.match(r'^(.*),\s*([xy])$',arg,re.I)
                if mi: arg=mi.group(1); idx=mi.group(2).lower()
                v=s.ev(arg,pc,final)
                # zero page if value<256 (after pass 1 values known)
                zp = v<256 and ((('zp' if idx is None else 'zp'+idx) in t))
                if final==0 and re.search(r'[A-Za-z_]',arg) and not any(arg.strip().lower()==k for k in s.sym): zp=False
                if zp: emit(t['zp'+(idx or '')],v)
                else: emit(t['abs'+(idx or '')],v&255,v>>8)
        return s


class CPU:
    def __init__(s,mem,hook_r=None,hook_w=None):
        s.m=mem; s.a=s.x=s.y=0; s.sp=0xff; s.pc=0; s.C=s.Z=s.N=s.V=0; s.cycles=0
        s.hr=hook_r or {}; s.hw=hook_w or {}
    def rd(s,a):
        a&=0xffff
        return s.hr[a]() if a in s.hr else s.m[a]
    def wr(s,a,v):
        a&=0xffff; v&=255
        if a in s.hw: s.hw[a](v)
        else: s.m[a]=v
    def nz(s,v): v&=255; s.Z=int(v==0); s.N=v>>7; return v
    def push(s,v): s.m[0x100+s.sp]=v&255; s.sp=(s.sp-1)&255
    def pull(s): s.sp=(s.sp+1)&255; return s.m[0x100+s.sp]
    def ea(s,mode):
        f=s.fetch
        if mode=='zp': return f()
        if mode=='zpx': return (f()+s.x)&255
        if mode=='zpy': return (f()+s.y)&255
        if mode=='abs': l=f(); return l|f()<<8
        if mode=='absx': l=f(); return ((l|f()<<8)+s.x)&0xffff
        if mode=='absy': l=f(); return ((l|f()<<8)+s.y)&0xffff
        if mode=='indx':
            z=(f()+s.x)&255; return s.m[z]|s.m[(z+1)&255]<<8
        if mode=='indy':
            z=f(); return ((s.m[z]|s.m[(z+1)&255]<<8)+s.y)&0xffff
    def fetch(s): v=s.m[s.pc]; s.pc=(s.pc+1)&0xffff; return v
    def adc(s,v):
        r=s.a+v+s.C; s.V=int((~(s.a^v)&(s.a^r)&0x80)!=0); s.C=int(r>255); s.a=s.nz(r)
    def cmpv(s,r,v): t=r-v; s.C=int(t>=0); s.nz(t)
    def step(s):
        pc0=s.pc; op=s.fetch(); s.cycles+=3
        grp=OPTAB.get(op)
        if grp is None: raise Exception('bad opcode %02x at %04x'%(op,pc0))
        name,mode=grp
        if name in BRN:
            d=s.fetch(); d=d-256 if d>127 else d
            f={'bpl':not s.N,'bmi':s.N,'bvc':not s.V,'bvs':s.V,'bcc':not s.C,'bcs':s.C,'bne':not s.Z,'beq':s.Z}[name]
            if f: s.pc=(s.pc+d)&0xffff
            return
        if mode=='imp':
            n=name
            if n=='clc': s.C=0
            elif n=='sec': s.C=1
            elif n=='dex': s.x=s.nz(s.x-1)
            elif n=='dey': s.y=s.nz(s.y-1)
            elif n=='inx': s.x=s.nz(s.x+1)
            elif n=='iny': s.y=s.nz(s.y+1)
            elif n=='nop': pass
            elif n=='pha': s.push(s.a)
            elif n=='pla': s.a=s.nz(s.pull())
            elif n=='rts': l=s.pull(); h=s.pull(); s.pc=((h<<8|l)+1)&0xffff
            elif n=='tax': s.x=s.nz(s.a)
            elif n=='tay': s.y=s.nz(s.a)
            elif n=='tsx': s.x=s.nz(s.sp)
            elif n=='txa': s.a=s.nz(s.x)
            elif n=='txs': s.sp=s.x
            elif n=='tya': s.a=s.nz(s.y)
            else: raise Exception('imp '+n)
            return
        if name=='jsr':
            t=s.fetch()|s.fetch()<<8; r=(s.pc-1)&0xffff; s.push(r>>8); s.push(r&255); s.pc=t; return
        if name=='jmp':
            if mode=='abs': s.pc=s.fetch()|s.fetch()<<8
            else:
                p=s.fetch()|s.fetch()<<8; s.pc=s.m[p]|s.m[(p&0xff00)|((p+1)&0xff)]<<8
            return
        if mode=='acc':
            v=s.a
        elif mode=='imm':
            v=s.fetch(); addr=None
        else:
            addr=s.ea(mode); v=None
        rd=lambda: v if v is not None else s.rd(addr)
        if name=='lda': s.a=s.nz(rd())
        elif name=='ldx': s.x=s.nz(rd())
        elif name=='ldy': s.y=s.nz(rd())
        elif name=='sta': s.wr(addr,s.a)
        elif name=='stx': s.wr(addr,s.x)
        elif name=='sty': s.wr(addr,s.y)
        elif name=='adc': s.adc(rd())
        elif name=='sbc': s.adc(rd()^255)
        elif name=='and': s.a=s.nz(s.a&rd())
        elif name=='ora': s.a=s.nz(s.a|rd())
        elif name=='eor': s.a=s.nz(s.a^rd())
        elif name=='cmp': s.cmpv(s.a,rd())
        elif name=='cpx': s.cmpv(s.x,rd())
        elif name=='cpy': s.cmpv(s.y,rd())
        elif name=='bit':
            t=rd(); s.Z=int((s.a&t)==0); s.N=t>>7; s.V=(t>>6)&1
        elif name in('asl','lsr','rol','ror','inc','dec'):
            t=rd()
            if name=='asl': c=t>>7; t=(t<<1)&255
            elif name=='lsr': c=t&1; t=t>>1
            elif name=='rol': c=t>>7; t=((t<<1)|s.C)&255
            elif name=='ror': c=t&1; t=(t>>1)|(s.C<<7)
            elif name=='inc': c=s.C; t=(t+1)&255
            else: c=s.C; t=(t-1)&255
            s.C=c; s.nz(t)
            if mode=='acc': s.a=t
            else: s.wr(addr,t)
        else: raise Exception('op '+name)
BRN=set(BR)
OPTAB={}
for n,t in OPS.items():
    for m,o in t.items(): OPTAB[o]=(n,m)
for n,o in IMP.items(): OPTAB[o]=(n,'imp')
for n,o in BR.items(): OPTAB[o]=(n,'rel')
