import sys
from py65.devices.mpu6502 import MPU
from py65.memory import ObservableMemory
class Done(Exception): pass
def run(binf,lines):
    mem=ObservableMemory(); mpu=MPU(memory=mem); d=open(binf,'rb').read()
    for i,b in enumerate(d): mem[0x300+i]=b
    text=''.join(l+'\n' for l in lines); inp=list(text.encode()); ev=[]
    def g(a):
        if not inp: raise Done()
        c=inp.pop(0); ev.append((mpu.processorCycles,c)); return c
    if 'pnat' in binf or 'orig' in binf:      # стар VM: портове в паметта
        mem.subscribe_to_read([0xF004],g); mem.subscribe_to_read([0xF008],lambda a:1); mem.subscribe_to_read([0xF00A],lambda a:0)
        mem.subscribe_to_write([0xF001],lambda a,v:None)
    # BIOS-заглушки за JSR $F000/$F004/$F008/$F00C (нов VM) -> портове $F201 / $F204
    stub={0xF000:[0x8C,0x01,0xF2,0x60], 0xF004:[0x4C,0x00,0xF1], 0xF008:[0x4C,0x10,0xF1], 0xF00C:[0x4C,0x10,0xF1],
          0xF100:[0xAC,0x04,0xF2,0xA9,0x01,0x60], 0xF110:[0xA9,0x00,0xA0,0x01,0x60]}
    for ad,bs in stub.items():
        for i,x in enumerate(bs): mem[ad+i]=x
    mem.subscribe_to_read([0xF204],g); mem.subscribe_to_write([0xF201],lambda a,v:None)
    mpu.pc=0x340
    try:
        while True: mpu.step()
    except Done: pass
    ends=[c for c,ch in ev if ch==10]; starts=[ev[0][0]]+[ev[i+1][0] for i,(c,ch) in enumerate(ev[:-1]) if ch==10]
    return [starts[i+1]-ends[i] for i in range(len(ends)-1)]
L=['1 DROP','12345 DROP','65535 DROP','-12345 DROP','12345 12345 12345 12345 12345 12345 12345 12345 DROP DROP DROP DROP DROP DROP DROP DROP','1 2 3 4 5 6 7 8 9 10 DROP DROP DROP DROP DROP DROP DROP DROP DROP DROP','DUP DROP','x']
for b in sys.argv[1:]:
    r=run(b,L); print(b); [print('  %8d  %s'%(c,l[:40])) for c,l in zip(r,L)]
