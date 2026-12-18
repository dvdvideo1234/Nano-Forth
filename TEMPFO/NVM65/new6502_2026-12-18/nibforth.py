#!/usr/bin/env python3
# -*- coding: cp1251 -*-
# nibforth.py - cross compiler: Forth source -> NVM image (16 nibble ops, 4 per 16-bit cell)
import re, sys
OPN = dict(QJMP=0,QP2D=1,QDROP=2,QNND=3,QIF=4,QXOR=5,QDUP=6,QPOP=7,QNXT=8,QRSTP=9,QPSH=10,QRLDP=11,QRET=12,QXR=13,Q1P=14,QRDROP=15)
OPN.update({'(>':0,'(IF':4,'(IF-':8,'(X':12})   # имената на 0 4 8 12
EXTN={1:'+2/',2:'DROP',3:'NAND',5:'XOR',6:'DUP',7:'R>',9:'!R+',10:'>R',11:'@R+',13:'XR',14:'1+',15:'RDROP',16:'(PARS)',17:'(MEM=',18:'CMOVE>',19:'CMOVE',20:'A@',21:'A!',22:'EX',23:'U<',24:'(FIND)',25:'1-',26:'K',27:'C!R+',28:'C@R+',29:'+*',30:'R2@',31:'-/'}   # външните имена на останалите опкоди
EXT = {'QPARS':0,'QCMP':1,'QCMOVEU':2,'QCMOVE':3,'QA@':4,'QA!':5,'QEX':6,'QU<':7,'QFIND':8,'Q1-':9,'QK':10,'QC!R+':11,'QC@R+':12,'Q+*':13,'QR2@':14,'Q-/':15}
SHORTLIT = True
NAMEMAX = 7      # имената в речника: до 7 знака; непосредствените: до 6 + "`"
RETCELL=0xC001
MTDW={'MTD:':None,'MTD1:':1,'MTD2:':2}   # MTD: = обикновено заглавие (без тип, както MTD>); MTD1: / MTD2: (TO / AT) = тип 3 + байт MTD

class W:
    def __init__(s,name,xt,imm=False,macro=False,opc=None): s.name=name; s.xt=xt; s.imm=imm; s.inline=macro; s.opc=opc

class X:
    def __init__(s,base=0x1000,dtop=0x8000):
        s.base=base; s.dtop=dtop-1; s.dtop0=dtop; s.mem=bytearray(65536); s.mem[dtop-1]=0; s.here=base
        s.words={}; s.latest=dtop-1; s.equ={}; s.vars={}
        for n,nm in EXTN.items(): s.words[nm]=W(nm,None,False,True,n)   # опкодите с външни имена: вграждат се направо
        s.cur=None; s.slot=3; s.val=1
        s.ctl=[]; s.lastw=None; s.curw=None; s.inits=[]; s.patches=[]
        s.colons=set(); s.hnames={}; s.tstack=[]; s.fwdhere=-1; s.lastcall=-1; s.lastxt=-1; s.tail=True; s.tails=0; s.fwd=[]; s.creators={}; s.doescode={}; s.hsec={}; s.vsec=None; s.vocfiles={}
    # ---- raw emit
    def comma(s,v):
        assert s.here%2==0,(hex(s.here))
        s.mem[s.here]=v&255; s.mem[s.here+1]=(v>>8)&255; s.here+=2
    def c(s,b): s.mem[s.here]=b&255; s.here+=1
    def align(s):
        if s.here&1: s.c(0xEA)          # запълване с NOP на 6502 (както ALIGN в kernel-а)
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
    def esc(s,k,f):
        w=4*k-1; s.val|=(12<<(4*k))|((f&((1<<w)-1))<<1); s.slot=-1; s.close()
    def ext(s,i):
        need=2 if i<9 else 1
        if s.cur is None: s._open()
        if s.slot<need: s._open()
        s.esc(s.slot, i-13 if i<=12 else i-12)
    def shortlit(s,v):
        sv=v-65536 if v>=32768 else v
        if not (SHORTLIT and -1006<=sv<=1024): return False
        if s.cur is None: s._open()
        if s.slot<2 or (s.slot==2 and not -46<=sv<=64): s._open()
        k=s.slot; f=sv-18 if sv<=4 else sv-1
        s.esc(k,f); return True
    def call(s,xt): s.close(); s.lastcall=s.here; s.lastxt=xt; s.comma(xt)
    def lit(s,v):
        v&=0xffff
        if v==0: s.op(6); s.op(6); s.op(5); return          # 0 = DUP DUP XOR (3 нибъла, клетката остава отворена)
        if v==0xffff: s.op(6); s.op(6); s.op(5); s.op(6); s.op(3); return   # -1 = DUP DUP XOR DUP NAND (както LIT, в kernel-а)
        if s.shortlit(v): return
        s.call(s.words['LIT'].xt); s.comma(v)
    # ---- headers
    def header(s,name,imm=False,flags=0,xt=None,mtd=None):
        # entry = [SSSSS LLL][name:len][xt:2] (+[MTD:1] when SSSSS=3)  (no padding; type SSSSS in bits 3-7: 0 none, 1 = 2 methods (TO), 2 = 3 methods (AT), 3 = method word (MTD = its number))
        # immediate = name ends with '`'.  code grows up from 'here'; entries grow DOWN from the top; a 0 byte ends the dictionary.
        s.close(); s.align()
        if xt is None: xt=s.here
        tick='`' if name.endswith('`') else ''
        full=name; base=name[:len(name)-len(tick)]
        if tick and len(base)>NAMEMAX-1: raise Exception('непосредствено име над %d знака + "`": %s'%(NAMEMAX-1,full))
        name=base[:NAMEMAX]+tick      # до 7 знака, "`" влиза в тях
        prev=s.hnames.get(name)
        if prev and prev!=full: print('nibforth: %s и %s съвпадат след рязане до %d знака -> %s'%(prev,full,NAMEMAX,name))
        s.hnames[name]=full
        n=len(name); size=n+3
        flags=0x18 if mtd is not None else 0x10   # SSSSS = байтове след името: 2 (xt) / 3 (xt + MTD)
        if mtd is not None: size+=1
        s.dtop-=size; a=s.dtop
        s.mem[a]=n|flags
        if mtd is not None: s.mem[a+n+3]=mtd
        for i,ch in enumerate(name): s.mem[a+1+i]=ch.encode('cp1251')[0]
        o=a+1+n; s.mem[o]=xt&255; s.mem[o+1]=xt>>8
        s.lastcall=-1                          # ново име: предишното извикване вече не е последно (иначе ; на празна дума го прави преход)
        s.latest=a; s.hsec[a]=s.vsec   # VOCAB> ИМЕ ... <VOCAB: записът отива във файла ИМЕ
        return xt
    def define(s,name,imm=False,macro=False,mtd=None):
        xt=s.header(name,imm,mtd=mtd); w=W(name,xt,imm,macro); s.lastw=w
        old=s.words.get(name); w.prev=old           # предишната дефиниция (видима, докато тази се компилира)
        if not (old is not None and not macro and (old.inline or old.opc is not None)): s.words[name]=w   # второ име на макрос: в kernel.f остава вграждане
        return w
    # ---- branches
    def mark(s,base):
        s.close(); a=s.here; s.comma(base|1); return a
    def resolve(s,a):
        s.close(); s.fwdhere=s.here; off=s.here-(a+2); assert -2048<=off<=2046 and off%2==0,off
        cell=s.mem[a]|s.mem[a+1]<<8
        if not cell&1:                         # CALL .. THEN: абсолютен адрес (извикване напред)
            s.mem[a]=s.here&255; s.mem[a+1]=s.here>>8; return
        cell=(cell&0xf000)|(off&0xffe)|1
        if cell==0x0001: cell=0x6201          # преход +0 ($0001 = машинен код) -> DUP DROP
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
        i=0; n=len(text); out=[]; lines=[]; ln=0; lp=0
        def add(tok):
            nonlocal ln,lp
            ln+=text.count('\n',lp,i0); lp=i0; out.append(tok); lines.append(ln)
        while i<n:
            while i<n and text[i].isspace(): i+=1
            if i>=n: break
            j=i
            while j<n and not text[j].isspace(): j+=1
            t=text[i:j]; i0=i; i=j
            if out and out[-1][1] in (':',"[']"):
                add(('T',t)); continue
            if t=='\\':
                while i<n and text[i]!='\n': i+=1
                continue
            if t=='(':
                while i<n and text[i]!=')': i+=1
                i+=1; continue
            if t=='."':
                i+=1; k=text.index('"',i); add(('STR',text[i:k])); i=k+1; continue
            if t.upper()=='ASM':                         # ASM ... END-ASM : 6502 код (асемблира се с asm6502 и символите на VM-а)
                k=text.upper().index('END-ASM',i); add(('ASM',text[i:k])); i=k+7; continue
            if t==',"':                                  # вграден низ с брояч в дефиниция
                i+=1; k=text.index('"',i); add(('CSTR',text[i:k])); i=k+1; continue
            add(('T',t))
        s.toks=out; s.tline=lines; s.p=0
        while s.p<len(out): s.top()
    def nxt(s):
        k,t=s.toks[s.p]; s.p+=1; return t
    def nxt_tok(s):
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
        elif T in MTDW: s.colon(s.nxt().upper(),mtd=MTDW[T])
        elif T=='CODE': s.code(False)
        elif T=='N:': s.code(True)            # N: име` нибъли ;  (същото като N: в kernel-а)
        elif T in ('CLARY','ALLOT'):           # n CLARY / n ALLOT : n нулеви байта
            for _ in range(s.tpop()): s.c(0)
        elif T=='VAR':                         # x VAR N : [xt: DOVAR][x]
            nm=s.nxt().upper(); v=s.tpop(); w=s.define(nm); s.call(s.words['DOVAR'].xt); s.vars[nm]=s.here; s.comma(v)
        elif T in ('VALUE','VECTOR','POINT'):  # x VALUE N : [TOSET / SETPOINT][xt: TOGET / TOGETX][x]  (тип 1 = 2 метода)
            nm=s.nxt().upper(); v=s.tpop(); s.close(); s.align(); s.comma(s.words['SETPOINT' if T=='POINT' else 'TOSET'].xt)
            xt=s.here; s.header(nm,xt=xt); w=W(nm,xt); s.words[nm]=w; s.lastw=w
            s.comma(s.words['TOGET' if T=='VALUE' else 'TOGETX'].xt); s.vars[nm]=s.here; s.comma(v)
        elif T=='CONST':                       # x CONST N : [xt: TOGET][x]
            nm=s.nxt().upper(); v=s.tpop(); s.close(); s.align()
            xt=s.here; s.header(nm,xt=xt); w=W(nm,xt); s.words[nm]=w; s.lastw=w
            s.comma(s.words['TOGET'].xt); s.vars[nm]=s.here; s.comma(v)
        elif T=='M:':                          # M: N текст ; : текстов макрос (както M: в kernel-а): името както е написано -> DOTXT "текст"
            nm=s.nxt().upper(); body=[]
            while True:
                t_=s.nxt()
                if t_==';': break
                body.append(t_)
            s.close(); s.align(); xt=s.here
            s.header(nm,xt=xt); s.words[nm]=W(nm,xt,nm.endswith('`')); s.lastw=s.words[nm]   # едно име, както е написано
            s.call(s.words['DOTXT'].xt); s.close()
            b=(' '.join(body)+' ').encode('cp1251'); s.c(len(b))
            for ch in b: s.c(ch)
            s.align()
        elif T=='CREATOR':                     # xt0..xtk-1 k CREATOR N INIT : [xt: DOES-кода на CREATOR][k][xtk-1..xt0][INIT]
            nm=s.nxt().upper(); ini=s.nxt().upper()   # ИНИЦ е задължителен
            k=s.tpop(); xts=[s.tpop() for _ in range(k)]   # от върха: xtk-1 .. xt0 (AT TO основният) = редът на методите
            s.close(); s.align(); xt=s.here; s.header(nm,xt=xt); s.words[nm]=W(nm,xt)
            s.comma(s.doescode['CREATOR']); s.comma(k)
            for x in xts: s.comma(x)
            s.comma(s.words[ini].xt)
            s.creators[nm]=(xts,ini)
        elif T=='=M':                          # n xt =M N : запис [3|L][N][xt][n] (метод / опкод)
            nm=s.nxt().upper(); xt=s.tpop(); n=s.tpop(); s.header(nm,xt=xt,mtd=n); w=W(nm,xt,nm.endswith('`')); s.words[nm]=w; s.lastw=w
        elif T=='OPCODE':                      # n OPCODE N` : запис [3|L][N][xt (OP][n]
            nm=s.nxt().upper(); n=s.tpop(); xt=s.words['(OP'].xt; s.header(nm,xt=xt,mtd=n)
            base=nm[:-1] if nm.endswith('`') else nm
            if not (base in s.words and s.words[base].opc is not None): w=W(nm,xt,nm.endswith('`')); s.words[nm]=w; s.lastw=w
        elif T=='=:':                          # xt =: N : второ име на xt (както =: във VM65)
            nm=s.nxt().upper(); xt=s.tpop(); s.header(nm,xt=xt)
            if not (nm in s.words and s.words[nm].inline):    # макросът остава вграждан в kernel.f
                w=W(nm,xt); s.words[nm]=w; s.lastw=w
        elif T=='+':                           # a b + на стека за дефиниране
            b=s.tpop(); s.tstack.append(s.tpop()+b)
        elif T=="'":                           # ' N : xt на стека за дефиниране (или етикет от VM-а)
            nm=s.nxt().upper()
            if nm in s.words: s.tstack.append(s.words[nm].xt)
            else: s.vmsyms(); s.tstack.append(s.vmsym[nm.lower()])
        elif T=='TO':                          # xt/x TO N : нова стойност в данните на N (VALUE / VECTOR ...)
            nm=s.nxt().upper(); v=s.tpop(); a=s.vars[nm]; s.mem[a]=v&255; s.mem[a+1]=(v>>8)&255
        elif T=='INIT':
            nm=s.nxt().upper(); v=s.num(s.nxt()); a=s.vars[nm]; s.mem[a]=v&255; s.mem[a+1]=(v>>8)&255
        elif T=='VOCAB>': s.vsec=s.nxt().upper()   # заглавията до <VOCAB -> двоичен файл ИМЕ (LOADV ИМЕ)
        elif T=='<VOCAB': s.vsec=None
        elif T=='EQU': s.equ[s.nxt().upper()]=s.tpop()
        elif T=='CLOSE': s.close()
        elif T=='HERE': s.close(); s.align(); s.tstack.append(s.here)
        elif T=='>,': s.colon(None)            # безименен код до ",<" (без RET)
        elif T=='MTD>': s.close(); s.align(); s.tstack.append(s.here); s.colon(None)   # безименен метод: xt на стека, код до ; или ,<
        elif T in s.creators:                  # x N1 N : както CREATOR-думата N1 в целта (методи, xt, данни x)
            xts,ini=s.creators[T]; nm=s.nxt().upper(); assert ini==',',ini
            s.close(); s.align(); xt=s.here+2*(len(xts)-1); s.header(nm,xt=xt); s.words[nm]=W(nm,xt)
            for x in xts: s.comma(x)
            s.vars[nm]=s.here; s.comma(s.tpop())
        else:
            v=s.num(T)
            if v is None: raise Exception('top-level?? '+T)
            s.tstack.append(v&0xffff)                 # число на стека за дефиниране (CONST VAR VALUE VECTOR POINT EQU)
    def tpop(s):
        if not s.tstack: raise Exception('няма начална стойност пред дефиницията')
        return s.tstack.pop()
    def code(s,macro):
        name=s.nxt().upper()
        if macro:
            s.close(); s.align()                    # името е както е написано ("име`"); второто име - явно с =:
            base=name[:-1] if name.endswith('`') else name
            w=s.define(name,imm=name.endswith('`'),macro=True); s.words[base]=w; s.comma(0); s.patches.append(s.here-2)
        elif name in s.words and s.words[name].opc is not None: s.header(name); w=None   # второ име на опкод: само заглавие
        else: w=s.define(name)
        last=None
        while True:
            t=s.nxt().upper()
            if t=='END-CODE' or (macro and t==';'):
                if not last==12: s.op(12)
                break
            if t in OPN:
                n=OPN[t]; s.op(n,term=(n in (4,8))); last=n
            elif t in EXT: s.ext(EXT[t]); last=None
            elif t in s.words and s.words[t].inline: s.inl(s.words[t]); last=None
            else: raise Exception('bad token in CODE '+t)
        s.close()
    def colon(s,name,mtd=None):
        w=s.define(name,mtd=mtd) if name is not None else None; s.curw=w; s.ctl=[]; usesrs=False
        RSTOK={'R>','>R','R@','I','J','K','XR','XA','EX','RDROP','R2DROP','RSKIP','R2SKIP','EXIT','@R+','!R+','R-','RECURSE','DO','LOOP','+LOOP','(IDO)',"[']"}
        while True:
            k,t=s.toks[s.p]; s.p+=1
            if k=='T' and t.upper() in RSTOK: usesrs=True
            if k=='T' and t.upper()=='CODE>':           # клетка $0001 = преход към машинния код след нея; следва ASM ... END-ASM
                s.close(); s.comma(0x6E25)              # DUP 1+ DROP IF (IF в слот 0): върхът -> cnt, машинен код след клетката
                k2,t2=s.toks[s.p]; s.p+=1; assert k2=='ASM','CODE> без ASM в '+str(name)
                code=s.asm(t2)
                for b in code: s.c(b)
                s.align(); s.lastcall=-1; break
            if k=='CSTR':
                s.close(); b=t.encode('cp1251'); s.c(len(b))
                for ch in b: s.c(ch)
                s.align(); continue
            if k=='STR':
                s.call(s.words['(.")'].xt); s.close()
                b=t.encode('cp1251'); s.c(len(b)); 
                for ch in b: s.c(ch)
                s.align(); continue
            T=t.upper()
            if T in ('(<=.<?','(D<=.<?'):              # обхват: след извикването - две сурови клетки A B
                s.call(s.words[T].xt); usesrs=True
                for _ in range(2): s.comma(s.num(s.nxt())&0xffff)
                s.lastcall=-1; continue
            if T in ('(LARY','(WARY','(BARY'):          # масив (както VM65): след извикването - сурови клетки (байтове при (BARY) до ";"
                T0=T; s.call(s.words[T].xt); s.close(); usesrs=True
                while True:
                    k,t=s.toks[s.p]; s.p+=1; T=t.upper()
                    if T==';': break
                    v=s.num(t)
                    v=v&0xffff if v is not None else s.words[T].xt
                    if T0=='(BARY': s.c(v&255)              # байтов масив: байтове
                    else: s.comma(v)
                if T0=='(BARY': s.align()
                s.lastcall=-1; break
            if T=='DOES>':                          # (DOES>) + кодът на метода (адресът се помни за CREATOR)
                s.call(s.words['(DOES>)'].xt); s.close(); s.doescode[w.name]=s.here; usesrs=True; s.lastcall=-1; continue
            if T==',<':                             # край на компилирането без RET (продължава в следващото)
                s.close()
                if w is not None and not usesrs: s.colons.add(w.name)
                break
            if T==';':
                lc=s.lastcall
                if (s.tail and s.cur is None and lc+2==s.here and s.lastxt in s.colonxt() and s.fwdhere!=s.here
                        and -2048<=s.lastxt-(lc+2)<=2046):
                    s.here=lc; s.comma(0x0001|((s.lastxt-(lc+2))&0xffe)); s.tails+=1
                else: s.op(12)
                if w is not None and not usesrs: s.colons.add(w.name)
                break
            if T=='EXIT': s.op(12)
            elif T=='RECURSE': s.call(w.xt)
            elif T=='IF': s.ctl.append(s.mark(0x4000))
            elif T=='-IF': s.op(6); s.call(s.words['0<'].xt); s.ctl.append(s.mark(0x4000))   # DUP 0< IF : блокът е при x < 0, x остава
            elif T=='ELSE':
                a=s.mark(0x0000); s.resolve(s.ctl.pop()); s.ctl.append(a)
            elif T=='THEN': s.resolve(s.ctl.pop())
            elif T in ('CALL','CALL`'): s.close(); s.ctl.append(s.here); s.comma(0)   # извикване напред, THEN го разрешава
            elif T=='BEGIN': s.close(); s.ctl.append(s.here)
            elif T=='FOR-':                         # N FOR- .. NEXT- : броячът е върхът на R (NEXT), точно N пъти
                s.op(10); a=s.mark(0x0000); s.ctl.append(s.here); s.ctl.append(a)
            elif T=='NEXT-': s.resolve(s.ctl.pop()); s.back(s.ctl.pop(),0x8000); s.op(15)   # на изхода RDROP
            elif T in (':`',':') or T in MTDW:   # ':' вътре в дефиниция = нов вход, продължава (както :` в kernel-а)
                s.close(); nm=s.nxt_tok().upper()
                if w is not None and not usesrs: s.colons.add(w.name)
                w=s.define(nm,mtd=MTDW.get(T)); s.curw=w; usesrs=False
            elif T=='TO':                          # TO X = 1 клетка: извикване на xt-2 (TOSET)
                nm=s.nxt().upper(); s.call(s.words[nm].xt-2)
            elif T=='CASE': s.ctl.append(None)
            elif T=='OF':
                s.inl(s.words['OVER']); s.inl(s.words['XOR']); s.close(); s.comma(0x4003)
                s.ctl.append(s.mark(0x0000)); s.op(2)
            elif T=='ENDOF':
                a=s.mark(0x0000); s.resolve(s.ctl.pop()); s.ctl.append(a)
            elif T=='CASE;':
                s.op(2)
                while s.ctl[-1] is not None: s.resolve(s.ctl.pop())
                s.ctl.pop()
            elif T=='UNTIL': s.back(s.ctl.pop(),0x4000)
            elif T=='AGAIN': s.back(s.ctl.pop(),0x0000)
            elif T=='WHILE': a=s.mark(0x4000); b=s.ctl.pop(); s.ctl.append(a); s.ctl.append(b)
            elif T=='REPEAT': b=s.ctl.pop(); s.back(b,0x0000); s.resolve(s.ctl.pop())
            elif T=='DO': s.inl(s.words['(DO)']); s.close(); s.ctl.append(s.here)
            elif T in ('LOOP','+LOOP'):            # (LOOP) / (+LOOP), NEXT назад към тялото, на изхода RDROP RDROP
                s.inl(s.words['(LOOP)' if T=='LOOP' else '(+LOOP']); s.back(s.ctl.pop(),0x8000); s.op(15); s.op(15)
            elif T=="[']":
                nm=s.nxt().upper(); s.lit(s.words[nm].xt)
            elif T in s.equ: s.lit(s.equ[T])
            elif T in s.words:
                x=s.words[T]
                if x is s.lastw:                       # последното име е скрито по време на компилиране (както FINDC / x_find $FF)
                    x=x.prev
                    if x is None: raise Exception('%s: самоизвикване по име - ползвай RECURSE'%T)
                if x.inline: s.inl(x)
                else: s.call(x.xt)
            else:
                v=s.num(T)
                if v is None:                          # препратка напред: разрешава се в finish()
                    s.call(0); s.fwd.append((s.lastcall,T,name)); continue
                s.lit(v)
        assert not s.ctl,('unbalanced',name,s.ctl)
    def asm(s,text):                           # 6502 код на адрес s.here; символите на VM-а (N65FORTH.src) са известни
        import asm6502
        s.vmsyms()
        org,b,sym=asm6502.assemble('  org $%04X\n'%s.here+text,extra_syms=s.vmsym)
        return b
    def vmsyms(s):                             # етикетите на VM-а (N65FORTH.src до nibforth.py)
        import asm6502, os
        if not hasattr(s,'vmsym'):
            d=os.path.dirname(os.path.abspath(__file__))
            src=open(os.path.join(d,'N65FORTH.src'),encoding='cp1251').read()
            s.vmsym=asm6502.assemble(src+'\n  align 2\nforth:\n')[2]
    def colonxt(s): return {s.words[n].xt for n in s.colons if n in s.words}
    def inl(s,w):
        if w.opc is not None:
            if w.opc<16: s.op(w.opc,term=(w.opc in (4,8)))
            else: s.ext(w.opc-16)
            return
        a=w.xt+2
        while True:
            cl=(s.mem[a]|s.mem[a+1]<<8)-1
            for k in (3,2,1,0):
                n=(cl>>(4*k))&15
                if n==12:
                    if k==0: return
                    f=(cl&((1<<(4*k))-1))>>1; w_=4*k-1
                    f=f-(1<<w_) if f>>(w_-1) else f
                    if f==0: return
                    lo=-4 if k==1 else -13
                    if lo<=f<=3: s.ext(f+13 if f<0 else f+12)
                    else: raise Exception('literal escape in macro')
                    break
                if n==0: break
                s.op(n,term=(n in (4,8)))
            a+=2
    def finish(s,cold):
        assert not s.tstack,('останали стойности на най-горното ниво',s.tstack)
        s.close(); s.align()
        s.mem[s.base]=s.words[cold].xt&255; s.mem[s.base+1]=s.words[cold].xt>>8
        for q in s.patches:
            x=s.words['DONIB'].xt; s.mem[q]=x&255; s.mem[q+1]=x>>8
        for a,nm,where in s.fwd:                   # препратки напред
            if nm not in s.words: raise Exception('unknown word '+nm+' in '+where)
            w=s.words[nm]; x=w.xt+2 if w.inline else w.xt
            s.mem[a]=x&255; s.mem[a+1]=x>>8
        d=bytes(s.mem[s.dtop:s.dtop0])
        kept=[]; a=0; s.stripped=[]; sec={}
        while d[a]:                                # обхожда записите [SSSSS LLL][име][S байта]
            h=d[a]; L=h&7; n=1+L+(h>>3)
            if s.strip and L and d[a+1]==0x60 and (h>>3)!=3: s.stripped.append(d[a+1:a+1+L].decode('latin1'))   # "`..." отпадат (не методите)
            elif s.hsec.get(s.dtop+a): sec.setdefault(s.hsec[s.dtop+a],[]).append(d[a:a+n])                   # VOCAB> ИМЕ: във файла
            else: kept.append(d[a:a+n])
            a+=n
        d=b''.join(kept)+b'\0'
        for nm,es in sec.items():                  # файл = [n:2][записите] (без 0) - LOADV ИМЕ го слага под T с S>T
            b=b''.join(es); s.vocfiles[nm]=bytes([len(b)&255,len(b)>>8])+b
        s.glue=s.here; s.gdst=s.dtop0-len(d)
        # glued block = [n bytes:2][dictionary bytes]; DP starts at the block (free memory after COLD moved it)
        n=len(d); s.mem[s.glue]=n&255; s.mem[s.glue+1]=n>>8
        s.mem[s.glue+2:s.glue+2+len(d)]=d
        s.end=s.glue+2+len(d)
        def setv(nm,val): a=s.vars[nm]; s.mem[a]=val&255; s.mem[a+1]=(val>>8)&255
        setv('H',s.glue); setv('T',s.dtop0)   # COLD: S>T го слага под $8000 и T = началото му
    def image(s): return bytes(s.mem[s.base:s.end])

def build(src,base=0x1000,dtop=0x8000,strip=True):
    x=X(base,dtop); x.strip=strip; x.here=base+2    # first cell = call COLD (patched)
    x.compile(src)
    x.finish('COLD')
    return x
if __name__=='__main__':
    x=build(open(sys.argv[1],encoding='cp1251').read())
    open(sys.argv[2],'wb').write(x.image())
    print('image',hex(x.base),'-',hex(x.end),x.end-x.base,'bytes')
