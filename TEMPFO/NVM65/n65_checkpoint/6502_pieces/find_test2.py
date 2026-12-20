import asm6502, cpu6502, nibforth, sys
HEAD='''
ar_lo  equ $17
ar_hi  equ $18
src_lo equ $1b
src_hi equ $1c
  org $2000
p_find:
  pla
  sta   ar_lo
  pla
  sta   ar_hi
  pla
  sta   src_lo
  pla
  sta   src_hi
  jmp   fnd_lp
'''
USER=HEAD+'''fnd_next:
  txa
  clc
  adc   ar_lo
  sta   ar_lo
  bcc   fnd_lp
  inc   ar_hi
fnd_lp:
  ldy   #0
  lda   (ar_lo),y
  beq   fnd_no
  and   #$1f
  cmp   (src_lo),y
  bne   fnd_next
  tay
  clc
  adc   #5
  tax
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
  rol   a
  pha
  lsr   a
  pha
  jmp   nibdone
nibdone:
  nop
'''
FIXED=HEAD+'''fnd_next:
  txa
  clc
  adc   #5
  clc
  adc   ar_lo
  sta   ar_lo
  bcc   fnd_lp
  inc   ar_hi
fnd_lp:
  ldy   #0
  lda   (ar_lo),y
  beq   fnd_no
  and   #$1f
  tax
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
x=nibforth.build(open('kernel.f',encoding='cp1251').read(),base=0x53A)
mem=bytearray(65536)
a=x.latest; E=[]
while x.mem[a]:
    n=x.mem[a]&31; name=bytes(x.mem[a+1:a+1+n]).decode('latin1'); xt=x.mem[a+1+n+(n&1)]|x.mem[a+2+n+(n&1)]<<8
    E.append((name,xt,(x.mem[a]>>5)&7)); a+=n+(n&1)+3
tot=sum(len(n)+5 for n,_,_ in E); base=0x7FFF-tot; p=base; hdr={}
for name,xt,typ in E:
    hdr[name]=p; mem[p]=len(name)|(typ<<5)
    mem[p+1:p+1+len(name)]=name.encode('latin1'); q=p+1+len(name); mem[q]=xt&255; mem[q+1]=xt>>8; p=q+4
mem[0x7FFF]=0
def run(code,name,maxsteps=200000):
    org,b,sym=asm6502.assemble(code); m=bytearray(mem); m[org:org+len(b)]=b
    s=0x7000; m[s]=len(name); m[s+1:s+1+len(name)]=name.encode(); 
    c=cpu6502.CPU(m); c.S=0xF0
    for v in (s,base): c.push(v>>8); c.push(v&255)
    c.pc=org
    while c.pc!=sym['nibdone']:
        c.step()
        if c.steps>maxsteps: return 'HANG'
    lo=c.pull(); hi=c.pull(); flag=lo|hi<<8; lo=c.pull(); hi=c.pull(); return (lo|hi<<8,flag),s
names=['DUP','IF`','WORDS','C@','NOSUCH','1+','XOR','LOOP`','N:','=','COLD','QUIT','ZZZZZZZZZZZZZZZZZZZ']+[e[0] for e in E[::9]]
for label,code in (('USER VERSION',USER),('FIXED',FIXED)):
    ok=bad=hang=0; ex=None
    for nm in names:
        r=run(code,nm)
        if r=='HANG': hang+=1; continue
        (addr,flag),s=r
        exp=(hdr[nm],1) if nm in hdr else (s,0)
        if (addr,flag)==exp: ok+=1
        else:
            bad+=1
            if ex is None: ex=(nm,exp,(addr,flag))
    print(label,'ok',ok,'wrong',bad,'hang',hang,'| first wrong:',ex)
