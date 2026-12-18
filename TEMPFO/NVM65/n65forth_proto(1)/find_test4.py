import asm6502, cpu6502, nibforth, random
HEAD='''
ar_lo  equ $17
ar_hi  equ $18
src_lo equ $1b
src_hi equ $1c
tmp    equ $12
  org $2000
p_find:               ; FIND ( s t -- a 1 | s 0 )   entry [type|len][name][xt:2] (+2 reserved bytes when type = 3)
  pla
  sta   ar_lo
  pla
  sta   ar_hi
  pla
  sta   src_lo
  pla
  sta   src_hi
  jmp   fnd_lp
fnd_next:
  txa                 ; x = header byte: type (bits 5-7) + length (bits 0-4)
  and   #$e0
  eor   #$60          ; type 3 = label with 2 reserved bytes
  beq   fnd_lbl
  lda   #3
  bne   fnd_st
fnd_lbl:
  lda   #5
fnd_st:
  sta   tmp
  txa
  and   #$1f
  clc
  adc   tmp
  adc   ar_lo
  sta   ar_lo
  bcc   fnd_lp
  inc   ar_hi
fnd_lp:
  ldy   #0
  lda   (ar_lo),y
  beq   fnd_no
  tax
  and   #$1f
  cmp   (src_lo),y
  bne   fnd_next
  tay
fnd_cmp:
  lda   (src_lo),y
  cmp   (ar_lo),y
  bne   fnd_next
  dey
  bne   fnd_cmp
  lda   ar_hi
  ldy   ar_lo
  sec
  bcs   result
fnd_no:
  lda   src_hi
  ldy   src_lo
  clc
result:
  pha
  tya
  pha
  lda   #0
  pha
  rol   a
  pha
  jmp   nibdone
nibdone:
  nop
'''
x=nibforth.build(open('kernel.f',encoding='cp1251').read(),base=0x4CC)
E=[]; a=x.latest
while x.mem[a]:
    n=x.mem[a]&31; E.append((bytes(x.mem[a+1:a+1+n]).decode('latin1'),x.mem[a],x.mem[a+1+n:a+3+n])); a+=n+3
random.seed(7); idx=random.sample(range(len(E)),100); flagged=set(idx[:60]); typed=set(idx[60:])    # 60 labels (type 3), 40 words with type 1/2 (methods)
mem=bytearray(65536); tot=sum(len(n)+3+(2 if i in flagged else 0) for i,(n,_,_) in enumerate(E)); base=0x7FFF-tot; p=base; hdr={}
for i,(name,hb,xt) in enumerate(E):
    hdr[name]=p; mem[p]=(hb&0x1f)|(0x60 if i in flagged else (0x20 if i in typed and i%2 else (0x40 if i in typed else 0)))
    mem[p+1:p+1+len(name)]=name.encode('latin1'); q=p+1+len(name); mem[q:q+2]=xt; p=q+2
    if i in flagged: mem[p]=0xAA; mem[p+1]=0x55; p+=2     # reserved bytes (garbage on purpose)
mem[0x7FFF]=0
org,code,sym=asm6502.assemble(HEAD)
ok=bad=0
names=[e[0] for e in E]+['NOSUCH','ZZZ','DU','DUPP','LOOP','WORDS`']
for nm in names:
    m=bytearray(mem); m[org:org+len(code)]=code
    s=0x7000; m[s]=len(nm); m[s+1:s+1+len(nm)]=nm.encode('latin1')
    c=cpu6502.CPU(m); c.S=0xF0
    for v in (s,base): c.push(v>>8); c.push(v&255)
    c.pc=org
    while c.pc!=sym['nibdone']: c.step()
    lo=c.pull(); hi=c.pull(); flag=lo|hi<<8; lo=c.pull(); hi=c.pull(); addr=lo|hi<<8
    exp=(hdr[nm],1) if nm in hdr else (s,0)
    if (addr,flag)==exp: ok+=1
    else: bad+=1; print('MISMATCH',nm,exp,(addr,flag))
print('names tested',len(names),'ok',ok,'bad',bad,'| entries with reserve flag',len(flagged))
