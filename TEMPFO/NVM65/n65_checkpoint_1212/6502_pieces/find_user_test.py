import asm6502, cpu6502, random, sys, importlib.util
GET3W='''
_GET3W:
    clc
    db      $A9
_GET2W:
    sec
    pla
    tay
    pla
    tax
    pla
    sta     len_lo
    pla
    sta     len_hi
    bcs   _2W
    pla
    sta     ar_lo
    pla
    sta     ar_hi
_2W:
    pla
    sta     src_lo
    pla
    sta     src_hi
    txa
    pha
    tya
    pha
    lda       len_lo
    eor   #255
    tax
    lda       len_hi
    eor   #255
    sta       tmp
    ldy   #0
    rts
'''
HEAD='''
tmp    equ $12
tmph   equ $13
ar_lo  equ $17
ar_hi  equ $18
cl_lo   equ  $19
cl_hi   equ  $1A
src_lo equ $1b
src_hi equ $1c
len_lo equ $1d
pl equ $1d
len_hi equ $1e
ph equ $1e
  org $2000
'''
INV={'beq':'bne','bne':'beq','bcc':'bcs','bcs':'bcc','bmi':'bpl','bpl':'bmi'}
PATCHED=[]
def build(fixed):
    t=open('find_user.asm',encoding='cp1251').read()
    if fixed:
        t=t.replace("fnd_next:\n  jsr   skip1\n","fnd_next:\n  txa\n  and   #7\n  jsr   skip1\n")
    full=HEAD+t+GET3W+'\nnibdone:\n  nop\n'; cnt=0
    while True:
        try: return asm6502.assemble(full)
        except Exception as e:
            import re
            m=re.match(r'line (\d+): branch out of range',str(e))
            if not m: raise
            ln=int(m.group(1)); L=full.split('\n'); op,tg=L[ln-1].split()[:2]
            L[ln-1]='  %s   rng%d\n  jmp   %s\nrng%d:'%(INV[op],cnt,tg,cnt); cnt+=1; PATCHED.append((op,tg)); full='\n'.join(L)
sp=importlib.util.spec_from_file_location('nf','/home/claude/proto/nibforth.py'); nf=importlib.util.module_from_spec(sp); sp.loader.exec_module(nf)
x=nf.build(open('/home/claude/proto/kernel.f',encoding='cp1251').read(),base=0x4CC)
a=x.latest; names=[]
while x.mem[a]:
    n=x.mem[a]&31; names.append((bytes(x.mem[a+1:a+1+n]).decode('latin1'),x.mem[a+1+n]|x.mem[a+2+n]<<8)); a+=n+3
def trunc(nm):
    imm=nm.endswith('`'); base=nm[:-1] if imm else nm
    return base[:6]+('`' if imm else '')
random.seed(21); E=[]
for nm,xt in names:
    t=trunc(nm); sss=3 if random.random()<0.25 else 2
    af=bytes([xt&255,xt>>8])+(bytes([random.randrange(1,4)]) if sss==3 else b''); E.append((t,af))
top=0x7FFF-sum(1+len(n)+len(af) for n,af in E); p=top; addr=[]; mem=bytearray(65536)
for n,af in E:
    addr.append(p); mem[p]=len(af)<<3|len(n); mem[p+1:p+1+len(n)]=n.encode('latin1'); p+=1+len(n); mem[p:p+len(af)]=af; p+=len(af)
mem[0x7FFF]=0
def ref_name(name,skip):
    for i,(n,af) in enumerate(E):
        if i>=skip and n==name: return i
def ref_after(key,skip):
    for i,(n,af) in enumerate(E):
        if i>=skip and len(af)>=len(key) and af[:len(key)]==key: return i
def evaluate(fixed,N=600):
    org,b,sym=build(fixed); random.seed(33); ok=bad=hang=0; kinds={}
    for _ in range(N):
        mode=random.choice(['name','name','miss','skip','after','skipafter','long'])
        if mode in('name','skip'):
            i=random.randrange(len(E)); name=E[i][0]; sk=0 if mode=='name' else random.choice([0,1,2,5,min(i,255)]); s_b=bytes([len(name)])+name.encode('latin1'); PH=0; exp=ref_name(name,sk)
        elif mode=='miss':
            name=''.join(random.choice('ABCXYZ') for _ in range(random.randrange(1,8))); s_b=bytes([len(name)])+name.encode('latin1'); sk=0; PH=0; exp=ref_name(name,0)
        elif mode=='long':
            name='ABCDEFGHI'; s_b=bytes([len(name)])+name.encode(); sk=0; PH=0; exp=None
        else:
            i=random.randrange(len(E)); s_b=E[i][1][:2]; sk=0 if mode=='after' else random.choice([0,1,3]); PH=2; exp=ref_after(s_b,sk)
        m=bytearray(mem); m[org:org+len(b)]=b; s=0x7000; m[s:s+len(s_b)]=s_b
        c=cpu6502.CPU(m); c.S=0xF0
        for v in (s,top,sk|PH<<8): c.push(v>>8); c.push(v&255)
        c.pc=sym['p_find']
        while c.pc!=sym['nibdone']:
            c.step()
            if c.steps>300000: break
        if c.pc!=sym['nibdone']: hang+=1; continue
        flag=c.pull()|c.pull()<<8; ad=c.pull()|c.pull()<<8; AR=m[0x17]|m[0x18]<<8
        if exp is None: good=(ad,flag)==(s,0)
        else:
            lll=len(E[exp][0]); good=(ad,flag)==(addr[exp],1) and AR==addr[exp]+1+lll
        if good: ok+=1
        else:
            bad+=1; kinds[mode]=kinds.get(mode,0)+1
    return ok,bad,hang,kinds,sym['nibdone']-sym['skip1']
for fixed in (False,True):
    PATCHED.clear()
    ok,bad,hang,kinds,size=evaluate(fixed)
    print('range fix only' if not fixed else 'range fix + skip1 fix','| out-of-range branches turned into inverted branch + jmp:',PATCHED,'\n   ','| ok',ok,'wrong',bad,'hang',hang,'| wrong by mode',kinds,'| bytes (find+skip1+get3w+stub)',size)
