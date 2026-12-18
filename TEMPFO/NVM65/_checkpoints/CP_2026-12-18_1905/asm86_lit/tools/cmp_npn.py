import json,sys
sys.path.insert(0,'.')
from suite_npn import S
from capstone import *
md=Cs(CS_ARCH_X86,CS_MODE_16)
def dis(h):
    b=bytes.fromhex(h); out=[]; 
    for i in md.disasm(b,0): out.append((i.mnemonic+' '+i.op_str).strip())
    n=sum(len(bytes.fromhex(h)) for _ in [0])
    tot=sum(i.size for i in md.disasm(b,0))
    if tot!=len(b): out.append('<излишни байтове>')
    return ' ; '.join(out)
def norm(s): return s.replace('word ptr ','').replace('byte ptr ','').replace('es:','es: ').replace('  ',' ')
exp=json.load(open('nasm_exp.json')); res=json.load(open(sys.argv[1]))
ok=bad=miss=0; rows=[]
for i,(n,p) in enumerate(S):
    e=exp[i]; r=res.get(str(i))
    if r is None: miss+=1; rows.append((n,'НЯМА','')); continue
    a,b=dis(e),dis(r)
    same = norm(a)==norm(b) or e==r
    if same: ok+=1
    else: bad+=1
    rows.append((n,'OK' if same else 'ГРЕШНО', '' if same else 'очаквано %s [%s], получено %s [%s]'%(e,a,r,b)))
for n,s,d in rows:
    if s!='OK': print('%-20s %-7s %s'%(n,s,d))
print('OK=%d ГРЕШНО=%d НЯМА=%d от %d'%(ok,bad,miss,len(S)))
