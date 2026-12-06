#!/usr/bin/env python3
"""V56502 (Micro-Forth VM) под py65.   pip install py65
Употреба:  py run65.py 65TOKEN.bin
Прихваща: $F000 = BEMIT (Y = знак), $F004 = BKEY (връща Y = знак, A <> 0),
          $F008 = BINCLUDE (A:Y = адрес на низ с дължина = име на файл; INCLUDE),
          $F00C = BACCEPT  (A:Y = MAXLEN; (и $F00A); ред от включения файл в $0200, връща
                  дължината или -1 ($FFFF) когато файлът(овете) свърши).
След всеки изпълнен ред (когато VM-ът стигне до _MAIN) показва последните 3
елемента на двата стека: D = данни (хардуерен стек), R = връщания ($80..$FF).
Най-десният елемент е върхът (TOS). Ctrl-C (при четене на клавиш) = изход.
BRK ($00) = спира и показва PC.

INCLUDE: файлът се подава като вход на VM-а вместо клавиатурата.
  - по подразбиране байтовете са НЕПРОМЕНЕНИ (VM-ът има \\ и ( ), LLEN е достатъчно голям);
  - с  --prep : \\ и ( ... ) коментарите се махат, редовете се пренареждат на <= 60 знака;
  - докато върви INCLUDE изходът е скрит; при край се печата само резюме,
    при грешка (ABORT) се показва скритият изход и включването се прекъсва.
"""
import os
import sys
from py65.devices.mpu6502 import MPU

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
BIN = ARGS[0] if ARGS else "65TOKEN.bin"
RAW = "--prep" not in sys.argv     # по подразбиране INCLUDE подава файла НЕПРОМЕНЕН
BASE = 0x0800                              # ORG
RSP_X, PC_LO, PC_HI, PCY = 0x10, 0x11, 0x12, 0x19   # ZP променливи на VM-а
LINE_W = 60                                # макс. дължина на ред при INCLUDE
HERE_DIR = os.path.dirname(os.path.abspath(__file__))

try:                                       # Windows
    import msvcrt

    def readkey():
        while True:
            c = msvcrt.getwch()
            if c in ("\x00", "\xe0"):      # функционални клавиши - пропускаме
                msvcrt.getwch()
                continue
            return c
except ImportError:                        # Linux / macOS
    import termios
    import tty

    def readkey():
        fd = sys.stdin.fileno()
        old = termios.tcgetattr(fd)
        try:
            tty.setraw(fd)
            return sys.stdin.read(1)
        finally:
            termios.tcsetattr(fd, termios.TCSADRAIN, old)


def out(s):
    sys.stdout.write(s)
    sys.stdout.flush()


mpu = MPU()
mem = mpu.memory
data = open(BIN, "rb").read()
mem[BASE:BASE + len(data)] = list(data)
mpu.pc = BASE

# Адресите се вадят от самия бинарен файл (не се сменят ръчно при прекомпилиране):
P_INIT = mem[BASE + 1] | (mem[BASE + 2] << 8)       # jmp P_INIT в $0800

def find_main():
    """_MAIN е целта на скока в края на главния цикъл (dw P_JMP+1, _MAIN) след JSR TO4TH."""
    first = P_INIT + 14                                  # след cld..stx RSP_X (11 B) и JSR (3 B)
    for x in range(first, first + 80, 2):
        t = mem[x + 2] | (mem[x + 3] << 8)
        if first <= t < x and x - t <= 16 and t % 2 == 0:
            return t
    return P_INIT + 16                                   # резервен вариант


MAIN = find_main()
NEX1 = BASE + data.find(bytes([0xA4, PCY, 0xB1, PC_LO])) + 2   # ldy PCY; NEX1: lda (PC_LO),y

# ---- INCLUDE ----
inc_buf = []          # знаци, които още се подават на VM-а вместо клавиатурата
held = []             # скрит изход по време на INCLUDE
inc_info = []         # (име, брой редове) за резюмето
inc_dirs = [os.getcwd(), HERE_DIR]


def prep_forth(text, width=LINE_W):
    """Маха \\ и ( ) коментарите, пренарежда на редове <= width, всеки с CR."""
    toks, in_par = [], False
    for line in text.replace("\r", "").split("\n"):
        for t in line.split():
            if in_par:
                if t.endswith(")"):
                    in_par = False
                continue
            if t == "\\":
                break
            if t == "(":
                in_par = True
                continue
            toks.append(t)
    lines, cur = [], ""
    for t in toks:
        if cur and len(cur) + len(t) + 1 > width:
            lines.append(cur)
            cur = t
        else:
            cur = (cur + " " + t) if cur else t
    if cur:
        lines.append(cur)
    long_tok = [t for t in toks if len(t) > width]
    return lines, long_tok


def do_include(name):
    for d in inc_dirs:
        path = os.path.join(d, name)
        if os.path.isfile(path):
            break
    else:
        out("\r\n[INCLUDE: няма файл %s]\r\n" % name)
        return
    text = open(path, "rb").read().decode("latin-1")
    if RAW:
        body = text.rstrip()               # без празни знаци в края (иначе LF след последния CR)
        chars = [ord(ch) & 0xFF for ch in body] + [13]   # последният ред да се завърши
        inc_buf[0:0] = chars
        inc_info.append((name, len(body.split("\n"))))
        return
    lines, long_tok = prep_forth(text)
    if long_tok:
        out("\r\n[INCLUDE: твърде дълги токени (>%d): %s]\r\n" % (LINE_W, " ".join(long_tok[:3])))
    chars = [ord(ch) & 0xFF for ln in lines for ch in ln + "\r"]
    inc_buf[0:0] = chars                   # вложен INCLUDE: вмъква се отпред
    inc_info.append((name, len(lines)))


def finish_include():
    """Опашката се изпразни: резюме и край на скрития изход."""
    del held[:]
    for name, n in inc_info:
        out("[INCLUDE %s: %d реда]\r\n" % (name, n))
    del inc_info[:]


def take_line():
    """Един ред от включения файл за BACCEPT (управляващите знаци стават интервали)."""
    if not inc_buf:
        return None
    line = []
    while inc_buf:
        ch = inc_buf.pop(0)
        if ch == 13:
            break
        if ch == 10:
            continue
        line.append(32 if ch < 32 else ch)
    if not inc_buf:
        finish_include()
    return line


def emit(ch):
    if inc_buf or held_active():
        held.append(ch)
    else:
        out("\r\n" if ch == 13 else chr(ch))


def held_active():
    return bool(inc_buf)


def rts():
    s = mpu.sp
    lo = mem[0x100 + ((s + 1) & 0xFF)]
    hi = mem[0x100 + ((s + 2) & 0xFF)]
    mpu.sp = (s + 2) & 0xFF
    mpu.pc = ((hi << 8) | lo) + 1


def fmt(w):
    return "%d($%04X)" % (w - 65536 if w > 32767 else w, w)


def show_stacks():
    sp = mpu.sp
    dd = max(0, (0xFF - sp) // 2)                      # дълбочина на данните
    ds = [mem[0x101 + sp + 2 * i] | (mem[0x102 + sp + 2 * i] << 8)
          for i in range(min(3, dd))]
    rsp = mem[RSP_X]
    rd = ((254 - rsp) // 2) % 64                       # кръгов стек $80..$FF
    rs = []
    for i in range(min(3, rd)):
        a = 128 + ((rsp - 128 + 2 * i) % 128)
        rs.append(mem[a] | (mem[a + 1] << 8))
    out("D(%d): %s    R(%d): %s\r\n" % (
        dd, " ".join(fmt(w) for w in reversed(ds)) or "-",
        rd, " ".join("$%04X" % w for w in reversed(rs)) or "-"))


def flush_held():
    for ch in held:
        out("\r\n" if ch == 13 else chr(ch))
    del held[:]


while True:
    pc = mpu.pc
    if pc == 0xF000:                       # BEMIT
        emit(mpu.y)
        rts()
    elif pc == 0xF004:                     # BKEY
        if inc_buf:                        # знак от включен файл
            code = inc_buf.pop(0)
            if not inc_buf:                # последният знак: край на INCLUDE
                finish_include()
            mpu.y, mpu.a = code, 1
            rts()
            continue
        c = readkey()
        if c == "\x03":
            out("\n[изход]\n")
            break
        code = 13 if c in ("\r", "\n") else 8 if c in ("\x7f", "\x08") else ord(c) & 0xFF
        if code == 13:
            out("\r\n")                    # ехо на Enter (програмата не го праща)
        mpu.y, mpu.a = code, 1
        rts()
    elif pc in (0xF00A, 0xF00C):           # BACCEPT ( MAXLEN -- NEWLEN ): ред от include във $0200
        maxlen = min((mpu.a << 8) | mpu.y, 0x100)
        line = take_line()
        if line is None:
            mpu.a, mpu.y = 0xFF, 0xFF          # -1: край на включването
        else:
            line = line[:maxlen]
            for i, ch in enumerate(line):
                mem[0x200 + i] = ch
            mpu.a, mpu.y = (len(line) >> 8) & 0xFF, len(line) & 0xFF
        rts()
    elif pc == 0xF008:                     # BINCLUDE: INCLUDE име
        addr = (mpu.a << 8) | mpu.y
        n = mem[addr]
        do_include(bytes(mem[addr + 1:addr + 1 + n]).decode("latin-1"))
        rts()
    elif mem[pc] == 0x00:                  # BRK = вероятно изпълнение на данни
        flush_held()
        out("\n[BRK на $%04X, SP=$%02X]\n" % (pc, mpu.sp))
        break
    else:
        if pc == NEX1 and not inc_buf and ((mem[PC_HI] << 8) | mpu.y) == MAIN:
            show_stacks()                  # ред приключи, преди следващия ACCEPT
        if pc == P_INIT:
            if inc_buf or held:            # грешка по време на INCLUDE
                flush_held()
                del inc_buf[:]
                del inc_info[:]
                out("\r\n[INCLUDE прекъснат при грешка]")
            out("\n[INIT]\n")               # старт и всеки ABORT
        mpu.step()
