# -*- coding: cp1251 -*-
# търсене в ширина на най-късата последователност от размествания за дадена цел (ds, rs, A)
import random, sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from isa import VM
def search(ops,target,maxlen=9,seed=3):
    rnd=random.Random(seed)
    T=[([rnd.randrange(1,60000) for _ in range(4)],[rnd.randrange(1,60000) for _ in range(4)],rnd.randrange(1,60000)) for _ in range(3)]
    goal=tuple(target(list(d),list(r),a) for d,r,a in T)
    goal=tuple((tuple(d),tuple(r),a) for d,r,a in goal)
    start=tuple((tuple(d),tuple(r),a) for d,r,a in T)
    seen={start:[]}; front=[start]
    for L in range(maxlen):
        nf=[]
        for st in front:
            for op in ops:
                ns=[]
                ok=True
                for d,r,a in st:
                    if (op in ('DROP','>R','XR') and len(d)<2) or (op in ('R>','RDROP','XR','XA') and len(r)<2) or len(d)>7 or len(r)>7: ok=False; break
                    v=VM(d,r,bytearray(1)); v.HA=a; v.prim(op); ns.append((tuple(v.ds),tuple(v.rs),v.HA))
                if not ok: continue
                ns=tuple(ns)
                if ns in seen: continue
                seen[ns]=seen[st]+[op]
                if ns==goal: return seen[ns]
                nf.append(ns)
        front=nf
    return None
if __name__=='__main__':
    base=['DUP','DROP','>R','R>','XA']
    T={
     'XR':  lambda d,r,a: (d[:-1]+[r[-1]], r[:-1]+[d[-1]], a),
     'A@':  lambda d,r,a: (d+[a], r, a),
     'A!':  lambda d,r,a: (d[:-1], r, d[-1]),
     'SWAP':lambda d,r,a: (d[:-2]+[d[-1],d[-2]], r, a),
     'OVER':lambda d,r,a: (d+[d[-2]], r, a),
     'R2@': lambda d,r,a: (d+[r[-2]], r, a),
     'K':   lambda d,r,a: (d+[r[-3]], r, a),
    }
    for withxr in (True,False):
        ops=base+(['XR'] if withxr else [])
        print('с XR' if withxr else 'без XR')
        for k,f in T.items():
            if withxr and k=='XR': continue
            print(' ',k,search(ops,f,10))
