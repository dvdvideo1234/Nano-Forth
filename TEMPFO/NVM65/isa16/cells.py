# -*- coding: cp1251 -*-
import os
import sys, random; sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
from isa import *
from variants import VGS
S=str.split; rnd=random.Random(5)
# копиране: данни n-1 (брояч), R: [src], A=dst ;  тяло @R+ XA !R+ XA (?-
COPY=S("#l @R+ XA !R+ XA IFM:l")
# сравнение: данни n-1, R: [a1], A=a2 ; (? при равни -> към (?- ; иначе изход с разлика
CMP=S("#l @R+ XA @R+ XA XOR IF:c JMP:x #c IFM:l #x")
for name,seq in (('копиране',COPY),('сравнение',CMP)):
    for n in (1,4,8):
        mem=bytearray(rnd.randrange(256) for _ in range(65536)); s,d=0x2000,0x3000
        if name=='сравнение':
            mem[d:d+2*n]=mem[s:s+2*n]
        vm=VM([n-1],[s],mem); vm.HA=d; vm.cost=0; run(VGS,seq,vm)
        ok=(vm.m[d:d+2*n]==mem[s:s+2*n]) if name=='копиране' else (vm.ds==[0xFFFF])
        print(name,n,'клетки: цена %.2f, на клетка %.2f'%(vm.cost,vm.cost/n),'вярно' if ok else 'ГРЕШКА',vm.ds,hex(vm.rs[-1]),hex(vm.HA))
# разлика във втората клетка
mem=bytearray(65536); mem[0x2000:0x2008]=bytes([1,2,3,4,5,6,7,8]); mem[0x3000:0x3008]=bytes([1,2,3,9,5,6,7,8])
vm=VM([3],[0x2000],mem); vm.HA=0x3000; run(VGS,CMP,vm); print('разлика:',vm.ds,hex(vm.rs[-1]),hex(vm.HA))
