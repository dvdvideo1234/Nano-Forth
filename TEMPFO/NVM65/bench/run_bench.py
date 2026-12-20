# -*- coding: cp1251 -*-
# Sieve, fib, bubble, Queens, Hanoi: NVM65 на 6502, хардуерен модел, 65TOKEN (тактове на едно изпълнение)
#   NVM65   = папката с N65FORTH.src, kernel.f, nibforth.py ... (по подразбиране ../new6502_2026-12-18)
#   EMU6502 = папката nvm65 на хранилището emu6502 (fast6502.py); EMU6502LIB = библиотеката
#   TOK65   = 65TOKEN_NEW.ASM (хранилището DESASM, CLODE/VM6502); AS65 = асемблерът as65
import sys, os, re, subprocess, json
HERE=os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0,os.environ.get('EMU6502','emu6502/nvm65')); sys.path.insert(0,HERE)
WORK=os.environ.get('WORK',HERE)
import fast6502, tok_compile
SRC=open(os.path.join(HERE,'bench.f'),encoding='cp1251').read()
B=[('Sieve (8190)','BSIEVE',1899),('fib(20)','BFIB',6765),('bubble (200)','BBUB',201),('Queens (8)','BQ',92),('Hanoi (14)','BH',16383)]
R={}
# ---------- 65TOKEN ----------
TOK=open(os.environ.get('TOK65','65TOKEN_NEW.ASM'),'rb').read().decode('cp1251')
def tok_build(word):
    tail='''
    align 2
BOOT:
    cld
    nop
    ldx     #0
    stx     PC_LO
    dex
    txs
    dex
    stx     RSP_X
    jsr     TO4TH
    dw  N_LIT
CNTCELL:
    dw  1
    dw  P_FOR+1, BL2
BL1:
    dw  %s
BL2:
    dw  P_NEXT+1, BL1, P_HALT+1
    align 2
P_HALT:
    brk
    nop
'''%tok_compile.lab(word)+tok_compile.compile(SRC)
    i=TOK.index('_END_CODE:'); s=TOK[:i]+tail+'\n'+TOK[i:]
    open(os.path.join(WORK,'t.asm'),'w',encoding='cp1251').write(s)
    subprocess.run([os.environ.get('AS65','as65'),'-i','-h0','-t','-g','-lt.lst','-ot.bin','t.asm'],capture_output=True,cwd=WORK)
    lst=open(os.path.join(WORK,'t.lst'),encoding='latin1').read(); assert 'No errors in pass 2' in lst, lst[-800:]
    sym={m.group(1):int(m.group(2),16) for m in re.finditer(r'^\s*(\S+)\s*:\s*\$([0-9a-fA-F]+)',lst,re.M)}
    return open(os.path.join(WORK,'t.bin'),'rb').read(),sym
def tok_run(b,sym,n):
    c=fast6502.FCPU(); c.m[0x800:0x800+len(b)]=b; a=sym['CNTCELL']; c.m[a]=n; c.m[a+1]=0
    c.pc=sym['BOOT']; r=c.run(400_000_000); assert r==3 and c.pc==sym['P_HALT']+1,(r,hex(c.pc))
    return c.cycles, c.m[0x5FF0]|c.m[0x5FF1]<<8
for nm,w,exp in B:
    b,s=tok_build(w); c1,v=tok_run(b,s,1); c2,v2=tok_run(b,s,2)
    R.setdefault(nm,{})['65TOKEN']=c2-c1; R[nm]['65TOKEN ok']=(v==exp and v2==exp, v)
# ---------- NVM65 на 6502 ----------
D=os.path.abspath(os.environ.get('NVM65') or os.path.join(HERE,'..','new6502_2026-12-18')); sys.path.insert(0,D); os.chdir(D)
import asm6502, host, nibforth
src=open('N65FORTH.src',encoding='cp1251').read(); org,vm,sym=asm6502.assemble(src+'\n  align 2\nforth:\n')
kern=open('kernel.f',encoding='cp1251').read()
x=nibforth.build(kern+'\n'+SRC,base=sym['forth']); img=x.image()
def nvm6502(text):
    c=fast6502.FCPU(); c.m[0x300:0x300+len(vm)]=vm; c.m[sym['forth']:sym['forth']+len(img)]=img
    h=host.Host(c.m,text+'\n'); c.bios=h.bios; c.pc=sym['init']; c.run()
    assert ' ?' not in h.out.decode('latin1'), h.out[-200:]
    return c.cycles, c.m[0x5FF0]|c.m[0x5FF1]<<8
for nm,w,exp in B:
    c1,v=nvm6502(w); c2,v2=nvm6502(w+' '+w)
    R[nm]['NVM65 на 6502']=c2-c1; R[nm]['NVM ok']=(v==exp and v2==exp, v)
json.dump(R,open(os.path.join(HERE,'results.json'),'w',encoding='cp1251'),ensure_ascii=False,indent=1)
for nm in R: print(nm,R[nm])
# ---------- хардуерен модел (същия образ, на ниво NVM) ----------
import hwlib
x=nibforth.build(kern+'\n'+SRC,base=sym['forth'])
for nm,w,exp in B:
    a=hwlib.model(x,w); b=hwlib.model(x,w+' '+w)
    R[nm]['модел, просто']=b['simple']-a['simple']; R[nm]['модел, ниво 2 + 32 бита']=b['lvl2_32']-a['lvl2_32']
    R[nm]['модел ok']=(a['val']==exp and b['val']==exp, a['val'])
    print(nm, R[nm], flush=True)
json.dump(R,open(os.path.join(HERE,'results.json'),'w',encoding='cp1251'),ensure_ascii=False,indent=1)
