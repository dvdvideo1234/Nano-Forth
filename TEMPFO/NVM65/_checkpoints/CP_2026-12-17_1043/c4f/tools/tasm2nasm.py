#!/usr/bin/env python3
"""tasm2nasm.py - превежда c4f.ASM (TASM + макросите на C4F.IMC) към NASM,
асемблира с nasm и извежда таблица на етикетите във формата на C4F.C1:
    $0109 =: _ABORT
Употреба: tasm2nasm.py c4f.ASM изход_префикс [еталон.bin]
"""
import re, sys, subprocess, os

REGS = {'TOP': 'BX', 'TOPL': 'BL', 'TOPH': 'BH', 'IP': 'SI', 'RSP': 'SP', 'DSP': 'BP',
        'AR': 'DX', 'WA': 'DI', 'W': 'AX', 'WL': 'AL', 'WH': 'AH'}
CONSTS = {'TO_': '-2', 'AT_': '-4', 'VAL_': '2'}
R16 = ['AX', 'CX', 'DX', 'BX', 'SP', 'BP', 'SI', 'DI']
R8 = ['AL', 'CL', 'DL', 'BL', 'AH', 'CH', 'DH', 'BH']
ALU = {'ADD': 0x02, 'OR': 0x0A, 'ADC': 0x12, 'SBB': 0x1A, 'AND': 0x22, 'SUB': 0x2A, 'XOR': 0x32,
       'CMP': 0x3A, 'MOV': 0x8A}
INSTR = set('''MOV ADD SUB ADC SBB AND OR XOR CMP TEST INC DEC NEG NOT SHL SHR RCR RCL SAR
 PUSH POP PUSHF POPF CALL JMP JE JNE JZ JNZ JC JNC JB JAE JS JNS JCXZ LOOP RET INT XCHG LEA
 LODSW LODSB STOSW STOSB MOVSB CMPSB SCASB SCASW REP REPE REPNE STD CLD STC CMC NOP'''.split())

def strip_comment(line):
    q=None
    for i,c in enumerate(line):
        if q:
            if c==q: q=None
        elif c in '\'"': q=c
        elif c==';': return line[:i].rstrip()
    return line.rstrip()

class T:
    def __init__(s, src):
        s.src = src; s.out = []; s.madr = 65535 - 15; s.local = 0
        s.names = {}                  # оригинално име -> име за nasm
        s.order = []                  # (оригинално, nasm) по реда на дефиниране
        s.symdefs = {}

    def nm(s, x):
        """безопасно име за nasm"""
        k = x.upper()
        if k.startswith('@@'):
            k = k + '__L%d' % s.local
        if k not in s.names:
            safe = 'S_' + ''.join(c if c.isalnum() or c == '_' else '_%02X' % ord(c) for c in k)
            s.names[k] = safe
        return s.names[k]

    def is_ident(s, t):
        return re.fullmatch(r'[A-Za-z_@?$][\w@?$#]*', t) is not None

    def expr(s, e):
        """превежда израз: регистри, константи, имена"""
        def rep(m):
            t = m.group(0); u = t.upper()
            if u in REGS: return REGS[u]
            if u in CONSTS: return CONSTS[u]
            if u in R16 or u in R8 or u in ('BYTE', 'WORD', 'SHORT', 'CS', 'DS', 'ES', 'SS'): return u
            if u in ('PW', 'PB', 'PD'): return {'PW': 'word', 'PB': 'byte', 'PD': 'dword'}[u]
            if re.fullmatch(r'[0-9][0-9A-F]*H', u): return '0' + u[:-1] + 'h'
            if re.fullmatch(r'[0-9]+', u): return t
            if u == '$': return '$'
            return s.nm(t)
        e = re.sub(r"'[^']*'", lambda m: m.group(0), e)
        parts = re.split(r"('[^']*'|\"[^\"]*\")", e)
        res = []
        for p in parts:
            if p.startswith("'") or p.startswith('"'): res.append(p)
            else: res.append(re.sub(r'\b[0-9][0-9A-Fa-f]*[hH]?\b|[A-Za-z_@?$][\w@?$#]*|\$', rep, p))
        return ''.join(res)

    def emit(s, l): s.out.append(l)

    def label(s, name):
        if not name.startswith('@@'): s.local += 1
        n = s.nm(name); s.order.append((name, n)); s.emit('%s:' % n)

    def labeq(s, name, val):
        if not name.startswith('@@'): s.local += 1
        n = s.nm(name); s.order.append((name, n)); s.emit('%s equ %s' % (n, val))

    def align(s, flag=0):
        s.emit('times ((($-$$)+%d)&1) nop' % flag)

    def operands(s, rest):
        # дели по запетаи извън кавички
        ops = []; cur = ''; q = None
        for c in rest:
            if q:
                cur += c
                if c == q: q = None
            elif c in '\'"': q = c; cur += c
            elif c == ',': ops.append(cur.strip()); cur = ''
            else: cur += c
        if cur.strip(): ops.append(cur.strip())
        return ops

    def mem(s, op):
        """операнд -> nasm; PW X без скоби -> word [X]"""
        o = op.strip()
        m = re.match(r'(?i)(pw|pb|pd)\s+(.*)$', o)
        if m:
            size = {'pw': 'word', 'pb': 'byte', 'pd': 'dword'}[m.group(1).lower()]
            inner = m.group(2).strip()
            if not inner.startswith('['): inner = '[' + inner + ']'
            return size + ' ' + s.expr(inner)
        return s.expr(o)

    def instr(s, op, rest, raw=False):
        U = op.upper(); ops = s.operands(rest) if rest else []
        # макроси от C4F.IMC
        if U == 'JMPS': s.emit('jmp short ' + s.expr(ops[0])); return
        if U == 'SKIPA': s.emit('db 3Dh'); return
        if U == 'SKIPB': s.emit('db 3Ch'); return
        if U == 'SKIPR':
            r = REGS.get(ops[0].upper(), ops[0].upper()); s.emit('db 0B8h+%d' % R16.index(r)); return
        if U == 'X': s.instr('XCHG', 'RSP,DSP'); return
        if U == 'SWAP' and not ops: s.instr('XCHG', '[DSP],TOP'); return
        if U == 'Z?': s.instr('OR', ops[0] + ',' + ops[0]); return
        if U == 'CLR': s.instr('XOR', ops[0] + ',' + ops[0]); return
        if U == 'R2P_': s.instr('INC', ops[0]); s.instr('INC', ops[0]); return
        if U == 'R2M_': s.instr('DEC', ops[0]); s.instr('DEC', ops[0]); return
        if U == 'NIP_': s.instr('INC', 'DSP'); s.instr('INC', 'DSP'); return
        if U == 'D_TO': s.instr('X', ''); s.instr('POP', ops[0]); s.instr('X', ''); return
        if U == 'TO_D': s.instr('X', ''); s.instr('PUSH', ops[0]); s.instr('X', ''); return
        if U == 'R_TO': s.instr('POP', ops[0]); return
        if U == 'TO_R': s.instr('PUSH', ops[0]); return
        if U == 'ALIGN_': s.align(int(ops[0]) if ops else 0); return
        if U == 'N_': s.emit('jmp short ' + s.nm('@NOP')); return
        if U in ('PUSH', 'POP') and rest and len(rest.split()) > 1 and '[' not in rest:
            for r in rest.split(): s.instr(U, r)
            return
        if U in ('PUSH', 'POP') and rest and '[' in rest and not re.match(r'(?i)p[wb]', rest.strip()):
            s.emit('%s word %s' % (U.lower(), s.expr(rest))); return
        if U == 'INT' and rest.strip() == '3': s.emit('int3'); return
        if U in ('DB', 'DW'):
            s.emit('%s %s' % (U.lower(), ', '.join(s.expr(o) for o in ops))); return
        # рег,рег за ALU: формата с d=1 (както MASM/TASM)
        if U in ALU and len(ops) == 2:
            a = REGS.get(ops[0].upper(), ops[0].upper()); b = REGS.get(ops[1].upper(), ops[1].upper())
            if a in R16 and b in R16:
                s.emit('db %d,%d' % (ALU[U] + 1, 0xC0 | R16.index(a) << 3 | R16.index(b))); return
            if a in R8 and b in R8:
                s.emit('db %d,%d' % (ALU[U], 0xC0 | R8.index(a) << 3 | R8.index(b))); return
        if U == 'XCHG' and len(ops) == 2:
            a = REGS.get(ops[0].upper(), ops[0].upper()); b = REGS.get(ops[1].upper(), ops[1].upper())
            if a in R16 and b in R16 and 'AX' not in (a, b):
                # TASM: 87 /r, reg = първият, r/m = вторият
                s.emit('db 87h,%d' % (0xC0 | R16.index(a) << 3 | R16.index(b))); return
        if U in ('JMP',) and ops and not ops[0].upper().startswith('SHORT') and ops[0].upper() not in REGS and ops[0].upper() not in R16:
            s.emit('jmp ' + s.expr(ops[0])); return
        if U in ('REP', 'REPE', 'REPNE'):
            s.emit(U.lower() + ' ' + rest.lower()); return
        s.emit(U.lower() + ((' ' + ', '.join(s.mem(o) for o in ops)) if ops else ''))

    def run(s):
        lines = s.src.splitlines(); i = 0; started = False
        pending_org = None
        while i < len(lines):
            line = lines[i]; i += 1
            l = strip_comment(line)
            if not l.strip(): continue
            st = l.strip(); U = st.split()[0].upper()
            if U in ('INCLUDE', 'ASSUME', 'LOCALS'): continue
            if re.match(r'(?i)\w+\s+segment', st): continue
            if re.match(r'(?i)\w+\s+ends', st): continue
            if U == 'END': break
            if U == 'ORG':
                arg = st[3:].strip()
                if arg.upper() == '100H':
                    if not started: s.emit('org 100h'); s.emit('S_START:'); started = True
                    continue
                m = re.fullmatch(r'\$-(\d+)', arg.replace(' ', ''))
                k = int(m.group(1))
                # последната инструкция да се изреже с k байта
                last = s.out.pop()
                s.emit('%%%%TRUNC %d %s' % (k, last)); continue
            m = re.match(r'(?i)^MADR\s*=\s*(.*)$', st)
            if m: continue
            m = re.match(r'(?i)^(\S+)\s+label\s+byte', st)
            if m: continue
            m = re.match(r'(?i)^(\S+)\s*=\s*(.+)$', st)
            if m and not st.upper().startswith(('DB', 'DW')):
                s.labeq(m.group(1), s.expr(m.group(2))); continue
            # етикет "x:"
            m = re.match(r'^([A-Za-z_@?$][\w@?$#]*):\s*(.*)$', st)
            if m:
                s.label(m.group(1)); st = m.group(2).strip()
                if not st: continue
                U = st.split()[0].upper()
            # "LBL DW ..." (данни с етикет)
            m = re.match(r'^([A-Za-z_@?$][\w@?$#]*)\s+(DW|DB)\s+(.*)$', st, re.I)
            if m and m.group(1).upper() not in INSTR:
                s.label(m.group(1)); s.instr(m.group(2), m.group(3)); continue
            parts = st.split(None, 1); op = parts[0]; rest = parts[1] if len(parts) > 1 else ''
            O = op.upper(); ops = s.operands(rest)
            if O == 'BUF_':
                s.madr -= int(s.expr(ops[1]), 0); s.labeq(ops[0], str(s.madr)); continue
            if O == 'P_':
                s.align(); s.labeq(ops[0], '$+1'); continue
            if O == 'PP_':
                s.align(); s.labeq(ops[0], '$+1'); s.label(ops[1]); continue
            if O == 'L_':
                s.align(); s.label(ops[0]); continue
            if O == 'LL_':
                s.align(); s.label(ops[0]); s.instr('DW', ops[1]); continue
            if O == 'CONST_': s.label(ops[0]); s.instr('DW', '__cons,' + ops[1]); continue
            if O == 'VAR_': s.label(ops[0]); s.instr('DW', '__VAR,' + ops[1]); continue
            if O == 'DEFER_': s.label(ops[0]); s.instr('DW', '__defer,' + ops[1]); continue
            if O == 'VALUE_': s.instr('DW', '__SETVAR'); s.label(ops[0]); s.instr('DW', '__cons,' + ops[1]); continue
            if O == 'QUAN_': s.instr('DW', '__VAR3,__SETVAR'); s.label(ops[0]); s.instr('DW', '__cons,' + ops[1]); continue
            if O == 'VECTOR_': s.instr('DW', '__SETVAR'); s.label(ops[0]); s.instr('DW', '__defer,' + ops[1]); continue
            if O == 'POINT_': s.instr('DW', '__setpnt'); s.label(ops[0]); s.instr('DW', '__defer,' + ops[1]); continue
            s.instr(op, rest)
        return s.out

def assemble(lines, base):
    """%%TRUNC k instr -> асемблира инструкцията отделно и оставя първите len-k байта"""
    final = []
    for l in lines:
        if l.startswith('%%TRUNC'):
            _, k, ins = l.split(' ', 2); k = int(k)
            open(base + '_t.asm', 'w').write('bits 16\norg 100h\n' + ins + '\n')
            subprocess.run(['nasm', '-f', 'bin', '-o', base + '_t.bin', base + '_t.asm'], check=True)
            b = open(base + '_t.bin', 'rb').read()[:-k]
            final.append('db ' + ','.join('%d' % x for x in b))
        else: final.append(l)
    return final

if __name__ == '__main__':
    src = open(sys.argv[1], 'rb').read().decode('cp866')
    base = sys.argv[2]
    t = T(src); lines = t.run()
    # етикетите от %%TRUNC не са в nasm, затова 2 прохода не трябват: в инструкцията има само регистри/числа
    final = ['bits 16', 'cpu 8086'] + assemble(lines, base)
    open(base + '.asm', 'w').write('\n'.join(final) + '\n')
    r = subprocess.run(['nasm', '-O9', '-f', 'bin', '-o', base + '.bin', '-l', base + '.lst', base + '.asm'], capture_output=True, text=True)
    if r.returncode: print(r.stderr[:3000]); sys.exit(1)
    # стойности на етикетите: малък трик - nasm с -f bin и map файл
    r = subprocess.run(['nasm', '-O9', '-f', 'bin', '-o', base + '.bin', base + '.asm', '-Lm', '-l', base + '.lst'], capture_output=True, text=True)
    open(base + '_map.asm', 'w').write('\n'.join(final) + '\n[map symbols %s.map]\n' % base)
    subprocess.run(['nasm', '-O9', '-f', 'bin', '-o', base + '.bin', base + '_map.asm'], check=True)
    mp = open(base + '.map').read()
    vals = {}
    for m in re.finditer(r'^\s*([0-9A-F]+)\s+([0-9A-F]+)\s+(\S+)\s*$', mp, re.M):
        vals[m.group(3)] = int(m.group(2), 16)
    for m in re.finditer(r'^([0-9A-F]+)\s+(\S+)\s*$', mp, re.M):
        vals.setdefault(m.group(2), int(m.group(1), 16))
    out = []
    seen = set()
    for orig, n in t.order:
        if orig.startswith('@@') or orig.upper() in seen: continue
        seen.add(orig.upper())
        if n in vals: out.append((vals[n] & 0xFFFF, orig.upper()))
        else: out.append((None, orig.upper()))
    with open(base + '.c1', 'w', newline='\r\n') as f:
        for v, o in out:
            if v is None: print('без стойност:', o); continue
            f.write('$%04X =: %s\n' % (v, o))
    b = open(base + '.bin', 'rb').read()
    print('байтове:', len(b), 'етикети:', len(out))
    if len(sys.argv) > 3:
        ref = open(sys.argv[3], 'rb').read()
        n = min(len(b), len(ref)); diffs = [i for i in range(n) if b[i] != ref[i]]
        print('еталон:', len(ref), 'разлики:', len(diffs), 'първа:', hex(0x100 + diffs[0]) if diffs else '-')
