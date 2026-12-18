import sys, os; sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from nvm import NVM
import nibforth
class Done(Exception): pass
def run(src_kernel, text, maxsteps=40_000_000, x=None, files=None):
    x=x or nibforth.build(open(src_kernel,encoding='cp1251').read())
    mem=bytearray(65536); img=x.image(); mem[x.base:x.base+len(img)]=img
    inp=list(text.encode()); out=bytearray(); files=files or {}
    st={'data':[], 'name':[], 'status':1}
    def getc():
        if not inp: raise Done()
        return inp.pop(0)
    def fwrite(v):                      # $F008 (lo) / $F009 (hi) = address of counted file name
        st['name'].append(v)
        if len(st['name'])==2:
            a=st['name'][0]|st['name'][1]<<8; st['name']=[]
            nm=bytes(mem[a+1:a+1+mem[a]]).decode('latin1').upper()
            if nm in files: st['data']=list(files[nm].encode()); st['status']=0
            else: st['data']=[]; st['status']=1
    def fbyte(): return st['data'].pop(0) if st['data'] else 0
    n=NVM(mem,hr={0xF004:getc,0xF008:lambda: st['status'],0xF00A:fbyte},hw={0xF001:lambda v: out.append(v),0xF008:fwrite,0xF009:fwrite})
    n.rs=[0xFFFE]; n.pc=x.base
    try:
        while n.steps<maxsteps: n.step()
    except Done: pass
    return out.decode('latin1'), n, x
if __name__=='__main__':
    o,n,x=run('kernel.f',sys.argv[1].replace('\\n','\n')+'\n')
    print(o); print('steps',n.steps)
