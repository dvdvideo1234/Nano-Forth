import sys,os
f=sys.argv[1]; out=sys.argv[2]; b=open(f,'rb').read()
n=len(b)//1024; res=[]
for i in range(n):
    blk=b[i*1024:(i+1)*1024]
    printable=sum(1 for c in blk if 32<=c<127 or c>=128)/1024
    if printable<0.97: res.append('### БЛОК %d: двоичен'%i); continue
    res.append('### БЛОК %d'%i)
    t=blk.decode('cp866')
    for l in range(16):
        line=t[l*64:(l+1)*64].rstrip()
        res.append(line)
open(out,'w').write('\n'.join(res)+'\n')
print(f,n,'блока')
