import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nvm import NVM
import nibforth, host
class Done(Exception): pass
def run(src_kernel, text, maxsteps=40_000_000, x=None, files=None):
    x=x or nibforth.build(open(src_kernel).read())
    mem=bytearray(65536); img=x.image(); mem[x.base:x.base+len(img)]=img
    h=host.Host(mem,text,files)
    x.vmsyms()
    n=NVM(mem,hr={a:(lambda a=a: h.rd(a)) for a in host.Host.RD},hw={a:(lambda v,a=a: h.wr(a,v)) for a in host.Host.WR},bios=h.bios,biosxt=x.vmsym['tobios'])
    n.rs=[0xFFFE]; n.pc=x.base
    try:
        while n.steps<maxsteps: n.step()
    except host.Done: pass
    return h.out.decode('latin1'), n, x
if __name__=='__main__':
    o,n,x=run('kernel.f',sys.argv[1].replace('\\n','\n')+'\n')
    print(o); print('steps',n.steps)
