import asm6502, cpu6502
HEAD='''
nibi   equ $10
pc_y   equ $11
tmp    equ $12
tmpH   equ $13
rsp_x  equ $14
pc_hi  equ $16
cl_lo  equ $19
cl_hi  equ $1a
  org $2000
'''
TAIL='''
rpop:
  ldx   rsp_x
  lda   1,x
  ldy   0,x
  inx
  inx
  bmi   rph2
  ldx   #128
rph2:
  stx   rsp_x
  rts
rel_ofst:
  cpx   #2
  beq   rel_8
  bcs   rel_12
rel_4:
  ldx   #$00
  lda   cl_lo
  and   #$0f
  bit   bit3_mask
  beq   rel_4_pos
  ora   #$f0
  dex
rel_4_pos:
  rts
rel_8:
  ldx   #$00
  lda   cl_lo
  bpl   rel_8_pos
  dex
rel_8_pos:
  rts
rel_12:
  ldy   cl_lo
  lda   cl_hi
  and   #$0f
  bit   bit3_mask
  beq   rel_12_pos
  ora   #$f0
rel_12_pos:
  tax
  tya
  rts
bit3_mask:
  db    $08
jmp_a:
  db    $6c,0,0
next:
  nop
cmdhit:
  nop
'''
code=HEAD+open('esc_ret.asm',encoding='cp1251').read()+TAIL
org,b,sym=asm6502.assemble(code)
print('n_ret handler bytes:',sym['rt_plain']+0-sym['n_ret'],'(plain-return part excluded) total with rt_plain:',sym['next']-sym['n_ret'])
def ref(k,cl):
    w=4*k-1; f=(cl&((1<<(4*k))-1))>>1; f=f-(1<<w) if f>>(w-1) else f
    lo=-4 if k==1 else -13
    if f==0: return ('ret',)
    if lo<=f<=3: return ('cmd',f+13 if f<0 else f+12)
    return ('lit',((f+18) if f<=-14 else (f+1))&0xffff)
bad=n=0
for k in (3,2,1):
    for fld in range(1<<(4*k-1)):
        cl=(12<<(4*k))|(fld<<1)
        if k<3: cl|=(6<<12)|((5<<8) if k==1 else 0)       # other ops above the QRET slot
        m=bytearray(65536); m[org:org+len(b)]=b
        # table: every entry -> cmdhit ; high byte of jmp_e operand = table page
        TB=0x0300
        for i in range(16,32): m[TB+2*i]=sym['cmdhit']&255; m[TB+2*i+1]=sym['cmdhit']>>8   # entries 16..31 = extended commands
        m[sym['jmp_a']+1]=0; m[sym['jmp_a']+2]=3          # init sets the high byte to the table page
        m[0x80]=0x34; m[0x81]=0x12                        # return stack top: $1234 as (lo,hi)
        m[0x10]=k; m[0x14]=0x80; m[0x19]=cl&255; m[0x1a]=cl>>8
        c=cpu6502.CPU(m); c.S=0xF0; c.pc=sym['n_ret']
        while c.pc not in (sym['next'],sym['cmdhit']): c.step()
        if c.pc==sym['cmdhit']:
            got=('cmd',(m[sym['jmp_a']+1]-32)//2)
            ok_nibi=(m[0x10]==0)
        elif m[0x11]==0x34 and m[0x16]==0x12 and c.S==0xF0: got=('ret',); ok_nibi=True
        else:
            lo=c.pull(); hi=c.pull(); got=('lit',lo|hi<<8); ok_nibi=True
        n+=1
        if got!=ref(k,cl) or not ok_nibi: bad+=1; print('MISMATCH k',k,'field',fld,'expected',ref(k,cl),'got',got) if bad<8 else None
print('cells tested',n,'mismatches',bad)
