#!/usr/bin/env python3
"""dosrun.py - пуска DOS .COM програма в unicorn (x86, 16 бита) с проста DOS/BIOS обвивка.

   run(com, keys, cwd, args='') -> (екранен изход, обект)
   keys  - низ с натиснатите клавиши ('\r' = Enter); когато свършат, програмата спира
   cwd   - папка на хоста, която е текущото DOS устройство (имената без значение от регистъра)
"""
import os, sys, struct
from unicorn import *
from unicorn.x86_const import *

SEG = 0x1000                         # сегментът на програмата (PSP)
BASE = SEG * 16

class Stop(Exception): pass

class DOS:
    def __init__(s, com, keys='', cwd='.', args='', maxins=200_000_000, trace=False, echo_keys=False):
        s.cwd = cwd; s.keys = list(keys); s.out = []; s.handles = {}; s.nexth = 5
        s.dta = (SEG, 0x80); s.findlist = []; s.exitcode = None; s.icount = 0; s.maxins = maxins
        s.trace = trace; s.unimpl = []; s.cur = [0, 0]; s.mode = 3; s.waiting = False; s.files_w = {}
        mu = s.mu = Uc(UC_ARCH_X86, UC_MODE_16)
        mu.mem_map(0, 0x110000)
        data = open(com, 'rb').read() if isinstance(com, str) else com
        mu.mem_write(BASE + 0x100, data)
        # PSP
        psp = bytearray(256); psp[0] = 0xCD; psp[1] = 0x20
        struct.pack_into('<H', psp, 2, 0xA000)          # първият байт след паметта на програмата
        tail = (' ' + args if args else '')[:126].encode('latin1')
        psp[0x80] = len(tail); psp[0x81:0x81 + len(tail)] = tail; psp[0x81 + len(tail)] = 13
        mu.mem_write(BASE, bytes(psp))
        for r in (UC_X86_REG_CS, UC_X86_REG_DS, UC_X86_REG_ES, UC_X86_REG_SS): mu.reg_write(r, SEG)
        mu.reg_write(UC_X86_REG_SP, 0xFFFE); mu.mem_write(BASE + 0xFFFE, b'\0\0')   # RET -> INT 20 в PSP
        mu.reg_write(UC_X86_REG_IP, 0x100)
        mu.hook_add(UC_HOOK_INTR, s.intr)
        # таблица на прекъсванията: всичко сочи към IRET, за да работи CALL FAR [vector]
        mu.mem_write(0xF0000, b'\xCF')
        for i in range(256): mu.mem_write(i * 4, struct.pack('<HH', 0, 0xF000))
        s.blocks = 0

    # ----- помощни -----
    def r(s, reg): return s.mu.reg_read(reg)
    def w(s, reg, v): s.mu.reg_write(reg, v & 0xFFFF)
    def lin(s, seg, off): return (seg * 16 + off) & 0xFFFFF
    def rd(s, a, n): return bytes(s.mu.mem_read(a, n))
    def asciiz(s, seg, off):
        a = s.lin(seg, off); b = bytearray()
        while True:
            c = s.rd(a, 1)[0]
            if c == 0: return b.decode('latin1')
            b.append(c); a += 1
    def setcf(s, v):
        f = s.r(UC_X86_REG_FLAGS); f = (f | 1) if v else (f & ~1); s.mu.reg_write(UC_X86_REG_FLAGS, f)
    def setzf(s, v):
        f = s.r(UC_X86_REG_FLAGS); f = (f | 0x40) if v else (f & ~0x40); s.mu.reg_write(UC_X86_REG_FLAGS, f)
    def path(s, name):
        name = name.replace('\\', '/')
        if len(name) > 1 and name[1] == ':': name = name[2:]
        name = name.lstrip('/')
        d = s.cwd
        parts = [p for p in name.split('/') if p]
        for i, p in enumerate(parts):
            found = None
            if os.path.isdir(d):
                for e in os.listdir(d):
                    if e.upper() == p.upper(): found = e; break
            d = os.path.join(d, found if found else p)
        return d
    def emit(s, ch):
        s.out.append(ch)
    def key(s):
        if not s.keys: s.waiting = True; raise Stop('няма повече клавиши')
        return s.keys.pop(0)

    # ----- прекъсвания -----
    def intr(s, mu, intno, ud):
        try:
            if intno == 0x21: s.int21()
            elif intno == 0x10: s.int10()
            elif intno == 0x16: s.int16()
            elif intno == 0x20: s.exitcode = 0; mu.emu_stop()
            elif intno == 0x1A: s.w(UC_X86_REG_CX, 0); s.w(UC_X86_REG_DX, (s.icount // 1000) & 0xFFFF); s.w(UC_X86_REG_AX, 0)
            elif intno in (0x28, 0x2F, 0x33, 0x15, 0x11, 0x12, 0x1C, 0x08, 0x09): s.w(UC_X86_REG_AX, 0) if intno == 0x33 else None
            elif intno == 3: pass
            else: s.unimpl.append(('INT', hex(intno)));
        except Stop:
            mu.emu_stop()

    def int16(s):
        ah = s.r(UC_X86_REG_AX) >> 8
        if ah in (0, 0x10):
            c = s.key(); s.w(UC_X86_REG_AX, ord(c) if len(c) == 1 else c)
        elif ah in (1, 0x11):
            if s.keys:
                c = s.keys[0]; s.w(UC_X86_REG_AX, ord(c) if len(c) == 1 else c); s.setzf(False)
            else:
                s.waiting = True; raise Stop('чака клавиш (INT 16/01)')
        elif ah == 2: s.w(UC_X86_REG_AX, 0)
        else: s.unimpl.append(('INT16', hex(ah)))

    def int10(s):
        ax = s.r(UC_X86_REG_AX); ah = ax >> 8; al = ax & 255
        if ah == 0: s.mode = al
        elif ah == 0x0E: s.emit(chr(al))
        elif ah in (0x09, 0x0A):
            n = s.r(UC_X86_REG_CX)
            for _ in range(max(1, n) if n < 200 else 1): s.emit(chr(al))
        elif ah == 0x02: s.cur = [s.r(UC_X86_REG_DX) >> 8, s.r(UC_X86_REG_DX) & 255]
        elif ah == 0x03: s.w(UC_X86_REG_DX, (s.cur[0] << 8) | s.cur[1]); s.w(UC_X86_REG_CX, 0x0607)
        elif ah == 0x0F: s.w(UC_X86_REG_AX, (80 << 8) | s.mode); s.w(UC_X86_REG_BX, 0)
        elif ah in (0x01, 0x05, 0x06, 0x07, 0x08, 0x10, 0x11, 0x12, 0x0B): pass
        elif ah == 0x13: pass
        else: s.unimpl.append(('INT10', hex(ah)))

    def int21(s):
        mu = s.mu; ax = s.r(UC_X86_REG_AX); ah = ax >> 8; al = ax & 255
        bx = s.r(UC_X86_REG_BX); cx = s.r(UC_X86_REG_CX); dx = s.r(UC_X86_REG_DX); ds = s.r(UC_X86_REG_DS)
        if s.trace: print('INT21 AH=%02X AL=%02X BX=%04X CX=%04X DX=%04X' % (ah, al, bx, cx, dx), file=sys.stderr)
        s.setcf(False)
        if ah == 0x02: s.emit(chr(dx & 255))
        elif ah == 0x06:
            if (dx & 255) == 0xFF:
                if s.keys: c = s.key(); s.w(UC_X86_REG_AX, (ah << 8) | ord(c)); s.setzf(False)
                else: s.waiting = True; raise Stop('чака клавиш (21/06)')
            else: s.emit(chr(dx & 255))
        elif ah in (0x01, 0x07, 0x08):
            c = s.key(); s.w(UC_X86_REG_AX, (ah << 8) | ord(c))
            if ah == 1: s.emit(c)
        elif ah == 0x09:
            a = s.lin(ds, dx)
            while True:
                c = s.rd(a, 1)[0]
                if c == 36: break
                s.emit(chr(c)); a += 1
        elif ah == 0x0A:
            a = s.lin(ds, dx); mx = s.rd(a, 1)[0]; buf = bytearray()
            while True:
                c = s.key()
                if c == '\r': break
                if c == '\b':
                    if buf: buf.pop(); s.emit('\b')
                    continue
                if len(buf) < mx - 1: buf.append(ord(c)); s.emit(c)
            s.emit('\r')
            mu.mem_write(a + 1, bytes([len(buf)]) + bytes(buf) + b'\r')
        elif ah == 0x0B: s.w(UC_X86_REG_AX, (ah << 8) | (0xFF if s.keys else 0))
        elif ah == 0x0C:
            s.keys and None
            if al in (1, 6, 7, 8, 0x0A):
                s.w(UC_X86_REG_AX, (al << 8)); s.int21()
        elif ah == 0x0E: s.w(UC_X86_REG_AX, (ah << 8) | 5)
        elif ah == 0x19: s.w(UC_X86_REG_AX, (ah << 8) | 2)
        elif ah == 0x1A: s.dta = (ds, dx)
        elif ah == 0x2F: s.w(UC_X86_REG_BX, s.dta[1]); s.w(UC_X86_REG_ES, s.dta[0])
        elif ah == 0x25: mu.mem_write(al * 4, struct.pack('<HH', dx, ds))
        elif ah == 0x35:
            o, sg = struct.unpack('<HH', s.rd(al * 4, 4)); s.w(UC_X86_REG_BX, o); s.w(UC_X86_REG_ES, sg)
        elif ah == 0x30: s.w(UC_X86_REG_AX, 0x0005); s.w(UC_X86_REG_BX, 0)
        elif ah in (0x2A,): s.w(UC_X86_REG_CX, 2026); s.w(UC_X86_REG_DX, (12 << 8) | 17)
        elif ah in (0x2C,): s.w(UC_X86_REG_CX, (s.icount // 100000) & 0xFFFF); s.w(UC_X86_REG_DX, 0)
        elif ah == 0x3C or ah == 0x5B:
            p = s.path(s.asciiz(ds, dx)); f = open(p, 'w+b'); h = s.nexth; s.nexth += 1
            s.handles[h] = f; s.files_w[p] = True; s.w(UC_X86_REG_AX, h)
        elif ah == 0x3D:
            name = s.asciiz(ds, dx); p = s.path(name)
            if not os.path.isfile(p): s.setcf(True); s.w(UC_X86_REG_AX, 2); return
            mode = al & 7
            try: f = open(p, 'r+b' if mode else 'rb')
            except OSError: f = open(p, 'rb')
            h = s.nexth; s.nexth += 1; s.handles[h] = f; s.w(UC_X86_REG_AX, h)
        elif ah == 0x3E:
            f = s.handles.pop(bx, None)
            if f: f.close()
        elif ah == 0x3F:
            if bx == 0:            # stdin
                buf = bytearray()
                while len(buf) < cx:
                    c = s.key(); buf.append(ord(c)); s.emit(c)
                    if c == '\r': buf.append(10); s.emit('\n'); break
                mu.mem_write(s.lin(ds, dx), bytes(buf)); s.w(UC_X86_REG_AX, len(buf)); return
            f = s.handles.get(bx)
            if not f: s.setcf(True); s.w(UC_X86_REG_AX, 6); return
            d = f.read(cx); mu.mem_write(s.lin(ds, dx), d); s.w(UC_X86_REG_AX, len(d))
        elif ah == 0x40:
            d = s.rd(s.lin(ds, dx), cx)
            if bx in (1, 2):
                for c in d: s.emit(chr(c))
                s.w(UC_X86_REG_AX, cx); return
            f = s.handles.get(bx)
            if not f: s.setcf(True); s.w(UC_X86_REG_AX, 6); return
            if cx == 0: f.truncate()
            else: f.write(d)
            s.w(UC_X86_REG_AX, cx)
        elif ah == 0x41:
            p = s.path(s.asciiz(ds, dx))
            if os.path.exists(p): os.remove(p)
            else: s.setcf(True); s.w(UC_X86_REG_AX, 2)
        elif ah == 0x42:
            f = s.handles.get(bx)
            if not f: s.setcf(True); s.w(UC_X86_REG_AX, 6); return
            off = (cx << 16) | dx
            if off & 0x80000000: off -= 1 << 32
            f.seek(off, al); p = f.tell(); s.w(UC_X86_REG_AX, p & 0xFFFF); s.w(UC_X86_REG_DX, p >> 16)
        elif ah == 0x43: s.w(UC_X86_REG_CX, 0x20)
        elif ah == 0x44: s.w(UC_X86_REG_DX, 0x80 if bx < 3 else 0)
        elif ah == 0x47: mu.mem_write(s.lin(ds, s.r(UC_X86_REG_SI)), b'\0')
        elif ah == 0x48: s.w(UC_X86_REG_AX, 0x9000) if bx < 0x1000 else (s.setcf(True), s.w(UC_X86_REG_AX, 8), s.w(UC_X86_REG_BX, 0x1000))
        elif ah in (0x49, 0x4A): pass
        elif ah == 0x4C: s.exitcode = al; mu.emu_stop()
        elif ah == 0x4E or ah == 0x4F:
            if ah == 0x4E:
                import fnmatch
                pat = s.asciiz(ds, dx).replace('\\', '/').split('/')[-1].upper()
                pat = pat.replace('*.*', '*')
                s.findlist = sorted(e for e in os.listdir(s.cwd) if os.path.isfile(os.path.join(s.cwd, e)) and fnmatch.fnmatch(e.upper(), pat))
            if not s.findlist: s.setcf(True); s.w(UC_X86_REG_AX, 18); return
            e = s.findlist.pop(0); st = os.stat(os.path.join(s.cwd, e))
            rec = bytearray(43); rec[21] = 0x20; struct.pack_into('<I', rec, 26, st.st_size)
            nm = e.upper().encode('latin1')[:12]; rec[30:30 + len(nm)] = nm
            mu.mem_write(s.lin(*s.dta), bytes(rec))
        elif ah == 0x56:
            a = s.path(s.asciiz(ds, dx)); b = s.path(s.asciiz(s.r(UC_X86_REG_ES), s.r(UC_X86_REG_DI)))
            if os.path.exists(a): os.replace(a, b)
            else: s.setcf(True); s.w(UC_X86_REG_AX, 2)
        elif ah == 0x57: s.w(UC_X86_REG_CX, 0); s.w(UC_X86_REG_DX, 0)
        elif ah == 0x29: s.w(UC_X86_REG_AX, 0)
        elif ah == 0x0D: pass
        elif ah == 0x3B: pass
        elif ah == 0x0F: pass
        else:
            s.unimpl.append(('INT21', hex(ah)))
            s.setcf(True)

    def screen(s):
        """текстовият екран B800:0 (ако програмата пише направо в него)"""
        v = s.rd(0xB8000, 80 * 25 * 2); lines = []
        for y in range(25):
            l = ''.join(chr(v[(y * 80 + x) * 2]) if v[(y * 80 + x) * 2] else ' ' for x in range(80)).rstrip()
            lines.append(l)
        while lines and not lines[-1]: lines.pop()
        return '\n'.join(lines)

    def run(s):
        mu = s.mu
        def cnt(mu, addr, size, ud):
            s.icount += 1
            if s.icount >= s.maxins: mu.emu_stop()
        # броене на инструкции е бавно; броим блокове вместо това
        def blk(mu, addr, size, ud):
            s.blocks += 1
            if s.blocks * 4 >= s.maxins: mu.emu_stop()
        mu.hook_add(UC_HOOK_BLOCK, blk)
        ip = 0x100
        try:
            mu.emu_start(BASE + ip, 0)
        except UcError as e:
            cs = s.r(UC_X86_REG_CS); ipn = s.r(UC_X86_REG_IP)
            s.unimpl.append(('UCERR', str(e), '%04X:%04X' % (cs, ipn)))
        return ''.join(s.out)

def run(com, keys='', cwd='.', args='', **kw):
    d = DOS(com, keys, cwd, args, **kw)
    o = d.run()
    return o, d

if __name__ == '__main__':
    com = sys.argv[1]; keys = sys.argv[2].encode().decode('unicode_escape') if len(sys.argv) > 2 else ''
    cwd = sys.argv[3] if len(sys.argv) > 3 else os.path.dirname(com) or '.'
    o, d = run(com, keys, cwd)
    print(o.replace('\r\n', '\n').replace('\r', '\n'))
    print('--- екран ---'); print(d.screen())
    print('--- изход:', d.exitcode, 'чака клавиш:', d.waiting, 'неподдържани:', d.unimpl[:10])
