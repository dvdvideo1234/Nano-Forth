;======================================================================
; N65FORTH.src  --  nano-forth vm for 6502, new design (= prototype/nvm.py)
;
;   primary opcodes (nibble):
;     0 JMP  1 +2/  2 DROP  3 NAND  4 IF  5 XOR  6 DUP  7 POP
;     8 IF-  9 !R+ 10 PUSH 11 @R+  12 RET/ESC  13 XR  14 1+  15 RDROP
;   extended commands (QRET with a field, table entries 16..31):
;     0 PARS 1 CMP 2 CMOVE> 3 CMOVE 4 A@ 5 A! 6 EX 7 U< 8 FIND 9 C!R-
;    10 K 11 C!R+ 12 C@R+ 13 +* 14 !R- 15 -/
;   A register after: FIND -> after the name / terminating 0, CMOVE -> dst+n,
;   CMOVE> -> dst, CMP -> 0 (equal) or address in a2 of the first difference,
;   PARS -> the first unread byte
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
pc_y    equ  $11
tmp     equ  $12
tmpH    equ  $13
RSP_X   equ  $14
pc_lo   equ  $15    ; allways zero
pc_hi   equ  $16
ar_lo   equ  $17    ; A register (A@ A! +* -/)
ar_hi   equ  $18
cl_lo   equ  $19
cl_hi   equ  $1A
src_lo  equ  $1B    ; CMOVE / FIND
src_hi  equ  $1C
dst_lo  equ  $1D
dst_hi  equ  $1E
cnt_lo  equ  $1F
cnt_hi  equ  $20

rspbtm  equ  $80    ; circular return stack bottom - 128 bytes

;----------------------------------------------------------------------
; dispatch table tblop at $0300, 32 entries (lo, hi)
;   0..15  primary opcodes        index = nibble*2
;  16..31  extended commands      index = 32 + id*2  (set by n_ret)
;----------------------------------------------------------------------
        org  $0300

tblop:
        dw    n_jmp              ;  0   QJMP
        dw    n_p2div            ;  1   QP2D   +2/
        dw    n_drop             ;  2   QDROP
        dw    n_nand             ;  3   QNND   nand
        dw    n_if               ;  4   QIF    if
        dw    n_xor              ;  5   QXOR
        dw    n_dup              ;  6   QDUP   dup
        dw    n_pop              ;  7   QPOP   pop
        dw    n_ifm              ;  8   QIFM   if-
        dw    n_rstp             ;  9   QRSTP  !r+
        dw    n_push             ; 10   QPSH   push
        dw    n_rldp             ; 11   QRLDP  @r+
        dw    n_ret              ; 12   QRET   ;  / escape
        dw    n_xr               ; 13   QXR    xr
        dw    n_inc1             ; 14   Q1P    1+
        dw    n_rdrop            ; 15   QRDROP

        dw    x_pars             ; 16  ( 0) PARS
        dw    x_cmp              ; 17  ( 1) CMP    (MEM=)
        dw    x_cmovu            ; 18  ( 2) CMOVE>
        dw    x_cmove            ; 19  ( 3) CMOVE
        dw    x_lda              ; 20  ( 4) A@
        dw    x_sta              ; 21  ( 5) A!
        dw    x_ex               ; 22  ( 6) EX
        dw    x_ult              ; 23  ( 7) U<
        dw    x_find             ; 24  ( 8) FIND
        dw    x_crsm             ; 25  ( 9) C!R-
        dw    x_k                ; 26  (10) K
        dw    x_crsp             ; 27  (11) C!R+
        dw    x_crlp             ; 28  (12) C@R+
        dw    x_pmul             ; 29  (13) +*
        dw    x_rsm              ; 30  (14) !R-
        dw    x_sdiv             ; 31  (15) -/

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

n_if:
  pla             ; lo
  sta  tmp
  pla             ; hi
  ora  tmp        ; zero test
  bne   n_skip

n_jmp:
  ldx   nibi      ; nibnum is in x
  beq   n_skip    ; if nibnum=0
  jsr   rel_ofst    ; in x:a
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
  jmp   phay

x_sta:                    ; A!  ( a -- )
  pla
  sta   ar_lo
  pla
  sta   ar_hi
  jmp   nibdone

x_ult:                    ; U<  ( a b -- f )   f = -1 if a < b (unsigned), else 0
  pla                     ; b lo   (pla първо - не излиза от $01xx)
  sta   tmp
  pla                     ; b hi
  sta   tmpH
  tsx
  inx                     ; $100,x = a lo, $101,x = a hi
  lda   $100,x
  cmp   tmp
  lda   $101,x
  sbc   tmpH              ; C = 0 <=> a < b
  lda   #0
  sbc   #0                ; $FF при a < b, иначе 0
  sta   $100,x
  sta   $101,x
  jmp   nibdone

x_crlp:                   ; C@R+  ( -- c )   read byte at [R], R + 1
  ldx   RSP_X
  jsr   ldat
  tay
  lda   #0
  jmp   phay

x_crsp:                   ; C!R+  ( c -- )   store byte at [R], R + 1
  ldx   RSP_X
  pla
  jsr   stat
  pla
  jmp   nibdone

x_crsm:                   ; C!R-  ( c -- )   R - 1, then store byte at [R]
  ldx   RSP_X
  lda   0,x
  bne   crsm_a
  dec   1,x
crsm_a:
  dec   0,x
  pla
  sta   (0,x)
  pla
  jmp   nibdone

x_rsm:                    ; !R-  ( x -- )    R - 2, then store the cell at [R]
  ldx   RSP_X
  sec
  lda   0,x
  sbc   #2
  sta   0,x
  sta   tmp
  lda   1,x
  sbc   #0
  sta   1,x
  sta   tmpH
  ldy   #0
  pla
  sta   (tmp),y
  iny
  pla
  sta   (tmp),y
  jmp   nibdone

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
  jmp   phay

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
  jmp   nibdone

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
  sta  tmpH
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
  lda  tmpH
  adc  ar_hi
  sta  tmpH
pm_shift:
  ror  tmpH             ; 32-bit TOP:NXT shifted right, carry in at top
  ror  tmp
  ror  $101,x
  ror  $100,x
  dey
  bne  pm_lp
tmp_back:
  lda  tmpH
  pha
  lda  tmp
  pha
_done:
  jmp  nibdone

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
  sta  tmpH
  tsx
  inx
sd_lp:
  asl  $100,x             ; NXT_LO
  rol  $101,x             ; NXT_HI
  rol  tmp                ; TOP_LO
  rol  tmpH               ; TOP_HI    (C = bit shifted out)
  bcs  sd_sub
  lda  tmpH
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
  lda  tmpH
  sbc  ar_hi
  sta  tmpH
  inc  $100,x             ; quotient bit
sd_next:
  dey
  bne  sd_lp
  jmp  tmp_back

get3:                     ; ( src dst n -- )  -> cnt, dst, src ; y = 0
  tsx
  lda  $103,x
  sta  cnt_lo
  lda  $104,x
  sta  cnt_hi
  lda  $105,x
  sta  dst_lo
  lda  $106,x
  sta  dst_hi
  lda  $107,x
  sta  src_lo
  lda  $108,x
  sta  src_hi
  ldy  #0
  rts

drop3:                    ; drops the 3 cells (called with jmp)
  tsx
  txa
  clc
  adc  #6
  tax
  txs
  jmp  nibdone

x_cmove:                  ; CMOVE  ( src dst n -- )  ascending, A = dst+n
  jsr  get3
  clc
  lda  dst_lo
  adc  cnt_lo
  sta  ar_lo
  lda  dst_hi
  adc  cnt_hi
  sta  ar_hi
  ldx  cnt_hi
  beq  cm_part
cm_pg:
  lda  (src_lo),y
  sta  (dst_lo),y
  iny
  bne  cm_pg
  inc  src_hi
  inc  dst_hi
  dex
  bne  cm_pg
cm_part:
  ldx  cnt_lo
  beq  drop3
cm_lp:
  lda  (src_lo),y
  sta  (dst_lo),y
  iny
  dex
  bne  cm_lp
  beq  drop3              ; always

x_cmovu:                  ; CMOVE>  ( src dst n -- )  descending, A = dst
  jsr  get3
  lda  dst_lo
  sta  ar_lo
  lda  dst_hi
  sta  ar_hi
  clc
  lda  src_hi
  adc  cnt_hi
  sta  src_hi
  clc
  lda  dst_hi
  adc  cnt_hi
  sta  dst_hi
  ldy  cnt_lo             ; the partial page on top first
  beq  cu_pages
cu_lp:
  dey
  lda  (src_lo),y
  sta  (dst_lo),y
  tya
  bne  cu_lp
cu_pages:
  ldx  cnt_hi
  beq  drop3
cu_pg:
  dec  src_hi
  dec  dst_hi
cu_lp2:
  dey                     ; y: 0 -> 255 .. 0
  lda  (src_lo),y
  sta  (dst_lo),y
  tya
  bne  cu_lp2
  dex
  bne  cu_pg
  beq  drop3              ; always

x_cmp:                    ; CMP  ( a1 a2 n -- )  A = 0 if equal, else the address in a2 of the first difference
  jsr  get3               ; src = a1, dst = a2
  ldx  cnt_hi
  beq  cp_part
cp_pg:
  lda  (src_lo),y
  cmp  (dst_lo),y
  bne  cp_diff
  iny
  bne  cp_pg
  inc  src_hi
  inc  dst_hi
  dex
  bne  cp_pg
cp_part:
  ldx  cnt_lo
  beq  cp_eq
cp_lp:
  lda  (src_lo),y
  cmp  (dst_lo),y
  bne  cp_diff
  iny
  dex
  bne  cp_lp
cp_eq:
  lda  #0
  sta  ar_lo
  sta  ar_hi
  jmp  drop3
cp_diff:
  tya
  clc
  adc  dst_lo
  sta  ar_lo
  lda  dst_hi
  adc  #0
  sta  ar_hi
  jmp  drop3

x_pars:                   ; PARS ( delim start len -- adr toklen rest )  A = the first unread byte
  jsr  get3               ;   skips leading delimiters, takes the token, consumes ONE delimiter after it
  tsx                     ; cnt = len, dst = start, src_lo = delim ; y = 0
  txa
  clc
  adc  #6
  tax
  txs                     ; drop the 3 cells
  lda  dst_hi             ; pointer = ar_hi:Y  (ar_lo = 0), as in CMD_BIBL (PARS
  sta  ar_hi
  sty  ar_lo
  ldy  dst_lo
  lda  cnt_hi
  eor  #$ff
  sta  cnt_hi
  lda  cnt_lo
  eor  #$ff
  tax                     ; X:cnt_hi = ~len - counts UP to 0 (inx / inc cnt_hi)
ps_skip:
  inx
  bne  ps_s1
  inc  cnt_hi
  beq  ps_none            ; the buffer is exhausted before a token
ps_s1:
  lda  (ar_lo),y
  cmp  src_lo
  bne  ps_tok
  iny
  bne  ps_skip
  inc  ar_hi
  jmp  ps_skip
ps_none:                  ; X = cnt_hi = 0 here
  lda  ar_hi
  pha
  tya
  pha                     ; adr = the end
  txa                     ; 0, Z = 1
  sta  tmp
  sta  tmpH               ; toklen = 0 - 0
  beq  ps_end             ; always
ps_tok:
  lda  ar_hi
  pha
  tya
  pha                     ; token start
  stx  tmp
  lda  cnt_hi
  sta  tmpH               ; the counter at the token start
ps_loop:
  iny
  bne  ps_l1
  inc  ar_hi
ps_l1:
  inx
  bne  ps_l2
  inc  cnt_hi
  beq  ps_end             ; the buffer ends inside the token
ps_l2:
  lda  (ar_lo),y
  cmp  src_lo
  bne  ps_loop
  txa                     ; delimiter: toklen = counter - counter at the start
  sec
  sbc  tmp
  sta  tmp
  lda  cnt_hi
  sbc  tmpH
  pha
  lda  tmp
  pha                     ; toklen
  lda  cnt_hi
  eor  #$ff
  pha
  txa
  eor  #$ff
  pha                     ; rest = ~counter  (the delimiter is consumed)
  iny
  bne  ps_a
  inc  ar_hi
ps_a:
  sty  ar_lo              ; A = after the delimiter
  jmp  nibdone
ps_end:                   ; counter = 0: toklen = -(counter at the start), rest = 0
  lda  #0
  sec
  sbc  tmp
  sta  tmp
  lda  #0
  sbc  tmpH
  pha
  lda  tmp
  pha
  lda  #0
  pha
  pha
  sty  ar_lo              ; A = the end
  jmp  nibdone

x_find:               ; FIND ( s t -- a 1 | s 0 )  A register: after the name (found) / the terminating 0 (not found);   entry [type|len][name][xt:2] (+2 reserved bytes when type = 3)
  pla
  sta   dst_lo
  pla
  sta   dst_hi
  pla
  sta   src_lo
  pla
  sta   src_hi
  jmp   fnd_lp
fnd_next:
  txa                 ; x = header byte: type (bits 5-7) + length (bits 0-4)
  and   #$e0
  eor   #$60          ; type 3 = label with 2 reserved bytes
  beq   fnd_lbl
  lda   #3
  bne   fnd_st
fnd_lbl:
  lda   #5
fnd_st:
  sta   tmp
  txa
  and   #$1f
  clc
  adc   tmp
  adc   dst_lo
  sta   dst_lo
  bcc   fnd_lp
  inc   dst_hi
fnd_lp:
  ldy   #0
  lda   (dst_lo),y
  beq   fnd_no
  tax
  and   #$1f
  cmp   (src_lo),y
  bne   fnd_next
  tay
fnd_cmp:
  lda   (src_lo),y
  cmp   (dst_lo),y
  bne   fnd_next
  dey
  bne   fnd_cmp
  txa                 ; found: A register = address after the name
  and   #$1f
  sec
  adc   dst_lo
  sta   ar_lo
  lda   dst_hi
  adc   #0
  sta   ar_hi
  lda   dst_hi
  ldy   dst_lo
  sec
  bcs   fnd_res
fnd_no:               ; not found: A register = address of the terminating 0
  lda   dst_lo
  sta   ar_lo
  lda   dst_hi
  sta   ar_hi
  lda   src_hi
  ldy   src_lo
  clc
fnd_res:
  pha
  tya
  pha
  lda   #0
  pha
  rol   a
  pha
  jmp   nibdone

;======================================================================
; helpers
;======================================================================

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

stat    sta  (0,x)        ;store byte indirect
        jmp  inrz

ldd     jsr   ldat
        tay
ldat    lda  (0,x)        ;load indirect (rx)
inrz    inc  0,x
        bne  inr2         ;incr rx
        inc  1,x
inr2    rts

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
; Forth image  $0836-$1E4F (5658 bytes): code $0836-$15CF, glued dictionary $15D0-$1E4F
; COLD moves the dictionary to $7782-$7FFF (grows DOWN from $8000); free memory starts at $15D0
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $94,$15,$01,$bc,$01,$7c,$01,$ac,$98,$12,$01,$6c,$98,$12,$01,$2c
  db    $98,$12,$7d,$ad,$98,$12,$d1,$a6,$01,$7c,$98,$12,$d1,$aa,$a1,$77
  db    $c1,$d7,$98,$12,$01,$ac,$98,$12,$01,$7c,$98,$12,$ad,$76,$98,$12
  db    $01,$3c,$98,$12,$c1,$63,$98,$12,$3d,$36,$98,$12,$01,$1c,$98,$12
  db    $c1,$12,$98,$12,$01,$80,$01,$c0,$98,$12,$01,$ec,$98,$12,$01,$80
  db    $c1,$63,$98,$12,$fb,$cf,$01,$c0,$98,$12,$01,$fc,$98,$12,$c1,$f2
  db    $98,$12,$c1,$b2,$98,$12,$33,$bb,$01,$c0,$98,$12,$73,$ab,$01,$c0
  db    $98,$12,$73,$a9,$01,$c0,$98,$12,$f1,$cf,$01,$c0,$98,$12,$ef,$cf
  db    $01,$c0,$98,$12,$01,$5c,$98,$12,$ff,$cf,$01,$c0,$98,$12,$fd,$cf
  db    $01,$c0,$98,$12,$f9,$cf,$01,$c0,$98,$12,$ed,$cf,$01,$c0,$98,$12
  db    $eb,$cf,$01,$c0,$98,$12,$f7,$cf,$01,$c0,$98,$12,$e7,$cf,$01,$c0
  db    $98,$12,$f3,$cf,$01,$c0,$98,$12,$03,$c0,$01,$c0,$98,$12,$07,$c0
  db    $01,$c0,$98,$12,$01,$bc,$98,$12,$01,$9c,$98,$12,$01,$dc,$98,$12
  db    $7b,$ad,$01,$ac,$fb,$cf,$01,$c0,$0a,$09,$01,$c0,$01,$80,$13,$63
  db    $01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a,$c1,$d7,$3a,$08
  db    $d0,$15,$3a,$08,$82,$77,$3a,$08,$0a,$00,$3a,$08,$00,$00,$3a,$08
  db    $00,$00,$3a,$08,$00,$00,$3a,$08,$00,$00,$3a,$08,$00,$00,$3a,$08
  db    $00,$00,$3a,$08,$00,$00,$3a,$08,$00,$00,$3a,$08,$00,$00,$3a,$08
  db    $74,$02,$3a,$08,$00,$00,$73,$ad,$01,$c0,$7b,$ad,$7d,$6d,$c1,$22
  db    $01,$60,$03,$40,$01,$60,$01,$c0,$d1,$aa,$a1,$77,$ab,$d7,$7b,$d7
  db    $c1,$d7,$ed,$63,$05,$40,$dd,$cf,$03,$00,$db,$cf,$01,$c0,$01,$50
  db    $f3,$0f,$01,$50,$7a,$09,$ed,$0f,$38,$08,$00,$80,$31,$36,$7a,$09
  db    $e3,$0f,$98,$12,$f5,$cf,$01,$c0,$38,$08,$00,$80,$d1,$5a,$01,$70
  db    $38,$08,$00,$80,$d1,$5a,$f5,$7c,$01,$c0,$71,$ad,$eb,$0f,$01,$60
  db    $8e,$09,$03,$40,$78,$09,$01,$c0,$1e,$09,$9e,$09,$05,$40,$01,$20
  db    $03,$00,$5c,$09,$01,$c0,$1e,$09,$9e,$09,$05,$40,$5c,$09,$03,$00
  db    $01,$20,$01,$c0,$2d,$61,$dd,$cf,$01,$10,$7b,$0f,$a1,$6a,$21,$b7
  db    $7b,$12,$2d,$97,$ff,$ac,$01,$fc,$fd,$ac,$01,$fc,$ff,$ac,$c9,$12
  db    $01,$fc,$f1,$cf,$dd,$cf,$1f,$c0,$03,$c0,$01,$c0,$f8,$09,$01,$2c
  db    $f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$dd,$ac,$01,$70,$f3,$0f,$1e,$09
  db    $01,$50,$8e,$09,$61,$aa,$01,$d7,$8e,$09,$01,$a0,$b4,$09,$71,$ad
  db    $b4,$09,$7b,$ad,$dd,$cf,$01,$70,$06,$0a,$01,$70,$07,$40,$71,$ad
  db    $78,$09,$71,$ad,$01,$70,$03,$40,$78,$09,$01,$c0,$14,$0a,$17,$0f
  db    $14,$0a,$01,$2c,$01,$ad,$07,$00,$db,$d6,$3c,$08,$01,$70,$f9,$8f
  db    $c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$1e,$09,$01,$50,$07,$40,$a1,$aa
  db    $dd,$cf,$05,$00,$a1,$22,$db,$cf,$01,$c0,$a1,$6e,$01,$d7,$ea,$09
  db    $01,$c0,$01,$a0,$a1,$76,$23,$40,$d1,$a6,$01,$70,$ea,$09,$d1,$a6
  db    $01,$70,$ea,$09,$12,$09,$66,$09,$07,$40,$5c,$09,$5c,$09,$01,$fc
  db    $d1,$ea,$a1,$7e,$79,$d7,$01,$a0,$db,$0f,$64,$09,$dd,$fc,$01,$c0
  db    $01,$a0,$a1,$76,$25,$40,$d1,$a6,$b1,$7a,$a7,$72,$a1,$d7,$21,$b7
  db    $12,$09,$07,$40,$64,$09,$db,$fc,$01,$c0,$e1,$cf,$a1,$12,$01,$d7
  db    $e1,$cf,$a1,$12,$79,$d7,$01,$a0,$d9,$0f,$64,$09,$dd,$fc,$01,$c0
  db    $da,$09,$ed,$cf,$01,$c0,$38,$08,$01,$f0,$73,$a9,$01,$c0,$38,$08
  db    $04,$f0,$73,$ab,$fd,$c1,$3d,$36,$13,$c0,$eb,$0f,$3f,$c0,$e7,$0f
  db    $01,$60,$0f,$40,$d1,$a6,$01,$70,$ea,$09,$dc,$0a,$7f,$ad,$79,$ad
  db    $ef,$0f,$5b,$0e,$01,$76,$ea,$09,$7f,$ad,$71,$ad,$1e,$09,$f6,$0a
  db    $e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$b0,$09,$05,$40,$0d,$c0
  db    $01,$12,$5f,$c0,$c1,$12,$2c,$09,$73,$ab,$0e,$0a,$7b,$ad,$01,$60
  db    $05,$40,$2c,$0b,$03,$00,$01,$20,$01,$70,$1e,$0b,$99,$0f,$2c,$0b
  db    $ab,$0f,$01,$60,$8e,$09,$07,$40,$59,$c0,$dc,$0a,$78,$09,$2c,$0b
  db    $9b,$0f,$dd,$cf,$3c,$09,$73,$a9,$dd,$cf,$40,$09,$73,$a9,$ff,$c3
  db    $38,$09,$73,$a9,$e4,$0a,$19,$6c,$84,$09,$d1,$a6,$13,$7c,$84,$09
  db    $18,$09,$7a,$09,$51,$40,$0f,$6c,$84,$09,$d1,$a6,$01,$70,$fd,$c0
  db    $84,$09,$18,$09,$1d,$40,$01,$20,$3c,$09,$73,$ab,$13,$40,$db,$cf
  db    $3c,$09,$e2,$09,$0f,$c0,$dc,$0a,$3f,$c0,$dc,$0a,$0f,$c0,$dc,$0a
  db    $23,$00,$3c,$09,$73,$ab,$9b,$c0,$9e,$09,$17,$40,$01,$60,$dc,$0a
  db    $ff,$c3,$3c,$09,$73,$ab,$01,$12,$ee,$09,$df,$cf,$3c,$09,$e2,$09
  db    $03,$00,$01,$20,$9f,$0f,$01,$2c,$40,$09,$73,$ab,$3c,$09,$73,$ab
  db    $c7,$0d,$38,$09,$73,$ab,$40,$09,$73,$ab,$01,$12,$ea,$09,$01,$c0
  db    $3f,$c0,$38,$09,$73,$ab,$40,$09,$73,$ab,$01,$12,$3c,$09,$73,$ab
  db    $40,$09,$73,$ab,$12,$09,$e7,$cf,$01,$20,$1e,$09,$01,$12,$38,$09
  db    $73,$ab,$12,$09,$40,$09,$73,$a9,$9f,$c0,$be,$09,$01,$60,$9f,$c4
  db    $ee,$09,$9f,$c4,$d1,$ea,$ed,$7c,$bf,$c0,$ef,$cf,$ee,$09,$9f,$c4
  db    $01,$c0,$9f,$c4,$ff,$ac,$f9,$ec,$01,$fc,$9f,$c4,$ff,$ac,$01,$80
  db    $f9,$cf,$01,$fc,$01,$60,$ea,$09,$3d,$c0,$31,$36,$eb,$12,$2d,$b7
  db    $01,$60,$ea,$09,$3d,$6c,$31,$36,$e3,$cf,$a1,$12,$01,$d7,$bf,$c1
  db    $31,$36,$bf,$c0,$84,$09,$05,$40,$e1,$cf,$01,$12,$c1,$12,$9f,$c4
  db    $28,$09,$73,$ab,$f7,$cf,$0d,$40,$4c,$09,$73,$a9,$ef,$cf,$73,$ab
  db    $df,$cf,$03,$00,$dd,$2c,$01,$c0,$64,$0c,$05,$40,$df,$cf,$01,$c0
  db    $28,$0c,$64,$0c,$05,$40,$df,$cf,$01,$c0,$30,$0c,$dd,$cf,$01,$c0
  db    $28,$0c,$64,$0c,$30,$0c,$05,$40,$df,$cf,$01,$c0,$64,$0c,$e1,$cf
  db    $18,$09,$01,$c0,$50,$09,$73,$ab,$01,$ac,$38,$08,$96,$0c,$50,$09
  db    $73,$a9,$01,$c0,$38,$08,$64,$0c,$50,$09,$73,$a9,$01,$c0,$50,$09
  db    $73,$ab,$38,$08,$96,$0c,$b7,$0c,$24,$09,$73,$ab,$01,$c0,$24,$09
  db    $e2,$09,$01,$c0,$ce,$0c,$73,$a9,$e1,$cf,$f3,$0f,$ce,$0c,$ee,$09
  db    $df,$cf,$eb,$0f,$ce,$0c,$df,$cf,$31,$36,$05,$40,$df,$cf,$d4,$0c
  db    $01,$c0,$dd,$cf,$30,$09,$73,$a9,$01,$c0,$ce,$0c,$30,$09,$73,$a9
  db    $df,$cf,$da,$0c,$e3,$cf,$34,$09,$73,$a9,$01,$c0,$e3,$6c,$84,$09
  db    $09,$40,$01,$20,$38,$08,$00,$10,$01,$c0,$e1,$6c,$84,$09,$07,$40
  db    $01,$20,$ff,$c1,$01,$c0,$df,$cf,$84,$09,$05,$40,$1f,$c0,$03,$00
  db    $df,$cf,$01,$c0,$30,$09,$73,$ab,$7a,$09,$03,$40,$00,$0d,$34,$09
  db    $73,$ab,$7a,$09,$0b,$40,$df,$6c,$31,$36,$05,$40,$f8,$0c,$00,$0d
  db    $01,$60,$34,$09,$73,$ab,$12,$0d,$02,$0a,$30,$09,$73,$ab,$73,$ab
  db    $18,$09,$30,$09,$73,$ab,$73,$a9,$34,$09,$73,$ab,$01,$80,$34,$09
  db    $73,$a9,$e5,$6c,$84,$09,$d1,$a6,$0f,$7c,$84,$09,$18,$09,$34,$09
  db    $73,$ab,$8e,$09,$18,$09,$71,$ad,$17,$c0,$84,$09,$18,$09,$03,$40
  db    $f8,$0c,$01,$c0,$f8,$0c,$3d,$0f,$38,$08,$38,$08,$9a,$0d,$35,$0f
  db    $30,$09,$73,$ab,$7a,$09,$03,$40,$00,$0d,$11,$6c,$9e,$09,$05,$40
  db    $e1,$cf,$03,$00,$df,$cf,$34,$09,$73,$ab,$71,$ad,$9e,$09,$05,$40
  db    $f8,$0c,$00,$0d,$19,$6c,$9e,$09,$07,$40,$19,$c0,$12,$09,$05,$00
  db    $17,$c0,$12,$09,$34,$09,$73,$ab,$12,$0d,$01,$6a,$dc,$09,$01,$80
  db    $31,$36,$da,$09,$17,$7c,$02,$0a,$18,$09,$30,$09,$73,$ab,$73,$ab
  db    $18,$09,$30,$09,$73,$ab,$73,$a9,$f9,$0e,$01,$a0,$dc,$09,$01,$70
  db    $12,$0d,$dc,$09,$1e,$09,$dc,$09,$f5,$cf,$05,$40,$01,$20,$03,$00
  db    $12,$09,$01,$60,$8e,$09,$05,$40,$19,$c0,$03,$00,$17,$c0,$01,$12
  db    $a6,$0d,$01,$c0,$01,$a6,$17,$c0,$84,$09,$13,$40,$01,$26,$09,$40
  db    $01,$67,$00,$0e,$df,$cf,$05,$00,$01,$72,$e1,$cf,$01,$c0,$61,$72
  db    $07,$40,$3a,$0d,$dd,$cf,$03,$00,$df,$2c,$01,$c0,$5c,$09,$df,$6c
  db    $84,$09,$03,$40,$dd,$2c,$01,$c0,$01,$80,$38,$08,$00,$10,$0e,$0a
  db    $e3,$cf,$2a,$0e,$66,$09,$05,$40,$52,$0e,$01,$c0,$ff,$c1,$0e,$0a
  db    $e1,$cf,$2a,$0e,$66,$09,$05,$40,$52,$0e,$01,$c0,$1f,$c0,$0e,$0a
  db    $df,$cf,$2a,$0e,$66,$09,$05,$40,$52,$0e,$01,$c0,$17,$6c,$84,$09
  db    $05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$3a,$0d,$03,$00,$01,$20
  db    $dd,$cf,$01,$c0,$b1,$6a,$01,$72,$5e,$0e,$71,$ad,$e1,$cf,$a1,$12
  db    $01,$d7,$e1,$cf,$84,$09,$ed,$4f,$01,$2c,$38,$08,$fe,$0f,$3f,$36
  db    $d1,$a6,$b1,$7a,$01,$72,$38,$08,$00,$f0,$31,$36,$a1,$12,$a1,$d7
  db    $2d,$97,$f8,$0c,$ce,$0c,$d1,$a6,$01,$70,$12,$09,$e1,$cf,$12,$09
  db    $d9,$0f,$f8,$0c,$71,$ad,$ce,$0c,$e1,$cf,$01,$12,$12,$09,$38,$08
  db    $fe,$0f,$31,$36,$18,$09,$df,$cf,$18,$09,$d9,$0d,$f8,$0c,$ce,$0c
  db    $38,$08,$01,$40,$cf,$0d,$cb,$0f,$f8,$0c,$ce,$0c,$df,$cf,$da,$0c
  db    $71,$ad,$bf,$0f,$f8,$0c,$b1,$0d,$f8,$0c,$ce,$0c,$df,$cf,$da,$0c
  db    $ce,$0c,$7d,$ad,$38,$08,$00,$40,$b9,$0f,$0c,$0f,$38,$08,$00,$80
  db    $b1,$0f,$dd,$cf,$ad,$0f,$dd,$cf,$01,$c0,$38,$08,$4a,$08,$e1,$cf
  db    $01,$12,$aa,$0e,$38,$08,$b8,$08,$e1,$cf,$01,$12,$aa,$0e,$f8,$0c
  db    $38,$08,$03,$40,$da,$0c,$ce,$0c,$df,$cf,$da,$0c,$e1,$cf,$d5,$0d
  db    $a7,$0f,$e1,$cf,$3a,$0d,$66,$09,$05,$40,$d8,$0e,$f9,$0f,$01,$c0
  db    $f8,$0c,$ce,$0c,$38,$08,$01,$40,$da,$0c,$7d,$ad,$dd,$cf,$e8,$0e
  db    $51,$0f,$38,$08,$04,$09,$e1,$cf,$01,$12,$aa,$0e,$f8,$0c,$39,$0d
  db    $38,$08,$58,$0a,$9a,$0d,$38,$08,$00,$40,$47,$0f,$df,$ac,$40,$09
  db    $e2,$09,$ce,$0c,$dd,$cf,$e2,$0c,$ce,$0b,$0b,$40,$d8,$0b,$a1,$76
  db    $84,$09,$7a,$09,$03,$00,$dd,$cf,$0d,$40,$d8,$0b,$e2,$0c,$df,$cf
  db    $40,$09,$e2,$09,$e3,$0f,$df,$cf,$40,$09,$e2,$09,$ce,$0c,$d1,$a6
  db    $01,$70,$12,$09,$01,$80,$71,$ad,$ee,$09,$ea,$0c,$c1,$72,$38,$08
  db    $0a,$0b,$9a,$0d,$43,$c0,$a2,$0f,$01,$c0,$ce,$0b,$0b,$40,$d8,$0b
  db    $51,$c0,$84,$09,$7a,$09,$03,$00,$dd,$cf,$09,$40,$df,$cf,$40,$09
  db    $e2,$09,$e7,$0f,$df,$cf,$40,$09,$e2,$09,$01,$c0,$38,$08,$f0,$0f
  db    $3c,$08,$01,$c0,$3c,$09,$73,$ab,$40,$09,$73,$a9,$01,$c0,$38,$08
  db    $1a,$10,$3c,$08,$01,$c0,$17,$c0,$0b,$0d,$28,$09,$73,$ab,$3a,$0c
  db    $63,$0d,$9e,$0d,$01,$c0,$f8,$0c,$f2,$0a,$9f,$c4,$70,$0a,$f6,$0a
  db    $0a,$0b,$02,$20,$3f,$00,$ee,$0a,$3c,$09,$73,$ab,$40,$09,$73,$a9
  db    $c4,$0c,$13,$40,$44,$09,$73,$ab,$24,$09,$73,$a9,$48,$09,$73,$ab
  db    $28,$09,$73,$a9,$ba,$0c,$01,$c0,$9f,$c4,$ea,$09,$e3,$cf,$01,$12
  db    $28,$09,$73,$ab,$71,$ad,$12,$09,$01,$60,$28,$09,$73,$a9,$9f,$c4
  db    $ea,$09,$d1,$a6,$01,$70,$ee,$09,$7b,$ad,$71,$6d,$9f,$c4,$ea,$09
  db    $eb,$12,$2f,$97,$9f,$c4,$d1,$ea,$01,$70,$9f,$c4,$ea,$09,$ed,$cf
  db    $01,$c0,$f8,$0c,$e6,$0b,$01,$20,$ea,$0c,$ce,$0c,$bb,$0f,$b1,$7a
  db    $c1,$72,$f8,$0c,$ce,$0c,$44,$09,$73,$a9,$28,$09,$73,$ab,$48,$09
  db    $73,$a9,$a8,$10,$b0,$0c,$01,$c0,$d9,$0f,$17,$c0,$3a,$0d,$ba,$0c
  db    $01,$c0,$a8,$10,$38,$08,$3a,$08,$bb,$0c,$e6,$0b,$01,$20,$7e,$0c
  db    $7a,$09,$05,$40,$3c,$10,$dd,$cf,$01,$c0,$e0,$10,$9e,$0d,$01,$c0
  db    $1f,$c0,$2c,$09,$73,$a9,$01,$c0,$13,$c0,$2c,$09,$73,$a9,$01,$c0
  db    $d3,$08,$3f,$c0,$01,$c0,$5f,$c0,$12,$09,$13,$6c,$f5,$cf,$03,$40
  db    $01,$c0,$21,$c0,$12,$09,$9b,$cf,$37,$36,$33,$c0,$f5,$cf,$05,$40
  db    $13,$c0,$c1,$12,$db,$2c,$01,$c0,$f1,$ff,$e1,$f7,$c1,$ff,$ef,$cf
  db    $dd,$cd,$31,$36,$0b,$40,$71,$ad,$dd,$cf,$1f,$c0,$03,$c0,$01,$2c
  db    $01,$60,$0c,$11,$ef,$6c,$f5,$cf,$0d,$40,$5c,$09,$71,$ad,$dd,$cf
  db    $1f,$c0,$03,$c0,$01,$2c,$01,$26,$45,$c0,$84,$09,$11,$40,$01,$28
  db    $01,$80,$fd,$c1,$3f,$36,$f1,$ec,$dd,$cf,$dd,$cf,$01,$c0,$47,$c0
  db    $84,$09,$0b,$40,$1f,$2c,$f1,$cf,$dd,$cf,$dd,$cf,$01,$c0,$2e,$11
  db    $01,$c0,$4c,$0a,$ff,$ac,$34,$11,$7d,$12,$01,$60,$7a,$09,$03,$40
  db    $01,$ec,$13,$c0,$f1,$cf,$dd,$ac,$71,$ad,$01,$70,$88,$11,$d1,$a6
  db    $01,$70,$05,$40,$dd,$2c,$01,$c0,$01,$80,$ea,$09,$45,$6c,$84,$09
  db    $71,$ad,$47,$c0,$84,$09,$18,$09,$78,$09,$01,$c0,$01,$60,$1b,$40
  db    $d1,$a6,$01,$70,$ea,$09,$59,$c0,$84,$09,$0f,$40,$01,$80,$7f,$ad
  db    $71,$ad,$90,$11,$71,$ad,$78,$09,$7d,$ad,$90,$11,$01,$c0,$9f,$c4
  db    $70,$0a,$c2,$11,$05,$40,$01,$20,$3c,$10,$01,$c0,$9f,$c4,$70,$0a
  db    $c2,$11,$07,$40,$01,$20,$3c,$10,$01,$c0,$9e,$0d,$01,$c0,$21,$61
  db    $a1,$76,$a1,$12,$21,$b7,$0f,$7c,$ab,$12,$01,$c0,$e6,$0b,$ea,$09
  db    $0f,$40,$aa,$0c,$04,$12,$e4,$11,$3c,$08,$f2,$11,$9a,$0d,$ed,$0f
  db    $01,$c0,$54,$09,$73,$ab,$38,$09,$73,$ab,$d1,$a6,$91,$7a,$01,$72
  db    $3c,$09,$73,$ab,$d1,$a6,$e1,$7c,$a1,$12,$21,$97,$40,$09,$73,$ab
  db    $d1,$a6,$e5,$7c,$a1,$12,$21,$97,$0b,$c0,$01,$12,$54,$09,$73,$a9
  db    $01,$c0,$54,$09,$73,$ab,$0b,$c0,$12,$09,$01,$60,$54,$09,$73,$a9
  db    $b1,$6a,$01,$72,$38,$09,$73,$a9,$e1,$6c,$a1,$12,$21,$b7,$3c,$09
  db    $73,$a9,$e5,$cf,$a1,$12,$21,$b7,$40,$09,$73,$a9,$01,$c0,$28,$12
  db    $3c,$09,$73,$a9,$38,$09,$73,$a9,$dd,$cf,$40,$09,$73,$a9,$12,$12
  db    $c1,$0f,$01,$70,$0f,$0c,$01,$70,$70,$0a,$e3,$0f,$f8,$0c,$ce,$0c
  db    $44,$09,$73,$a9,$28,$09,$73,$ab,$48,$09,$73,$a9,$e6,$0b,$01,$20
  db    $ce,$0c,$e1,$cf,$01,$12,$6e,$10,$28,$0c,$ce,$0c,$6e,$10,$38,$08
  db    $98,$12,$9a,$0d,$b0,$0c,$01,$c0,$f8,$0c,$e6,$0b,$01,$20,$ce,$0c
  db    $6e,$10,$28,$0c,$ce,$0c,$6e,$10,$38,$08,$9c,$12,$9a,$0d,$75,$c0
  db    $a2,$0f,$01,$c0,$dd,$cf,$4d,$0a,$df,$cf,$49,$0a,$e1,$cf,$45,$0a
  db    $e3,$cf,$41,$0a,$e5,$cf,$3d,$0a,$09,$c0,$39,$0a,$0b,$c0,$35,$0a
  db    $0d,$c0,$31,$0a,$0f,$c0,$2d,$0a,$11,$c0,$29,$0a,$13,$c0,$25,$0a
  db    $15,$c0,$21,$0a,$17,$c0,$1d,$0a,$19,$c0,$19,$0a,$1b,$c0,$15,$0a
  db    $1d,$c0,$11,$0a,$dd,$cf,$a6,$0d,$01,$c0,$df,$cf,$a6,$0d,$01,$c0
  db    $e1,$cf,$a6,$0d,$01,$c0,$e3,$cf,$a6,$0d,$01,$c0,$e5,$cf,$a6,$0d
  db    $01,$c0,$09,$c0,$a6,$0d,$01,$c0,$0b,$c0,$a6,$0d,$01,$c0,$0d,$c0
  db    $a6,$0d,$01,$c0,$0f,$c0,$a6,$0d,$01,$c0,$11,$c0,$a6,$0d,$01,$c0
  db    $13,$c0,$a6,$0d,$01,$c0,$15,$c0,$a6,$0d,$01,$c0,$17,$c0,$a6,$0d
  db    $01,$c0,$19,$c0,$a6,$0d,$01,$c0,$1b,$c0,$a6,$0d,$01,$c0,$1d,$c0
  db    $a6,$0d,$01,$c0,$66,$09,$0b,$40,$01,$80,$7b,$ad,$8a,$13,$01,$70
  db    $da,$0c,$01,$c0,$e6,$0b,$01,$20,$ea,$0c,$01,$68,$da,$09,$ce,$0c
  db    $01,$12,$6e,$10,$01,$68,$3f,$c0,$02,$0a,$28,$09,$73,$ab,$01,$60
  db    $ea,$09,$d1,$aa,$a1,$77,$01,$d7,$18,$09,$71,$ad,$ee,$09,$8a,$13
  db    $01,$c0,$b1,$7a,$c1,$72,$b1,$7a,$ad,$72,$e1,$7c,$a1,$12,$2d,$97
  db    $e5,$7c,$c1,$12,$01,$c0,$73,$a9,$01,$c0,$38,$08,$c8,$13,$df,$cf
  db    $9a,$13,$f1,$08,$38,$08,$3a,$08,$df,$cf,$9a,$13,$dd,$cf,$e5,$08
  db    $38,$08,$cc,$13,$df,$cf,$9a,$13,$38,$08,$da,$13,$d7,$08,$38,$08
  db    $d0,$13,$38,$08,$c8,$13,$e1,$cf,$9a,$13,$c9,$08,$38,$08,$d0,$13
  db    $38,$08,$cc,$13,$e1,$cf,$9a,$13,$bb,$08,$38,$08,$d6,$13,$38,$08
  db    $d0,$13,$38,$08,$c8,$13,$e3,$cf,$9a,$13,$a9,$08,$38,$08,$d6,$13
  db    $38,$08,$d0,$13,$38,$08,$cc,$13,$e3,$cf,$9a,$13,$97,$08,$e6,$0b
  db    $01,$20,$7e,$0c,$7a,$09,$09,$40,$01,$20,$3c,$10,$dd,$cf,$01,$c0
  db    $4c,$09,$73,$ab,$ea,$09,$bf,$c1,$31,$36,$3f,$c0,$0e,$0a,$5c,$09
  db    $d1,$aa,$a1,$77,$6b,$d7,$9e,$09,$09,$40,$21,$27,$3c,$10,$dd,$cf
  db    $01,$c0,$01,$70,$da,$09,$12,$09,$01,$c0,$df,$cf,$44,$14,$66,$09
  db    $03,$40,$3c,$08,$01,$c0,$e1,$cf,$44,$14,$66,$09,$03,$40,$3c,$08
  db    $01,$c0,$df,$cf,$44,$14,$66,$09,$03,$40,$9a,$0d,$01,$c0,$e1,$cf
  db    $44,$14,$66,$09,$03,$40,$9a,$0d,$01,$c0,$e0,$10,$e1,$cf,$a1,$12
  db    $2d,$97,$e0,$10,$e1,$cf,$01,$12,$9e,$0d,$38,$08,$dc,$13,$d5,$08
  db    $38,$08,$0a,$f0,$73,$ab,$fd,$c1,$3d,$36,$38,$08,$08,$f0,$73,$a9
  db    $38,$08,$08,$f0,$73,$ab,$fd,$c1,$31,$36,$7a,$09,$01,$c0,$dd,$cf
  db    $58,$09,$73,$a9,$c6,$14,$66,$09,$35,$40,$13,$6c,$84,$09,$05,$40
  db    $db,$2c,$01,$c0,$19,$6c,$84,$09,$05,$40,$01,$20,$1f,$00,$58,$09
  db    $73,$ab,$9b,$c0,$9e,$09,$13,$40,$5f,$c5,$58,$09,$73,$ab,$01,$12
  db    $ee,$09,$df,$cf,$58,$09,$e2,$09,$03,$00,$01,$20,$c7,$0f,$58,$09
  db    $73,$ab,$7a,$09,$7a,$09,$01,$c0,$d0,$14,$7a,$09,$0f,$40,$0a,$0b
  db    $07,$6e,$6f,$20,$66,$69,$6c,$65,$ee,$0a,$01,$c0,$e4,$14,$0b,$40
  db    $5f,$c5,$58,$09,$73,$ab,$84,$12,$f3,$0f,$01,$c0,$e6,$0b,$2e,$15
  db    $01,$c0,$28,$09,$73,$ab,$01,$60,$ea,$09,$15,$40,$01,$66,$ea,$09
  db    $3d,$c0,$3b,$36,$eb,$d7,$01,$d7,$f6,$0a,$f2,$0a,$46,$0c,$e7,$0f
  db    $01,$20,$ee,$0a,$01,$c0,$58,$0b,$ee,$0a,$12,$12,$c4,$0c,$7a,$09
  db    $07,$40,$0a,$0b,$03,$20,$6f,$6b,$ee,$0a,$eb,$0f,$01,$c0,$ba,$0c
  db    $24,$09,$73,$ab,$e1,$cf,$01,$12,$28,$09,$73,$ab,$24,$09,$73,$ab
  db    $73,$ab,$ed,$cf,$0a,$0b,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20
  db    $6f,$6e,$20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c
  db    $65,$20,$6f,$70,$73,$29,$ee,$0a,$ad,$0f,$7e,$08,$04,$43,$4f,$4c
  db    $44,$94,$15,$04,$51,$55,$49,$54,$7c,$15,$05,$57,$4f,$52,$44,$53
  db    $58,$15,$04,$4c,$4f,$41,$44,$52,$15,$07,$49,$4e,$43,$4c,$55,$44
  db    $45,$2e,$15,$05,$46,$4c,$49,$4e,$45,$e4,$14,$05,$46,$4f,$50,$45
  db    $4e,$d0,$14,$04,$46,$4b,$45,$59,$c6,$14,$03,$49,$53,$60,$b8,$14
  db    $02,$49,$53,$b0,$14,$03,$41,$54,$60,$a4,$14,$03,$54,$4f,$60,$98
  db    $14,$02,$41,$54,$8c,$14,$02,$54,$4f,$80,$14,$02,$4d,$54,$44,$14
  db    $05,$56,$51,$55,$41,$4e,$32,$14,$04,$51,$55,$41,$4e,$20,$14,$06
  db    $56,$45,$43,$54,$4f,$52,$12,$14,$05,$56,$41,$4c,$55,$45,$04,$14
  db    $05,$44,$45,$46,$45,$52,$f6,$13,$08,$56,$41,$52,$49,$41,$42,$4c
  db    $45,$ea,$13,$08,$43,$4f,$4e,$53,$54,$41,$4e,$54,$e0,$13,$05,$53
  db    $54,$4f,$52,$45,$dc,$13,$04,$4e,$4f,$4f,$50,$da,$13,$05,$41,$54
  db    $41,$44,$52,$d6,$13,$05,$54,$4f,$53,$45,$54,$d0,$13,$06,$54,$4f
  db    $47,$45,$54,$58,$cc,$13,$05,$54,$4f,$47,$45,$54,$c8,$13,$04,$4d
  db    $54,$48,$44,$9a,$13,$04,$2c,$41,$4c,$4c,$8a,$13,$04,$51,$2d,$2f
  db    $60,$84,$13,$05,$51,$21,$52,$2d,$60,$7e,$13,$04,$51,$2b,$2a,$60
  db    $78,$13,$06,$51,$43,$40,$52,$2b,$60,$72,$13,$06,$51,$43,$21,$52
  db    $2b,$60,$6c,$13,$03,$51,$4b,$60,$66,$13,$06,$51,$43,$21,$52,$2d
  db    $60,$60,$13,$06,$51,$46,$49,$4e,$44,$60,$5a,$13,$04,$51,$55,$3c
  db    $60,$54,$13,$04,$51,$45,$58,$60,$4e,$13,$04,$51,$41,$21,$60,$48
  db    $13,$04,$51,$41,$40,$60,$42,$13,$07,$51,$43,$4d,$4f,$56,$45,$60
  db    $3c,$13,$08,$51,$43,$4d,$4f,$56,$45,$55,$60,$36,$13,$05,$51,$43
  db    $4d,$50,$60,$30,$13,$06,$51,$50,$41,$52,$53,$60,$2a,$13,$07,$51
  db    $52,$44,$52,$4f,$50,$60,$26,$13,$04,$51,$31,$50,$60,$22,$13,$04
  db    $51,$58,$52,$60,$1e,$13,$05,$51,$52,$45,$54,$60,$1a,$13,$06,$51
  db    $52,$4c,$44,$50,$60,$16,$13,$05,$51,$50,$53,$48,$60,$12,$13,$06
  db    $51,$52,$53,$54,$50,$60,$0e,$13,$05,$51,$49,$46,$4d,$60,$0a,$13
  db    $05,$51,$50,$4f,$50,$60,$06,$13,$05,$51,$44,$55,$50,$60,$02,$13
  db    $05,$51,$58,$4f,$52,$60,$fe,$12,$04,$51,$49,$46,$60,$fa,$12,$05
  db    $51,$4e,$4e,$44,$60,$f6,$12,$06,$51,$44,$52,$4f,$50,$60,$f2,$12
  db    $05,$51,$50,$32,$44,$60,$ee,$12,$05,$51,$4a,$4d,$50,$60,$ea,$12
  db    $02,$4d,$3a,$ce,$12,$02,$4e,$3a,$a2,$12,$05,$44,$4f,$54,$58,$54
  db    $9c,$12,$05,$44,$4f,$4e,$49,$42,$98,$12,$04,$45,$56,$41,$4c,$84
  db    $12,$05,$49,$52,$45,$53,$54,$58,$12,$05,$49,$53,$41,$56,$45,$28
  db    $12,$09,$49,$4e,$54,$45,$52,$50,$52,$45,$54,$12,$12,$05,$4f,$50
  db    $45,$52,$5b,$04,$12,$04,$4e,$55,$4d,$43,$f2,$11,$04,$4e,$55,$4d
  db    $49,$e4,$11,$06,$4e,$55,$4d,$42,$45,$52,$c2,$11,$04,$28,$55,$23
  db    $29,$90,$11,$05,$28,$4e,$55,$4d,$29,$88,$11,$05,$28,$44,$49,$47
  db    $29,$34,$11,$06,$28,$46,$41,$49,$4c,$29,$2e,$11,$04,$3e,$44,$49
  db    $47,$0c,$11,$02,$42,$4c,$08,$11,$05,$43,$45,$4c,$4c,$53,$06,$11
  db    $07,$44,$45,$43,$49,$4d,$41,$4c,$fe,$10,$03,$48,$45,$58,$f6,$10
  db    $04,$5b,$27,$5d,$60,$f0,$10,$01,$27,$e0,$10,$06,$43,$52,$45,$41
  db    $54,$45,$d8,$10,$02,$3b,$60,$d0,$10,$02,$3a,$60,$ce,$10,$01,$3a
  db    $b8,$10,$05,$44,$4f,$43,$4f,$4e,$b4,$10,$06,$48,$45,$41,$44,$45
  db    $52,$a8,$10,$08,$28,$48,$45,$41,$44,$45,$52,$29,$6e,$10,$03,$45
  db    $52,$52,$3c,$10,$08,$4c,$49,$54,$45,$52,$41,$4c,$60,$38,$10,$08
  db    $52,$45,$43,$55,$52,$53,$45,$60,$30,$10,$05,$45,$58,$49,$54,$60
  db    $2c,$10,$02,$5c,$60,$24,$10,$01,$5c,$1a,$10,$02,$28,$60,$12,$10
  db    $01,$28,$f0,$0f,$03,$2e,$22,$60,$e4,$0f,$04,$2c,$53,$54,$52,$a2
  db    $0f,$05,$4c,$4f,$4f,$50,$60,$96,$0f,$03,$44,$4f,$60,$88,$0f,$07
  db    $52,$45,$50,$45,$41,$54,$60,$82,$0f,$06,$57,$48,$49,$4c,$45,$60
  db    $76,$0f,$06,$43,$41,$53,$45,$3b,$60,$68,$0f,$06,$45,$4e,$44,$4f
  db    $46,$60,$66,$0f,$03,$4f,$46,$60,$40,$0f,$05,$43,$41,$53,$45,$60
  db    $3c,$0f,$06,$41,$47,$41,$49,$4e,$60,$38,$0f,$06,$4e,$45,$58,$54
  db    $2d,$60,$30,$0f,$06,$55,$4e,$54,$49,$4c,$60,$2a,$0f,$05,$46,$4f
  db    $52,$2d,$60,$1e,$0f,$06,$42,$45,$47,$49,$4e,$60,$1a,$0f,$05,$45
  db    $4c,$53,$45,$60,$0e,$0f,$05,$54,$48,$45,$4e,$60,$0c,$0f,$03,$49
  db    $46,$60,$02,$0f,$03,$3c,$42,$52,$e8,$0e,$08,$3e,$52,$45,$53,$4f
  db    $4c,$56,$45,$d8,$0e,$05,$50,$41,$54,$43,$48,$c0,$0e,$07,$49,$4e
  db    $4c,$49,$4e,$45,$2c,$aa,$0e,$08,$43,$45,$4c,$4c,$2d,$4f,$50,$53
  db    $5e,$0e,$03,$46,$49,$4e,$52,$0e,$05,$4e,$49,$42,$4f,$50,$2a,$0e
  db    $05,$45,$53,$43,$4f,$50,$00,$0e,$04,$45,$53,$43,$2c,$a6,$0d,$04
  db    $4c,$49,$54,$2c,$9e,$0d,$05,$43,$41,$4c,$4c,$2c,$9a,$0d,$03,$4f
  db    $50,$2c,$3a,$0d,$02,$57,$54,$12,$0d,$04,$4f,$50,$45,$4e,$00,$0d
  db    $05,$43,$4c,$4f,$53,$45,$f8,$0c,$05,$41,$4c,$49,$47,$4e,$ea,$0c
  db    $02,$43,$2c,$e2,$0c,$01,$2c,$da,$0c,$05,$41,$4c,$4c,$4f,$54,$d4
  db    $0c,$04,$48,$45,$52,$45,$ce,$0c,$0a,$43,$4f,$4d,$50,$49,$4c,$49
  db    $4e,$47,$3f,$c4,$0c,$03,$2c,$3c,$60,$ba,$0c,$02,$3e,$2c,$b0,$0c
  db    $05,$46,$4f,$55,$4e,$44,$aa,$0c,$05,$46,$49,$4e,$44,$43,$96,$0c
  db    $08,$46,$49,$4e,$44,$2d,$41,$4e,$59,$7e,$0c,$04,$46,$49,$4e,$44
  db    $64,$0c,$05,$4e,$45,$58,$54,$45,$46,$0c,$03,$3e,$58,$54,$3a,$0c
  db    $04,$44,$45,$43,$42,$32,$0c,$05,$2d,$54,$49,$43,$4b,$30,$0c,$04
  db    $49,$4e,$43,$42,$2a,$0c,$05,$2b,$54,$49,$43,$4b,$28,$0c,$04,$57
  db    $4f,$52,$44,$e6,$0b,$02,$43,$48,$d8,$0b,$04,$4d,$4f,$52,$45,$ce
  db    $0b,$06,$41,$43,$43,$45,$50,$54,$58,$0b,$01,$2e,$48,$0b,$02,$55
  db    $2e,$44,$0b,$04,$55,$44,$4f,$54,$2c,$0b,$07,$44,$49,$47,$49,$54
  db    $3e,$43,$1e,$0b,$04,$28,$2e,$22,$29,$0a,$0b,$04,$54,$59,$50,$45
  db    $f6,$0a,$05,$53,$50,$41,$43,$45,$f2,$0a,$02,$43,$52,$ee,$0a,$03
  db    $4b,$45,$59,$e4,$0a,$04,$45,$4d,$49,$54,$dc,$0a,$05,$4d,$4f,$56
  db    $45,$57,$d6,$0a,$04,$43,$4d,$50,$57,$a6,$0a,$03,$43,$4d,$50,$78
  db    $0a,$05,$43,$4f,$55,$4e,$54,$70,$0a,$06,$28,$4c,$4f,$4f,$50,$29
  db    $58,$0a,$06,$54,$49,$4d,$45,$53,$7c,$4c,$0a,$05,$54,$49,$4d,$45
  db    $53,$4a,$0a,$03,$4d,$4f,$44,$46,$0a,$01,$2f,$42,$0a,$04,$2f,$4d
  db    $4f,$44,$14,$0a,$05,$55,$2f,$4d,$4f,$44,$0e,$0a,$06,$55,$4d,$2f
  db    $4d,$4f,$44,$06,$0a,$01,$2a,$02,$0a,$03,$55,$4d,$2a,$f8,$09,$03
  db    $2b,$43,$21,$f2,$09,$02,$43,$21,$ee,$09,$02,$43,$40,$ea,$09,$02
  db    $2b,$21,$e2,$09,$03,$55,$32,$2f,$dc,$09,$02,$32,$2a,$da,$09,$03
  db    $4d,$41,$58,$cc,$09,$03,$4d,$49,$4e,$be,$09,$03,$41,$42,$53,$b4
  db    $09,$01,$3e,$b0,$09,$01,$3c,$9e,$09,$03,$55,$3c,$60,$98,$09,$02
  db    $55,$3c,$9a,$09,$02,$30,$3c,$8e,$09,$02,$3c,$3e,$88,$09,$01,$3d
  db    $84,$09,$02,$30,$3d,$7a,$09,$06,$4e,$45,$47,$41,$54,$45,$78,$09
  db    $04,$2d,$52,$4f,$54,$6e,$09,$04,$3f,$44,$55,$50,$66,$09,$05,$32
  db    $44,$52,$4f,$50,$64,$09,$04,$54,$55,$43,$4b,$60,$09,$03,$4e,$49
  db    $50,$5c,$09,$03,$23,$4c,$42,$58,$09,$03,$49,$53,$50,$54,$09,$06
  db    $27,$46,$4f,$55,$4e,$44,$50,$09,$02,$46,$45,$4c,$09,$07,$53,$41
  db    $56,$45,$4c,$41,$54,$48,$09,$06,$53,$41,$56,$45,$44,$50,$44,$09
  db    $03,$3e,$49,$4e,$40,$09,$04,$23,$53,$52,$43,$3c,$09,$03,$53,$52
  db    $43,$38,$09,$04,$53,$4c,$4f,$54,$34,$09,$05,$43,$45,$4c,$4c,$50
  db    $30,$09,$04,$42,$41,$53,$45,$2c,$09,$06,$4c,$41,$54,$45,$53,$54
  db    $28,$09,$02,$44,$50,$24,$09,$04,$32,$44,$55,$50,$1e,$09,$02,$4f
  db    $52,$18,$09,$01,$2d,$12,$09,$01,$49,$0e,$09,$01,$4a,$0a,$09,$05
  db    $28,$44,$4f,$29,$60,$04,$09,$04,$28,$44,$4f,$29,$06,$09,$03,$58
  db    $52,$60,$00,$09,$02,$58,$52,$02,$09,$04,$21,$52,$2b,$60,$fc,$08
  db    $03,$21,$52,$2b,$fe,$08,$04,$40,$52,$2b,$60,$f8,$08,$03,$40,$52
  db    $2b,$fa,$08,$03,$2d,$2f,$60,$f2,$08,$02,$2d,$2f,$f4,$08,$03,$2b
  db    $2a,$60,$ec,$08,$02,$2b,$2a,$ee,$08,$03,$45,$58,$60,$e6,$08,$02
  db    $45,$58,$e8,$08,$07,$28,$50,$41,$52,$53,$29,$60,$e0,$08,$06,$28
  db    $50,$41,$52,$53,$29,$e2,$08,$07,$28,$46,$49,$4e,$44,$29,$60,$da
  db    $08,$06,$28,$46,$49,$4e,$44,$29,$dc,$08,$07,$43,$4d,$4f,$56,$45
  db    $3e,$60,$d4,$08,$06,$43,$4d,$4f,$56,$45,$3e,$d6,$08,$06,$43,$4d
  db    $4f,$56,$45,$60,$ce,$08,$05,$43,$4d,$4f,$56,$45,$d0,$08,$05,$43
  db    $21,$52,$2d,$60,$c8,$08,$04,$43,$21,$52,$2d,$ca,$08,$05,$43,$21
  db    $52,$2b,$60,$c2,$08,$04,$43,$21,$52,$2b,$c4,$08,$05,$43,$40,$52
  db    $2b,$60,$bc,$08,$04,$43,$40,$52,$2b,$be,$08,$04,$58,$4f,$52,$60
  db    $b8,$08,$03,$58,$4f,$52,$ba,$08,$03,$41,$40,$60,$b2,$08,$02,$41
  db    $40,$b4,$08,$03,$41,$21,$60,$ac,$08,$02,$41,$21,$ae,$08,$02,$21
  db    $60,$a6,$08,$01,$21,$a8,$08,$02,$40,$60,$a0,$08,$01,$40,$a2,$08
  db    $07,$52,$32,$53,$4b,$49,$50,$60,$9a,$08,$06,$52,$32,$53,$4b,$49
  db    $50,$9c,$08,$06,$52,$53,$4b,$49,$50,$60,$96,$08,$05,$52,$53,$4b
  db    $49,$50,$98,$08,$07,$52,$32,$44,$52,$4f,$50,$60,$92,$08,$06,$52
  db    $32,$44,$52,$4f,$50,$94,$08,$06,$52,$44,$52,$4f,$50,$60,$8e,$08
  db    $05,$52,$44,$52,$4f,$50,$90,$08,$02,$4b,$60,$88,$08,$01,$4b,$8a
  db    $08,$04,$4e,$45,$47,$60,$82,$08,$03,$4e,$45,$47,$84,$08,$03,$31
  db    $2b,$60,$7e,$08,$02,$31,$2b,$80,$08,$03,$31,$2d,$60,$78,$08,$02
  db    $31,$2d,$7a,$08,$02,$2b,$60,$74,$08,$01,$2b,$76,$08,$04,$2b,$32
  db    $2f,$60,$70,$08,$03,$2b,$32,$2f,$72,$08,$04,$41,$4e,$44,$60,$6c
  db    $08,$03,$41,$4e,$44,$6e,$08,$07,$49,$4e,$56,$45,$52,$54,$60,$68
  db    $08,$06,$49,$4e,$56,$45,$52,$54,$6a,$08,$05,$4e,$41,$4e,$44,$60
  db    $64,$08,$04,$4e,$41,$4e,$44,$66,$08,$03,$52,$40,$60,$60,$08,$02
  db    $52,$40,$62,$08,$03,$52,$3e,$60,$5c,$08,$02,$52,$3e,$5e,$08,$03
  db    $3e,$52,$60,$58,$08,$02,$3e,$52,$5a,$08,$04,$52,$4f,$54,$60,$50
  db    $08,$03,$52,$4f,$54,$52,$08,$05,$4f,$56,$45,$52,$60,$4a,$08,$04
  db    $4f,$56,$45,$52,$4c,$08,$05,$53,$57,$41,$50,$60,$46,$08,$04,$53
  db    $57,$41,$50,$48,$08,$05,$44,$52,$4f,$50,$60,$42,$08,$04,$44,$52
  db    $4f,$50,$44,$08,$04,$44,$55,$50,$60,$3e,$08,$03,$44,$55,$50,$40
  db    $08,$07,$45,$58,$45,$43,$55,$54,$45,$3c,$08,$05,$44,$4f,$56,$41
  db    $52,$3a,$08,$03,$4c,$49,$54,$38,$08,$00
