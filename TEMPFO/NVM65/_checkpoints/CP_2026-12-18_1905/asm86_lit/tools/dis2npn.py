"""dis2npn.py - дизасемблер на 8086 по таблиците на DESA -> текст за NPN/4TH2 (буквален режим)

Всяка инструкция се разпознава по опкода; името и стойността ѝ се сверяват с DESA
(desa.load()).  Изходът е ред за асемблера NPN, който трябва да даде СЪЩИТЕ байтове:
  - каноничната форма се пише нормално;
  - отклоненията се отбелязват с модификаторите D8/ D16/ LONG/ SX/ REV/ SHORT/.
"""
import desa
D = desa.load()

R16 = ['AX', 'CX', 'DX', 'BX', 'SP', 'BP', 'SI', 'DI']
R8 = ['AL', 'CL', 'DL', 'BL', 'AH', 'CH', 'DH', 'BH']
SEG = ['ES', 'CS', 'SS', 'DS']
RM = ['X/S', 'X/D', 'P/S', 'P/D', '/SI', '/DI', '/BP', '/BX']
ALU = ['ADD', 'OR', 'ADC', 'SBB', 'AND', 'SUB', 'XOR', 'CMP']
SHF = ['ROL', 'ROR', 'RCL', 'RCR', 'SHL', 'SHR', None, 'SAR']
F6 = ['TEST', None, 'COM', 'NEG', 'MUL', 'IMUL', 'DIV', 'IDIV']
F6D = ['TESTI,', None, 'NOT,', 'NEG,', 'MUL,', 'IMUL,', 'DIV,', 'IDIV,']

class Bad(Exception): pass

def chk(name, val):
    """сверка с DESA: името съществува и стойността му е val"""
    if name not in D: raise Bad('DESA няма ' + name)
    if D[name][1] != val: raise Bad('DESA %s = %04X, а опкодът дава %04X' % (name, D[name][1], val))

def s8(x): return x - 256 if x > 127 else x
def s16(x): return x - 65536 if x > 32767 else x

class Dec:
    def __init__(s, b): s.b = b; s.i = 0; s.mods = []
    def u8(s):
        if s.i >= len(s.b): raise Bad('край')
        v = s.b[s.i]; s.i += 1; return v
    def u16(s): lo = s.u8(); return lo | s.u8() << 8
    def modrm(s, w):
        m = s.u8(); mod, reg, rm = m >> 6, (m >> 3) & 7, m & 7
        if mod == 3:
            return ('reg', (R16 if w else R8)[rm]), reg
        if mod == 0 and rm == 6:
            return ('mem', '%d ///' % s.u16()), reg
        disp = 0
        if mod == 1: disp = s8(s.u8())
        if mod == 2: disp = s16(s.u16())
        # канонично: 0 и не [BP] -> mod 0; къса -> mod 1; иначе mod 2
        canon = 0 if (disp == 0 and rm != 6) else (1 if -128 <= disp <= 127 else 2)
        if mod != canon:
            if mod == 1: s.mods.append('D8/')
            elif mod == 2: s.mods.append('D16/')
            else: raise Bad('mod0 с отместване')
        return ('mem', '%d %s' % (disp, RM[rm])), reg

def one(b):
    """b -> (източник, дължина)"""
    d = Dec(b); out = []
    op = d.u8()
    def M(): return ' '.join(d.mods)
    def fin(txt): return ((M() + ' ' + txt).strip(), d.i)
    # префикси
    pre = {0x26: ('ES:,', 'ES:'), 0x2E: ('CS:,', 'CS:'), 0x36: ('SS:,', 'SS:'), 0x3E: ('DS:,', 'DS:'),
           0xF0: ('LOCK,', 'LOCK,'), 0xF2: ('REPNZ,', 'REPNE,'), 0xF3: ('REPZ,', 'REP,')}
    if op in pre:
        chk(pre[op][0], op); return (pre[op][1], 1)
    # ALU r/m, reg   00-3B
    if op < 0x40 and (op & 7) < 4:
        n = ALU[op >> 3]; chk(n + ',', op & 0x38)
        w, dd = op & 1, op & 2
        (k, rm), reg = d.modrm(w); rg = (R16 if w else R8)[reg]
        if k == 'reg':
            if dd: return fin('%s %s %s,' % (rm, rg, n))         # канонично: reg = приемник
            return fin('REV/ %s %s %s,' % (rg, rm, n))
        return fin(('%s %s %s,' % (rm, rg, n)) if dd else ('%s %s %s,' % (rg, rm, n)))
    if op < 0x40 and (op & 7) in (4, 5):                       # ALU acc, imm
        n = ALU[op >> 3]; chk(n + 'A,', op & 0xFE)
        w = op & 1; v = d.u16() if w else d.u8()
        return fin('%d #, %s %s,' % (v, 'AX' if w else 'AL', n))
    if op in (0x06, 0x0E, 0x16, 0x1E, 0x07, 0x17, 0x1F):
        sg = SEG[op >> 3]; nm = ('PH|' if op & 1 == 0 else 'PP|') + sg + ','; chk(nm, op)
        return fin('%s %s' % (sg, 'PUSH,' if op & 1 == 0 else 'POP,'))
    simple = {0x27: ('DAA,', 'DAA,'), 0x2F: ('DAS,', 'DAS,'), 0x37: ('AAA,', 'AAA,'), 0x3F: ('AAS,', 'AAS,'),
              0x98: ('CBW,', 'CBW,'), 0x99: ('CWD,', 'CWD,'), 0x9B: ('WAIT,', 'WAIT,'), 0x9C: ('PHF,', 'PUSHF,'),
              0x9D: ('PPF,', 'POPF,'), 0x9E: ('SAHF,', 'SAHF,'), 0x9F: ('LAHF,', 'LAHF,'), 0xC3: ('RET,', 'RET,'),
              0xCB: ('RETF,', 'RETF,'), 0xCC: ('INT3,', 'INT3,'), 0xCE: ('INTO,', 'INTO,'), 0xCF: ('IRET,', 'IRET,'),
              0xD7: ('XLAT,', 'XLAT,'), 0xF4: ('HLT,', 'HLT,'), 0xF5: ('CMC,', 'CMC,'), 0xF8: ('CLC,', 'CLC,'),
              0xF9: ('STC,', 'STC,'), 0xFA: ('CLI,', 'CLI,'), 0xFB: ('STI,', 'STI,'), 0xFC: ('CLD,', 'CLD,'),
              0xFD: ('STD,', 'STD,'), 0x90: ('EXA,', 'NOP,')}
    if op in simple:
        chk(simple[op][0], op); return (simple[op][1], 1)
    if 0x40 <= op < 0x60:
        r = R16[op & 7]; k = (op >> 3) & 3
        nm = ['INCR,', 'DECR,', 'PHR,', 'PPR,'][k]; chk(nm, op & 0xF8)
        return fin('%s %s' % (r, ['INC,', 'DEC,', 'PUSH,', 'POP,'][k]))
    if 0x70 <= op < 0x80 or 0xE0 <= op <= 0xE3:                   # Jcc, LOOP, JCXZ
        chk('J,' if op < 0x80 else ['LPNZ,', 'LPZ,', 'LP,', 'JCXZ,'][op - 0xE0], 0x70 if op < 0x80 else op)
        rel = s8(d.u8())
        return fin('HERE %d + %d UNTIL,' % (2 + rel, op))
    if op in (0x80, 0x81, 0x82, 0x83):                            # ALU r/m, imm
        w = op & 1; sx = op & 2
        (k, rm), reg = d.modrm(w); n = ALU[reg]
        chk(n + ('I,' if not sx else '#,'), (reg << 11) | (0x80 if not sx else 0x82)) if not (sx and reg in (1, 4, 6)) else None
        v = (s8(d.u8()) & 0xFFFF if sx else (d.u16() if w else d.u8()))
        if sx and w: v = s8(v & 0xFF) if v > 0xFF else v
        mods = []
        if sx: mods.append('SX/')
        if k == 'reg' and reg is not None and rm in ('AX', 'AL') and not sx: mods.append('LONG/')
        wp = 'W/ ' if (k == 'mem' and w) else ''
        if sx and v < 0 and w: v &= 0xFFFF
        return fin('%s%d #, %s%s %s,' % ((' '.join(mods) + ' ') if mods else '', v, wp, rm, n))
    if op in (0x84, 0x85, 0x86, 0x87):
        w = op & 1; isx = op >= 0x86; chk('XCHG,' if isx else 'TEST,', op & 0xFE)
        (k, rm), reg = d.modrm(w); rg = (R16 if w else R8)[reg]
        if isx:
            if k == 'reg':
                lg = 'LONG/ ' if (w and 'AX' in (rg, rm)) else ''
                return fin('%s%s %s XCHG,' % (lg, rg, rm))
            return fin('%s %s XCHG,' % (rg, rm))
        if k == 'reg': return fin('%s %s TEST,' % (rm, rg))
        return fin('%s %s TEST,' % (rm, rg))
    if 0x88 <= op <= 0x8B:
        w, dd = op & 1, op & 2; chk('MOV,', 0x88)
        (k, rm), reg = d.modrm(w); rg = (R16 if w else R8)[reg]
        lg = 'LONG/ ' if (k == 'mem' and rm.endswith('///') and reg == 0) else ''
        if k == 'reg':
            if dd: return fin('%s %s MOV,' % (rm, rg))
            return fin('REV/ %s %s MOV,' % (rg, rm))
        return fin(lg + (('%s %s MOV,' % (rm, rg)) if dd else ('%s %s MOV,' % (rg, rm))))
    if op in (0x8C, 0x8E):
        chk('MVSG,', 0x8C); (k, rm), reg = d.modrm(1)
        if reg > 3: raise Bad('сегмент?')
        sg = SEG[reg]
        return fin(('%s %s MOV,' % (sg, rm)) if op == 0x8C else ('%s %s MOV,' % (rm, sg)))
    if op in (0x8D, 0xC4, 0xC5):
        nm = {0x8D: 'LEA', 0xC4: 'LES', 0xC5: 'LDS'}[op]; chk(nm + ',', op)
        (k, rm), reg = d.modrm(1)
        if k != 'mem': raise Bad('LEA с регистър')
        return fin('%s %s %s,' % (rm, R16[reg], nm))
    if op == 0x8F:
        chk('POP,', 0x8F); (k, rm), reg = d.modrm(1)
        if reg: raise Bad('8F /r')
        return fin(('LONG/ %s POP,' % rm) if k == 'reg' else ('%s POP,' % rm))
    if 0x91 <= op <= 0x97:
        chk('EXA,', 0x90); return fin('%s AX XCHG,' % R16[op & 7])
    if op in (0x9A, 0xEA):
        chk('CALLFI,' if op == 0x9A else 'JMPFI,', op); off = d.u16(); sg = d.u16()
        return fin('%d %d %s' % (sg, off, 'CALLFI,' if op == 0x9A else 'JMPFI,'))
    if 0xA0 <= op <= 0xA3:
        chk('LDA,' if op < 0xA2 else 'STA,', op & 0xFE); w = op & 1; a = d.u16(); r = 'AX' if w else 'AL'
        return fin(('%d /// %s MOV,' % (a, r)) if op < 0xA2 else ('%s %d /// MOV,' % (r, a)))
    if op in (0xA4, 0xA5, 0xA6, 0xA7, 0xAA, 0xAB, 0xAC, 0xAD, 0xAE, 0xAF):
        nm = {0xA4: 'MOVS', 0xA6: 'CMPS', 0xAA: 'STOS', 0xAC: 'LODS', 0xAE: 'SCAS'}[op & 0xFE]
        chk(nm + ',', op & 0xFE); return fin('%s %s,' % ('AX' if op & 1 else 'AL', nm))
    if op in (0xA8, 0xA9):
        chk('TESTA,', 0xA8); w = op & 1; v = d.u16() if w else d.u8()
        return fin('%d #, %s TEST,' % (v, 'AX' if w else 'AL'))
    if 0xB0 <= op <= 0xBF:
        w = op >= 0xB8; chk('LDI,' if w else 'LD#,', 0xB8 if w else 0xB0)
        v = d.u16() if w else d.u8(); return fin('%d #, %s MOV,' % (v, (R16 if w else R8)[op & 7]))
    if op in (0xC2, 0xCA):
        chk('RET+,' if op == 0xC2 else 'RETF+,', op); return fin('%d %s' % (d.u16(), 'RET#,' if op == 0xC2 else 'RETF#,'))
    if op in (0xC6, 0xC7):
        chk('MOVI,', 0xC6); w = op & 1; (k, rm), reg = d.modrm(w)
        if reg: raise Bad('C6 /r')
        v = d.u16() if w else d.u8()
        if k == 'reg': return fin('LONG/ %d #, %s MOV,' % (v, rm))
        return fin('%d #, %s%s MOV,' % (v, 'W/ ' if w else '', rm))
    if op == 0xCD:
        chk('INT,', 0xCD); return fin('%d INT,' % d.u8())
    if op in (0xD4, 0xD5):
        chk('AAM,' if op == 0xD4 else 'AAD,', 0x0A00 | op); return fin('%d %s' % (d.u8(), 'AAM#,' if op == 0xD4 else 'AAD#,'))
    if 0xD0 <= op <= 0xD3:
        w = op & 1; cl = op & 2; (k, rm), reg = d.modrm(w)
        if SHF[reg] is None: raise Bad('SAL /6')
        chk(SHF[reg] + ',', (reg << 11) | 0xD0)
        wp = 'W/ ' if (k == 'mem' and w) else ''
        return fin(('%s%s %s,' % (wp, rm, SHF[reg])) if cl else ('1 #, %s%s %s,' % (wp, rm, SHF[reg])))
    if op in (0xE4, 0xE5, 0xE6, 0xE7):
        chk('IN|P,' if op < 0xE6 else 'OUT|P,', op & 0xFE); p = d.u8()
        return fin('%d #, %s %s' % (p, 'AX' if op & 1 else 'AL', 'IN,' if op < 0xE6 else 'OUT,'))
    if op in (0xEC, 0xED, 0xEE, 0xEF):
        chk('IN|D,' if op < 0xEE else 'OUT|D,', op & 0xFE)
        return fin('%s %s' % ('AX' if op & 1 else 'AL', 'IN,' if op < 0xEE else 'OUT,'))
    if op == 0xE8:
        chk('CALL,', 0xE8); rel = s16(d.u16()); return fin('HERE %d + #, CALL,' % (3 + rel))
    if op == 0xE9:
        chk('JMP,', 0xE9); rel = s16(d.u16()); return fin('LONG/ HERE %d + JMP,' % (3 + rel))
    if op == 0xEB:
        chk('JS,', 0xEB); rel = s8(d.u8()); return fin('SHORT/ HERE %d + JMP,' % (2 + rel))
    if op in (0xF6, 0xF7):
        w = op & 1; (k, rm), reg = d.modrm(w)
        if F6[reg] is None: raise Bad('F6 /1')
        chk(F6D[reg], (reg << 11) | 0xF6)
        wp = 'W/ ' if (k == 'mem' and w) else ''
        if reg == 0:
            v = d.u16() if w else d.u8()
            lg = 'LONG/ ' if (k == 'reg' and rm in ('AX', 'AL')) else ''
            return fin('%s%d #, %s%s TEST,' % (lg, v, wp, rm))
        return fin('%s%s %s,' % (wp, rm, F6[reg]))
    if op in (0xFE, 0xFF):
        w = op & 1; (k, rm), reg = d.modrm(w)
        if op == 0xFE and reg > 1: raise Bad('FE /r')
        if reg == 7: raise Bad('FF /7')
        nm = ['INC,', 'DEC,', 'CALLO,', 'CALLFO,', 'JMPO,', 'JMPFO,', 'PUSH,'][reg]
        chk(nm, ((reg << 11) | 0xFE) if reg < 2 else (0x10FF + ((reg - 2) << 11)))
        if reg < 2:
            wp = 'W/ ' if (k == 'mem' and w) else ''
            lg = 'LONG/ ' if (k == 'reg' and w) else ''
            return fin('%s%s%s %s' % (lg, wp, rm, ['INC,', 'DEC,'][reg]))
        if reg == 2: return fin('%s CALL,' % rm)
        if reg == 4: return fin('%s JMP,' % rm)
        if reg == 3: return fin('%s CALLFO,' % rm)
        if reg == 5: return fin('%s JMPFO,' % rm)
        if reg == 6: return fin(('LONG/ %s PUSH,' % rm) if k == 'reg' else ('%s PUSH,' % rm))
    raise Bad('неподдържан опкод %02X' % op)

NPN_NAMES = {'COM,': 'INVERT,', 'LOCK,': 'LOCK:', 'REPNE,': 'REP:', 'REP,': 'REPZ:', 'HLT,': 'HALT:'}
DIALECT = '4TH2'

def disasm(b):
    """байтов поток -> списък (адрес, байтове, източник)"""
    res = []; i = 0
    while i < len(b):
        src, n = one(b[i:i + 8])
        if DIALECT == 'NPN':
            src = ' '.join(NPN_NAMES.get(w, w) for w in src.split())
        res.append((i, b[i:i + n], src)); i += n
    return res
