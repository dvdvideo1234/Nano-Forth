;======================================================================
; N65FORTH.src  --  nano-forth vm for 6502, new design (= prototype/nvm.py)
;
;   primary opcodes (nibble):
;     0 JMP  1 +2/  2 DROP  3 NAND  4 IF  5 XOR  6 DUP  7 POP
;     8 NEXT 9 !R+ 10 PUSH 11 @R+  12 RET/ESC  13 XR  14 1+  15 RDROP
;   extended commands (QRET with a field, table entries 16..31):
;     0 PARS 1 CMP 2 CMOVE> 3 CMOVE 4 A@ 5 A! 6 EX 7 U< 8 FIND 9 1-
;    10 K 11 C!R+ 12 C@R+ 13 +* 14 R2@ 15 -/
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
        dw    n_next             ;  8   QNXT   next (брояч = върхът на R)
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
        dw    x_dec1             ; 25  ( 9) 1-
        dw    x_k                ; 26  (10) K
        dw    x_crsp             ; 27  (11) C!R+
        dw    x_crlp             ; 28  (12) C@R+
        dw    x_pmul             ; 29  (13) (+*
        dw    x_r2               ; 30  (14) R2@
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
  beq   nib_s0    ; слот 0: празен ли е?
  bpl   nibdispatch
  bmi   next
nib_s0:
  lda   cl_lo
  and   #15
  beq   next      ; нибъл 0 в слот 0 = край на клетката
  jmp   nibdispatch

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

n_next:
  ; NEXT: брояч = върхът на R (16 бита): 1-, после преход при >= 0
  ldx   RSP_X
  lda   0,x
  bne   nx_lo
  dec   1,x
nx_lo:
  dec   0,x
  lda   1,x           ; новият старши байт
  bpl   n_jmp         ; >= 0 -> преход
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
  cpx   #2        ; полето е 0 -> следващата клетка (запълване)
  bcc   nj_k1
  beq   nj_k2
  lda   cl_hi
  and   #$0f
  ora   cl_lo
  beq   n_skip
  bne   nj_go
nj_k2:
  lda   cl_lo
  beq   n_skip
  bne   nj_go
nj_k1:
  lda   cl_lo
  and   #$0f
  beq   n_skip
nj_go:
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

x_dec1:                   ; 1-  ( x -- x-1 )
  pla                 ; top_lo
  tsx                 ; $0101,x = top_hi
  sec
  sbc   #$01
  pha
  bcs   xd_ok
  dec   $0101,x
xd_ok:
  jmp   next

x_r2:                     ; R2@  ( -- x )   the SECOND R-stack element
  ldx   RSP_X
  inx
  inx
  bmi   xr2_a
  ldx   #128
xr2_a:
  lda   1,x
  ldy   0,x
  jmp   nxphay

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
; Forth image  $0920-$2095 (6006 bytes): code $0920-$1757, glued dictionary $1758-$2095
; COLD moves the dictionary to $76C4-$7FFF (grows DOWN from $8000); free memory starts at $1758
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $02,$17,$01,$bc,$01,$ac,$18,$14,$7d,$ad,$18,$14,$d1,$a6,$01,$7c
  db    $18,$14,$d1,$aa,$7d,$7d,$18,$14,$a1,$ad,$7d,$d7,$18,$14,$ad,$76
  db    $18,$14,$c1,$63,$18,$14,$3d,$36,$18,$14,$c1,$12,$18,$14,$f9,$cf
  db    $01,$c0,$18,$14,$f9,$cf,$c1,$63,$18,$14,$c1,$f2,$18,$14,$c1,$b2
  db    $18,$14,$33,$bb,$01,$c0,$18,$14,$73,$ab,$01,$c0,$18,$14,$73,$a9
  db    $01,$c0,$18,$14,$61,$6a,$2b,$31,$01,$c0,$18,$14,$e1,$7d,$c1,$da
  db    $18,$14,$a7,$7d,$13,$d7,$d1,$da,$31,$76,$ef,$12,$01,$ac,$18,$14
  db    $05,$c0,$01,$c0,$c1,$bf,$ad,$bf,$91,$b2,$01,$fc,$71,$b2,$fd,$d9
  db    $b3,$b2,$01,$7c,$fb,$cf,$01,$c0,$fb,$cf,$01,$c0,$f9,$cf,$13,$63
  db    $01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a,$c1,$d7,$c4,$09
  db    $f3,$cf,$98,$09,$94,$09,$58,$17,$ce,$09,$f3,$cf,$98,$09,$94,$09
  db    $00,$80,$98,$09,$94,$09,$00,$00,$98,$09,$94,$09,$00,$00,$98,$09
  db    $94,$09,$00,$00,$98,$09,$94,$09,$00,$00,$98,$09,$94,$09,$00,$00
  db    $98,$09,$94,$09,$00,$00,$98,$09,$94,$09,$00,$00,$98,$09,$94,$09
  db    $00,$00,$9c,$09,$96,$09,$00,$00,$98,$09,$94,$09,$00,$00,$98,$09
  db    $94,$09,$00,$00,$18,$14,$73,$ad,$01,$c0,$7b,$ad,$7d,$6d,$18,$14
  db    $c1,$22,$01,$60,$03,$40,$01,$60,$01,$c0,$18,$14,$ed,$63,$01,$60
  db    $03,$40,$c1,$65,$c1,$63,$01,$50,$2e,$0a,$01,$c0,$01,$50,$2e,$0a
  db    $2e,$0a,$01,$c0,$22,$09,$00,$80,$31,$36,$2e,$0a,$2e,$0a,$01,$c0
  db    $01,$6c,$01,$2c,$01,$3c,$01,$5c,$01,$1c,$01,$ec,$f5,$cf,$01,$c0
  db    $ed,$cf,$01,$c0,$eb,$cf,$01,$c0,$f9,$cf,$f9,$cf,$01,$c0,$22,$09
  db    $00,$80,$d1,$5a,$01,$70,$22,$09,$00,$80,$d1,$5a,$f5,$7c,$01,$c0
  db    $71,$ad,$eb,$0f,$01,$60,$44,$0a,$03,$40,$e1,$63,$01,$c0,$b8,$09
  db    $6e,$0a,$05,$40,$01,$20,$03,$00,$73,$ad,$01,$c0,$b8,$09,$6e,$0a
  db    $05,$40,$73,$ad,$03,$00,$01,$20,$01,$c0,$18,$14,$2d,$61,$51,$66
  db    $d1,$1a,$c1,$72,$a1,$6a,$21,$b7,$7b,$12,$2d,$97,$fd,$ac,$01,$fc
  db    $ef,$cf,$ff,$ac,$f1,$7c,$01,$c0,$a2,$09,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$98,$09,$96,$09
  db    $42,$17,$f2,$09,$c2,$09,$f8,$09,$cc,$09,$01,$c0,$ff,$cf,$71,$ad
  db    $0f,$40,$d1,$7a,$01,$70,$10,$0e,$03,$40,$52,$0b,$4e,$0b,$f2,$16
  db    $2f,$71,$d9,$cf,$3b,$36,$01,$c0,$2e,$0a,$5c,$0b,$01,$3f,$01,$c0
  db    $01,$60,$03,$40,$01,$c0,$c1,$b2,$ad,$bd,$f3,$cf,$01,$2c,$01,$60
  db    $01,$bb,$d1,$a6,$01,$70,$ac,$09,$01,$a0,$ac,$09,$f5,$7c,$01,$c0
  db    $3f,$c0,$01,$c0,$e0,$09,$e6,$09,$ac,$09,$e6,$09,$e7,$cf,$e4,$09
  db    $b8,$09,$0e,$0a,$08,$0a,$01,$c0,$88,$0b,$78,$0b,$c4,$0b,$01,$60
  db    $ff,$ac,$01,$fc,$a0,$0b,$0d,$c0,$01,$a0,$a4,$0b,$01,$70,$8e,$0a
  db    $c8,$0a,$a7,$6a,$fd,$cf,$01,$d7,$ed,$cf,$01,$70,$8a,$0b,$71,$ad
  db    $bf,$c0,$71,$ad,$7d,$a9,$0a,$0a,$10,$0a,$01,$c0,$a1,$6a,$ff,$cf
  db    $21,$f1,$fd,$cf,$01,$fc,$ef,$cf,$01,$da,$f3,$cf,$f1,$7c,$01,$c0
  db    $f6,$0b,$8a,$0b,$5e,$15,$f1,$cf,$51,$66,$1f,$c0,$03,$c0,$01,$c0
  db    $06,$0c,$01,$2c,$f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$61,$a6,$01,$57
  db    $f3,$0f,$b8,$09,$01,$50,$44,$0a,$61,$aa,$01,$d7,$44,$0a,$01,$a0
  db    $84,$0a,$71,$ad,$84,$0a,$7b,$ad,$51,$66,$01,$70,$14,$0c,$01,$70
  db    $07,$40,$77,$ad,$a1,$3e,$01,$d7,$01,$70,$03,$40,$e1,$63,$01,$c0
  db    $22,$0c,$73,$ad,$01,$c0,$22,$0c,$01,$2c,$01,$ad,$01,$a0,$05,$00
  db    $05,$c0,$24,$09,$fb,$8f,$c1,$ff,$a1,$6e,$01,$d7,$c0,$0b,$01,$c0
  db    $21,$61,$e9,$cf,$01,$c0,$21,$61,$ed,$cf,$01,$c0,$22,$09,$00,$f0
  db    $a8,$04,$01,$2c,$98,$09,$96,$09,$7c,$0c,$51,$66,$22,$09,$04,$f0
  db    $a8,$04,$01,$60,$dd,$cd,$31,$36,$f1,$4f,$fd,$c1,$3d,$36,$98,$09
  db    $96,$09,$8a,$0c,$13,$c0,$86,$0c,$01,$c0,$3f,$c0,$86,$0c,$01,$c0
  db    $01,$60,$11,$40,$d1,$a6,$01,$70,$c0,$0b,$86,$0c,$7f,$ad,$71,$ad
  db    $f9,$cf,$ed,$0f,$c1,$22,$01,$76,$c0,$0b,$7f,$ad,$71,$ad,$b8,$09
  db    $b0,$0c,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$80,$0a,$05,$40
  db    $0d,$c0,$01,$12,$5f,$c0,$c1,$12,$5e,$15,$1c,$0c,$7b,$ad,$01,$60
  db    $05,$40,$e8,$0c,$03,$00,$01,$20,$01,$70,$da,$0c,$86,$0c,$01,$c0
  db    $e8,$0c,$a7,$0f,$01,$60,$44,$0a,$07,$40,$59,$c0,$86,$0c,$e1,$63
  db    $e8,$0c,$97,$0f,$01,$60,$e4,$09,$01,$12,$de,$09,$01,$c0,$61,$a6
  db    $01,$50,$ea,$09,$8a,$0c,$19,$6c,$36,$0a,$d1,$a6,$13,$7c,$36,$0a
  db    $b2,$09,$2e,$0a,$4d,$40,$0f,$6c,$36,$0a,$d1,$a6,$01,$70,$fd,$c0
  db    $36,$0a,$b2,$09,$1b,$40,$01,$20,$ec,$09,$13,$40,$ec,$09,$f9,$cf
  db    $ea,$09,$0f,$c0,$7c,$0c,$3f,$c0,$7c,$0c,$0f,$c0,$7c,$0c,$21,$00
  db    $ec,$09,$a1,$76,$6e,$0a,$17,$40,$01,$60,$7c,$0c,$d1,$a6,$01,$70
  db    $ec,$09,$01,$12,$bc,$0a,$ec,$09,$01,$e0,$ea,$09,$03,$00,$01,$20
  db    $a3,$0f,$01,$2f,$ec,$09,$23,$0f,$98,$09,$96,$09,$1e,$0d,$e6,$09
  db    $01,$c0,$e0,$09,$e6,$09,$ac,$09,$c0,$0b,$01,$c0,$e6,$09,$07,$40
  db    $e6,$09,$f9,$cf,$e4,$09,$01,$c0,$a1,$6a,$ff,$cf,$cd,$fe,$01,$fc
  db    $a1,$6a,$ff,$cf,$f9,$fc,$fd,$cf,$01,$fc,$01,$60,$c0,$0b,$0d,$c0
  db    $31,$36,$eb,$12,$2d,$b7,$01,$60,$c0,$0b,$0d,$6c,$3b,$36,$01,$d7
  db    $ae,$0a,$ae,$0a,$ae,$0a,$e1,$12,$c1,$12,$02,$0a,$ce,$09,$51,$66
  db    $f7,$cf,$0b,$40,$fc,$09,$ef,$cf,$73,$ab,$df,$cf,$05,$00,$61,$26
  db    $01,$50,$01,$c0,$02,$0a,$ce,$09,$dd,$cd,$f7,$cf,$e1,$6c,$36,$0a
  db    $05,$40,$73,$ad,$01,$c0,$71,$ad,$fc,$09,$ef,$cf,$73,$ab,$7d,$ad
  db    $22,$09,$04,$0a,$e1,$cf,$a1,$12,$21,$b7,$22,$09,$f6,$0d,$17,$0c
  db    $98,$09,$94,$09,$00,$00,$c4,$09,$22,$0e,$c1,$12,$c4,$09,$01,$12
  db    $c2,$09,$01,$c0,$c4,$09,$73,$a9,$e1,$cf,$f1,$0f,$c4,$09,$bc,$0a
  db    $df,$cf,$e9,$0f,$d9,$ec,$3d,$36,$51,$66,$d2,$09,$26,$0e,$df,$cf
  db    $31,$36,$05,$40,$d3,$c1,$3c,$0e,$01,$c0,$c4,$09,$d2,$09,$df,$cf
  db    $34,$0e,$e3,$cf,$d8,$09,$01,$c0,$e3,$6c,$36,$0a,$09,$40,$01,$20
  db    $22,$09,$00,$10,$01,$c0,$e1,$6c,$36,$0a,$07,$40,$01,$20,$ff,$c1
  db    $01,$c0,$df,$cf,$36,$0a,$05,$40,$1f,$c0,$03,$00,$df,$cf,$01,$c0
  db    $d4,$09,$2e,$0a,$03,$40,$5a,$0e,$da,$09,$2e,$0a,$0b,$40,$df,$6c
  db    $31,$36,$05,$40,$48,$0e,$5a,$0e,$01,$60,$da,$09,$68,$0e,$10,$0c
  db    $d4,$09,$73,$ab,$b2,$09,$d4,$09,$73,$a9,$da,$09,$f9,$cf,$d8,$09
  db    $e5,$6c,$36,$0a,$d1,$a6,$0f,$7c,$36,$0a,$b2,$09,$da,$09,$44,$0a
  db    $b2,$09,$71,$ad,$17,$c0,$36,$0a,$b2,$09,$03,$40,$48,$0e,$01,$c0
  db    $48,$0e,$6a,$14,$4f,$0f,$0b,$c0,$90,$0e,$0b,$c0,$90,$0e,$09,$c0
  db    $9f,$0f,$01,$60,$2e,$0a,$07,$40,$01,$20,$e6,$0e,$01,$c0,$01,$6e
  db    $2e,$0a,$0f,$40,$01,$20,$e6,$0e,$0b,$c0,$90,$0e,$e3,$cf,$90,$0e
  db    $01,$c0,$22,$09,$22,$09,$e0,$0e,$1b,$0f,$d4,$09,$2e,$0a,$03,$40
  db    $5a,$0e,$11,$6c,$6e,$0a,$05,$40,$e1,$cf,$03,$00,$df,$cf,$da,$09
  db    $71,$ad,$6e,$0a,$05,$40,$48,$0e,$5a,$0e,$19,$6c,$6e,$0a,$07,$40
  db    $19,$c0,$ac,$09,$05,$00,$17,$c0,$ac,$09,$da,$09,$68,$0e,$01,$6a
  db    $ae,$0a,$f9,$cf,$37,$36,$71,$12,$17,$c0,$10,$0c,$b2,$09,$d4,$09
  db    $73,$ab,$b2,$09,$d4,$09,$73,$a9,$df,$0e,$01,$a0,$ae,$0a,$01,$70
  db    $68,$0e,$ae,$0a,$b8,$09,$ae,$0a,$f5,$cf,$05,$40,$01,$20,$03,$00
  db    $ac,$09,$01,$60,$44,$0a,$05,$40,$19,$c0,$03,$00,$17,$c0,$01,$12
  db    $1a,$0f,$01,$c0,$01,$a6,$17,$c0,$36,$0a,$13,$40,$01,$26,$09,$40
  db    $01,$67,$6a,$0f,$df,$cf,$05,$00,$01,$72,$e1,$cf,$01,$c0,$61,$72
  db    $07,$40,$90,$0e,$51,$66,$03,$00,$df,$2c,$01,$c0,$73,$ad,$df,$6c
  db    $36,$0a,$05,$40,$61,$26,$01,$50,$01,$c0,$f9,$cf,$22,$09,$00,$10
  db    $1c,$0c,$e3,$cf,$94,$0f,$22,$0a,$05,$40,$bc,$0f,$01,$c0,$ff,$c1
  db    $1c,$0c,$e1,$cf,$94,$0f,$22,$0a,$05,$40,$bc,$0f,$01,$c0,$1f,$c0
  db    $1c,$0c,$df,$cf,$94,$0f,$22,$0a,$05,$40,$bc,$0f,$01,$c0,$17,$6c
  db    $36,$0a,$05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$90,$0e,$03,$00
  db    $01,$20,$5d,$66,$b1,$6a,$01,$72,$ca,$0f,$71,$ad,$e1,$cf,$a1,$12
  db    $01,$d7,$e1,$cf,$36,$0a,$ed,$4f,$01,$2c,$01,$60,$22,$09,$00,$08
  db    $01,$12,$22,$09,$00,$10,$f5,$cf,$3f,$0b,$22,$09,$fe,$0f,$3f,$36
  db    $d1,$a6,$b1,$7a,$01,$72,$22,$09,$00,$f0,$31,$36,$61,$12,$df,$cf
  db    $36,$0a,$07,$40,$01,$20,$22,$09,$01,$62,$7b,$ad,$2d,$97,$48,$0e
  db    $b1,$6a,$01,$72,$df,$cf,$31,$36,$13,$40,$c4,$09,$d1,$a6,$01,$70
  db    $ac,$09,$e1,$cf,$ac,$09,$2a,$10,$3a,$10,$01,$c0,$26,$0e,$7b,$ad
  db    $2d,$97,$48,$0e,$71,$ad,$c4,$09,$e1,$cf,$01,$12,$ac,$09,$2a,$10
  db    $22,$09,$fe,$0f,$31,$36,$b2,$09,$df,$cf,$b2,$09,$97,$0d,$48,$0e
  db    $c4,$09,$22,$09,$01,$40,$8d,$0d,$0b,$c0,$90,$0e,$22,$09,$44,$0a
  db    $e0,$0e,$eb,$0f,$48,$0e,$c4,$09,$51,$66,$79,$0d,$48,$0e,$c4,$09
  db    $df,$cf,$34,$0e,$71,$ad,$5e,$10,$01,$c0,$48,$0e,$c4,$09,$01,$c0
  db    $13,$c0,$90,$0e,$48,$0e,$c4,$09,$df,$cf,$34,$0e,$c4,$09,$7d,$ad
  db    $22,$09,$00,$40,$9d,$0f,$5e,$10,$22,$09,$00,$80,$82,$10,$1d,$c0
  db    $9f,$0d,$51,$66,$8d,$0f,$5d,$66,$22,$09,$2a,$09,$e1,$cf,$01,$12
  db    $14,$10,$09,$c0,$90,$0e,$48,$0e,$22,$09,$03,$40,$34,$0e,$c4,$09
  db    $df,$cf,$34,$0e,$e1,$cf,$79,$0d,$a3,$0f,$e1,$cf,$90,$0e,$22,$0a
  db    $05,$40,$5e,$10,$f9,$0f,$01,$c0,$48,$0e,$c4,$09,$22,$09,$01,$40
  db    $34,$0e,$7d,$ad,$51,$66,$82,$10,$5e,$10,$01,$c0,$22,$09,$72,$09
  db    $e1,$cf,$01,$12,$14,$10,$48,$0e,$c4,$09,$01,$c0,$22,$09,$7a,$09
  db    $e1,$cf,$01,$12,$14,$10,$22,$09,$00,$80,$82,$10,$1d,$c0,$90,$0e
  db    $1d,$c0,$2d,$0d,$22,$09,$80,$09,$e1,$cf,$01,$12,$14,$10,$22,$09
  db    $00,$80,$82,$10,$1d,$c0,$90,$0e,$1d,$c0,$15,$0d,$01,$a0,$c4,$09
  db    $51,$66,$3c,$0e,$8e,$0d,$0b,$40,$92,$0d,$a1,$76,$36,$0a,$2e,$0a
  db    $03,$00,$51,$66,$09,$40,$92,$0d,$3c,$0e,$9c,$0d,$e7,$0f,$9c,$0d
  db    $c4,$09,$d1,$a6,$01,$70,$ac,$09,$f9,$cf,$71,$ad,$bc,$0a,$4c,$0e
  db    $c1,$72,$22,$09,$c6,$0c,$e0,$0e,$43,$c0,$7c,$11,$01,$c0,$8e,$0d
  db    $0b,$40,$92,$0d,$51,$c0,$36,$0a,$2e,$0a,$03,$00,$51,$66,$05,$40
  db    $9c,$0d,$eb,$0f,$c7,$0b,$22,$09,$be,$11,$24,$09,$01,$c0,$51,$66
  db    $e4,$09,$01,$c0,$22,$09,$de,$11,$24,$09,$01,$c0,$17,$c0,$a1,$0c
  db    $ce,$09,$ba,$0d,$eb,$0c,$f2,$0e,$01,$c0,$48,$0e,$4c,$0e,$26,$0e
  db    $b8,$0b,$01,$20,$88,$0b,$22,$12,$18,$12,$c8,$0a,$be,$0b,$01,$e0
  db    $c8,$09,$71,$ad,$eb,$cf,$01,$c0,$c8,$09,$68,$0a,$7b,$ad,$7b,$6d
  db    $2d,$97,$1f,$c0,$ce,$09,$ec,$0b,$01,$c0,$b1,$7a,$c1,$72,$48,$0e
  db    $c4,$09,$f0,$09,$ce,$09,$f6,$09,$01,$c0,$2e,$12,$fa,$11,$b5,$0b
  db    $b8,$0b,$d1,$2a,$01,$70,$ce,$09,$f9,$cf,$01,$60,$cc,$09,$bc,$0a
  db    $04,$12,$0f,$c0,$ce,$09,$ec,$0b,$01,$c0,$2e,$12,$4c,$0e,$26,$0e
  db    $40,$12,$91,$0b,$fe,$09,$01,$60,$c0,$0b,$0d,$c0,$31,$36,$01,$12
  db    $e3,$cf,$01,$12,$c0,$0b,$01,$c0,$2e,$12,$4c,$0e,$26,$0e,$75,$0b
  db    $df,$cf,$d7,$0f,$e1,$cf,$d3,$0f,$17,$c0,$90,$0e,$4d,$0b,$2e,$12
  db    $fa,$11,$22,$09,$a2,$09,$49,$0c,$01,$70,$ce,$09,$ba,$0d,$22,$0e
  db    $ac,$09,$73,$a9,$01,$c0,$22,$09,$98,$12,$35,$0c,$b8,$0b,$dc,$0d
  db    $c7,$08,$ac,$12,$f2,$0e,$01,$c0,$2d,$61,$21,$61,$21,$61,$2d,$71
  db    $73,$ab,$01,$ac,$be,$12,$01,$02,$03,$04,$05,$06,$07,$08,$09,$0a
  db    $00,$00,$00,$00,$00,$00,$00,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$13
  db    $14,$15,$16,$17,$18,$19,$1a,$1b,$1c,$1d,$1e,$1f,$20,$21,$22,$23
  db    $24,$00,$00,$00,$00,$00,$00,$25,$26,$27,$28,$29,$2a,$2b,$2c,$2d
  db    $2e,$2f,$30,$31,$32,$33,$34,$35,$36,$37,$38,$39,$3a,$3b,$3c,$3d
  db    $3e,$ea,$01,$60,$7f,$c1,$f5,$cf,$19,$40,$8e,$0b,$30,$00,$7b,$00
  db    $0d,$40,$5f,$c0,$ac,$09,$c4,$12,$c0,$0b,$f9,$cf,$01,$c0,$61,$26
  db    $3d,$56,$03,$c1,$ac,$09,$01,$c0,$f1,$ff,$f1,$7e,$01,$fc,$5e,$15
  db    $dd,$cd,$31,$36,$07,$40,$71,$ad,$00,$0c,$c1,$12,$01,$60,$12,$13
  db    $01,$60,$5e,$15,$f5,$cf,$07,$40,$73,$ad,$46,$13,$01,$c0,$01,$26
  db    $45,$c0,$36,$0a,$07,$40,$01,$20,$52,$15,$5d,$66,$47,$c0,$36,$0a
  db    $07,$40,$01,$20,$6a,$15,$5d,$66,$38,$13,$01,$c0,$5c,$0c,$c0,$0a
  db    $bd,$0f,$01,$60,$2e,$0a,$03,$40,$01,$ec,$71,$ad,$f1,$cf,$5b,$66
  db    $01,$d7,$7c,$13,$01,$60,$03,$40,$5d,$66,$ef,$cf,$f9,$cf,$c0,$0b
  db    $45,$6c,$36,$0a,$71,$ad,$47,$c0,$36,$0a,$b2,$09,$ed,$63,$f6,$0b
  db    $72,$15,$01,$60,$1b,$40,$d1,$a6,$01,$70,$c0,$0b,$59,$c0,$36,$0a
  db    $0f,$40,$f9,$cf,$7f,$ad,$71,$ad,$82,$13,$77,$ad,$a1,$3e,$c1,$d7
  db    $82,$13,$01,$c0,$e6,$0b,$ae,$13,$7a,$0b,$01,$c0,$e6,$0b,$ae,$13
  db    $7a,$0b,$f2,$0e,$01,$c0,$bc,$12,$d4,$13,$24,$09,$dc,$13,$e0,$0e
  db    $01,$70,$e4,$09,$01,$70,$de,$09,$01,$c0,$e0,$09,$01,$a0,$e6,$09
  db    $01,$a0,$22,$09,$f0,$13,$01,$a0,$14,$0d,$bc,$0b,$09,$40,$04,$0a
  db    $e6,$13,$c0,$12,$f5,$0f,$01,$2c,$01,$70,$f9,$0b,$01,$70,$68,$0c
  db    $fa,$13,$01,$c0,$2e,$12,$fa,$11,$22,$09,$18,$14,$e0,$0e,$c5,$09
  db    $fa,$11,$22,$09,$1c,$14,$e0,$0e,$75,$c0,$7c,$11,$01,$c0,$1c,$14
  db    $0a,$43,$41,$4c,$4c,$20,$54,$48,$45,$4e,$20,$ea,$64,$12,$1f,$6c
  db    $6e,$0a,$05,$40,$90,$0e,$01,$c0,$1f,$c0,$ac,$09,$1a,$0f,$01,$c0
  db    $22,$09,$4c,$14,$db,$0d,$01,$c0,$98,$09,$96,$09,$66,$14,$73,$a9
  db    $01,$c0,$a2,$09,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$ce,$09,$e1,$cf,$f7,$cf,$01,$c0,$71,$ad
  db    $ce,$09,$05,$c1,$f7,$cf,$73,$ad,$01,$c0,$5b,$66,$01,$d7,$dd,$cb
  db    $f7,$cf,$2e,$0a,$05,$40,$ef,$cf,$f5,$0f,$ef,$cf,$7d,$ad,$ac,$12
  db    $73,$09,$8e,$12,$01,$60,$34,$0e,$01,$a0,$15,$00,$a1,$76,$0f,$40
  db    $6b,$67,$9e,$14,$01,$60,$2e,$0a,$03,$40,$52,$0b,$78,$0b,$34,$0e
  db    $eb,$8f,$01,$f0,$be,$14,$98,$12,$4c,$0e,$01,$b0,$01,$60,$09,$40
  db    $01,$b0,$34,$0e,$f9,$cf,$f5,$0f,$01,$20,$26,$0e,$68,$0a,$00,$12
  db    $2d,$bd,$e8,$14,$01,$00,$94,$09,$34,$0e,$e8,$14,$01,$00,$a2,$09
  db    $34,$0e,$e8,$14,$01,$00,$96,$09,$34,$0e,$e8,$14,$02,$00,$98,$09
  db    $94,$09,$34,$0e,$e8,$14,$02,$00,$98,$09,$96,$09,$34,$0e,$e8,$14
  db    $02,$00,$9c,$09,$96,$09,$34,$0e,$e8,$14,$03,$00,$a0,$09,$98,$09
  db    $94,$09,$34,$0e,$e8,$14,$03,$00,$a0,$09,$98,$09,$96,$09,$34,$0e
  db    $01,$bf,$f9,$cf,$f9,$cf,$fd,$c1,$3f,$36,$01,$e0,$98,$09,$94,$09
  db    $0a,$00,$e8,$14,$01,$00,$50,$15,$34,$0e,$50,$15,$10,$00,$50,$15
  db    $0a,$00,$5e,$15,$01,$da,$f3,$cf,$01,$70,$5c,$15,$01,$c0,$51,$66
  db    $a1,$ad,$71,$d7,$22,$0a,$0f,$40,$01,$a0,$1a,$0a,$bc,$0a,$71,$6e
  db    $f9,$cf,$ed,$cf,$01,$2c,$c1,$22,$c4,$09,$d1,$a6,$01,$70,$7e,$15
  db    $8b,$08,$c4,$09,$e1,$cf,$ac,$09,$24,$09,$c4,$09,$ac,$09,$e9,$0f
  db    $b8,$0b,$dc,$0d,$78,$0b,$77,$ad,$01,$12,$ac,$09,$01,$c0,$df,$cf
  db    $b0,$15,$22,$0a,$03,$40,$24,$09,$01,$c0,$e1,$cf,$b0,$15,$22,$0a
  db    $03,$40,$24,$09,$01,$c0,$df,$cf,$b0,$15,$22,$0a,$03,$40,$e0,$0e
  db    $01,$c0,$e1,$cf,$b0,$15,$22,$0a,$03,$40,$e0,$0e,$01,$c0,$ac,$12
  db    $e1,$cf,$a1,$12,$2d,$97,$ac,$12,$e1,$cf,$01,$12,$f2,$0e,$22,$09
  db    $6e,$14,$dd,$08,$22,$09,$08,$f0,$a8,$04,$2e,$0a,$01,$c0,$22,$09
  db    $0c,$f0,$a8,$04,$01,$c0,$22,$09,$14,$f0,$a8,$04,$2e,$0a,$01,$c0
  db    $72,$14,$e1,$cf,$a1,$12,$21,$97,$72,$14,$73,$a9,$72,$14,$22,$09
  db    $18,$f0,$a8,$04,$01,$2c,$a0,$0b,$9f,$c0,$c8,$0b,$16,$16,$2e,$0a
  db    $5c,$0b,$07,$6e,$6f,$20,$66,$69,$6c,$65,$20,$16,$51,$66,$16,$16
  db    $01,$2c,$a0,$0b,$9f,$c0,$c8,$0b,$04,$16,$2e,$0a,$5c,$0b,$07,$6e
  db    $6f,$20,$66,$69,$6c,$65,$c4,$09,$22,$09,$10,$f0,$a8,$04,$01,$20
  db    $c4,$09,$e1,$cf,$01,$12,$c4,$09,$73,$ab,$95,$0b,$a0,$0b,$9f,$c0
  db    $c8,$0b,$04,$16,$2e,$0a,$5c,$0b,$07,$6e,$6f,$20,$66,$69,$6c,$65
  db    $ff,$c3,$ff,$c1,$0e,$16,$01,$6e,$05,$40,$fa,$13,$f3,$0f,$67,$22
  db    $01,$50,$e4,$09,$01,$c0,$ce,$09,$01,$60,$c0,$0b,$15,$40,$01,$66
  db    $c0,$0b,$0d,$c0,$3b,$36,$eb,$d7,$01,$d7,$b0,$0c,$aa,$0c,$c6,$0d
  db    $e7,$0f,$01,$20,$a4,$0c,$01,$c0,$c6,$0c,$03,$20,$4f,$6b,$a4,$0c
  db    $c6,$0c,$04,$56,$4d,$3e,$20,$ea,$01,$c0,$98,$09,$96,$09,$c8,$16
  db    $48,$0e,$6e,$15,$da,$0d,$51,$66,$04,$16,$01,$2c,$98,$09,$96,$09
  db    $e0,$16,$ee,$16,$ff,$c3,$ff,$c1,$8a,$0d,$fa,$13,$dc,$16,$f5,$0f
  db    $01,$c0,$da,$0d,$c4,$09,$e1,$cf,$01,$12,$c4,$09,$73,$ab,$10,$12
  db    $c6,$0c,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20,$6f,$6e,$20,$4e
  db    $56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c,$65,$20,$6f,$70
  db    $73,$29,$a4,$0c,$bd,$0f,$48,$0e,$22,$09,$25,$6e,$34,$0e,$da,$0d
  db    $01,$c0,$aa,$0c,$e6,$0b,$b0,$0c,$aa,$0c,$b0,$0c,$a4,$0c,$c6,$0c
  db    $04,$56,$4d,$3e,$20,$ea,$01,$c0,$3c,$09,$16,$28,$45,$52,$52,$56
  db    $29,$42,$17,$14,$42,$49,$4f,$53,$a8,$04,$16,$43,$4f,$44,$45,$3e
  db    $60,$36,$17,$14,$43,$4f,$4c,$44,$02,$17,$15,$46,$4f,$52,$54,$48
  db    $f2,$16,$15,$56,$49,$4e,$49,$54,$ee,$16,$16,$28,$49,$4e,$49,$54
  db    $29,$e0,$16,$13,$56,$4f,$4b,$dc,$16,$12,$4f,$4b,$c8,$16,$15,$57
  db    $4f,$52,$44,$53,$a6,$16,$17,$49,$4e,$43,$4c,$55,$44,$45,$82,$16
  db    $14,$4c,$4f,$41,$44,$7c,$16,$15,$49,$4e,$43,$4c,$56,$58,$16,$15
  db    $4c,$4f,$41,$44,$56,$52,$16,$14,$53,$41,$56,$45,$36,$16,$16,$46
  db    $57,$52,$49,$54,$45,$20,$16,$17,$46,$43,$52,$45,$41,$54,$45,$16
  db    $16,$17,$46,$41,$43,$43,$45,$50,$54,$0e,$16,$15,$46,$4f,$50,$45
  db    $4e,$04,$16,$13,$49,$53,$60,$f6,$15,$12,$49,$53,$ee,$15,$13,$41
  db    $54,$60,$e2,$15,$13,$54,$4f,$60,$d6,$15,$12,$41,$54,$ca,$15,$12
  db    $54,$4f,$be,$15,$12,$4d,$54,$b0,$15,$14,$41,$52,$59,$2c,$a2,$15
  db    $15,$43,$4c,$41,$52,$59,$98,$15,$14,$46,$49,$4c,$4c,$80,$15,$15
  db    $45,$52,$41,$53,$45,$7e,$15,$16,$28,$42,$41,$53,$45,$29,$72,$15
  db    $17,$44,$45,$43,$49,$4d,$41,$4c,$6e,$15,$13,$48,$45,$58,$6a,$15
  db    $15,$42,$41,$53,$45,$44,$62,$15,$14,$42,$41,$53,$45,$5e,$15,$15
  db    $42,$41,$53,$45,$21,$52,$15,$15,$56,$51,$55,$41,$4e,$44,$15,$14
  db    $51,$55,$41,$4e,$38,$15,$15,$50,$4f,$49,$4e,$54,$2e,$15,$16,$56
  db    $45,$43,$54,$4f,$52,$24,$15,$15,$56,$41,$4c,$55,$45,$1a,$15,$15
  db    $44,$45,$46,$45,$52,$12,$15,$13,$56,$41,$52,$0a,$15,$15,$43,$4f
  db    $4e,$53,$54,$02,$15,$17,$43,$52,$45,$41,$54,$4f,$52,$c2,$14,$12
  db    $2c,$27,$be,$14,$14,$3e,$45,$4e,$44,$aa,$14,$14,$4d,$54,$44,$3f
  db    $9e,$14,$13,$3f,$58,$54,$96,$14,$16,$54,$41,$52,$47,$45,$54,$72
  db    $14,$13,$58,$4c,$54,$6a,$14,$14,$4e,$4f,$4f,$50,$66,$14,$1b,$2d
  db    $2f,$60,$4c,$14,$1f,$1c,$52,$32,$40,$60,$4c,$14,$1e,$1b,$2b,$2a
  db    $60,$4c,$14,$1d,$1d,$43,$40,$52,$2b,$60,$4c,$14,$1c,$1d,$43,$21
  db    $52,$2b,$60,$4c,$14,$1b,$1a,$4b,$60,$4c,$14,$1a,$1c,$28,$31,$2d
  db    $60,$4c,$14,$19,$1f,$28,$46,$49,$4e,$44,$29,$60,$4c,$14,$18,$1b
  db    $55,$3c,$60,$4c,$14,$17,$1b,$45,$58,$60,$4c,$14,$16,$1b,$41,$21
  db    $60,$4c,$14,$15,$1b,$41,$40,$60,$4c,$14,$14,$1e,$43,$4d,$4f,$56
  db    $45,$60,$4c,$14,$13,$1f,$43,$4d,$4f,$56,$45,$3e,$60,$4c,$14,$12
  db    $1e,$28,$4d,$45,$4d,$3d,$60,$4c,$14,$11,$1f,$28,$50,$41,$52,$53
  db    $29,$60,$4c,$14,$10,$1e,$52,$44,$52,$4f,$50,$60,$4c,$14,$0f,$1b
  db    $31,$2b,$60,$4c,$14,$0e,$1b,$58,$52,$60,$4c,$14,$0d,$1b,$28,$58
  db    $60,$4c,$14,$0c,$1c,$40,$52,$2b,$60,$4c,$14,$0b,$1b,$3e,$52,$60
  db    $4c,$14,$0a,$1c,$21,$52,$2b,$60,$4c,$14,$09,$1e,$28,$4e,$45,$58
  db    $54,$60,$4c,$14,$08,$1b,$52,$3e,$60,$4c,$14,$07,$1c,$44,$55,$50
  db    $60,$4c,$14,$06,$1c,$58,$4f,$52,$60,$4c,$14,$05,$1c,$28,$49,$46
  db    $60,$4c,$14,$04,$1d,$4e,$41,$4e,$44,$60,$4c,$14,$03,$1d,$44,$52
  db    $4f,$50,$60,$4c,$14,$02,$1c,$2b,$32,$2f,$60,$4c,$14,$01,$1b,$28
  db    $3e,$60,$4c,$14,$00,$16,$4f,$50,$43,$4f,$44,$45,$60,$14,$13,$28
  db    $4f,$50,$4c,$14,$16,$54,$57,$49,$43,$45,$60,$3e,$14,$12,$4d,$3a
  db    $30,$14,$12,$4e,$3a,$24,$14,$15,$44,$4f,$54,$58,$54,$1c,$14,$15
  db    $44,$4f,$4e,$49,$42,$18,$14,$16,$28,$45,$56,$41,$4c,$29,$0a,$14
  db    $14,$45,$56,$41,$4c,$fa,$13,$16,$4e,$55,$4d,$42,$45,$52,$ae,$13
  db    $14,$3e,$44,$49,$47,$12,$13,$15,$40,$45,$58,$45,$43,$c0,$12,$15
  db    $28,$42,$41,$52,$59,$be,$12,$15,$28,$57,$41,$52,$59,$bc,$12,$15
  db    $28,$4c,$41,$52,$59,$ba,$12,$15,$43,$45,$4c,$4c,$53,$b8,$12,$14
  db    $5b,$27,$5d,$60,$b2,$12,$11,$27,$ac,$12,$16,$44,$4f,$45,$53,$3e
  db    $60,$a6,$12,$17,$28,$44,$4f,$45,$53,$3e,$29,$98,$12,$16,$43,$52
  db    $45,$41,$54,$45,$8e,$12,$12,$3b,$60,$88,$12,$15,$4d,$54,$44,$32
  db    $3a,$84,$12,$15,$4d,$54,$44,$31,$3a,$80,$12,$14,$4d,$54,$44,$3a
  db    $3a,$12,$14,$4d,$54,$44,$3e,$78,$12,$14,$4d,$54,$44,$40,$64,$12
  db    $14,$4d,$54,$44,$4e,$5a,$12,$12,$3d,$4d,$40,$12,$11,$3a,$3a,$12
  db    $15,$53,$41,$56,$45,$48,$2e,$12,$15,$44,$4f,$43,$4f,$4e,$2a,$12
  db    $12,$21,$2d,$1a,$12,$15,$3e,$44,$49,$43,$54,$18,$12,$14,$3e,$4d
  db    $45,$4d,$12,$12,$13,$53,$3e,$54,$10,$12,$14,$4c,$22,$3e,$54,$0c
  db    $12,$14,$28,$3d,$3a,$29,$04,$12,$12,$3d,$3a,$00,$12,$12,$3d,$48
  db    $fa,$11,$12,$3a,$60,$fa,$11,$17,$4c,$49,$54,$45,$52,$41,$60,$f6
  db    $11,$17,$52,$45,$43,$55,$52,$53,$60,$f0,$11,$15,$45,$58,$49,$54
  db    $60,$ec,$11,$12,$5c,$60,$e4,$11,$11,$5c,$de,$11,$12,$28,$60,$d6
  db    $11,$11,$28,$be,$11,$13,$2e,$22,$60,$b2,$11,$14,$2c,$53,$54,$52
  db    $7c,$11,$16,$2b,$4c,$4f,$4f,$50,$60,$64,$11,$15,$4c,$4f,$4f,$50
  db    $60,$4c,$11,$13,$44,$4f,$60,$3c,$11,$17,$52,$45,$50,$45,$41,$54
  db    $60,$34,$11,$16,$57,$48,$49,$4c,$45,$60,$28,$11,$16,$43,$41,$53
  db    $45,$3b,$60,$1a,$11,$16,$45,$4e,$44,$4f,$46,$60,$18,$11,$13,$4f
  db    $46,$60,$f8,$10,$15,$43,$41,$53,$45,$60,$f6,$10,$16,$41,$47,$41
  db    $49,$4e,$60,$f2,$10,$16,$4e,$45,$58,$54,$2d,$60,$e6,$10,$16,$55
  db    $4e,$54,$49,$4c,$60,$e0,$10,$15,$46,$4f,$52,$2d,$60,$d0,$10,$16
  db    $42,$45,$47,$49,$4e,$60,$ca,$10,$15,$45,$4c,$53,$45,$60,$bc,$10
  db    $15,$43,$41,$4c,$4c,$60,$b4,$10,$14,$2d,$49,$46,$60,$a8,$10,$13
  db    $49,$46,$60,$9e,$10,$13,$3c,$42,$52,$82,$10,$15,$53,$57,$41,$50
  db    $21,$7e,$10,$15,$54,$48,$45,$4e,$60,$5e,$10,$14,$3f,$46,$41,$52
  db    $2a,$10,$17,$49,$4e,$4c,$49,$4e,$45,$2c,$14,$10,$14,$45,$53,$43
  db    $2c,$1a,$0f,$14,$4c,$49,$54,$2c,$f2,$0e,$15,$43,$41,$4c,$4c,$2c
  db    $e0,$0e,$13,$4f,$50,$2c,$90,$0e,$15,$41,$4c,$49,$47,$4e,$4c,$0e
  db    $15,$43,$4c,$4f,$53,$45,$48,$0e,$17,$41,$4c,$49,$47,$4e,$45,$44
  db    $44,$0e,$12,$43,$2c,$3c,$0e,$11,$2c,$34,$0e,$15,$41,$4c,$4c,$4f
  db    $54,$2c,$0e,$14,$48,$45,$52,$45,$26,$0e,$14,$48,$4f,$46,$53,$22
  db    $0e,$17,$43,$4f,$4d,$50,$49,$4c,$49,$10,$0e,$15,$46,$49,$4e,$44
  db    $43,$f6,$0d,$12,$3e,$2c,$f4,$0d,$14,$46,$49,$4e,$44,$dc,$0d,$13
  db    $2c,$3c,$60,$da,$0d,$15,$4e,$45,$58,$54,$45,$c6,$0d,$13,$3e,$58
  db    $54,$ba,$0d,$14,$44,$45,$43,$42,$b0,$0d,$14,$49,$4e,$43,$42,$a8
  db    $0d,$13,$2b,$49,$4e,$9c,$0d,$12,$43,$48,$92,$0d,$14,$4d,$4f,$52
  db    $45,$8e,$0d,$16,$41,$43,$43,$45,$50,$54,$8a,$0d,$14,$41,$43,$43
  db    $45,$1e,$0d,$14,$3e,$54,$49,$42,$14,$0d,$11,$2e,$04,$0d,$12,$55
  db    $2e,$00,$0d,$14,$55,$44,$4f,$54,$e8,$0c,$17,$44,$49,$47,$49,$54
  db    $3e,$43,$da,$0c,$14,$28,$2e,$22,$29,$c6,$0c,$14,$54,$59,$50,$45
  db    $b0,$0c,$15,$53,$50,$41,$43,$45,$aa,$0c,$12,$43,$52,$a4,$0c,$13
  db    $4b,$45,$59,$a0,$0c,$14,$42,$4b,$45,$59,$8a,$0c,$14,$45,$4d,$49
  db    $54,$86,$0c,$15,$42,$45,$4d,$49,$54,$7c,$0c,$15,$4d,$4f,$56,$45
  db    $57,$76,$0c,$15,$4d,$45,$4d,$43,$3d,$72,$0c,$15,$4d,$45,$4d,$57
  db    $3d,$70,$0c,$15,$43,$4f,$55,$4e,$54,$68,$0c,$16,$54,$49,$4d,$45
  db    $53,$7c,$5c,$0c,$15,$54,$49,$4d,$45,$53,$5a,$0c,$13,$4d,$4f,$44
  db    $56,$0c,$11,$2f,$50,$0c,$14,$2f,$4d,$4f,$44,$22,$0c,$15,$55,$2f
  db    $4d,$4f,$44,$1c,$0c,$16,$55,$4d,$2f,$4d,$4f,$44,$14,$0c,$11,$2a
  db    $10,$0c,$13,$55,$4d,$2a,$06,$0c,$12,$42,$2a,$00,$0c,$13,$28,$41
  db    $29,$f6,$0b,$13,$2b,$43,$21,$ec,$0b,$14,$54,$4f,$4b,$4e,$e6,$0b
  db    $12,$21,$2b,$e4,$0b,$14,$53,$3e,$22,$21,$d2,$0b,$15,$50,$41,$52
  db    $53,$3c,$c8,$0b,$14,$57,$4f,$52,$44,$c6,$0b,$12,$43,$40,$c0,$0b
  db    $15,$44,$55,$50,$43,$40,$be,$0b,$15,$54,$4f,$4b,$45,$4e,$bc,$0b
  db    $16,$54,$4f,$4b,$45,$4e,$3f,$b8,$0b,$15,$50,$41,$52,$53,$45,$a4
  db    $0b,$12,$42,$4c,$a0,$0b,$16,$57,$49,$54,$48,$49,$4e,$92,$0b,$16
  db    $28,$3c,$3d,$2e,$3c,$3f,$90,$0b,$17,$28,$44,$3c,$3d,$2e,$3c,$3f
  db    $8e,$0b,$15,$44,$52,$4f,$50,$7c,$8a,$0b,$15,$52,$48,$4f,$4f,$4b
  db    $88,$0b,$15,$3f,$53,$4b,$49,$50,$80,$0b,$16,$41,$42,$4f,$52,$54
  db    $3f,$7a,$0b,$17,$41,$42,$4f,$52,$54,$3f,$5a,$78,$0b,$15,$45,$52
  db    $52,$4f,$52,$66,$0b,$13,$28,$52,$2e,$5c,$0b,$14,$55,$4e,$44,$4f
  db    $52,$0b,$14,$45,$52,$52,$56,$4e,$0b,$14,$54,$42,$55,$46,$c8,$0a
  db    $14,$43,$40,$41,$2b,$c0,$0a,$12,$43,$21,$bc,$0a,$12,$2b,$21,$b4
  db    $0a,$13,$55,$32,$2f,$ae,$0a,$12,$32,$2a,$ac,$0a,$13,$32,$2a,$60
  db    $aa,$0a,$13,$4d,$41,$58,$9c,$0a,$13,$4d,$49,$4e,$8e,$0a,$13,$41
  db    $42,$53,$84,$0a,$11,$3e,$80,$0a,$11,$3c,$6e,$0a,$11,$21,$6e,$09
  db    $11,$40,$68,$09,$13,$4e,$45,$47,$54,$09,$12,$31,$2d,$6a,$0a,$12
  db    $32,$2d,$68,$0a,$11,$2b,$4a,$09,$13,$41,$4e,$44,$46,$09,$16,$49
  db    $4e,$56,$45,$52,$54,$42,$09,$14,$2d,$52,$4f,$54,$38,$09,$13,$52
  db    $4f,$54,$32,$09,$14,$4f,$56,$45,$52,$2c,$09,$14,$53,$57,$41,$50
  db    $28,$09,$16,$43,$4d,$4f,$56,$45,$3e,$64,$0a,$15,$43,$4d,$4f,$56
  db    $45,$60,$0a,$12,$55,$3c,$5c,$0a,$12,$31,$2b,$5a,$0a,$13,$2b,$32
  db    $2f,$58,$0a,$13,$58,$4f,$52,$56,$0a,$14,$4e,$41,$4e,$44,$54,$0a
  db    $14,$44,$52,$4f,$50,$52,$0a,$13,$44,$55,$50,$50,$0a,$12,$30,$3c
  db    $44,$0a,$12,$3c,$3e,$3c,$0a,$11,$3d,$36,$0a,$12,$30,$3d,$2e,$0a
  db    $16,$4e,$45,$47,$41,$54,$45,$2c,$0a,$17,$4e,$45,$47,$41,$54,$45
  db    $60,$2a,$0a,$14,$3f,$44,$55,$50,$22,$0a,$15,$32,$44,$52,$4f,$50
  db    $20,$0a,$16,$32,$44,$52,$4f,$50,$60,$1e,$0a,$14,$54,$55,$43,$4b
  db    $1a,$0a,$13,$4e,$49,$50,$16,$0a,$14,$4e,$49,$50,$60,$14,$0a,$14
  db    $54,$4f,$4b,$4c,$10,$0a,$14,$54,$4f,$4b,$41,$0a,$0a,$15,$46,$4f
  db    $55,$4e,$44,$04,$0a,$12,$46,$45,$fe,$09,$17,$53,$41,$56,$45,$4c
  db    $41,$54,$f8,$09,$16,$53,$41,$56,$45,$44,$50,$f2,$09,$14,$23,$54
  db    $49,$42,$ec,$09,$14,$4c,$54,$49,$42,$e6,$09,$14,$45,$54,$49,$42
  db    $e0,$09,$14,$53,$4c,$4f,$54,$da,$09,$15,$43,$45,$4c,$4c,$50,$d4
  db    $09,$11,$54,$ce,$09,$12,$58,$54,$c8,$09,$11,$48,$c4,$09,$12,$58
  db    $48,$be,$09,$14,$32,$44,$55,$50,$b8,$09,$12,$4f,$52,$b2,$09,$11
  db    $2d,$ac,$09,$11,$49,$a8,$09,$11,$4a,$a4,$09,$15,$44,$4f,$56,$41
  db    $52,$a2,$09,$1d,$41,$54,$41,$44,$52,$a0,$09,$02,$1f,$53,$45,$54
  db    $50,$4f,$49,$4e,$9c,$09,$01,$1d,$54,$4f,$53,$45,$54,$98,$09,$01
  db    $16,$54,$4f,$47,$45,$54,$58,$96,$09,$15,$54,$4f,$47,$45,$54,$94
  db    $09,$16,$28,$49,$44,$4f,$29,$60,$8e,$09,$17,$28,$2b,$4c,$4f,$4f
  db    $50,$60,$80,$09,$17,$28,$4c,$4f,$4f,$50,$29,$60,$7a,$09,$15,$28
  db    $44,$4f,$29,$60,$72,$09,$12,$21,$60,$6c,$09,$12,$40,$60,$66,$09
  db    $17,$52,$32,$53,$4b,$49,$50,$60,$60,$09,$16,$52,$53,$4b,$49,$50
  db    $60,$5c,$09,$17,$52,$32,$44,$52,$4f,$50,$60,$58,$09,$14,$4e,$45
  db    $47,$60,$52,$09,$13,$31,$2d,$60,$4c,$09,$12,$2b,$60,$48,$09,$14
  db    $41,$4e,$44,$60,$44,$09,$17,$49,$4e,$56,$45,$52,$54,$60,$40,$09
  db    $13,$52,$40,$60,$3c,$09,$15,$2d,$52,$4f,$54,$60,$36,$09,$14,$52
  db    $4f,$54,$60,$30,$09,$15,$4f,$56,$45,$52,$60,$2a,$09,$15,$53,$57
  db    $41,$50,$60,$26,$09,$17,$45,$58,$45,$43,$55,$54,$45,$24,$09,$13
  db    $4c,$49,$54,$22,$09,$00
