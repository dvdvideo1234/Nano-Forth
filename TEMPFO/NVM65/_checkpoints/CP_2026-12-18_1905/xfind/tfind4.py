import sys; sys.path.insert(0,'/home/claude/nvm65/new6502')
import asm6502, cpu6502
def load(path):
    t=open(path,encoding='utf-8').read()+'\n  align 2\nforth:\n'
    o,vm,sym=asm6502.assemble(t); return o,vm,sym
ents=[('DUP',0x1111,b''),('X`',0x2222,b''),('X',0x3333,b''),('TOSET',0x4444,b'\x01'),('ATADR',0x5555,b'\x02'),('DUP',0x6666,b'')]
d=b''
for nm,xt,ex in ents:
    S=2+len(ex); d+=bytes([S*8+len(nm)])+nm.encode()+bytes([xt&255,xt>>8])+ex
d+=b'\0'; T=0x7000
def mk(path):
    o,vm,sym=load(path); mem=bytearray(65536); mem[o:o+len(vm)]=vm; mem[T:T+len(d)]=d; return mem,sym
KA=[0x6000]
def key(mem,s):
    a=KA[0]; KA[0]+=16; mem[a]=len(s); mem[a+1:a+1+len(s)]=s.encode(); mem[a+1+len(s)]=0x60; return a
def run(mem,sym,cells):
    c=cpu6502.CPU(mem); sp=0xFF
    for v in cells: mem[0x100+sp]=v>>8; sp-=1; mem[0x100+sp]=v&255; sp-=1
    c.S=sp; c.pc=sym["x_find"]; c.X=0; c.Y=0; n=0
    try:
        while c.pc!=sym['next'] and n<200000: c.step(); n+=1
    except Exception as e: return None,None,'изключение %s'%e
    if c.pc!=sym['next']: return None,None,'не стига до next (pc=%04X)'%c.pc
    st=[]; s=c.S
    while s<0xFF: st.append(mem[0x101+s]|mem[0x102+s]<<8); s+=2
    ar=mem[sym['ar_lo']]|mem[sym['ar_hi']]<<8
    return st[::-1],ar,''
def hn(mem,h):
    if not (T<=h<T+len(d)): return hex(h)
    L=mem[h]&7; return mem[h+1:h+1+L].decode() or '<0>'
TESTS=[('$100 брой от 0',lambda m:[0,T,0x100]),('$300 брой от 10',lambda m:[10,T,0x300]),
 ('$600 точно до края',lambda m:[0,T,0x600]),('$900 повече от записите',lambda m:[0,T,0x900]),
 ('$FE00 >END',lambda m:[0,T,0xFE00]),('$100 празен речник',lambda m:[0,T+len(d)-1,0x100]),
 ('компилиране празен',lambda m:[key(m,'X'),T+len(d)-1,0xFF00]),('компилиране 1 запис',lambda m:[key(m,'X'),T+len(d)-1-5,0xFF00]),('име DUP',lambda m:[key(m,'DUP'),T,0]),('име X',lambda m:[key(m,'X'),T,0]),
 ('$100: прескача 1, DUP',lambda m:[key(m,'DUP'),T,0x100]),('$200: прескача 2',lambda m:[key(m,'DUP'),T,0x200]),
 ('компилиране X ($FF00)',lambda m:[key(m,'X'),T,0xFF00]),('компилиране DUP',lambda m:[key(m,'DUP'),T,0xFF00]),
 ('компилиране ZZ',lambda m:[key(m,'ZZ'),T,0xFF00]),('xt $3333 (r=2)',lambda m:[0x3333,T,2]),
 ('xt+MTD $5555,2 ($83)',lambda m:[2,0x5555,T,0x83]),('xt+MTD $5555,1 ($83) няма',lambda m:[1,0x5555,T,0x83]),
 ('няма ZZ',lambda m:[key(m,'ZZ'),T,0])]
for path in sys.argv[1:]:
    print('=====',path)
    for nm,f in TESTS:
        mem,sym=mk(path); KA[0]=0x6000
        cells=f(mem); base=len(cells)
        st,ar,err=run(mem,sym,cells)
        if err: print('%-26s -> %s'%(nm,err)); continue
        res=st[-2:]
        extra = (base-1 if nm.find('$83')>=0 else base-1) 
        print('%-26s -> h=%-6s f=%s  A=%s  дълбочина=%d (вход %d)'%(nm,(hn(mem,res[0]) if res[0]>=T else res[0]),res[1],hex(ar),len(st),base))
