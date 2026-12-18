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
; Forth image  $0920-$208F (6000 bytes): code $0920-$1749, glued dictionary $174A-$208F
; COLD moves the dictionary to $76BC-$7FFF (grows DOWN from $8000); free memory starts at $174A
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $f4,$16,$01,$bc,$01,$ac,$10,$14,$7d,$ad,$10,$14,$d1,$a6,$01,$7c
  db    $10,$14,$d1,$aa,$7d,$7d,$10,$14,$a1,$ad,$7d,$d7,$10,$14,$ad,$76
  db    $10,$14,$c1,$63,$10,$14,$3d,$36,$10,$14,$c1,$12,$10,$14,$01,$80
  db    $01,$c0,$10,$14,$01,$80,$c1,$63,$10,$14,$c1,$f2,$10,$14,$c1,$b2
  db    $10,$14,$33,$bb,$01,$c0,$10,$14,$73,$ab,$01,$c0,$10,$14,$73,$a9
  db    $01,$c0,$10,$14,$61,$6a,$2d,$31,$10,$14,$c1,$da,$10,$14,$dd,$7e
  db    $10,$14,$71,$6d,$d7,$12,$27,$31,$c1,$3e,$10,$14,$ad,$76,$c1,$bf
  db    $ad,$bf,$91,$b2,$01,$fc,$71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf
  db    $01,$c0,$9e,$09,$01,$c0,$01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7
  db    $c1,$33,$d1,$a6,$61,$7a,$c1,$d7,$be,$09,$f3,$cf,$92,$09,$8e,$09
  db    $4a,$17,$c8,$09,$f3,$cf,$92,$09,$8e,$09,$00,$80,$92,$09,$8e,$09
  db    $00,$00,$92,$09,$8e,$09,$00,$00,$92,$09,$8e,$09,$00,$00,$92,$09
  db    $8e,$09,$00,$00,$92,$09,$8e,$09,$00,$00,$92,$09,$8e,$09,$00,$00
  db    $92,$09,$8e,$09,$00,$00,$92,$09,$8e,$09,$00,$00,$96,$09,$90,$09
  db    $00,$00,$92,$09,$8e,$09,$00,$00,$92,$09,$8e,$09,$00,$00,$10,$14
  db    $73,$ad,$01,$c0,$7b,$ad,$7d,$6d,$10,$14,$c1,$22,$01,$60,$03,$40
  db    $01,$60,$01,$c0,$10,$14,$ed,$63,$05,$40,$51,$66,$03,$00,$59,$66
  db    $01,$c0,$01,$50,$f3,$0f,$01,$50,$28,$0a,$ed,$0f,$22,$09,$00,$80
  db    $31,$36,$28,$0a,$e3,$0f,$01,$6c,$01,$2c,$01,$3c,$01,$5c,$01,$1c
  db    $01,$ec,$f5,$cf,$01,$c0,$ed,$cf,$01,$c0,$eb,$cf,$01,$c0,$01,$80
  db    $01,$80,$01,$c0,$22,$09,$00,$80,$d1,$5a,$01,$70,$22,$09,$00,$80
  db    $d1,$5a,$f5,$7c,$01,$c0,$71,$ad,$eb,$0f,$01,$60,$3c,$0a,$03,$40
  db    $e1,$63,$01,$c0,$b2,$09,$64,$0a,$05,$40,$01,$20,$03,$00,$73,$ad
  db    $01,$c0,$b2,$09,$64,$0a,$05,$40,$73,$ad,$03,$00,$01,$20,$01,$c0
  db    $10,$14,$2d,$61,$51,$66,$d1,$1a,$c1,$72,$a1,$6a,$21,$b7,$7b,$12
  db    $2d,$97,$fd,$ac,$01,$fc,$ef,$cf,$ff,$ac,$f1,$7c,$01,$c0,$9c,$09
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$92,$09,$90,$09,$34,$17,$ec,$09,$bc,$09,$f2,$09,$c6,$09
  db    $01,$c0,$ff,$cf,$71,$ad,$0f,$40,$d1,$7a,$01,$70,$fc,$0d,$03,$40
  db    $48,$0b,$44,$0b,$e4,$16,$2f,$71,$d9,$cf,$3b,$36,$01,$c0,$28,$0a
  db    $52,$0b,$01,$3f,$01,$c0,$01,$60,$03,$40,$01,$c0,$c1,$b2,$ad,$bd
  db    $f3,$cf,$01,$2c,$01,$60,$01,$bb,$d1,$a6,$01,$70,$a6,$09,$01,$a0
  db    $a6,$09,$f5,$7c,$01,$c0,$3f,$c0,$01,$c0,$da,$09,$e0,$09,$a6,$09
  db    $e0,$09,$e7,$cf,$de,$09,$b2,$09,$08,$0a,$02,$0a,$01,$c0,$7e,$0b
  db    $6e,$0b,$ba,$0b,$01,$60,$ff,$ac,$01,$fc,$96,$0b,$0d,$c0,$01,$a0
  db    $9a,$0b,$01,$70,$84,$0a,$be,$0a,$a7,$6a,$fd,$cf,$01,$d7,$ed,$cf
  db    $01,$70,$80,$0b,$71,$ad,$bf,$c0,$71,$ad,$7d,$a9,$04,$0a,$0a,$0a
  db    $01,$c0,$ff,$ac,$c9,$12,$01,$fc,$ef,$cf,$01,$da,$f3,$cf,$f1,$7c
  db    $01,$c0,$e8,$0b,$80,$0b,$52,$15,$f1,$cf,$51,$66,$1f,$c0,$03,$c0
  db    $01,$c0,$f8,$0b,$01,$2c,$f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$61,$a6
  db    $01,$57,$f3,$0f,$b2,$09,$01,$50,$3c,$0a,$61,$aa,$01,$d7,$3c,$0a
  db    $01,$a0,$7a,$0a,$71,$ad,$7a,$0a,$7b,$ad,$51,$66,$01,$70,$06,$0c
  db    $01,$70,$07,$40,$77,$ad,$a1,$3e,$01,$d7,$01,$70,$03,$40,$e1,$63
  db    $01,$c0,$14,$0c,$73,$ad,$01,$c0,$14,$0c,$01,$2c,$01,$ad,$07,$00
  db    $db,$d6,$24,$09,$01,$70,$f9,$8f,$c1,$2f,$a1,$6e,$01,$d7,$b6,$0b
  db    $01,$c0,$21,$61,$e9,$cf,$01,$c0,$21,$61,$ed,$cf,$01,$c0,$22,$09
  db    $00,$f0,$aa,$04,$01,$2c,$92,$09,$90,$09,$6e,$0c,$51,$66,$22,$09
  db    $04,$f0,$aa,$04,$01,$60,$dd,$cd,$31,$36,$f1,$4f,$fd,$c1,$3d,$36
  db    $92,$09,$90,$09,$7c,$0c,$13,$c0,$78,$0c,$01,$c0,$3f,$c0,$78,$0c
  db    $01,$c0,$01,$60,$0f,$40,$d1,$a6,$01,$70,$b6,$0b,$78,$0c,$7f,$ad
  db    $79,$ad,$ef,$0f,$c1,$22,$01,$76,$b6,$0b,$7f,$ad,$71,$ad,$b2,$09
  db    $a2,$0c,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$76,$0a,$05,$40
  db    $0d,$c0,$01,$12,$5f,$c0,$c1,$12,$52,$15,$0e,$0c,$7b,$ad,$01,$60
  db    $05,$40,$d8,$0c,$03,$00,$01,$20,$01,$70,$ca,$0c,$78,$0c,$01,$c0
  db    $d8,$0c,$a9,$0f,$01,$60,$3c,$0a,$07,$40,$59,$c0,$78,$0c,$e1,$63
  db    $d8,$0c,$99,$0f,$01,$60,$de,$09,$01,$12,$d8,$09,$01,$c0,$61,$a6
  db    $01,$50,$e4,$09,$7c,$0c,$19,$6c,$32,$0a,$d1,$a6,$13,$7c,$32,$0a
  db    $ac,$09,$28,$0a,$4d,$40,$0f,$6c,$32,$0a,$d1,$a6,$01,$70,$fd,$c0
  db    $32,$0a,$ac,$09,$1b,$40,$01,$20,$e6,$09,$13,$40,$e6,$09,$01,$80
  db    $e4,$09,$0f,$c0,$6e,$0c,$3f,$c0,$6e,$0c,$0f,$c0,$6e,$0c,$21,$00
  db    $e6,$09,$a1,$76,$64,$0a,$17,$40,$01,$60,$6e,$0c,$d1,$a6,$01,$70
  db    $e6,$09,$01,$12,$b2,$0a,$e6,$09,$01,$e0,$e4,$09,$03,$00,$01,$20
  db    $a3,$0f,$01,$2f,$e6,$09,$25,$0f,$92,$09,$90,$09,$0e,$0d,$e0,$09
  db    $01,$c0,$da,$09,$e0,$09,$a6,$09,$b6,$0b,$01,$c0,$e0,$09,$07,$40
  db    $e0,$09,$01,$80,$de,$09,$01,$c0,$ff,$ac,$f9,$ec,$01,$fc,$ff,$ac
  db    $01,$80,$f9,$cf,$01,$fc,$01,$60,$b6,$0b,$0d,$c0,$31,$36,$eb,$12
  db    $2d,$b7,$01,$60,$b6,$0b,$0d,$6c,$3b,$36,$01,$d7,$a4,$0a,$a4,$0a
  db    $a4,$0a,$e1,$12,$c1,$12,$fc,$09,$c8,$09,$51,$66,$f7,$cf,$0b,$40
  db    $f6,$09,$ef,$cf,$73,$ab,$df,$cf,$05,$00,$61,$26,$01,$50,$01,$c0
  db    $fc,$09,$c8,$09,$dd,$cd,$f7,$cf,$e1,$6c,$32,$0a,$05,$40,$73,$ad
  db    $01,$c0,$71,$ad,$f6,$09,$ef,$cf,$73,$ab,$7d,$ad,$22,$09,$fe,$09
  db    $e1,$cf,$a1,$12,$21,$b7,$22,$09,$e2,$0d,$27,$0c,$92,$09,$8e,$09
  db    $00,$00,$be,$09,$0e,$0e,$c1,$12,$be,$09,$01,$12,$bc,$09,$01,$c0
  db    $be,$09,$73,$a9,$e1,$cf,$f1,$0f,$be,$09,$b2,$0a,$df,$cf,$e9,$0f
  db    $d9,$ec,$3d,$36,$51,$66,$cc,$09,$12,$0e,$df,$cf,$31,$36,$05,$40
  db    $d3,$c1,$28,$0e,$01,$c0,$be,$09,$cc,$09,$df,$cf,$20,$0e,$e3,$cf
  db    $d2,$09,$01,$c0,$e3,$6c,$32,$0a,$09,$40,$01,$20,$22,$09,$00,$10
  db    $01,$c0,$e1,$6c,$32,$0a,$07,$40,$01,$20,$ff,$c1,$01,$c0,$df,$cf
  db    $32,$0a,$05,$40,$1f,$c0,$03,$00,$df,$cf,$01,$c0,$ce,$09,$28,$0a
  db    $03,$40,$46,$0e,$d4,$09,$28,$0a,$0b,$40,$df,$6c,$31,$36,$05,$40
  db    $34,$0e,$46,$0e,$01,$60,$d4,$09,$54,$0e,$02,$0c,$ce,$09,$73,$ab
  db    $ac,$09,$ce,$09,$73,$a9,$d4,$09,$01,$80,$d2,$09,$e5,$6c,$32,$0a
  db    $d1,$a6,$0f,$7c,$32,$0a,$ac,$09,$d4,$09,$3c,$0a,$ac,$09,$71,$ad
  db    $17,$c0,$32,$0a,$ac,$09,$03,$40,$34,$0e,$01,$c0,$34,$0e,$62,$14
  db    $4f,$0f,$0b,$c0,$7c,$0e,$0b,$c0,$7c,$0e,$09,$c0,$9f,$0f,$01,$60
  db    $28,$0a,$07,$40,$01,$20,$d2,$0e,$01,$c0,$01,$6e,$28,$0a,$19,$40
  db    $ce,$09,$28,$0a,$d4,$09,$e3,$cf,$32,$0a,$ac,$09,$0b,$40,$01,$20
  db    $d2,$0e,$0f,$c0,$7c,$0e,$01,$c0,$22,$09,$22,$09,$cc,$0e,$11,$0f
  db    $ce,$09,$28,$0a,$03,$40,$46,$0e,$11,$6c,$64,$0a,$05,$40,$e1,$cf
  db    $03,$00,$df,$cf,$d4,$09,$71,$ad,$64,$0a,$05,$40,$34,$0e,$46,$0e
  db    $19,$6c,$64,$0a,$07,$40,$19,$c0,$a6,$09,$05,$00,$17,$c0,$a6,$09
  db    $d4,$09,$54,$0e,$01,$6a,$a4,$0a,$01,$80,$37,$36,$71,$12,$17,$c0
  db    $02,$0c,$ac,$09,$ce,$09,$73,$ab,$ac,$09,$ce,$09,$73,$a9,$d5,$0e
  db    $01,$a0,$a4,$0a,$01,$70,$54,$0e,$a4,$0a,$b2,$09,$a4,$0a,$f5,$cf
  db    $05,$40,$01,$20,$03,$00,$a6,$09,$01,$60,$3c,$0a,$05,$40,$19,$c0
  db    $03,$00,$17,$c0,$01,$12,$10,$0f,$01,$c0,$01,$a6,$17,$c0,$32,$0a
  db    $13,$40,$01,$26,$09,$40,$01,$67,$60,$0f,$df,$cf,$05,$00,$01,$72
  db    $e1,$cf,$01,$c0,$61,$72,$07,$40,$7c,$0e,$51,$66,$03,$00,$df,$2c
  db    $01,$c0,$73,$ad,$df,$6c,$32,$0a,$05,$40,$61,$26,$01,$50,$01,$c0
  db    $01,$80,$22,$09,$00,$10,$0e,$0c,$e3,$cf,$8a,$0f,$1c,$0a,$05,$40
  db    $b2,$0f,$01,$c0,$ff,$c1,$0e,$0c,$e1,$cf,$8a,$0f,$1c,$0a,$05,$40
  db    $b2,$0f,$01,$c0,$1f,$c0,$0e,$0c,$df,$cf,$8a,$0f,$1c,$0a,$05,$40
  db    $b2,$0f,$01,$c0,$17,$6c,$32,$0a,$05,$40,$e1,$2c,$01,$c0,$01,$60
  db    $05,$40,$7c,$0e,$03,$00,$01,$20,$5d,$66,$b1,$6a,$01,$72,$c0,$0f
  db    $71,$ad,$e1,$cf,$a1,$12,$01,$d7,$e1,$cf,$32,$0a,$ed,$4f,$01,$2c
  db    $01,$60,$22,$09,$00,$08,$01,$12,$22,$09,$00,$10,$f5,$cf,$3f,$0b
  db    $22,$09,$fe,$0f,$3f,$36,$d1,$a6,$b1,$7a,$01,$72,$22,$09,$00,$f0
  db    $31,$36,$61,$12,$df,$cf,$32,$0a,$07,$40,$01,$20,$22,$09,$01,$62
  db    $7b,$ad,$2d,$97,$34,$0e,$b1,$6a,$01,$72,$df,$cf,$31,$36,$13,$40
  db    $be,$09,$d1,$a6,$01,$70,$a6,$09,$e1,$cf,$a6,$09,$20,$10,$30,$10
  db    $01,$c0,$12,$0e,$7b,$ad,$2d,$97,$34,$0e,$71,$ad,$be,$09,$e1,$cf
  db    $01,$12,$a6,$09,$20,$10,$22,$09,$fe,$0f,$31,$36,$ac,$09,$df,$cf
  db    $ac,$09,$8d,$0d,$34,$0e,$be,$09,$22,$09,$01,$40,$83,$0d,$1b,$c0
  db    $7c,$0e,$34,$0e,$be,$09,$22,$09,$01,$80,$75,$0d,$34,$0e,$be,$09
  db    $51,$66,$6d,$0d,$34,$0e,$be,$09,$df,$cf,$20,$0e,$71,$ad,$54,$10
  db    $01,$c0,$34,$0e,$be,$09,$01,$c0,$34,$0e,$be,$09,$df,$cf,$20,$0e
  db    $be,$09,$7d,$ad,$22,$09,$00,$40,$9f,$0f,$54,$10,$22,$09,$00,$80
  db    $97,$0f,$51,$66,$93,$0f,$5d,$66,$22,$09,$2a,$09,$e1,$cf,$01,$12
  db    $0a,$10,$09,$c0,$7c,$0e,$34,$0e,$22,$09,$03,$40,$20,$0e,$be,$09
  db    $df,$cf,$20,$0e,$e1,$cf,$75,$0d,$ab,$0f,$e1,$cf,$7c,$0e,$1c,$0a
  db    $05,$40,$54,$10,$f9,$0f,$01,$c0,$34,$0e,$be,$09,$22,$09,$01,$40
  db    $20,$0e,$7d,$ad,$51,$66,$78,$10,$54,$10,$01,$c0,$22,$09,$72,$09
  db    $e1,$cf,$01,$12,$0a,$10,$34,$0e,$be,$09,$22,$09,$78,$09,$e1,$cf
  db    $01,$12,$c7,$0e,$22,$09,$7c,$09,$e1,$cf,$01,$12,$0a,$10,$22,$09
  db    $00,$80,$78,$10,$22,$09,$58,$09,$e1,$cf,$01,$12,$ad,$0e,$22,$09
  db    $80,$09,$e1,$cf,$01,$12,$0a,$10,$22,$09,$00,$80,$78,$10,$22,$09
  db    $58,$09,$e1,$cf,$01,$12,$93,$0e,$01,$a0,$be,$09,$51,$66,$28,$0e
  db    $7e,$0d,$0b,$40,$82,$0d,$a1,$76,$32,$0a,$28,$0a,$03,$00,$51,$66
  db    $09,$40,$82,$0d,$28,$0e,$8c,$0d,$e7,$0f,$8c,$0d,$be,$09,$d1,$a6
  db    $01,$70,$a6,$09,$01,$80,$71,$ad,$b2,$0a,$38,$0e,$c1,$72,$22,$09
  db    $b6,$0c,$cc,$0e,$43,$c0,$78,$11,$01,$c0,$7e,$0d,$0b,$40,$82,$0d
  db    $51,$c0,$32,$0a,$28,$0a,$03,$00,$51,$66,$05,$40,$8c,$0d,$eb,$0f
  db    $bb,$0b,$22,$09,$ba,$11,$24,$09,$01,$c0,$51,$66,$de,$09,$01,$c0
  db    $22,$09,$da,$11,$24,$09,$01,$c0,$17,$c0,$91,$0c,$c8,$09,$a6,$0d
  db    $db,$0c,$de,$0e,$01,$c0,$34,$0e,$38,$0e,$12,$0e,$ae,$0b,$01,$20
  db    $7e,$0b,$1a,$12,$14,$12,$be,$0a,$b4,$0b,$01,$e0,$c2,$09,$71,$ad
  db    $eb,$cf,$01,$c0,$c2,$09,$05,$ac,$01,$7c,$1f,$c0,$c8,$09,$e2,$0b
  db    $01,$c0,$b1,$7a,$c1,$72,$34,$0e,$be,$09,$ea,$09,$c8,$09,$f0,$09
  db    $01,$c0,$26,$12,$f6,$11,$a9,$0b,$ae,$0b,$d1,$2a,$01,$70,$c8,$09
  db    $01,$80,$01,$60,$c6,$09,$b2,$0a,$00,$12,$0f,$c0,$c8,$09,$e2,$0b
  db    $01,$c0,$26,$12,$38,$0e,$12,$0e,$38,$12,$85,$0b,$f8,$09,$01,$60
  db    $b6,$0b,$0d,$c0,$31,$36,$01,$12,$e3,$cf,$01,$12,$b6,$0b,$01,$c0
  db    $26,$12,$38,$0e,$12,$0e,$69,$0b,$df,$cf,$d7,$0f,$e1,$cf,$d3,$0f
  db    $17,$c0,$7c,$0e,$41,$0b,$26,$12,$f6,$11,$22,$09,$9c,$09,$3d,$0c
  db    $01,$70,$c8,$09,$a6,$0d,$0e,$0e,$a6,$09,$73,$a9,$01,$c0,$22,$09
  db    $90,$12,$29,$0c,$ae,$0b,$c8,$0d,$c5,$08,$a4,$12,$de,$0e,$01,$c0
  db    $2d,$61,$21,$61,$21,$61,$2d,$71,$73,$ab,$01,$ac,$b6,$12,$01,$02
  db    $03,$04,$05,$06,$07,$08,$09,$0a,$00,$00,$00,$00,$00,$00,$00,$0b
  db    $0c,$0d,$0e,$0f,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1a,$1b
  db    $1c,$1d,$1e,$1f,$20,$21,$22,$23,$24,$00,$00,$00,$00,$00,$00,$25
  db    $26,$27,$28,$29,$2a,$2b,$2c,$2d,$2e,$2f,$30,$31,$32,$33,$34,$35
  db    $36,$37,$38,$39,$3a,$3b,$3c,$3d,$3e,$ea,$01,$60,$7f,$c1,$f5,$cf
  db    $19,$40,$84,$0b,$30,$00,$7b,$00,$0d,$40,$5f,$c0,$a6,$09,$bc,$12
  db    $b6,$0b,$01,$80,$01,$c0,$db,$2c,$01,$c0,$03,$c1,$a6,$09,$01,$c0
  db    $f1,$ff,$f1,$7e,$01,$fc,$52,$15,$dd,$cd,$31,$36,$07,$40,$71,$ad
  db    $f2,$0b,$c1,$12,$01,$60,$0a,$13,$01,$60,$52,$15,$f5,$cf,$07,$40
  db    $73,$ad,$3e,$13,$01,$c0,$01,$26,$45,$c0,$32,$0a,$07,$40,$01,$20
  db    $46,$15,$5d,$66,$47,$c0,$32,$0a,$07,$40,$01,$20,$5e,$15,$5d,$66
  db    $30,$13,$01,$c0,$4e,$0c,$b6,$0a,$bd,$0f,$01,$60,$28,$0a,$03,$40
  db    $01,$ec,$71,$ad,$f1,$cf,$5b,$66,$01,$d7,$74,$13,$01,$60,$03,$40
  db    $5d,$66,$ef,$cf,$01,$80,$b6,$0b,$45,$6c,$32,$0a,$71,$ad,$47,$c0
  db    $32,$0a,$ac,$09,$ed,$63,$e8,$0b,$66,$15,$01,$60,$1b,$40,$d1,$a6
  db    $01,$70,$b6,$0b,$59,$c0,$32,$0a,$0f,$40,$01,$80,$7f,$ad,$71,$ad
  db    $7a,$13,$77,$ad,$a1,$3e,$c1,$d7,$7a,$13,$01,$c0,$dc,$0b,$a6,$13
  db    $70,$0b,$01,$c0,$dc,$0b,$a6,$13,$70,$0b,$de,$0e,$01,$c0,$b4,$12
  db    $cc,$13,$24,$09,$d4,$13,$cc,$0e,$01,$70,$de,$09,$01,$70,$d8,$09
  db    $01,$c0,$da,$09,$01,$a0,$e0,$09,$01,$a0,$22,$09,$e8,$13,$01,$a0
  db    $04,$0d,$b2,$0b,$09,$40,$fe,$09,$de,$13,$b8,$12,$f5,$0f,$01,$2c
  db    $01,$70,$f7,$0b,$01,$70,$5a,$0c,$f2,$13,$01,$c0,$26,$12,$f6,$11
  db    $22,$09,$10,$14,$cc,$0e,$b9,$09,$f6,$11,$22,$09,$14,$14,$cc,$0e
  db    $75,$c0,$78,$11,$01,$c0,$14,$14,$0a,$43,$41,$4c,$4c,$20,$54,$48
  db    $45,$4e,$20,$ea,$5c,$12,$1f,$6c,$64,$0a,$05,$40,$7c,$0e,$01,$c0
  db    $1f,$c0,$a6,$09,$10,$0f,$01,$c0,$22,$09,$44,$14,$db,$0d,$01,$c0
  db    $92,$09,$90,$09,$5e,$14,$73,$a9,$01,$c0,$9c,$09,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$c8,$09
  db    $e1,$cf,$f7,$cf,$01,$c0,$71,$ad,$c8,$09,$05,$c1,$f7,$cf,$73,$ad
  db    $01,$c0,$5b,$66,$01,$d7,$dd,$cb,$f7,$cf,$28,$0a,$05,$40,$ef,$cf
  db    $f5,$0f,$ef,$cf,$7d,$ad,$a4,$12,$67,$09,$86,$12,$01,$60,$20,$0e
  db    $17,$00,$01,$60,$0f,$40,$b2,$09,$96,$14,$01,$60,$28,$0a,$03,$40
  db    $48,$0b,$6e,$0b,$71,$ad,$20,$0e,$e9,$8f,$01,$20,$b6,$14,$90,$12
  db    $38,$0e,$01,$b0,$05,$00,$01,$b0,$20,$0e,$fb,$8f,$01,$20,$12,$0e
  db    $5e,$0a,$fc,$11,$2d,$bd,$e0,$14,$01,$00,$8e,$09,$20,$0e,$e0,$14
  db    $01,$00,$9c,$09,$20,$0e,$e0,$14,$01,$00,$90,$09,$20,$0e,$e0,$14
  db    $02,$00,$92,$09,$8e,$09,$20,$0e,$e0,$14,$02,$00,$92,$09,$90,$09
  db    $20,$0e,$e0,$14,$02,$00,$96,$09,$90,$09,$20,$0e,$e0,$14,$03,$00
  db    $9a,$09,$92,$09,$8e,$09,$20,$0e,$e0,$14,$03,$00,$9a,$09,$92,$09
  db    $90,$09,$20,$0e,$01,$bf,$01,$80,$01,$80,$fd,$c1,$3f,$36,$01,$e0
  db    $92,$09,$8e,$09,$0a,$00,$e0,$14,$01,$00,$44,$15,$20,$0e,$44,$15
  db    $10,$00,$44,$15,$0a,$00,$52,$15,$01,$da,$f3,$cf,$01,$70,$50,$15
  db    $01,$c0,$51,$66,$a1,$ad,$71,$d7,$1c,$0a,$0d,$40,$01,$a0,$14,$0a
  db    $b2,$0a,$79,$6e,$ed,$cf,$01,$2c,$c1,$22,$be,$09,$d1,$a6,$01,$70
  db    $72,$15,$85,$08,$be,$09,$e1,$cf,$a6,$09,$24,$09,$be,$09,$a6,$09
  db    $e9,$0f,$ae,$0b,$c8,$0d,$6e,$0b,$77,$ad,$01,$12,$a6,$09,$01,$c0
  db    $df,$cf,$a2,$15,$1c,$0a,$03,$40,$24,$09,$01,$c0,$e1,$cf,$a2,$15
  db    $1c,$0a,$03,$40,$24,$09,$01,$c0,$df,$cf,$a2,$15,$1c,$0a,$03,$40
  db    $cc,$0e,$01,$c0,$e1,$cf,$a2,$15,$1c,$0a,$03,$40,$cc,$0e,$01,$c0
  db    $a4,$12,$e1,$cf,$a1,$12,$2d,$97,$a4,$12,$e1,$cf,$01,$12,$de,$0e
  db    $22,$09,$66,$14,$d7,$08,$22,$09,$08,$f0,$aa,$04,$28,$0a,$01,$c0
  db    $22,$09,$0c,$f0,$aa,$04,$01,$c0,$22,$09,$14,$f0,$aa,$04,$28,$0a
  db    $01,$c0,$6a,$14,$e1,$cf,$a1,$12,$21,$97,$6a,$14,$73,$a9,$6a,$14
  db    $22,$09,$18,$f0,$aa,$04,$01,$2c,$96,$0b,$9f,$c0,$be,$0b,$08,$16
  db    $28,$0a,$52,$0b,$07,$6e,$6f,$20,$66,$69,$6c,$65,$12,$16,$51,$66
  db    $08,$16,$01,$2c,$96,$0b,$9f,$c0,$be,$0b,$f6,$15,$28,$0a,$52,$0b
  db    $07,$6e,$6f,$20,$66,$69,$6c,$65,$be,$09,$22,$09,$10,$f0,$aa,$04
  db    $01,$20,$be,$09,$e1,$cf,$01,$12,$be,$09,$73,$ab,$9f,$0b,$96,$0b
  db    $9f,$c0,$be,$0b,$f6,$15,$28,$0a,$52,$0b,$07,$6e,$6f,$20,$66,$69
  db    $6c,$65,$ff,$c3,$ff,$c1,$00,$16,$01,$6e,$05,$40,$f2,$13,$f3,$0f
  db    $67,$22,$01,$50,$de,$09,$01,$c0,$c8,$09,$01,$60,$b6,$0b,$15,$40
  db    $01,$66,$b6,$0b,$0d,$c0,$3b,$36,$eb,$d7,$01,$d7,$a2,$0c,$9c,$0c
  db    $b2,$0d,$e7,$0f,$01,$20,$96,$0c,$01,$c0,$b6,$0c,$03,$20,$4f,$6b
  db    $96,$0c,$b6,$0c,$04,$56,$4d,$3e,$20,$ea,$01,$c0,$92,$09,$90,$09
  db    $ba,$16,$34,$0e,$62,$15,$c6,$0d,$51,$66,$f6,$15,$01,$2c,$92,$09
  db    $90,$09,$d2,$16,$e0,$16,$ff,$c3,$ff,$c1,$7a,$0d,$f2,$13,$ce,$16
  db    $f5,$0f,$01,$c0,$c6,$0d,$be,$09,$e1,$cf,$01,$12,$be,$09,$73,$ab
  db    $0c,$12,$b6,$0c,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20,$6f,$6e
  db    $20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c,$65,$20
  db    $6f,$70,$73,$29,$96,$0c,$bd,$0f,$34,$0e,$22,$09,$25,$6e,$20,$0e
  db    $c6,$0d,$01,$c0,$9c,$0c,$dc,$0b,$a2,$0c,$9c,$0c,$a2,$0c,$96,$0c
  db    $b6,$0c,$04,$56,$4d,$3e,$20,$ea,$01,$c0,$44,$09,$16,$28,$45,$52
  db    $52,$56,$29,$34,$17,$14,$42,$49,$4f,$53,$aa,$04,$16,$43,$4f,$44
  db    $45,$3e,$60,$28,$17,$14,$43,$4f,$4c,$44,$f4,$16,$15,$46,$4f,$52
  db    $54,$48,$e4,$16,$15,$56,$49,$4e,$49,$54,$e0,$16,$16,$28,$49,$4e
  db    $49,$54,$29,$d2,$16,$13,$56,$4f,$4b,$ce,$16,$12,$4f,$4b,$ba,$16
  db    $15,$57,$4f,$52,$44,$53,$98,$16,$17,$49,$4e,$43,$4c,$55,$44,$45
  db    $74,$16,$14,$4c,$4f,$41,$44,$6e,$16,$15,$49,$4e,$43,$4c,$56,$4a
  db    $16,$15,$4c,$4f,$41,$44,$56,$44,$16,$14,$53,$41,$56,$45,$28,$16
  db    $16,$46,$57,$52,$49,$54,$45,$12,$16,$17,$46,$43,$52,$45,$41,$54
  db    $45,$08,$16,$17,$46,$41,$43,$43,$45,$50,$54,$00,$16,$15,$46,$4f
  db    $50,$45,$4e,$f6,$15,$13,$49,$53,$60,$e8,$15,$12,$49,$53,$e0,$15
  db    $13,$41,$54,$60,$d4,$15,$13,$54,$4f,$60,$c8,$15,$12,$41,$54,$bc
  db    $15,$12,$54,$4f,$b0,$15,$12,$4d,$54,$a2,$15,$14,$41,$52,$59,$2c
  db    $94,$15,$15,$43,$4c,$41,$52,$59,$8a,$15,$14,$46,$49,$4c,$4c,$74
  db    $15,$15,$45,$52,$41,$53,$45,$72,$15,$16,$28,$42,$41,$53,$45,$29
  db    $66,$15,$17,$44,$45,$43,$49,$4d,$41,$4c,$62,$15,$13,$48,$45,$58
  db    $5e,$15,$15,$42,$41,$53,$45,$44,$56,$15,$14,$42,$41,$53,$45,$52
  db    $15,$15,$42,$41,$53,$45,$21,$46,$15,$15,$56,$51,$55,$41,$4e,$38
  db    $15,$14,$51,$55,$41,$4e,$2c,$15,$15,$50,$4f,$49,$4e,$54,$22,$15
  db    $16,$56,$45,$43,$54,$4f,$52,$18,$15,$15,$56,$41,$4c,$55,$45,$0e
  db    $15,$15,$44,$45,$46,$45,$52,$06,$15,$13,$56,$41,$52,$fe,$14,$15
  db    $43,$4f,$4e,$53,$54,$f6,$14,$17,$43,$52,$45,$41,$54,$4f,$52,$ba
  db    $14,$12,$2c,$27,$b6,$14,$14,$3e,$45,$4e,$44,$a2,$14,$14,$4d,$54
  db    $44,$3f,$96,$14,$13,$3f,$58,$54,$8e,$14,$16,$54,$41,$52,$47,$45
  db    $54,$6a,$14,$13,$58,$4c,$54,$62,$14,$14,$4e,$4f,$4f,$50,$5e,$14
  db    $1b,$2d,$2f,$60,$44,$14,$1f,$1c,$21,$52,$2d,$60,$44,$14,$1e,$1b
  db    $2b,$2a,$60,$44,$14,$1d,$1d,$43,$40,$52,$2b,$60,$44,$14,$1c,$1d
  db    $43,$21,$52,$2b,$60,$44,$14,$1b,$1a,$4b,$60,$44,$14,$1a,$1d,$43
  db    $21,$52,$2d,$60,$44,$14,$19,$1f,$28,$46,$49,$4e,$44,$29,$60,$44
  db    $14,$18,$1b,$55,$3c,$60,$44,$14,$17,$1b,$45,$58,$60,$44,$14,$16
  db    $1b,$41,$21,$60,$44,$14,$15,$1b,$41,$40,$60,$44,$14,$14,$1e,$43
  db    $4d,$4f,$56,$45,$60,$44,$14,$13,$1f,$43,$4d,$4f,$56,$45,$3e,$60
  db    $44,$14,$12,$1e,$28,$4d,$45,$4d,$3d,$60,$44,$14,$11,$1f,$28,$50
  db    $41,$52,$53,$29,$60,$44,$14,$10,$1e,$52,$44,$52,$4f,$50,$60,$44
  db    $14,$0f,$1b,$31,$2b,$60,$44,$14,$0e,$1b,$58,$52,$60,$44,$14,$0d
  db    $1b,$28,$58,$60,$44,$14,$0c,$1c,$40,$52,$2b,$60,$44,$14,$0b,$1b
  db    $3e,$52,$60,$44,$14,$0a,$1c,$21,$52,$2b,$60,$44,$14,$09,$1d,$28
  db    $49,$46,$2d,$60,$44,$14,$08,$1b,$52,$3e,$60,$44,$14,$07,$1c,$44
  db    $55,$50,$60,$44,$14,$06,$1c,$58,$4f,$52,$60,$44,$14,$05,$1c,$28
  db    $49,$46,$60,$44,$14,$04,$1d,$4e,$41,$4e,$44,$60,$44,$14,$03,$1d
  db    $44,$52,$4f,$50,$60,$44,$14,$02,$1c,$2b,$32,$2f,$60,$44,$14,$01
  db    $1b,$28,$3e,$60,$44,$14,$00,$16,$4f,$50,$43,$4f,$44,$45,$58,$14
  db    $13,$28,$4f,$50,$44,$14,$16,$54,$57,$49,$43,$45,$60,$36,$14,$12
  db    $4d,$3a,$28,$14,$12,$4e,$3a,$1c,$14,$15,$44,$4f,$54,$58,$54,$14
  db    $14,$15,$44,$4f,$4e,$49,$42,$10,$14,$16,$28,$45,$56,$41,$4c,$29
  db    $02,$14,$14,$45,$56,$41,$4c,$f2,$13,$16,$4e,$55,$4d,$42,$45,$52
  db    $a6,$13,$14,$3e,$44,$49,$47,$0a,$13,$15,$40,$45,$58,$45,$43,$b8
  db    $12,$15,$28,$42,$41,$52,$59,$b6,$12,$15,$28,$57,$41,$52,$59,$b4
  db    $12,$15,$28,$4c,$41,$52,$59,$b2,$12,$15,$43,$45,$4c,$4c,$53,$b0
  db    $12,$14,$5b,$27,$5d,$60,$aa,$12,$11,$27,$a4,$12,$16,$44,$4f,$45
  db    $53,$3e,$60,$9e,$12,$17,$28,$44,$4f,$45,$53,$3e,$29,$90,$12,$16
  db    $43,$52,$45,$41,$54,$45,$86,$12,$12,$3b,$60,$80,$12,$15,$4d,$54
  db    $44,$32,$3a,$7c,$12,$15,$4d,$54,$44,$31,$3a,$78,$12,$14,$4d,$54
  db    $44,$3a,$32,$12,$14,$4d,$54,$44,$3e,$70,$12,$14,$4d,$54,$44,$40
  db    $5c,$12,$14,$4d,$54,$44,$4e,$52,$12,$12,$3d,$4d,$38,$12,$11,$3a
  db    $32,$12,$15,$53,$41,$56,$45,$48,$26,$12,$15,$44,$4f,$43,$4f,$4e
  db    $22,$12,$12,$21,$2d,$16,$12,$15,$3e,$44,$49,$43,$54,$14,$12,$14
  db    $3e,$4d,$45,$4d,$0e,$12,$13,$53,$3e,$54,$0c,$12,$14,$4c,$22,$3e
  db    $54,$08,$12,$14,$28,$3d,$3a,$29,$00,$12,$12,$3d,$3a,$fc,$11,$12
  db    $3d,$48,$f6,$11,$12,$3a,$60,$f6,$11,$17,$4c,$49,$54,$45,$52,$41
  db    $60,$f2,$11,$17,$52,$45,$43,$55,$52,$53,$60,$ec,$11,$15,$45,$58
  db    $49,$54,$60,$e8,$11,$12,$5c,$60,$e0,$11,$11,$5c,$da,$11,$12,$28
  db    $60,$d2,$11,$11,$28,$ba,$11,$13,$2e,$22,$60,$ae,$11,$14,$2c,$53
  db    $54,$52,$78,$11,$16,$2b,$4c,$4f,$4f,$50,$60,$5e,$11,$15,$4c,$4f
  db    $4f,$50,$60,$44,$11,$13,$44,$4f,$60,$2c,$11,$17,$52,$45,$50,$45
  db    $41,$54,$60,$24,$11,$16,$57,$48,$49,$4c,$45,$60,$18,$11,$16,$43
  db    $41,$53,$45,$3b,$60,$0a,$11,$16,$45,$4e,$44,$4f,$46,$60,$08,$11
  db    $13,$4f,$46,$60,$e8,$10,$15,$43,$41,$53,$45,$60,$e6,$10,$16,$41
  db    $47,$41,$49,$4e,$60,$e2,$10,$16,$4e,$45,$58,$54,$2d,$60,$da,$10
  db    $16,$55,$4e,$54,$49,$4c,$60,$d4,$10,$15,$46,$4f,$52,$2d,$60,$c8
  db    $10,$16,$42,$45,$47,$49,$4e,$60,$c2,$10,$15,$45,$4c,$53,$45,$60
  db    $b4,$10,$15,$43,$41,$4c,$4c,$60,$ac,$10,$14,$2d,$49,$46,$60,$9e
  db    $10,$13,$49,$46,$60,$94,$10,$13,$3c,$42,$52,$78,$10,$15,$53,$57
  db    $41,$50,$21,$74,$10,$15,$54,$48,$45,$4e,$60,$54,$10,$14,$3f,$46
  db    $41,$52,$20,$10,$17,$49,$4e,$4c,$49,$4e,$45,$2c,$0a,$10,$14,$45
  db    $53,$43,$2c,$10,$0f,$14,$4c,$49,$54,$2c,$de,$0e,$15,$43,$41,$4c
  db    $4c,$2c,$cc,$0e,$13,$4f,$50,$2c,$7c,$0e,$15,$41,$4c,$49,$47,$4e
  db    $38,$0e,$15,$43,$4c,$4f,$53,$45,$34,$0e,$17,$41,$4c,$49,$47,$4e
  db    $45,$44,$30,$0e,$12,$43,$2c,$28,$0e,$11,$2c,$20,$0e,$15,$41,$4c
  db    $4c,$4f,$54,$18,$0e,$14,$48,$45,$52,$45,$12,$0e,$14,$48,$4f,$46
  db    $53,$0e,$0e,$17,$43,$4f,$4d,$50,$49,$4c,$49,$fc,$0d,$15,$46,$49
  db    $4e,$44,$43,$e2,$0d,$12,$3e,$2c,$e0,$0d,$14,$46,$49,$4e,$44,$c8
  db    $0d,$13,$2c,$3c,$60,$c6,$0d,$15,$4e,$45,$58,$54,$45,$b2,$0d,$13
  db    $3e,$58,$54,$a6,$0d,$14,$44,$45,$43,$42,$9e,$0d,$14,$49,$4e,$43
  db    $42,$98,$0d,$13,$2b,$49,$4e,$8c,$0d,$12,$43,$48,$82,$0d,$14,$4d
  db    $4f,$52,$45,$7e,$0d,$16,$41,$43,$43,$45,$50,$54,$7a,$0d,$14,$41
  db    $43,$43,$45,$0e,$0d,$14,$3e,$54,$49,$42,$04,$0d,$11,$2e,$f4,$0c
  db    $12,$55,$2e,$f0,$0c,$14,$55,$44,$4f,$54,$d8,$0c,$17,$44,$49,$47
  db    $49,$54,$3e,$43,$ca,$0c,$14,$28,$2e,$22,$29,$b6,$0c,$14,$54,$59
  db    $50,$45,$a2,$0c,$15,$53,$50,$41,$43,$45,$9c,$0c,$12,$43,$52,$96
  db    $0c,$13,$4b,$45,$59,$92,$0c,$14,$42,$4b,$45,$59,$7c,$0c,$14,$45
  db    $4d,$49,$54,$78,$0c,$15,$42,$45,$4d,$49,$54,$6e,$0c,$15,$4d,$4f
  db    $56,$45,$57,$68,$0c,$15,$4d,$45,$4d,$43,$3d,$64,$0c,$15,$4d,$45
  db    $4d,$57,$3d,$62,$0c,$15,$43,$4f,$55,$4e,$54,$5a,$0c,$16,$54,$49
  db    $4d,$45,$53,$7c,$4e,$0c,$15,$54,$49,$4d,$45,$53,$4c,$0c,$13,$4d
  db    $4f,$44,$48,$0c,$11,$2f,$42,$0c,$14,$2f,$4d,$4f,$44,$14,$0c,$15
  db    $55,$2f,$4d,$4f,$44,$0e,$0c,$16,$55,$4d,$2f,$4d,$4f,$44,$06,$0c
  db    $11,$2a,$02,$0c,$13,$55,$4d,$2a,$f8,$0b,$12,$42,$2a,$f2,$0b,$13
  db    $28,$41,$29,$e8,$0b,$13,$2b,$43,$21,$e2,$0b,$14,$54,$4f,$4b,$4e
  db    $dc,$0b,$12,$21,$2b,$da,$0b,$14,$53,$3e,$22,$21,$c8,$0b,$15,$50
  db    $41,$52,$53,$3c,$be,$0b,$14,$57,$4f,$52,$44,$bc,$0b,$12,$43,$40
  db    $b6,$0b,$15,$44,$55,$50,$43,$40,$b4,$0b,$15,$54,$4f,$4b,$45,$4e
  db    $b2,$0b,$16,$54,$4f,$4b,$45,$4e,$3f,$ae,$0b,$15,$50,$41,$52,$53
  db    $45,$9a,$0b,$12,$42,$4c,$96,$0b,$16,$57,$49,$54,$48,$49,$4e,$88
  db    $0b,$16,$28,$3c,$3d,$2e,$3c,$3f,$86,$0b,$17,$28,$44,$3c,$3d,$2e
  db    $3c,$3f,$84,$0b,$15,$44,$52,$4f,$50,$7c,$80,$0b,$15,$52,$48,$4f
  db    $4f,$4b,$7e,$0b,$15,$3f,$53,$4b,$49,$50,$76,$0b,$16,$41,$42,$4f
  db    $52,$54,$3f,$70,$0b,$17,$41,$42,$4f,$52,$54,$3f,$5a,$6e,$0b,$15
  db    $45,$52,$52,$4f,$52,$5c,$0b,$13,$28,$52,$2e,$52,$0b,$14,$55,$4e
  db    $44,$4f,$48,$0b,$14,$45,$52,$52,$56,$44,$0b,$14,$54,$42,$55,$46
  db    $be,$0a,$14,$43,$40,$41,$2b,$b6,$0a,$12,$43,$21,$b2,$0a,$12,$2b
  db    $21,$aa,$0a,$13,$55,$32,$2f,$a4,$0a,$12,$32,$2a,$a2,$0a,$13,$32
  db    $2a,$60,$a0,$0a,$13,$4d,$41,$58,$92,$0a,$13,$4d,$49,$4e,$84,$0a
  db    $13,$41,$42,$53,$7a,$0a,$11,$3e,$76,$0a,$11,$3c,$64,$0a,$11,$21
  db    $6e,$09,$11,$40,$68,$09,$13,$4e,$45,$47,$54,$09,$12,$31,$2d,$60
  db    $0a,$12,$32,$2d,$5e,$0a,$11,$2b,$4a,$09,$13,$41,$4e,$44,$46,$09
  db    $16,$49,$4e,$56,$45,$52,$54,$42,$09,$14,$2d,$52,$4f,$54,$38,$09
  db    $13,$52,$4f,$54,$32,$09,$14,$4f,$56,$45,$52,$2c,$09,$14,$53,$57
  db    $41,$50,$28,$09,$16,$43,$4d,$4f,$56,$45,$3e,$5a,$0a,$15,$43,$4d
  db    $4f,$56,$45,$56,$0a,$12,$55,$3c,$52,$0a,$12,$31,$2b,$50,$0a,$13
  db    $2b,$32,$2f,$4e,$0a,$13,$58,$4f,$52,$4c,$0a,$14,$4e,$41,$4e,$44
  db    $4a,$0a,$14,$44,$52,$4f,$50,$48,$0a,$13,$44,$55,$50,$46,$0a,$12
  db    $30,$3c,$3c,$0a,$12,$3c,$3e,$36,$0a,$11,$3d,$32,$0a,$12,$30,$3d
  db    $28,$0a,$16,$4e,$45,$47,$41,$54,$45,$26,$0a,$17,$4e,$45,$47,$41
  db    $54,$45,$60,$24,$0a,$14,$3f,$44,$55,$50,$1c,$0a,$15,$32,$44,$52
  db    $4f,$50,$1a,$0a,$16,$32,$44,$52,$4f,$50,$60,$18,$0a,$14,$54,$55
  db    $43,$4b,$14,$0a,$13,$4e,$49,$50,$10,$0a,$14,$4e,$49,$50,$60,$0e
  db    $0a,$14,$54,$4f,$4b,$4c,$0a,$0a,$14,$54,$4f,$4b,$41,$04,$0a,$15
  db    $46,$4f,$55,$4e,$44,$fe,$09,$12,$46,$45,$f8,$09,$17,$53,$41,$56
  db    $45,$4c,$41,$54,$f2,$09,$16,$53,$41,$56,$45,$44,$50,$ec,$09,$14
  db    $23,$54,$49,$42,$e6,$09,$14,$4c,$54,$49,$42,$e0,$09,$14,$45,$54
  db    $49,$42,$da,$09,$14,$53,$4c,$4f,$54,$d4,$09,$15,$43,$45,$4c,$4c
  db    $50,$ce,$09,$11,$54,$c8,$09,$12,$58,$54,$c2,$09,$11,$48,$be,$09
  db    $12,$58,$48,$b8,$09,$14,$32,$44,$55,$50,$b2,$09,$12,$4f,$52,$ac
  db    $09,$11,$2d,$a6,$09,$11,$49,$a2,$09,$11,$4a,$9e,$09,$15,$44,$4f
  db    $56,$41,$52,$9c,$09,$1d,$41,$54,$41,$44,$52,$9a,$09,$02,$1f,$53
  db    $45,$54,$50,$4f,$49,$4e,$96,$09,$01,$1d,$54,$4f,$53,$45,$54,$92
  db    $09,$01,$16,$54,$4f,$47,$45,$54,$58,$90,$09,$15,$54,$4f,$47,$45
  db    $54,$8e,$09,$16,$28,$49,$44,$4f,$29,$60,$8a,$09,$17,$28,$2b,$4c
  db    $4f,$4f,$50,$60,$80,$09,$17,$28,$4c,$4f,$4f,$50,$29,$60,$7c,$09
  db    $15,$28,$4c,$50,$29,$60,$78,$09,$15,$28,$44,$4f,$29,$60,$72,$09
  db    $12,$21,$60,$6c,$09,$12,$40,$60,$66,$09,$17,$52,$32,$53,$4b,$49
  db    $50,$60,$60,$09,$16,$52,$53,$4b,$49,$50,$60,$5c,$09,$17,$52,$32
  db    $44,$52,$4f,$50,$60,$58,$09,$14,$4e,$45,$47,$60,$52,$09,$13,$31
  db    $2d,$60,$4c,$09,$12,$2b,$60,$48,$09,$14,$41,$4e,$44,$60,$44,$09
  db    $17,$49,$4e,$56,$45,$52,$54,$60,$40,$09,$13,$52,$40,$60,$3c,$09
  db    $15,$2d,$52,$4f,$54,$60,$36,$09,$14,$52,$4f,$54,$60,$30,$09,$15
  db    $4f,$56,$45,$52,$60,$2a,$09,$15,$53,$57,$41,$50,$60,$26,$09,$17
  db    $45,$58,$45,$43,$55,$54,$45,$24,$09,$13,$4c,$49,$54,$22,$09,$00
