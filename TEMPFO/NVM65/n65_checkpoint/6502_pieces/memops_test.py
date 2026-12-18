import asm6502, cpu6502, random, re, sys
SRC=r'''
P_MCMP:      ; MEM= ( A1 A2 L -- )  RESULT IN AR
    jsr     _GET3W
    beq   _ENDCMP?
_CMP1:
    lda     (SRC_LO),y
    cmp     (AR_LO),y
    bne     _ON_X        ; NOK
    iny
    bne     _ENDCMP?
    inc     AR_HI
    inc     SRC_HI
_ENDCMP?:
    inx
    bne       _CMP1
    inc   TMP
    bne       _CMP1
    stx     AR_LO
    stx     AR_HI
    jmp     NEX     ; OK

P_MEMCPY:      ; CMOVE
    jsr     _GET3W
    beq   _ENDCPY
_EVENA:
    lda     (SRC_LO),y
    sta     (AR_LO),y
    iny
    bne     _ENDCPY
    inc     AR_HI
    inc     SRC_HI
_ENDCPY:
    inx
    bne       _EVENA
    inc   TMP
    bne       _EVENA
_ON_X:
    clc
    tya
    adc   AR_LO
    sta   AR_LO
    bcc   _ON_X2
    inc   AR_HI
_ON_X2:
    jmp     NEX

P_MEMCPYM:     ; CMOVE>
    jsr       _GET3W
    beq   _PGDN?
_A2:
    dey
    lda       (SRC_LO),y
    sta       (AR_LO),y
_PGDN?:
    tya
    bne       _END?
_PGDN:
    dec       AR_HI
    dec       SRC_HI
_END?:
    inx
    bne       _A2
    inc   TMP
    bne       _EVENA0
    jmp       _ON_X

P_PARS:  ; (PARS
    jsr     _GET3W
    sty   len_lo
    sty   len_hi
    lda   ar_lo
    sty   ar_lo
    tay
    jmp     _PARS_SKIP
_next_char:
    iny
    bne     _PARS_SKIP
    inc     AR_HI
_PARS_SKIP:
    inx
    bne     _chk
    inc     tmp
    beq     _SKIP_END
_chk:
    lda     (AR_LO),y
    cmp     SRC_LO
    beq     _next_char
_SKIP_END:
    lda     AR_HI
    pha
    tya
    pha
    txa
    ora     TMP
    beq     _PARS_FINISH
_PARS_LOOP:
    INC LEN_LO
    BNE _PARS_token
    INC len_hi
_PARS_token:
    inx
    bne     _chk
    inc     tmp
    beq     _PARS_FINISH
    iny
    bne     _PARS_no_inc
    inc     AR_HI
_PARS_no_inc:
    lda     (AR_LO),y
    cmp     SRC_LO
    bne     _PARS_LOOP
_PARS_FINISH:
    lda   len_hi
    pha
    lda   len_lo
    pha
P_LDLEN:
    lda   tmp
    pha
    txa
    pha
    jmp     NEX

_GET3W:
    clc
    db      $A9
_GET2W:
    sec
    pla
    tay
    pla
    tax
    pla
    sta     LEN_LO
    pla
    sta     LEN_HI
    bcs   _2W
    pla
    sta     AR_LO
    pla
    sta     AR_HI
_2W:
    pla
    sta     SRC_LO
    pla
    sta     SRC_HI
    txa
    pha
    tya
    pha
    lda       LEN_LO
    eor   #255
    tax
    lda       LEN_HI
    eor   #255
    sta       TMP
    ldy   #0
    rts
'''
def prep(t, fix_a2):
    t=t.replace('_ENDCMP?','_endcmp').replace('_PGDN?','_pgdnq').replace('_END?','_endq')
    if fix_a2: t=t.replace('_EVENA0','_A2')
    return t.replace('NEX','nibdone')
HEAD='''
tmp    equ $12
tmph   equ $13
ar_lo  equ $17
ar_hi  equ $18
src_lo equ $1b
src_hi equ $1c
len_lo equ $1d
len_hi equ $1e
  org $2000
'''
TAIL='''
nibdone:
  nop
'''
def build(fix):
    return asm6502.assemble(HEAD+prep(SRC,fix)+open('pars_fixed.asm',encoding='cp1251').read()+TAIL)
try: build(False)
except Exception as e: print('AS WRITTEN: assembler error ->',str(e)[:90])
org,code,sym=build(True)
def run(label,args,mem_init,maxsteps=2_000_000):
    m=bytearray(65536); m[org:org+len(code)]=code
    for a,v in mem_init.items(): m[a:a+len(v)]=v
    c=cpu6502.CPU(m); c.S=0xF0
    for v in args: c.push(v>>8); c.push(v&255)
    c.pc=sym[label]
    while c.pc!=sym['nibdone']:
        c.step()
        if c.steps>maxsteps: return None
    return c,m
random.seed(5)
bad={'cmove':0,'cmove>':0,'mem=':0}; N=0
for _ in range(150):
    n=random.choice([0,1,2,5,255,256,257,300,513]); s=0x3000+random.randrange(256); d=0x5000+random.randrange(256)
    data=bytes(random.randrange(256) for _ in range(n))
    r=run('p_memcpy',[s,d,n],{s:data})
    c,m=r
    ok=bytes(m[d:d+n])==data and c.S==0xF0 and (m[0x17]|m[0x18]<<8)==d+n
    if not ok: bad['cmove']+=1; 
    # CMOVE>  end pointers
    es=s+n; ed=d+n
    r=run('p_memcpym',[es,ed,n],{s:data}); c,m=r
    ok=bytes(m[d:d+n])==data and c.S==0xF0
    if not ok: bad['cmove>']+=1
    # MEM=
    other=bytearray(data)
    diff=None
    if n and random.random()<0.6: diff=random.randrange(n); other[diff]^=0x55
    r=run('p_mcmp',[s,d,n],{s:data,d:bytes(other)}); c,m=r
    ar=m[0x17]|m[0x18]<<8
    exp=0 if diff is None else d+diff
    if ar!=exp or c.S!=0xF0: bad['mem=']+=1
    N+=1
print('random tests',N,'failures',bad)

# ---------------- PARS ----------------
def ref_pars(b,start,L,d):
    i=start; rem=L
    while rem>0 and b[i]==d: i+=1; rem-=1
    ts=i; tl=0
    while rem>0 and b[i]!=d: i+=1; rem-=1; tl+=1
    if rem>0: i+=1; rem-=1          # the delimiter after the token is consumed
    return (ts,tl,rem)
def run_pars(text,start,L,d):
    base=0x3000
    r=run('p_pars',[d,start,L],{base:text})
    c,m=r
    rem=c.pull()|c.pull()<<8; tl=c.pull()|c.pull()<<8; ts=c.pull()|c.pull()<<8
    return (ts,tl,rem),c.S
cases=[(b'  hello world ',0,14),(b'hello',0,5),(b'   ',0,3),(b'',0,0),(b'a b',0,3),(b'word ',0,5),(b'x'*300+b' y',0,302),(b' '*300+b'z',0,301)]
okc=0
for text,s0,L in cases:
    base=0x3000+0   # place text at $3000
    got,S=run_pars(text,base+s0,L,32)
    exp=ref_pars(bytearray(65536)[:0] or (b'\0'*base+text+b'\0'*10),base+s0,L,32)
    flag='OK' if got==exp else 'DIFF'
    if got==exp: okc+=1
    print('PARS',repr(text[:12]),'L=%d'%L,'got (start,len,rest)=',got,'expected',exp,flag)
print('PARS cases ok',okc,'of',len(cases))

random.seed(11); badp=0; M=0
for _ in range(400):
    L=random.choice([0,1,3,10,60,255,256,257,300,600]); d=32
    base=0x3000+random.randrange(256)
    text=bytes(random.choice([32,32,97,98,99,100]) if random.random()<0.9 else random.randrange(33,120) for _ in range(L))
    r=run('pars2',[d,base,L],{base:text}); c,m=r
    rem=c.pull()|c.pull()<<8; tl=c.pull()|c.pull()<<8; ts=c.pull()|c.pull()<<8
    exp=ref_pars(bytes(base)+text+b'\0'*5,base,L,d)
    if (ts,tl,rem)!=exp or c.S!=0xF0: badp+=1; print('FAIL pars2',L,(ts,tl,rem),exp) if badp<5 else None
    M+=1
print('fixed PARS random tests',M,'failures',badp)
