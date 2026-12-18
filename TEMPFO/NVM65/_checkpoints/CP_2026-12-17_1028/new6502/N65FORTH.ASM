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
            ; r.hi: 0 = no skip; 1..254 = skip k entries; $FF = compile search: "name`" then "name",
            ;       f = 1 / 3 / 2 (the newest entry is skipped: the name being defined is not visible)
            ; r.lo: 0 = by name (s = [len][chars]); 1..2 = s itself is the key (xt);
            ;       3..4 = s + one more cell from the stack (xt + MTD); >= 5 = s points to the key;
            ;       bit 7 = only entries with SSSSS = n
            ; r.hi - cnt_hi <> 0  search after name {1 = byte; 2 = xt; else s points to target} or
            ; sssss = 3 for: { ($82 = xt + MTD),
            ;  ($81 = byte spetial for reverse engineering (6502,8086) using black board method 
            ;     , for debug purpose)}
            ; r.lo - cnt_lo <> 0  skip cnt_lo names, search then
            ;  {0 = normal search(for exec); ($81 = for compile) }
            ; A register: after the name (found) / the terminating 0 (not found)
            ;   entry [ssssslll][name][xt:2] (SSSSS = bytes after the name:
            ;  2 = xt; 3 = xt + MTD, , byte spetial , ...)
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
  jsr fl_lp
  jmp to_res

x_find:
  tsx
  jsr  get3           ; cnt = r, dst = t, src = s; y=0
  txs
fl_skip:
  lda  cnt_hi         ; k за прескачане < 255
  beq  fl_lpz
  dec  cnt_hi
  lda  (dst_lo),y     ; y = 0 
  beq  fl_noz
  tax                 ; x = [SSSSS LLL]
  jsr  tonext
  lda  cnt_hi
  cmp  #254
  beq  fl_tofcomp
  jmp  fl_skip

an_main:            ; 
  sta   cnt_lo
  pha
  lda   src_lo
  sta   tmph
  lda   src_hi
  sta   tmph2
  pla
  cmp   #5
  bcs   no_targ
  cmp   #3
  bcc   only_src
  pla
  sta   cl_lo
  pla
  sta   cl_hi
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
  jmp to_res

fl_tofcomp:
  jsr fl_fcomp
to_res:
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

fl_fcomp:
  sty  cnt_hi     ; pure name search
  sty  cnt_lo     ; only name search
  lda  dst_hi
  pha
  lda  dst_lo
  pha
  lda  (src_lo),y
  tax
  inx
  txa
  sta  (src_lo),y
  jsr fl_lp
  ldy #0
  lda  (src_lo),y
  tax
  dex
  txa
  sta  (src_lo),y
  bcs  fl_found
  pla
  sta  dst_lo
  pla
  sta  dst_hi
  jsr fl_lp
  ldx #1              ; флаг = X*2+C: 3 намерено / 2 не е
  rts
fl_found:
  pla
  pla
fl_yes:               ; намерено (h се взема от dst в to_res)
  ldx  #0
  sec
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
  jmp  fl_yes

fl_no:
  ldx #0
  clc
  rts

an_next:
  txa
  jsr  tonext
an_lp:                ; aftername
  ldy  #0
  lda  (dst_lo),y
  beq  fl_no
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
  jmp  fl_yes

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
  bcc   tonext1
  inc   dst_hi
tonext1:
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
; Forth image  $08CE-$1FCF (5890 bytes): code $08CE-$16B5, glued dictionary $16B6-$1FCF
; COLD moves the dictionary to $76E8-$7FFF (grows DOWN from $8000); free memory starts at $16B6
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $60,$16,$01,$bc,$01,$ac,$90,$13,$7d,$ad,$90,$13,$d1,$a6,$01,$7c
  db    $90,$13,$d1,$aa,$7d,$7d,$90,$13,$a1,$ad,$7d,$d7,$90,$13,$ad,$76
  db    $90,$13,$c1,$63,$90,$13,$3d,$36,$90,$13,$c1,$12,$90,$13,$01,$80
  db    $01,$c0,$90,$13,$01,$80,$c1,$63,$90,$13,$c1,$f2,$90,$13,$c1,$b2
  db    $90,$13,$33,$bb,$01,$c0,$90,$13,$73,$ab,$01,$c0,$90,$13,$73,$a9
  db    $01,$c0,$90,$13,$7b,$ad,$01,$ac,$c1,$bf,$ad,$bf,$91,$b2,$01,$fc
  db    $71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf,$01,$c0,$36,$09,$01,$c0
  db    $01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a
  db    $c1,$d7,$56,$09,$f3,$cf,$2a,$09,$26,$09,$b6,$16,$60,$09,$f3,$cf
  db    $2a,$09,$26,$09,$00,$80,$2a,$09,$26,$09,$00,$00,$2a,$09,$26,$09
  db    $00,$00,$2a,$09,$26,$09,$00,$00,$2a,$09,$26,$09,$00,$00,$2a,$09
  db    $26,$09,$00,$00,$2a,$09,$26,$09,$00,$00,$2a,$09,$26,$09,$00,$00
  db    $2a,$09,$26,$09,$00,$00,$2e,$09,$28,$09,$00,$00,$2a,$09,$26,$09
  db    $00,$00,$2a,$09,$26,$09,$00,$00,$90,$13,$73,$ad,$01,$c0,$7b,$ad
  db    $7d,$6d,$90,$13,$c1,$22,$01,$60,$03,$40,$01,$60,$01,$c0,$90,$13
  db    $ed,$63,$05,$40,$51,$66,$03,$00,$59,$66,$01,$c0,$01,$50,$f3,$0f
  db    $01,$50,$c0,$09,$ed,$0f,$d0,$08,$00,$80,$31,$36,$c0,$09,$e3,$0f
  db    $01,$6c,$01,$2c,$01,$3c,$01,$5c,$01,$1c,$01,$ec,$f5,$cf,$01,$c0
  db    $ed,$cf,$01,$c0,$eb,$cf,$01,$c0,$01,$80,$01,$80,$01,$c0,$d0,$08
  db    $00,$80,$d1,$5a,$01,$70,$d0,$08,$00,$80,$d1,$5a,$f5,$7c,$01,$c0
  db    $71,$ad,$eb,$0f,$01,$60,$d4,$09,$03,$40,$e1,$63,$01,$c0,$4a,$09
  db    $fc,$09,$05,$40,$01,$20,$03,$00,$73,$ad,$01,$c0,$4a,$09,$fc,$09
  db    $05,$40,$73,$ad,$03,$00,$01,$20,$01,$c0,$90,$13,$2d,$61,$51,$66
  db    $d1,$1a,$c1,$72,$a1,$6a,$21,$b7,$7b,$12,$2d,$97,$fd,$ac,$01,$fc
  db    $ef,$cf,$ff,$ac,$f1,$7c,$01,$c0,$34,$09,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$2a,$09,$28,$09
  db    $a0,$16,$84,$09,$54,$09,$8a,$09,$5e,$09,$01,$c0,$ff,$cf,$71,$ad
  db    $0f,$40,$d1,$7a,$01,$70,$ac,$0d,$03,$40,$e0,$0a,$dc,$0a,$50,$16
  db    $2f,$71,$d9,$cf,$3b,$36,$01,$c0,$c0,$09,$ea,$0a,$01,$3f,$01,$c0
  db    $01,$60,$03,$40,$01,$c0,$c1,$b2,$ad,$bd,$f3,$cf,$01,$2c,$01,$60
  db    $01,$bb,$d1,$a6,$01,$70,$3e,$09,$01,$a0,$3e,$09,$f5,$7c,$01,$c0
  db    $3f,$c0,$01,$c0,$72,$09,$78,$09,$3e,$09,$78,$09,$e7,$cf,$76,$09
  db    $4a,$09,$a0,$09,$9a,$09,$01,$c0,$16,$0b,$06,$0b,$52,$0b,$01,$60
  db    $ff,$ac,$01,$fc,$2e,$0b,$0d,$c0,$01,$a0,$32,$0b,$01,$70,$1c,$0a
  db    $56,$0a,$a7,$6a,$fd,$cf,$01,$d7,$ed,$cf,$01,$70,$18,$0b,$71,$ad
  db    $bf,$c0,$71,$ad,$7d,$a9,$9c,$09,$a2,$09,$01,$c0,$ff,$ac,$c9,$12
  db    $01,$fc,$ef,$cf,$01,$da,$f3,$cf,$f1,$7c,$01,$c0,$80,$0b,$18,$0b
  db    $be,$14,$f1,$cf,$51,$66,$1f,$c0,$03,$c0,$01,$c0,$90,$0b,$01,$2c
  db    $f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$61,$a6,$01,$57,$f3,$0f,$4a,$09
  db    $01,$50,$d4,$09,$61,$aa,$01,$d7,$d4,$09,$01,$a0,$12,$0a,$71,$ad
  db    $12,$0a,$7b,$ad,$51,$66,$01,$70,$9e,$0b,$01,$70,$07,$40,$77,$ad
  db    $a1,$3e,$01,$d7,$01,$70,$03,$40,$e1,$63,$01,$c0,$ac,$0b,$73,$ad
  db    $01,$c0,$ac,$0b,$01,$2c,$01,$ad,$07,$00,$db,$d6,$d2,$08,$01,$70
  db    $f9,$8f,$c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$4a,$09,$01,$50,$07,$40
  db    $a7,$aa,$01,$65,$05,$00,$a1,$22,$db,$cf,$01,$c0,$a1,$6e,$01,$d7
  db    $4e,$0b,$01,$c0,$21,$61,$e9,$cf,$01,$c0,$21,$61,$ed,$cf,$01,$c0
  db    $d0,$08,$00,$f0,$9c,$04,$01,$2c,$2a,$09,$28,$09,$1e,$0c,$51,$66
  db    $d0,$08,$04,$f0,$9c,$04,$01,$60,$dd,$cd,$31,$36,$f1,$4f,$fd,$c1
  db    $3d,$36,$2a,$09,$28,$09,$2c,$0c,$13,$c0,$28,$0c,$01,$c0,$3f,$c0
  db    $28,$0c,$01,$c0,$01,$60,$0f,$40,$d1,$a6,$01,$70,$4e,$0b,$28,$0c
  db    $7f,$ad,$79,$ad,$ef,$0f,$c1,$22,$01,$76,$4e,$0b,$7f,$ad,$71,$ad
  db    $4a,$09,$52,$0c,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$0e,$0a
  db    $05,$40,$0d,$c0,$01,$12,$5f,$c0,$c1,$12,$be,$14,$a6,$0b,$7b,$ad
  db    $01,$60,$05,$40,$88,$0c,$03,$00,$01,$20,$01,$70,$7a,$0c,$28,$0c
  db    $01,$c0,$88,$0c,$a9,$0f,$01,$60,$d4,$09,$07,$40,$59,$c0,$28,$0c
  db    $e1,$63,$88,$0c,$99,$0f,$01,$60,$76,$09,$01,$12,$70,$09,$01,$c0
  db    $61,$a6,$01,$50,$7c,$09,$2c,$0c,$19,$6c,$ca,$09,$d1,$a6,$13,$7c
  db    $ca,$09,$44,$09,$c0,$09,$4d,$40,$0f,$6c,$ca,$09,$d1,$a6,$01,$70
  db    $fd,$c0,$ca,$09,$44,$09,$1b,$40,$01,$20,$7e,$09,$13,$40,$7e,$09
  db    $01,$80,$7c,$09,$0f,$c0,$1e,$0c,$3f,$c0,$1e,$0c,$0f,$c0,$1e,$0c
  db    $21,$00,$7e,$09,$a1,$76,$fc,$09,$17,$40,$01,$60,$1e,$0c,$d1,$a6
  db    $01,$70,$7e,$09,$01,$12,$4a,$0a,$7e,$09,$01,$e0,$7c,$09,$03,$00
  db    $01,$20,$a3,$0f,$01,$2f,$7e,$09,$25,$0f,$2a,$09,$28,$09,$be,$0c
  db    $78,$09,$01,$c0,$72,$09,$78,$09,$3e,$09,$4e,$0b,$01,$c0,$78,$09
  db    $07,$40,$78,$09,$01,$80,$76,$09,$01,$c0,$ff,$ac,$f9,$ec,$01,$fc
  db    $ff,$ac,$01,$80,$f9,$cf,$01,$fc,$01,$60,$4e,$0b,$0d,$c0,$31,$36
  db    $eb,$12,$2d,$b7,$01,$60,$4e,$0b,$0d,$6c,$3b,$36,$01,$d7,$3c,$0a
  db    $3c,$0a,$3c,$0a,$e1,$12,$c1,$12,$94,$09,$60,$09,$51,$66,$f7,$cf
  db    $0b,$40,$8e,$09,$ef,$cf,$73,$ab,$df,$cf,$05,$00,$61,$26,$01,$50
  db    $01,$c0,$94,$09,$60,$09,$dd,$cd,$f7,$cf,$e1,$6c,$ca,$09,$05,$40
  db    $73,$ad,$01,$c0,$71,$ad,$8e,$09,$ef,$cf,$73,$ab,$7d,$ad,$d0,$08
  db    $96,$09,$e1,$cf,$a1,$12,$21,$b7,$d0,$08,$92,$0d,$0f,$0c,$2a,$09
  db    $26,$09,$00,$00,$56,$09,$be,$0d,$c1,$12,$56,$09,$01,$12,$54,$09
  db    $01,$c0,$56,$09,$73,$a9,$e1,$cf,$f1,$0f,$56,$09,$4a,$0a,$df,$cf
  db    $e9,$0f,$d9,$ec,$3d,$36,$51,$66,$64,$09,$c2,$0d,$df,$cf,$31,$36
  db    $05,$40,$d3,$c1,$d8,$0d,$01,$c0,$56,$09,$64,$09,$df,$cf,$d0,$0d
  db    $e3,$cf,$6a,$09,$01,$c0,$e3,$6c,$ca,$09,$09,$40,$01,$20,$d0,$08
  db    $00,$10,$01,$c0,$e1,$6c,$ca,$09,$07,$40,$01,$20,$ff,$c1,$01,$c0
  db    $df,$cf,$ca,$09,$05,$40,$1f,$c0,$03,$00,$df,$cf,$01,$c0,$66,$09
  db    $c0,$09,$03,$40,$f6,$0d,$6c,$09,$c0,$09,$0b,$40,$df,$6c,$31,$36
  db    $05,$40,$e4,$0d,$f6,$0d,$01,$60,$6c,$09,$04,$0e,$9a,$0b,$66,$09
  db    $73,$ab,$44,$09,$66,$09,$73,$a9,$6c,$09,$01,$80,$6a,$09,$e5,$6c
  db    $ca,$09,$d1,$a6,$0f,$7c,$ca,$09,$44,$09,$6c,$09,$d4,$09,$44,$09
  db    $71,$ad,$17,$c0,$ca,$09,$44,$09,$03,$40,$e4,$0d,$01,$c0,$e4,$0d
  db    $e2,$13,$4f,$0f,$0b,$c0,$2c,$0e,$0b,$c0,$2c,$0e,$09,$c0,$9f,$0f
  db    $01,$60,$c0,$09,$07,$40,$01,$20,$82,$0e,$01,$c0,$01,$6e,$c0,$09
  db    $19,$40,$66,$09,$c0,$09,$6c,$09,$e3,$cf,$ca,$09,$44,$09,$0b,$40
  db    $01,$20,$82,$0e,$0f,$c0,$2c,$0e,$01,$c0,$d0,$08,$d0,$08,$7c,$0e
  db    $11,$0f,$66,$09,$c0,$09,$03,$40,$f6,$0d,$11,$6c,$fc,$09,$05,$40
  db    $e1,$cf,$03,$00,$df,$cf,$6c,$09,$71,$ad,$fc,$09,$05,$40,$e4,$0d
  db    $f6,$0d,$19,$6c,$fc,$09,$07,$40,$19,$c0,$3e,$09,$05,$00,$17,$c0
  db    $3e,$09,$6c,$09,$04,$0e,$01,$6a,$3c,$0a,$01,$80,$37,$36,$71,$12
  db    $17,$c0,$9a,$0b,$44,$09,$66,$09,$73,$ab,$44,$09,$66,$09,$73,$a9
  db    $d5,$0e,$01,$a0,$3c,$0a,$01,$70,$04,$0e,$3c,$0a,$4a,$09,$3c,$0a
  db    $f5,$cf,$05,$40,$01,$20,$03,$00,$3e,$09,$01,$60,$d4,$09,$05,$40
  db    $19,$c0,$03,$00,$17,$c0,$01,$12,$c0,$0e,$01,$c0,$01,$a6,$17,$c0
  db    $ca,$09,$13,$40,$01,$26,$09,$40,$01,$67,$10,$0f,$df,$cf,$05,$00
  db    $01,$72,$e1,$cf,$01,$c0,$61,$72,$07,$40,$2c,$0e,$51,$66,$03,$00
  db    $df,$2c,$01,$c0,$73,$ad,$df,$6c,$ca,$09,$05,$40,$61,$26,$01,$50
  db    $01,$c0,$01,$80,$d0,$08,$00,$10,$a6,$0b,$e3,$cf,$3a,$0f,$b4,$09
  db    $05,$40,$62,$0f,$01,$c0,$ff,$c1,$a6,$0b,$e1,$cf,$3a,$0f,$b4,$09
  db    $05,$40,$62,$0f,$01,$c0,$1f,$c0,$a6,$0b,$df,$cf,$3a,$0f,$b4,$09
  db    $05,$40,$62,$0f,$01,$c0,$17,$6c,$ca,$09,$05,$40,$e1,$2c,$01,$c0
  db    $01,$60,$05,$40,$2c,$0e,$03,$00,$01,$20,$5d,$66,$b1,$6a,$01,$72
  db    $70,$0f,$71,$ad,$e1,$cf,$a1,$12,$01,$d7,$e1,$cf,$ca,$09,$ed,$4f
  db    $01,$2c,$01,$60,$d0,$08,$00,$08,$01,$12,$d0,$08,$00,$10,$f5,$cf
  db    $27,$0b,$d0,$08,$fe,$0f,$3f,$36,$d1,$a6,$b1,$7a,$01,$72,$d0,$08
  db    $00,$f0,$31,$36,$61,$12,$df,$cf,$ca,$09,$07,$40,$01,$20,$d0,$08
  db    $01,$62,$7b,$ad,$2d,$97,$e4,$0d,$b1,$6a,$01,$72,$df,$cf,$31,$36
  db    $13,$40,$56,$09,$d1,$a6,$01,$70,$3e,$09,$e1,$cf,$3e,$09,$d0,$0f
  db    $e0,$0f,$01,$c0,$c2,$0d,$7b,$ad,$2d,$97,$e4,$0d,$71,$ad,$56,$09
  db    $e1,$cf,$01,$12,$3e,$09,$d0,$0f,$d0,$08,$fe,$0f,$31,$36,$44,$09
  db    $df,$cf,$44,$09,$8d,$0d,$e4,$0d,$56,$09,$d0,$08,$01,$40,$83,$0d
  db    $1b,$c0,$2c,$0e,$e4,$0d,$56,$09,$d0,$08,$01,$80,$75,$0d,$e4,$0d
  db    $56,$09,$51,$66,$6d,$0d,$e4,$0d,$56,$09,$df,$cf,$d0,$0d,$71,$ad
  db    $04,$10,$01,$c0,$e4,$0d,$56,$09,$01,$c0,$e4,$0d,$56,$09,$df,$cf
  db    $d0,$0d,$56,$09,$7d,$ad,$d0,$08,$00,$40,$9f,$0f,$04,$10,$d0,$08
  db    $00,$80,$97,$0f,$51,$66,$93,$0f,$5d,$66,$d0,$08,$d8,$08,$e1,$cf
  db    $01,$12,$ba,$0f,$09,$c0,$2c,$0e,$e4,$0d,$d0,$08,$03,$40,$d0,$0d
  db    $56,$09,$df,$cf,$d0,$0d,$e1,$cf,$75,$0d,$ab,$0f,$e1,$cf,$2c,$0e
  db    $b4,$09,$05,$40,$04,$10,$f9,$0f,$01,$c0,$e4,$0d,$56,$09,$d0,$08
  db    $01,$40,$d0,$0d,$7d,$ad,$51,$66,$28,$10,$04,$10,$01,$c0,$d0,$08
  db    $20,$09,$e1,$cf,$01,$12,$ba,$0f,$e4,$0d,$56,$09,$01,$c0,$d0,$08
  db    $f2,$0b,$7c,$0e,$d0,$08,$00,$40,$31,$0f,$01,$a0,$56,$09,$51,$66
  db    $d8,$0d,$2e,$0d,$0b,$40,$32,$0d,$a1,$76,$ca,$09,$c0,$09,$03,$00
  db    $51,$66,$09,$40,$32,$0d,$d8,$0d,$3c,$0d,$e7,$0f,$3c,$0d,$56,$09
  db    $d1,$a6,$01,$70,$3e,$09,$01,$80,$71,$ad,$4a,$0a,$e8,$0d,$c1,$72
  db    $d0,$08,$66,$0c,$7c,$0e,$43,$c0,$f8,$10,$01,$c0,$2e,$0d,$0b,$40
  db    $32,$0d,$51,$c0,$ca,$09,$c0,$09,$03,$00,$51,$66,$05,$40,$3c,$0d
  db    $eb,$0f,$eb,$0b,$d0,$08,$3a,$11,$d2,$08,$01,$c0,$51,$66,$76,$09
  db    $01,$c0,$d0,$08,$5a,$11,$d2,$08,$01,$c0,$17,$c0,$c1,$0c,$60,$09
  db    $56,$0d,$0b,$0d,$8e,$0e,$01,$c0,$e4,$0d,$e8,$0d,$c2,$0d,$46,$0b
  db    $01,$20,$16,$0b,$9a,$11,$94,$11,$56,$0a,$4c,$0b,$01,$e0,$5a,$09
  db    $71,$ad,$eb,$cf,$01,$c0,$5a,$09,$05,$ac,$01,$7c,$1f,$c0,$60,$09
  db    $7a,$0b,$01,$c0,$b1,$7a,$c1,$72,$e4,$0d,$56,$09,$82,$09,$60,$09
  db    $88,$09,$01,$c0,$a6,$11,$76,$11,$d9,$0b,$46,$0b,$d1,$2a,$01,$70
  db    $60,$09,$01,$80,$01,$60,$5e,$09,$4a,$0a,$80,$11,$0f,$c0,$60,$09
  db    $7a,$0b,$01,$c0,$a6,$11,$e8,$0d,$c2,$0d,$b8,$11,$b5,$0b,$90,$09
  db    $01,$60,$4e,$0b,$0d,$c0,$31,$36,$01,$12,$e3,$cf,$01,$12,$4e,$0b
  db    $01,$c0,$a6,$11,$e8,$0d,$c2,$0d,$99,$0b,$df,$cf,$d7,$0f,$e1,$cf
  db    $d3,$0f,$17,$c0,$2c,$0e,$71,$0b,$a6,$11,$76,$11,$d0,$08,$34,$09
  db    $6d,$0c,$01,$70,$60,$09,$56,$0d,$be,$0d,$3e,$09,$73,$a9,$01,$c0
  db    $d0,$08,$10,$12,$59,$0c,$46,$0b,$78,$0d,$dd,$08,$24,$12,$8e,$0e
  db    $01,$c0,$2d,$61,$21,$61,$21,$61,$2d,$71,$73,$ab,$01,$ac,$36,$12
  db    $01,$02,$03,$04,$05,$06,$07,$08,$09,$0a,$00,$00,$00,$00,$00,$00
  db    $00,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$13,$14,$15,$16,$17,$18,$19
  db    $1a,$1b,$1c,$1d,$1e,$1f,$20,$21,$22,$23,$24,$00,$00,$00,$00,$00
  db    $00,$25,$26,$27,$28,$29,$2a,$2b,$2c,$2d,$2e,$2f,$30,$31,$32,$33
  db    $34,$35,$36,$37,$38,$39,$3a,$3b,$3c,$3d,$3e,$ea,$01,$60,$7f,$c1
  db    $f5,$cf,$19,$40,$1c,$0b,$30,$00,$7b,$00,$0d,$40,$5f,$c0,$3e,$09
  db    $3c,$12,$4e,$0b,$01,$80,$01,$c0,$db,$2c,$01,$c0,$03,$c1,$3e,$09
  db    $01,$c0,$f1,$ff,$f1,$7e,$01,$fc,$be,$14,$dd,$cd,$31,$36,$07,$40
  db    $71,$ad,$8a,$0b,$c1,$12,$01,$60,$8a,$12,$01,$60,$be,$14,$f5,$cf
  db    $07,$40,$73,$ad,$be,$12,$01,$c0,$01,$26,$45,$c0,$ca,$09,$07,$40
  db    $01,$20,$b2,$14,$5d,$66,$47,$c0,$ca,$09,$07,$40,$01,$20,$ca,$14
  db    $5d,$66,$b0,$12,$01,$c0,$e6,$0b,$4e,$0a,$bd,$0f,$01,$60,$c0,$09
  db    $03,$40,$01,$ec,$71,$ad,$f1,$cf,$5b,$66,$01,$d7,$f4,$12,$01,$60
  db    $03,$40,$5d,$66,$ef,$cf,$01,$80,$4e,$0b,$45,$6c,$ca,$09,$71,$ad
  db    $47,$c0,$ca,$09,$44,$09,$ed,$63,$80,$0b,$d2,$14,$01,$60,$1b,$40
  db    $d1,$a6,$01,$70,$4e,$0b,$59,$c0,$ca,$09,$0f,$40,$01,$80,$7f,$ad
  db    $71,$ad,$fa,$12,$77,$ad,$a1,$3e,$c1,$d7,$fa,$12,$01,$c0,$74,$0b
  db    $26,$13,$08,$0b,$01,$c0,$74,$0b,$26,$13,$08,$0b,$8e,$0e,$01,$c0
  db    $34,$12,$4c,$13,$d2,$08,$54,$13,$7c,$0e,$01,$70,$76,$09,$01,$70
  db    $70,$09,$01,$c0,$72,$09,$01,$a0,$78,$09,$01,$a0,$d0,$08,$68,$13
  db    $01,$a0,$b4,$0c,$4a,$0b,$09,$40,$96,$09,$5e,$13,$38,$12,$f5,$0f
  db    $01,$2c,$01,$70,$27,$0c,$01,$70,$0a,$0c,$72,$13,$01,$c0,$a6,$11
  db    $76,$11,$d0,$08,$90,$13,$7c,$0e,$e9,$09,$76,$11,$d0,$08,$94,$13
  db    $7c,$0e,$75,$c0,$f8,$10,$01,$c0,$94,$13,$0a,$43,$41,$4c,$4c,$20
  db    $54,$48,$45,$4e,$20,$ea,$dc,$11,$1f,$6c,$fc,$09,$05,$40,$2c,$0e
  db    $01,$c0,$1f,$c0,$3e,$09,$c0,$0e,$01,$c0,$d0,$08,$c4,$13,$db,$0d
  db    $01,$c0,$2a,$09,$28,$09,$de,$13,$73,$a9,$01,$c0,$34,$09,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $60,$09,$e1,$cf,$f7,$cf,$01,$c0,$71,$ad,$60,$09,$05,$c1,$f7,$cf
  db    $73,$ad,$01,$c0,$24,$12,$ab,$09,$06,$12,$01,$60,$d0,$0d,$17,$00
  db    $01,$60,$0f,$40,$4a,$09,$16,$14,$01,$60,$c0,$09,$03,$40,$e0,$0a
  db    $06,$0b,$71,$ad,$d0,$0d,$e9,$8f,$01,$20,$22,$14,$10,$12,$e8,$0d
  db    $01,$b0,$05,$00,$01,$b0,$d0,$0d,$fb,$8f,$01,$20,$c2,$0d,$f6,$09
  db    $7c,$11,$2d,$bd,$4c,$14,$01,$00,$26,$09,$d0,$0d,$4c,$14,$01,$00
  db    $34,$09,$d0,$0d,$4c,$14,$01,$00,$28,$09,$d0,$0d,$4c,$14,$02,$00
  db    $2a,$09,$26,$09,$d0,$0d,$4c,$14,$02,$00,$2a,$09,$28,$09,$d0,$0d
  db    $4c,$14,$02,$00,$2e,$09,$28,$09,$d0,$0d,$4c,$14,$03,$00,$32,$09
  db    $2a,$09,$26,$09,$d0,$0d,$4c,$14,$03,$00,$32,$09,$2a,$09,$28,$09
  db    $d0,$0d,$01,$bf,$01,$80,$01,$80,$fd,$c1,$3f,$36,$01,$e0,$2a,$09
  db    $26,$09,$0a,$00,$4c,$14,$01,$00,$b0,$14,$d0,$0d,$b0,$14,$10,$00
  db    $b0,$14,$0a,$00,$be,$14,$01,$da,$f3,$cf,$01,$70,$bc,$14,$01,$c0
  db    $51,$66,$a1,$ad,$71,$d7,$b4,$09,$0d,$40,$01,$a0,$ac,$09,$4a,$0a
  db    $79,$6e,$ed,$cf,$01,$2c,$c1,$22,$56,$09,$d1,$a6,$01,$70,$de,$14
  db    $c9,$08,$56,$09,$e1,$cf,$3e,$09,$d2,$08,$56,$09,$3e,$09,$e9,$0f
  db    $46,$0b,$78,$0d,$06,$0b,$77,$ad,$01,$12,$3e,$09,$01,$c0,$df,$cf
  db    $0e,$15,$b4,$09,$03,$40,$d2,$08,$01,$c0,$e1,$cf,$0e,$15,$b4,$09
  db    $03,$40,$d2,$08,$01,$c0,$df,$cf,$0e,$15,$b4,$09,$03,$40,$7c,$0e
  db    $01,$c0,$e1,$cf,$0e,$15,$b4,$09,$03,$40,$7c,$0e,$01,$c0,$24,$12
  db    $e1,$cf,$a1,$12,$2d,$97,$24,$12,$e1,$cf,$01,$12,$8e,$0e,$d0,$08
  db    $e6,$13,$1b,$09,$d0,$08,$08,$f0,$9c,$04,$c0,$09,$01,$c0,$d0,$08
  db    $0c,$f0,$9c,$04,$01,$c0,$d0,$08,$14,$f0,$9c,$04,$c0,$09,$01,$c0
  db    $ea,$13,$e1,$cf,$a1,$12,$21,$97,$ea,$13,$73,$a9,$ea,$13,$d0,$08
  db    $18,$f0,$9c,$04,$01,$2c,$2e,$0b,$9f,$c0,$56,$0b,$74,$15,$c0,$09
  db    $ea,$0a,$07,$6e,$6f,$20,$66,$69,$6c,$65,$7e,$15,$51,$66,$74,$15
  db    $01,$2c,$2e,$0b,$9f,$c0,$56,$0b,$62,$15,$c0,$09,$ea,$0a,$07,$6e
  db    $6f,$20,$66,$69,$6c,$65,$56,$09,$d0,$08,$10,$f0,$9c,$04,$01,$20
  db    $56,$09,$e1,$cf,$01,$12,$56,$09,$73,$ab,$b3,$0b,$2e,$0b,$9f,$c0
  db    $56,$0b,$62,$15,$c0,$09,$ea,$0a,$07,$6e,$6f,$20,$66,$69,$6c,$65
  db    $ff,$c3,$ff,$c1,$6c,$15,$01,$6e,$05,$40,$72,$13,$f3,$0f,$67,$22
  db    $01,$50,$76,$09,$01,$c0,$60,$09,$01,$60,$4e,$0b,$15,$40,$01,$66
  db    $4e,$0b,$0d,$c0,$3b,$36,$eb,$d7,$01,$d7,$52,$0c,$4c,$0c,$62,$0d
  db    $e7,$0f,$01,$20,$46,$0c,$01,$c0,$66,$0c,$03,$20,$4f,$6b,$46,$0c
  db    $66,$0c,$04,$56,$4d,$3e,$20,$ea,$01,$c0,$2a,$09,$28,$09,$26,$16
  db    $e4,$0d,$ce,$14,$76,$0d,$51,$66,$62,$15,$01,$2c,$2a,$09,$28,$09
  db    $3e,$16,$4c,$16,$ff,$c3,$ff,$c1,$2a,$0d,$72,$13,$3a,$16,$f5,$0f
  db    $01,$c0,$76,$0d,$56,$09,$e1,$cf,$01,$12,$56,$09,$73,$ab,$8c,$11
  db    $66,$0c,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20,$6f,$6e,$20,$4e
  db    $56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c,$65,$20,$6f,$70
  db    $73,$29,$46,$0c,$bd,$0f,$e4,$0d,$d0,$08,$25,$6e,$d0,$0d,$76,$0d
  db    $01,$c0,$4c,$0c,$74,$0b,$52,$0c,$4c,$0c,$52,$0c,$46,$0c,$66,$0c
  db    $04,$56,$4d,$3e,$20,$ea,$01,$c0,$18,$09,$16,$28,$45,$52,$52,$56
  db    $29,$a0,$16,$14,$42,$49,$4f,$53,$9c,$04,$16,$43,$4f,$44,$45,$3e
  db    $60,$94,$16,$14,$43,$4f,$4c,$44,$60,$16,$15,$46,$4f,$52,$54,$48
  db    $50,$16,$15,$56,$49,$4e,$49,$54,$4c,$16,$16,$28,$49,$4e,$49,$54
  db    $29,$3e,$16,$13,$56,$4f,$4b,$3a,$16,$12,$4f,$4b,$26,$16,$15,$57
  db    $4f,$52,$44,$53,$04,$16,$17,$49,$4e,$43,$4c,$55,$44,$45,$e0,$15
  db    $14,$4c,$4f,$41,$44,$da,$15,$15,$49,$4e,$43,$4c,$56,$b6,$15,$15
  db    $4c,$4f,$41,$44,$56,$b0,$15,$14,$53,$41,$56,$45,$94,$15,$16,$46
  db    $57,$52,$49,$54,$45,$7e,$15,$17,$46,$43,$52,$45,$41,$54,$45,$74
  db    $15,$17,$46,$41,$43,$43,$45,$50,$54,$6c,$15,$15,$46,$4f,$50,$45
  db    $4e,$62,$15,$13,$49,$53,$60,$54,$15,$12,$49,$53,$4c,$15,$13,$41
  db    $54,$60,$40,$15,$13,$54,$4f,$60,$34,$15,$12,$41,$54,$28,$15,$12
  db    $54,$4f,$1c,$15,$12,$4d,$54,$0e,$15,$14,$41,$52,$59,$2c,$00,$15
  db    $15,$43,$4c,$41,$52,$59,$f6,$14,$14,$46,$49,$4c,$4c,$e0,$14,$15
  db    $45,$52,$41,$53,$45,$de,$14,$16,$28,$42,$41,$53,$45,$29,$d2,$14
  db    $17,$44,$45,$43,$49,$4d,$41,$4c,$ce,$14,$13,$48,$45,$58,$ca,$14
  db    $15,$42,$41,$53,$45,$44,$c2,$14,$14,$42,$41,$53,$45,$be,$14,$15
  db    $42,$41,$53,$45,$21,$b2,$14,$15,$56,$51,$55,$41,$4e,$a4,$14,$14
  db    $51,$55,$41,$4e,$98,$14,$15,$50,$4f,$49,$4e,$54,$8e,$14,$16,$56
  db    $45,$43,$54,$4f,$52,$84,$14,$15,$56,$41,$4c,$55,$45,$7a,$14,$15
  db    $44,$45,$46,$45,$52,$72,$14,$13,$56,$41,$52,$6a,$14,$15,$43,$4f
  db    $4e,$53,$54,$62,$14,$17,$43,$52,$45,$41,$54,$4f,$52,$26,$14,$12
  db    $2c,$27,$22,$14,$14,$4d,$54,$44,$3f,$16,$14,$13,$3f,$58,$54,$0e
  db    $14,$16,$54,$41,$52,$47,$45,$54,$ea,$13,$13,$58,$4c,$54,$e2,$13
  db    $14,$4e,$4f,$4f,$50,$de,$13,$1b,$2d,$2f,$60,$c4,$13,$1f,$1c,$21
  db    $52,$2d,$60,$c4,$13,$1e,$1b,$2b,$2a,$60,$c4,$13,$1d,$1d,$43,$40
  db    $52,$2b,$60,$c4,$13,$1c,$1d,$43,$21,$52,$2b,$60,$c4,$13,$1b,$1a
  db    $4b,$60,$c4,$13,$1a,$1d,$43,$21,$52,$2d,$60,$c4,$13,$19,$1f,$28
  db    $46,$49,$4e,$44,$29,$60,$c4,$13,$18,$1b,$55,$3c,$60,$c4,$13,$17
  db    $1b,$45,$58,$60,$c4,$13,$16,$1b,$41,$21,$60,$c4,$13,$15,$1b,$41
  db    $40,$60,$c4,$13,$14,$1e,$43,$4d,$4f,$56,$45,$60,$c4,$13,$13,$1f
  db    $43,$4d,$4f,$56,$45,$3e,$60,$c4,$13,$12,$1e,$28,$4d,$45,$4d,$3d
  db    $60,$c4,$13,$11,$1f,$28,$50,$41,$52,$53,$29,$60,$c4,$13,$10,$1e
  db    $52,$44,$52,$4f,$50,$60,$c4,$13,$0f,$1b,$31,$2b,$60,$c4,$13,$0e
  db    $1b,$58,$52,$60,$c4,$13,$0d,$1b,$28,$58,$60,$c4,$13,$0c,$1c,$40
  db    $52,$2b,$60,$c4,$13,$0b,$1b,$3e,$52,$60,$c4,$13,$0a,$1c,$21,$52
  db    $2b,$60,$c4,$13,$09,$1d,$28,$49,$46,$2d,$60,$c4,$13,$08,$1b,$52
  db    $3e,$60,$c4,$13,$07,$1c,$44,$55,$50,$60,$c4,$13,$06,$1c,$58,$4f
  db    $52,$60,$c4,$13,$05,$1c,$28,$49,$46,$60,$c4,$13,$04,$1d,$4e,$41
  db    $4e,$44,$60,$c4,$13,$03,$1d,$44,$52,$4f,$50,$60,$c4,$13,$02,$1c
  db    $2b,$32,$2f,$60,$c4,$13,$01,$1b,$28,$3e,$60,$c4,$13,$00,$16,$4f
  db    $50,$43,$4f,$44,$45,$d8,$13,$13,$28,$4f,$50,$c4,$13,$16,$54,$57
  db    $49,$43,$45,$60,$b6,$13,$12,$4d,$3a,$a8,$13,$12,$4e,$3a,$9c,$13
  db    $15,$44,$4f,$54,$58,$54,$94,$13,$15,$44,$4f,$4e,$49,$42,$90,$13
  db    $16,$28,$45,$56,$41,$4c,$29,$82,$13,$14,$45,$56,$41,$4c,$72,$13
  db    $16,$4e,$55,$4d,$42,$45,$52,$26,$13,$14,$3e,$44,$49,$47,$8a,$12
  db    $15,$40,$45,$58,$45,$43,$38,$12,$15,$28,$42,$41,$52,$59,$36,$12
  db    $15,$28,$57,$41,$52,$59,$34,$12,$15,$28,$4c,$41,$52,$59,$32,$12
  db    $15,$43,$45,$4c,$4c,$53,$30,$12,$14,$5b,$27,$5d,$60,$2a,$12,$11
  db    $27,$24,$12,$16,$44,$4f,$45,$53,$3e,$60,$1e,$12,$17,$28,$44,$4f
  db    $45,$53,$3e,$29,$10,$12,$16,$43,$52,$45,$41,$54,$45,$06,$12,$12
  db    $3b,$60,$00,$12,$15,$4d,$54,$44,$32,$3a,$fc,$11,$15,$4d,$54,$44
  db    $31,$3a,$f8,$11,$14,$4d,$54,$44,$3a,$b2,$11,$14,$4d,$54,$44,$3e
  db    $f0,$11,$14,$4d,$54,$44,$40,$dc,$11,$14,$4d,$54,$44,$4e,$d2,$11
  db    $12,$3d,$4d,$b8,$11,$11,$3a,$b2,$11,$15,$53,$41,$56,$45,$48,$a6
  db    $11,$15,$44,$4f,$43,$4f,$4e,$a2,$11,$12,$21,$2d,$96,$11,$15,$3e
  db    $44,$49,$43,$54,$94,$11,$14,$3e,$4d,$45,$4d,$8e,$11,$13,$53,$3e
  db    $54,$8c,$11,$14,$4c,$22,$3e,$54,$88,$11,$14,$28,$3d,$3a,$29,$80
  db    $11,$12,$3d,$3a,$7c,$11,$12,$3d,$48,$76,$11,$12,$3a,$60,$76,$11
  db    $17,$4c,$49,$54,$45,$52,$41,$60,$72,$11,$17,$52,$45,$43,$55,$52
  db    $53,$60,$6c,$11,$15,$45,$58,$49,$54,$60,$68,$11,$12,$5c,$60,$60
  db    $11,$11,$5c,$5a,$11,$12,$28,$60,$52,$11,$11,$28,$3a,$11,$13,$2e
  db    $22,$60,$2e,$11,$14,$2c,$53,$54,$52,$f8,$10,$15,$4c,$4f,$4f,$50
  db    $60,$ec,$10,$13,$44,$4f,$60,$dc,$10,$17,$52,$45,$50,$45,$41,$54
  db    $60,$d4,$10,$16,$57,$48,$49,$4c,$45,$60,$c8,$10,$16,$43,$41,$53
  db    $45,$3b,$60,$ba,$10,$16,$45,$4e,$44,$4f,$46,$60,$b8,$10,$13,$4f
  db    $46,$60,$98,$10,$15,$43,$41,$53,$45,$60,$96,$10,$16,$41,$47,$41
  db    $49,$4e,$60,$92,$10,$16,$4e,$45,$58,$54,$2d,$60,$8a,$10,$16,$55
  db    $4e,$54,$49,$4c,$60,$84,$10,$15,$46,$4f,$52,$2d,$60,$78,$10,$16
  db    $42,$45,$47,$49,$4e,$60,$72,$10,$15,$45,$4c,$53,$45,$60,$64,$10
  db    $15,$43,$41,$4c,$4c,$60,$5c,$10,$14,$2d,$49,$46,$60,$4e,$10,$13
  db    $49,$46,$60,$44,$10,$13,$3c,$42,$52,$28,$10,$15,$53,$57,$41,$50
  db    $21,$24,$10,$15,$54,$48,$45,$4e,$60,$04,$10,$14,$3f,$46,$41,$52
  db    $d0,$0f,$17,$49,$4e,$4c,$49,$4e,$45,$2c,$ba,$0f,$14,$45,$53,$43
  db    $2c,$c0,$0e,$14,$4c,$49,$54,$2c,$8e,$0e,$15,$43,$41,$4c,$4c,$2c
  db    $7c,$0e,$13,$4f,$50,$2c,$2c,$0e,$15,$41,$4c,$49,$47,$4e,$e8,$0d
  db    $15,$43,$4c,$4f,$53,$45,$e4,$0d,$17,$41,$4c,$49,$47,$4e,$45,$44
  db    $e0,$0d,$12,$43,$2c,$d8,$0d,$11,$2c,$d0,$0d,$15,$41,$4c,$4c,$4f
  db    $54,$c8,$0d,$14,$48,$45,$52,$45,$c2,$0d,$14,$48,$4f,$46,$53,$be
  db    $0d,$17,$43,$4f,$4d,$50,$49,$4c,$49,$ac,$0d,$15,$46,$49,$4e,$44
  db    $43,$92,$0d,$12,$3e,$2c,$90,$0d,$14,$46,$49,$4e,$44,$78,$0d,$13
  db    $2c,$3c,$60,$76,$0d,$15,$4e,$45,$58,$54,$45,$62,$0d,$13,$3e,$58
  db    $54,$56,$0d,$14,$44,$45,$43,$42,$4e,$0d,$14,$49,$4e,$43,$42,$48
  db    $0d,$13,$2b,$49,$4e,$3c,$0d,$12,$43,$48,$32,$0d,$14,$4d,$4f,$52
  db    $45,$2e,$0d,$16,$41,$43,$43,$45,$50,$54,$2a,$0d,$14,$41,$43,$43
  db    $45,$be,$0c,$14,$3e,$54,$49,$42,$b4,$0c,$11,$2e,$a4,$0c,$12,$55
  db    $2e,$a0,$0c,$14,$55,$44,$4f,$54,$88,$0c,$17,$44,$49,$47,$49,$54
  db    $3e,$43,$7a,$0c,$14,$28,$2e,$22,$29,$66,$0c,$14,$54,$59,$50,$45
  db    $52,$0c,$15,$53,$50,$41,$43,$45,$4c,$0c,$12,$43,$52,$46,$0c,$13
  db    $4b,$45,$59,$42,$0c,$14,$42,$4b,$45,$59,$2c,$0c,$14,$45,$4d,$49
  db    $54,$28,$0c,$15,$42,$45,$4d,$49,$54,$1e,$0c,$15,$4d,$4f,$56,$45
  db    $57,$18,$0c,$15,$4d,$45,$4d,$43,$3d,$14,$0c,$15,$4d,$45,$4d,$57
  db    $3d,$12,$0c,$15,$43,$4f,$55,$4e,$54,$0a,$0c,$16,$28,$4c,$4f,$4f
  db    $50,$29,$f2,$0b,$16,$54,$49,$4d,$45,$53,$7c,$e6,$0b,$15,$54,$49
  db    $4d,$45,$53,$e4,$0b,$13,$4d,$4f,$44,$e0,$0b,$11,$2f,$da,$0b,$14
  db    $2f,$4d,$4f,$44,$ac,$0b,$15,$55,$2f,$4d,$4f,$44,$a6,$0b,$16,$55
  db    $4d,$2f,$4d,$4f,$44,$9e,$0b,$11,$2a,$9a,$0b,$13,$55,$4d,$2a,$90
  db    $0b,$12,$42,$2a,$8a,$0b,$13,$28,$41,$29,$80,$0b,$13,$2b,$43,$21
  db    $7a,$0b,$14,$54,$4f,$4b,$4e,$74,$0b,$12,$21,$2b,$72,$0b,$14,$53
  db    $3e,$22,$21,$60,$0b,$15,$50,$41,$52,$53,$3c,$56,$0b,$14,$57,$4f
  db    $52,$44,$54,$0b,$12,$43,$40,$4e,$0b,$15,$44,$55,$50,$43,$40,$4c
  db    $0b,$15,$54,$4f,$4b,$45,$4e,$4a,$0b,$16,$54,$4f,$4b,$45,$4e,$3f
  db    $46,$0b,$15,$50,$41,$52,$53,$45,$32,$0b,$12,$42,$4c,$2e,$0b,$16
  db    $57,$49,$54,$48,$49,$4e,$20,$0b,$16,$28,$3c,$3d,$2e,$3c,$3f,$1e
  db    $0b,$17,$28,$44,$3c,$3d,$2e,$3c,$3f,$1c,$0b,$15,$44,$52,$4f,$50
  db    $7c,$18,$0b,$15,$52,$48,$4f,$4f,$4b,$16,$0b,$15,$3f,$53,$4b,$49
  db    $50,$0e,$0b,$16,$41,$42,$4f,$52,$54,$3f,$08,$0b,$17,$41,$42,$4f
  db    $52,$54,$3f,$5a,$06,$0b,$15,$45,$52,$52,$4f,$52,$f4,$0a,$13,$28
  db    $52,$2e,$ea,$0a,$14,$55,$4e,$44,$4f,$e0,$0a,$14,$45,$52,$52,$56
  db    $dc,$0a,$14,$54,$42,$55,$46,$56,$0a,$14,$43,$40,$41,$2b,$4e,$0a
  db    $12,$43,$21,$4a,$0a,$12,$2b,$21,$42,$0a,$13,$55,$32,$2f,$3c,$0a
  db    $12,$32,$2a,$3a,$0a,$13,$32,$2a,$60,$38,$0a,$13,$4d,$41,$58,$2a
  db    $0a,$13,$4d,$49,$4e,$1c,$0a,$13,$41,$42,$53,$12,$0a,$11,$3e,$0e
  db    $0a,$11,$3c,$fc,$09,$11,$21,$1c,$09,$11,$40,$16,$09,$13,$4e,$45
  db    $47,$02,$09,$12,$31,$2d,$f8,$09,$12,$32,$2d,$f6,$09,$11,$2b,$f8
  db    $08,$13,$41,$4e,$44,$f4,$08,$16,$49,$4e,$56,$45,$52,$54,$f0,$08
  db    $14,$2d,$52,$4f,$54,$e6,$08,$13,$52,$4f,$54,$e0,$08,$14,$4f,$56
  db    $45,$52,$da,$08,$14,$53,$57,$41,$50,$d6,$08,$16,$43,$4d,$4f,$56
  db    $45,$3e,$f2,$09,$15,$43,$4d,$4f,$56,$45,$ee,$09,$12,$55,$3c,$ea
  db    $09,$12,$31,$2b,$e8,$09,$13,$2b,$32,$2f,$e6,$09,$13,$58,$4f,$52
  db    $e4,$09,$14,$4e,$41,$4e,$44,$e2,$09,$14,$44,$52,$4f,$50,$e0,$09
  db    $13,$44,$55,$50,$de,$09,$12,$30,$3c,$d4,$09,$12,$3c,$3e,$ce,$09
  db    $11,$3d,$ca,$09,$12,$30,$3d,$c0,$09,$16,$4e,$45,$47,$41,$54,$45
  db    $be,$09,$17,$4e,$45,$47,$41,$54,$45,$60,$bc,$09,$14,$3f,$44,$55
  db    $50,$b4,$09,$15,$32,$44,$52,$4f,$50,$b2,$09,$16,$32,$44,$52,$4f
  db    $50,$60,$b0,$09,$14,$54,$55,$43,$4b,$ac,$09,$13,$4e,$49,$50,$a8
  db    $09,$14,$4e,$49,$50,$60,$a6,$09,$14,$54,$4f,$4b,$4c,$a2,$09,$14
  db    $54,$4f,$4b,$41,$9c,$09,$15,$46,$4f,$55,$4e,$44,$96,$09,$12,$46
  db    $45,$90,$09,$17,$53,$41,$56,$45,$4c,$41,$54,$8a,$09,$16,$53,$41
  db    $56,$45,$44,$50,$84,$09,$14,$23,$54,$49,$42,$7e,$09,$14,$4c,$54
  db    $49,$42,$78,$09,$14,$45,$54,$49,$42,$72,$09,$14,$53,$4c,$4f,$54
  db    $6c,$09,$15,$43,$45,$4c,$4c,$50,$66,$09,$11,$54,$60,$09,$12,$58
  db    $54,$5a,$09,$11,$48,$56,$09,$12,$58,$48,$50,$09,$14,$32,$44,$55
  db    $50,$4a,$09,$12,$4f,$52,$44,$09,$11,$2d,$3e,$09,$11,$49,$3a,$09
  db    $11,$4a,$36,$09,$15,$44,$4f,$56,$41,$52,$34,$09,$1d,$41,$54,$41
  db    $44,$52,$32,$09,$02,$1f,$53,$45,$54,$50,$4f,$49,$4e,$2e,$09,$01
  db    $1d,$54,$4f,$53,$45,$54,$2a,$09,$01,$16,$54,$4f,$47,$45,$54,$58
  db    $28,$09,$15,$54,$4f,$47,$45,$54,$26,$09,$15,$28,$44,$4f,$29,$60
  db    $20,$09,$12,$21,$60,$1a,$09,$12,$40,$60,$14,$09,$17,$52,$32,$53
  db    $4b,$49,$50,$60,$0e,$09,$16,$52,$53,$4b,$49,$50,$60,$0a,$09,$17
  db    $52,$32,$44,$52,$4f,$50,$60,$06,$09,$14,$4e,$45,$47,$60,$00,$09
  db    $13,$31,$2d,$60,$fa,$08,$12,$2b,$60,$f6,$08,$14,$41,$4e,$44,$60
  db    $f2,$08,$17,$49,$4e,$56,$45,$52,$54,$60,$ee,$08,$13,$52,$40,$60
  db    $ea,$08,$15,$2d,$52,$4f,$54,$60,$e4,$08,$14,$52,$4f,$54,$60,$de
  db    $08,$15,$4f,$56,$45,$52,$60,$d8,$08,$15,$53,$57,$41,$50,$60,$d4
  db    $08,$17,$45,$58,$45,$43,$55,$54,$45,$d2,$08,$13,$4c,$49,$54,$d0
  db    $08,$00
