#!/usr/bin/env python3
# run_n65.py - run N65FORTH.bin on py65 (pip install py65)
#   py run_n65.py [N65FORTH.bin]        keyboard/stdin -> Forth, output -> stdout
# Memory map: bin loaded at $0300, start at $0320.
#   $F001 write = output byte      $F004 read = next input byte
#   $F008/$F009 write = address of counted file name (opens the file)
#   $F008 read = status (0 = opened)   $F00A read = next file byte (0 = end)
import sys, os
from py65.devices.mpu6502 import MPU
from py65.memory import ObservableMemory

binfile = sys.argv[1] if len(sys.argv) > 1 else 'N65FORTH.bin'
data = open(binfile, 'rb').read()

mem = ObservableMemory()
mpu = MPU(memory=mem)
for i, b in enumerate(data):
    mem._subject[0x0300 + i] = b          # load without triggering observers

class Done(Exception): pass

st = {'name': [], 'data': [], 'status': 1}
inbuf = []

def getc(addr):
    if not inbuf:
        line = sys.stdin.readline()
        if not line: raise Done()
        inbuf.extend(line.replace('\r', '').encode('latin1'))
    return inbuf.pop(0)

def putc(addr, val):
    sys.stdout.write(chr(val & 255)); sys.stdout.flush()

def fwrite(addr, val):
    st['name'].append(val & 255)
    if len(st['name']) == 2:
        a = st['name'][0] | st['name'][1] << 8; st['name'] = []
        n = mem._subject[a]
        nm = bytes(mem._subject[a + 1 + i] for i in range(n)).decode('latin1')
        for cand in (nm, nm.lower(), nm.upper(), nm + '.f', nm.lower() + '.f', nm.upper() + '.F'):
            if os.path.isfile(cand):
                st['data'] = list(open(cand, 'rb').read()); st['status'] = 0; return
        st['data'] = []; st['status'] = 1

def fstatus(addr): return st['status']
def fbyte(addr): return st['data'].pop(0) if st['data'] else 0

mem.subscribe_to_write([0xF001], putc)
mem.subscribe_to_read([0xF004], getc)
mem.subscribe_to_write([0xF008, 0xF009], fwrite)
mem.subscribe_to_read([0xF008], fstatus)
mem.subscribe_to_read([0xF00A], fbyte)

mpu.pc = 0x0320
try:
    while True:
        mpu.step()
except (Done, KeyboardInterrupt):
    pass
