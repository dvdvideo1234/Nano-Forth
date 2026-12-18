import sys; sys.argv=['x']
exec(open('bench.py',encoding='cp1251').read().split('def main():')[0])
L=['Z',' '.join(['DUP DROP']*12),' '.join(['1 DROP']*12),' '.join(['12345 DROP']*12)]
text=': Z ;\r1\r'+'\r'.join(L)+'\r\r'
o1,e1=run_nvm(text); t1=lines_timing(e1,0)[2:]
o2,e2,s=run_vm65(vm65_vocab(),text); t2=lines_timing(e2,0)[2:]
for l,a,b in zip(L,t1,t2): print('%-30s %9d %9d  %.2f'%(l[:30],a-t1[0],b-t2[0],(a-t1[0])/max(1,b-t2[0])))
