# dosemu.py - minimal DOS .COM runner on unicorn (16-bit real mode, pip install unicorn)
# py dosemu.py FILE.COM ["input\nlines"] [--stack] [--v] [--cmd=command tail]
#   console: INT 21h 01/02/06/07/08/09/0A/0B/3F(stdin)/40(stdout)/4C, INT 16h 00/01, INT 10h 0E; screen writes to B800 are shown at the end
#   files are NOT emulated (open fails with CF=1)
import sys, struct
from unicorn import *
from unicorn.x86_const import *
SEG=0x1000; BASE=SEG*16
class Stop(Exception): pass
def run(path, inp=b'', maxins=50_000_000, verbose=False, files=None, cmd=b''):
    code=open(path,'rb').read()
    mu=Uc(UC_ARCH_X86, UC_MODE_16)
    mu.mem_map(0, 0x110000)
    psp=bytearray(256); psp[0:2]=b'\xCD\x20'; psp[2:4]=struct.pack('<H',0xA000); psp[0x80]=len(cmd); psp[0x81:0x81+len(cmd)]=cmd; psp[0x81+len(cmd)]=13
    mu.mem_write(BASE, bytes(psp)); mu.mem_write(BASE+0x100, code)
    for r in (UC_X86_REG_CS,UC_X86_REG_DS,UC_X86_REG_ES,UC_X86_REG_SS): mu.reg_write(r,SEG)
    mu.reg_write(UC_X86_REG_SP,0xFFFE); mu.mem_write(BASE+0xFFFE,b'\0\0')
    out=bytearray(); inq=bytearray(inp); st={'exit':None,'ins':0}
    def lin(seg,off): return seg*16+off
    def getkey():
        if not inq: raise Stop('input exhausted')
        return inq.pop(0)
    def hook_int(mu,intno,ud):
        ax=mu.reg_read(UC_X86_REG_AX); ah=ax>>8; al=ax&255
        dl=mu.reg_read(UC_X86_REG_DX)&255
        if intno==0x20: st['exit']=0; raise Stop('int 20h')
        if intno==0x21:
            if ah==0x4C: st['exit']=al; raise Stop('exit %d'%al)
            if ah==0x02: out.append(dl)
            elif ah==0x06:
                if dl==0xFF:
                    if inq: mu.reg_write(UC_X86_REG_AX,(ax&0xFF00)|getkey()); setzf(mu,0)
                    else: raise Stop('input exhausted')
                else: out.append(dl)
            elif ah in (0x01,0x07,0x08):
                k=getkey(); mu.reg_write(UC_X86_REG_AX,(ax&0xFF00)|k)
                if ah==0x01: out.append(k)
            elif ah==0x09:
                a=lin(mu.reg_read(UC_X86_REG_DS),mu.reg_read(UC_X86_REG_DX))
                while True:
                    c=mu.mem_read(a,1)[0]; a+=1
                    if c==36: break
                    out.append(c)
            elif ah==0x0A:
                a=lin(mu.reg_read(UC_X86_REG_DS),mu.reg_read(UC_X86_REG_DX)); mx=mu.mem_read(a,1)[0]; s=bytearray()
                while True:
                    k=getkey()
                    if k==13: break
                    if k==10: continue
                    if len(s)<mx-1: s.append(k); out.append(k)
                mu.mem_write(a+1,bytes([len(s)])+bytes(s)+b'\r'); out.extend(b'\r\n')
            elif ah==0x0B: mu.reg_write(UC_X86_REG_AX,(ax&0xFF00)|(0xFF if inq else 0))
            elif ah==0x30: mu.reg_write(UC_X86_REG_AX,0x0005)
            elif ah in (0x25,0x4A,0x1A,0x0E,0x19): pass
            elif ah==0x35: mu.reg_write(UC_X86_REG_ES,0); mu.reg_write(UC_X86_REG_BX,0)
            elif ah==0x2C: mu.reg_write(UC_X86_REG_CX,0); mu.reg_write(UC_X86_REG_DX,0)
            elif ah==0x2A: mu.reg_write(UC_X86_REG_CX,2026); mu.reg_write(UC_X86_REG_DX,0x0C0C)
            elif ah in (0x3D,0x3C,0x3F,0x40,0x3E,0x42):
                # minimal file support: stdout writes, everything else fails (CF=1, AX=2)
                if ah==0x40 and mu.reg_read(UC_X86_REG_BX) in (1,2):
                    n=mu.reg_read(UC_X86_REG_CX); a=lin(mu.reg_read(UC_X86_REG_DS),mu.reg_read(UC_X86_REG_DX))
                    out.extend(mu.mem_read(a,n)); mu.reg_write(UC_X86_REG_AX,n); setcf(mu,0)
                elif ah==0x3F and mu.reg_read(UC_X86_REG_BX)==0:
                    n=mu.reg_read(UC_X86_REG_CX); a=lin(mu.reg_read(UC_X86_REG_DS),mu.reg_read(UC_X86_REG_DX))
                    if not inq: raise Stop('input exhausted')
                    line=bytearray()
                    while inq and len(line)<n:
                        k=inq.pop(0); line.append(k)
                        if k==10: break
                    mu.mem_write(a,bytes(line)); mu.reg_write(UC_X86_REG_AX,len(line)); setcf(mu,0)
                else: mu.reg_write(UC_X86_REG_AX,2); setcf(mu,1)
            else:
                if verbose: print('[int21 AH=%02X unhandled]'%ah,file=sys.stderr)
        elif intno==0x16:
            if ah in (0,0x10): k=getkey(); mu.reg_write(UC_X86_REG_AX,k)
            elif ah in (1,0x11): setzf(mu,0 if inq else 1); mu.reg_write(UC_X86_REG_AX,inq[0] if inq else 0)
        elif intno==0x10:
            if ah==0x0E: out.append(al)
        else:
            if verbose: print('[int %02X]'%intno,file=sys.stderr)
    def setflag(mu,bit,v):
        f=mu.reg_read(UC_X86_REG_FLAGS); f=(f|bit) if v else (f&~bit)
        # flags are restored by IRET from the stack: patch the saved flags
        sp=mu.reg_read(UC_X86_REG_SP); ss=mu.reg_read(UC_X86_REG_SS)
        a=ss*16+((sp+4)&0xFFFF); sf=struct.unpack('<H',mu.mem_read(a,2))[0]
        sf=(sf|bit) if v else (sf&~bit); mu.mem_write(a,struct.pack('<H',sf))
    globals()['setcf']=lambda mu,v: setflag(mu,1,v)
    globals()['setzf']=lambda mu,v: setflag(mu,0x40,v)
    mu.hook_add(UC_HOOK_INTR,hook_int)
    # interrupt vectors -> IRET stubs so unicorn's INT pushes flags/cs/ip and we patch saved flags
    stub=0xF0000; mu.mem_write(stub,b'\xCF')
    for i in range(256): mu.mem_write(i*4,struct.pack('<HH',0,0xF000))
    scr={}
    def hook_vmem(mu,access,addr,size,value,ud):
        for i in range(size):
            a=addr+i-0xB8000
            if a%2==0: scr[a//2]=(value>>(8*i))&255
    mu.hook_add(UC_HOOK_MEM_WRITE,hook_vmem,begin=0xB8000,end=0xB8FFF)
    st['scr']=scr
    reason='?'
    try:
        mu.emu_start(BASE+0x100, 0, count=maxins)
        reason='instruction limit'
    except Stop as e: reason=str(e)
    except UcError as e:
        reason='CPU error %s at %04X:%04X'%(e,mu.reg_read(UC_X86_REG_CS),mu.reg_read(UC_X86_REG_IP))
    mu.scr=scr
    return out, reason, mu
def screen(mu):
    s=mu.scr
    if not s: return ''
    rows={}
    for p,c in s.items(): rows.setdefault(p//80,{})[p%80]=c
    L=[]
    for r in sorted(rows):
        line=''.join(chr(rows[r].get(x,32)) if 32<=rows[r].get(x,32)<127 else ' ' for x in range(80)).rstrip()
        if line: L.append('%2d|%s'%(r,line))
    return '\n'.join(L)
def stack(mu,n=6):
    sp=mu.reg_read(UC_X86_REG_SP); return [struct.unpack('<H',mu.mem_read(BASE+((sp+2*i)&0xFFFF),2))[0] for i in range(n)]
if __name__=='__main__':
    a=[x for x in sys.argv[1:] if not x.startswith('--')]
    inp=(a[1].replace('\\n','\n').replace('\n','\r')).encode('cp1251') if len(a)>1 else b''
    cmd=b''
    for x in sys.argv:
        if x.startswith('--cmd='): cmd=x[6:].encode()
    o,r,mu=run(a[0],inp,verbose='--v' in sys.argv,cmd=cmd)
    print(o.decode('cp1251','replace'))
    print('--- stop:',r)
    sc=screen(mu)
    if sc: print('--- screen (B800):'); print(sc)
    if '--stack' in sys.argv: print('SP=%04X'%mu.reg_read(UC_X86_REG_SP),['%04X'%w for w in stack(mu)])
