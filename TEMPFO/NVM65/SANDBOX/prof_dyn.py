import collections, sys, nvm, run_nvm, nibforth
C=collections.Counter
OPN={v:k[1:] for k,v in nibforth.OPN.items()}
ops=C(); opslot=C(); calls=C(); cellkind=C(); grams={2:C(),3:C()}; litv=C(); jmpcells=C(); lastop=C()
class P(nvm.NVM):
    litxt=None
    def step(s):
        c=s.rw(s.pc)
        if not c&1:
            calls[c]+=1; cellkind['call']+=1
            if c==P.litxt: litv[ (lambda v: v-65536 if v>=32768 else v)(s.rw(s.pc+2)) ]+=1
        else:
            cl=c-1; seq=[]
            for k in (3,2,1,0):
                n=(cl>>(4*k))&15
                if n==0:
                    if k==3: pass
                    seq.append((0,k)); break
                seq.append((n,k))
                if n in (4,8,12): break
            kind='jmp' if seq and seq[0][0]==0 else 'nib'
            cellkind[kind]+=1
            if kind=='jmp': jmpcells['JMP' if cl&0xfff else 'NOP']+=1
            else:
                for n,k in seq: ops[n]+=1; opslot[(n,k)]+=1
                nz=[n for n,k in seq]; lastop[nz[-1]]+=1
                for L in (2,3):
                    for i in range(len(nz)-L+1): grams[L][tuple(nz[i:i+L])]+=1
        super().step()
run_nvm.NVM=P
demo={'DEMO':': SQUARE5 5 DUP * ; : FACT10 1 11 1 DO I * LOOP ;\n'}
loads=[]
for f in ['tests_arith.txt','tests_blocks.txt','tests_methods.txt','tests_names_include.txt']:
    loads.append(open(f,encoding='cp1251').read())
# extra: compute-heavy + compile-heavy
loads.append(': SUMN 0 SWAP 0 DO I + LOOP ; 2000 SUMN . : PR 1 SWAP 2 DO DUP I /MOD DROP 0= IF 0 AND THEN LOOP ; 3000 PR .\n'+''.join(': W%d %d + DUP * ; %d W%d .\n'%(i,i,i,i) for i in range(40)))
x=nibforth.build(open('kernel.f',encoding='cp1251').read()); P.litxt=x.words['LIT'].xt
inv={}
for n,w in x.words.items(): inv.setdefault(w.xt,n)
tot_steps=0
for t in loads:
    o,n,_=run_nvm.run('kernel.f',t,files=demo,x=x); tot_steps+=n.steps
cells=sum(cellkind.values()); tot=sum(ops.values())
print('CELLS executed',cells,' (calls %d = %.1f%%, nibble cells %d = %.1f%%, jump cells %d = %.1f%%)'%(cellkind['call'],100*cellkind['call']/cells,cellkind['nib'],100*cellkind['nib']/cells,cellkind['jmp'],100*cellkind['jmp']/cells))
print('jump cells:',dict(jmpcells))
print('OPS executed (nibble cells only)',tot,' avg ops per nibble cell %.2f'%(tot/cellkind['nib']))
print('\nDYNAMIC op frequency:'); 
for n in range(16): print('%2d %-5s %9d %5.1f%%   by slot k3/k2/k1/k0: %s'%(n,OPN[n],ops[n],100*ops[n]/tot,'/'.join(str(opslot[(n,k)]) for k in (3,2,1,0))))
for L in (2,3): print('\nDynamic top %d-grams:'%L,[(' '.join(OPN[o] for o in k),v) for k,v in grams[L].most_common(10)])
print('\nLast op of executed cells:',[(OPN[k],v) for k,v in lastop.most_common(8)])
print('\nTop dynamic call targets:',[(inv.get(xt,hex(xt)),v) for xt,v in calls.most_common(25)])
print('\nTop dynamic literals:',litv.most_common(14), 'total LIT executed',sum(litv.values()))
print('literals in -1006..1024:',sum(v for k,v in litv.items() if -1006<=k<=1024),'of',sum(litv.values()))
