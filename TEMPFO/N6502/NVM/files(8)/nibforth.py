#!/usr/bin/env python3
# nibforth.py - cross compiler: Forth source -> NVM image (16 nibble ops, 4 per 16-bit cell)
import re, sys
OPN = dict(QJMP=0,QP2D=1,QPMUL=2,QNND=3,QIF=4,QJ=5,QDUP=6,QPOP=7,QIFM=8,QRSTP=9,QPSH=10,QRLDP=11,QRET=12,QXR=13,QXA=14,QSDIV=15)
RETCELL=0xC001
class W:
    def __init__(s,name,xt,imm=False,inline=False): s.name=name; s.xt=xt; s.imm=imm; s.inline=inline

class X:
    def __init__(s,base=0x1000,dtop=0x8000):
        s.base=base; s.dtop=dtop-1; s.dtop0=dtop; s.mem=bytearray(65536); s.mem[dtop-1]=0; s.here=base
        s.words={}; s.latest=dtop-1; s.equ={}; s.vars={}
        s.cur=None; s.slot=3; s.val=1
        s.ctl=[]; s.lastw=None; s.curw=None; s.inits=[]
    # ---- raw emit
    def comma(s,v):
        assert s.here%2==0,(hex(s.here))
        s.mem[s.here]=v&255; s.mem[s.here+1]=(v>>8)&255; s.here+=2
    def c(s,b): s.mem[s.here]=b&255; s.here+=1
    def align(s):
        if s.here&1: s.c(0)
    # ---- nibble packing (used for CODE bodies)
    def close(s):
        if s.cur is not None:
            s.mem[s.cur]=s.val&255; s.mem[s.cur+1]=s.val>>8; s.cur=None
    def _open(s):
        s.close(); s.cur=s.here; s.here+=2; s.val=1; s.slot=3
    def op(s,n,term=False):
        if s.cur is None: s._open()
        if s.slot==0 and n&1: s._open()
        if s.slot>=1: s.val|=n<<(4*s.slot)
        else: s.val=(s.val&0xfff0)|n|1
        s.slot-=1
        if term or s.slot<0 or n==12: s.close()
    def call(s,xt): s.close(); s.comma(xt)
    def lit(s,v): s.call(s.words['LIT'].xt); s.comma(v&0xffff)
    # ---- headers
    def header(s,name,imm=False,inline=False):
        # no links.  Code grows up from 'here'; entries grow DOWN from the top:
        #   [len|inline(0x40):1][name:len][xt:2]   (immediate = name ends with '`')
        # the dictionary ends with a 0 byte (sentinel) at the top.
        s.close(); s.align(); xt=s.here
        if imm: name=name+'`'
        size=len(name)+3
        s.dtop-=size; a=s.dtop
        s.mem[a]=len(name)|(0x40 if inline else 0)
        for i,ch in enumerate(name): s.mem[a+1+i]=ord(ch)
        s.mem[a+1+len(name)]=xt&255; s.mem[a+2+len(name)]=xt>>8
        s.latest=a
        return xt
    def define(s,name,imm=False,inline=False):
        xt=s.header(name,imm,inline); w=W(name,xt,imm,inline); s.words[name]=w; s.lastw=w; return w
    # ---- branches
    def mark(s,base):
        s.close(); a=s.here; s.comma(base|1); return a
    def resolve(s,a):
        s.close(); off=s.here-(a+2); assert -2048<=off<=2046 and off%2==0,off
        cell=s.mem[a]|s.mem[a+1]<<8
        cell=(cell&0xf000)|(off&0xffe)|1
        s.mem[a]=cell&255; s.mem[a+1]=cell>>8
    def back(s,target,base):
        s.close(); off=target-(s.here+2); assert -2048<=off<=2046 and off%2==0,off
        s.comma(base|(off&0xffe)|1)
    # ---- source handling
    def tokens(s,text):
        i=0; n=len(text)
        while i<n:
            while i<n and text[i].isspace(): i+=1
            if i>=n: break
            j=i
            while j<n and not text[j].isspace(): j+=1
            yield text[i:j]; i=j
    def compile(s,text):
        toks=[]; 
        # tokenise with special handling of comments and strings
        i=0; n=len(text); out=[]
        while i<n:
            while i<n and text[i].isspace(): i+=1
            if i>=n: break
            j=i
            while j<n and not text[j].isspace(): j+=1
            t=text[i:j]; i=j
            if out and out[-1][1]==':':
                out.append(('T',t)); continue
            if t=='\\':
                while i<n and text[i]!='\n': i+=1
                continue
            if t=='(':
                while i<n and text[i]!=')': i+=1
                i+=1; continue
            if t=='."':
                i+=1; k=text.index('"',i); out.append(('STR',text[i:k])); i=k+1; continue
            out.append(('T',t))
        s.toks=out; s.p=0
        while s.p<len(out): s.top()
    def nxt(s):
        k,t=s.toks[s.p]; s.p+=1; return t
    def num(s,t):
        try:
            if t.startswith('$'): return int(t[1:],16)
            if t.startswith('-$'): return -int(t[2:],16)
            return int(t,10)
        except ValueError: return None
    def top(s):
        k,t=s.toks[s.p]; s.p+=1
        T=t.upper() if k=='T' else t
        if T==':': s.colon(s.nxt().upper())
        elif T=='CODE': s.code()
        elif T=='VARIABLE':
            nm=s.nxt().upper(); w=s.define(nm); s.call(s.words['DOVAR'].xt); s.vars[nm]=s.here; s.comma(0)
        elif T=='INIT':
            nm=s.nxt().upper(); v=s.num(s.nxt()); a=s.vars[nm]; s.mem[a]=v&255; s.mem[a+1]=(v>>8)&255
        elif T=='EQU':
            raise Exception('EQU needs a value first')
        elif T=='IMMEDIATE': s.setimm()
        else:
            v=s.num(T)
            if v is not None and s.p<len(s.toks) and s.toks[s.p][1].upper()=='EQU':
                s.p+=1; s.equ[s.nxt().upper()]=v
            else: raise Exception('top-level?? '+T)
    def setimm(s):
        # IMMEDIATE: append '`' to the name of the newest entry (shift [len][name] down by one byte)
        w=s.lastw; w.imm=True; a=s.latest; ln=s.mem[a]&31; fl=s.mem[a]&0x40
        name=bytes(s.mem[a+1:a+1+ln])
        s.mem[a-1]=fl|(ln+1); s.mem[a:a+ln]=name; s.mem[a+ln]=ord('`')
        s.latest=a-1; s.dtop=a-1
    def code(s):
        name=s.nxt().upper(); imm=inline=False
        while True:
            k,t=s.toks[s.p]
            if t.upper()=='INLINE': inline=True; s.p+=1
            elif t.upper()=='IMMEDIATE': imm=True; s.p+=1
            else: break
        w=s.define(name,imm,inline)
        while True:
            t=s.nxt().upper()
            if t=='END-CODE': break
            n=OPN[t]
            s.op(n,term=(n in (4,8)))
        if inline: s.close(); s.comma(RETCELL)
        else: s.close()
    def colon(s,name):
        w=s.define(name); s.curw=w; s.ctl=[]
        while True:
            k,t=s.toks[s.p]; s.p+=1
            if k=='STR':
                s.call(s.words['(.")'].xt); s.close()
                b=t.encode(); s.c(len(b)); 
                for ch in b: s.c(ch)
                s.align(); continue
            T=t.upper()
            if T==';':
                s.op(12); break
            if T=='EXIT': s.op(12)
            elif T=='RECURSE': s.call(w.xt)
            elif T=='IF': s.ctl.append(s.mark(0x4000))
            elif T=='ELSE':
                a=s.mark(0x0000); s.resolve(s.ctl.pop()); s.ctl.append(a)
            elif T=='THEN': s.resolve(s.ctl.pop())
            elif T=='BEGIN': s.close(); s.ctl.append(s.here)
            elif T=='UNTIL': s.back(s.ctl.pop(),0x4000)
            elif T=='AGAIN': s.back(s.ctl.pop(),0x0000)
            elif T=='WHILE': a=s.mark(0x4000); b=s.ctl.pop(); s.ctl.append(a); s.ctl.append(b)
            elif T=='REPEAT': b=s.ctl.pop(); s.back(b,0x0000); s.resolve(s.ctl.pop())
            elif T=='DO': s.inl(s.words['(DO)']); s.close(); s.ctl.append(s.here)
            elif T=='LOOP': s.call(s.words['(LOOP)'].xt); s.back(s.ctl.pop(),0x4000)
            elif T=="[']":
                nm=s.nxt().upper(); s.lit(s.words[nm].xt)
            elif T in s.equ: s.lit(s.equ[T])
            elif T in s.words:
                x=s.words[T]
                if x.inline: s.inl(x)
                else: s.call(x.xt)
            else:
                v=s.num(T)
                if v is None: raise Exception('unknown word '+T+' in '+name)
                s.lit(v)
        assert not s.ctl,('unbalanced',name,s.ctl)
    def inl(s,w):
        a=w.xt
        while True:
            c=s.mem[a]|s.mem[a+1]<<8
            if c==RETCELL: break
            cl=c-1
            for k in (3,2,1,0):
                n=(cl>>(4*k))&15
                if n==0: break
                s.op(n,term=(n in (4,8)))
            a+=2
    def finish(s,cold):
        s.close()
        s.mem[s.base]=s.words[cold].xt&255; s.mem[s.base+1]=s.words[cold].xt>>8
        for nm,val in (('DP',s.here),('LATEST',s.latest)):
            a=s.vars[nm]; s.mem[a]=val&255; s.mem[a+1]=val>>8
        s.end=s.here
    def image(s): return bytes(s.mem[s.base:s.here])
    def dict_image(s): return s.dtop,bytes(s.mem[s.dtop:s.dtop0])

def build(src,base=0x1000,dtop=0x8000):
    x=X(base,dtop); x.here=base+2    # first cell = call COLD (patched)
    x.compile(src)
    x.finish('COLD')
    return x
if __name__=='__main__':
    x=build(open(sys.argv[1]).read())
    open(sys.argv[2],'wb').write(x.image())
    print('image',hex(x.base),'-',hex(x.end),x.end-x.base,'bytes')
