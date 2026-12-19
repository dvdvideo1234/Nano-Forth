# -*- coding: cp1251 -*-
# Четирите 16-командни варианта: естествени команди + емулация на всичко останало.
# 'i' = вмъква се на място, 'w' = дума (CALL + тяло + EXIT). 0/4/8/12 (скок, IF, NEXT, EXIT/лит.) са общи.
from isa import OP,FLD
S=str.split
class V: pass
def mk(name,nat,E):
    v=V(); v.name=name; v.NAT=set(S(nat)); v.E={k:(m,S(b)) for k,(m,b) in E.items()}; return v
# общи последователности с цикли (пишат се с макроси, затова важат за всеки вариант)
GEN={
 'CMOVE': ('w',">R SWAP JMP:n #l >R C@R+ XR SWAP XR C!R+ R> SWAP #n NEXT:l RDROP DROP EXIT"),
 'CMOVE>':('w',"DUP >R NOT 1+ + JMP:n #l OVER R@ + >R C@R+ RDROP OVER R@ + >R C!R+ RDROP #n NEXT:l RDROP NIP EXIT"),
 'MEM=':  ('w',">R SWAP JMP:n #l >R C@R+ XR SWAP >R C@R+ R> XR XOR IF:same R> 1- NIP RDROP EXIT #same R> SWAP #n NEXT:l RDROP DROP DROP L:0 EXIT"),
 'STEP':  ('i',"OVER L:1 AND IF:z A@ JMP:j #z L:0 #j +2/ >R L:1 AND SWAP L:0 +2/ NIP SWAP IF:nb MSK XOR #nb R>"),
 '+*':    ('w',">R JMP:n #l STEP #n NEXT:l RDROP EXIT"),
 'STEPD': ('i',">R DUP MSK AND SWAP DUP + SWAP R> DUP MSK AND >R DUP + SWAP IF:c0 1+ #c0 R> IF:t0 JMP:sub #t0 DUP A@ U< IF:sub JMP:end #sub A@ NOT 1+ + SWAP 1+ SWAP #end"),
 '-/':    ('w',">R JMP:n #l STEPD #n NEXT:l RDROP EXIT"),
 # една стъпка на FIND при несъвпадение: данни k (дължина на ключа), R: [a] -> R: [следващото заглавие]
 'ENT':   ('i',"C@R+ DUP IF:e DUP L:7 AND >R OVER R@ XOR IF:e U2/ U2/ U2/ R> + R> + >R #e"),
 # една стъпка на PARS (прескачане): данни d, R: [p] -> c сравнен с d
 'SCAN':  ('i',"C@R+ OVER XOR IF:e #e"),
 'NOT':   ('i',"DUP NAND"), 'AND':('i',"NAND DUP NAND"),
 'R@':    ('i',"R> DUP >R"), 'NIP':('i',">R DROP R>"),
 '@':     ('i',">R @R+ R> DROP"), '!':('i',">R !R+ R> DROP"),
 'C@':    ('i',">R C@R+ R> DROP"), 'C!':('i',">R C!R+ R> DROP"),
 'K':     ('i',"R> R> XR DUP XR >R >R XR"),
 'R2@':   ('i',"R> XR DUP XR >R"),
}
# ---- А: сегашният без разширенията
A=dict(GEN); A.update({
 'SWAP':('i',">R XR R>"), 'OVER':('i',">R DUP XR R>"), '+':('i',"+2/ DROP"),
 'U2/':('i',"L:0 +2/ NIP"), 'MSK':('i',"L:-1 L:0 +2/ NIP NOT"),
 '1-':('i',"L:-1 +"),
 'A@':('i',"L:240 >R @R+ RDROP"), 'A!':('i',"L:240 >R !R+ RDROP"),
 'U<':('w',"SWAP NOT +2/ NIP MSK AND IF:z L:-1 EXIT #z L:0 EXIT"),
 'C@R+':('i',"@R+ R> 1- >R L:255 AND"),
 'C!R+':('i',"@R+ L:-256 AND SWAP L:255 AND XOR R> L:-2 + >R !R+ R> 1- >R"),
})
VA=mk('А: сегашният без разширения',"+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR 1+ RDROP",A)
# ---- Г: R-указатели, +2/, байтове
G=dict(A); G.update({
 'RDROP':('i',"R> DROP"), '1+':('i',"L:1 +"),
 'C@':('i',">R C@R+ R> DROP"), 'C!':('i',">R C!R+ R> DROP"),
})
for k in ('C@R+','C!R+'): G.pop(k)
VG=mk('Г: +2/ @R+ !R+ и байтове',"+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR C@R+ C!R+",G)
# ---- Б: класически стек, адресът е на стека
B=dict(GEN); B.update({
 'SWAP':('i',"OVER >R >R DROP R> R>"), 'RDROP':('i',"R> DROP"),
 'XOR':('w',"OVER OVER NAND DUP >R NAND SWAP R> NAND NAND EXIT"),
 '1+':('i',"L:1 +"), '1-':('i',"L:-1 +"), 'XR':('i',"R> SWAP >R"),
 '@R+':('i',"R> DUP L:2 + >R @"), '!R+':('i',"R> DUP L:2 + >R !"),
 'C@R+':('i',"R> DUP 1+ >R C@"), 'C!R+':('i',"R> DUP 1+ >R C!"),
 'MSK':('i',"L:-1 U2/ NOT"),
 'K':('i',"R> R> R> DUP >R SWAP >R SWAP >R"), 'R2@':('i',"R> R> DUP >R SWAP >R"),
 'U<':('w',"OVER U2/ OVER U2/ NOT 1+ + DUP IF:eq MSK AND >R DROP DROP R> IF:f L:-1 EXIT #eq DROP L:1 AND SWAP L:1 AND NOT AND IF:f L:-1 EXIT #f L:0 EXIT"),
 # (a+b)>>1 без пренос: (a>>1)+(b>>1)+(a&b&1)
 '+2/':('w',"OVER OVER AND L:1 AND >R OVER U2/ OVER U2/ + R> + >R + R> EXIT"),
 'A@':('i',"L:240 @"), 'A!':('i',"L:240 !"),
 'CMOVE':('w',">R JMP:n #l OVER C@ OVER C! 1+ SWAP 1+ SWAP #n NEXT:l RDROP NIP EXIT"),
 'CMOVE>':('w',"DUP >R NOT 1+ + JMP:n #l OVER R@ + C@ OVER R@ + C! #n NEXT:l RDROP NIP EXIT"),
 'MEM=':('w',">R JMP:n #l OVER C@ OVER C@ XOR IF:same NIP RDROP EXIT #same 1+ SWAP 1+ SWAP #n NEXT:l RDROP DROP DROP L:0 EXIT"),
 'ENT':('i',"R> DUP 1+ >R C@ DUP IF:e DUP L:7 AND >R OVER R@ XOR IF:e U2/ U2/ U2/ R> + R> + >R #e"),
})
VB=mk('Б: класически стек (адресът е на стека)',"+ DROP NAND @ DUP R> ! >R C@ OVER U2/ C!",B)
# ---- В: регистър A (тук A е чернова; потребителският A е в паметта)
W=dict(B); W.update({
 'SWAP':('i',"HA! >R HA@ R>"), 'OVER':('i',">R DUP HA! R> HA@"),
 '@':('i',"HA! @A+"), '!':('i',"HA! !A+"), 'C@':('i',"HA! C@A+"),
 'C!':('i',"HA! L:255 AND @A+ L:-256 AND + HA@ L:-2 + HA! !A+"),
 '@R+':('i',"R> HA! @A+ HA@ >R"), '!R+':('i',"R> HA! !A+ HA@ >R"),
 'C@R+':('i',"R> HA! C@A+ HA@ >R"),
 'C!R+':('i',"R> HA! L:255 AND @A+ L:-256 AND + HA@ L:-2 + HA! !A+ HA@ L:-1 + >R"),
 'A@':('i',"L:240 HA! @A+"), 'A!':('i',"L:240 HA! !A+"),
 'CMOVE':('w',">R JMP:n #l OVER HA! C@A+ OVER C! 1+ SWAP 1+ SWAP #n NEXT:l RDROP NIP EXIT"),
 'MEM=':('w',">R JMP:n #l OVER HA! C@A+ OVER C@ XOR IF:same NIP RDROP EXIT #same 1+ SWAP 1+ SWAP #n NEXT:l RDROP DROP DROP L:0 EXIT"),
 'ENT':('i',"R> HA! C@A+ HA@ >R DUP IF:e DUP L:7 AND >R OVER R@ XOR IF:e U2/ U2/ U2/ R> + R> + >R #e"),
})
VW=mk('В: регистър A',"HA@ DROP NAND + DUP R> C@A+ >R @A+ HA! U2/ !A+",W)
VARS=[VA,VB,VW,VG]
# ---- Г': като Г, но 1+ вместо C!R+
G2=dict(A); G2.pop('C@R+'); G2['RDROP']=('i',"R> DROP")
VG2=mk("Г': +2/ @R+ !R+ C@R+ 1+","+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR C@R+ 1+",G2)
VARS.append(VG2)

# ---- Г'+XA: XA = размяна на върха на R с регистъра A; A е потребителският регистър (A@ A! на ядрото)
XA=dict(G2); XA.update({
 'A@':('i',"XA R> DUP >R XA"), 'A!':('i',">R XA R> DROP"),
 'CMOVE':('w',"SWAP >R XA >R JMP:n #l >R C@R+ XA C!R+ XA R> #n NEXT:l RDROP XA R> NIP EXIT"),
 'MEM=':('w',"SWAP >R XA >R JMP:n #l >R C@R+ XA C@R+ XA XOR IF:same RDROP RDROP XA R> 1- EXIT #same R> #n NEXT:l RDROP DROP XA RDROP L:0 EXIT"),
 '1+':('i',"L:1 +"), '1-':('i',"L:-1 +"),
})
NOXR=dict(XA); NOXR.update({'XR':('i',"XA >R XA R> XA"), 'R2@':('i',"R> R> DUP >R >R XA >R XA R> XA"), 'K':('i',"R> R2@ SWAP >R")})
NOXOR=dict(XA); NOXOR['XOR']=('w',"OVER OVER NAND DUP >R NAND SWAP R> NAND NAND EXIT")
VX1=mk("Г'+XA без XR","+2/ DROP NAND XOR DUP R> !R+ >R @R+ XA C@R+ 1+",NOXR)
VX2=mk("Г'+XA без 1+","+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR C@R+ XA",XA)
VX3=mk("Г'+XA без XOR","+2/ DROP NAND DUP R> !R+ >R @R+ XR C@R+ 1+ XA",NOXOR)
for v in (VX1,VX2,VX3): v.areg=True
VARS+=[VX1,VX2,VX3]
# ---- Г+XA без XR: байтовете на Г (C@R+ C!R+) + XA вместо XR
GX=dict(G); GX.update({k:XA[k] for k in ('A@','A!','CMOVE','MEM=')}); GX.update({k:NOXR[k] for k in ('XR','R2@','K')})
VX4=mk("Г+XA без XR","+2/ DROP NAND XOR DUP R> !R+ >R @R+ XA C@R+ C!R+",GX); VX4.areg=True
VARS.append(VX4)

# общо за новия речник (000lllll, име, xt, xt2): следващото заглавие = a+1+L+4, без измествания
GEN['ENT2']=('i',"C@R+ DUP IF:e DUP >R OVER XOR IF:e R> R> + L:4 + >R #e")
for _v in VARS: _v.E.setdefault('ENT2',(GEN['ENT2'][0],S(GEN['ENT2'][1])))
VB.E['ENT2']=('i',S("R> DUP 1+ >R C@ DUP IF:e DUP >R OVER XOR IF:e R> R> + L:4 + >R #e"))
VW.E['ENT2']=('i',S("R> HA! C@A+ HA@ >R DUP IF:e DUP >R OVER XOR IF:e R> R> + L:4 + >R #e"))
# ---- Г*: (?- вместо (R- (1- на данните, преход при >= 0), XA на четен код, XR и C@R+
GS=dict(XA); GS.update({'1-':('i',"F1-"), '1+':('i',"L:1 +")})
VGS=mk("Г*: (?- XA XR C@R+","+2/ DROP NAND XOR DUP R> !R+ >R @R+ XR XA C@R+",GS); VGS.areg=True
VGS.FIELD={'NEXT':OP+FLD+OP}                       # (R- = R> (?- >R
VGS.E['ENT2']=('i',S(GEN['ENT2'][1]))
VARS.append(VGS)
