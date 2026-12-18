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
; Forth image  $082C-$1DF4 (5577 bytes): code $082C-$153D, glued dictionary $153E-$1DF4
; COLD moves the dictionary to $774B-$7FFF (grows DOWN from $8000); free memory starts at $153E
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $f2,$14,$01,$bc,$01,$ac,$64,$12,$7d,$ad,$64,$12,$d1,$a6,$01,$7c
  db    $64,$12,$d1,$aa,$7d,$7d,$64,$12,$a1,$ad,$7d,$d7,$64,$12,$ad,$76
  db    $64,$12,$c1,$63,$64,$12,$3d,$36,$64,$12,$c1,$12,$64,$12,$01,$80
  db    $01,$c0,$64,$12,$01,$80,$c1,$63,$64,$12,$c1,$f2,$64,$12,$c1,$b2
  db    $64,$12,$33,$bb,$01,$c0,$64,$12,$73,$ab,$01,$c0,$64,$12,$73,$a9
  db    $01,$c0,$64,$12,$7b,$ad,$01,$ac,$c1,$bf,$ad,$bf,$91,$b2,$01,$fc
  db    $71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf,$01,$c0,$94,$08,$01,$c0
  db    $01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a
  db    $c1,$d7,$88,$08,$84,$08,$3e,$15,$88,$08,$84,$08,$4b,$77,$88,$08
  db    $84,$08,$0a,$00,$88,$08,$84,$08,$00,$00,$88,$08,$84,$08,$00,$00
  db    $88,$08,$84,$08,$00,$00,$88,$08,$84,$08,$00,$00,$88,$08,$84,$08
  db    $00,$00,$88,$08,$84,$08,$00,$00,$88,$08,$84,$08,$00,$00,$88,$08
  db    $84,$08,$00,$00,$8c,$08,$86,$08,$00,$00,$88,$08,$84,$08,$00,$00
  db    $88,$08,$84,$08,$00,$00,$88,$08,$84,$08,$00,$00,$73,$ad,$01,$c0
  db    $7b,$ad,$7d,$6d,$c1,$22,$01,$60,$03,$40,$01,$60,$01,$c0,$ed,$63
  db    $05,$40,$51,$66,$03,$00,$59,$66,$01,$c0,$01,$50,$f3,$0f,$01,$50
  db    $1c,$09,$ed,$0f,$2e,$08,$00,$80,$31,$36,$1c,$09,$e3,$0f,$01,$6c
  db    $01,$2c,$01,$3c,$01,$5c,$01,$1c,$01,$ec,$f5,$cf,$01,$c0,$ed,$cf
  db    $01,$c0,$eb,$cf,$01,$c0,$2e,$08,$00,$80,$d1,$5a,$01,$70,$2e,$08
  db    $00,$80,$d1,$5a,$f5,$7c,$01,$c0,$71,$ad,$eb,$0f,$01,$60,$30,$09
  db    $03,$40,$1a,$09,$01,$c0,$a8,$08,$52,$09,$05,$40,$01,$20,$03,$00
  db    $08,$09,$01,$c0,$a8,$08,$52,$09,$05,$40,$08,$09,$03,$00,$01,$20
  db    $01,$c0,$2d,$61,$51,$66,$01,$10,$73,$0f,$a1,$6a,$21,$b7,$7b,$12
  db    $2d,$97,$fd,$ac,$01,$fc,$92,$08,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$88,$08,$86,$08,$28,$15
  db    $ff,$cf,$71,$ad,$15,$40,$d1,$7a,$01,$70,$c2,$0c,$09,$40,$e0,$08
  db    $ae,$08,$e6,$08,$b4,$08,$28,$0a,$e2,$14,$2f,$71,$d9,$cf,$3b,$36
  db    $01,$c0,$1c,$09,$2c,$0a,$01,$3f,$01,$c0,$01,$60,$03,$40,$01,$c0
  db    $c1,$b2,$ad,$bd,$f3,$cf,$01,$2c,$3f,$c0,$01,$c0,$ce,$08,$d4,$08
  db    $9c,$08,$d4,$08,$e7,$cf,$d2,$08,$a8,$08,$fc,$08,$f6,$08,$01,$c0
  db    $5e,$0a,$4e,$0a,$88,$0a,$01,$60,$ff,$ac,$01,$fc,$64,$0a,$0d,$c0
  db    $01,$a0,$68,$0a,$01,$70,$72,$09,$a2,$09,$a7,$6a,$fd,$cf,$01,$d7
  db    $ed,$cf,$01,$70,$60,$0a,$bf,$c0,$ef,$cf,$7d,$a9,$f8,$08,$fe,$08
  db    $01,$c0,$ff,$ac,$c9,$12,$01,$fc,$f1,$cf,$51,$66,$1f,$c0,$03,$c0
  db    $01,$c0,$b4,$0a,$01,$2c,$f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$61,$a6
  db    $01,$57,$f3,$0f,$a8,$08,$01,$50,$30,$09,$61,$aa,$01,$d7,$30,$09
  db    $01,$a0,$68,$09,$71,$ad,$68,$09,$7b,$ad,$51,$66,$01,$70,$c2,$0a
  db    $01,$70,$07,$40,$71,$ad,$1a,$09,$71,$ad,$01,$70,$03,$40,$1a,$09
  db    $01,$c0,$d0,$0a,$07,$0e,$d0,$0a,$01,$2c,$01,$ad,$07,$00,$db,$d6
  db    $30,$08,$01,$70,$f9,$8f,$c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$a8,$08
  db    $01,$50,$07,$40,$a7,$aa,$01,$65,$05,$00,$a1,$22,$db,$cf,$01,$c0
  db    $a1,$6e,$01,$d7,$84,$0a,$01,$c0,$8e,$09,$e9,$cf,$ef,$cf,$01,$c0
  db    $8e,$09,$ed,$cf,$01,$c0,$2e,$08,$01,$f0,$73,$a9,$01,$c0,$88,$08
  db    $86,$08,$42,$0b,$2e,$08,$04,$f0,$73,$ab,$fd,$c1,$3d,$36,$88,$08
  db    $86,$08,$50,$0b,$13,$c0,$4c,$0b,$01,$c0,$3f,$c0,$4c,$0b,$01,$c0
  db    $01,$60,$0f,$40,$d1,$a6,$01,$70,$84,$0a,$4c,$0b,$7f,$ad,$79,$ad
  db    $ef,$0f,$91,$0d,$01,$76,$84,$0a,$7f,$ad,$71,$ad,$a8,$08,$6c,$0b
  db    $e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$64,$09,$05,$40,$0d,$c0
  db    $01,$12,$5f,$c0,$c1,$12,$bc,$08,$ca,$0a,$7b,$ad,$01,$60,$05,$40
  db    $a2,$0b,$03,$00,$01,$20,$01,$70,$94,$0b,$4c,$0b,$01,$c0,$a2,$0b
  db    $a9,$0f,$01,$60,$30,$09,$07,$40,$59,$c0,$4c,$0b,$1a,$09,$a2,$0b
  db    $99,$0f,$01,$60,$d2,$08,$01,$12,$cc,$08,$01,$c0,$61,$a6,$01,$50
  db    $d8,$08,$50,$0b,$19,$6c,$26,$09,$d1,$a6,$13,$7c,$26,$09,$a2,$08
  db    $1c,$09,$4d,$40,$0f,$6c,$26,$09,$d1,$a6,$01,$70,$fd,$c0,$26,$09
  db    $a2,$08,$1b,$40,$01,$20,$da,$08,$13,$40,$da,$08,$01,$80,$d8,$08
  db    $0f,$c0,$42,$0b,$3f,$c0,$42,$0b,$0f,$c0,$42,$0b,$21,$00,$da,$08
  db    $a1,$76,$52,$09,$17,$40,$01,$60,$42,$0b,$d1,$a6,$01,$70,$da,$08
  db    $01,$12,$9e,$09,$da,$08,$01,$e0,$d8,$08,$03,$00,$01,$20,$a3,$0f
  db    $01,$2f,$da,$08,$25,$0f,$88,$08,$86,$08,$d8,$0b,$d4,$08,$01,$c0
  db    $ce,$08,$d4,$08,$9c,$08,$84,$0a,$01,$c0,$d4,$08,$07,$40,$d4,$08
  db    $01,$80,$d2,$08,$01,$c0,$ff,$ac,$f9,$ec,$01,$fc,$ff,$ac,$01,$80
  db    $f9,$cf,$01,$fc,$01,$60,$84,$0a,$0d,$c0,$31,$36,$eb,$12,$2d,$b7
  db    $01,$60,$84,$0a,$0d,$6c,$3b,$36,$01,$d7,$0f,$c0,$ca,$0a,$08,$09
  db    $e1,$12,$c1,$12,$f0,$08,$b6,$08,$f7,$cf,$0b,$40,$ea,$08,$ef,$cf
  db    $73,$ab,$df,$cf,$05,$00,$61,$26,$01,$50,$01,$c0,$f0,$08,$6b,$6a
  db    $ff,$cf,$f9,$ec,$92,$0c,$01,$70,$68,$0c,$05,$40,$df,$fc,$01,$c0
  db    $01,$70,$92,$0c,$c1,$ee,$2e,$08,$f2,$08,$e1,$cf,$a1,$12,$21,$b7
  db    $2e,$08,$aa,$0c,$55,$0c,$88,$08,$84,$08,$00,$00,$b0,$08,$d4,$0c
  db    $c1,$12,$b0,$08,$01,$12,$ae,$08,$01,$c0,$b0,$08,$73,$a9,$e1,$cf
  db    $f1,$0f,$b0,$08,$9e,$09,$df,$cf,$e9,$0f,$b0,$08,$df,$cf,$31,$36
  db    $05,$40,$df,$cf,$de,$0c,$01,$c0,$d9,$ec,$3d,$36,$51,$66,$c0,$08
  db    $01,$c0,$b0,$08,$c0,$08,$df,$cf,$e6,$0c,$e3,$cf,$c6,$08,$01,$c0
  db    $e3,$6c,$26,$09,$09,$40,$01,$20,$2e,$08,$00,$10,$01,$c0,$e1,$6c
  db    $26,$09,$07,$40,$01,$20,$ff,$c1,$01,$c0,$df,$cf,$26,$09,$05,$40
  db    $1f,$c0,$03,$00,$df,$cf,$01,$c0,$c2,$08,$1c,$09,$03,$40,$0e,$0d
  db    $c8,$08,$1c,$09,$0b,$40,$df,$6c,$31,$36,$05,$40,$08,$0d,$0e,$0d
  db    $01,$60,$c8,$08,$1c,$0d,$be,$0a,$c2,$08,$73,$ab,$a2,$08,$c2,$08
  db    $73,$a9,$c8,$08,$01,$80,$c6,$08,$e5,$6c,$26,$09,$d1,$a6,$0f,$7c
  db    $26,$09,$a2,$08,$c8,$08,$30,$09,$a2,$08,$71,$ad,$17,$c0,$26,$09
  db    $a2,$08,$03,$40,$08,$0d,$01,$c0,$08,$0d,$4f,$0f,$0b,$c0,$44,$0d
  db    $0b,$c0,$44,$0d,$09,$c0,$a1,$0f,$01,$60,$1c,$09,$07,$40,$01,$20
  db    $98,$0d,$01,$c0,$01,$6e,$1c,$09,$19,$40,$c2,$08,$1c,$09,$c8,$08
  db    $e3,$cf,$26,$09,$a2,$08,$0b,$40,$01,$20,$98,$0d,$0f,$c0,$44,$0d
  db    $01,$c0,$2e,$08,$2e,$08,$94,$0d,$11,$0f,$c2,$08,$1c,$09,$03,$40
  db    $0e,$0d,$11,$6c,$52,$09,$05,$40,$e1,$cf,$03,$00,$df,$cf,$c8,$08
  db    $71,$ad,$52,$09,$05,$40,$08,$0d,$0e,$0d,$19,$6c,$52,$09,$07,$40
  db    $19,$c0,$9c,$08,$05,$00,$17,$c0,$9c,$08,$c8,$08,$1c,$0d,$01,$6a
  db    $90,$09,$01,$80,$31,$36,$8e,$09,$17,$7c,$be,$0a,$a2,$08,$c2,$08
  db    $73,$ab,$a2,$08,$c2,$08,$73,$a9,$e3,$0e,$01,$a0,$90,$09,$01,$70
  db    $1c,$0d,$90,$09,$a8,$08,$90,$09,$f5,$cf,$05,$40,$01,$20,$03,$00
  db    $9c,$08,$01,$60,$30,$09,$05,$40,$19,$c0,$03,$00,$17,$c0,$01,$12
  db    $d6,$0d,$01,$c0,$01,$a6,$17,$c0,$26,$09,$13,$40,$01,$26,$09,$40
  db    $01,$67,$26,$0e,$df,$cf,$05,$00,$01,$72,$e1,$cf,$01,$c0,$61,$72
  db    $07,$40,$44,$0d,$51,$66,$03,$00,$df,$2c,$01,$c0,$08,$09,$df,$6c
  db    $26,$09,$05,$40,$61,$26,$01,$50,$01,$c0,$01,$80,$2e,$08,$00,$10
  db    $ca,$0a,$e3,$cf,$50,$0e,$12,$09,$05,$40,$78,$0e,$01,$c0,$ff,$c1
  db    $ca,$0a,$e1,$cf,$50,$0e,$12,$09,$05,$40,$78,$0e,$01,$c0,$1f,$c0
  db    $ca,$0a,$df,$cf,$50,$0e,$12,$09,$05,$40,$78,$0e,$01,$c0,$17,$6c
  db    $26,$09,$05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$44,$0d,$03,$00
  db    $01,$20,$5d,$66,$b1,$6a,$01,$72,$86,$0e,$71,$ad,$e1,$cf,$a1,$12
  db    $01,$d7,$e1,$cf,$26,$09,$ed,$4f,$01,$2c,$01,$60,$2e,$08,$00,$08
  db    $01,$12,$2e,$08,$00,$10,$f5,$cf,$59,$0b,$2e,$08,$fe,$0f,$3f,$36
  db    $d1,$a6,$b1,$7a,$01,$72,$2e,$08,$00,$f0,$31,$36,$a1,$12,$a1,$d7
  db    $2d,$97,$08,$0d,$b1,$6a,$01,$72,$df,$cf,$31,$36,$13,$40,$b0,$08
  db    $d1,$a6,$01,$70,$9c,$08,$e1,$cf,$9c,$08,$e6,$0e,$f6,$0e,$01,$c0
  db    $d8,$0c,$7b,$ad,$2d,$97,$08,$0d,$71,$ad,$b0,$08,$e1,$cf,$01,$12
  db    $9c,$08,$e6,$0e,$2e,$08,$fe,$0f,$31,$36,$a2,$08,$df,$cf,$a2,$08
  db    $99,$0d,$08,$0d,$b0,$08,$2e,$08,$01,$40,$8f,$0d,$1b,$c0,$44,$0d
  db    $08,$0d,$b0,$08,$2e,$08,$01,$80,$81,$0d,$08,$0d,$b0,$08,$51,$66
  db    $79,$0d,$08,$0d,$b0,$08,$df,$cf,$e6,$0c,$71,$ad,$0e,$0f,$01,$c0
  db    $08,$0d,$b0,$08,$01,$c0,$08,$0d,$b0,$08,$df,$cf,$e6,$0c,$b0,$08
  db    $7d,$ad,$2e,$08,$00,$40,$9f,$0f,$0e,$0f,$2e,$08,$00,$80,$97,$0f
  db    $51,$66,$93,$0f,$5d,$66,$2e,$08,$36,$08,$e1,$cf,$01,$12,$d0,$0e
  db    $09,$c0,$44,$0d,$08,$0d,$2e,$08,$03,$40,$e6,$0c,$b0,$08,$df,$cf
  db    $e6,$0c,$e1,$cf,$83,$0d,$ab,$0f,$e1,$cf,$44,$0d,$12,$09,$05,$40
  db    $0e,$0f,$f9,$0f,$01,$c0,$08,$0d,$b0,$08,$2e,$08,$01,$40,$e6,$0c
  db    $7d,$ad,$51,$66,$32,$0f,$0e,$0f,$01,$c0,$2e,$08,$7e,$08,$e1,$cf
  db    $01,$12,$d0,$0e,$08,$0d,$b0,$08,$01,$c0,$2e,$08,$14,$0b,$94,$0d
  db    $2e,$08,$00,$40,$31,$0f,$01,$a0,$b0,$08,$51,$66,$ee,$0c,$48,$0c
  db    $0b,$40,$4c,$0c,$a1,$76,$26,$09,$1c,$09,$03,$00,$51,$66,$09,$40
  db    $4c,$0c,$ee,$0c,$56,$0c,$e7,$0f,$56,$0c,$b0,$08,$d1,$a6,$01,$70
  db    $9c,$08,$01,$80,$71,$ad,$9e,$09,$f6,$0c,$c1,$72,$2e,$08,$80,$0b
  db    $94,$0d,$43,$c0,$02,$10,$01,$c0,$48,$0c,$0b,$40,$4c,$0c,$51,$c0
  db    $26,$09,$1c,$09,$03,$00,$51,$66,$05,$40,$56,$0c,$eb,$0f,$fb,$0b
  db    $2e,$08,$44,$10,$30,$08,$01,$c0,$51,$66,$d2,$08,$01,$c0,$2e,$08
  db    $64,$10,$30,$08,$01,$c0,$17,$c0,$cf,$0c,$b6,$08,$70,$0c,$19,$0d
  db    $a4,$0d,$01,$c0,$08,$0d,$f6,$0c,$d8,$0c,$7c,$0a,$01,$20,$a2,$09
  db    $84,$0a,$e3,$cf,$01,$12,$b6,$08,$71,$ad,$9c,$08,$01,$60,$b4,$08
  db    $a2,$09,$84,$0a,$1f,$c0,$a7,$12,$01,$d7,$9e,$09,$7b,$ad,$71,$6d
  db    $a2,$09,$84,$0a,$eb,$12,$2f,$97,$a2,$09,$d1,$ea,$01,$70,$a2,$09
  db    $84,$0a,$ed,$cf,$01,$c0,$b1,$7a,$c1,$72,$08,$0d,$b0,$08,$de,$08
  db    $b6,$08,$e4,$08,$01,$c0,$c6,$10,$80,$10,$d1,$0b,$7c,$0a,$d1,$2a
  db    $01,$70,$b6,$08,$01,$80,$01,$60,$b4,$08,$9e,$09,$8a,$10,$0f,$c0
  db    $b6,$08,$ae,$0a,$01,$c0,$c6,$10,$f6,$0c,$d8,$0c,$d8,$10,$ad,$0b
  db    $ec,$08,$01,$60,$84,$0a,$0d,$c0,$31,$36,$01,$12,$e3,$cf,$01,$12
  db    $84,$0a,$01,$c0,$51,$66,$df,$0f,$df,$cf,$db,$0f,$e1,$cf,$d7,$0f
  db    $17,$c0,$44,$0d,$6f,$0b,$80,$10,$2e,$08,$92,$08,$6b,$0c,$7c,$0a
  db    $92,$0c,$1f,$09,$2a,$11,$a4,$0d,$01,$c0,$1f,$c0,$ba,$08,$01,$c0
  db    $13,$c0,$ba,$08,$01,$c0,$4b,$08,$21,$61,$21,$61,$2d,$71,$73,$ab
  db    $01,$ac,$5f,$c0,$9c,$08,$13,$6c,$f5,$cf,$03,$40,$01,$c0,$21,$c0
  db    $9c,$08,$9b,$cf,$37,$36,$33,$c0,$f5,$cf,$05,$40,$13,$c0,$c1,$12
  db    $db,$2c,$01,$c0,$f1,$ff,$e1,$f7,$c1,$ff,$ef,$cf,$dd,$cd,$31,$36
  db    $0b,$40,$77,$ad,$01,$65,$1f,$c0,$03,$c0,$01,$2c,$01,$60,$4e,$11
  db    $ef,$6c,$f5,$cf,$0d,$40,$08,$09,$77,$ad,$01,$65,$1f,$c0,$03,$c0
  db    $01,$2c,$01,$26,$45,$c0,$26,$09,$0f,$40,$01,$28,$01,$80,$fd,$c1
  db    $3f,$36,$f1,$ec,$57,$66,$c1,$65,$47,$c0,$26,$09,$09,$40,$1f,$2c
  db    $f1,$cf,$57,$66,$c1,$65,$70,$11,$01,$c0,$08,$0b,$ff,$ac,$76,$11
  db    $7d,$12,$01,$60,$1c,$09,$03,$40,$01,$ec,$13,$c0,$f1,$cf,$61,$a6
  db    $d1,$5a,$01,$77,$c6,$11,$d1,$a6,$01,$70,$05,$40,$61,$26,$01,$5c
  db    $01,$80,$84,$0a,$45,$6c,$26,$09,$71,$ad,$47,$c0,$26,$09,$a2,$08
  db    $1a,$09,$01,$c0,$01,$60,$1b,$40,$d1,$a6,$01,$70,$84,$0a,$59,$c0
  db    $26,$09,$0f,$40,$01,$80,$7f,$ad,$71,$ad,$ce,$11,$71,$ad,$1a,$09
  db    $7d,$ad,$ce,$11,$01,$c0,$a8,$0a,$00,$12,$29,$08,$a8,$0a,$00,$12
  db    $50,$0a,$a4,$0d,$01,$c0,$46,$11,$22,$12,$30,$08,$28,$12,$94,$0d
  db    $01,$70,$d2,$08,$01,$70,$cc,$08,$01,$c0,$ce,$08,$01,$a0,$d4,$08
  db    $01,$a0,$2e,$08,$3c,$12,$01,$a0,$ce,$0b,$80,$0a,$09,$40,$f2,$08
  db    $32,$12,$4a,$11,$f5,$0f,$01,$2c,$01,$70,$69,$0c,$01,$70,$2c,$0b
  db    $46,$12,$01,$c0,$c6,$10,$80,$10,$2e,$08,$64,$12,$94,$0d,$2d,$0a
  db    $80,$10,$2e,$08,$68,$12,$94,$0d,$75,$c0,$02,$10,$01,$c0,$68,$12
  db    $0a,$43,$41,$4c,$4c,$20,$54,$48,$45,$4e,$20,$00,$fc,$10,$1f,$6c
  db    $52,$09,$05,$40,$44,$0d,$01,$c0,$1f,$c0,$9c,$08,$d6,$0d,$01,$c0
  db    $2e,$08,$98,$12,$27,$0e,$12,$09,$0b,$40,$01,$80,$7b,$ad,$b2,$12
  db    $01,$70,$e6,$0c,$01,$c0,$f6,$0c,$01,$68,$8e,$09,$d8,$0c,$01,$12
  db    $86,$10,$b2,$12,$01,$c0,$01,$c0,$73,$a9,$01,$c0,$12,$09,$0b,$40
  db    $01,$80,$7b,$ad,$d8,$12,$01,$70,$a4,$0d,$01,$c0,$2e,$08,$d2,$10
  db    $30,$08,$01,$6a,$d8,$12,$01,$70,$a4,$0d,$2e,$08,$c2,$12,$94,$0d
  db    $80,$0a,$07,$40,$92,$0c,$4e,$0a,$07,$00,$01,$20,$2e,$08,$e6,$0c
  db    $94,$0d,$17,$c0,$44,$0d,$7d,$09,$2e,$08,$84,$08,$df,$cf,$c2,$12
  db    $e6,$0c,$01,$c0,$2e,$08,$92,$08,$df,$cf,$c2,$12,$e6,$0c,$01,$c0
  db    $2e,$08,$86,$08,$df,$cf,$c2,$12,$e6,$0c,$01,$c0,$2e,$08,$88,$08
  db    $2e,$08,$84,$08,$e1,$cf,$c2,$12,$e6,$0c,$01,$c0,$2e,$08,$88,$08
  db    $2e,$08,$86,$08,$e1,$cf,$c2,$12,$e6,$0c,$01,$c0,$2e,$08,$8c,$08
  db    $2e,$08,$86,$08,$e1,$cf,$c2,$12,$e6,$0c,$01,$c0,$2e,$08,$90,$08
  db    $2e,$08,$88,$08,$2e,$08,$84,$08,$e3,$cf,$c2,$12,$e6,$0c,$01,$c0
  db    $2e,$08,$90,$08,$2e,$08,$88,$08,$2e,$08,$86,$08,$e3,$cf,$c2,$12
  db    $e6,$0c,$01,$c0,$51,$66,$a1,$ad,$71,$d7,$12,$09,$0d,$40,$01,$a0
  db    $0c,$09,$9e,$09,$79,$6e,$ed,$cf,$01,$c0,$10,$09,$01,$c0,$b0,$08
  db    $d1,$a6,$01,$70,$90,$13,$2b,$09,$b0,$08,$e1,$cf,$9c,$08,$30,$08
  db    $b0,$08,$9c,$08,$e9,$0f,$7c,$0a,$92,$0c,$4e,$0a,$71,$ad,$8e,$09
  db    $9c,$08,$01,$c0,$df,$cf,$c2,$13,$12,$09,$03,$40,$30,$08,$01,$c0
  db    $e1,$cf,$c2,$13,$12,$09,$03,$40,$30,$08,$01,$c0,$df,$cf,$c2,$13
  db    $12,$09,$03,$40,$94,$0d,$01,$c0,$e1,$cf,$c2,$13,$12,$09,$03,$40
  db    $94,$0d,$01,$c0,$2a,$11,$e1,$cf,$a1,$12,$2d,$97,$2a,$11,$e1,$cf
  db    $01,$12,$a4,$0d,$2e,$08,$d4,$12,$7f,$09,$2e,$08,$0a,$f0,$73,$ab
  db    $fd,$c1,$3d,$36,$2e,$08,$08,$f0,$73,$a9,$2e,$08,$08,$f0,$73,$ab
  db    $fd,$c1,$31,$36,$1c,$09,$01,$c0,$51,$66,$02,$09,$16,$14,$12,$09
  db    $31,$40,$13,$6c,$26,$09,$05,$40,$db,$2c,$01,$c0,$19,$6c,$26,$09
  db    $05,$40,$01,$20,$1b,$00,$04,$09,$9b,$c0,$52,$09,$11,$40,$5f,$c5
  db    $04,$09,$01,$12,$9e,$09,$04,$09,$01,$e0,$02,$09,$03,$00,$01,$20
  db    $cb,$0f,$04,$09,$1c,$09,$1c,$09,$01,$c0,$20,$14,$1c,$09,$2c,$0a
  db    $07,$6e,$6f,$20,$66,$69,$6c,$65,$34,$14,$09,$40,$5f,$c5,$04,$09
  db    $46,$12,$f5,$0f,$01,$c0,$64,$0a,$9f,$c0,$8c,$0a,$dd,$0f,$b6,$08
  db    $01,$60,$84,$0a,$15,$40,$01,$66,$84,$0a,$0d,$c0,$3b,$36,$eb,$d7
  db    $01,$d7,$6c,$0b,$66,$0b,$7c,$0c,$e7,$0f,$01,$20,$60,$0b,$01,$c0
  db    $80,$0b,$03,$20,$4f,$6b,$60,$0b,$80,$0b,$04,$56,$4d,$3e,$20,$00
  db    $01,$c0,$88,$08,$86,$08,$bc,$14,$08,$0d,$3c,$11,$90,$0c,$01,$c0
  db    $88,$08,$86,$08,$d4,$14,$de,$14,$ff,$c3,$ff,$c1,$44,$0c,$46,$12
  db    $d0,$14,$f5,$0f,$01,$c0,$90,$0c,$b0,$08,$e1,$cf,$01,$12,$b6,$08
  db    $b0,$08,$73,$ab,$ed,$cf,$80,$0b,$1f,$4e,$49,$42,$46,$4f,$52,$54
  db    $48,$20,$6f,$6e,$20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62
  db    $62,$6c,$65,$20,$6f,$70,$73,$29,$60,$0b,$bb,$0f,$66,$0b,$a8,$0a
  db    $6c,$0b,$66,$0b,$6c,$0b,$60,$0b,$80,$0b,$04,$56,$4d,$3e,$20,$00
  db    $01,$c0,$b5,$08,$16,$28,$45,$52,$52,$56,$29,$28,$15,$14,$43,$4f
  db    $4c,$44,$f2,$14,$15,$46,$4f,$52,$54,$48,$e2,$14,$15,$56,$49,$4e
  db    $49,$54,$de,$14,$16,$28,$49,$4e,$49,$54,$29,$d4,$14,$13,$56,$4f
  db    $4b,$d0,$14,$12,$4f,$4b,$bc,$14,$15,$57,$4f,$52,$44,$53,$9a,$14
  db    $14,$4c,$4f,$41,$44,$92,$14,$17,$49,$4e,$43,$4c,$55,$44,$45,$76
  db    $14,$15,$46,$4c,$49,$4e,$45,$34,$14,$15,$46,$4f,$50,$45,$4e,$20
  db    $14,$14,$46,$4b,$45,$59,$16,$14,$13,$49,$53,$60,$08,$14,$12,$49
  db    $53,$00,$14,$13,$41,$54,$60,$f4,$13,$13,$54,$4f,$60,$e8,$13,$12
  db    $41,$54,$dc,$13,$12,$54,$4f,$d0,$13,$12,$4d,$54,$c2,$13,$14,$41
  db    $52,$59,$2c,$b4,$13,$15,$43,$4c,$41,$52,$59,$aa,$13,$14,$46,$49
  db    $4c,$4c,$92,$13,$15,$45,$52,$41,$53,$45,$90,$13,$15,$56,$51,$55
  db    $41,$4e,$7c,$13,$14,$51,$55,$41,$4e,$68,$13,$15,$50,$4f,$49,$4e
  db    $54,$58,$13,$16,$56,$45,$43,$54,$4f,$52,$48,$13,$15,$56,$41,$4c
  db    $55,$45,$38,$13,$15,$44,$45,$46,$45,$52,$2c,$13,$13,$56,$41,$52
  db    $20,$13,$15,$43,$4f,$4e,$53,$54,$14,$13,$17,$43,$52,$45,$41,$54
  db    $4f,$52,$e8,$12,$15,$2c,$4c,$49,$54,$53,$d8,$12,$15,$53,$54,$4f
  db    $52,$45,$d4,$12,$14,$4e,$4f,$4f,$50,$d2,$12,$14,$4d,$54,$48,$44
  db    $c2,$12,$14,$2c,$41,$4c,$4c,$b2,$12,$1b,$2d,$2f,$60,$98,$12,$1f
  db    $1c,$21,$52,$2d,$60,$98,$12,$1e,$1b,$2b,$2a,$60,$98,$12,$1d,$1d
  db    $43,$40,$52,$2b,$60,$98,$12,$1c,$1d,$43,$21,$52,$2b,$60,$98,$12
  db    $1b,$1a,$4b,$60,$98,$12,$1a,$1d,$43,$21,$52,$2d,$60,$98,$12,$19
  db    $1f,$28,$46,$49,$4e,$44,$29,$60,$98,$12,$18,$1b,$55,$3c,$60,$98
  db    $12,$17,$1b,$45,$58,$60,$98,$12,$16,$1b,$41,$21,$60,$98,$12,$15
  db    $1b,$41,$40,$60,$98,$12,$14,$1e,$43,$4d,$4f,$56,$45,$60,$98,$12
  db    $13,$1f,$43,$4d,$4f,$56,$45,$3e,$60,$98,$12,$12,$1d,$4d,$45,$4d
  db    $3d,$60,$98,$12,$11,$1f,$28,$50,$41,$52,$53,$29,$60,$98,$12,$10
  db    $1e,$52,$44,$52,$4f,$50,$60,$98,$12,$0f,$1b,$31,$2b,$60,$98,$12
  db    $0e,$1b,$58,$52,$60,$98,$12,$0d,$1b,$28,$58,$60,$98,$12,$0c,$1c
  db    $40,$52,$2b,$60,$98,$12,$0b,$1b,$3e,$52,$60,$98,$12,$0a,$1c,$21
  db    $52,$2b,$60,$98,$12,$09,$1d,$28,$49,$46,$2d,$60,$98,$12,$08,$1b
  db    $52,$3e,$60,$98,$12,$07,$1c,$44,$55,$50,$60,$98,$12,$06,$1c,$58
  db    $4f,$52,$60,$98,$12,$05,$1c,$28,$49,$46,$60,$98,$12,$04,$1d,$4e
  db    $41,$4e,$44,$60,$98,$12,$03,$1d,$44,$52,$4f,$50,$60,$98,$12,$02
  db    $1c,$2b,$32,$2f,$60,$98,$12,$01,$1b,$28,$3e,$60,$98,$12,$00,$16
  db    $4f,$50,$43,$4f,$44,$45,$ac,$12,$13,$28,$4f,$50,$98,$12,$16,$54
  db    $57,$49,$43,$45,$60,$8a,$12,$12,$4d,$3a,$7c,$12,$12,$4e,$3a,$70
  db    $12,$1d,$44,$4f,$54,$58,$54,$68,$12,$00,$1d,$44,$4f,$4e,$49,$42
  db    $64,$12,$00,$16,$28,$45,$56,$41,$4c,$29,$56,$12,$14,$45,$56,$41
  db    $4c,$46,$12,$15,$49,$52,$45,$53,$54,$3c,$12,$14,$4f,$50,$45,$52
  db    $32,$12,$14,$4e,$55,$4d,$43,$28,$12,$14,$4e,$55,$4d,$49,$22,$12
  db    $16,$4e,$55,$4d,$42,$45,$52,$00,$12,$14,$28,$55,$23,$29,$ce,$11
  db    $15,$28,$4e,$55,$4d,$29,$c6,$11,$15,$28,$44,$49,$47,$29,$76,$11
  db    $16,$28,$46,$41,$49,$4c,$29,$70,$11,$14,$3e,$44,$49,$47,$4e,$11
  db    $15,$40,$45,$58,$45,$43,$4a,$11,$1d,$28,$42,$41,$52,$59,$48,$11
  db    $00,$1d,$28,$57,$41,$52,$59,$46,$11,$00,$1d,$28,$4c,$41,$52,$59
  db    $44,$11,$00,$15,$43,$45,$4c,$4c,$53,$42,$11,$17,$44,$45,$43,$49
  db    $4d,$41,$4c,$3c,$11,$13,$48,$45,$58,$36,$11,$14,$5b,$27,$5d,$60
  db    $30,$11,$11,$27,$2a,$11,$16,$43,$52,$45,$41,$54,$45,$22,$11,$12
  db    $3b,$60,$1c,$11,$15,$4d,$54,$44,$32,$3a,$18,$11,$15,$4d,$54,$44
  db    $31,$3a,$14,$11,$14,$4d,$54,$44,$3a,$10,$11,$14,$4d,$54,$44,$40
  db    $fc,$10,$14,$4d,$54,$44,$4e,$f2,$10,$12,$3d,$4d,$d8,$10,$11,$3a
  db    $d2,$10,$15,$53,$41,$56,$45,$48,$c6,$10,$15,$44,$4f,$43,$4f,$4e
  db    $c2,$10,$14,$28,$3d,$3a,$29,$8a,$10,$12,$3d,$3a,$86,$10,$12,$3d
  db    $48,$80,$10,$12,$3a,$60,$80,$10,$17,$4c,$49,$54,$45,$52,$41,$60
  db    $7c,$10,$17,$52,$45,$43,$55,$52,$53,$60,$76,$10,$15,$45,$58,$49
  db    $54,$60,$72,$10,$12,$5c,$60,$6a,$10,$11,$5c,$64,$10,$12,$28,$60
  db    $5c,$10,$11,$28,$44,$10,$13,$2e,$22,$60,$38,$10,$14,$2c,$53,$54
  db    $52,$02,$10,$15,$4c,$4f,$4f,$50,$60,$f6,$0f,$13,$44,$4f,$60,$e6
  db    $0f,$17,$52,$45,$50,$45,$41,$54,$60,$de,$0f,$16,$57,$48,$49,$4c
  db    $45,$60,$d2,$0f,$16,$43,$41,$53,$45,$3b,$60,$c4,$0f,$16,$45,$4e
  db    $44,$4f,$46,$60,$c2,$0f,$13,$4f,$46,$60,$a2,$0f,$15,$43,$41,$53
  db    $45,$60,$a0,$0f,$16,$41,$47,$41,$49,$4e,$60,$9c,$0f,$16,$4e,$45
  db    $58,$54,$2d,$60,$94,$0f,$16,$55,$4e,$54,$49,$4c,$60,$8e,$0f,$15
  db    $46,$4f,$52,$2d,$60,$82,$0f,$16,$42,$45,$47,$49,$4e,$60,$7c,$0f
  db    $15,$45,$4c,$53,$45,$60,$6e,$0f,$15,$43,$41,$4c,$4c,$60,$66,$0f
  db    $14,$2d,$49,$46,$60,$58,$0f,$13,$49,$46,$60,$4e,$0f,$13,$3c,$42
  db    $52,$32,$0f,$15,$53,$57,$41,$50,$21,$2e,$0f,$15,$54,$48,$45,$4e
  db    $60,$0e,$0f,$15,$50,$41,$54,$43,$48,$f6,$0e,$14,$3f,$46,$41,$52
  db    $e6,$0e,$17,$49,$4e,$4c,$49,$4e,$45,$2c,$d0,$0e,$17,$43,$45,$4c
  db    $4c,$2d,$4f,$50,$86,$0e,$13,$46,$49,$4e,$78,$0e,$15,$4e,$49,$42
  db    $4f,$50,$50,$0e,$15,$45,$53,$43,$4f,$50,$26,$0e,$14,$45,$53,$43
  db    $2c,$d6,$0d,$14,$4c,$49,$54,$2c,$a4,$0d,$15,$30,$4c,$49,$54,$2c
  db    $98,$0d,$15,$43,$41,$4c,$4c,$2c,$94,$0d,$13,$4f,$50,$2c,$44,$0d
  db    $12,$57,$54,$1c,$0d,$14,$4f,$50,$45,$4e,$0e,$0d,$15,$43,$4c,$4f
  db    $53,$45,$08,$0d,$17,$41,$4c,$49,$47,$4e,$45,$44,$04,$0d,$15,$41
  db    $4c,$49,$47,$4e,$f6,$0c,$12,$43,$2c,$ee,$0c,$11,$2c,$e6,$0c,$15
  db    $41,$4c,$4c,$4f,$54,$de,$0c,$14,$48,$45,$52,$45,$d8,$0c,$14,$48
  db    $4f,$46,$53,$d4,$0c,$17,$43,$4f,$4d,$50,$49,$4c,$49,$c2,$0c,$15
  db    $46,$49,$4e,$44,$43,$aa,$0c,$12,$3e,$2c,$a8,$0c,$14,$46,$49,$4e
  db    $44,$92,$0c,$13,$2c,$3c,$60,$90,$0c,$15,$4e,$45,$58,$54,$45,$7c
  db    $0c,$13,$3e,$58,$54,$70,$0c,$14,$44,$45,$43,$42,$68,$0c,$14,$49
  db    $4e,$43,$42,$62,$0c,$13,$2b,$49,$4e,$56,$0c,$12,$43,$48,$4c,$0c
  db    $14,$4d,$4f,$52,$45,$48,$0c,$16,$41,$43,$43,$45,$50,$54,$44,$0c
  db    $14,$41,$43,$43,$45,$d8,$0b,$14,$3e,$54,$49,$42,$ce,$0b,$11,$2e
  db    $be,$0b,$12,$55,$2e,$ba,$0b,$14,$55,$44,$4f,$54,$a2,$0b,$17,$44
  db    $49,$47,$49,$54,$3e,$43,$94,$0b,$14,$28,$2e,$22,$29,$80,$0b,$14
  db    $54,$59,$50,$45,$6c,$0b,$15,$53,$50,$41,$43,$45,$66,$0b,$12,$43
  db    $52,$60,$0b,$13,$4b,$45,$59,$5c,$0b,$14,$42,$4b,$45,$59,$50,$0b
  db    $14,$45,$4d,$49,$54,$4c,$0b,$15,$42,$45,$4d,$49,$54,$42,$0b,$15
  db    $4d,$4f,$56,$45,$57,$3c,$0b,$13,$43,$4d,$50,$36,$0b,$14,$43,$4d
  db    $50,$57,$34,$0b,$15,$43,$4f,$55,$4e,$54,$2c,$0b,$16,$28,$4c,$4f
  db    $4f,$50,$29,$14,$0b,$16,$54,$49,$4d,$45,$53,$7c,$08,$0b,$15,$54
  db    $49,$4d,$45,$53,$06,$0b,$13,$4d,$4f,$44,$02,$0b,$11,$2f,$fe,$0a
  db    $14,$2f,$4d,$4f,$44,$d0,$0a,$15,$55,$2f,$4d,$4f,$44,$ca,$0a,$16
  db    $55,$4d,$2f,$4d,$4f,$44,$c2,$0a,$11,$2a,$be,$0a,$13,$55,$4d,$2a
  db    $b4,$0a,$13,$2b,$43,$21,$ae,$0a,$14,$54,$4f,$4b,$4e,$a8,$0a,$12
  db    $21,$2b,$a6,$0a,$14,$53,$3e,$22,$21,$96,$0a,$15,$50,$41,$52,$53
  db    $3c,$8c,$0a,$14,$57,$4f,$52,$44,$8a,$0a,$12,$43,$40,$84,$0a,$15
  db    $44,$55,$50,$43,$40,$82,$0a,$15,$54,$4f,$4b,$45,$4e,$80,$0a,$16
  db    $54,$4f,$4b,$45,$4e,$3f,$7c,$0a,$15,$50,$41,$52,$53,$45,$68,$0a
  db    $12,$42,$4c,$64,$0a,$1d,$44,$52,$4f,$50,$7c,$60,$0a,$00,$1d,$52
  db    $48,$4f,$4f,$4b,$5e,$0a,$00,$1d,$3f,$53,$4b,$49,$50,$56,$0a,$00
  db    $16,$41,$42,$4f,$52,$54,$3f,$50,$0a,$17,$41,$42,$4f,$52,$54,$3f
  db    $5a,$4e,$0a,$15,$45,$52,$52,$4f,$52,$36,$0a,$1b,$28,$52,$2e,$2c
  db    $0a,$00,$14,$45,$52,$52,$56,$28,$0a,$14,$54,$42,$55,$46,$a2,$09
  db    $12,$43,$21,$9e,$09,$12,$2b,$21,$96,$09,$13,$55,$32,$2f,$90,$09
  db    $12,$32,$2a,$8e,$09,$13,$4d,$41,$58,$80,$09,$13,$4d,$49,$4e,$72
  db    $09,$13,$41,$42,$53,$68,$09,$11,$3e,$64,$09,$11,$3c,$52,$09,$11
  db    $21,$7a,$08,$11,$40,$74,$08,$13,$4e,$45,$47,$60,$08,$12,$31,$2d
  db    $5a,$08,$11,$2b,$56,$08,$13,$41,$4e,$44,$52,$08,$16,$49,$4e,$56
  db    $45,$52,$54,$4e,$08,$14,$2d,$52,$4f,$54,$44,$08,$13,$52,$4f,$54
  db    $3e,$08,$14,$4f,$56,$45,$52,$38,$08,$14,$53,$57,$41,$50,$34,$08
  db    $16,$43,$4d,$4f,$56,$45,$3e,$4e,$09,$15,$43,$4d,$4f,$56,$45,$4a
  db    $09,$12,$55,$3c,$46,$09,$12,$31,$2b,$44,$09,$13,$2b,$32,$2f,$42
  db    $09,$13,$58,$4f,$52,$40,$09,$14,$4e,$41,$4e,$44,$3e,$09,$14,$44
  db    $52,$4f,$50,$3c,$09,$13,$44,$55,$50,$3a,$09,$12,$30,$3c,$30,$09
  db    $12,$3c,$3e,$2a,$09,$11,$3d,$26,$09,$12,$30,$3d,$1c,$09,$16,$4e
  db    $45,$47,$41,$54,$45,$1a,$09,$14,$3f,$44,$55,$50,$12,$09,$15,$32
  db    $44,$52,$4f,$50,$10,$09,$14,$54,$55,$43,$4b,$0c,$09,$13,$4e,$49
  db    $50,$08,$09,$13,$23,$4c,$42,$04,$09,$14,$54,$4f,$4b,$4c,$fe,$08
  db    $14,$54,$4f,$4b,$41,$f8,$08,$15,$46,$4f,$55,$4e,$44,$f2,$08,$12
  db    $46,$45,$ec,$08,$17,$53,$41,$56,$45,$4c,$41,$54,$e6,$08,$16,$53
  db    $41,$56,$45,$44,$50,$e0,$08,$14,$23,$54,$49,$42,$da,$08,$14,$4c
  db    $54,$49,$42,$d4,$08,$14,$45,$54,$49,$42,$ce,$08,$14,$53,$4c,$4f
  db    $54,$c8,$08,$15,$43,$45,$4c,$4c,$50,$c2,$08,$14,$42,$41,$53,$45
  db    $bc,$08,$16,$4c,$41,$54,$45,$53,$54,$b6,$08,$12,$44,$50,$b0,$08
  db    $14,$32,$44,$55,$50,$a8,$08,$12,$4f,$52,$a2,$08,$11,$2d,$9c,$08
  db    $11,$49,$98,$08,$11,$4a,$94,$08,$1d,$44,$4f,$56,$41,$52,$92,$08
  db    $00,$1d,$41,$54,$41,$44,$52,$90,$08,$02,$1f,$53,$45,$54,$50,$4f
  db    $49,$4e,$8c,$08,$01,$1d,$54,$4f,$53,$45,$54,$88,$08,$01,$1e,$54
  db    $4f,$47,$45,$54,$58,$86,$08,$00,$1d,$54,$4f,$47,$45,$54,$84,$08
  db    $00,$15,$28,$44,$4f,$29,$60,$7e,$08,$12,$21,$60,$78,$08,$12,$40
  db    $60,$72,$08,$17,$52,$32,$53,$4b,$49,$50,$60,$6c,$08,$16,$52,$53
  db    $4b,$49,$50,$60,$68,$08,$17,$52,$32,$44,$52,$4f,$50,$60,$64,$08
  db    $14,$4e,$45,$47,$60,$5e,$08,$13,$31,$2d,$60,$58,$08,$12,$2b,$60
  db    $54,$08,$14,$41,$4e,$44,$60,$50,$08,$17,$49,$4e,$56,$45,$52,$54
  db    $60,$4c,$08,$13,$52,$40,$60,$48,$08,$15,$2d,$52,$4f,$54,$60,$42
  db    $08,$14,$52,$4f,$54,$60,$3c,$08,$15,$4f,$56,$45,$52,$60,$36,$08
  db    $15,$53,$57,$41,$50,$60,$32,$08,$17,$45,$58,$45,$43,$55,$54,$45
  db    $30,$08,$13,$4c,$49,$54,$2e,$08,$00
