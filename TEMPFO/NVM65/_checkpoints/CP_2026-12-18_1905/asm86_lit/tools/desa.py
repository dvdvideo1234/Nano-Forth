"""desa.py - чете опкодните таблици на ASM DESA (4TH.SCR блокове 267-274)"""
import re
def load(path='/mnt/user-data/uploads/Nano-Forth/4TH.SCR', first=267, last=274):
    b=open(path,'rb').read(); txt=[]
    for n in range(first,last+1):
        t=b[n*1024:(n+1)*1024].decode('cp866')
        for i in range(16):
            l=t[i*64:(i+1)*64]
            l=re.sub(r'(^|\s)\\\s.*$','',l)        # \ коментар
            l=re.sub(r'\(\s[^)]*\)','',l)           # ( коментар )
            txt.append(l)
    toks=' '.join(txt).split()
    D={}; flags=set(); stack=[]; i=0
    def num(t):
        if t=='1H': return 16
        try: return int(t,16)
        except: return None
    while i<len(toks):
        t=toks[i]
        if re.fullmatch(r'\?[A-Z0-9\'"]+',t):
            for f in ({'?S':['?G1','?G2','?G3']}.get(t,[t])): flags^={f}
            i+=1; continue
        if t=='FAMILY':
            step,base,cnt=stack[-3:]; stack=stack[:-3]; kind=toks[i+1]; i+=2; v=base
            for k in range(cnt):
                nm=toks[i]; i+=1
                if nm!='--': D[nm]=(kind,v,frozenset(flags))
                v+=step
            continue
        if t in ('BOP','WOP','FIX|') and stack:
            v=stack.pop(); nm=toks[i+1]; D[nm]=(t,v,frozenset(flags)); i+=2; continue
        v=num(t)
        if v is not None and not t.endswith(','): stack.append(v)
        else: stack=[] if t in (':',';') else stack
        i+=1
    return D
if __name__=='__main__':
    D=load()
    ops={k:v for k,v in D.items() if v[0]!='FIX|'}
    print(len(D),'имена,',len(ops),'инструкции')
    for k,(kind,v,f) in sorted(ops.items(), key=lambda x:(x[1][1]&0xFF,x[1][1])):
        print('%-8s %s %04X %s'%(k,kind,v,' '.join(sorted(f))))
