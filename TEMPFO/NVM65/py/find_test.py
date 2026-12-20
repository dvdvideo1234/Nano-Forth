import asm6502, cpu6502, nibforth
CODE='''
ar_lo  equ $17
ar_hi  equ $18
src_lo equ $1b
src_hi equ $1c
  org $2000
p_find:               ; FIND ( s t -- a 1 | s 0 )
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
  rol
  pha
  lsr
  pha
  jmp   nibdone
nibdone:
  nop
'''
org,code,sym=asm6502.assemble(CODE)
x=nibforth.build(open('kernel.f',encoding='cp1251').read(),base=0x53A)
mem=bytearray(x.mem)                      # dictionary sits at its final place
mem[org:org+len(code)]=code
# reference: walk the dictionary in Python
def entries():
    a=x.latest; out=[]
    while mem[a]:
        n=mem[a]&31; name=bytes(mem[a+1:a+1+n]).decode('latin1'); xtaddr=a+1+n+(n&1)
        out.append((name,xtaddr)); a+=n+(n&1)+3
    return out
E=entries(); print('entries',len(E))
ok=bad=0
for name in ['DUP','IF`','WORDS','C@','NOSUCH','1+','XOR','LOOP`','N:','M:','=','A','TO','QUIT','COLD','ZZZZZZZZZZZZZZZZZZZ']+[e[0] for e in E[::7]]:
    s=0x7000; mem[s]=len(name); mem[s+1:s+1+len(name)]=name.encode(); mem[s+1+len(name)]=0
    ref=next((xa for nm,xa in E if nm==name),None)
    c=cpu6502.CPU(mem); c.S=0xF0
    for v in (s,x.latest): c.push(v>>8); c.push(v&255)   # s then t on top
    c.pc=org
    while c.pc!=sym['nibdone']: c.step()
    lo=c.pull(); hi=c.pull()
    # stack: flag cell on top then address/string cell
    flag=lo|hi<<8; lo=c.pull(); hi=c.pull(); addr=lo|hi<<8
    exp=(ref,1) if ref is not None else (s,0)
    got=(addr,flag)
    if exp==got: ok+=1
    else: bad+=1; print('MISMATCH',name,'expected',exp,'got',got)
print('ok',ok,'bad',bad)
