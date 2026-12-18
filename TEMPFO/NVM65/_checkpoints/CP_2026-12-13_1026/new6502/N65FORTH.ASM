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

x_find:               ; FIND ( s t -- a 1 | s 0 )  A register: after the name (found) / the terminating 0 (not found);   entry [type|len][name][xt:2] (SSSSS = bytes after the name: 2 = xt, 3 = xt + MTD)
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
  txa                 ; x = header byte: SSSSS = bytes after the name (bits 3-7) + length LLL (bits 0-2)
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
  bcc   fnd_lp
  inc   dst_hi
fnd_lp:
  ldy   #0
  lda   (dst_lo),y
  beq   fnd_no
  tax
  and   #$07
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
  and   #$07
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
; Forth image  $082C-$1F1D (5874 bytes): code $082C-$1587, glued dictionary $1588-$1F1D
; COLD moves the dictionary to $766C-$7FFF (grows DOWN from $8000); free memory starts at $1588
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $4e,$15,$01,$bc,$01,$ac,$2e,$12,$01,$6c,$2e,$12,$01,$2c,$2e,$12
  db    $7d,$ad,$2e,$12,$d1,$a6,$01,$7c,$2e,$12,$d1,$aa,$a1,$77,$c1,$d7
  db    $2e,$12,$01,$ac,$2e,$12,$01,$7c,$2e,$12,$ad,$76,$2e,$12,$01,$3c
  db    $2e,$12,$c1,$63,$2e,$12,$3d,$36,$2e,$12,$01,$1c,$2e,$12,$c1,$12
  db    $2e,$12,$01,$80,$01,$c0,$2e,$12,$01,$ec,$2e,$12,$01,$80,$c1,$63
  db    $2e,$12,$fb,$cf,$01,$c0,$2e,$12,$01,$fc,$2e,$12,$c1,$f2,$2e,$12
  db    $c1,$b2,$2e,$12,$33,$bb,$01,$c0,$2e,$12,$73,$ab,$01,$c0,$2e,$12
  db    $73,$a9,$01,$c0,$2e,$12,$f1,$cf,$01,$c0,$2e,$12,$ef,$cf,$01,$c0
  db    $2e,$12,$01,$5c,$2e,$12,$ff,$cf,$01,$c0,$2e,$12,$fd,$cf,$01,$c0
  db    $2e,$12,$f9,$cf,$01,$c0,$2e,$12,$05,$c0,$01,$c0,$2e,$12,$e9,$cf
  db    $01,$c0,$2e,$12,$ed,$cf,$01,$c0,$2e,$12,$eb,$cf,$01,$c0,$2e,$12
  db    $f7,$cf,$01,$c0,$2e,$12,$e7,$cf,$01,$c0,$2e,$12,$f3,$cf,$01,$c0
  db    $2e,$12,$03,$c0,$01,$c0,$2e,$12,$07,$c0,$01,$c0,$2e,$12,$01,$bc
  db    $2e,$12,$01,$9c,$2e,$12,$01,$dc,$2e,$12,$7b,$ad,$01,$ac,$c1,$bf
  db    $ad,$bf,$91,$b2,$01,$fc,$71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf
  db    $01,$c0,$1a,$09,$01,$c0,$01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7
  db    $c1,$33,$d1,$a6,$61,$7a,$c1,$d7,$0e,$09,$0a,$09,$88,$15,$0e,$09
  db    $0a,$09,$6c,$76,$0e,$09,$0a,$09,$0a,$00,$0e,$09,$0a,$09,$00,$00
  db    $0e,$09,$0a,$09,$00,$00,$0e,$09,$0a,$09,$00,$00,$0e,$09,$0a,$09
  db    $00,$00,$0e,$09,$0a,$09,$00,$00,$0e,$09,$0a,$09,$00,$00,$0e,$09
  db    $0a,$09,$00,$00,$0e,$09,$0a,$09,$00,$00,$12,$09,$0c,$09,$00,$00
  db    $0e,$09,$0a,$09,$00,$00,$0e,$09,$0a,$09,$00,$00,$0e,$09,$0a,$09
  db    $00,$00,$73,$ad,$01,$c0,$7b,$ad,$7d,$6d,$c1,$22,$01,$60,$03,$40
  db    $01,$60,$01,$c0,$d1,$aa,$a1,$77,$ab,$d7,$7b,$d7,$c1,$d7,$ed,$63
  db    $05,$40,$dd,$cf,$03,$00,$db,$cf,$01,$c0,$01,$50,$f3,$0f,$01,$50
  db    $ac,$09,$ed,$0f,$2e,$08,$00,$80,$31,$36,$ac,$09,$e3,$0f,$2e,$12
  db    $f5,$cf,$01,$c0,$2e,$08,$00,$80,$d1,$5a,$01,$70,$2e,$08,$00,$80
  db    $d1,$5a,$f5,$7c,$01,$c0,$71,$ad,$eb,$0f,$01,$60,$c0,$09,$03,$40
  db    $aa,$09,$01,$c0,$2e,$09,$d0,$09,$05,$40,$01,$20,$03,$00,$8e,$09
  db    $01,$c0,$2e,$09,$d0,$09,$05,$40,$8e,$09,$03,$00,$01,$20,$01,$c0
  db    $2d,$61,$dd,$cf,$01,$10,$7b,$0f,$a1,$6a,$21,$b7,$7b,$12,$2d,$97
  db    $fd,$ac,$01,$fc,$0e,$09,$0c,$09,$84,$15,$ad,$bd,$ac,$09,$03,$40
  db    $22,$0a,$01,$c0,$26,$0a,$28,$0a,$3c,$0a,$01,$60,$ff,$ac,$01,$fc
  db    $0d,$c0,$3f,$ac,$54,$09,$5a,$09,$22,$09,$5a,$09,$e7,$cf,$58,$09
  db    $2e,$09,$82,$09,$7c,$09,$01,$70,$f0,$09,$01,$60,$9f,$c4,$1c,$0a
  db    $9f,$c4,$d1,$ea,$ed,$7c,$bf,$c0,$ef,$cf,$1c,$0a,$9f,$c4,$01,$c0
  db    $7e,$09,$84,$09,$01,$c0,$ff,$ac,$c9,$12,$01,$fc,$f1,$cf,$dd,$cf
  db    $1f,$c0,$03,$c0,$01,$c0,$78,$0a,$01,$2c,$f1,$cf,$1f,$c0,$07,$c0
  db    $7d,$ad,$dd,$ac,$01,$70,$f3,$0f,$2e,$09,$01,$50,$c0,$09,$61,$aa
  db    $01,$d7,$c0,$09,$01,$a0,$e6,$09,$71,$ad,$e6,$09,$7b,$ad,$dd,$cf
  db    $01,$70,$86,$0a,$01,$70,$07,$40,$71,$ad,$aa,$09,$71,$ad,$01,$70
  db    $03,$40,$aa,$09,$01,$c0,$94,$0a,$c9,$0e,$94,$0a,$01,$2c,$01,$ad
  db    $07,$00,$db,$d6,$30,$08,$01,$70,$f9,$8f,$c1,$2f,$7b,$77,$eb,$d7
  db    $01,$d7,$2e,$09,$01,$50,$07,$40,$a1,$aa,$dd,$cf,$05,$00,$a1,$22
  db    $db,$cf,$01,$c0,$a1,$6e,$01,$d7,$38,$0a,$01,$c0,$0c,$0a,$e9,$cf
  db    $ef,$cf,$01,$c0,$0c,$0a,$ed,$cf,$01,$c0,$2e,$08,$01,$f0,$73,$a9
  db    $01,$c0,$0e,$09,$0c,$09,$06,$0b,$2e,$08,$04,$f0,$73,$ab,$fd,$c1
  db    $3d,$36,$0e,$09,$0c,$09,$14,$0b,$13,$c0,$10,$0b,$01,$c0,$3f,$c0
  db    $10,$0b,$01,$c0,$01,$60,$0f,$40,$d1,$a6,$01,$70,$38,$0a,$10,$0b
  db    $7f,$ad,$79,$ad,$ef,$0f,$53,$0e,$01,$76,$38,$0a,$7f,$ad,$71,$ad
  db    $2e,$09,$30,$0b,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$e2,$09
  db    $05,$40,$0d,$c0,$01,$12,$5f,$c0,$c1,$12,$42,$09,$8e,$0a,$7b,$ad
  db    $01,$60,$05,$40,$66,$0b,$03,$00,$01,$20,$01,$70,$58,$0b,$10,$0b
  db    $01,$c0,$66,$0b,$a9,$0f,$01,$60,$c0,$09,$07,$40,$59,$c0,$10,$0b
  db    $aa,$09,$66,$0b,$99,$0f,$01,$60,$58,$09,$01,$12,$52,$09,$01,$c0
  db    $dd,$cf,$5e,$09,$14,$0b,$19,$6c,$b6,$09,$d1,$a6,$13,$7c,$b6,$09
  db    $28,$09,$ac,$09,$4b,$40,$0f,$6c,$b6,$09,$d1,$a6,$01,$70,$fd,$c0
  db    $b6,$09,$28,$09,$1b,$40,$01,$20,$60,$09,$13,$40,$60,$09,$01,$80
  db    $5e,$09,$0f,$c0,$06,$0b,$3f,$c0,$06,$0b,$0f,$c0,$06,$0b,$1f,$00
  db    $60,$09,$9b,$c0,$d0,$09,$15,$40,$01,$60,$06,$0b,$ff,$c3,$60,$09
  db    $01,$12,$1c,$0a,$60,$09,$01,$e0,$5e,$09,$03,$00,$01,$20,$a5,$0f
  db    $01,$20,$ff,$c3,$60,$09,$8f,$0f,$0e,$09,$0c,$09,$9c,$0b,$5a,$09
  db    $01,$c0,$54,$09,$5a,$09,$22,$09,$38,$0a,$01,$c0,$5a,$09,$07,$40
  db    $5a,$09,$01,$80,$58,$09,$01,$c0,$9f,$c4,$ff,$ac,$f9,$ec,$01,$fc
  db    $9f,$c4,$ff,$ac,$01,$80,$f9,$cf,$01,$fc,$01,$60,$38,$0a,$0d,$c0
  db    $31,$36,$eb,$12,$2d,$b7,$01,$60,$38,$0a,$0d,$6c,$3b,$36,$01,$d7
  db    $0f,$c0,$8e,$0a,$8e,$09,$e1,$12,$c1,$12,$76,$09,$9f,$c4,$3c,$09
  db    $f7,$cf,$0b,$40,$70,$09,$ef,$cf,$73,$ab,$df,$cf,$03,$00,$dd,$2c
  db    $01,$c0,$58,$0c,$05,$40,$df,$cf,$01,$c0,$24,$0c,$58,$0c,$05,$40
  db    $df,$cf,$01,$c0,$2c,$0c,$dd,$cf,$01,$c0,$76,$09,$24,$0c,$58,$0c
  db    $2c,$0c,$05,$40,$df,$cf,$01,$c0,$58,$0c,$e1,$cf,$28,$09,$01,$c0
  db    $2e,$08,$78,$09,$e1,$cf,$a1,$12,$21,$b7,$2e,$08,$88,$0c,$0b,$0d
  db    $0e,$09,$0a,$09,$00,$00,$36,$09,$ae,$0c,$c1,$12,$36,$09,$01,$12
  db    $34,$09,$01,$c0,$36,$09,$73,$a9,$e1,$cf,$f1,$0f,$36,$09,$1c,$0a
  db    $df,$cf,$e9,$0f,$36,$09,$df,$cf,$31,$36,$05,$40,$df,$cf,$b8,$0c
  db    $01,$c0,$dd,$cf,$46,$09,$01,$c0,$36,$09,$46,$09,$df,$cf,$c0,$0c
  db    $e3,$cf,$4c,$09,$01,$c0,$e3,$6c,$b6,$09,$09,$40,$01,$20,$2e,$08
  db    $00,$10,$01,$c0,$e1,$6c,$b6,$09,$07,$40,$01,$20,$ff,$c1,$01,$c0
  db    $df,$cf,$b6,$09,$05,$40,$1f,$c0,$03,$00,$df,$cf,$01,$c0,$48,$09
  db    $ac,$09,$03,$40,$e4,$0c,$4e,$09,$ac,$09,$0b,$40,$df,$6c,$31,$36
  db    $05,$40,$de,$0c,$e4,$0c,$01,$60,$4e,$09,$f2,$0c,$82,$0a,$48,$09
  db    $73,$ab,$28,$09,$48,$09,$73,$a9,$4e,$09,$01,$80,$4c,$09,$e5,$6c
  db    $b6,$09,$d1,$a6,$0f,$7c,$b6,$09,$28,$09,$4e,$09,$c0,$09,$28,$09
  db    $71,$ad,$17,$c0,$b6,$09,$28,$09,$03,$40,$de,$0c,$01,$c0,$de,$0c
  db    $53,$0f,$2e,$08,$2e,$08,$6a,$0d,$4b,$0f,$48,$09,$ac,$09,$03,$40
  db    $e4,$0c,$11,$6c,$d0,$09,$05,$40,$e1,$cf,$03,$00,$df,$cf,$4e,$09
  db    $71,$ad,$d0,$09,$05,$40,$de,$0c,$e4,$0c,$19,$6c,$d0,$09,$07,$40
  db    $19,$c0,$22,$09,$05,$00,$17,$c0,$22,$09,$4e,$09,$f2,$0c,$01,$6a
  db    $0e,$0a,$01,$80,$31,$36,$0c,$0a,$17,$7c,$82,$0a,$28,$09,$48,$09
  db    $73,$ab,$28,$09,$48,$09,$73,$a9,$19,$0f,$01,$a0,$0e,$0a,$01,$70
  db    $f2,$0c,$0e,$0a,$2e,$09,$0e,$0a,$f5,$cf,$05,$40,$01,$20,$03,$00
  db    $22,$09,$01,$60,$c0,$09,$05,$40,$19,$c0,$03,$00,$17,$c0,$01,$12
  db    $76,$0d,$01,$c0,$01,$a6,$17,$c0,$b6,$09,$13,$40,$01,$26,$09,$40
  db    $01,$67,$c6,$0d,$df,$cf,$05,$00,$01,$72,$e1,$cf,$01,$c0,$61,$72
  db    $07,$40,$1a,$0d,$dd,$cf,$03,$00,$df,$2c,$01,$c0,$8e,$09,$df,$6c
  db    $b6,$09,$03,$40,$dd,$2c,$01,$c0,$01,$80,$2e,$08,$00,$10,$8e,$0a
  db    $e3,$cf,$f0,$0d,$98,$09,$05,$40,$18,$0e,$01,$c0,$ff,$c1,$8e,$0a
  db    $e1,$cf,$f0,$0d,$98,$09,$05,$40,$18,$0e,$01,$c0,$1f,$c0,$8e,$0a
  db    $df,$cf,$f0,$0d,$98,$09,$05,$40,$18,$0e,$01,$c0,$17,$6c,$b6,$09
  db    $05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$1a,$0d,$03,$00,$01,$20
  db    $dd,$cf,$01,$c0,$b1,$6a,$01,$72,$24,$0e,$71,$ad,$e1,$cf,$a1,$12
  db    $01,$d7,$e1,$cf,$b6,$09,$ed,$4f,$01,$2c,$01,$60,$2e,$08,$00,$08
  db    $01,$12,$2e,$08,$00,$10,$f5,$cf,$ac,$09,$03,$40,$22,$0a,$01,$c0
  db    $2e,$08,$fe,$0f,$3f,$36,$d1,$a6,$b1,$7a,$01,$72,$2e,$08,$00,$f0
  db    $31,$36,$a1,$12,$a1,$d7,$2d,$97,$de,$0c,$b1,$6a,$01,$72,$df,$cf
  db    $31,$36,$13,$40,$36,$09,$d1,$a6,$01,$70,$22,$09,$e1,$cf,$22,$09
  db    $86,$0e,$9c,$0e,$01,$c0,$36,$09,$7b,$ad,$2d,$97,$de,$0c,$71,$ad
  db    $36,$09,$e1,$cf,$01,$12,$22,$09,$86,$0e,$2e,$08,$fe,$0f,$31,$36
  db    $28,$09,$df,$cf,$28,$09,$cd,$0d,$de,$0c,$36,$09,$2e,$08,$01,$40
  db    $c3,$0d,$de,$0c,$36,$09,$dd,$cf,$bb,$0d,$de,$0c,$36,$09,$df,$cf
  db    $c0,$0c,$71,$ad,$b4,$0e,$01,$c0,$de,$0c,$36,$09,$01,$c0,$de,$0c
  db    $36,$09,$df,$cf,$c0,$0c,$36,$09,$7d,$ad,$2e,$08,$00,$40,$ad,$0f
  db    $b4,$0e,$2e,$08,$00,$80,$a5,$0f,$dd,$cf,$a1,$0f,$dd,$cf,$01,$c0
  db    $2e,$08,$3e,$08,$e1,$cf,$01,$12,$70,$0e,$2e,$08,$ac,$08,$e1,$cf
  db    $01,$12,$70,$0e,$de,$0c,$2e,$08,$03,$40,$c0,$0c,$36,$09,$df,$cf
  db    $c0,$0c,$e1,$cf,$b9,$0d,$a3,$0f,$e1,$cf,$1a,$0d,$98,$09,$05,$40
  db    $b4,$0e,$f9,$0f,$01,$c0,$de,$0c,$36,$09,$2e,$08,$01,$40,$c0,$0c
  db    $7d,$ad,$dd,$cf,$d8,$0e,$b4,$0e,$01,$c0,$2e,$08,$04,$09,$e1,$cf
  db    $01,$12,$70,$0e,$de,$0c,$36,$09,$01,$c0,$2e,$08,$d8,$0a,$6a,$0d
  db    $2e,$08,$00,$40,$37,$0f,$01,$a0,$36,$09,$dd,$cf,$c8,$0c,$0a,$0c
  db    $0b,$40,$0e,$0c,$a1,$76,$b6,$09,$ac,$09,$03,$00,$dd,$cf,$09,$40
  db    $0e,$0c,$c8,$0c,$18,$0c,$e7,$0f,$18,$0c,$36,$09,$d1,$a6,$01,$70
  db    $22,$09,$01,$80,$71,$ad,$1c,$0a,$d0,$0c,$c1,$72,$2e,$08,$44,$0b
  db    $6a,$0d,$43,$c0,$a2,$0f,$01,$c0,$0a,$0c,$0b,$40,$0e,$0c,$51,$c0
  db    $b6,$09,$ac,$09,$03,$00,$dd,$cf,$05,$40,$18,$0c,$eb,$0f,$1d,$0c
  db    $2e,$08,$e4,$0f,$30,$08,$01,$c0,$dd,$cf,$58,$09,$01,$c0,$2e,$08
  db    $04,$10,$30,$08,$01,$c0,$17,$c0,$05,$0d,$3c,$09,$36,$0c,$4f,$0d
  db    $6e,$0d,$01,$c0,$de,$0c,$2a,$0b,$6c,$0a,$30,$0b,$44,$0b,$02,$20
  db    $3f,$00,$24,$0b,$dd,$cf,$58,$09,$9c,$0c,$0b,$40,$66,$09,$34,$09
  db    $6c,$09,$3a,$09,$56,$0c,$01,$c0,$de,$0c,$d0,$0c,$b2,$0c,$30,$0a
  db    $01,$20,$9f,$c4,$38,$0a,$e3,$cf,$01,$12,$3c,$09,$71,$ad,$22,$09
  db    $01,$60,$3a,$09,$9f,$c4,$38,$0a,$1f,$c0,$a7,$12,$01,$d7,$1c,$0a
  db    $7b,$ad,$71,$6d,$9f,$c4,$38,$0a,$eb,$12,$2f,$97,$9f,$c4,$d1,$ea
  db    $01,$70,$9f,$c4,$38,$0a,$ed,$cf,$01,$c0,$b1,$7a,$c1,$72,$de,$0c
  db    $36,$09,$64,$09,$3c,$09,$6a,$09,$01,$c0,$8a,$10,$44,$10,$eb,$0b
  db    $8a,$10,$d0,$0c,$30,$0a,$01,$20,$3c,$09,$01,$80,$01,$60,$3a,$09
  db    $1c,$0a,$b2,$0c,$4e,$10,$0f,$c0,$3c,$09,$72,$0a,$cd,$0b,$dd,$cf
  db    $df,$0f,$df,$cf,$db,$0f,$e1,$cf,$d7,$0f,$17,$c0,$1a,$0d,$8b,$0b
  db    $44,$10,$2e,$08,$18,$09,$97,$0c,$30,$0a,$01,$20,$6e,$0c,$ac,$09
  db    $05,$40,$20,$10,$dd,$cf,$01,$c0,$d4,$10,$6e,$0d,$01,$c0,$1f,$c0
  db    $40,$09,$01,$c0,$13,$c0,$40,$09,$01,$c0,$15,$09,$21,$61,$21,$61
  db    $2d,$71,$73,$ab,$01,$ac,$3f,$c0,$01,$c0,$5f,$c0,$22,$09,$13,$6c
  db    $f5,$cf,$03,$40,$01,$c0,$21,$c0,$22,$09,$9b,$cf,$37,$36,$33,$c0
  db    $f5,$cf,$05,$40,$13,$c0,$c1,$12,$db,$2c,$01,$c0,$f1,$ff,$e1,$f7
  db    $c1,$ff,$ef,$cf,$dd,$cd,$31,$36,$0b,$40,$71,$ad,$dd,$cf,$1f,$c0
  db    $03,$c0,$01,$2c,$01,$60,$06,$11,$ef,$6c,$f5,$cf,$0d,$40,$8e,$09
  db    $71,$ad,$dd,$cf,$1f,$c0,$03,$c0,$01,$2c,$01,$26,$45,$c0,$b6,$09
  db    $11,$40,$01,$28,$01,$80,$fd,$c1,$3f,$36,$f1,$ec,$dd,$cf,$dd,$cf
  db    $01,$c0,$47,$c0,$b6,$09,$0b,$40,$1f,$2c,$f1,$cf,$dd,$cf,$dd,$cf
  db    $01,$c0,$28,$11,$01,$c0,$cc,$0a,$ff,$ac,$2e,$11,$7d,$12,$01,$60
  db    $ac,$09,$03,$40,$01,$ec,$13,$c0,$f1,$cf,$dd,$ac,$71,$ad,$01,$70
  db    $82,$11,$d1,$a6,$01,$70,$05,$40,$dd,$2c,$01,$c0,$01,$80,$38,$0a
  db    $45,$6c,$b6,$09,$71,$ad,$47,$c0,$b6,$09,$28,$09,$aa,$09,$01,$c0
  db    $01,$60,$1b,$40,$d1,$a6,$01,$70,$38,$0a,$59,$c0,$b6,$09,$0f,$40
  db    $01,$80,$7f,$ad,$71,$ad,$8a,$11,$71,$ad,$aa,$09,$7d,$ad,$8a,$11
  db    $01,$c0,$6c,$0a,$bc,$11,$05,$40,$01,$20,$20,$10,$01,$c0,$6c,$0a
  db    $bc,$11,$07,$40,$01,$20,$20,$10,$01,$c0,$6e,$0d,$01,$c0,$fa,$10
  db    $de,$11,$30,$08,$ea,$11,$6a,$0d,$01,$70,$58,$09,$01,$70,$52,$09
  db    $01,$c0,$54,$09,$01,$a0,$5a,$09,$01,$a0,$2e,$08,$04,$12,$01,$a0
  db    $92,$0b,$34,$0a,$73,$ad,$09,$40,$78,$09,$fa,$11,$fe,$10,$f3,$0f
  db    $01,$c0,$01,$70,$3f,$0c,$01,$70,$f0,$0a,$0e,$12,$01,$c0,$de,$0c
  db    $36,$09,$64,$09,$3c,$09,$6a,$09,$b2,$0c,$e1,$cf,$01,$12,$4a,$10
  db    $24,$0c,$b2,$0c,$4e,$10,$2e,$08,$2e,$12,$6a,$0d,$2d,$0a,$44,$10
  db    $24,$0c,$b2,$0c,$4e,$10,$2e,$08,$32,$12,$6a,$0d,$75,$c0,$a2,$0f
  db    $01,$c0,$dd,$cf,$a9,$0a,$df,$cf,$a5,$0a,$e1,$cf,$a1,$0a,$e3,$cf
  db    $9d,$0a,$e5,$cf,$99,$0a,$09,$c0,$95,$0a,$0b,$c0,$91,$0a,$0d,$c0
  db    $8d,$0a,$0f,$c0,$89,$0a,$11,$c0,$85,$0a,$13,$c0,$81,$0a,$15,$c0
  db    $7d,$0a,$17,$c0,$79,$0a,$19,$c0,$75,$0a,$1b,$c0,$71,$0a,$1d,$c0
  db    $6d,$0a,$dd,$cf,$76,$0d,$01,$c0,$df,$cf,$76,$0d,$01,$c0,$e1,$cf
  db    $76,$0d,$01,$c0,$e3,$cf,$76,$0d,$01,$c0,$e5,$cf,$76,$0d,$01,$c0
  db    $09,$c0,$76,$0d,$01,$c0,$0b,$c0,$76,$0d,$01,$c0,$0d,$c0,$76,$0d
  db    $01,$c0,$0f,$c0,$76,$0d,$01,$c0,$11,$c0,$76,$0d,$01,$c0,$13,$c0
  db    $76,$0d,$01,$c0,$15,$c0,$76,$0d,$01,$c0,$17,$c0,$76,$0d,$01,$c0
  db    $19,$c0,$76,$0d,$01,$c0,$1b,$c0,$76,$0d,$01,$c0,$1d,$c0,$76,$0d
  db    $01,$c0,$98,$09,$0b,$40,$01,$80,$7b,$ad,$0e,$13,$01,$70,$c0,$0c
  db    $01,$c0,$d0,$0c,$01,$68,$0c,$0a,$b2,$0c,$01,$12,$4a,$10,$0e,$13
  db    $01,$c0,$01,$c0,$73,$a9,$01,$c0,$98,$09,$0b,$40,$01,$80,$7b,$ad
  db    $34,$13,$01,$70,$6e,$0d,$01,$c0,$2e,$08,$96,$10,$30,$08,$01,$6a
  db    $34,$13,$01,$70,$6e,$0d,$2e,$08,$1e,$13,$6a,$0d,$34,$0a,$73,$ad
  db    $0d,$40,$6e,$0c,$ac,$09,$05,$40,$20,$10,$01,$c0,$05,$00,$2e,$08
  db    $c0,$0c,$6a,$0d,$17,$c0,$1a,$0d,$e1,$08,$2e,$08,$0a,$09,$df,$cf
  db    $1e,$13,$c0,$0c,$01,$c0,$2e,$08,$18,$09,$df,$cf,$1e,$13,$c0,$0c
  db    $01,$c0,$2e,$08,$0c,$09,$df,$cf,$1e,$13,$c0,$0c,$01,$c0,$2e,$08
  db    $0e,$09,$2e,$08,$0a,$09,$e1,$cf,$1e,$13,$c0,$0c,$01,$c0,$2e,$08
  db    $0e,$09,$2e,$08,$0c,$09,$e1,$cf,$1e,$13,$c0,$0c,$01,$c0,$2e,$08
  db    $12,$09,$2e,$08,$0c,$09,$e1,$cf,$1e,$13,$c0,$0c,$01,$c0,$2e,$08
  db    $16,$09,$2e,$08,$0e,$09,$2e,$08,$0a,$09,$e3,$cf,$1e,$13,$c0,$0c
  db    $01,$c0,$2e,$08,$16,$09,$2e,$08,$0e,$09,$2e,$08,$0c,$09,$e3,$cf
  db    $1e,$13,$c0,$0c,$01,$c0,$dd,$cf,$d1,$aa,$a1,$77,$ab,$d7,$7b,$d7
  db    $01,$d7,$98,$09,$0d,$40,$01,$a0,$92,$09,$1c,$0a,$79,$6e,$ed,$cf
  db    $01,$c0,$96,$09,$01,$c0,$36,$09,$d1,$a6,$01,$70,$f2,$13,$9d,$08
  db    $36,$09,$e1,$cf,$22,$09,$30,$08,$36,$09,$22,$09,$e9,$0f,$30,$0a
  db    $01,$20,$6e,$0c,$ac,$09,$09,$40,$01,$20,$20,$10,$dd,$cf,$01,$c0
  db    $71,$ad,$0c,$0a,$22,$09,$01,$c0,$df,$cf,$2a,$14,$98,$09,$03,$40
  db    $30,$08,$01,$c0,$e1,$cf,$2a,$14,$98,$09,$03,$40,$30,$08,$01,$c0
  db    $df,$cf,$2a,$14,$98,$09,$03,$40,$6a,$0d,$01,$c0,$e1,$cf,$2a,$14
  db    $98,$09,$03,$40,$6a,$0d,$01,$c0,$d4,$10,$e1,$cf,$a1,$12,$2d,$97
  db    $d4,$10,$e1,$cf,$01,$12,$6e,$0d,$2e,$08,$30,$13,$e1,$08,$2e,$08
  db    $0a,$f0,$73,$ab,$fd,$c1,$3d,$36,$2e,$08,$08,$f0,$73,$a9,$2e,$08
  db    $08,$f0,$73,$ab,$fd,$c1,$31,$36,$ac,$09,$01,$c0,$dd,$cf,$88,$09
  db    $8a,$14,$98,$09,$31,$40,$13,$6c,$b6,$09,$05,$40,$db,$2c,$01,$c0
  db    $19,$6c,$b6,$09,$05,$40,$01,$20,$1b,$00,$8a,$09,$9b,$c0,$d0,$09
  db    $11,$40,$5f,$c5,$8a,$09,$01,$12,$1c,$0a,$8a,$09,$01,$e0,$88,$09
  db    $03,$00,$01,$20,$cb,$0f,$8a,$09,$ac,$09,$ac,$09,$01,$c0,$94,$14
  db    $ac,$09,$0f,$40,$44,$0b,$07,$6e,$6f,$20,$66,$69,$6c,$65,$24,$0b
  db    $01,$c0,$a8,$14,$09,$40,$5f,$c5,$8a,$09,$0e,$12,$f5,$0f,$01,$c0
  db    $9f,$c0,$3e,$0a,$ea,$14,$01,$c0,$3c,$09,$01,$60,$38,$0a,$15,$40
  db    $01,$66,$38,$0a,$0d,$c0,$3b,$36,$eb,$d7,$01,$d7,$30,$0b,$2a,$0b
  db    $42,$0c,$e7,$0f,$01,$20,$24,$0b,$01,$c0,$06,$0c,$24,$0b,$1e,$12
  db    $9c,$0c,$ac,$09,$07,$40,$44,$0b,$03,$20,$6f,$6b,$24,$0b,$eb,$0f
  db    $01,$c0,$56,$0c,$36,$09,$e1,$cf,$01,$12,$3c,$09,$36,$09,$73,$ab
  db    $ed,$cf,$44,$0b,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20,$6f,$6e
  db    $20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c,$65,$20
  db    $6f,$70,$73,$29,$24,$0b,$b3,$0f,$20,$10,$af,$0f,$94,$09,$17,$28
  db    $41,$42,$4f,$52,$54,$29,$84,$15,$14,$43,$4f,$4c,$44,$4e,$15,$14
  db    $51,$55,$49,$54,$36,$15,$15,$57,$4f,$52,$44,$53,$14,$15,$14,$4c
  db    $4f,$41,$44,$0c,$15,$17,$49,$4e,$43,$4c,$55,$44,$45,$ea,$14,$15
  db    $46,$4c,$49,$4e,$45,$a8,$14,$15,$46,$4f,$50,$45,$4e,$94,$14,$14
  db    $46,$4b,$45,$59,$8a,$14,$13,$49,$53,$60,$7c,$14,$12,$49,$53,$74
  db    $14,$13,$41,$54,$60,$68,$14,$13,$54,$4f,$60,$5c,$14,$12,$41,$54
  db    $50,$14,$12,$54,$4f,$44,$14,$12,$4d,$54,$2a,$14,$14,$41,$52,$59
  db    $2c,$1c,$14,$15,$43,$4c,$41,$52,$59,$12,$14,$14,$46,$49,$4c,$4c
  db    $f4,$13,$15,$45,$52,$41,$53,$45,$f2,$13,$15,$56,$51,$55,$41,$4e
  db    $de,$13,$14,$51,$55,$41,$4e,$ca,$13,$15,$50,$4f,$49,$4e,$54,$ba
  db    $13,$16,$56,$45,$43,$54,$4f,$52,$aa,$13,$15,$56,$41,$4c,$55,$45
  db    $9a,$13,$15,$44,$45,$46,$45,$52,$8e,$13,$13,$56,$41,$52,$82,$13
  db    $15,$43,$4f,$4e,$53,$54,$76,$13,$17,$43,$52,$45,$41,$54,$4f,$52
  db    $44,$13,$15,$2c,$4c,$49,$54,$53,$34,$13,$15,$53,$54,$4f,$52,$45
  db    $30,$13,$14,$4e,$4f,$4f,$50,$2e,$13,$14,$4d,$54,$48,$44,$1e,$13
  db    $14,$2c,$41,$4c,$4c,$0e,$13,$14,$51,$2d,$2f,$60,$08,$13,$15,$51
  db    $21,$52,$2d,$60,$02,$13,$14,$51,$2b,$2a,$60,$fc,$12,$16,$51,$43
  db    $40,$52,$2b,$60,$f6,$12,$16,$51,$43,$21,$52,$2b,$60,$f0,$12,$13
  db    $51,$4b,$60,$ea,$12,$16,$51,$43,$21,$52,$2d,$60,$e4,$12,$16,$51
  db    $46,$49,$4e,$44,$60,$de,$12,$14,$51,$55,$3c,$60,$d8,$12,$14,$51
  db    $45,$58,$60,$d2,$12,$14,$51,$41,$21,$60,$cc,$12,$14,$51,$41,$40
  db    $60,$c6,$12,$17,$51,$43,$4d,$4f,$56,$45,$60,$c0,$12,$17,$51,$43
  db    $4d,$4f,$56,$55,$60,$ba,$12,$15,$51,$43,$4d,$50,$60,$b4,$12,$16
  db    $51,$50,$41,$52,$53,$60,$ae,$12,$17,$51,$52,$44,$52,$4f,$50,$60
  db    $aa,$12,$14,$51,$31,$50,$60,$a6,$12,$14,$51,$58,$52,$60,$a2,$12
  db    $15,$51,$52,$45,$54,$60,$9e,$12,$16,$51,$52,$4c,$44,$50,$60,$9a
  db    $12,$15,$51,$50,$53,$48,$60,$96,$12,$16,$51,$52,$53,$54,$50,$60
  db    $92,$12,$15,$51,$49,$46,$4d,$60,$8e,$12,$15,$51,$50,$4f,$50,$60
  db    $8a,$12,$15,$51,$44,$55,$50,$60,$86,$12,$15,$51,$58,$4f,$52,$60
  db    $82,$12,$14,$51,$49,$46,$60,$7e,$12,$15,$51,$4e,$4e,$44,$60,$7a
  db    $12,$16,$51,$44,$52,$4f,$50,$60,$76,$12,$15,$51,$50,$32,$44,$60
  db    $72,$12,$15,$51,$4a,$4d,$50,$60,$6e,$12,$12,$4d,$3a,$5a,$12,$12
  db    $4e,$3a,$3a,$12,$1d,$44,$4f,$54,$58,$54,$32,$12,$00,$1d,$44,$4f
  db    $4e,$49,$42,$2e,$12,$00,$16,$28,$45,$56,$41,$4c,$29,$1e,$12,$14
  db    $45,$56,$41,$4c,$0e,$12,$15,$49,$52,$45,$53,$54,$04,$12,$14,$4f
  db    $50,$45,$52,$fa,$11,$14,$4e,$55,$4d,$43,$ea,$11,$14,$4e,$55,$4d
  db    $49,$de,$11,$16,$4e,$55,$4d,$42,$45,$52,$bc,$11,$14,$28,$55,$23
  db    $29,$8a,$11,$15,$28,$4e,$55,$4d,$29,$82,$11,$15,$28,$44,$49,$47
  db    $29,$2e,$11,$16,$28,$46,$41,$49,$4c,$29,$28,$11,$14,$3e,$44,$49
  db    $47,$06,$11,$12,$42,$4c,$02,$11,$15,$40,$45,$58,$45,$43,$fe,$10
  db    $1d,$28,$42,$41,$52,$59,$fc,$10,$00,$1d,$28,$57,$41,$52,$59,$fa
  db    $10,$00,$1d,$28,$4c,$41,$52,$59,$f8,$10,$00,$15,$43,$45,$4c,$4c
  db    $53,$f6,$10,$17,$44,$45,$43,$49,$4d,$41,$4c,$f0,$10,$13,$48,$45
  db    $58,$ea,$10,$14,$5b,$27,$5d,$60,$e4,$10,$11,$27,$d4,$10,$16,$43
  db    $52,$45,$41,$54,$45,$cc,$10,$12,$3b,$60,$c6,$10,$15,$4d,$54,$44
  db    $32,$3a,$c2,$10,$15,$4d,$54,$44,$31,$3a,$be,$10,$14,$4d,$54,$44
  db    $3a,$ba,$10,$14,$4d,$54,$44,$4e,$9c,$10,$11,$3a,$96,$10,$15,$53
  db    $41,$56,$45,$48,$8a,$10,$15,$44,$4f,$43,$4f,$4e,$86,$10,$14,$28
  db    $3d,$3a,$29,$4e,$10,$12,$3d,$3a,$4a,$10,$12,$3d,$48,$44,$10,$12
  db    $3a,$60,$44,$10,$13,$45,$52,$52,$20,$10,$17,$4c,$49,$54,$45,$52
  db    $41,$60,$1c,$10,$17,$52,$45,$43,$55,$52,$53,$60,$16,$10,$15,$45
  db    $58,$49,$54,$60,$12,$10,$12,$5c,$60,$0a,$10,$11,$5c,$04,$10,$12
  db    $28,$60,$fc,$0f,$11,$28,$e4,$0f,$13,$2e,$22,$60,$d8,$0f,$14,$2c
  db    $53,$54,$52,$a2,$0f,$15,$4c,$4f,$4f,$50,$60,$96,$0f,$13,$44,$4f
  db    $60,$86,$0f,$17,$52,$45,$50,$45,$41,$54,$60,$7e,$0f,$16,$57,$48
  db    $49,$4c,$45,$60,$72,$0f,$16,$43,$41,$53,$45,$3b,$60,$64,$0f,$16
  db    $45,$4e,$44,$4f,$46,$60,$62,$0f,$13,$4f,$46,$60,$3c,$0f,$15,$43
  db    $41,$53,$45,$60,$38,$0f,$16,$41,$47,$41,$49,$4e,$60,$34,$0f,$16
  db    $4e,$45,$58,$54,$2d,$60,$2c,$0f,$16,$55,$4e,$54,$49,$4c,$60,$26
  db    $0f,$15,$46,$4f,$52,$2d,$60,$1a,$0f,$16,$42,$45,$47,$49,$4e,$60
  db    $14,$0f,$15,$45,$4c,$53,$45,$60,$06,$0f,$15,$43,$41,$4c,$4c,$60
  db    $fe,$0e,$13,$49,$46,$60,$f4,$0e,$13,$3c,$42,$52,$d8,$0e,$15,$53
  db    $57,$41,$50,$21,$d4,$0e,$15,$54,$48,$45,$4e,$60,$b4,$0e,$15,$50
  db    $41,$54,$43,$48,$9c,$0e,$14,$3f,$46,$41,$52,$86,$0e,$17,$49,$4e
  db    $4c,$49,$4e,$45,$2c,$70,$0e,$17,$43,$45,$4c,$4c,$2d,$4f,$50,$24
  db    $0e,$13,$46,$49,$4e,$18,$0e,$15,$4e,$49,$42,$4f,$50,$f0,$0d,$15
  db    $45,$53,$43,$4f,$50,$c6,$0d,$14,$45,$53,$43,$2c,$76,$0d,$14,$4c
  db    $49,$54,$2c,$6e,$0d,$15,$43,$41,$4c,$4c,$2c,$6a,$0d,$13,$4f,$50
  db    $2c,$1a,$0d,$12,$57,$54,$f2,$0c,$14,$4f,$50,$45,$4e,$e4,$0c,$15
  db    $43,$4c,$4f,$53,$45,$de,$0c,$15,$41,$4c,$49,$47,$4e,$d0,$0c,$12
  db    $43,$2c,$c8,$0c,$11,$2c,$c0,$0c,$15,$41,$4c,$4c,$4f,$54,$b8,$0c
  db    $14,$48,$45,$52,$45,$b2,$0c,$14,$48,$4f,$46,$53,$ae,$0c,$17,$43
  db    $4f,$4d,$50,$49,$4c,$49,$9c,$0c,$15,$46,$49,$4e,$44,$43,$88,$0c
  db    $12,$3e,$2c,$86,$0c,$17,$46,$49,$4e,$44,$2d,$41,$4e,$6e,$0c,$14
  db    $46,$49,$4e,$44,$58,$0c,$13,$2c,$3c,$60,$56,$0c,$15,$4e,$45,$58
  db    $54,$45,$42,$0c,$13,$3e,$58,$54,$36,$0c,$14,$44,$45,$43,$42,$2e
  db    $0c,$15,$2d,$54,$49,$43,$4b,$2c,$0c,$14,$49,$4e,$43,$42,$26,$0c
  db    $15,$2b,$54,$49,$43,$4b,$24,$0c,$13,$2b,$49,$4e,$18,$0c,$12,$43
  db    $48,$0e,$0c,$14,$4d,$4f,$52,$45,$0a,$0c,$16,$41,$43,$43,$45,$50
  db    $54,$06,$0c,$14,$41,$43,$43,$45,$9c,$0b,$14,$3e,$54,$49,$42,$92
  db    $0b,$11,$2e,$82,$0b,$12,$55,$2e,$7e,$0b,$14,$55,$44,$4f,$54,$66
  db    $0b,$17,$44,$49,$47,$49,$54,$3e,$43,$58,$0b,$14,$28,$2e,$22,$29
  db    $44,$0b,$14,$54,$59,$50,$45,$30,$0b,$15,$53,$50,$41,$43,$45,$2a
  db    $0b,$12,$43,$52,$24,$0b,$13,$4b,$45,$59,$20,$0b,$14,$42,$4b,$45
  db    $59,$14,$0b,$14,$45,$4d,$49,$54,$10,$0b,$15,$42,$45,$4d,$49,$54
  db    $06,$0b,$15,$4d,$4f,$56,$45,$57,$00,$0b,$13,$43,$4d,$50,$fa,$0a
  db    $14,$43,$4d,$50,$57,$f8,$0a,$15,$43,$4f,$55,$4e,$54,$f0,$0a,$16
  db    $28,$4c,$4f,$4f,$50,$29,$d8,$0a,$16,$54,$49,$4d,$45,$53,$7c,$cc
  db    $0a,$15,$54,$49,$4d,$45,$53,$ca,$0a,$13,$4d,$4f,$44,$c6,$0a,$11
  db    $2f,$c2,$0a,$14,$2f,$4d,$4f,$44,$94,$0a,$15,$55,$2f,$4d,$4f,$44
  db    $8e,$0a,$16,$55,$4d,$2f,$4d,$4f,$44,$86,$0a,$11,$2a,$82,$0a,$13
  db    $55,$4d,$2a,$78,$0a,$13,$2b,$43,$21,$72,$0a,$14,$57,$4f,$52,$44
  db    $30,$0a,$14,$54,$4f,$4b,$4e,$6c,$0a,$16,$28,$57,$4f,$52,$44,$29
  db    $3e,$0a,$12,$43,$40,$38,$0a,$15,$44,$55,$50,$43,$40,$36,$0a,$15
  db    $54,$4f,$4b,$45,$4e,$34,$0a,$16,$54,$4f,$4b,$45,$4e,$3f,$30,$0a
  db    $16,$3f,$45,$4d,$50,$54,$59,$28,$0a,$1d,$52,$48,$4f,$4f,$4b,$26
  db    $0a,$00,$15,$41,$42,$4f,$52,$54,$22,$0a,$12,$43,$21,$1c,$0a,$12
  db    $2b,$21,$14,$0a,$13,$55,$32,$2f,$0e,$0a,$12,$32,$2a,$0c,$0a,$13
  db    $4d,$41,$58,$fe,$09,$13,$4d,$49,$4e,$f0,$09,$13,$41,$42,$53,$e6
  db    $09,$11,$3e,$e2,$09,$11,$3c,$d0,$09,$13,$55,$3c,$60,$ca,$09,$12
  db    $55,$3c,$cc,$09,$12,$30,$3c,$c0,$09,$12,$3c,$3e,$ba,$09,$11,$3d
  db    $b6,$09,$12,$30,$3d,$ac,$09,$16,$4e,$45,$47,$41,$54,$45,$aa,$09
  db    $14,$2d,$52,$4f,$54,$a0,$09,$14,$3f,$44,$55,$50,$98,$09,$15,$32
  db    $44,$52,$4f,$50,$96,$09,$14,$54,$55,$43,$4b,$92,$09,$13,$4e,$49
  db    $50,$8e,$09,$13,$23,$4c,$42,$8a,$09,$14,$54,$4f,$4b,$4c,$84,$09
  db    $14,$54,$4f,$4b,$41,$7e,$09,$15,$46,$4f,$55,$4e,$44,$78,$09,$12
  db    $46,$45,$72,$09,$17,$53,$41,$56,$45,$4c,$41,$54,$6c,$09,$16,$53
  db    $41,$56,$45,$44,$50,$66,$09,$14,$23,$54,$49,$42,$60,$09,$14,$4c
  db    $54,$49,$42,$5a,$09,$14,$45,$54,$49,$42,$54,$09,$14,$53,$4c,$4f
  db    $54,$4e,$09,$15,$43,$45,$4c,$4c,$50,$48,$09,$14,$42,$41,$53,$45
  db    $42,$09,$16,$4c,$41,$54,$45,$53,$54,$3c,$09,$12,$44,$50,$36,$09
  db    $14,$32,$44,$55,$50,$2e,$09,$12,$4f,$52,$28,$09,$11,$2d,$22,$09
  db    $11,$49,$1e,$09,$11,$4a,$1a,$09,$1d,$44,$4f,$56,$41,$52,$18,$09
  db    $00,$1d,$41,$54,$41,$44,$52,$16,$09,$02,$1f,$53,$45,$54,$50,$4f
  db    $49,$4e,$12,$09,$01,$1d,$54,$4f,$53,$45,$54,$0e,$09,$01,$1e,$54
  db    $4f,$47,$45,$54,$58,$0c,$09,$00,$1d,$54,$4f,$47,$45,$54,$0a,$09
  db    $00,$15,$28,$44,$4f,$29,$60,$04,$09,$14,$28,$44,$4f,$29,$06,$09
  db    $13,$58,$52,$60,$00,$09,$12,$58,$52,$02,$09,$14,$21,$52,$2b,$60
  db    $fc,$08,$13,$21,$52,$2b,$fe,$08,$14,$40,$52,$2b,$60,$f8,$08,$13
  db    $40,$52,$2b,$fa,$08,$13,$2d,$2f,$60,$f2,$08,$12,$2d,$2f,$f4,$08
  db    $13,$2b,$2a,$60,$ec,$08,$12,$2b,$2a,$ee,$08,$13,$45,$58,$60,$e6
  db    $08,$12,$45,$58,$e8,$08,$17,$28,$50,$41,$52,$53,$29,$60,$e0,$08
  db    $16,$28,$50,$41,$52,$53,$29,$e2,$08,$17,$28,$46,$49,$4e,$44,$29
  db    $60,$da,$08,$16,$28,$46,$49,$4e,$44,$29,$dc,$08,$17,$43,$4d,$4f
  db    $56,$45,$3e,$60,$d4,$08,$16,$43,$4d,$4f,$56,$45,$3e,$d6,$08,$16
  db    $43,$4d,$4f,$56,$45,$60,$ce,$08,$15,$43,$4d,$4f,$56,$45,$d0,$08
  db    $16,$28,$43,$4d,$50,$29,$60,$c8,$08,$15,$28,$43,$4d,$50,$29,$ca
  db    $08,$14,$21,$52,$2d,$60,$c2,$08,$13,$21,$52,$2d,$c4,$08,$15,$43
  db    $21,$52,$2d,$60,$bc,$08,$14,$43,$21,$52,$2d,$be,$08,$15,$43,$21
  db    $52,$2b,$60,$b6,$08,$14,$43,$21,$52,$2b,$b8,$08,$15,$43,$40,$52
  db    $2b,$60,$b0,$08,$14,$43,$40,$52,$2b,$b2,$08,$14,$58,$4f,$52,$60
  db    $ac,$08,$13,$58,$4f,$52,$ae,$08,$13,$41,$40,$60,$a6,$08,$12,$41
  db    $40,$a8,$08,$13,$41,$21,$60,$a0,$08,$12,$41,$21,$a2,$08,$12,$21
  db    $60,$9a,$08,$11,$21,$9c,$08,$12,$40,$60,$94,$08,$11,$40,$96,$08
  db    $17,$52,$32,$53,$4b,$49,$50,$60,$8e,$08,$16,$52,$32,$53,$4b,$49
  db    $50,$90,$08,$16,$52,$53,$4b,$49,$50,$60,$8a,$08,$15,$52,$53,$4b
  db    $49,$50,$8c,$08,$17,$52,$32,$44,$52,$4f,$50,$60,$86,$08,$16,$52
  db    $32,$44,$52,$4f,$50,$88,$08,$16,$52,$44,$52,$4f,$50,$60,$82,$08
  db    $15,$52,$44,$52,$4f,$50,$84,$08,$12,$4b,$60,$7c,$08,$11,$4b,$7e
  db    $08,$14,$4e,$45,$47,$60,$76,$08,$13,$4e,$45,$47,$78,$08,$13,$31
  db    $2b,$60,$72,$08,$12,$31,$2b,$74,$08,$13,$31,$2d,$60,$6c,$08,$12
  db    $31,$2d,$6e,$08,$12,$2b,$60,$68,$08,$11,$2b,$6a,$08,$14,$2b,$32
  db    $2f,$60,$64,$08,$13,$2b,$32,$2f,$66,$08,$14,$41,$4e,$44,$60,$60
  db    $08,$13,$41,$4e,$44,$62,$08,$17,$49,$4e,$56,$45,$52,$54,$60,$5c
  db    $08,$16,$49,$4e,$56,$45,$52,$54,$5e,$08,$15,$4e,$41,$4e,$44,$60
  db    $58,$08,$14,$4e,$41,$4e,$44,$5a,$08,$13,$52,$40,$60,$54,$08,$12
  db    $52,$40,$56,$08,$13,$52,$3e,$60,$50,$08,$12,$52,$3e,$52,$08,$13
  db    $3e,$52,$60,$4c,$08,$12,$3e,$52,$4e,$08,$14,$52,$4f,$54,$60,$44
  db    $08,$13,$52,$4f,$54,$46,$08,$15,$4f,$56,$45,$52,$60,$3e,$08,$14
  db    $4f,$56,$45,$52,$40,$08,$15,$53,$57,$41,$50,$60,$3a,$08,$14,$53
  db    $57,$41,$50,$3c,$08,$15,$44,$52,$4f,$50,$60,$36,$08,$14,$44,$52
  db    $4f,$50,$38,$08,$14,$44,$55,$50,$60,$32,$08,$13,$44,$55,$50,$34
  db    $08,$17,$45,$58,$45,$43,$55,$54,$45,$30,$08,$13,$4c,$49,$54,$2e
  db    $08,$00
