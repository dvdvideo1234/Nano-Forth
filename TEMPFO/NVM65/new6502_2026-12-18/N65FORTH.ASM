;======================================================================
; N65FORTH.src  --  nano-forth vm for 6502, new design (= prototype/nvm.py)
;
;   primary opcodes (nibble):
;     0 JMP  1 +2/  2 DROP  3 NAND  4 IF  5 XOR  6 DUP  7 POP
;     8 IF-  9 !R+ 10 PUSH 11 @R+  12 RET/ESC  13 XR  14 1+  15 RDROP
;   extended commands (QRET with a field, table entries 16..31):
;     0 PARS 1 CMP 2 CMOVE> 3 CMOVE 4 A@ 5 A! 6 EX 7 U< 8 FIND 9 C!R-
;    10 K 11 C!R+ 12 C@R+ 13 +* 14 !R- 15 -/
;   results on the stack: CMOVE ( src dst n -- dst+n ), CMOVE> ( src dst_end n -- dst' ) (PUSHMEM),
;   CMP ( a1 a2 n -- 0 | address in a2 of the first difference ), FIND ( s t r -- h f | s 0 )
;   A register after: FIND -> after the name / terminating 0, PARS -> the first unread byte
;
;   data stack  : 6502 hardware stack  $0100-$01ff
;                 push hi first, then lo.  pla => lo;  second pla => hi.
;   return stack: page 0 $80-$FF (circular), RSP_X points to lo of top.
;   pc          : pc_hi:pc_y  (pc_lo is always 0)
;======================================================================

;----------------------------------------------------------------------
; zero-page equates
;----------------------------------------------------------------------
nibi    equ  $10    ; nibble index 0-3
RSP_X   equ  $11
pc_lo   equ  $12    ; allways zero
pc_hi   equ  $13
pc_y    equ  $14
tmp     equ  $15
tmph    equ  $16
tmph2   equ  $17
cl_lo   equ  $18
cl_hi   equ  $19
ar_lo   equ  $1A    ; A register (A@ A! +* -/)
ar_hi   equ  $1B
cnt_lo  equ  $1C    ; CMOVE / FIND / PARS / CMOVU / CMP
cnt_hi  equ  $1D
dst_lo  equ  $1E
dst_hi  equ  $1F
src_lo  equ  $20    
src_hi  equ  $21

rspbtm  equ  $80    ; circular return stack bottom - 128 bytes

;----------------------------------------------------------------------
; dispatch table tblop at $0300, 32 entries (lo, hi)
;   0..15  primary opcodes        index = nibble*2
;  16..31  extended commands      index = 32 + id*2  (set by n_ret)
;----------------------------------------------------------------------
        org  $0300

tblop:
        dw    n_jmp              ;  0   QJMP   (>
        dw    n_p2div            ;  1   QP2D   +2/
        dw    n_drop             ;  2   QDROP  DROP
        dw    n_nand             ;  3   QNND   nand
        dw    n_if               ;  4   QIF    if
        dw    n_xor              ;  5   QXOR   XOR
        dw    n_dup              ;  6   QDUP   dup
        dw    n_pop              ;  7   QPOP   pop
        dw    n_ifm              ;  8   QIFM   if-
        dw    n_rstp             ;  9   QRSTP  !r+
        dw    n_push             ; 10   QPSH   push
        dw    n_rldp             ; 11   QRLDP  @r+
        dw    n_ret              ; 12   QRET   (X     (EXIT) / ;  / escape
        dw    n_xr               ; 13   QXR    xr
        dw    n_inc1             ; 14   Q1P    1+
        dw    n_rdrop            ; 15   QRDROP RDROP

        dw    x_pars             ; 16  ( 0) (PARS
        dw    x_cmp              ; 17  ( 1) MEM=    (CMP)
        dw    x_cmovu            ; 18  ( 2) (CMOVE>
        dw    x_cmove            ; 19  ( 3) (CMOVE
        dw    x_lda              ; 20  ( 4) A@
        dw    x_sta              ; 21  ( 5) A!
        dw    x_ex               ; 22  ( 6) EX
        dw    x_ult              ; 23  ( 7) U<
        dw    x_find             ; 24  ( 8) (FIND
        dw    x_crsm             ; 25  ( 9) C!R-
        dw    x_k                ; 26  (10) K
        dw    x_crsp             ; 27  (11) C!R+
        dw    x_crlp             ; 28  (12) C@R+
        dw    x_pmul             ; 29  (13) (+*
        dw    x_rsm              ; 30  (14) !R-
        dw    x_sdiv             ; 31  (15) (-/

  org   $340              ; right after the 64-byte dispatch table

;----------------------------------------------------------------------
; init -- one-time setup
;----------------------------------------------------------------------
init:
  ldx   #$0     ; data stack empty (grows down)
  stx   pc_lo
  dex
  txs
  ldx   #$80
  stx   RSP_X   ;return stack empty (grows down / circular)
  lda   #3          ; high byte of tblop ($0300)
  sta   jmp_a+2

nano_start:
        jsr to4th               ;
        dw   forth              ; call COLD: the Forth image starts at label 'forth'

;----------------------------------------------------------------------
; next -- inner interpreter loop
;   even cell -> call,  odd cell -> 4-nibble dispatch
;----------------------------------------------------------------------
nibs:
  sty  pc_y     ;3
  dex           ;2
  stx  cl_lo    ;3
  sta  cl_hi    ;3

  ldx  #3       ;2
nibdispatch:
  stx  nibi     ;3
  txa
  lsr a         ; odd - carry on
  tay           ; index in cl_lo,cl_hi
  lda  cl_lo,y
  bcc  dispatch
  lsr a
  lsr a
  lsr a
  and   #30
  jmp   dispatch2

dispatch:
  and #15
  asl a           ;2
dispatch2:
  sta  jmp_a+1    ;3           ; index in table
jmp_a:
  db   $6c,0,0

phay:
  pha
  tya
  pha
nibdone:
  ldx   nibi
  dex
  bpl   nibdispatch

next:
  ldy  pc_y         ; 4

getw:
  lda  (pc_lo),y    ; 5  fetch byte
  tax               ; 2
  lsr a             ; 2
  iny               ; 2
  lda  (pc_lo),y    ; 5  fetch byte
  iny               ; 2
  bne  next_tst     ; 3
  inc  pc_hi

next_tst:
  bcs  nibs         ; carry set -> odd -> nibble dispatch

  stx   cl_lo
  pha
  jsr   pcpush
  ldy   cl_lo
  pla
  sta  pc_hi
  jmp  getw

;----------------------------------------------------------------------
; n_ret -- QRET / escape.  nibi = slot k (3,2,1 have a field, 0 none)
;   rel_ofst -> X:A = 2*f ;  f = 0          : return
;   -13 <= f <= 3 (f<>0)   : command id = f+13 (f<0) / f+12 (f>0)
;   otherwise              : literal f+18 (f<-13) / f+1 (f>=4)
;----------------------------------------------------------------------
n_ret:
  ldx   nibi      ; nibnum is in x
  beq   do_ret    ; if nibnum=0
  cpx   #2        ; fast path: the field under RET is 0 -> plain return
  bcc   nr_k1     ;   k=1: field = N0      (cl_lo 3..0)
  beq   nr_k2     ;   k=2: field = N1N0    (cl_lo)
  lda   cl_hi     ;   k=3: field = N2N1N0  (cl_hi 3..0, cl_lo)
  and   #$0f
  bne   nr_slow
nr_k2:
  lda   cl_lo
  beq   do_ret
  bne   nr_slow   ; always
nr_k1:
  lda   cl_lo
  and   #$0f
  beq   do_ret
nr_slow:          ; field <> 0 : command or literal
  jsr   rel_ofst  ; in x:a  (x = nibi on entry)
  tay
  cpx   #128
  txa
  ror   a
  tax
  tya
  ror   a
  tay       ; working with register x:y = f

  cpy   #4
  txa
  sbc   #0
  bpl   lit_pos     ; f >= 4
  cpy   #$f3        ; x:y - (-13)
  txa
  sbc   #$ff
  bmi   lit_neg     ; f < -13
  tya               ; command
  bpl   cmd
  iny               ; f<0 : id = f+13
cmd:
  tya
  asl   a
  clc
  adc   #56         ; index = 32 + 2*id
  sta   jmp_a+1
  lda   #0
  sta   nibi        ; the command ends the cell (nibdone -> next)
  jmp   jmp_a
lit_pos:
  lda   #1
  bne   lit         ; always
lit_neg:
  lda   #18
lit:
  clc
  sty   tmp
  adc   tmp
  tay
  txa
  adc   #0
  pha               ; hi
  tya
  pha               ; lo
  jmp   next

do_ret:
  jsr   rpop
  sty  pc_y
  sta  pc_hi
  jmp   next

;----------------------------------------------------------------------
; primary opcodes
;----------------------------------------------------------------------
n_rldp:
  ldx   RSP_X
  jsr   ldd
  jmp   phay

n_push:
  pla                     ; lo
  tay
  pla                     ; hi
  jsr   rpush
  jmp   nibdone

n_pop:
  jsr   rpop
  jmp   phay

n_dup:
  tsx
  inx
  ldy  $100,x
  lda  $101,x
  jmp   phay

n_rstp:
  ldx   RSP_X
  pla
  jsr   stat
  pla
  jsr   stat
  jmp   nibdone

n_xr:
  ldx   RSP_X
  pla                     ; data tos lo
  tay
  pla                     ; data tos hi
  sta   tmp
  lda   1,x
  pha
  lda   0,x
  pha
  lda   tmp
  sta   1,x
  sty   0,x
  jmp   nibdone

n_drop:                   ; QDROP  ( x -- )
  pla
  pla
  jmp   nibdone

n_rdrop:                  ; QRDROP  R: ( x -- )
  jsr   rpop
  jmp   nibdone

n_xor:                    ; QXOR  ( a b -- a^b )   pla първо: адресите остават в $01xx
  pla                     ;   и при празен стек (не настъпва TIB в $02xx)
  tsx
  inx
  inx
  eor   $0100,x
  sta   $0100,x
  pla
  eor   $0101,x
  sta   $0101,x
  jmp   nibdone

n_inc1:                   ; Q1P  ( n -- n+1 )   inx: $100,x/$101,x - не излиза от $01xx
  tsx
  inx
  inc   $100,x
  bne   inc1_e
  inc   $101,x
inc1_e:
  jmp   nibdone

n_ifm:
  ; първо 1- (16-битов декремент на TOP), после условен преход/обход
  pla                 ; top_lo
  tsx                 ; X сочи под top_hi ($0101,x = top_hi)
  sec
  sbc   #$01          ; lo - 1
  pha                 ; връща новия top_lo, SP остава балансиран
  bcs   _no_decrhi    ; няма заем -> не намалява hi
  dec   $0101,x       ; има заем -> hi - 1
_no_decrhi:
  lda   $0101,x       ; нов top_hi след 1-
  bpl   n_jmp         ; прескача блока при >= 0
n_skip:               ; влиза в блока при < 0
  jmp   next

n_bios:           ; нибъл 0:  -> JMP към 6502 кода  (PC_HI:PCY)
  lda   pc_y          ; y = pcy, както при нормален вход в примитив
  sta   tmp           ; tmp:tmp2 = pc_hi:pcy = кодът след (;#
  lda   pc_hi
  sta   tmph
  jsr   rpop          ; новият pc = адреса за връщане (a:y)
  sta   pc_hi
  sty   pc_y          ; y = pcy, както при нормален вход в примитив
  jmp   (tmp)     ; машинният код се връща с jmp next (край на думата) / JMP next / JSR to4th

  align
bios:
  dw  $6E25         ; DUP 1+ DROP IF: IF в слот 0 взима adr в cnt -> машинният код по-долу
  pla
  tay
  pla
  jsr js
nxphay:
  pha
  tya
  pha
  jmp   next
js: jmp (cnt_lo)

n_if:
  pla             ; lo
  sta  cnt_lo
  pla             ; hi
  sta  cnt_hi
  ldx   nibi
  beq   n_bios
  ora  cnt_lo        ; zero test
  bne   n_skip

n_jmp:
  ldx   nibi      ; nibnum is in x
  beq   n_skip    ; if nibnum=0
  jsr   rel_ofst  ; in x:a
  clc
  adc   pc_y
  tay
  txa
  adc   pc_hi
  sta   pc_hi
  jmp  getw

n_nand:
  pla
  tsx
  inx
  inx
  and  $100,x      ;nxt_lo
  eor  #$ff        ; nand lo
  sta  $100,x
  pla
  and  $101,x      ;nxt_hi
  eor  #$ff        ; nand hi
  sta  $101,x
  jmp   nibdone

n_p2div:
  pla
  tsx
  inx
  inx
  clc
  adc  $100,x      ;nxt_lo
  sta  $100,x
  tay
  pla
  adc  $101,x      ;nxt_hi
  sta  $101,x
  ror  a           ;top_hi
  pha
  tya
  ror  a           ;top_lo
  pha
  jmp   nibdone

;----------------------------------------------------------------------
; extended commands (n_ret sets nibi = 0: nibdone -> next)
;----------------------------------------------------------------------

x_lda:                    ; A@  ( -- a )
  lda   ar_hi
  ldy   ar_lo
  jmp   nxphay

x_sta:                    ; A!  ( a -- )
  pla
  sta   ar_lo
  pla
  sta   ar_hi
  jmp   next

x_ult:                    ; U<  ( a b -- f )   f = -1 if a < b (unsigned), else 0
  pla                     ; b lo   (pla първо - не излиза от $01xx)
  sta   tmp
  pla                     ; b hi
  sta   tmph              ; 
  pla                     ; b hi
  cmp   tmp
  pla                     ; b hi
  sbc   tmph              ; C = 0 <=> a < b
carry_f:
  lda   #0
  sbc   #0                ; $FF при a < b, иначе 0
  pha
  pha
  jmp   next

x_crlp:                   ; C@R+  ( -- c )   read byte at [R], R + 1
  ldx   RSP_X
  jsr   ldat
  tay
  lda   #0
  jmp   nxphay

x_crsp:                   ; C!R+  ( c -- )   store byte at [R], R + 1
  ldx   RSP_X
  pla
  jsr   stat
  pla
  jmp   next

x_crsm:                   ; C!R-  ( c -- )   R - 1, then store byte at [R]
  ldx   RSP_X
  pla
  tay
  pla
  jmp   _rsm

x_rsm:                    ; !R-  ( x -- )    R - 2, then store the cell at [R]
  ldx   RSP_X
  jsr   decz
  pla
  tay
  pla
  sta   (0,x)
_rsm:
  jsr   decz
  tya
  sta   (0,x)
  jmp   next

x_k:                      ; K  ( -- x )   the THIRD R-stack element
  ldx   RSP_X
  inx
  inx
  bmi   xk_a
  ldx   #128
xk_a:
  inx
  inx
  bmi   xk_a2
  ldx   #128
xk_a2:
  lda   1,x
  ldy   0,x
  jmp   nxphay

x_ex:                     ; EX  exchange pc (next cell) with the top of the R-stack
  ldx   RSP_X
  lda   pc_hi
  ldy   1,x
  sta   1,x
  sty   pc_hi
  lda   pc_y
  ldy   0,x
  sta   0,x
  sty   pc_y
  jmp   next

x_pmul:                 ; +*  ( nxt top count -- nxt' top' )  count steps of 32-bit shift-right/add
  pla
  and  #31
  tay
  pla
  tya
  beq  _done            ; count 0 = no-op
  pla
  sta  tmp
  pla
  sta  tmph
  tsx
  inx                   ; $100,x = NXT_LO  $101,x = NXT_HI
pm_lp:
  lda  $100,x
  lsr  a                ; C = multiplier bit 0
  bcc  pm_shift
  clc
  lda  tmp
  adc  ar_lo
  sta  tmp
  lda  tmph
  adc  ar_hi
  sta  tmph
pm_shift:
  ror  tmph             ; 32-bit TOP:NXT shifted right, carry in at top
  ror  tmp
  ror  $101,x
  ror  $100,x
  dey
  bne  pm_lp
tmp_back:
  lda  tmph
  pha
  lda  tmp
  pha
_done:
  jmp  next

x_sdiv:                 ; -/  ( nxt top count -- nxt' top' )  count steps of restoring division
  pla
  and  #31
  tay
  pla
  tya
  beq  _done
  pla
  sta  tmp
  pla
  sta  tmph
  tsx
  inx
sd_lp:
  asl  $100,x             ; NXT_LO
  rol  $101,x             ; NXT_HI
  rol  tmp                ; TOP_LO
  rol  tmph               ; TOP_HI    (C = bit shifted out)
  bcs  sd_sub
  lda  tmph
  cmp  ar_hi
  bcc  sd_next            ; TOP < AREG
  bne  sd_sub
  lda  tmp
  cmp  ar_lo
  bcc  sd_next
sd_sub:
  sec
  lda  tmp
  sbc  ar_lo
  sta  tmp
  lda  tmph
  sbc  ar_hi
  sta  tmph
  inc  $100,x             ; quotient bit
sd_next:
  dey
  bne  sd_lp
  jmp  tmp_back

x_cmove:                  ; CMOVE  ( src dst n -- dst+n )  ascending
  tsx
  jsr  get3
  txs
  inc  cnt_hi
  ldx  cnt_lo
cm_pg0:
  txa
  bne  cm_pg
  dec  cnt_hi
  beq  cm_end
cm_pg:
  dex
  lda  (src_lo),y
  sta  (dst_lo),y
  iny
  bne  cm_pg0
  inc  src_hi
  inc  dst_hi
  jmp  cm_pg0
cm_end:
  clc
  tya
  adc  dst_lo
  tay
  lda  dst_hi
  adc  #0
  jmp  nxphay

x_cmovu:                  ; CMOVE>  ( src dst_end n -- dst' )  descending; dst' = dst_end-n (PUSHMEM)
  tsx
  jsr  get3
  txs
  clc
  lda  src_hi             ; adjust src
  adc  cnt_hi
  sta  src_hi
  ldx  cnt_hi
  inx
  ldy  cnt_lo             
  beq  cu_pages
  sec
  lda  dst_lo             ; adjust dst
  sbc  cnt_lo
  sta  dst_lo
  bcs  cu_lp
  dec  dst_hi
cu_lp:
  dey
  lda  (src_lo),y
  sta  (dst_lo),y
  tya
  bne  cu_lp
cu_pages:
  dec  src_hi
  dec  dst_hi
  dex                    ; x: -> pages
  bne  cu_lp
  inc  dst_hi
  lda  dst_hi
  ldy  dst_lo
  JMP  nxphay

x_cmp:                    ; CMP  ( a1 a2 n -- 0 | a )  a = the address in a2 of the first difference
  tsx                     ; src = a1, dst = a2
  jsr  get3
  txs
  inc  cnt_hi
  ldx  cnt_lo
cp_pg0:
  txa
  bne  cp_pg
  dec  cnt_hi
  beq  cp_ok
cp_pg:
  lda  (src_lo),y
  cmp  (dst_lo),y
  bne  cp_diff
  dex
  iny
  bne  cp_pg0
  inc  src_hi
  inc  dst_hi
  jmp  cp_pg0
cp_diff:              ; адресът в a2 на първата разлика
  clc
  tya
  adc  dst_lo
  tay
  lda  dst_hi
  adc  #0
  jmp  nxphay
cp_ok:                ; равни: 0
  lda  #0
  tay
  jmp  nxphay

x_pars:               ; PARS ( delim start len -- adr toklen rest )  A = първият непрочетен байт
  tsx
  jsr  get3           ; cnt = len, dst = start, src_lo = delim, y = 0
  txs
  lda  dst_lo         ; указател = dst_hi:Y (dst_lo = 0)
  sty  dst_lo
  tay
  lda  #0
  sta  tmp
  sta  tmph           ; toklen = 0
  ldx  cnt_lo         ; брояч = cnt_hi:X
ps_skip:
  txa
  ora  cnt_hi
  beq  ps_tok         ; буферът свърши преди токен
  lda  (dst_lo),y
  cmp  src_lo
  bne  ps_tok
  jsr  ps_adv
  jmp  ps_skip
ps_tok:
  lda  dst_hi
  pha
  tya
  pha                 ; началото на токена
ps_in:
  txa
  ora  cnt_hi
  beq  ps_end         ; буферът свърши в токена
  lda  (dst_lo),y
  cmp  src_lo
  beq  ps_del
  inc  tmp
  bne  ps_in1
  inc  tmph
ps_in1:
  jsr  ps_adv
  jmp  ps_in
ps_del:
  jsr  ps_adv         ; поглъща един разделител
ps_end:
  sty  ar_lo          ; A = първият непрочетен байт
  lda  dst_hi
  sta  ar_hi
  lda  tmph
  pha
  lda  tmp
  pha                 ; toklen
  lda  cnt_hi
  pha
  txa
  pha                 ; rest
  jmp  next
ps_adv:               ; указател + 1, брояч - 1
  iny
  bne  pa1
  inc  dst_hi
pa1:
  txa
  bne  pa2
  dec  cnt_hi
pa2:
  dex
  rts

;x_find:     ; FIND ( s t r -- h f | s 0 ) s - target; t - top of dictionary; r - regim
            ; режими:
            ;   r.hi = 1..254 : броене – подминава до r.hi записа, s е натрупвач -> ( s+n f ) f=0 има още / 2 край
            ;   r.hi = $FF    : компилиране – скрива най-новия запис (само прескачането от броенето,
            ;                   за бързина), после "име`" и "име" -> ( h 1 | h 3 | s 2 )
            ;   r.hi = 0      : търсене по име (r.lo = 0) или след-име -> ( h 1 | s 0 ):
            ;                   r.lo 1..2 = s е ключът (xt); 3..4 = s + още една клетка (xt + MTD);
            ;                   >= 5 = s сочи ключа; bit7 = само записи със SSSSS = n
            ; r.hi - cnt_hi <> 0  search after name {1 = byte; 2 = xt; else s points to target} or
            ; sssss = 3 for: { ($82 = xt + MTD),
            ;  ($81 = byte spetial for reverse engineering (6502,8086) using black board method 
            ;     , for debug purpose)}
            ; r.lo - cnt_lo <> 0  skip cnt_lo names, search then
            ;  {0 = normal search(for exec); ($81 = for compile) }
            ; A register: after the name (found) / the terminating 0 (not found)
            ;   entry [ssssslll][name][xt:2] (SSSSS = bytes after the name:
            ;  2 = xt; 3 = xt + MTD, , byte spetial , ...)
x_find:
  tsx
  jsr   get3           ; cnt = r, dst = t, src = s; y=0
  txs
  lda  cnt_hi         ; r.hi = 0  и  r.lo (без бит 7) = 3..4:
  bne  xf_go          ;   ключът е s + още една клетка от стека
  lda  cnt_lo
  and  #127
  cmp  #3
  bcc  xf_go
  cmp  #5
  bcs  xf_go
  pla                 ; клетката се взима ТУК, преди JSR fl_all
  sta  cl_lo
  pla
  sta  cl_hi
xf_go:
  jsr   fl_all         ; 
  ldx  #0
  bcc  fl_noz
  lda  dst_hi         ; намерено: h = dst (A и Y може да са развалени)
  ldy  dst_lo
  bcs  fl_res         ; винаги
fl_noz:
  lda  dst_lo         ; A = завършващата 0
  sta  ar_lo
  lda  dst_hi
  sta  ar_hi
  lda  src_hi
  ldy  src_lo
fl_res:
  pha
  tya
  pha
  lda  #0
  pha
  txa
  rol  a
  pha
  jmp  next

an_next:
  txa
  jsr  tonext
an_lp:                ; aftername
  ldy  #0
  lda  (dst_lo),y
  bne  an_hdr
  clc                 ; край на речника
  rts
an_hdr:
  tax                 ; x = [SSSSS LLL]
  ldy  cnt_hi        ; len aftername
  beq   skip_strict
  and   #$f8
  cmp  cnt_hi
  bne  an_next
skip_strict: 
  txa
  lsr   a
  lsr   a
  lsr   a
  cmp   cnt_lo        ; len aftername
  bcc an_next
  ldy   cnt_lo
  txa                 
  jsr  aftername      ; ar = dst+1+LLL
fl_ac:
  dey                 ; s[n-1..0] срещу ar[n-1..0]
  lda  (src_lo),y
  cmp  (ar_lo),y
  bne  an_next
  tya
  bne  fl_ac
  rts   ; carry set by cmp

fl_lpz:
  lda   cnt_lo
  bpl   by_len
  tax
  asl a
  asl a
  asl a
  sta   cnt_hi        ; len aftername special
  txa
by_len:  
  and   #127
  bne   an_main
  jmp fl_lp

fl_all:             ; 
  lda  cnt_hi         ; k за прескачане < 255
  beq  fl_lpz
  cmp  #255
  bne  fl_skipz
fl_tofcomp:
  jsr  fl_skip1?      ; най-новото име е скрито
  bcs  fl_ret2        ; празен речник: f = 2
  sty  cnt_hi         ; pure name search
  sty  cnt_lo         ; only name search
  lda  dst_hi
  pha
  lda  dst_lo
  pha
  lda  (src_lo),y
  tax
  inx
  txa
  sta  (src_lo),y     ; "име`"
  jsr  fl_lp
  ldy  #0
  lda  (src_lo),y
  tax
  dex
  txa
  sta  (src_lo),y
  pla
  tay
  pla
  tax
  bcs  fl_rts         ; "име`" намерено: f = 1
  sty  dst_lo
  stx  dst_hi
  jsr  fl_lp          ; "име"
  jmp  fl_ret1        ; f = 3 намерено / 2 не е

fl_skips:
  inc   src_lo        ; s = брояч на подминатите записи
  bne   fl_skp
  inc   src_hi
fl_skp:
  dec   cnt_hi
  beq   fl_skipx
fl_skipz:             ; r.hi = k (1..254): подминава до k записа
  jsr   fl_skip1?     ; C=1: dst е на завършващата 0
  bcc   fl_skips
  bcs   fl_ret2
fl_skipx:
  lda   (dst_lo),y    ; y = 0: следващият запис края ли е?
  beq   fl_ret2       ; f = 2: A = края
fl_rts:
  rts                 ; C = 0 (от tonext): f = 0, A = следващия запис
fl_ret2:
  clc                 ; f = 2, без търсене
fl_ret1:              ; f = 2 + C: X = 1 и прескачане на "ldx #0" след JSR fl_all
  tsx                 ; (идва се с JMP/Bxx от нивото на fl_all; INC не пипа C)
  inc   $101,x
  bne   fr1
  inc   $102,x
fr1:
  inc   $101,x
  bne   fr2
  inc   $102,x
fr2:
  ldx   #1
  rts

an_main:            ; 
  sta   cnt_lo
  pha
  lda   src_lo
  sta   tmph
  lda   src_hi
  sta   tmph2
  pla
  cmp   #5
  bcs   no_targ           ; 1..4: ключът е в tmph.. (cl_lo/cl_hi вече са попълнени)
only_src:
  lda   #0
  sta   src_hi
  lda   #tmph
  sta   src_lo
no_targ:
  lda   tmph2
  pha
  lda   tmph
  pha
  jsr   an_lp   ; aftername search
  pla   
  sta   src_lo
  pla
  sta   src_hi
  rts

fl_next:
  txa
  jsr  tonext
fl_lp:
  ldy  #0
  lda  (dst_lo),y
  beq  fl_no
  tax                 ; x = [SSSSS LLL]
fl_name:              ; y = 0
  and  #$07
  cmp  (src_lo),y
  bne  fl_next
  tay
fl_nc:
  lda  (src_lo),y
  cmp  (dst_lo),y
  bne  fl_next
  dey
  bne  fl_nc
  txa
  jsr  aftername      ; ar = dst+1+LLL
fl_end:
  sec
  rts

fl_skip1?:
  lda  (dst_lo),y     ; y = 0 
  beq  fl_end
  tax
tonext:              ; x = header byte: SSSSS = bytes after the name (bits 3-7) + length LLL (bits 0-2)
  and   #$07
  sta   tmp
  txa
  lsr   a
  lsr   a
  lsr   a
  sec                 ; +1 = the header byte
  adc   tmp           ; < 256, carry clear
  adc   dst_lo
  sta   dst_lo
  bcc   tonex1
  inc   dst_hi
fl_no:
  clc
tonex1:
  rts



;======================================================================
; helpers
;======================================================================

incdec?:
  iny
  bne  ps_dec?
  inc  dst_hi
ps_dec?:
  txa
  bne  ps_s0
  inc  cnt_hi
ps_s0:
  dex
  txa
  ora  cnt_hi
  rts
  
aftername:            ;  A register = address after the name
  and   #$07
  sec
aftername2:
  adc   dst_lo
  sta   ar_lo
  lda   dst_hi
  adc   #0
  sta   ar_hi
  rts

rpop:             ; връща  A:Y
    ldx     RSP_X
    lda     1,x
    ldy     0,x
    inx
    inx
    bmi     RPH2
    ldx     #128
RPH2:
    stx     RSP_X
    rts

pcpush:
    lda  pc_hi
rpush:             ; приема  A:Y
    ldx     RSP_X
    dex
    dex
    bmi     RPH1
    ldx     #254
RPH1:
    sta     1,x
    sty     0,x
    stx     RSP_X
    rts

stat:
    sta  (0,x)        ;store byte indirect
    jmp  inrz

ldd:
    jsr   ldat
    tay
ldat:
    lda  (0,x)        ;load indirect (rx)
inrz:
    inc  0,x
    bne  inr2         ;incr 0,x
    inc  1,x
inr2:
    rts

decz:
    lda  0,x
    bne  dz1          ;decr 0,x
    dec  1,x
dz1:
    dec  0,x
    rts

get3:                     ; ( src dst n -- )  -> cnt, dst, src ; y = 0
  inx
  lda  $100,x
  sta  cnt_lo
  inx
  lda  $100,x
  sta  cnt_hi
get2:
  inx
  lda  $100,x
  sta  dst_lo
  inx
  lda  $100,x
  sta  dst_hi
get1:
  inx
  lda  $100,x
  sta  src_lo
  inx
  lda  $100,x
  sta  src_hi
  ldy  #0
  rts

;----------------------------------------------------------------------
; rel_ofst -- 4-, 8- or 12-bit offset from CL_LO/CL_HI, sign-extended
;             to 16 bits in X:A (hi:lo).  in: X = nibi (3,2,1)
;----------------------------------------------------------------------
rel_ofst:
  cpx   #2
  beq   rel_8
  bcs   rel_12          ; nibi = 3

rel_4:                  ; nibi = 1 -> 4 bits (N0 in CL_LO 3..0)
  ldx   #$00
  lda   cl_lo
  and   #$0f
  bit   bit3_mask       ; sign of N0
  beq   rel_4_pos
  ora   #$f0
  dex
rel_4_pos:
  rts

rel_8:                  ; nibi = 2 -> 8 bits (N1..N0 in CL_LO)
  ldx   #$00
  lda   cl_lo
  bpl   rel_8_pos
  dex
rel_8_pos:
  rts

rel_12:                 ; nibi = 3 -> 12 bits (N2 in CL_HI 3..0, N1..N0 in CL_LO)
  ldy   cl_lo
  lda   cl_hi
  and   #$0f
  bit   bit3_mask
  beq   rel_12_pos
  ora   #$f0
rel_12_pos:
  tax
  tya
  rts

bit3_mask:
  db    $08

to4th:      ; JSR to4th ; the thread follows the JSR (rounded up to even)
  pla
  clc
  adc #2        ; ret addr = last byte of jsr -> +1 = thread, +1 more for rounding
  and #$fe
  tay
  pla
  adc #0
  sta pc_hi
  jmp getw      ; y even

  align 2
;======================================================================
; Forth image  $08F6-$2012 (5917 bytes): code $08F6-$16F1, glued dictionary $16F2-$2012
; COLD moves the dictionary to $76E1-$7FFF (grows DOWN from $8000); free memory starts at $16F2
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $9c,$16,$01,$bc,$01,$ac,$b8,$13,$7d,$ad,$b8,$13,$d1,$a6,$01,$7c
  db    $b8,$13,$d1,$aa,$7d,$7d,$b8,$13,$a1,$ad,$7d,$d7,$b8,$13,$ad,$76
  db    $b8,$13,$c1,$63,$b8,$13,$3d,$36,$b8,$13,$c1,$12,$b8,$13,$01,$80
  db    $01,$c0,$b8,$13,$01,$80,$c1,$63,$b8,$13,$c1,$f2,$b8,$13,$c1,$b2
  db    $b8,$13,$33,$bb,$01,$c0,$b8,$13,$73,$ab,$01,$c0,$b8,$13,$73,$a9
  db    $01,$c0,$b8,$13,$7b,$ad,$01,$ac,$c1,$bf,$ad,$bf,$91,$b2,$01,$fc
  db    $71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf,$01,$c0,$5e,$09,$01,$c0
  db    $01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a
  db    $c1,$d7,$7e,$09,$f3,$cf,$52,$09,$4e,$09,$f2,$16,$88,$09,$f3,$cf
  db    $52,$09,$4e,$09,$00,$80,$52,$09,$4e,$09,$00,$00,$52,$09,$4e,$09
  db    $00,$00,$52,$09,$4e,$09,$00,$00,$52,$09,$4e,$09,$00,$00,$52,$09
  db    $4e,$09,$00,$00,$52,$09,$4e,$09,$00,$00,$52,$09,$4e,$09,$00,$00
  db    $52,$09,$4e,$09,$00,$00,$56,$09,$50,$09,$00,$00,$52,$09,$4e,$09
  db    $00,$00,$52,$09,$4e,$09,$00,$00,$b8,$13,$73,$ad,$01,$c0,$7b,$ad
  db    $7d,$6d,$b8,$13,$c1,$22,$01,$60,$03,$40,$01,$60,$01,$c0,$b8,$13
  db    $ed,$63,$05,$40,$51,$66,$03,$00,$59,$66,$01,$c0,$01,$50,$f3,$0f
  db    $01,$50,$e8,$09,$ed,$0f,$f8,$08,$00,$80,$31,$36,$e8,$09,$e3,$0f
  db    $01,$6c,$01,$2c,$01,$3c,$01,$5c,$01,$1c,$01,$ec,$f5,$cf,$01,$c0
  db    $ed,$cf,$01,$c0,$eb,$cf,$01,$c0,$01,$80,$01,$80,$01,$c0,$f8,$08
  db    $00,$80,$d1,$5a,$01,$70,$f8,$08,$00,$80,$d1,$5a,$f5,$7c,$01,$c0
  db    $71,$ad,$eb,$0f,$01,$60,$fc,$09,$03,$40,$e1,$63,$01,$c0,$72,$09
  db    $24,$0a,$05,$40,$01,$20,$03,$00,$73,$ad,$01,$c0,$72,$09,$24,$0a
  db    $05,$40,$73,$ad,$03,$00,$01,$20,$01,$c0,$b8,$13,$2d,$61,$51,$66
  db    $d1,$1a,$c1,$72,$a1,$6a,$21,$b7,$7b,$12,$2d,$97,$fd,$ac,$01,$fc
  db    $ef,$cf,$ff,$ac,$f1,$7c,$01,$c0,$5c,$09,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$52,$09,$50,$09
  db    $dc,$16,$ac,$09,$7c,$09,$b2,$09,$86,$09,$01,$c0,$ff,$cf,$71,$ad
  db    $0f,$40,$d1,$7a,$01,$70,$d4,$0d,$03,$40,$08,$0b,$04,$0b,$8c,$16
  db    $2f,$71,$d9,$cf,$3b,$36,$01,$c0,$e8,$09,$12,$0b,$01,$3f,$01,$c0
  db    $01,$60,$03,$40,$01,$c0,$c1,$b2,$ad,$bd,$f3,$cf,$01,$2c,$01,$60
  db    $01,$bb,$d1,$a6,$01,$70,$66,$09,$01,$a0,$66,$09,$f5,$7c,$01,$c0
  db    $3f,$c0,$01,$c0,$9a,$09,$a0,$09,$66,$09,$a0,$09,$e7,$cf,$9e,$09
  db    $72,$09,$c8,$09,$c2,$09,$01,$c0,$3e,$0b,$2e,$0b,$7a,$0b,$01,$60
  db    $ff,$ac,$01,$fc,$56,$0b,$0d,$c0,$01,$a0,$5a,$0b,$01,$70,$44,$0a
  db    $7e,$0a,$a7,$6a,$fd,$cf,$01,$d7,$ed,$cf,$01,$70,$40,$0b,$71,$ad
  db    $bf,$c0,$71,$ad,$7d,$a9,$c4,$09,$ca,$09,$01,$c0,$ff,$ac,$c9,$12
  db    $01,$fc,$ef,$cf,$01,$da,$f3,$cf,$f1,$7c,$01,$c0,$a8,$0b,$40,$0b
  db    $fa,$14,$f1,$cf,$51,$66,$1f,$c0,$03,$c0,$01,$c0,$b8,$0b,$01,$2c
  db    $f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$61,$a6,$01,$57,$f3,$0f,$72,$09
  db    $01,$50,$fc,$09,$61,$aa,$01,$d7,$fc,$09,$01,$a0,$3a,$0a,$71,$ad
  db    $3a,$0a,$7b,$ad,$51,$66,$01,$70,$c6,$0b,$01,$70,$07,$40,$77,$ad
  db    $a1,$3e,$01,$d7,$01,$70,$03,$40,$e1,$63,$01,$c0,$d4,$0b,$73,$ad
  db    $01,$c0,$d4,$0b,$01,$2c,$01,$ad,$07,$00,$db,$d6,$fa,$08,$01,$70
  db    $f9,$8f,$c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$72,$09,$01,$50,$07,$40
  db    $a7,$aa,$01,$65,$05,$00,$a1,$22,$db,$cf,$01,$c0,$a1,$6e,$01,$d7
  db    $76,$0b,$01,$c0,$21,$61,$e9,$cf,$01,$c0,$21,$61,$ed,$cf,$01,$c0
  db    $f8,$08,$00,$f0,$9c,$04,$01,$2c,$52,$09,$50,$09,$46,$0c,$51,$66
  db    $f8,$08,$04,$f0,$9c,$04,$01,$60,$dd,$cd,$31,$36,$f1,$4f,$fd,$c1
  db    $3d,$36,$52,$09,$50,$09,$54,$0c,$13,$c0,$50,$0c,$01,$c0,$3f,$c0
  db    $50,$0c,$01,$c0,$01,$60,$0f,$40,$d1,$a6,$01,$70,$76,$0b,$50,$0c
  db    $7f,$ad,$79,$ad,$ef,$0f,$c1,$22,$01,$76,$76,$0b,$7f,$ad,$71,$ad
  db    $72,$09,$7a,$0c,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$36,$0a
  db    $05,$40,$0d,$c0,$01,$12,$5f,$c0,$c1,$12,$fa,$14,$ce,$0b,$7b,$ad
  db    $01,$60,$05,$40,$b0,$0c,$03,$00,$01,$20,$01,$70,$a2,$0c,$50,$0c
  db    $01,$c0,$b0,$0c,$a9,$0f,$01,$60,$fc,$09,$07,$40,$59,$c0,$50,$0c
  db    $e1,$63,$b0,$0c,$99,$0f,$01,$60,$9e,$09,$01,$12,$98,$09,$01,$c0
  db    $61,$a6,$01,$50,$a4,$09,$54,$0c,$19,$6c,$f2,$09,$d1,$a6,$13,$7c
  db    $f2,$09,$6c,$09,$e8,$09,$4d,$40,$0f,$6c,$f2,$09,$d1,$a6,$01,$70
  db    $fd,$c0,$f2,$09,$6c,$09,$1b,$40,$01,$20,$a6,$09,$13,$40,$a6,$09
  db    $01,$80,$a4,$09,$0f,$c0,$46,$0c,$3f,$c0,$46,$0c,$0f,$c0,$46,$0c
  db    $21,$00,$a6,$09,$a1,$76,$24,$0a,$17,$40,$01,$60,$46,$0c,$d1,$a6
  db    $01,$70,$a6,$09,$01,$12,$72,$0a,$a6,$09,$01,$e0,$a4,$09,$03,$00
  db    $01,$20,$a3,$0f,$01,$2f,$a6,$09,$25,$0f,$52,$09,$50,$09,$e6,$0c
  db    $a0,$09,$01,$c0,$9a,$09,$a0,$09,$66,$09,$76,$0b,$01,$c0,$a0,$09
  db    $07,$40,$a0,$09,$01,$80,$9e,$09,$01,$c0,$ff,$ac,$f9,$ec,$01,$fc
  db    $ff,$ac,$01,$80,$f9,$cf,$01,$fc,$01,$60,$76,$0b,$0d,$c0,$31,$36
  db    $eb,$12,$2d,$b7,$01,$60,$76,$0b,$0d,$6c,$3b,$36,$01,$d7,$64,$0a
  db    $64,$0a,$64,$0a,$e1,$12,$c1,$12,$bc,$09,$88,$09,$51,$66,$f7,$cf
  db    $0b,$40,$b6,$09,$ef,$cf,$73,$ab,$df,$cf,$05,$00,$61,$26,$01,$50
  db    $01,$c0,$bc,$09,$88,$09,$dd,$cd,$f7,$cf,$e1,$6c,$f2,$09,$05,$40
  db    $73,$ad,$01,$c0,$71,$ad,$b6,$09,$ef,$cf,$73,$ab,$7d,$ad,$f8,$08
  db    $be,$09,$e1,$cf,$a1,$12,$21,$b7,$f8,$08,$ba,$0d,$0f,$0c,$52,$09
  db    $4e,$09,$00,$00,$7e,$09,$e6,$0d,$c1,$12,$7e,$09,$01,$12,$7c,$09
  db    $01,$c0,$7e,$09,$73,$a9,$e1,$cf,$f1,$0f,$7e,$09,$72,$0a,$df,$cf
  db    $e9,$0f,$d9,$ec,$3d,$36,$51,$66,$8c,$09,$ea,$0d,$df,$cf,$31,$36
  db    $05,$40,$d3,$c1,$00,$0e,$01,$c0,$7e,$09,$8c,$09,$df,$cf,$f8,$0d
  db    $e3,$cf,$92,$09,$01,$c0,$e3,$6c,$f2,$09,$09,$40,$01,$20,$f8,$08
  db    $00,$10,$01,$c0,$e1,$6c,$f2,$09,$07,$40,$01,$20,$ff,$c1,$01,$c0
  db    $df,$cf,$f2,$09,$05,$40,$1f,$c0,$03,$00,$df,$cf,$01,$c0,$8e,$09
  db    $e8,$09,$03,$40,$1e,$0e,$94,$09,$e8,$09,$0b,$40,$df,$6c,$31,$36
  db    $05,$40,$0c,$0e,$1e,$0e,$01,$60,$94,$09,$2c,$0e,$c2,$0b,$8e,$09
  db    $73,$ab,$6c,$09,$8e,$09,$73,$a9,$94,$09,$01,$80,$92,$09,$e5,$6c
  db    $f2,$09,$d1,$a6,$0f,$7c,$f2,$09,$6c,$09,$94,$09,$fc,$09,$6c,$09
  db    $71,$ad,$17,$c0,$f2,$09,$6c,$09,$03,$40,$0c,$0e,$01,$c0,$0c,$0e
  db    $0a,$14,$4f,$0f,$0b,$c0,$54,$0e,$0b,$c0,$54,$0e,$09,$c0,$9f,$0f
  db    $01,$60,$e8,$09,$07,$40,$01,$20,$aa,$0e,$01,$c0,$01,$6e,$e8,$09
  db    $19,$40,$8e,$09,$e8,$09,$94,$09,$e3,$cf,$f2,$09,$6c,$09,$0b,$40
  db    $01,$20,$aa,$0e,$0f,$c0,$54,$0e,$01,$c0,$f8,$08,$f8,$08,$a4,$0e
  db    $11,$0f,$8e,$09,$e8,$09,$03,$40,$1e,$0e,$11,$6c,$24,$0a,$05,$40
  db    $e1,$cf,$03,$00,$df,$cf,$94,$09,$71,$ad,$24,$0a,$05,$40,$0c,$0e
  db    $1e,$0e,$19,$6c,$24,$0a,$07,$40,$19,$c0,$66,$09,$05,$00,$17,$c0
  db    $66,$09,$94,$09,$2c,$0e,$01,$6a,$64,$0a,$01,$80,$37,$36,$71,$12
  db    $17,$c0,$c2,$0b,$6c,$09,$8e,$09,$73,$ab,$6c,$09,$8e,$09,$73,$a9
  db    $d5,$0e,$01,$a0,$64,$0a,$01,$70,$2c,$0e,$64,$0a,$72,$09,$64,$0a
  db    $f5,$cf,$05,$40,$01,$20,$03,$00,$66,$09,$01,$60,$fc,$09,$05,$40
  db    $19,$c0,$03,$00,$17,$c0,$01,$12,$e8,$0e,$01,$c0,$01,$a6,$17,$c0
  db    $f2,$09,$13,$40,$01,$26,$09,$40,$01,$67,$38,$0f,$df,$cf,$05,$00
  db    $01,$72,$e1,$cf,$01,$c0,$61,$72,$07,$40,$54,$0e,$51,$66,$03,$00
  db    $df,$2c,$01,$c0,$73,$ad,$df,$6c,$f2,$09,$05,$40,$61,$26,$01,$50
  db    $01,$c0,$01,$80,$f8,$08,$00,$10,$ce,$0b,$e3,$cf,$62,$0f,$dc,$09
  db    $05,$40,$8a,$0f,$01,$c0,$ff,$c1,$ce,$0b,$e1,$cf,$62,$0f,$dc,$09
  db    $05,$40,$8a,$0f,$01,$c0,$1f,$c0,$ce,$0b,$df,$cf,$62,$0f,$dc,$09
  db    $05,$40,$8a,$0f,$01,$c0,$17,$6c,$f2,$09,$05,$40,$e1,$2c,$01,$c0
  db    $01,$60,$05,$40,$54,$0e,$03,$00,$01,$20,$5d,$66,$b1,$6a,$01,$72
  db    $98,$0f,$71,$ad,$e1,$cf,$a1,$12,$01,$d7,$e1,$cf,$f2,$09,$ed,$4f
  db    $01,$2c,$01,$60,$f8,$08,$00,$08,$01,$12,$f8,$08,$00,$10,$f5,$cf
  db    $27,$0b,$f8,$08,$fe,$0f,$3f,$36,$d1,$a6,$b1,$7a,$01,$72,$f8,$08
  db    $00,$f0,$31,$36,$61,$12,$df,$cf,$f2,$09,$07,$40,$01,$20,$f8,$08
  db    $01,$62,$7b,$ad,$2d,$97,$0c,$0e,$b1,$6a,$01,$72,$df,$cf,$31,$36
  db    $13,$40,$7e,$09,$d1,$a6,$01,$70,$66,$09,$e1,$cf,$66,$09,$f8,$0f
  db    $08,$10,$01,$c0,$ea,$0d,$7b,$ad,$2d,$97,$0c,$0e,$71,$ad,$7e,$09
  db    $e1,$cf,$01,$12,$66,$09,$f8,$0f,$f8,$08,$fe,$0f,$31,$36,$6c,$09
  db    $df,$cf,$6c,$09,$8d,$0d,$0c,$0e,$7e,$09,$f8,$08,$01,$40,$83,$0d
  db    $1b,$c0,$54,$0e,$0c,$0e,$7e,$09,$f8,$08,$01,$80,$75,$0d,$0c,$0e
  db    $7e,$09,$51,$66,$6d,$0d,$0c,$0e,$7e,$09,$df,$cf,$f8,$0d,$71,$ad
  db    $2c,$10,$01,$c0,$0c,$0e,$7e,$09,$01,$c0,$0c,$0e,$7e,$09,$df,$cf
  db    $f8,$0d,$7e,$09,$7d,$ad,$f8,$08,$00,$40,$9f,$0f,$2c,$10,$f8,$08
  db    $00,$80,$97,$0f,$51,$66,$93,$0f,$5d,$66,$f8,$08,$00,$09,$e1,$cf
  db    $01,$12,$e2,$0f,$09,$c0,$54,$0e,$0c,$0e,$f8,$08,$03,$40,$f8,$0d
  db    $7e,$09,$df,$cf,$f8,$0d,$e1,$cf,$75,$0d,$ab,$0f,$e1,$cf,$54,$0e
  db    $dc,$09,$05,$40,$2c,$10,$f9,$0f,$01,$c0,$0c,$0e,$7e,$09,$f8,$08
  db    $01,$40,$f8,$0d,$7d,$ad,$51,$66,$50,$10,$2c,$10,$01,$c0,$f8,$08
  db    $48,$09,$e1,$cf,$01,$12,$e2,$0f,$0c,$0e,$7e,$09,$01,$c0,$f8,$08
  db    $1a,$0c,$a4,$0e,$f8,$08,$00,$40,$31,$0f,$01,$a0,$7e,$09,$51,$66
  db    $00,$0e,$56,$0d,$0b,$40,$5a,$0d,$a1,$76,$f2,$09,$e8,$09,$03,$00
  db    $51,$66,$09,$40,$5a,$0d,$00,$0e,$64,$0d,$e7,$0f,$64,$0d,$7e,$09
  db    $d1,$a6,$01,$70,$66,$09,$01,$80,$71,$ad,$72,$0a,$10,$0e,$c1,$72
  db    $f8,$08,$8e,$0c,$a4,$0e,$43,$c0,$20,$11,$01,$c0,$56,$0d,$0b,$40
  db    $5a,$0d,$51,$c0,$f2,$09,$e8,$09,$03,$00,$51,$66,$05,$40,$64,$0d
  db    $eb,$0f,$eb,$0b,$f8,$08,$62,$11,$fa,$08,$01,$c0,$51,$66,$9e,$09
  db    $01,$c0,$f8,$08,$82,$11,$fa,$08,$01,$c0,$17,$c0,$c1,$0c,$88,$09
  db    $7e,$0d,$0b,$0d,$b6,$0e,$01,$c0,$0c,$0e,$10,$0e,$ea,$0d,$6e,$0b
  db    $01,$20,$3e,$0b,$c2,$11,$bc,$11,$7e,$0a,$74,$0b,$01,$e0,$82,$09
  db    $71,$ad,$eb,$cf,$01,$c0,$82,$09,$05,$ac,$01,$7c,$1f,$c0,$88,$09
  db    $a2,$0b,$01,$c0,$b1,$7a,$c1,$72,$0c,$0e,$7e,$09,$aa,$09,$88,$09
  db    $b0,$09,$01,$c0,$ce,$11,$9e,$11,$d9,$0b,$6e,$0b,$d1,$2a,$01,$70
  db    $88,$09,$01,$80,$01,$60,$86,$09,$72,$0a,$a8,$11,$0f,$c0,$88,$09
  db    $a2,$0b,$01,$c0,$ce,$11,$10,$0e,$ea,$0d,$e0,$11,$b5,$0b,$b8,$09
  db    $01,$60,$76,$0b,$0d,$c0,$31,$36,$01,$12,$e3,$cf,$01,$12,$76,$0b
  db    $01,$c0,$ce,$11,$10,$0e,$ea,$0d,$99,$0b,$df,$cf,$d7,$0f,$e1,$cf
  db    $d3,$0f,$17,$c0,$54,$0e,$71,$0b,$ce,$11,$9e,$11,$f8,$08,$5c,$09
  db    $6d,$0c,$01,$70,$88,$09,$7e,$0d,$e6,$0d,$66,$09,$73,$a9,$01,$c0
  db    $f8,$08,$38,$12,$59,$0c,$6e,$0b,$a0,$0d,$dd,$08,$4c,$12,$b6,$0e
  db    $01,$c0,$2d,$61,$21,$61,$21,$61,$2d,$71,$73,$ab,$01,$ac,$5e,$12
  db    $01,$02,$03,$04,$05,$06,$07,$08,$09,$0a,$00,$00,$00,$00,$00,$00
  db    $00,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19
  db    $1a,$1b,$1c,$1d,$1e,$1f,$20,$21,$22,$23,$24,$00,$00,$00,$00,$00
  db    $00,$25,$26,$27,$28,$29,$2a,$2b,$2c,$2d,$2e,$2f,$30,$31,$32,$33
  db    $34,$35,$36,$37,$38,$39,$3a,$3b,$3c,$3d,$3e,$ea,$01,$60,$7f,$c1
  db    $f5,$cf,$19,$40,$44,$0b,$30,$00,$7b,$00,$0d,$40,$5f,$c0,$66,$09
  db    $64,$12,$76,$0b,$01,$80,$01,$c0,$db,$2c,$01,$c0,$03,$c1,$66,$09
  db    $01,$c0,$f1,$ff,$f1,$7e,$01,$fc,$fa,$14,$dd,$cd,$31,$36,$07,$40
  db    $71,$ad,$b2,$0b,$c1,$12,$01,$60,$b2,$12,$01,$60,$fa,$14,$f5,$cf
  db    $07,$40,$73,$ad,$e6,$12,$01,$c0,$01,$26,$45,$c0,$f2,$09,$07,$40
  db    $01,$20,$ee,$14,$5d,$66,$47,$c0,$f2,$09,$07,$40,$01,$20,$06,$15
  db    $5d,$66,$d8,$12,$01,$c0,$0e,$0c,$76,$0a,$bd,$0f,$01,$60,$e8,$09
  db    $03,$40,$01,$ec,$71,$ad,$f1,$cf,$5b,$66,$01,$d7,$1c,$13,$01,$60
  db    $03,$40,$5d,$66,$ef,$cf,$01,$80,$76,$0b,$45,$6c,$f2,$09,$71,$ad
  db    $47,$c0,$f2,$09,$6c,$09,$ed,$63,$a8,$0b,$0e,$15,$01,$60,$1b,$40
  db    $d1,$a6,$01,$70,$76,$0b,$59,$c0,$f2,$09,$0f,$40,$01,$80,$7f,$ad
  db    $71,$ad,$22,$13,$77,$ad,$a1,$3e,$c1,$d7,$22,$13,$01,$c0,$9c,$0b
  db    $4e,$13,$30,$0b,$01,$c0,$9c,$0b,$4e,$13,$30,$0b,$b6,$0e,$01,$c0
  db    $5c,$12,$74,$13,$fa,$08,$7c,$13,$a4,$0e,$01,$70,$9e,$09,$01,$70
  db    $98,$09,$01,$c0,$9a,$09,$01,$a0,$a0,$09,$01,$a0,$f8,$08,$90,$13
  db    $01,$a0,$dc,$0c,$72,$0b,$09,$40,$be,$09,$86,$13,$60,$12,$f5,$0f
  db    $01,$2c,$01,$70,$27,$0c,$01,$70,$32,$0c,$9a,$13,$01,$c0,$ce,$11
  db    $9e,$11,$f8,$08,$b8,$13,$a4,$0e,$e9,$09,$9e,$11,$f8,$08,$bc,$13
  db    $a4,$0e,$75,$c0,$20,$11,$01,$c0,$bc,$13,$0a,$43,$41,$4c,$4c,$20
  db    $54,$48,$45,$4e,$20,$ea,$04,$12,$1f,$6c,$24,$0a,$05,$40,$54,$0e
  db    $01,$c0,$1f,$c0,$66,$09,$e8,$0e,$01,$c0,$f8,$08,$ec,$13,$db,$0d
  db    $01,$c0,$52,$09,$50,$09,$06,$14,$73,$a9,$01,$c0,$5c,$09,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $88,$09,$e1,$cf,$f7,$cf,$01,$c0,$71,$ad,$88,$09,$05,$c1,$f7,$cf
  db    $73,$ad,$01,$c0,$5b,$66,$01,$d7,$dd,$cb,$f7,$cf,$e8,$09,$05,$40
  db    $ef,$cf,$f5,$0f,$ef,$cf,$7d,$ad,$4c,$12,$97,$09,$2e,$12,$01,$60
  db    $f8,$0d,$17,$00,$01,$60,$0f,$40,$72,$09,$3e,$14,$01,$60,$e8,$09
  db    $03,$40,$08,$0b,$2e,$0b,$71,$ad,$f8,$0d,$e9,$8f,$01,$20,$5e,$14
  db    $38,$12,$10,$0e,$01,$b0,$05,$00,$01,$b0,$f8,$0d,$fb,$8f,$01,$20
  db    $ea,$0d,$1e,$0a,$a4,$11,$2d,$bd,$88,$14,$01,$00,$4e,$09,$f8,$0d
  db    $88,$14,$01,$00,$5c,$09,$f8,$0d,$88,$14,$01,$00,$50,$09,$f8,$0d
  db    $88,$14,$02,$00,$52,$09,$4e,$09,$f8,$0d,$88,$14,$02,$00,$52,$09
  db    $50,$09,$f8,$0d,$88,$14,$02,$00,$56,$09,$50,$09,$f8,$0d,$88,$14
  db    $03,$00,$5a,$09,$52,$09,$4e,$09,$f8,$0d,$88,$14,$03,$00,$5a,$09
  db    $52,$09,$50,$09,$f8,$0d,$01,$bf,$01,$80,$01,$80,$fd,$c1,$3f,$36
  db    $01,$e0,$52,$09,$4e,$09,$0a,$00,$88,$14,$01,$00,$ec,$14,$f8,$0d
  db    $ec,$14,$10,$00,$ec,$14,$0a,$00,$fa,$14,$01,$da,$f3,$cf,$01,$70
  db    $f8,$14,$01,$c0,$51,$66,$a1,$ad,$71,$d7,$dc,$09,$0d,$40,$01,$a0
  db    $d4,$09,$72,$0a,$79,$6e,$ed,$cf,$01,$2c,$c1,$22,$7e,$09,$d1,$a6
  db    $01,$70,$1a,$15,$b5,$08,$7e,$09,$e1,$cf,$66,$09,$fa,$08,$7e,$09
  db    $66,$09,$e9,$0f,$6e,$0b,$a0,$0d,$2e,$0b,$77,$ad,$01,$12,$66,$09
  db    $01,$c0,$df,$cf,$4a,$15,$dc,$09,$03,$40,$fa,$08,$01,$c0,$e1,$cf
  db    $4a,$15,$dc,$09,$03,$40,$fa,$08,$01,$c0,$df,$cf,$4a,$15,$dc,$09
  db    $03,$40,$a4,$0e,$01,$c0,$e1,$cf,$4a,$15,$dc,$09,$03,$40,$a4,$0e
  db    $01,$c0,$4c,$12,$e1,$cf,$a1,$12,$2d,$97,$4c,$12,$e1,$cf,$01,$12
  db    $b6,$0e,$f8,$08,$0e,$14,$07,$09,$f8,$08,$08,$f0,$9c,$04,$e8,$09
  db    $01,$c0,$f8,$08,$0c,$f0,$9c,$04,$01,$c0,$f8,$08,$14,$f0,$9c,$04
  db    $e8,$09,$01,$c0,$12,$14,$e1,$cf,$a1,$12,$21,$97,$12,$14,$73,$a9
  db    $12,$14,$f8,$08,$18,$f0,$9c,$04,$01,$2c,$56,$0b,$9f,$c0,$7e,$0b
  db    $b0,$15,$e8,$09,$12,$0b,$07,$6e,$6f,$20,$66,$69,$6c,$65,$ba,$15
  db    $51,$66,$b0,$15,$01,$2c,$56,$0b,$9f,$c0,$7e,$0b,$9e,$15,$e8,$09
  db    $12,$0b,$07,$6e,$6f,$20,$66,$69,$6c,$65,$7e,$09,$f8,$08,$10,$f0
  db    $9c,$04,$01,$20,$7e,$09,$e1,$cf,$01,$12,$7e,$09,$73,$ab,$9f,$0b
  db    $56,$0b,$9f,$c0,$7e,$0b,$9e,$15,$e8,$09,$12,$0b,$07,$6e,$6f,$20
  db    $66,$69,$6c,$65,$ff,$c3,$ff,$c1,$a8,$15,$01,$6e,$05,$40,$9a,$13
  db    $f3,$0f,$67,$22,$01,$50,$9e,$09,$01,$c0,$88,$09,$01,$60,$76,$0b
  db    $15,$40,$01,$66,$76,$0b,$0d,$c0,$3b,$36,$eb,$d7,$01,$d7,$7a,$0c
  db    $74,$0c,$8a,$0d,$e7,$0f,$01,$20,$6e,$0c,$01,$c0,$8e,$0c,$03,$20
  db    $4f,$6b,$6e,$0c,$8e,$0c,$04,$56,$4d,$3e,$20,$ea,$01,$c0,$52,$09
  db    $50,$09,$62,$16,$0c,$0e,$0a,$15,$9e,$0d,$51,$66,$9e,$15,$01,$2c
  db    $52,$09,$50,$09,$7a,$16,$88,$16,$ff,$c3,$ff,$c1,$52,$0d,$9a,$13
  db    $76,$16,$f5,$0f,$01,$c0,$9e,$0d,$7e,$09,$e1,$cf,$01,$12,$7e,$09
  db    $73,$ab,$b4,$11,$8e,$0c,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20
  db    $6f,$6e,$20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c
  db    $65,$20,$6f,$70,$73,$29,$6e,$0c,$bd,$0f,$0c,$0e,$f8,$08,$25,$6e
  db    $f8,$0d,$9e,$0d,$01,$c0,$74,$0c,$9c,$0b,$7a,$0c,$74,$0c,$7a,$0c
  db    $6e,$0c,$8e,$0c,$04,$56,$4d,$3e,$20,$ea,$01,$c0,$1f,$09,$16,$28
  db    $45,$52,$52,$56,$29,$dc,$16,$14,$42,$49,$4f,$53,$9c,$04,$16,$43
  db    $4f,$44,$45,$3e,$60,$d0,$16,$14,$43,$4f,$4c,$44,$9c,$16,$15,$46
  db    $4f,$52,$54,$48,$8c,$16,$15,$56,$49,$4e,$49,$54,$88,$16,$16,$28
  db    $49,$4e,$49,$54,$29,$7a,$16,$13,$56,$4f,$4b,$76,$16,$12,$4f,$4b
  db    $62,$16,$15,$57,$4f,$52,$44,$53,$40,$16,$17,$49,$4e,$43,$4c,$55
  db    $44,$45,$1c,$16,$14,$4c,$4f,$41,$44,$16,$16,$15,$49,$4e,$43,$4c
  db    $56,$f2,$15,$15,$4c,$4f,$41,$44,$56,$ec,$15,$14,$53,$41,$56,$45
  db    $d0,$15,$16,$46,$57,$52,$49,$54,$45,$ba,$15,$17,$46,$43,$52,$45
  db    $41,$54,$45,$b0,$15,$17,$46,$41,$43,$43,$45,$50,$54,$a8,$15,$15
  db    $46,$4f,$50,$45,$4e,$9e,$15,$13,$49,$53,$60,$90,$15,$12,$49,$53
  db    $88,$15,$13,$41,$54,$60,$7c,$15,$13,$54,$4f,$60,$70,$15,$12,$41
  db    $54,$64,$15,$12,$54,$4f,$58,$15,$12,$4d,$54,$4a,$15,$14,$41,$52
  db    $59,$2c,$3c,$15,$15,$43,$4c,$41,$52,$59,$32,$15,$14,$46,$49,$4c
  db    $4c,$1c,$15,$15,$45,$52,$41,$53,$45,$1a,$15,$16,$28,$42,$41,$53
  db    $45,$29,$0e,$15,$17,$44,$45,$43,$49,$4d,$41,$4c,$0a,$15,$13,$48
  db    $45,$58,$06,$15,$15,$42,$41,$53,$45,$44,$fe,$14,$14,$42,$41,$53
  db    $45,$fa,$14,$15,$42,$41,$53,$45,$21,$ee,$14,$15,$56,$51,$55,$41
  db    $4e,$e0,$14,$14,$51,$55,$41,$4e,$d4,$14,$15,$50,$4f,$49,$4e,$54
  db    $ca,$14,$16,$56,$45,$43,$54,$4f,$52,$c0,$14,$15,$56,$41,$4c,$55
  db    $45,$b6,$14,$15,$44,$45,$46,$45,$52,$ae,$14,$13,$56,$41,$52,$a6
  db    $14,$15,$43,$4f,$4e,$53,$54,$9e,$14,$17,$43,$52,$45,$41,$54,$4f
  db    $52,$62,$14,$12,$2c,$27,$5e,$14,$14,$3e,$45,$4e,$44,$4a,$14,$14
  db    $4d,$54,$44,$3f,$3e,$14,$13,$3f,$58,$54,$36,$14,$16,$54,$41,$52
  db    $47,$45,$54,$12,$14,$13,$58,$4c,$54,$0a,$14,$14,$4e,$4f,$4f,$50
  db    $06,$14,$1b,$2d,$2f,$60,$ec,$13,$1f,$1c,$21,$52,$2d,$60,$ec,$13
  db    $1e,$1b,$2b,$2a,$60,$ec,$13,$1d,$1d,$43,$40,$52,$2b,$60,$ec,$13
  db    $1c,$1d,$43,$21,$52,$2b,$60,$ec,$13,$1b,$1a,$4b,$60,$ec,$13,$1a
  db    $1d,$43,$21,$52,$2d,$60,$ec,$13,$19,$1f,$28,$46,$49,$4e,$44,$29
  db    $60,$ec,$13,$18,$1b,$55,$3c,$60,$ec,$13,$17,$1b,$45,$58,$60,$ec
  db    $13,$16,$1b,$41,$21,$60,$ec,$13,$15,$1b,$41,$40,$60,$ec,$13,$14
  db    $1e,$43,$4d,$4f,$56,$45,$60,$ec,$13,$13,$1f,$43,$4d,$4f,$56,$45
  db    $3e,$60,$ec,$13,$12,$1e,$28,$4d,$45,$4d,$3d,$60,$ec,$13,$11,$1f
  db    $28,$50,$41,$52,$53,$29,$60,$ec,$13,$10,$1e,$52,$44,$52,$4f,$50
  db    $60,$ec,$13,$0f,$1b,$31,$2b,$60,$ec,$13,$0e,$1b,$58,$52,$60,$ec
  db    $13,$0d,$1b,$28,$58,$60,$ec,$13,$0c,$1c,$40,$52,$2b,$60,$ec,$13
  db    $0b,$1b,$3e,$52,$60,$ec,$13,$0a,$1c,$21,$52,$2b,$60,$ec,$13,$09
  db    $1d,$28,$49,$46,$2d,$60,$ec,$13,$08,$1b,$52,$3e,$60,$ec,$13,$07
  db    $1c,$44,$55,$50,$60,$ec,$13,$06,$1c,$58,$4f,$52,$60,$ec,$13,$05
  db    $1c,$28,$49,$46,$60,$ec,$13,$04,$1d,$4e,$41,$4e,$44,$60,$ec,$13
  db    $03,$1d,$44,$52,$4f,$50,$60,$ec,$13,$02,$1c,$2b,$32,$2f,$60,$ec
  db    $13,$01,$1b,$28,$3e,$60,$ec,$13,$00,$16,$4f,$50,$43,$4f,$44,$45
  db    $00,$14,$13,$28,$4f,$50,$ec,$13,$16,$54,$57,$49,$43,$45,$60,$de
  db    $13,$12,$4d,$3a,$d0,$13,$12,$4e,$3a,$c4,$13,$15,$44,$4f,$54,$58
  db    $54,$bc,$13,$15,$44,$4f,$4e,$49,$42,$b8,$13,$16,$28,$45,$56,$41
  db    $4c,$29,$aa,$13,$14,$45,$56,$41,$4c,$9a,$13,$16,$4e,$55,$4d,$42
  db    $45,$52,$4e,$13,$14,$3e,$44,$49,$47,$b2,$12,$15,$40,$45,$58,$45
  db    $43,$60,$12,$15,$28,$42,$41,$52,$59,$5e,$12,$15,$28,$57,$41,$52
  db    $59,$5c,$12,$15,$28,$4c,$41,$52,$59,$5a,$12,$15,$43,$45,$4c,$4c
  db    $53,$58,$12,$14,$5b,$27,$5d,$60,$52,$12,$11,$27,$4c,$12,$16,$44
  db    $4f,$45,$53,$3e,$60,$46,$12,$17,$28,$44,$4f,$45,$53,$3e,$29,$38
  db    $12,$16,$43,$52,$45,$41,$54,$45,$2e,$12,$12,$3b,$60,$28,$12,$15
  db    $4d,$54,$44,$32,$3a,$24,$12,$15,$4d,$54,$44,$31,$3a,$20,$12,$14
  db    $4d,$54,$44,$3a,$da,$11,$14,$4d,$54,$44,$3e,$18,$12,$14,$4d,$54
  db    $44,$40,$04,$12,$14,$4d,$54,$44,$4e,$fa,$11,$12,$3d,$4d,$e0,$11
  db    $11,$3a,$da,$11,$15,$53,$41,$56,$45,$48,$ce,$11,$15,$44,$4f,$43
  db    $4f,$4e,$ca,$11,$12,$21,$2d,$be,$11,$15,$3e,$44,$49,$43,$54,$bc
  db    $11,$14,$3e,$4d,$45,$4d,$b6,$11,$13,$53,$3e,$54,$b4,$11,$14,$4c
  db    $22,$3e,$54,$b0,$11,$14,$28,$3d,$3a,$29,$a8,$11,$12,$3d,$3a,$a4
  db    $11,$12,$3d,$48,$9e,$11,$12,$3a,$60,$9e,$11,$17,$4c,$49,$54,$45
  db    $52,$41,$60,$9a,$11,$17,$52,$45,$43,$55,$52,$53,$60,$94,$11,$15
  db    $45,$58,$49,$54,$60,$90,$11,$12,$5c,$60,$88,$11,$11,$5c,$82,$11
  db    $12,$28,$60,$7a,$11,$11,$28,$62,$11,$13,$2e,$22,$60,$56,$11,$14
  db    $2c,$53,$54,$52,$20,$11,$15,$4c,$4f,$4f,$50,$60,$14,$11,$13,$44
  db    $4f,$60,$04,$11,$17,$52,$45,$50,$45,$41,$54,$60,$fc,$10,$16,$57
  db    $48,$49,$4c,$45,$60,$f0,$10,$16,$43,$41,$53,$45,$3b,$60,$e2,$10
  db    $16,$45,$4e,$44,$4f,$46,$60,$e0,$10,$13,$4f,$46,$60,$c0,$10,$15
  db    $43,$41,$53,$45,$60,$be,$10,$16,$41,$47,$41,$49,$4e,$60,$ba,$10
  db    $16,$4e,$45,$58,$54,$2d,$60,$b2,$10,$16,$55,$4e,$54,$49,$4c,$60
  db    $ac,$10,$15,$46,$4f,$52,$2d,$60,$a0,$10,$16,$42,$45,$47,$49,$4e
  db    $60,$9a,$10,$15,$45,$4c,$53,$45,$60,$8c,$10,$15,$43,$41,$4c,$4c
  db    $60,$84,$10,$14,$2d,$49,$46,$60,$76,$10,$13,$49,$46,$60,$6c,$10
  db    $13,$3c,$42,$52,$50,$10,$15,$53,$57,$41,$50,$21,$4c,$10,$15,$54
  db    $48,$45,$4e,$60,$2c,$10,$14,$3f,$46,$41,$52,$f8,$0f,$17,$49,$4e
  db    $4c,$49,$4e,$45,$2c,$e2,$0f,$14,$45,$53,$43,$2c,$e8,$0e,$14,$4c
  db    $49,$54,$2c,$b6,$0e,$15,$43,$41,$4c,$4c,$2c,$a4,$0e,$13,$4f,$50
  db    $2c,$54,$0e,$15,$41,$4c,$49,$47,$4e,$10,$0e,$15,$43,$4c,$4f,$53
  db    $45,$0c,$0e,$17,$41,$4c,$49,$47,$4e,$45,$44,$08,$0e,$12,$43,$2c
  db    $00,$0e,$11,$2c,$f8,$0d,$15,$41,$4c,$4c,$4f,$54,$f0,$0d,$14,$48
  db    $45,$52,$45,$ea,$0d,$14,$48,$4f,$46,$53,$e6,$0d,$17,$43,$4f,$4d
  db    $50,$49,$4c,$49,$d4,$0d,$15,$46,$49,$4e,$44,$43,$ba,$0d,$12,$3e
  db    $2c,$b8,$0d,$14,$46,$49,$4e,$44,$a0,$0d,$13,$2c,$3c,$60,$9e,$0d
  db    $15,$4e,$45,$58,$54,$45,$8a,$0d,$13,$3e,$58,$54,$7e,$0d,$14,$44
  db    $45,$43,$42,$76,$0d,$14,$49,$4e,$43,$42,$70,$0d,$13,$2b,$49,$4e
  db    $64,$0d,$12,$43,$48,$5a,$0d,$14,$4d,$4f,$52,$45,$56,$0d,$16,$41
  db    $43,$43,$45,$50,$54,$52,$0d,$14,$41,$43,$43,$45,$e6,$0c,$14,$3e
  db    $54,$49,$42,$dc,$0c,$11,$2e,$cc,$0c,$12,$55,$2e,$c8,$0c,$14,$55
  db    $44,$4f,$54,$b0,$0c,$17,$44,$49,$47,$49,$54,$3e,$43,$a2,$0c,$14
  db    $28,$2e,$22,$29,$8e,$0c,$14,$54,$59,$50,$45,$7a,$0c,$15,$53,$50
  db    $41,$43,$45,$74,$0c,$12,$43,$52,$6e,$0c,$13,$4b,$45,$59,$6a,$0c
  db    $14,$42,$4b,$45,$59,$54,$0c,$14,$45,$4d,$49,$54,$50,$0c,$15,$42
  db    $45,$4d,$49,$54,$46,$0c,$15,$4d,$4f,$56,$45,$57,$40,$0c,$15,$4d
  db    $45,$4d,$43,$3d,$3c,$0c,$15,$4d,$45,$4d,$57,$3d,$3a,$0c,$15,$43
  db    $4f,$55,$4e,$54,$32,$0c,$16,$28,$4c,$4f,$4f,$50,$29,$1a,$0c,$16
  db    $54,$49,$4d,$45,$53,$7c,$0e,$0c,$15,$54,$49,$4d,$45,$53,$0c,$0c
  db    $13,$4d,$4f,$44,$08,$0c,$11,$2f,$02,$0c,$14,$2f,$4d,$4f,$44,$d4
  db    $0b,$15,$55,$2f,$4d,$4f,$44,$ce,$0b,$16,$55,$4d,$2f,$4d,$4f,$44
  db    $c6,$0b,$11,$2a,$c2,$0b,$13,$55,$4d,$2a,$b8,$0b,$12,$42,$2a,$b2
  db    $0b,$13,$28,$41,$29,$a8,$0b,$13,$2b,$43,$21,$a2,$0b,$14,$54,$4f
  db    $4b,$4e,$9c,$0b,$12,$21,$2b,$9a,$0b,$14,$53,$3e,$22,$21,$88,$0b
  db    $15,$50,$41,$52,$53,$3c,$7e,$0b,$14,$57,$4f,$52,$44,$7c,$0b,$12
  db    $43,$40,$76,$0b,$15,$44,$55,$50,$43,$40,$74,$0b,$15,$54,$4f,$4b
  db    $45,$4e,$72,$0b,$16,$54,$4f,$4b,$45,$4e,$3f,$6e,$0b,$15,$50,$41
  db    $52,$53,$45,$5a,$0b,$12,$42,$4c,$56,$0b,$16,$57,$49,$54,$48,$49
  db    $4e,$48,$0b,$16,$28,$3c,$3d,$2e,$3c,$3f,$46,$0b,$17,$28,$44,$3c
  db    $3d,$2e,$3c,$3f,$44,$0b,$15,$44,$52,$4f,$50,$7c,$40,$0b,$15,$52
  db    $48,$4f,$4f,$4b,$3e,$0b,$15,$3f,$53,$4b,$49,$50,$36,$0b,$16,$41
  db    $42,$4f,$52,$54,$3f,$30,$0b,$17,$41,$42,$4f,$52,$54,$3f,$5a,$2e
  db    $0b,$15,$45,$52,$52,$4f,$52,$1c,$0b,$13,$28,$52,$2e,$12,$0b,$14
  db    $55,$4e,$44,$4f,$08,$0b,$14,$45,$52,$52,$56,$04,$0b,$14,$54,$42
  db    $55,$46,$7e,$0a,$14,$43,$40,$41,$2b,$76,$0a,$12,$43,$21,$72,$0a
  db    $12,$2b,$21,$6a,$0a,$13,$55,$32,$2f,$64,$0a,$12,$32,$2a,$62,$0a
  db    $13,$32,$2a,$60,$60,$0a,$13,$4d,$41,$58,$52,$0a,$13,$4d,$49,$4e
  db    $44,$0a,$13,$41,$42,$53,$3a,$0a,$11,$3e,$36,$0a,$11,$3c,$24,$0a
  db    $11,$21,$44,$09,$11,$40,$3e,$09,$13,$4e,$45,$47,$2a,$09,$12,$31
  db    $2d,$20,$0a,$12,$32,$2d,$1e,$0a,$11,$2b,$20,$09,$13,$41,$4e,$44
  db    $1c,$09,$16,$49,$4e,$56,$45,$52,$54,$18,$09,$14,$2d,$52,$4f,$54
  db    $0e,$09,$13,$52,$4f,$54,$08,$09,$14,$4f,$56,$45,$52,$02,$09,$14
  db    $53,$57,$41,$50,$fe,$08,$16,$43,$4d,$4f,$56,$45,$3e,$1a,$0a,$15
  db    $43,$4d,$4f,$56,$45,$16,$0a,$12,$55,$3c,$12,$0a,$12,$31,$2b,$10
  db    $0a,$13,$2b,$32,$2f,$0e,$0a,$13,$58,$4f,$52,$0c,$0a,$14,$4e,$41
  db    $4e,$44,$0a,$0a,$14,$44,$52,$4f,$50,$08,$0a,$13,$44,$55,$50,$06
  db    $0a,$12,$30,$3c,$fc,$09,$12,$3c,$3e,$f6,$09,$11,$3d,$f2,$09,$12
  db    $30,$3d,$e8,$09,$16,$4e,$45,$47,$41,$54,$45,$e6,$09,$17,$4e,$45
  db    $47,$41,$54,$45,$60,$e4,$09,$14,$3f,$44,$55,$50,$dc,$09,$15,$32
  db    $44,$52,$4f,$50,$da,$09,$16,$32,$44,$52,$4f,$50,$60,$d8,$09,$14
  db    $54,$55,$43,$4b,$d4,$09,$13,$4e,$49,$50,$d0,$09,$14,$4e,$49,$50
  db    $60,$ce,$09,$14,$54,$4f,$4b,$4c,$ca,$09,$14,$54,$4f,$4b,$41,$c4
  db    $09,$15,$46,$4f,$55,$4e,$44,$be,$09,$12,$46,$45,$b8,$09,$17,$53
  db    $41,$56,$45,$4c,$41,$54,$b2,$09,$16,$53,$41,$56,$45,$44,$50,$ac
  db    $09,$14,$23,$54,$49,$42,$a6,$09,$14,$4c,$54,$49,$42,$a0,$09,$14
  db    $45,$54,$49,$42,$9a,$09,$14,$53,$4c,$4f,$54,$94,$09,$15,$43,$45
  db    $4c,$4c,$50,$8e,$09,$11,$54,$88,$09,$12,$58,$54,$82,$09,$11,$48
  db    $7e,$09,$12,$58,$48,$78,$09,$14,$32,$44,$55,$50,$72,$09,$12,$4f
  db    $52,$6c,$09,$11,$2d,$66,$09,$11,$49,$62,$09,$11,$4a,$5e,$09,$15
  db    $44,$4f,$56,$41,$52,$5c,$09,$1d,$41,$54,$41,$44,$52,$5a,$09,$02
  db    $1f,$53,$45,$54,$50,$4f,$49,$4e,$56,$09,$01,$1d,$54,$4f,$53,$45
  db    $54,$52,$09,$01,$16,$54,$4f,$47,$45,$54,$58,$50,$09,$15,$54,$4f
  db    $47,$45,$54,$4e,$09,$15,$28,$44,$4f,$29,$60,$48,$09,$12,$21,$60
  db    $42,$09,$12,$40,$60,$3c,$09,$17,$52,$32,$53,$4b,$49,$50,$60,$36
  db    $09,$16,$52,$53,$4b,$49,$50,$60,$32,$09,$17,$52,$32,$44,$52,$4f
  db    $50,$60,$2e,$09,$14,$4e,$45,$47,$60,$28,$09,$13,$31,$2d,$60,$22
  db    $09,$12,$2b,$60,$1e,$09,$14,$41,$4e,$44,$60,$1a,$09,$17,$49,$4e
  db    $56,$45,$52,$54,$60,$16,$09,$13,$52,$40,$60,$12,$09,$15,$2d,$52
  db    $4f,$54,$60,$0c,$09,$14,$52,$4f,$54,$60,$06,$09,$15,$4f,$56,$45
  db    $52,$60,$00,$09,$15,$53,$57,$41,$50,$60,$fc,$08,$17,$45,$58,$45
  db    $43,$55,$54,$45,$fa,$08,$13,$4c,$49,$54,$f8,$08,$00
