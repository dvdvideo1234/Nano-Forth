# -*- coding: cp1251 -*-
import os
import sys, random; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from isa import *
from variants import VGS
S=str.split; rnd=random.Random(7)
# данни n (байтове), R: [src / a1], A = dst / a2
COPY=S("DUP L:1 AND IF:ev C@R+ XA C!R+ XA #ev U2/ JMP:t #l @R+ XA !R+ XA #t IFM:l DROP")
CMP =S("DUP L:1 AND IF:ev C@R+ XA C@R+ XA XOR IF:ev JMP:x #ev U2/ JMP:t #l @R+ XA @R+ XA XOR IF:t JMP:x #t IFM:l 1+ JMP:end #x DROP L:1 #end")
bad=0
for n in range(0,12):
    for kind in ('copy','eq','ne'):
        mem=bytearray(rnd.randrange(256) for _ in range(65536)); s,d=0x2001,0x3000
        if kind!='copy':
            mem[d:d+n]=mem[s:s+n]
            if kind=='ne':
                if n==0: continue
                p=rnd.randrange(n); mem[d+p]^=0x40
        orig=bytes(mem)
        vm=VM([n],[s],mem); vm.HA=d; run(VGS,COPY if kind=='copy' else CMP,vm)
        if kind=='copy': ok=vm.m[d:d+n]==orig[s:s+n] and vm.m[d+n]==orig[d+n] and vm.ds==[]
        else: ok=vm.ds==[0 if kind=='eq' else 1]
        bad+=not ok
        if n in (7,8) and kind!='ne': print(kind,n,'байта: %.2f такта'%vm.cost)
print('грешки:',bad)
