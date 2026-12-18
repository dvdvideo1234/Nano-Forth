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
; Forth image  $0836-$1DCA (5525 bytes): code $0836-$1511, glued dictionary $1512-$1DCA
; COLD moves the dictionary to $7749-$7FFF (grows DOWN from $8000); free memory starts at $1512
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $dc,$14,$01,$bc,$01,$ac,$c1,$bf,$ad,$bf,$04,$12,$01,$6c,$04,$12
  db    $01,$2c,$04,$12,$7d,$ad,$04,$12,$d1,$a6,$01,$7c,$04,$12,$d1,$aa
  db    $a1,$77,$c1,$d7,$04,$12,$01,$ac,$04,$12,$01,$7c,$04,$12,$ad,$76
  db    $04,$12,$01,$3c,$04,$12,$c1,$63,$04,$12,$3d,$36,$04,$12,$01,$1c
  db    $04,$12,$c1,$12,$04,$12,$01,$80,$01,$c0,$04,$12,$01,$ec,$04,$12
  db    $01,$80,$c1,$63,$04,$12,$fb,$cf,$01,$c0,$04,$12,$01,$fc,$04,$12
  db    $c1,$f2,$04,$12,$c1,$b2,$04,$12,$33,$bb,$01,$c0,$04,$12,$73,$ab
  db    $01,$c0,$04,$12,$73,$a9,$01,$c0,$04,$12,$f1,$cf,$01,$c0,$04,$12
  db    $ef,$cf,$01,$c0,$04,$12,$01,$5c,$04,$12,$ff,$cf,$01,$c0,$04,$12
  db    $fd,$cf,$01,$c0,$04,$12,$f9,$cf,$01,$c0,$04,$12,$ed,$cf,$01,$c0
  db    $04,$12,$eb,$cf,$01,$c0,$04,$12,$f7,$cf,$01,$c0,$04,$12,$e7,$cf
  db    $01,$c0,$04,$12,$f3,$cf,$01,$c0,$04,$12,$03,$c0,$01,$c0,$04,$12
  db    $07,$c0,$01,$c0,$04,$12,$01,$bc,$04,$12,$01,$9c,$04,$12,$01,$dc
  db    $04,$12,$7b,$ad,$01,$ac,$91,$b2,$01,$fc,$71,$b2,$fd,$d9,$b3,$b2
  db    $01,$7c,$fb,$cf,$01,$c0,$18,$09,$01,$c0,$01,$80,$13,$63,$01,$c0
  db    $a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a,$c1,$d7,$0c,$09,$3c,$08
  db    $12,$15,$0c,$09,$3c,$08,$49,$77,$0c,$09,$3c,$08,$0a,$00,$0c,$09
  db    $3c,$08,$00,$00,$0c,$09,$3c,$08,$00,$00,$0c,$09,$3c,$08,$00,$00
  db    $0c,$09,$3c,$08,$00,$00,$0c,$09,$3c,$08,$00,$00,$0c,$09,$3c,$08
  db    $00,$00,$0c,$09,$3c,$08,$00,$00,$0c,$09,$3c,$08,$00,$00,$10,$09
  db    $3e,$08,$00,$00,$0c,$09,$3c,$08,$00,$00,$0c,$09,$3c,$08,$00,$00
  db    $0c,$09,$3c,$08,$00,$00,$73,$ad,$01,$c0,$7b,$ad,$7d,$6d,$c1,$22
  db    $01,$60,$03,$40,$01,$60,$01,$c0,$d1,$aa,$a1,$77,$ab,$d7,$7b,$d7
  db    $c1,$d7,$ed,$63,$05,$40,$dd,$cf,$03,$00,$db,$cf,$01,$c0,$01,$50
  db    $f3,$0f,$01,$50,$aa,$09,$ed,$0f,$38,$08,$00,$80,$31,$36,$aa,$09
  db    $e3,$0f,$04,$12,$f5,$cf,$01,$c0,$38,$08,$00,$80,$d1,$5a,$01,$70
  db    $38,$08,$00,$80,$d1,$5a,$f5,$7c,$01,$c0,$71,$ad,$eb,$0f,$01,$60
  db    $be,$09,$03,$40,$a8,$09,$01,$c0,$2c,$09,$ce,$09,$05,$40,$01,$20
  db    $03,$00,$8c,$09,$01,$c0,$2c,$09,$ce,$09,$05,$40,$8c,$09,$03,$00
  db    $01,$20,$01,$c0,$2d,$61,$dd,$cf,$01,$10,$7b,$0f,$a1,$6a,$21,$b7
  db    $7b,$12,$2d,$97,$ff,$ac,$01,$fc,$fd,$ac,$01,$fc,$ff,$ac,$c9,$12
  db    $01,$fc,$f1,$cf,$dd,$cf,$1f,$c0,$03,$c0,$01,$c0,$28,$0a,$01,$2c
  db    $f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$dd,$ac,$01,$70,$f3,$0f,$2c,$09
  db    $01,$50,$be,$09,$61,$aa,$01,$d7,$be,$09,$01,$a0,$e4,$09,$71,$ad
  db    $e4,$09,$7b,$ad,$dd,$cf,$01,$70,$36,$0a,$01,$70,$07,$40,$71,$ad
  db    $a8,$09,$71,$ad,$01,$70,$03,$40,$a8,$09,$01,$c0,$44,$0a,$17,$0f
  db    $44,$0a,$01,$2c,$01,$ad,$07,$00,$db,$d6,$3a,$08,$01,$70,$f9,$8f
  db    $c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$2c,$09,$01,$50,$07,$40,$a1,$aa
  db    $dd,$cf,$05,$00,$a1,$22,$db,$cf,$01,$c0,$a1,$6e,$01,$d7,$1a,$0a
  db    $01,$c0,$01,$a0,$a1,$76,$23,$40,$d1,$a6,$01,$70,$1a,$0a,$d1,$a6
  db    $01,$70,$1a,$0a,$20,$09,$96,$09,$07,$40,$8c,$09,$8c,$09,$01,$fc
  db    $d1,$ea,$a1,$7e,$79,$d7,$01,$a0,$db,$0f,$94,$09,$dd,$fc,$01,$c0
  db    $01,$a0,$a1,$76,$25,$40,$d1,$a6,$b1,$7a,$a7,$72,$a1,$d7,$21,$b7
  db    $20,$09,$07,$40,$94,$09,$db,$fc,$01,$c0,$e1,$cf,$a1,$12,$01,$d7
  db    $e1,$cf,$a1,$12,$79,$d7,$01,$a0,$d9,$0f,$94,$09,$dd,$fc,$01,$c0
  db    $0a,$0a,$ed,$cf,$01,$c0,$38,$08,$01,$f0,$73,$a9,$01,$c0,$0c,$09
  db    $3e,$08,$0c,$0b,$38,$08,$04,$f0,$73,$ab,$fd,$c1,$3d,$36,$0c,$09
  db    $3e,$08,$1a,$0b,$13,$c0,$16,$0b,$01,$c0,$3f,$c0,$16,$0b,$01,$c0
  db    $01,$60,$0f,$40,$d1,$a6,$01,$70,$1a,$0a,$16,$0b,$7f,$ad,$79,$ad
  db    $ef,$0f,$4b,$0e,$01,$76,$1a,$0a,$7f,$ad,$71,$ad,$2c,$09,$36,$0b
  db    $e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$e0,$09,$05,$40,$0d,$c0
  db    $01,$12,$5f,$c0,$c1,$12,$40,$09,$3e,$0a,$7b,$ad,$01,$60,$05,$40
  db    $6c,$0b,$03,$00,$01,$20,$01,$70,$5e,$0b,$16,$0b,$01,$c0,$6c,$0b
  db    $a9,$0f,$01,$60,$be,$09,$07,$40,$59,$c0,$16,$0b,$a8,$09,$6c,$0b
  db    $99,$0f,$01,$60,$56,$09,$01,$12,$50,$09,$01,$c0,$dd,$cf,$5c,$09
  db    $1a,$0b,$19,$6c,$b4,$09,$d1,$a6,$13,$7c,$b4,$09,$26,$09,$aa,$09
  db    $4b,$40,$0f,$6c,$b4,$09,$d1,$a6,$01,$70,$fd,$c0,$b4,$09,$26,$09
  db    $1b,$40,$01,$20,$5e,$09,$13,$40,$5e,$09,$01,$80,$5c,$09,$0f,$c0
  db    $0c,$0b,$3f,$c0,$0c,$0b,$0f,$c0,$0c,$0b,$1f,$00,$5e,$09,$9b,$c0
  db    $ce,$09,$15,$40,$01,$60,$0c,$0b,$ff,$c3,$5e,$09,$01,$12,$1e,$0a
  db    $5e,$09,$01,$e0,$5c,$09,$03,$00,$01,$20,$a5,$0f,$01,$20,$ff,$c3
  db    $5e,$09,$8f,$0f,$0c,$09,$3e,$08,$a2,$0b,$58,$09,$01,$c0,$52,$09
  db    $58,$09,$20,$09,$1a,$0a,$01,$c0,$58,$09,$07,$40,$58,$09,$01,$80
  db    $56,$09,$01,$c0,$0d,$c0,$3f,$ac,$52,$09,$58,$09,$20,$09,$58,$09
  db    $e7,$cf,$56,$09,$2c,$09,$80,$09,$7a,$09,$01,$70,$ee,$09,$01,$60
  db    $9f,$c4,$1e,$0a,$9f,$c4,$d1,$ea,$ed,$7c,$bf,$c0,$ef,$cf,$1e,$0a
  db    $9f,$c4,$01,$c0,$7c,$09,$82,$09,$01,$c0,$9f,$c4,$ff,$ac,$f9,$ec
  db    $01,$fc,$9f,$c4,$ff,$ac,$01,$80,$f9,$cf,$01,$fc,$01,$60,$1a,$0a
  db    $3d,$c0,$31,$36,$eb,$12,$2d,$b7,$01,$60,$1a,$0a,$3d,$6c,$31,$36
  db    $e3,$cf,$a1,$12,$01,$d7,$bf,$c1,$31,$36,$bf,$c0,$b4,$09,$05,$40
  db    $e1,$cf,$01,$12,$c1,$12,$74,$09,$9f,$c4,$3a,$09,$f7,$cf,$0b,$40
  db    $6e,$09,$ef,$cf,$73,$ab,$df,$cf,$03,$00,$dd,$2c,$01,$c0,$9e,$0c
  db    $05,$40,$df,$cf,$01,$c0,$60,$0c,$9e,$0c,$05,$40,$df,$cf,$01,$c0
  db    $68,$0c,$dd,$cf,$01,$c0,$74,$09,$60,$0c,$9e,$0c,$68,$0c,$05,$40
  db    $df,$cf,$01,$c0,$9e,$0c,$e1,$cf,$26,$09,$01,$c0,$38,$08,$76,$09
  db    $e1,$cf,$a1,$12,$21,$b7,$38,$08,$ce,$0c,$c3,$0c,$34,$09,$01,$c0
  db    $34,$09,$01,$12,$32,$09,$01,$c0,$f2,$0c,$73,$a9,$e1,$cf,$f1,$0f
  db    $f2,$0c,$1e,$0a,$df,$cf,$e9,$0f,$f2,$0c,$df,$cf,$31,$36,$05,$40
  db    $df,$cf,$f6,$0c,$01,$c0,$dd,$cf,$44,$09,$01,$c0,$f2,$0c,$44,$09
  db    $df,$cf,$fe,$0c,$e3,$cf,$4a,$09,$01,$c0,$e3,$6c,$b4,$09,$09,$40
  db    $01,$20,$38,$08,$00,$10,$01,$c0,$e1,$6c,$b4,$09,$07,$40,$01,$20
  db    $ff,$c1,$01,$c0,$df,$cf,$b4,$09,$05,$40,$1f,$c0,$03,$00,$df,$cf
  db    $01,$c0,$46,$09,$aa,$09,$03,$40,$22,$0d,$4c,$09,$aa,$09,$0b,$40
  db    $df,$6c,$31,$36,$05,$40,$1c,$0d,$22,$0d,$01,$60,$4c,$09,$30,$0d
  db    $32,$0a,$46,$09,$73,$ab,$26,$09,$46,$09,$73,$a9,$4c,$09,$01,$80
  db    $4a,$09,$e5,$6c,$b4,$09,$d1,$a6,$0f,$7c,$b4,$09,$26,$09,$4c,$09
  db    $be,$09,$26,$09,$71,$ad,$17,$c0,$b4,$09,$26,$09,$03,$40,$1c,$0d
  db    $01,$c0,$1c,$0d,$53,$0f,$38,$08,$38,$08,$a8,$0d,$4b,$0f,$46,$09
  db    $aa,$09,$03,$40,$22,$0d,$11,$6c,$ce,$09,$05,$40,$e1,$cf,$03,$00
  db    $df,$cf,$4c,$09,$71,$ad,$ce,$09,$05,$40,$1c,$0d,$22,$0d,$19,$6c
  db    $ce,$09,$07,$40,$19,$c0,$20,$09,$05,$00,$17,$c0,$20,$09,$4c,$09
  db    $30,$0d,$01,$6a,$0c,$0a,$01,$80,$31,$36,$0a,$0a,$17,$7c,$32,$0a
  db    $26,$09,$46,$09,$73,$ab,$26,$09,$46,$09,$73,$a9,$19,$0f,$01,$a0
  db    $0c,$0a,$01,$70,$30,$0d,$0c,$0a,$2c,$09,$0c,$0a,$f5,$cf,$05,$40
  db    $01,$20,$03,$00,$20,$09,$01,$60,$be,$09,$05,$40,$19,$c0,$03,$00
  db    $17,$c0,$01,$12,$b4,$0d,$01,$c0,$01,$a6,$17,$c0,$b4,$09,$13,$40
  db    $01,$26,$09,$40,$01,$67,$04,$0e,$df,$cf,$05,$00,$01,$72,$e1,$cf
  db    $01,$c0,$61,$72,$07,$40,$58,$0d,$dd,$cf,$03,$00,$df,$2c,$01,$c0
  db    $8c,$09,$df,$6c,$b4,$09,$03,$40,$dd,$2c,$01,$c0,$01,$80,$38,$08
  db    $00,$10,$3e,$0a,$e3,$cf,$2e,$0e,$96,$09,$05,$40,$56,$0e,$01,$c0
  db    $ff,$c1,$3e,$0a,$e1,$cf,$2e,$0e,$96,$09,$05,$40,$56,$0e,$01,$c0
  db    $1f,$c0,$3e,$0a,$df,$cf,$2e,$0e,$96,$09,$05,$40,$56,$0e,$01,$c0
  db    $17,$6c,$b4,$09,$05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$58,$0d
  db    $03,$00,$01,$20,$dd,$cf,$01,$c0,$b1,$6a,$01,$72,$62,$0e,$71,$ad
  db    $e1,$cf,$a1,$12,$01,$d7,$e1,$cf,$b4,$09,$ed,$4f,$01,$2c,$38,$08
  db    $fe,$0f,$3f,$36,$d1,$a6,$b1,$7a,$01,$72,$38,$08,$00,$f0,$31,$36
  db    $a1,$12,$a1,$d7,$2d,$97,$1c,$0d,$f2,$0c,$d1,$a6,$01,$70,$20,$09
  db    $e1,$cf,$20,$09,$d9,$0f,$1c,$0d,$71,$ad,$f2,$0c,$e1,$cf,$01,$12
  db    $20,$09,$38,$08,$fe,$0f,$31,$36,$26,$09,$df,$cf,$26,$09,$f9,$0d
  db    $1c,$0d,$f2,$0c,$38,$08,$01,$40,$ef,$0d,$cb,$0f,$1c,$0d,$f2,$0c
  db    $df,$cf,$fe,$0c,$71,$ad,$bf,$0f,$1c,$0d,$d1,$0d,$1c,$0d,$f2,$0c
  db    $df,$cf,$fe,$0c,$f2,$0c,$7d,$ad,$38,$08,$00,$40,$b9,$0f,$10,$0f
  db    $38,$08,$00,$80,$b1,$0f,$dd,$cf,$ad,$0f,$dd,$cf,$01,$c0,$38,$08
  db    $4c,$08,$e1,$cf,$01,$12,$ae,$0e,$38,$08,$ba,$08,$e1,$cf,$01,$12
  db    $ae,$0e,$1c,$0d,$38,$08,$03,$40,$fe,$0c,$f2,$0c,$df,$cf,$fe,$0c
  db    $e1,$cf,$ef,$0d,$a7,$0f,$e1,$cf,$58,$0d,$96,$09,$05,$40,$dc,$0e
  db    $f9,$0f,$01,$c0,$1c,$0d,$f2,$0c,$38,$08,$01,$40,$fe,$0c,$7d,$ad
  db    $dd,$cf,$ec,$0e,$51,$0f,$38,$08,$06,$09,$e1,$cf,$01,$12,$ae,$0e
  db    $1c,$0d,$59,$0d,$38,$08,$88,$0a,$a8,$0d,$38,$08,$00,$40,$47,$0f
  db    $01,$a0,$f2,$0c,$dd,$cf,$06,$0d,$10,$0c,$0b,$40,$14,$0c,$a1,$76
  db    $b4,$09,$aa,$09,$03,$00,$dd,$cf,$09,$40,$14,$0c,$06,$0d,$1e,$0c
  db    $e7,$0f,$1e,$0c,$f2,$0c,$d1,$a6,$01,$70,$20,$09,$01,$80,$71,$ad
  db    $1e,$0a,$0e,$0d,$c1,$72,$38,$08,$4a,$0b,$a8,$0d,$43,$c0,$a6,$0f
  db    $01,$c0,$10,$0c,$0b,$40,$14,$0c,$51,$c0,$b4,$09,$aa,$09,$03,$00
  db    $dd,$cf,$05,$40,$1e,$0c,$eb,$0f,$1f,$0c,$38,$08,$e8,$0f,$3a,$08
  db    $01,$c0,$dd,$cf,$56,$09,$01,$c0,$38,$08,$08,$10,$3a,$08,$01,$c0
  db    $17,$c0,$3f,$0d,$3a,$09,$72,$0c,$89,$0d,$ac,$0d,$01,$c0,$1c,$0d
  db    $30,$0b,$5a,$0c,$36,$0b,$4a,$0b,$02,$20,$3f,$00,$2a,$0b,$dd,$cf
  db    $56,$09,$e2,$0c,$0b,$40,$64,$09,$32,$09,$6a,$09,$38,$09,$9c,$0c
  db    $01,$c0,$2a,$0c,$01,$20,$9f,$c4,$1a,$0a,$e3,$cf,$01,$12,$3a,$09
  db    $71,$ad,$20,$09,$01,$60,$38,$09,$9f,$c4,$1a,$0a,$d1,$a6,$01,$70
  db    $1e,$0a,$7b,$ad,$71,$6d,$9f,$c4,$1a,$0a,$eb,$12,$2f,$97,$9f,$c4
  db    $d1,$ea,$01,$70,$9f,$c4,$1a,$0a,$ed,$cf,$01,$c0,$1c,$0d,$0e,$0d
  db    $f2,$0c,$bf,$0f,$b1,$7a,$c1,$72,$1c,$0d,$f2,$0c,$62,$09,$3a,$09
  db    $68,$09,$82,$10,$31,$0c,$e5,$0f,$17,$c0,$58,$0d,$f9,$0b,$82,$10
  db    $38,$08,$16,$09,$fd,$0c,$2a,$0c,$01,$20,$b4,$0c,$aa,$09,$05,$40
  db    $24,$10,$dd,$cf,$01,$c0,$ac,$10,$ac,$0d,$01,$c0,$1f,$c0,$3e,$09
  db    $01,$c0,$13,$c0,$3e,$09,$01,$c0,$3b,$09,$3f,$c0,$01,$c0,$5f,$c0
  db    $20,$09,$13,$6c,$f5,$cf,$03,$40,$01,$c0,$21,$c0,$20,$09,$9b,$cf
  db    $37,$36,$33,$c0,$f5,$cf,$05,$40,$13,$c0,$c1,$12,$db,$2c,$01,$c0
  db    $f1,$ff,$e1,$f7,$c1,$ff,$ef,$cf,$dd,$cd,$31,$36,$0b,$40,$71,$ad
  db    $dd,$cf,$1f,$c0,$03,$c0,$01,$2c,$01,$60,$d4,$10,$ef,$6c,$f5,$cf
  db    $0d,$40,$8c,$09,$71,$ad,$dd,$cf,$1f,$c0,$03,$c0,$01,$2c,$01,$26
  db    $45,$c0,$b4,$09,$11,$40,$01,$28,$01,$80,$fd,$c1,$3f,$36,$f1,$ec
  db    $dd,$cf,$dd,$cf,$01,$c0,$47,$c0,$b4,$09,$0b,$40,$1f,$2c,$f1,$cf
  db    $dd,$cf,$dd,$cf,$01,$c0,$f6,$10,$01,$c0,$7c,$0a,$ff,$ac,$fc,$10
  db    $7d,$12,$01,$60,$aa,$09,$03,$40,$01,$ec,$13,$c0,$f1,$cf,$dd,$ac
  db    $71,$ad,$01,$70,$50,$11,$d1,$a6,$01,$70,$05,$40,$dd,$2c,$01,$c0
  db    $01,$80,$1a,$0a,$45,$6c,$b4,$09,$71,$ad,$47,$c0,$b4,$09,$26,$09
  db    $21,$08,$01,$60,$1b,$40,$d1,$a6,$01,$70,$1a,$0a,$59,$c0,$b4,$09
  db    $0f,$40,$01,$80,$7f,$ad,$71,$ad,$58,$11,$71,$ad,$a8,$09,$7d,$ad
  db    $58,$11,$01,$c0,$5a,$0c,$88,$11,$05,$40,$01,$20,$24,$10,$01,$c0
  db    $5a,$0c,$88,$11,$07,$40,$01,$20,$24,$10,$01,$c0,$ac,$0d,$01,$c0
  db    $21,$61,$a1,$76,$a1,$12,$21,$b7,$0f,$7c,$ab,$12,$01,$c0,$01,$70
  db    $56,$09,$01,$70,$50,$09,$01,$c0,$52,$09,$01,$a0,$58,$09,$01,$a0
  db    $38,$08,$d4,$11,$01,$a0,$98,$0b,$2a,$0c,$1a,$0a,$0f,$40,$76,$09
  db    $c6,$11,$aa,$11,$3a,$08,$b6,$11,$a8,$0d,$ed,$0f,$01,$c0,$01,$70
  db    $a7,$0c,$01,$70,$a0,$0a,$de,$11,$01,$c0,$1c,$0d,$f2,$0c,$62,$09
  db    $3a,$09,$68,$09,$f2,$0c,$e1,$cf,$01,$12,$48,$10,$60,$0c,$f2,$0c
  db    $4c,$10,$38,$08,$04,$12,$a8,$0d,$9d,$0a,$1c,$0d,$f2,$0c,$48,$10
  db    $60,$0c,$f2,$0c,$4c,$10,$38,$08,$08,$12,$a8,$0d,$75,$c0,$a6,$0f
  db    $01,$c0,$dd,$cf,$0d,$0b,$df,$cf,$09,$0b,$e1,$cf,$05,$0b,$e3,$cf
  db    $01,$0b,$e5,$cf,$fd,$0a,$09,$c0,$f9,$0a,$0b,$c0,$f5,$0a,$0d,$c0
  db    $f1,$0a,$0f,$c0,$ed,$0a,$11,$c0,$e9,$0a,$13,$c0,$e5,$0a,$15,$c0
  db    $e1,$0a,$17,$c0,$dd,$0a,$19,$c0,$d9,$0a,$1b,$c0,$d5,$0a,$1d,$c0
  db    $d1,$0a,$dd,$cf,$b4,$0d,$01,$c0,$df,$cf,$b4,$0d,$01,$c0,$e1,$cf
  db    $b4,$0d,$01,$c0,$e3,$cf,$b4,$0d,$01,$c0,$e5,$cf,$b4,$0d,$01,$c0
  db    $09,$c0,$b4,$0d,$01,$c0,$0b,$c0,$b4,$0d,$01,$c0,$0d,$c0,$b4,$0d
  db    $01,$c0,$0f,$c0,$b4,$0d,$01,$c0,$11,$c0,$b4,$0d,$01,$c0,$13,$c0
  db    $b4,$0d,$01,$c0,$15,$c0,$b4,$0d,$01,$c0,$17,$c0,$b4,$0d,$01,$c0
  db    $19,$c0,$b4,$0d,$01,$c0,$1b,$c0,$b4,$0d,$01,$c0,$1d,$c0,$b4,$0d
  db    $01,$c0,$96,$09,$0b,$40,$01,$80,$7b,$ad,$e8,$12,$01,$70,$fe,$0c
  db    $01,$c0,$0e,$0d,$01,$68,$0a,$0a,$f2,$0c,$01,$12,$48,$10,$01,$68
  db    $3f,$c0,$32,$0a,$3a,$09,$01,$60,$1a,$0a,$d1,$aa,$a1,$77,$01,$d7
  db    $26,$09,$71,$ad,$1e,$0a,$e8,$12,$01,$c0,$01,$c0,$73,$a9,$01,$c0
  db    $38,$08,$3c,$08,$df,$cf,$f8,$12,$cf,$09,$38,$08,$16,$09,$df,$cf
  db    $f8,$12,$dd,$cf,$c3,$09,$38,$08,$3e,$08,$df,$cf,$f8,$12,$38,$08
  db    $20,$13,$b5,$09,$38,$08,$0c,$09,$38,$08,$3c,$08,$e1,$cf,$f8,$12
  db    $a7,$09,$38,$08,$0c,$09,$38,$08,$3e,$08,$e1,$cf,$f8,$12,$99,$09
  db    $38,$08,$10,$09,$38,$08,$3e,$08,$e1,$cf,$f8,$12,$8b,$09,$38,$08
  db    $14,$09,$38,$08,$0c,$09,$38,$08,$3c,$08,$e3,$cf,$f8,$12,$79,$09
  db    $38,$08,$14,$09,$38,$08,$0c,$09,$38,$08,$3e,$08,$e3,$cf,$f8,$12
  db    $67,$09,$2a,$0c,$01,$20,$b4,$0c,$aa,$09,$09,$40,$01,$20,$24,$10
  db    $dd,$cf,$01,$c0,$70,$09,$1a,$0a,$bf,$c1,$31,$36,$3f,$c0,$3e,$0a
  db    $8c,$09,$d1,$aa,$a1,$77,$6b,$d7,$ce,$09,$09,$40,$21,$27,$24,$10
  db    $dd,$cf,$01,$c0,$01,$70,$0a,$0a,$20,$09,$01,$c0,$df,$cf,$98,$13
  db    $96,$09,$03,$40,$3a,$08,$01,$c0,$e1,$cf,$98,$13,$96,$09,$03,$40
  db    $3a,$08,$01,$c0,$df,$cf,$98,$13,$96,$09,$03,$40,$a8,$0d,$01,$c0
  db    $e1,$cf,$98,$13,$96,$09,$03,$40,$a8,$0d,$01,$c0,$ac,$10,$e1,$cf
  db    $a1,$12,$2d,$97,$ac,$10,$e1,$cf,$01,$12,$ac,$0d,$38,$08,$22,$13
  db    $91,$09,$38,$08,$0a,$f0,$73,$ab,$fd,$c1,$3d,$36,$38,$08,$08,$f0
  db    $73,$a9,$38,$08,$08,$f0,$73,$ab,$fd,$c1,$31,$36,$aa,$09,$01,$c0
  db    $dd,$cf,$86,$09,$18,$14,$96,$09,$31,$40,$13,$6c,$b4,$09,$05,$40
  db    $db,$2c,$01,$c0,$19,$6c,$b4,$09,$05,$40,$01,$20,$1b,$00,$88,$09
  db    $9b,$c0,$ce,$09,$11,$40,$5f,$c5,$88,$09,$01,$12,$1e,$0a,$88,$09
  db    $01,$e0,$86,$09,$03,$00,$01,$20,$cb,$0f,$88,$09,$aa,$09,$aa,$09
  db    $01,$c0,$22,$14,$aa,$09,$0f,$40,$4a,$0b,$07,$6e,$6f,$20,$66,$69
  db    $6c,$65,$2a,$0b,$01,$c0,$36,$14,$09,$40,$5f,$c5,$88,$09,$de,$11
  db    $f5,$0f,$01,$c0,$9f,$c0,$2c,$0c,$78,$14,$01,$c0,$3a,$09,$01,$60
  db    $1a,$0a,$15,$40,$01,$66,$1a,$0a,$3d,$c0,$3b,$36,$eb,$d7,$01,$d7
  db    $36,$0b,$30,$0b,$7e,$0c,$e7,$0f,$01,$20,$2a,$0b,$01,$c0,$0c,$0c
  db    $2a,$0b,$ee,$11,$e2,$0c,$aa,$09,$07,$40,$4a,$0b,$03,$20,$6f,$6b
  db    $2a,$0b,$eb,$0f,$01,$c0,$9c,$0c,$34,$09,$e1,$cf,$01,$12,$3a,$09
  db    $34,$09,$73,$ab,$ed,$cf,$4a,$0b,$1f,$4e,$49,$42,$46,$4f,$52,$54
  db    $48,$20,$6f,$6e,$20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62
  db    $62,$6c,$65,$20,$6f,$70,$73,$29,$2a,$0b,$b3,$0f,$b7,$08,$04,$43
  db    $4f,$4c,$44,$dc,$14,$04,$51,$55,$49,$54,$c4,$14,$05,$57,$4f,$52
  db    $44,$53,$a2,$14,$04,$4c,$4f,$41,$44,$9a,$14,$07,$49,$4e,$43,$4c
  db    $55,$44,$45,$78,$14,$05,$46,$4c,$49,$4e,$45,$36,$14,$05,$46,$4f
  db    $50,$45,$4e,$22,$14,$04,$46,$4b,$45,$59,$18,$14,$03,$49,$53,$60
  db    $0a,$14,$02,$49,$53,$02,$14,$03,$41,$54,$60,$f6,$13,$03,$54,$4f
  db    $60,$ea,$13,$02,$41,$54,$de,$13,$02,$54,$4f,$d2,$13,$02,$4d,$54
  db    $98,$13,$05,$56,$51,$55,$41,$4e,$86,$13,$04,$51,$55,$41,$4e,$74
  db    $13,$05,$50,$4f,$49,$4e,$54,$66,$13,$06,$56,$45,$43,$54,$4f,$52
  db    $58,$13,$05,$56,$41,$4c,$55,$45,$4a,$13,$05,$44,$45,$46,$45,$52
  db    $3c,$13,$07,$56,$41,$52,$49,$41,$42,$4c,$30,$13,$04,$43,$4e,$53
  db    $54,$26,$13,$07,$43,$4f,$4e,$53,$54,$41,$4e,$26,$13,$05,$53,$54
  db    $4f,$52,$45,$22,$13,$04,$4e,$4f,$4f,$50,$20,$13,$04,$4d,$54,$48
  db    $44,$f8,$12,$04,$2c,$41,$4c,$4c,$e8,$12,$04,$51,$2d,$2f,$60,$e2
  db    $12,$05,$51,$21,$52,$2d,$60,$dc,$12,$04,$51,$2b,$2a,$60,$d6,$12
  db    $06,$51,$43,$40,$52,$2b,$60,$d0,$12,$06,$51,$43,$21,$52,$2b,$60
  db    $ca,$12,$03,$51,$4b,$60,$c4,$12,$06,$51,$43,$21,$52,$2d,$60,$be
  db    $12,$06,$51,$46,$49,$4e,$44,$60,$b8,$12,$04,$51,$55,$3c,$60,$b2
  db    $12,$04,$51,$45,$58,$60,$ac,$12,$04,$51,$41,$21,$60,$a6,$12,$04
  db    $51,$41,$40,$60,$a0,$12,$07,$51,$43,$4d,$4f,$56,$45,$60,$9a,$12
  db    $07,$51,$43,$4d,$4f,$56,$55,$60,$94,$12,$05,$51,$43,$4d,$50,$60
  db    $8e,$12,$06,$51,$50,$41,$52,$53,$60,$88,$12,$07,$51,$52,$44,$52
  db    $4f,$50,$60,$84,$12,$04,$51,$31,$50,$60,$80,$12,$04,$51,$58,$52
  db    $60,$7c,$12,$05,$51,$52,$45,$54,$60,$78,$12,$06,$51,$52,$4c,$44
  db    $50,$60,$74,$12,$05,$51,$50,$53,$48,$60,$70,$12,$06,$51,$52,$53
  db    $54,$50,$60,$6c,$12,$05,$51,$49,$46,$4d,$60,$68,$12,$05,$51,$50
  db    $4f,$50,$60,$64,$12,$05,$51,$44,$55,$50,$60,$60,$12,$05,$51,$58
  db    $4f,$52,$60,$5c,$12,$04,$51,$49,$46,$60,$58,$12,$05,$51,$4e,$4e
  db    $44,$60,$54,$12,$06,$51,$44,$52,$4f,$50,$60,$50,$12,$05,$51,$50
  db    $32,$44,$60,$4c,$12,$05,$51,$4a,$4d,$50,$60,$48,$12,$02,$4d,$3a
  db    $30,$12,$02,$4e,$3a,$10,$12,$05,$44,$4f,$54,$58,$54,$08,$12,$05
  db    $44,$4f,$4e,$49,$42,$04,$12,$06,$28,$45,$56,$41,$4c,$29,$ee,$11
  db    $04,$45,$56,$41,$4c,$de,$11,$05,$49,$52,$45,$53,$54,$d4,$11,$05
  db    $4f,$50,$45,$52,$5b,$c6,$11,$04,$4e,$55,$4d,$43,$b6,$11,$04,$4e
  db    $55,$4d,$49,$aa,$11,$06,$4e,$55,$4d,$42,$45,$52,$88,$11,$04,$28
  db    $55,$23,$29,$58,$11,$05,$28,$4e,$55,$4d,$29,$50,$11,$05,$28,$44
  db    $49,$47,$29,$fc,$10,$06,$28,$46,$41,$49,$4c,$29,$f6,$10,$04,$3e
  db    $44,$49,$47,$d4,$10,$02,$42,$4c,$d0,$10,$05,$43,$45,$4c,$4c,$53
  db    $ce,$10,$07,$44,$45,$43,$49,$4d,$41,$4c,$c8,$10,$03,$48,$45,$58
  db    $c2,$10,$04,$5b,$27,$5d,$60,$bc,$10,$01,$27,$ac,$10,$06,$43,$52
  db    $45,$41,$54,$45,$a4,$10,$02,$3b,$60,$9e,$10,$02,$3a,$60,$9c,$10
  db    $01,$3a,$8e,$10,$05,$44,$4f,$43,$4f,$4e,$8a,$10,$06,$48,$45,$41
  db    $44,$45,$52,$82,$10,$04,$28,$3d,$3a,$29,$4c,$10,$02,$3d,$3a,$48
  db    $10,$03,$45,$52,$52,$24,$10,$07,$4c,$49,$54,$45,$52,$41,$60,$20
  db    $10,$07,$52,$45,$43,$55,$52,$53,$60,$1a,$10,$05,$45,$58,$49,$54
  db    $60,$16,$10,$02,$5c,$60,$0e,$10,$01,$5c,$08,$10,$02,$28,$60,$00
  db    $10,$01,$28,$e8,$0f,$03,$2e,$22,$60,$dc,$0f,$04,$2c,$53,$54,$52
  db    $a6,$0f,$05,$4c,$4f,$4f,$50,$60,$9a,$0f,$03,$44,$4f,$60,$8c,$0f
  db    $07,$52,$45,$50,$45,$41,$54,$60,$86,$0f,$06,$57,$48,$49,$4c,$45
  db    $60,$7a,$0f,$06,$43,$41,$53,$45,$3b,$60,$6c,$0f,$06,$45,$4e,$44
  db    $4f,$46,$60,$6a,$0f,$03,$4f,$46,$60,$44,$0f,$05,$43,$41,$53,$45
  db    $60,$40,$0f,$06,$41,$47,$41,$49,$4e,$60,$3c,$0f,$06,$4e,$45,$58
  db    $54,$2d,$60,$34,$0f,$06,$55,$4e,$54,$49,$4c,$60,$2e,$0f,$05,$46
  db    $4f,$52,$2d,$60,$22,$0f,$06,$42,$45,$47,$49,$4e,$60,$1e,$0f,$05
  db    $45,$4c,$53,$45,$60,$12,$0f,$05,$54,$48,$45,$4e,$60,$10,$0f,$03
  db    $49,$46,$60,$06,$0f,$03,$3c,$42,$52,$ec,$0e,$07,$3e,$52,$45,$53
  db    $4f,$4c,$56,$dc,$0e,$05,$50,$41,$54,$43,$48,$c4,$0e,$07,$49,$4e
  db    $4c,$49,$4e,$45,$2c,$ae,$0e,$07,$43,$45,$4c,$4c,$2d,$4f,$50,$62
  db    $0e,$03,$46,$49,$4e,$56,$0e,$05,$4e,$49,$42,$4f,$50,$2e,$0e,$05
  db    $45,$53,$43,$4f,$50,$04,$0e,$04,$45,$53,$43,$2c,$b4,$0d,$04,$4c
  db    $49,$54,$2c,$ac,$0d,$05,$43,$41,$4c,$4c,$2c,$a8,$0d,$03,$4f,$50
  db    $2c,$58,$0d,$02,$57,$54,$30,$0d,$04,$4f,$50,$45,$4e,$22,$0d,$05
  db    $43,$4c,$4f,$53,$45,$1c,$0d,$05,$41,$4c,$49,$47,$4e,$0e,$0d,$02
  db    $43,$2c,$06,$0d,$01,$2c,$fe,$0c,$05,$41,$4c,$4c,$4f,$54,$f6,$0c
  db    $04,$48,$45,$52,$45,$f2,$0c,$07,$43,$4f,$4d,$50,$49,$4c,$49,$e2
  db    $0c,$05,$46,$49,$4e,$44,$43,$ce,$0c,$02,$3e,$2c,$cc,$0c,$07,$46
  db    $49,$4e,$44,$2d,$41,$4e,$b4,$0c,$04,$46,$49,$4e,$44,$9e,$0c,$03
  db    $2c,$3c,$60,$9c,$0c,$05,$4e,$45,$58,$54,$45,$7e,$0c,$03,$3e,$58
  db    $54,$72,$0c,$04,$44,$45,$43,$42,$6a,$0c,$05,$2d,$54,$49,$43,$4b
  db    $68,$0c,$04,$49,$4e,$43,$42,$62,$0c,$05,$2b,$54,$49,$43,$4b,$60
  db    $0c,$05,$54,$4f,$4b,$45,$4e,$5a,$0c,$06,$28,$57,$4f,$52,$44,$29
  db    $2c,$0c,$04,$57,$4f,$52,$44,$2a,$0c,$03,$2b,$49,$4e,$1e,$0c,$02
  db    $43,$48,$14,$0c,$04,$4d,$4f,$52,$45,$10,$0c,$26,$41,$43,$43,$45
  db    $50,$54,$0c,$0c,$04,$41,$43,$43,$45,$a2,$0b,$04,$3e,$54,$49,$42
  db    $98,$0b,$01,$2e,$88,$0b,$02,$55,$2e,$84,$0b,$04,$55,$44,$4f,$54
  db    $6c,$0b,$07,$44,$49,$47,$49,$54,$3e,$43,$5e,$0b,$04,$28,$2e,$22
  db    $29,$4a,$0b,$04,$54,$59,$50,$45,$36,$0b,$05,$53,$50,$41,$43,$45
  db    $30,$0b,$02,$43,$52,$2a,$0b,$23,$4b,$45,$59,$26,$0b,$04,$42,$4b
  db    $45,$59,$1a,$0b,$24,$45,$4d,$49,$54,$16,$0b,$05,$42,$45,$4d,$49
  db    $54,$0c,$0b,$05,$4d,$4f,$56,$45,$57,$06,$0b,$04,$43,$4d,$50,$57
  db    $d6,$0a,$03,$43,$4d,$50,$a8,$0a,$05,$43,$4f,$55,$4e,$54,$a0,$0a
  db    $06,$28,$4c,$4f,$4f,$50,$29,$88,$0a,$06,$54,$49,$4d,$45,$53,$7c
  db    $7c,$0a,$05,$54,$49,$4d,$45,$53,$7a,$0a,$03,$4d,$4f,$44,$76,$0a
  db    $01,$2f,$72,$0a,$04,$2f,$4d,$4f,$44,$44,$0a,$05,$55,$2f,$4d,$4f
  db    $44,$3e,$0a,$06,$55,$4d,$2f,$4d,$4f,$44,$36,$0a,$01,$2a,$32,$0a
  db    $03,$55,$4d,$2a,$28,$0a,$03,$2b,$43,$21,$22,$0a,$02,$43,$21,$1e
  db    $0a,$02,$43,$40,$1a,$0a,$02,$2b,$21,$12,$0a,$03,$55,$32,$2f,$0c
  db    $0a,$02,$32,$2a,$0a,$0a,$03,$4d,$41,$58,$fc,$09,$03,$4d,$49,$4e
  db    $ee,$09,$03,$41,$42,$53,$e4,$09,$01,$3e,$e0,$09,$01,$3c,$ce,$09
  db    $03,$55,$3c,$60,$c8,$09,$02,$55,$3c,$ca,$09,$02,$30,$3c,$be,$09
  db    $02,$3c,$3e,$b8,$09,$01,$3d,$b4,$09,$02,$30,$3d,$aa,$09,$06,$4e
  db    $45,$47,$41,$54,$45,$a8,$09,$04,$2d,$52,$4f,$54,$9e,$09,$04,$3f
  db    $44,$55,$50,$96,$09,$05,$32,$44,$52,$4f,$50,$94,$09,$04,$54,$55
  db    $43,$4b,$90,$09,$03,$4e,$49,$50,$8c,$09,$23,$23,$4c,$42,$88,$09
  db    $24,$54,$4f,$4b,$4c,$82,$09,$24,$54,$4f,$4b,$41,$7c,$09,$25,$46
  db    $4f,$55,$4e,$44,$76,$09,$22,$46,$45,$70,$09,$27,$53,$41,$56,$45
  db    $4c,$41,$54,$6a,$09,$26,$53,$41,$56,$45,$44,$50,$64,$09,$24,$23
  db    $54,$49,$42,$5e,$09,$24,$4c,$54,$49,$42,$58,$09,$24,$45,$54,$49
  db    $42,$52,$09,$24,$53,$4c,$4f,$54,$4c,$09,$25,$43,$45,$4c,$4c,$50
  db    $46,$09,$24,$42,$41,$53,$45,$40,$09,$26,$4c,$41,$54,$45,$53,$54
  db    $3a,$09,$22,$44,$50,$34,$09,$04,$32,$44,$55,$50,$2c,$09,$02,$4f
  db    $52,$26,$09,$01,$2d,$20,$09,$01,$49,$1c,$09,$01,$4a,$18,$09,$05
  db    $44,$4f,$56,$41,$52,$16,$09,$05,$41,$54,$41,$44,$52,$14,$09,$07
  db    $53,$45,$54,$50,$4f,$49,$4e,$10,$09,$05,$54,$4f,$53,$45,$54,$0c
  db    $09,$05,$28,$44,$4f,$29,$60,$06,$09,$04,$28,$44,$4f,$29,$08,$09
  db    $03,$58,$52,$60,$02,$09,$02,$58,$52,$04,$09,$04,$21,$52,$2b,$60
  db    $fe,$08,$03,$21,$52,$2b,$00,$09,$04,$40,$52,$2b,$60,$fa,$08,$03
  db    $40,$52,$2b,$fc,$08,$03,$2d,$2f,$60,$f4,$08,$02,$2d,$2f,$f6,$08
  db    $03,$2b,$2a,$60,$ee,$08,$02,$2b,$2a,$f0,$08,$03,$45,$58,$60,$e8
  db    $08,$02,$45,$58,$ea,$08,$07,$28,$50,$41,$52,$53,$29,$60,$e2,$08
  db    $06,$28,$50,$41,$52,$53,$29,$e4,$08,$07,$28,$46,$49,$4e,$44,$29
  db    $60,$dc,$08,$06,$28,$46,$49,$4e,$44,$29,$de,$08,$07,$43,$4d,$4f
  db    $56,$45,$3e,$60,$d6,$08,$06,$43,$4d,$4f,$56,$45,$3e,$d8,$08,$06
  db    $43,$4d,$4f,$56,$45,$60,$d0,$08,$05,$43,$4d,$4f,$56,$45,$d2,$08
  db    $05,$43,$21,$52,$2d,$60,$ca,$08,$04,$43,$21,$52,$2d,$cc,$08,$05
  db    $43,$21,$52,$2b,$60,$c4,$08,$04,$43,$21,$52,$2b,$c6,$08,$05,$43
  db    $40,$52,$2b,$60,$be,$08,$04,$43,$40,$52,$2b,$c0,$08,$04,$58,$4f
  db    $52,$60,$ba,$08,$03,$58,$4f,$52,$bc,$08,$03,$41,$40,$60,$b4,$08
  db    $02,$41,$40,$b6,$08,$03,$41,$21,$60,$ae,$08,$02,$41,$21,$b0,$08
  db    $02,$21,$60,$a8,$08,$01,$21,$aa,$08,$02,$40,$60,$a2,$08,$01,$40
  db    $a4,$08,$07,$52,$32,$53,$4b,$49,$50,$60,$9c,$08,$06,$52,$32,$53
  db    $4b,$49,$50,$9e,$08,$06,$52,$53,$4b,$49,$50,$60,$98,$08,$05,$52
  db    $53,$4b,$49,$50,$9a,$08,$07,$52,$32,$44,$52,$4f,$50,$60,$94,$08
  db    $06,$52,$32,$44,$52,$4f,$50,$96,$08,$06,$52,$44,$52,$4f,$50,$60
  db    $90,$08,$05,$52,$44,$52,$4f,$50,$92,$08,$02,$4b,$60,$8a,$08,$01
  db    $4b,$8c,$08,$04,$4e,$45,$47,$60,$84,$08,$03,$4e,$45,$47,$86,$08
  db    $03,$31,$2b,$60,$80,$08,$02,$31,$2b,$82,$08,$03,$31,$2d,$60,$7a
  db    $08,$02,$31,$2d,$7c,$08,$02,$2b,$60,$76,$08,$01,$2b,$78,$08,$04
  db    $2b,$32,$2f,$60,$72,$08,$03,$2b,$32,$2f,$74,$08,$04,$41,$4e,$44
  db    $60,$6e,$08,$03,$41,$4e,$44,$70,$08,$07,$49,$4e,$56,$45,$52,$54
  db    $60,$6a,$08,$06,$49,$4e,$56,$45,$52,$54,$6c,$08,$05,$4e,$41,$4e
  db    $44,$60,$66,$08,$04,$4e,$41,$4e,$44,$68,$08,$03,$52,$40,$60,$62
  db    $08,$02,$52,$40,$64,$08,$03,$52,$3e,$60,$5e,$08,$02,$52,$3e,$60
  db    $08,$03,$3e,$52,$60,$5a,$08,$02,$3e,$52,$5c,$08,$04,$52,$4f,$54
  db    $60,$52,$08,$03,$52,$4f,$54,$54,$08,$05,$4f,$56,$45,$52,$60,$4c
  db    $08,$04,$4f,$56,$45,$52,$4e,$08,$05,$53,$57,$41,$50,$60,$48,$08
  db    $04,$53,$57,$41,$50,$4a,$08,$05,$44,$52,$4f,$50,$60,$44,$08,$04
  db    $44,$52,$4f,$50,$46,$08,$04,$44,$55,$50,$60,$40,$08,$03,$44,$55
  db    $50,$42,$08,$06,$54,$4f,$47,$45,$54,$58,$3e,$08,$05,$54,$4f,$47
  db    $45,$54,$3c,$08,$07,$45,$58,$45,$43,$55,$54,$45,$3a,$08,$03,$4c
  db    $49,$54,$38,$08,$00
