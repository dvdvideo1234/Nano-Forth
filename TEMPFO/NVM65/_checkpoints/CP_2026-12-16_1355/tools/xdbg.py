import sys; sys.path.insert(0,'/home/claude/nvm65/new6502')
import nibforth, asm6502, host, nvm
D='/home/claude/nvm65/new6502/'
src=open(D+'N65FORTH.src',encoding='utf-8').read()
org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
kern=open(D+'kernel.f',encoding='utf-8').read()
hx=nibforth.build(kern,base=0x3000,strip=False)
def run(text,files):
    mem=bytearray(65536); img=hx.image(); mem[hx.base:hx.base+len(img)]=img
    h=host.Host(mem,text,files); hx.vmsyms()
    n=nvm.NVM(mem,bios=h.bios,biosxt=hx.vmsym['bios'],native=nvm.natives(hx)); n.rs=[0xFFFE]; n.pc=hx.base
    try:
        while n.steps<50_000_000: n.step()
    except host.Done: pass
    return h.out.decode('latin1'),n,mem,h
