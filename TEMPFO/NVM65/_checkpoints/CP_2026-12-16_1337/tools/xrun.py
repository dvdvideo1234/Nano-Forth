import sys, time; sys.path.insert(0,'/home/claude/nvm65/new6502')
import nibforth, asm6502, host, nvm
D='/home/claude/nvm65/new6502/'
src=open(D+'N65FORTH.src',encoding='utf-8').read()
org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
kern=open(sys.argv[1] if len(sys.argv)>1 else D+'kernel.f',encoding='utf-8').read()
# KT: ядрото без CODE>/ASM (етап 5) - (FINDX) става празна дума
i=kern.find(': (FINDX) CODE>'); j=kern.find('END-ASM',i)
kt=kern[:i]+': (FINDX) ;'+kern[j+7:] if i>=0 else kern
# домакинът: същото ядро, сглобено на $3000, без махане на имената
hx=nibforth.build(kern,base=0x3000,strip=False)
vms=''.join('$%X VMSYM %s\n'%(v,k.upper()) for k,v in sorted(sym.items()))
L1=lambda s: s.encode('utf-8').decode('latin1')
files={'XCOMP.F':L1(open(D+'XCOMP.F',encoding='utf-8').read()),'VMSYMS.F':vms,'KT.F':L1(kt)}
mem=bytearray(65536); img=hx.image(); mem[hx.base:hx.base+len(img)]=img
h=host.Host(mem,'LOAD XCOMP.F\nLOAD VMSYMS.F\nXCOMP KT.F\nXIMAGE SAVE OUT.BIN\n',files)
hx.vmsyms()
n=nvm.NVM(mem,bios=h.bios,biosxt=hx.vmsym['bios'],native=nvm.natives(hx)); n.rs=[0xFFFE]; n.pc=hx.base
t0=time.time()
try:
    while n.steps<300_000_000: n.step()
except host.Done: pass
except Exception as e: print('EXC',e, hex(n.pc))
print(h.out.decode('latin1')[-1500:]); print('steps',n.steps,'%.1fs'%(time.time()-t0))
out=h.wfiles.get('OUT.BIN')
# еталон: nibforth без SHORTLIT и без опашкови извиквания, на $084C
nibforth.SHORTLIT=False
class X2(nibforth.X):
    def __init__(s,*a,**k): super().__init__(*a,**k); s.tail=False
nibforth.X=X2
rx=nibforth.build(kt,base=0x084C); ref=rx.image()
if out is None: print('няма OUT.BIN'); sys.exit()
print('XCOMP',len(out),'еталон',len(ref))
names=sorted((w.xt,nm) for nm,w in rx.words.items() if w.xt is not None)
def where(a):
    c=[nm for xt,nm in names if xt<=a]; return c[-1] if c else '?'
diff=[k for k in range(min(len(out),len(ref))) if out[k]!=ref[k]]
print('разлики',len(diff))
for k in diff[:25]: a=0x84C+k; print(hex(a),where(a),hex(out[k]),hex(ref[k]))
# новият образ работи ли (NVM): на $084C, стартира се от клетка 0
mem2=bytearray(65536); mem2[0x84C:0x84C+len(out)]=out
h2=host.Host(mem2,': SQ DUP * ; 5 SQ . 1 2 + . $FF . HEX 10 . DECIMAL 7 CONST C7 C7 . 3 VALUE V 4 TO V V .\nLOAD DEMO\nSQUARE5 . FACT10 .\n',None)
n2=nvm.NVM(mem2,bios=h2.bios,biosxt=hx.vmsym['bios']); n2.rs=[0xFFFE]; n2.pc=0x84C
try:
    while n2.steps<5_000_000: n2.step()
except host.Done: pass
print(h2.out.decode('latin1'))
