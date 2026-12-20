# -*- coding: cp1251 -*-
# host.py - BIOS на емулаторите (6502 и NVM), общ за cpu6502.py, run_nvm.py и test_vm.py
#   BIOS (както VM6502D на VM65): JSR $F000/$F004/$F008/$F00C, вход и изход в A:Y (A = старши, Y = младши)
#     $F000 EMIT    : Y = знак                       -> A:Y без промяна
#     $F004 KEY     :                                -> Y = знак, A <> 0 (има знак)
#     $F008 INCLUDE : A:Y = адрес на името (0 = затваря всички) -> 0 = отворен, 1 = няма такъв
#     $F00C BACCEPT : A:Y = максимална дължина       -> дължина на реда в $0200 или $FFFF (край на файла)
#     $F014 FCREATE : A:Y = адрес на името (0 = затваря файла за запис) -> 0 = отворен
#     $F018 FWRITE  : A:Y = адрес на блок [адрес:2][дължина:2] -> записаните байтове (добавя към файла)
#     $F010 BREAD   : A:Y = адрес                    -> целият останал текущ файл (двоичен) на адреса; брой байтове, файлът се затваря
#   (по-долу и старите портове в паметта - вече не се ползват от ядрото)
#   $F001  запис      : знак към изхода
#   $F004  четене     : следващ знак от клавиатурата
#   $F008/9 запис     : адрес на името на файл (низ с брояч) -> отваря го (стек от файлове); 0 = затваря всички
#   $F008  четене     : 0 = отворен, 1 = няма такъв файл
#   $F00C/D запис     : максимална дължина -> следващ ред от текущия файл в $0200 (управляващите знаци -> интервал)
#   $F00C/D четене    : дължината на реда; $FFFF = краят на файла (файлът се затваря)
class Done(Exception): pass
DEMO_FILES={
 'DEMO':': SQUARE5 5 DUP * ;\n: FACT10 1 11 1 DO I * LOOP ;\nLOAD DEMO2\n',
 'DEMO2':': CUBE DUP DUP * * ;\n3 CUBE .\n',
}
class Host:
    def __init__(s,mem,text,files=None):
        s.mem=mem; s.inp=list(text.encode()) if isinstance(text,str) else list(text); s.out=bytearray()
        s.files=DEMO_FILES if files is None else files; s.stack=[]; s.nm=[]; s.ml=[]; s.status=1; s.res=0; s.wfiles={}; s.wname=None
    def rd(s,a):
        if a==0xF004:
            if not s.inp: raise Done()
            return s.inp.pop(0)
        if a==0xF008: return s.status
        if a==0xF00C: return s.res&255
        if a==0xF00D: return s.res>>8
        return 0
    def wr(s,a,v):
        if a==0xF001: s.out.append(v); return
        if a in (0xF008,0xF009):
            s.nm.append(v)
            if len(s.nm)==2:
                ad=s.nm[0]|s.nm[1]<<8; s.nm=[]
                if ad==0: s.stack=[]; s.status=0; return
                nm=bytes(s.mem[ad+1:ad+1+s.mem[ad]]).decode('latin1').upper()
                if nm in s.files: s.stack.append(s.files[nm].split('\n')); s.status=0
                else: s.status=1
            return
        if a in (0xF00C,0xF00D):
            s.ml.append(v)
            if len(s.ml)==2:
                n=s.ml[0]|s.ml[1]<<8; s.ml=[]
                f=s.stack[-1] if s.stack else None
                while f is not None and f and f[-1]=='' and len(f)==1: f.pop()   # празният ред след последния \n
                if not f: 
                    if s.stack: s.stack.pop()
                    s.res=0xFFFF; return
                ln=f.pop(0).encode('latin1')[:n]
                ln=bytes(32 if c<32 else c for c in ln)
                s.mem[0x200:0x200+len(ln)]=ln; s.res=len(ln)
            return
    def bios(s,adr,ay):
        if adr==0xF000: s.out.append(ay&255); return ay
        if adr==0xF004:
            if not s.inp: raise Done()
            return 0x100|s.inp.pop(0)
        if adr==0xF008:
            s.wr(0xF008,ay&255); s.wr(0xF009,ay>>8); return s.status
        if adr==0xF00C:
            s.wr(0xF00C,ay&255); s.wr(0xF00D,ay>>8); return s.res
        if adr==0xF010:
            if not s.stack: return 0xFFFF
            b='\n'.join(s.stack.pop()).encode('latin1'); s.mem[ay:ay+len(b)]=b; return len(b)
        if adr==0xF014:
            if ay==0: s.wname=None; return 0
            s.wname=bytes(s.mem[ay+1:ay+1+s.mem[ay]]).decode('latin1').upper(); s.wfiles[s.wname]=bytearray(); return 0
        if adr==0xF018:
            if s.wname is None: return 0
            a=s.mem[ay]|s.mem[ay+1]<<8; n=s.mem[ay+2]|s.mem[ay+3]<<8
            s.wfiles[s.wname]+=s.mem[a:a+n]; return n
        raise Exception('BIOS: няма подпрограма на $%04X'%adr)
    RD=(0xF004,0xF008,0xF00C,0xF00D); WR=(0xF001,0xF008,0xF009,0xF00C,0xF00D)
