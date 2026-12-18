import itertools, random, struct
from capstone import *
md=Cs(CS_ARCH_X86,CS_MODE_16)
random.seed(1)
MODRM=[(3,None,None),(0,6,0x1234),(0,7,None),(0,0,None),(1,6,0),(1,7,5),(1,7,0),(1,2,-3),(2,7,0x300),(2,7,5),(2,6,0),(2,1,-1000)]
def modrm_bytes(mod,rm,disp,reg,regrm=3):
    if mod==3: return bytes([0xC0|reg<<3|(regrm if rm is None else rm)])
    b=bytes([mod<<6|reg<<3|rm])
    if mod==0 and rm==6: return b+struct.pack('<H',disp)
    if mod==1: return b+struct.pack('<b',disp)
    if mod==2: return b+struct.pack('<h',disp)
    return b
def variants(op,regs=range(8),imm=None,nomem=False,noreg=False):
    out=[]
    for reg in regs:
        for (mod,rm,disp) in MODRM:
            if mod==3 and noreg: continue
            if mod!=3 and nomem: continue
            for rr in ([0,3,6] if mod==3 else [None]):
                b=bytes([op])+modrm_bytes(mod,rm,disp,reg,rr if rr is not None else 3)
                if imm: 
                    for iv in imm: out.append(b+iv)
                else: out.append(b)
    return out
C=[]
for base in range(0,0x40,8):
    for op in range(base,base+4): C+=variants(op,regs=[0,3,5])
    C+=[bytes([base+4,0x00]),bytes([base+4,0xC8]),bytes([base+5,0x34,0x12]),bytes([base+5,0xFF,0xFF])]
C+=[bytes([x]) for x in (0x06,0x0E,0x16,0x1E,0x07,0x17,0x1F,0x27,0x2F,0x37,0x3F,0x98,0x99,0x9B,0x9C,0x9D,0x9E,0x9F,0xC3,0xCB,0xCC,0xCE,0xCF,0xD7,0xF4,0xF5,0xF8,0xF9,0xFA,0xFB,0xFC,0xFD,0x90)]
C+=[bytes([x]) for x in range(0x40,0x60)]+[bytes([x]) for x in range(0x91,0x98)]
for op in list(range(0x70,0x80))+[0xE0,0xE1,0xE2,0xE3,0xEB]: C+=[bytes([op,0xFE]),bytes([op,0x10]),bytes([op,0x80])]
for op in (0x80,0x82): C+=variants(op,imm=[b'\x05',b'\xC8'])
C+=variants(0x81,imm=[b'\x05\x00',b'\x34\x12',b'\xFF\xFF'])
C+=variants(0x83,regs=[0,2,3,5,7],imm=[b'\x05',b'\xFB'])
for op in (0x84,0x85,0x86,0x87,0x88,0x89,0x8A,0x8B): C+=variants(op,regs=[0,1,3,7])
C+=variants(0x8C,regs=[0,1,2,3])+variants(0x8E,regs=[0,2,3])
for op in (0x8D,0xC4,0xC5): C+=variants(op,regs=[0,6],nomem=False,noreg=True)
C+=variants(0x8F,regs=[0])
C+=[bytes([0x9A,0x78,0x56,0x34,0x12]),bytes([0xEA,0,1,0,0x20])]
for op in (0xA0,0xA1,0xA2,0xA3): C.append(bytes([op,0x34,0x12]))
C+=[bytes([x]) for x in (0xA4,0xA5,0xA6,0xA7,0xAA,0xAB,0xAC,0xAD,0xAE,0xAF)]
C+=[bytes([0xA8,0x7F]),bytes([0xA9,0x00,0x80])]
C+=[bytes([0xB0+r,0x90]) for r in range(8)]+[bytes([0xB8+r,0x34,0x12]) for r in range(8)]
C+=[bytes([0xC2,4,0]),bytes([0xCA,0,1])]
C+=variants(0xC6,regs=[0],imm=[b'\x05'])+variants(0xC7,regs=[0],imm=[b'\x34\x12'])
C+=[bytes([0xCD,0x21]),bytes([0xD4,0x0A]),bytes([0xD5,0x10])]
for op in (0xD0,0xD1,0xD2,0xD3): C+=variants(op,regs=[0,1,2,3,4,5,7])
C+=[bytes([0xE4,0x60]),bytes([0xE5,0x40]),bytes([0xE6,0x21]),bytes([0xE7,0x80]),bytes([0xEC]),bytes([0xED]),bytes([0xEE]),bytes([0xEF])]
C+=[bytes([0xE8,0x00,0x01]),bytes([0xE8,0xFD,0xFF]),bytes([0xE9,0x10,0x00]),bytes([0xE9,0x00,0x80])]
C+=variants(0xF6,regs=[0],imm=[b'\x01'])+variants(0xF7,regs=[0],imm=[b'\x00\x80'])
for op in (0xF6,0xF7): C+=variants(op,regs=[2,3,4,5,6,7])
C+=variants(0xFE,regs=[0,1])+variants(0xFF,regs=[0,1,2,3,4,5,6])
C+=[bytes([0x26,0x8B,0x07]),bytes([0xF3,0xAB]),bytes([0xF2,0xAE]),bytes([0xF0,0x87,0x07]),bytes([0x2E,0xFF,0x27])]
# само валидни, напълно разчетени
good=[]
seen=set()
for b in C:
    ins=list(md.disasm(b,0))
    if not ins: continue
    tot=sum(i.size for i in ins)
    if tot!=len(b): continue
    if b in seen: continue
    seen.add(b); good.append(b)
print(len(C),'генерирани;',len(good),'валидни')
import json; json.dump([g.hex() for g in good],open('corpus.json','w'))
