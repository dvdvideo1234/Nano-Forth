exec(open('/tmp/xrun_skip.py').read().split("t0=time.time()")[0].replace("n=nvm.NVM(","n=None and nvm.NVM(").replace("; n.rs=[0xFFFE]; n.pc=hx.base",""))
import cpu6502
mem=bytearray(65536); data=vm; mem[0x300:0x300+len(vm)]=vm
img=hx.image(); mem[hx.base:hx.base+len(img)]=img
c0=hx.words['COLD'].xt; mem[sym['forth']]=c0&255; mem[sym['forth']+1]=c0>>8          # трамплин: клетка на $084C = CALL COLD на домакина
h=host.Host(mem,'LOAD XCOMP.F\nLOAD VMSYMS.F\nXCOMP KT.F\nXIMAGE SAVE OUT.BIN\n',files)
c=cpu6502.CPU(mem,rd={a:h.rd for a in host.Host.RD},wr={a:h.wr for a in host.Host.WR},bios=h.bios); c.pc=sym['init']
t0=time.time()
try:
    while c.steps<400_000_000: c.step()
except host.Done: pass
print(h.out.decode('latin1')[-300:]); print('6502 инструкции',c.steps,'%.0fs'%(time.time()-t0))
out=h.wfiles.get('OUT.BIN'); print('OUT',len(out) if out else None)
nibforth.SHORTLIT=False
class X2(nibforth.X):
    def __init__(s,*a,**k): super().__init__(*a,**k); s.tail=False
nibforth.X=X2
ref=nibforth.build(kt,base=sym['forth']).image(); print('същият като еталона:', out==ref)
