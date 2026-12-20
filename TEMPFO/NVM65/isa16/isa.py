# -*- coding: cp1251 -*-
# Мини-машина за 4-те 16-командни варианта: изпълнява емулационни последователности, мери цената им
# (модел „просто“: нибъл 1 такт + 1/4 клетка, полева команда 1,75, CALL 1, EXIT 1,5, достъп до паметта +1)
# и ги проверява срещу семантиката на сегашния NVM на случайни състояния.
import random
M=0xFFFF; UA=0x00F0            # потребителският регистър A живее в паметта на UA (във всички варианти)
OP,FLD,CALLC,EXITC=1.25,1.75,1.0,1.5
class Halt(Exception): pass
class VM:
    def __init__(s,ds,rs,mem,A=0):
        s.ds=list(ds); s.rs=list(rs); s.m=bytearray(mem); s.HA=A; s.cost=0.0; s.memacc=0
    def rb(s,a): s.memacc+=1; return s.m[a&M]
    def wb(s,a,v): s.memacc+=1; s.m[a&M]=v&255
    def rw(s,a): s.memacc+=1; return s.m[a&M]|s.m[(a+1)&M]<<8
    def ww(s,a,v): s.memacc+=1; s.m[a&M]=v&255; s.m[(a+1)&M]=(v>>8)&255
    def prim(s,p):
        d=s.ds; r=s.rs
        if p=='+2/': t=d.pop(); sm=t+d[-1]; d[-1]=sm&M; d.append(sm>>1)
        elif p=='DROP': d.pop()
        elif p=='NAND': t=d.pop(); d[-1]=~(d[-1]&t)&M
        elif p=='XOR': t=d.pop(); d[-1]^=t
        elif p=='DUP': d.append(d[-1])
        elif p=='R>': d.append(r.pop())
        elif p=='>R': r.append(d.pop())
        elif p=='!R+': s.ww(r[-1],d.pop()); r[-1]=(r[-1]+2)&M
        elif p=='@R+': d.append(s.rw(r[-1])); r[-1]=(r[-1]+2)&M
        elif p=='C!R+': s.wb(r[-1],d.pop()); r[-1]=(r[-1]+1)&M
        elif p=='C@R+': d.append(s.rb(r[-1])); r[-1]=(r[-1]+1)&M
        elif p=='XR': t=d.pop(); d.append(r[-1]); r[-1]=t
        elif p=='1+': d[-1]=(d[-1]+1)&M
        elif p=='RDROP': r.pop()
        elif p=='+': t=d.pop(); d[-1]=(d[-1]+t)&M
        elif p=='@': d[-1]=s.rw(d[-1])
        elif p=='!': a=d.pop(); s.ww(a,d.pop())
        elif p=='C@': d[-1]=s.rb(d[-1])
        elif p=='C!': a=d.pop(); s.wb(a,d.pop())
        elif p=='OVER': d.append(d[-2])
        elif p=='U2/': d[-1]>>=1
        elif p=='XA': t=r[-1]; r[-1]=s.HA; s.HA=t      # размяна на върха на R с регистъра A
        elif p=='HA@': d.append(s.HA)
        elif p=='HA!': s.HA=d.pop()
        elif p=='C@A+': d.append(s.rb(s.HA)); s.HA=(s.HA+1)&M
        elif p=='@A+': d.append(s.rw(s.HA)); s.HA=(s.HA+2)&M
        elif p=='!A+': s.ww(s.HA,d.pop()); s.HA=(s.HA+2)&M
        else: raise KeyError(p)
# ---------- изпълнение на последователност с макроси, думи, етикети ----------
def run(var,seq,vm,depth=0,limit=100000):
    """seq: списък от токени; 'L:n' = кратък литерал; 'IF:x','JMP:x','NEXT:x','#x' = етикет; 'EXIT'.
       Име от var.E -> разгъва се (inline) или се вика (дума)."""
    lab={t[1:]:i for i,t in enumerate(seq) if t.startswith('#')}
    i=0; steps=0
    while i<len(seq):
        steps+=1
        if steps>limit: raise Exception('безкраен цикъл')
        t=seq[i]; i+=1
        if t.startswith('#'): continue
        if t=='EXIT': vm.cost+=EXITC; return 'EXIT'
        if t=='F1-': vm.cost+=FLD; vm.ds[-1]=(vm.ds[-1]-1)&M; continue     # (?- с поле 0 = 1-
        if t.startswith('L:'): vm.cost+=FLD; vm.ds.append(int(t[2:])&M); continue
        if t.startswith('IF:'): vm.cost+=FLD; i=lab[t[3:]] if vm.ds.pop()==0 else i; continue
        if t.startswith('IFM:'):                     # (?- : 1- на върха на данните, преход при >= 0 (без снемане)
            vm.cost+=FLD; vm.ds[-1]=(vm.ds[-1]-1)&M
            if vm.ds[-1]<0x8000: i=lab[t[4:]]
            continue
        if t.startswith('JMP:'): vm.cost+=FLD; i=lab[t[4:]]; continue
        if t.startswith('NEXT:'):
            vm.cost+=FLD; vm.rs[-1]=(vm.rs[-1]-1)&M
            if vm.rs[-1]<0x8000: i=lab[t[5:]]
            continue
        if t in var.NAT: m0=vm.memacc; vm.prim(t); vm.cost+=OP+(vm.memacc-m0); continue
        mode,body=var.E[t]
        if mode=='i': run(var,body,vm,depth+1)
        else:
            vm.cost+=CALLC; vm.rs.append(0xBEEF)
            if run(var,body,vm,depth+1)!='EXIT': raise Exception('думата %s няма EXIT'%t)
            assert vm.rs.pop()==0xBEEF, 'R стекът е развален в %s'%t
    return None
# ---------- семантика на сегашния NVM (еталон) ----------
def ref(p,ds,rs,mem,A):
    d=list(ds); r=list(rs); m=bytearray(mem)
    rb=lambda a:m[a&M]; rw=lambda a:m[a&M]|m[(a+1)&M]<<8
    def ww(a,v): m[a&M]=v&255; m[(a+1)&M]=(v>>8)&255
    if p in ('+2/','DROP','NAND','XOR','DUP','R>','>R','!R+','@R+','XR','1+','RDROP','C!R+','C@R+'):
        v=VM(d,r,m); v.prim(p); return v.ds,v.rs,v.m,A
    if p=='1-': d[-1]=(d[-1]-1)&M
    elif p=='A@': d.append(A)
    elif p=='A!': A=d.pop()
    elif p=='U<': b=d.pop(); a=d.pop(); d.append(M if a<b else 0)
    elif p=='K': d.append(r[-3])
    elif p=='R2@': d.append(r[-2])
    elif p=='CMOVE':
        n=d.pop(); dd=d.pop(); sr=d.pop()
        for q in range(n): m[(dd+q)&M]=m[(sr+q)&M]
        d.append((dd+n)&M)
    elif p=='CMOVE>':
        n=d.pop(); e=d.pop(); sr=d.pop(); dd=(e-n)&M
        for q in range(n-1,-1,-1): m[(dd+q)&M]=m[(sr+q)&M]
        d.append(dd)
    elif p=='MEM=':
        n=d.pop(); a2=d.pop(); a1=d.pop(); res=0
        for q in range(n):
            if m[(a1+q)&M]!=m[(a2+q)&M]: res=(a2+q)&M; break
        d.append(res)
    elif p=='+*':
        cnt=d.pop()&31
        for _ in range(cnt):
            top=d[-1]; nxt=d[-2]; c_=0
            if nxt&1: top+=A; c_=top>>16; top&=M
            d[-2]=(nxt>>1)|((top&1)<<15); d[-1]=(top>>1)|(c_<<15)
    elif p=='-/':
        cnt=d.pop()&31
        for _ in range(cnt):
            top=d[-1]; nxt=d[-2]
            nx=nxt<<1; cn=nx>>16; nx&=M
            tp=(top<<1)|cn; c_=tp>>16; tp&=M
            if c_ or tp>=A: tp=(tp-A)&M; nx|=1
            d[-2]=nx; d[-1]=tp
    else: raise KeyError(p)
    return d,r,m,A
