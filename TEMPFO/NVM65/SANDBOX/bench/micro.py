import sys; sys.argv=['x']
exec(open('bench.py',encoding='cp1251').read().split('def main():')[0])
B=[(': Z ;','Z'),(': B0 1000 TIMES| ;','B0'),(': B2 0 1000 TIMES| 1+ ; : R2 B2 DROP ;','R2'),(': B2B 0 1000 TIMES| 1+ 1+ ; : R2B B2B DROP ;','R2B'),
   (': B2C 0 1000 TIMES| 1+ 1+ 1+ 1+ ; : R2C B2C DROP ;','R2C'),(': B2D 0 1000 TIMES| 1+ 1+ 1+ 1+ 1+ 1+ 1+ 1+ ; : R2D B2D DROP ;','R2D'),
   (': BD 1000 TIMES| DUP DROP ; : RD 0 BD DROP ;','RD'),(': BD4 1000 TIMES| DUP DROP DUP DROP DUP DROP DUP DROP ; : RD4 0 BD4 DROP ;','RD4')]
defs=[d for d,_ in B]; runs=[r for _,r in B]
text='\r'.join(defs+runs)+'\r\r'
o1,e1=run_nvm(text); t1=lines_timing(e1,0)[len(defs):]
o2,e2,s=run_vm65(vm65_vocab(),text); t2=lines_timing(e2,0)[len(defs):]
for (d,r),a,b in zip(B,t1,t2): print('%-12s %10.1f %10.1f'%(r,(a-t1[0])/1000,(b-t2[0])/1000))
