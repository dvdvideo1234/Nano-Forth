import sys; sys.path.insert(0,'/home/claude/nvm65/new6502')
import cpu6502, asm6502, host
src=open('/home/claude/nvm65/new6502/N65FORTH.src',encoding='utf-8').read()
org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
def run(text):
    data=open('/home/claude/nvm65/new6502/N65FORTH.bin','rb').read(); mem=bytearray(65536); mem[0x300:0x300+len(data)]=data
    h=host.Host(mem,text); c=cpu6502.CPU(mem,rd={a:h.rd for a in host.Host.RD},wr={a:h.wr for a in host.Host.WR},bios=h.bios); c.pc=sym['init']
    try:
        while c.steps<50_000_000: c.step()
    except host.Done: pass
    return h.out.decode('latin1')
print(run(sys.argv[1].replace('\\n','\n')+'\n'))
