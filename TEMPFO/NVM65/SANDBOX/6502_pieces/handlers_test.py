import asm6502, cpu6502, random
HEAD='''
nibi   equ $10
tmp    equ $12
tmpH   equ $13
rsp_x  equ $14
pc_y   equ $11
pc_hi  equ $16
ar_lo  equ $17
ar_hi  equ $18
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
stat:
  sta   (0,x)
  jmp   inrz
ldd:
  jsr   ldat
  tay
ldat:
  lda   (0,x)
inrz:
  inc   0,x
  bne   inr2
  inc   1,x
inr2:
  rts
phay:
  pha
  tya
  pha
nibdone:
  nop
'''
code=HEAD+open('handlers.asm',encoding='cp1251').read()+TAIL
org,b,sym=asm6502.assemble(code)
print('handler bytes: primary',sym['x_lda']-sym['n_drop'],'extended',sym['rpop']-sym['x_lda'])
random.seed(3); bad=0; n=0
def run(label,setup,check,reps=60):
    global bad,n
    for _ in range(reps):
        m=bytearray(65536); m[org:org+len(b)]=b
        c=cpu6502.CPU(m); c.S=0xF0; c.m[0x14]=0x90
        st=setup(c,m)
        c.pc=sym[label]
        while c.pc!=sym['nibdone']: c.step()
        n+=1
        if not check(c,m,st):
            bad+=1; print('FAIL',label,st)
def push(c,v): c.push(v>>8); c.push(v&255)
def pull(c): lo=c.pull(); return lo|c.pull()<<8
def rsset(m,vals):          # return stack: element i at 0x90+2i
    for i,v in enumerate(vals): m[0x90+2*i]=v&255; m[0x91+2*i]=v>>8
def rsget(m,i): return m[0x90+2*i]|m[0x91+2*i]<<8
R=lambda:random.randrange(65536)
# n_drop
def s(c,m): a=R(); push(c,a); return a
run('n_drop',s,lambda c,m,a: c.S==0xF0)
# n_rdrop
def s(c,m): rsset(m,[0x3000,0x1111]); return 0
run('n_rdrop',s,lambda c,m,a: m[0x14]==0x92)
# xor
def s(c,m): a,b=R(),R(); push(c,a); push(c,b); return (a,b)
run('n_xor',s,lambda c,m,st: c.S==0xEE and pull(c)==st[0]^st[1])
# 1+
def s(c,m): a=random.choice([R(),0xFFFF,0x00FF,0x7FFF]); push(c,a); return a
run('n_inc1',s,lambda c,m,a: pull(c)==(a+1)&0xFFFF)
# A@ / A!
def s(c,m): m[0x17]=R()&255; m[0x18]=R()&255; return m[0x17]|m[0x18]<<8
run('x_lda',s,lambda c,m,a: pull(c)==a)
def s(c,m): a=R(); push(c,a); return a
run('x_sta',s,lambda c,m,a: m[0x17]|m[0x18]<<8==a)
# U<
def s(c,m):
    a,b=random.choice([(R(),R()),(5,5),(0,65535),(65535,0),(0x8000,0x7FFF),(0x7FFF,0x8000),(0x1200,0x1201),(0x12FF,0x1300)]); push(c,a); push(c,b); return (a,b)
run('x_ult',s,lambda c,m,st: pull(c)==(0xFFFF if st[0]<st[1] else 0),reps=200)
# C@R+
def s(c,m): p=0x3000+random.randrange(200); m[p]=R()&255; rsset(m,[p,0x2222]); return (p,m[p])
run('x_crlp',s,lambda c,m,st: pull(c)==st[1] and rsget(m,0)==st[0]+1)
# C!R+
def s(c,m): p=0x3000+random.randrange(200); v=R(); rsset(m,[p,0x2222]); push(c,v); return (p,v&255)
run('x_crsp',s,lambda c,m,st: m[st[0]]==st[1] and rsget(m,0)==st[0]+1 and c.S==0xF0)
# C!R-  (includes page crossing)
def s(c,m): p=random.choice([0x3001+random.randrange(200),0x3100,0x30FF]); v=R(); rsset(m,[p,0x2222]); push(c,v); return (p,v&255)
run('x_crsm',s,lambda c,m,st: m[st[0]-1]==st[1] and rsget(m,0)==st[0]-1 and c.S==0xF0)
# !R-
def s(c,m): p=random.choice([0x3002+random.randrange(200),0x3100,0x3101,0x30FF]); v=R(); rsset(m,[p,0x2222]); push(c,v); return (p,v)
run('x_rsm',s,lambda c,m,st: (m[st[0]-2]|m[st[0]-1]<<8)==st[1] and rsget(m,0)==st[0]-2 and c.S==0xF0)
# K
def s(c,m): v=R(); rsset(m,[0x3000,v,0x4444]); return v
run('x_k',s,lambda c,m,v: pull(c)==v and m[0x14]==0x90)
# EX
def s(c,m):
    p=R(); q=R(); rsset(m,[q,0x5555]); m[0x16]=p>>8; m[0x11]=p&255; return (p,q)
run('x_ex',s,lambda c,m,st: (m[0x16]<<8|m[0x11])==st[1] and rsget(m,0)==st[0] and rsget(m,1)==0x5555 and m[0x14]==0x90)
print('tests',n,'failures',bad)
