# -*- coding: cp1251 -*-
# bench.py - сравнение на скоростта NVM65 (new6502) и VM65 (65TOKEN) под py65 (такт по такт)
# py bench.py   -> таблица с тактове на ред за еднакви Forth програми
import os, re, sys
from py65.devices.mpu6502 import MPU
from py65.memory import ObservableMemory

NVM_BIN = r'../new6502/N65FORTH.bin'
VM65_DIR = None
for d in (os.path.expanduser('~/mnt/VM65'), r'..\..\..\VM65', '../../../VM65'):
    if os.path.isfile(os.path.join(d, '65TOKEN.bin')): VM65_DIR = d; break

class Done(Exception): pass

def lines_timing(events, nlines):
    # events: [(cycles, char)] при всяко четене на знак; ред завършва с CR/LF
    # време на ред k = тактове от последния знак на реда до първия знак на следващия
    ends=[]; starts=[]; newline=True
    for cyc,ch in events:
        if newline: starts.append(cyc); newline=False
        if ch in (10,13): ends.append(cyc); newline=True
    return [starts[i+1]-ends[i] for i in range(min(len(ends),len(starts)-1))]

# ---------------- NVM65 ----------------
def run_nvm(text):
    mem=ObservableMemory(); mpu=MPU(memory=mem)
    data=open(NVM_BIN,'rb').read()
    for i,b in enumerate(data): mem[0x300+i]=b
    inp=list(text.encode('latin1')); out=bytearray(); ev=[]
    def getc(addr):
        if not inp: raise Done()
        c=inp.pop(0); ev.append((mpu.processorCycles,c)); return c
    mem.subscribe_to_read([0xF004],getc)
    mem.subscribe_to_read([0xF008],lambda a:1)
    mem.subscribe_to_read([0xF00A],lambda a:0)
    mem.subscribe_to_write([0xF001],lambda a,v: out.append(v))
    mpu.pc=0x340
    try:
        while mpu.processorCycles<3_000_000_000: mpu.step()
    except Done: pass
    stk=[mem[0x100+i]|(mem[0x101+i]<<8) for i in range(mpu.sp+1,0x100,2)] if mpu.sp<0xFE else []
    return out.decode('latin1'), ev

# ---------------- VM65 ----------------
def vm65_syms():
    s={}
    for l in open(os.path.join(VM65_DIR,'65TOKEN.lst'),'rb').read().decode('latin1').split('\n'):
        m=re.match(r'^\s*(\S+) : \$([0-9a-fA-F]+)\s',l)
        if m: s[m.group(1)]=int(m.group(2),16)
    return s

def run_vm65(vocab, text):
    S=vm65_syms()
    mpu=MPU(); mem=mpu.memory
    data=open(os.path.join(VM65_DIR,'65TOKEN.bin'),'rb').read()
    for i,b in enumerate(data): mem[0x800+i]=b
    inc=list(vocab); keys=list(text.encode('latin1')); out=bytearray(); ev=[]
    mpu.pc=0x800
    def rts():
        sp=mpu.sp; lo=mem[0x100+((sp+1)&255)]; hi=mem[0x100+((sp+2)&255)]
        mpu.sp=(sp+2)&255; mpu.pc=((hi<<8)|lo)+1; mpu.processorCycles+=6
    try:
        while mpu.processorCycles<3_000_000_000:
            pc=mpu.pc
            if pc==0xF000: out.append(mpu.y); rts(); continue
            if pc==0xF004:
                if not keys: raise Done()
                c=keys.pop(0); ev.append((mpu.processorCycles,c)); mpu.y=c; mpu.a=1; rts(); continue
            if pc==0xF008: rts(); continue                     # INCLUDE: VOCAB вече е в inc
            if pc==0xF00C:
                if inc:
                    l=inc.pop(0).encode('latin1')[:255]
                    for i,b in enumerate(l): mem[0x200+i]=b if b>=32 else 32
                    mpu.a=0; mpu.y=len(l)
                else: mpu.a=0xFF; mpu.y=0xFF
                rts(); continue
            mpu.step()
    except Done: pass
    stk=[mem[0x100+i]|(mem[0x101+i]<<8) for i in range(mpu.sp+1,0x100,2)]
    return out.decode('latin1'), ev, stk

def vm65_vocab():
    S=vm65_syms()
    names={  # име -> етикет (P_ -> токен+1)
     '=:':None,':':'N_COLON',';`':'N_SEMICOLON','DUP':'P_DUP','DROP':'P_DROP','SWAP':'P_SWAP',
     'OVER':'P_OVER','ROT':'N_ROT','+':'N_ADD','1+':'P_INC','@':'N_FETCH','!':'N_STORE',
     '*':'N_UMUL','U/MOD':'N_UMDIVMOD','TIMES|':'N_XTIMES','EMIT':'N_EMIT','0=':'P_ZEQ',
     'IF`':'N_IF','THEN`':'N_THEN','BEGIN`':'N_BEGIN','UNTIL`':'N_UNTIL','1-':'P_DEC','-':'P_SUB',
     'AND':'P_AND','XOR':'P_XOR','NIP':'P_NIP','PUSH':'P_PUSH','POP':'P_POP','J':'P_J','EXECUTE':'N_EXECUTE'}
    v=[]
    for n,l in names.items():
        if l is None: continue
        t=S[l]+(1 if l.startswith('P_') else 0)
        v.append('%d =: %s'%(t,n))
    return v

BENCH=[
 ('празен ред (база)',          ': Z ;',                                   'Z'),
 ('цикъл без тяло 1000x',       ': B0 1000 TIMES| ;',                      'B0'),
 ('извикване на празна дума',   ': E ; : B1 1000 TIMES| E ;',              'B1'),
 ('1+ 1000x',                   ': B2 0 1000 TIMES| 1+ ; : R2 B2 DROP ;',  'R2'),
 ('ROT ROT SWAP OVER DROP',     ': B3 1 2 3 1000 TIMES| ROT ROT SWAP OVER DROP ; : R3 B3 DROP DROP DROP ;', 'R3'),
 ('литерал и +',                ': B4 0 1000 TIMES| 3 + ; : R4 B4 DROP ;', 'R4'),
 ('@ (четене от паметта)',      ': B5 1000 TIMES| 512 @ DROP ;',           'B5'),
 ('@ и ! (DUP @ SWAP !)',       ': B6 1000 TIMES| 512 DUP @ SWAP ! ;',     'B6'),
 ('* (16x16)',                  ': B7 1000 TIMES| 123 45 * DROP ;',        'B7'),
 ('U/MOD',                      ': B8 1000 TIMES| 12345 67 U/MOD DROP DROP ;', 'B8'),
 ('интерпретация 24 думи',      '',  ' '.join(['1 DROP 2 DUP + DROP']*4)),
 ('компилация (: + 16 думи + ;)','', ': C9 '+' '.join(['1 2 + DROP 3 DUP DROP DROP']*2)+' ;'),
]

def main():
    defs=[d for _,d,_ in BENCH if d]
    runs=[r for _,_,r in BENCH]
    text='\r'.join(defs+runs)+'\r\r'
    o1,e1=run_nvm(text); t1=lines_timing(e1,0)
    o2,e2,s2=run_vm65(vm65_vocab(),text); t2=lines_timing(e2,0)
    n=len(defs)
    t1=t1[n:n+len(runs)]; t2=t2[n:n+len(runs)]
    base1,base2=t1[0],t2[0]
    print('%-30s %12s %12s %8s'%('тест','NVM65 такта','VM65 такта','NVM/VM65'))
    for (nm,_,_),a,b in zip(BENCH,t1,t2):
        if nm.startswith('празен'):
            print('%-30s %12d %12d %8.2f'%(nm,a,b,a/b)); continue
        if nm.startswith('извикване') or '1000' in nm or nm in ('ROT ROT SWAP OVER DROP','литерал и +','@ (четене от паметта)','@ и ! (DUP @ SWAP !)','* (16x16)','U/MOD'):
            x,y=(a-base1)/1000,(b-base2)/1000
            print('%-30s %12.1f %12.1f %8.2f   (на завъртане)'%(nm,x,y,x/y))
        else:
            print('%-30s %12d %12d %8.2f   (целият ред)'%(nm,a-base1,b-base2,(a-base1)/(b-base2)))
    if '-v' in sys.argv:
        print('--- NVM65:\n'+o1+'\n--- VM65:\n'+o2)
main()
