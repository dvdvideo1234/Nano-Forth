import nibforth as nf, collections, sys
C=collections.Counter
src=open('kernel.f',encoding='cp1251').read()
x=nf.X(0x53A,0x8000); x.here=0x53A+2
nibcells=set(); callcells={}; kinds={}
orig_open=nf.X._open; orig_call=nf.X.call; orig_colon=nf.X.colon; orig_code=nf.X.code
def _open(s): orig_open(s); nibcells.add(s.cur)
def call(s,xt): s.close(); callcells[s.here]=xt; orig_call(s,xt)
colons=set(); codes=set()
def colon(s,name): colons.add(name); orig_colon(s,name)
def code(s,macro): 
    nm=s.toks[s.p][1].upper(); codes.add(nm); orig_code(s,macro)
nf.X._open=_open; nf.X.call=call; nf.X.colon=colon; nf.X.code=code
x.compile(src); x.finish('COLD')
words=sorted(((w.xt,n) for n,w in x.words.items()))
def owner(a):
    o=None
    for xt,n in words:
        if xt<=a: o=n
        else: break
    return o
mem=x.mem
OPN={v:k[1:] for k,v in nf.OPN.items()}
ops=C(); opslot=C(); grams={2:C(),3:C(),4:C()}; lastop=C(); ends=C(); fill=C()
ctxops={'colon':C(),'code/macro':C()}
for a in sorted(nibcells):
    if a>=x.glue: continue
    c=mem[a]|mem[a+1]<<8
    if not c&1: continue
    cl=c-1; seq=[]
    for k in (3,2,1,0):
        n=(cl>>(4*k))&15
        if n==0 and k<3 or (n==0 and k==3 and cl==0): break
        seq.append((n,k))
        if n in (4,8,12): break
    ow=owner(a); ctx='colon' if ow in colons else 'code/macro'
    for n,k in seq: ops[n]+=1; opslot[(n,k)]+=1; ctxops[ctx][n]+=1
    nz=[n for n,k in seq]
    fill[len(seq)]+=1
    for L in (2,3,4):
        for i in range(len(nz)-L+1): grams[L][tuple(nz[i:i+L])]+=1
    if seq: lastop[seq[-1][0]]+=1
tot=sum(ops.values())
print('NIB CELLS',len([a for a in nibcells if a<x.glue]),'OPS',tot)
print('\nSTATIC op frequency (all code in image):')
for n in range(16): print('%2d %-5s %5d %5.1f%%   colon:%4d  code/macro:%4d'%(n,OPN[n],ops[n],100*ops[n]/tot,ctxops['colon'][n],ctxops['code/macro'][n]))
print('\nBY SLOT (k=3 first nibble .. k=0 last):')
print('op     k3   k2   k1   k0')
for n in range(16): print('%-5s %4d %4d %4d %4d'%(OPN[n],*(opslot[(n,k)] for k in (3,2,1,0))))
print('\nOps per nibble cell:',sorted(fill.items()))
print('\nLast op of a cell:',[(OPN[k],v) for k,v in lastop.most_common()])
for L in (2,3,4):
    print('\nTop %d-grams:'%L,[(' '.join(OPN[o] for o in k),v) for k,v in grams[L].most_common(12)])
# calls
tgt=C(); 
for a,xt in callcells.items():
    if a<x.glue: tgt[xt]+=1
inv={}
for n,w in x.words.items(): inv.setdefault(w.xt,n)
print('\nCALL CELLS',sum(tgt.values()),' distinct targets',len(tgt))
print('Top call targets:',[(inv.get(xt,hex(xt)),v) for xt,v in tgt.most_common(30)])
import json
json.dump({'ops':{OPN[n]:ops[n] for n in ops}},open('static_ops.json','w'))
