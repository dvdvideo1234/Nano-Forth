import asm6502, cpu6502, random
HEAD='''
tmp    equ $12
tmph   equ $13
ar_lo  equ $17
ar_hi  equ $18
src_lo equ $1b
src_hi equ $1c
len_lo equ $1d
len_hi equ $1e
  org $2000
'''
code=HEAD+open('find_p.asm',encoding='cp1251').read()+'\nnibdone:\n  nop\n'
org,b,sym=asm6502.assemble(code)
print('FIND bytes:',sym['nibdone']-sym['p_find'])
import sys; sys.path.insert(0,'/home/claude/proto')
import importlib.util
sp=importlib.util.spec_from_file_location('nf','/home/claude/proto/nibforth.py'); nf=importlib.util.module_from_spec(sp); sp.loader.exec_module(nf)
x=nf.build(open('/home/claude/proto/kernel.f',encoding='cp1251').read(),base=0x4CC)
a=x.latest; names=[]
while x.mem[a]:
    n=x.mem[a]&31; names.append((bytes(x.mem[a+1:a+1+n]).decode('latin1'),x.mem[a+1+n]|x.mem[a+2+n]<<8)); a+=n+3
def trunc(nm):
    imm=nm.endswith('`'); base=nm[:-1] if imm else nm
    return base[:6]+('`' if imm else '')
random.seed(21)
E=[]                          # (name, after-bytes)
for nm,xt in names:
    t=trunc(nm); sss=3 if random.random()<0.25 else 2           # 25% words with methods: xt + count byte
    after=bytes([xt&255,xt>>8])+(bytes([random.randrange(1,4)]) if sss==3 else b'')
    E.append((t,after))
top=0x7FFF-sum(1+len(n)+len(af) for n,af in E); p=top; addr=[]
mem=bytearray(65536)
for n,af in E:
    addr.append(p); mem[p]=len(af)<<3|len(n); mem[p+1:p+1+len(n)]=n.encode('latin1'); p+=1+len(n); mem[p:p+len(af)]=af; p+=len(af)
mem[0x7FFF]=0
def call(s_bytes,PL,PH,keymode=False):
    m=bytearray(mem); m[org:org+len(b)]=b
    s=0x7000; m[s:s+len(s_bytes)]=s_bytes
    c=cpu6502.CPU(m); c.S=0xF0
    for v in (s,top,PL|PH<<8): c.push(v>>8); c.push(v&255)
    c.pc=org
    while c.pc!=sym['nibdone']: c.step()
    flag=c.pull()|c.pull()<<8; ad=c.pull()|c.pull()<<8
    return ad,flag,s
def ref_name(name,skip):
    for i,(n,af) in enumerate(E):
        if i>=skip and n==name: return addr[i]
    return None
def ref_after(key,skip):
    for i,(n,af) in enumerate(E):
        if i>=skip and len(af)>=len(key) and af[:len(key)]==key: return addr[i]
    return None
ok=bad=0
for _ in range(500):
    mode=random.choice(['name','name','name','miss','after','skip','skipafter'])
    if mode in('name','skip'):
        i=random.randrange(len(E)); name=E[i][0]; sk=0 if mode=='name' else random.choice([0,1,2,5,min(i,255)])
        r=call(bytes([len(name)])+name.encode('latin1'),sk,0); exp=ref_name(name,sk)
    elif mode=='miss':
        name=''.join(random.choice('ABCXYZ') for _ in range(random.randrange(1,8))); r=call(bytes([len(name)])+name.encode('latin1'),0,0); exp=ref_name(name,0)
    else:
        i=random.randrange(len(E)); key=E[i][1][:2]; sk=0 if mode=='after' else random.choice([0,1,3])
        r=call(key,sk,2); exp=ref_after(key,sk)
    ad,flag,s=r
    good=(ad,flag)==((exp,1) if exp is not None else (s,0))
    if good: ok+=1
    else:
        bad+=1
        if bad<4: print('MISMATCH',mode,(ad,flag),exp)
print('tests',ok+bad,'ok',ok,'bad',bad,'| entries',len(E),'| entries with after=3:',sum(1 for _,af in E if len(af)==3))
