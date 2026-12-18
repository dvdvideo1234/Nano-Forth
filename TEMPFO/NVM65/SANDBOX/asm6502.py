#!/usr/bin/env python3
# -*- coding: cp1251 -*-
# asm6502.py - tiny 2-pass 6502 assembler for N65FORTH.src (subset: what the VM source uses)
import re, sys
T={ # mnemonic: {mode: opcode}
'adc':dict(imm=0x69,zp=0x65,zpx=0x75,abs=0x6D,absx=0x7D,absy=0x79,indx=0x61,indy=0x71),
'and':dict(imm=0x29,zp=0x25,zpx=0x35,abs=0x2D,absx=0x3D,absy=0x39,indx=0x21,indy=0x31),
'asl':dict(acc=0x0A,zp=0x06,zpx=0x16,abs=0x0E,absx=0x1E),
'bit':dict(zp=0x24,abs=0x2C),
'cmp':dict(imm=0xC9,zp=0xC5,zpx=0xD5,abs=0xCD,absx=0xDD,absy=0xD9,indx=0xC1,indy=0xD1),
'cpx':dict(imm=0xE0,zp=0xE4,abs=0xEC),'cpy':dict(imm=0xC0,zp=0xC4,abs=0xCC),
'dec':dict(zp=0xC6,zpx=0xD6,abs=0xCE,absx=0xDE),
'eor':dict(imm=0x49,zp=0x45,zpx=0x55,abs=0x4D,absx=0x5D,absy=0x59,indx=0x41,indy=0x51),
'inc':dict(zp=0xE6,zpx=0xF6,abs=0xEE,absx=0xFE),
'jmp':dict(abs=0x4C,ind=0x6C),'jsr':dict(abs=0x20),
'lda':dict(imm=0xA9,zp=0xA5,zpx=0xB5,abs=0xAD,absx=0xBD,absy=0xB9,indx=0xA1,indy=0xB1),
'ldx':dict(imm=0xA2,zp=0xA6,zpy=0xB6,abs=0xAE,absy=0xBE),
'ldy':dict(imm=0xA0,zp=0xA4,zpx=0xB4,abs=0xAC,absx=0xBC),
'lsr':dict(acc=0x4A,zp=0x46,zpx=0x56,abs=0x4E,absx=0x5E),
'ora':dict(imm=0x09,zp=0x05,zpx=0x15,abs=0x0D,absx=0x1D,absy=0x19,indx=0x01,indy=0x11),
'rol':dict(acc=0x2A,zp=0x26,zpx=0x36,abs=0x2E,absx=0x3E),
'ror':dict(acc=0x6A,zp=0x66,zpx=0x76,abs=0x6E,absx=0x7E),
'sbc':dict(imm=0xE9,zp=0xE5,zpx=0xF5,abs=0xED,absx=0xFD,absy=0xF9,indx=0xE1,indy=0xF1),
'sta':dict(zp=0x85,zpx=0x95,abs=0x8D,absx=0x9D,absy=0x99,indx=0x81,indy=0x91),
'stx':dict(zp=0x86,zpy=0x96,abs=0x8E),'sty':dict(zp=0x84,zpx=0x94,abs=0x8C),
}
IMP=dict(clc=0x18,sec=0x38,dex=0xCA,dey=0x88,inx=0xE8,iny=0xC8,pha=0x48,pla=0x68,rts=0x60,
         tax=0xAA,tay=0xA8,tsx=0xBA,txa=0x8A,txs=0x9A,tya=0x98,nop=0xEA,cld=0xD8,sei=0x78,cli=0x58,php=0x08,plp=0x28)
BR=dict(bcc=0x90,bcs=0xB0,beq=0xF0,bmi=0x30,bne=0xD0,bpl=0x10,bvc=0x50,bvs=0x70)
def ev(e,sym,pc,final):
    e=e.strip()
    m=re.fullmatch(r'([<>])(.+)',e)
    if m:
        v=ev(m.group(2),sym,pc,final); return (v>>8)&255 if m.group(1)=='>' else v&255
    m=re.fullmatch(r'([\w$]+)/([\w$]+)',e)
    if m:
        x=ev(m.group(1),sym,pc,final); y=ev(m.group(2),sym,pc,final)
        return None if x is None or y is None else x//y
    m=re.fullmatch(r'([\w$]+)([+-])([\w$]+)',e)
    if m:
        x=ev(m.group(1),sym,pc,final); y=ev(m.group(3),sym,pc,final)
        if x is None or y is None: return None
        return x+y if m.group(2)=='+' else x-y
    if e=='*': return pc
    if e.startswith('$'): return int(e[1:],16)
    if re.fullmatch(r'\d+',e): return int(e)
    k=e.lower()
    if k in sym: return sym[k]
    if final: raise Exception('undefined symbol '+e)
    return None
def parse_line(l):
    l=l.split(';')[0].rstrip()
    if not l.strip(): return None,None,None
    lab=None
    if l[0] not in ' \t':
        t=l.split(None,1); lab=t[0].rstrip(':'); l=t[1] if len(t)>1 else ''
        m=re.match(r'\s*equ\s+(.+)',l,re.I)
        if m: return lab,'equ',m.group(1)
    l=l.strip()
    if not l: return lab,None,None
    t=l.split(None,1); return lab,t[0].lower(),(t[1].strip() if len(t)>1 else '')
def mode(op,arg,sym,pc,final):
    if arg.lower()=='a' and 'acc' in T.get(op,{}): return 'acc',None
    if arg.startswith('#'): return 'imm',ev(arg[1:],sym,pc,final)
    m=re.fullmatch(r'\((.+),\s*x\)',arg,re.I)
    if m: return 'indx',ev(m.group(1),sym,pc,final)
    m=re.fullmatch(r'\((.+)\)\s*,\s*y',arg,re.I)
    if m: return 'indy',ev(m.group(1),sym,pc,final)
    m=re.fullmatch(r'\((.+)\)',arg)
    if m and op=='jmp': return 'ind',ev(m.group(1),sym,pc,final)   # JMP (abs)
    m=re.fullmatch(r'(.+),\s*([xy])',arg,re.I)
    r=''
    if m: arg=m.group(1); r=m.group(2).lower()
    v=ev(arg,sym,pc,final)
    tab=T[op]
    zp=('zp'+r) in tab and v is not None and v<256
    return (('zp' if zp else 'abs')+r),v
def assemble(text,extra_syms=None,final_labels=None):
    lines=text.replace('\r\n','\n').split('\n'); sym={k.lower():v for k,v in (extra_syms or {}).items()}
    for final in (False,True):
        pc=0; out=bytearray(); org=None
        for ln,l in enumerate(lines,1):
            lab,op,arg=parse_line(l)
            if lab and op!='equ': sym[lab.lower()]=pc
            if op is None: continue
            try:
                if op=='equ': sym[lab.lower()]=ev(arg,sym,pc,final); continue
                if op=='org':
                    v=ev(arg,sym,pc,final)
                    if org is None: org=v; pc=v
                    else: out+=bytes(v-pc); pc=v
                    continue
                if op=='align':
                    n=ev(arg,sym,pc,final) if arg else 2      # align без аргумент = 2
                    while pc%n: out.append(0); pc+=1
                    continue
                if op in('db','dw'):
                    for a in re.split(r',',arg):
                        a=a.strip().lstrip('#'); v=ev(a,sym,pc,final) or 0
                        if op=='db': out.append(v&255); pc+=1
                        else: out+=bytes([v&255,(v>>8)&255]); pc+=2
                    continue
                if op in IMP: out.append(IMP[op]); pc+=1; continue
                if op in BR:
                    v=ev(arg,sym,pc,final)
                    if final:
                        off=v-(pc+2)
                        if not -128<=off<=127: raise Exception('branch out of range %d'%off)
                    else: off=0
                    out+=bytes([BR[op],off&255]); pc+=2; continue
                md,v=mode(op,arg,sym,pc,final)
                if md not in T[op]: raise Exception('no mode %s for %s'%(md,op))
                v=v if v is not None else 0
                out.append(T[op][md]); pc+=1
                if md=='acc': pass
                elif md in('abs','absx','absy','ind'): out+=bytes([v&255,(v>>8)&255]); pc+=2
                else: out.append(v&255); pc+=1
            except Exception as e: raise Exception('line %d: %s  [%s]'%(ln,e,l.strip()))
    return org,bytes(out),sym
if __name__=='__main__':
    org,b,sym=assemble(open(sys.argv[1],encoding='cp1251').read())
    print(hex(org),len(b))
