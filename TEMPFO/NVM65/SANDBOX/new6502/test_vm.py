# test_vm.py - runs N65FORTH.bin (built by build.py) on cpu6502 and the same input on the NVM emulator, compares outputs
#   py test_vm.py                 all tests_*.txt
#   py test_vm.py "7 3 * ."       one line
import sys, os, glob, time
d=os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0,d); os.chdir(d)
import cpu6502, asm6502, run_nvm
src=open('N65FORTH.src',encoding='cp1251').read()
org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
def run6502(text):
    cpu6502_run=cpu6502.run
    # cpu6502.run starts at $320; patch the start address via a JMP stub there is not possible ($320 is the table) -> local runner
    data=open('N65FORTH.bin','rb').read(); mem=bytearray(65536); mem[0x300:0x300+len(data)]=data
    inp=list(text.encode()); out=bytearray()
    def getc(a):
        if not inp: raise cpu6502.Done()
        return inp.pop(0)
    c=cpu6502.CPU(mem,rd={0xF004:getc,0xF008:lambda a:1,0xF00A:lambda a:0},wr={0xF001:lambda a,v:out.append(v)})
    c.pc=sym['init']
    try:
        while c.steps<400_000_000: c.step()
    except cpu6502.Done: pass
    return out.decode('latin1'),c.steps
tests=[sys.argv[1].replace('\\n','\n')+'\n'] if len(sys.argv)>1 else [open(f,encoding='cp1251').read() for f in sorted(glob.glob('tests_*.txt'))]
bad=0
for t in tests:
    t0=time.time(); o6,st=run6502(t); on,n,x=run_nvm.run('kernel.f',t)
    same=o6==on; bad+=not same
    print('OK ' if same else 'DIFF', repr(t[:40]), '6502 instr %d, NVM steps %d, %.1fs'%(st,n.steps,time.time()-t0))
    if not same or len(tests)==1: print('--- 6502:\n'+o6+'\n--- NVM:\n'+on)
print('failures',bad,'of',len(tests))
