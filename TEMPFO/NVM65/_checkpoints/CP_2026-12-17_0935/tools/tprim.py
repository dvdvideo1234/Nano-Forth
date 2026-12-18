import sys; sys.path.insert(0,'/home/claude/nvm65/new6502')
import asm6502, cpu6502
t=open('/tmp/sk2.asm',encoding='utf-8',errors='replace').read()
t=t[:t.index('\nforth:')]+'\nforth:\n'
t=t.replace('pcy','pc_y').replace('inc  tnp','inc  tmp').replace('  ret\n','  rts\n')
FIX='fix' in sys.argv
if FIX:
    i=t.index('cp_diff:'); j=t.index('x_pars:')
    t=t[:i]+"""cp_diff:              ; адресът в a2 на първата разлика
  clc
  tya
  adc  dst_lo
  tay
  lda  dst_hi
  adc  #0
  jmp  nxphay
cp_ok:                ; равни: 0
  lda  #0
  tay
  jmp  nxphay

"""+t[j:]
    i=t.index('x_pars:'); j=t.index(';x_find:')
    t=t[:i]+"""x_pars:               ; PARS ( delim start len -- adr toklen rest )  A = първият непрочетен байт
  tsx
  jsr  get3           ; cnt = len, dst = start, src_lo = delim, y = 0
  txs
  lda  dst_lo         ; указател = dst_hi:Y (dst_lo = 0)
  sty  dst_lo
  tay
  lda  #0
  sta  tmp
  sta  tmph           ; toklen = 0
  ldx  cnt_lo         ; брояч = cnt_hi:X
ps_skip:
  txa
  ora  cnt_hi
  beq  ps_tok         ; буферът свърши преди токен
  lda  (dst_lo),y
  cmp  src_lo
  bne  ps_tok
  jsr  ps_adv
  jmp  ps_skip
ps_tok:
  lda  dst_hi
  pha
  tya
  pha                 ; началото на токена
ps_in:
  txa
  ora  cnt_hi
  beq  ps_end         ; буферът свърши в токена
  lda  (dst_lo),y
  cmp  src_lo
  beq  ps_del
  inc  tmp
  bne  ps_in1
  inc  tmph
ps_in1:
  jsr  ps_adv
  jmp  ps_in
ps_del:
  jsr  ps_adv         ; поглъща един разделител
ps_end:
  sty  ar_lo          ; A = първият непрочетен байт
  lda  dst_hi
  sta  ar_hi
  lda  tmph
  pha
  lda  tmp
  pha                 ; toklen
  lda  cnt_hi
  pha
  txa
  pha                 ; rest
  jmp  next
ps_adv:               ; указател + 1, брояч - 1
  iny
  bne  pa1
  inc  dst_hi
pa1:
  txa
  bne  pa2
  dec  cnt_hi
pa2:
  dex
  rts

"""+t[j:]
o,vm,sym=asm6502.assemble(t)
def run(lbl,cells,setup=lambda m:None):
    mem=bytearray(65536); mem[o:o+len(vm)]=vm; setup(mem)
    c=cpu6502.CPU(mem); sp=0xFF
    for v in cells: mem[0x100+sp]=v>>8; sp-=1; mem[0x100+sp]=v&255; sp-=1
    c.S=sp; c.pc=sym[lbl]; n=0
    while c.pc!=sym['next'] and n<2000000: c.step(); n+=1
    st=[]; s=c.S
    while s<0xFF: st.append(mem[0x101+s]|mem[0x102+s]<<8); s+=2
    return st[::-1], mem[sym['ar_lo']]|mem[sym['ar_hi']]<<8, mem, n
# CMP
def cm(a,b):
    def f(m): m[0x4000:0x4000+len(a)]=a; m[0x5000:0x5000+len(b)]=b
    return f
for nm,a,b,n in [('равни 5',b'HELLO',b'HELLO',5),('разлика на 3',b'HELLO',b'HELXO',5),('n=0',b'A',b'B',0),('300 равни',bytes(300),bytes(300),300),('300, разлика на 290',bytes(300),bytes(290)+b'\1'+bytes(9),300)]:
    st,ar,m,k=run('x_cmp',[0x4000,0x5000,n],cm(a,b)); print('CMP %-22s -> %s'%(nm,[hex(v) for v in st]))
# PARS
def pz(s):
    def f(m): m[0x4205:0x4205+len(s)]=s
    return f
for s in [b'  ABC DEF',b'ABC',b'   ',b'',b'X ',b' AB  ']:
    st,ar,m,k=run('x_pars',[32,0x4205,len(s)],pz(s))
    if len(st)==3: a,l,r=st; print('PARS %-12r -> tok=%r len=%d rest=%d A=%s'%(s,bytes(m[a:a+l]),l,r,hex(ar)))
    else: print('PARS %-12r -> стек %s'%(s,[hex(v) for v in st]))
# CMOVE / CMOVE>
src=bytes(range(256))*2
def cv(m): m[0x4000:0x4000+len(src)]=src
for n in [0,5,258]:
    st,ar,m,k=run('x_cmove',[0x4000,0x5000,n],cv); print('CMOVE n=%d -> %s ok=%s'%(n,[hex(v) for v in st],m[0x5000:0x5000+n]==src[:n]))
    st,ar,m,k=run('x_cmovu',[0x4000,0x6000,n],cv); print('CMOVE> n=%d (dst=край $6000) -> %s ok=%s'%(n,[hex(v) for v in st],m[0x6000-n:0x6000]==src[:n]))
