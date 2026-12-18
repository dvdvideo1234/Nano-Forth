import sys; sys.path.insert(0,'/home/claude/nvm65/new6502')
import nibforth, cpu6502, asm6502, host
src=open('/home/claude/nvm65/new6502/N65FORTH.src',encoding='utf-8').read()
org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
k=open('/home/claude/nvm65/new6502/kernel.f',encoding='utf-8').read()
k=k.replace(": COLD ,<`",": XTS: BEGIN TOKEN WHILE DROP TOKN NUMBER ABORT? =: REPEAT DROP ;   \\ xt ИМЕ xt ИМЕ ... до края на реда\n: COLD ,<`")
x=nibforth.build(k,base=sym['forth'])
g=x.glue; n=x.mem[g]|x.mem[g+1]<<8; d=bytes(x.mem[g+2:g+2+n])
ents=[]; a=0
while d[a]:
    h=d[a]; L=h&7; S=h>>3; ents.append((d[a:a+1+L+S],d[a+1:a+1+L].decode('latin1'),d[a+1+L]|d[a+2+L]<<8,S,d[a+3+L] if S==3 else None)); a+=1+L+S
KEEP={'=:','=M','LOAD','XTS:'}
keep=[e for e in ents if e[1] in KEEP]; rest=[e for e in ents if e[1] not in KEEP][::-1]
mini=b''.join(e[0] for e in keep)+b'\0'
lines=[]; cur=[]
for _,nm,xt,S,m in rest:
    if S==3:
        if cur: lines.append('XTS: '+' '.join(cur)); cur=[]
        lines.append('%d %d =M %s'%(m,xt,nm))
    else:
        cur.append('%d %s'%(xt,nm))
        if len(cur)==12: lines.append('XTS: '+' '.join(cur)); cur=[]
if cur: lines.append('XTS: '+' '.join(cur))
voc='\n'.join(lines)+'\n'
img=bytearray(x.image()); gl=g-x.base
img[gl]=len(mini)&255; img[gl+1]=len(mini)>>8; img[gl+2:gl+2+len(mini)]=mini; img=img[:gl+2+len(mini)]
data=vm+bytes(img)
print('VOCAB',len(voc),'байта,',len(lines),'реда'); print(lines[0][:120])
def run(text,files,lim=3*10**8):
    mem=bytearray(65536); mem[0x300:0x300+len(data)]=data
    h=host.Host(mem,text,files); c=cpu6502.CPU(mem,rd={a:h.rd for a in host.Host.RD},wr={a:h.wr for a in host.Host.WR},bios=h.bios); c.pc=sym['init']
    try:
        while c.steps<lim: c.step()
    except host.Done: pass
    return h.out.decode('latin1'),c.steps
o0,s0=run('LOAD X\n',{'X':''})
o1,s1=run('LOAD VOCAB\n: SQ DUP * ; 5 SQ . 1 2 + . $FF .\n',{'VOCAB':voc})
print(o1[-150:]); print('LOAD VOCAB: инструкции',s1-s0,' на дума',(s1-s0)//len(rest))
