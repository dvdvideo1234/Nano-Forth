import sys,bisect
sys.path.insert(0,'../new6502')
import asm6502
from py65.devices.mpu6502 import MPU
from py65.memory import ObservableMemory
src=open('../new6502/N65FORTH.src',encoding='cp1251').read()
org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
labs=sorted((a,n) for n,a in sym.items() if 0x300<=a<0x802 and not n.startswith(('_','.')))
addrs=[a for a,_ in labs]
def prof(text,mark):
    mem=ObservableMemory(); mpu=MPU(memory=mem)
    data=open('../new6502/N65FORTH.bin','rb').read()
    for i,b in enumerate(data): mem[0x300+i]=b
    inp=list(text.encode()); state={'on':False,'n':0}
    def getc(a):
        if not inp: raise StopIteration
        c=inp.pop(0)
        if c==13: state['n']+=1; state['on']=(state['n']==mark)
        else: state['on']=False if state['n']>=mark else state['on']
        return c
    mem.subscribe_to_read([0xF004],getc); mem.subscribe_to_read([0xF008],lambda a:1); mem.subscribe_to_read([0xF00A],lambda a:0)
    mem.subscribe_to_write([0xF001],lambda a,v:None)
    mpu.pc=0x340; h={}
    try:
        while True:
            pc=mpu.pc; c0=mpu.processorCycles; mpu.step()
            if state['on']:
                i=bisect.bisect_right(addrs,pc)-1; n=labs[i][1] if i>=0 else '?'
                h[n]=h.get(n,0)+mpu.processorCycles-c0
    except StopIteration: pass
    return h
t=': B0 1000 TIMES| ;\r: B2 0 1000 TIMES| 1+ ;\rB0\rB2 DROP\r\r'
a=prof(t,3); b=prof(t,4)
ks=sorted(set(a)|set(b),key=lambda k:-(b.get(k,0)))
print('%-14s %9s %9s %9s'%('label','B0','B2','diff'))
for k in ks[:25]: print('%-14s %9d %9d %9d'%(k,a.get(k,0),b.get(k,0),b.get(k,0)-a.get(k,0)))
print('total',sum(a.values()),sum(b.values()))
