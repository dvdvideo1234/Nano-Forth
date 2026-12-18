import sys; sys.path.insert(0,'/home/claude/nvm65/new6502')
import asm6502, cpu6502
t=open('/tmp/sk2.asm',encoding='utf-8',errors='replace').read()
t=t[:t.index('\nforth:')]+'\nforth:\n'
t=t.replace('pcy','pc_y').replace('inc  tnp','inc  tmp').replace('  ret\n','  rts\n')
FIX='fix' in sys.argv
if FIX:
    a="""fl_skip:
  lda  cnt_hi         ; k за прескачане < 255
  beq  fl_lpz
  dec  cnt_hi"""
    b="""fl_skip:
  lda  cnt_hi         ; k за прескачане < 255
  beq  fl_lpz
  cmp  #$FF           ; $FF = търсене за компилиране (без прескачане)
  beq  fl_tofcomp
  dec  cnt_hi"""
    assert t.count(a)==1; t=t.replace(a,b)
    a="""  lda  cnt_hi
  cmp  #254
  beq  fl_tofcomp
  jmp  fl_skip"""
    assert t.count(a)==1; t=t.replace(a,"  jmp  fl_skip")
    a="""to_res:
  bcs  fl_res"""
    assert t.count(a)==1; t=t.replace(a,"""to_res:
  bcc  fl_noz
  lda  dst_hi         ; намерено: h = dst (A и Y може да са развалени)
  ldy  dst_lo
  bcs  fl_res         ; винаги""")
    t=t.replace("  jsr fl_lp\n  ldx #2\n  rts","  jsr fl_lp\n  ldx #1\n  rts")
o,vm,sym=asm6502.assemble(t)
mem=bytearray(65536); mem[o:o+len(vm)]=vm
# речник от $7000 нагоре: (име, xt, допълнителни байтове след xt)
ents=[('DUP',0x1111,b''),('X`',0x2222,b''),('X',0x3333,b''),('TOSET',0x4444,b'\x01'),('ATADR',0x5555,b'\x02'),('DUP',0x6666,b'')]
d=b''
for nm,xt,ex in ents:
    S=2+len(ex); d+=bytes([S*8+len(nm)])+nm.encode()+bytes([xt&255,xt>>8])+ex
d+=b'\0'; T=0x7000; mem[T:T+len(d)]=d
KA=[0x6000]
def key(s):
    a=KA[0]; KA[0]+=16; mem[a]=len(s); mem[a+1:a+1+len(s)]=s.encode(); mem[a+1+len(s)]=0x60; return a
def run(cells):           # cells: data stack отдолу нагоре
    c=cpu6502.CPU(mem); sp=0xFF
    for v in cells: mem[0x100+sp]=v>>8; sp-=1; mem[0x100+sp]=v&255; sp-=1
    c.S=sp; c.pc=sym["x_find"]; c.X=0; c.Y=0
    n=0
    while c.pc!=sym['next'] and n<200000: c.step(); n+=1
    st=[]; s=c.S
    while s<0xFF: st.append(mem[0x101+s]|mem[0x102+s]<<8); s+=2
    ar=mem[sym['ar_lo']]|mem[sym['ar_hi']]<<8
    return st[::-1], ar
def hn(h):   # името на записа h
    if not (T<=h<T+len(d)): return hex(h)
    L=mem[h]&7; return mem[h+1:h+1+L].decode()
tests=[('име DUP',[key('DUP'),T,0]),('име X',[key('X'),T,0]),('прескача 1 запис, DUP',[key('DUP'),T,0x100]),
 ('компилиране X ($FF00)',[key('X'),T,0xFF00]),('компилиране DUP',[key('DUP'),T,0xFF00]),('компилиране ZZ',[key('ZZ'),T,0xFF00]),
 ('xt $3333 (n=2, стойност)',[0x3333,T,2]),('xt+MTD $5555,2 ($83)',[2,0x5555,T,0x83]),('xt+MTD $5555,1 ($83) - няма',[1,0x5555,T,0x83]),
 ('няма ZZ',[key('ZZ'),T,0])]
for nm,cells in tests:
    st,ar=run(cells)
    res=st[-2:] if len(st)>=2 else st
    print('%-28s -> h=%-6s f=%s  A=%s  стек=%d'%(nm, hn(res[0]), res[1], hex(ar), len(st)))
