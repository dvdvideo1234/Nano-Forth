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
  jsr  get3               ; cnt = len, dst = start, src_lo = delim
  tsx                     ;   skips leading delimiters, takes the token,
  txa                     ;   consumes ONE delimiter after it
  clc
  adc  #6
  tax
  txs
  lda  dst_lo
  sta  ar_lo
  lda  dst_hi
  sta  ar_hi
  lda  #0
  sta  tmp
  sta  tmpH               ; token length
ps_skip:
  lda  cnt_lo
  ora  cnt_hi
  beq  ps_none            ; buffer exhausted before a token
  lda  (ar_lo),y          ; y = 0
  cmp  src_lo
  bne  ps_tok
  jsr  ps_adv
  jmp  ps_skip
ps_tok:
  lda  ar_hi
  pha
  lda  ar_lo
  pha                     ; token start
ps_loop:
  lda  cnt_lo
  ora  cnt_hi
  beq  ps_fin
  lda  (ar_lo),y
  cmp  src_lo
  beq  ps_delim
  jsr  ps_adv
  inc  tmp
  bne  ps_loop
  inc  tmpH
  bne  ps_loop
ps_delim:
  jsr  ps_adv             ; the delimiter after the token is consumed
  jmp  ps_fin
ps_none:
  lda  ar_hi
  pha
  lda  ar_lo
  pha
ps_fin:
  lda  tmpH
  pha
  lda  tmp
  pha                     ; token length
  lda  cnt_hi
  pha
  lda  cnt_lo
  pha                     ; rest
  jmp  nibdone
ps_adv:                   ; A + 1, len - 1
  inc  ar_lo
  bne  ps_a1
  inc  ar_hi
ps_a1:
  lda  cnt_lo
  bne  ps_a2
  dec  cnt_hi
ps_a2:
  dec  cnt_lo
  rts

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
; Forth image  $0812-$1D31 (5408 bytes): code $0812-$1559, glued dictionary $155A-$1D31
; COLD moves the dictionary to $782A-$7FFF (grows DOWN from $8000); free memory starts at $155A
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $20,$15,$01,$bc,$01,$7c,$01,$ac,$16,$12,$01,$6c,$16,$12,$01,$2c
  db    $16,$12,$7d,$ad,$16,$12,$d1,$a6,$01,$7c,$16,$12,$d1,$aa,$a1,$77
  db    $c1,$d7,$16,$12,$01,$ac,$16,$12,$01,$7c,$16,$12,$ad,$76,$16,$12
  db    $01,$3c,$16,$12,$c1,$63,$16,$12,$3d,$36,$16,$12,$01,$1c,$16,$12
  db    $c1,$12,$16,$12,$01,$80,$01,$c0,$16,$12,$01,$ec,$16,$12,$01,$80
  db    $c1,$63,$16,$12,$fb,$cf,$01,$c0,$16,$12,$01,$fc,$16,$12,$c1,$f2
  db    $16,$12,$c1,$b2,$16,$12,$33,$bb,$01,$c0,$16,$12,$73,$ab,$01,$c0
  db    $16,$12,$73,$a9,$01,$c0,$16,$12,$f1,$cf,$01,$c0,$16,$12,$ef,$cf
  db    $01,$c0,$16,$12,$01,$5c,$16,$12,$ff,$cf,$01,$c0,$16,$12,$ed,$cf
  db    $01,$c0,$16,$12,$eb,$cf,$01,$c0,$16,$12,$f7,$cf,$01,$c0,$16,$12
  db    $e7,$cf,$01,$c0,$16,$12,$f3,$cf,$01,$c0,$16,$12,$03,$c0,$01,$c0
  db    $16,$12,$07,$c0,$01,$c0,$16,$12,$01,$bc,$16,$12,$01,$9c,$16,$12
  db    $01,$dc,$16,$12,$7b,$ad,$01,$ac,$fb,$cf,$01,$c0,$da,$08,$01,$c0
  db    $01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a
  db    $c1,$d7,$16,$08,$5a,$15,$16,$08,$2a,$78,$16,$08,$00,$00,$16,$08
  db    $0a,$00,$16,$08,$00,$00,$16,$08,$00,$00,$16,$08,$00,$00,$16,$08
  db    $00,$00,$16,$08,$00,$00,$16,$08,$00,$00,$16,$08,$00,$00,$16,$08
  db    $00,$00,$16,$08,$00,$00,$16,$08,$74,$02,$16,$08,$00,$00,$73,$ad
  db    $01,$c0,$7b,$ad,$7d,$6d,$c1,$22,$01,$60,$03,$40,$01,$60,$01,$c0
  db    $d1,$aa,$a1,$77,$ab,$d7,$7b,$d7,$c1,$d7,$ed,$63,$05,$40,$dd,$cf
  db    $03,$00,$db,$cf,$01,$c0,$01,$50,$f3,$0f,$01,$50,$4e,$09,$ed,$0f
  db    $14,$08,$00,$80,$31,$36,$4e,$09,$e3,$0f,$77,$ad,$01,$31,$30,$09
  db    $ef,$0f,$14,$08,$00,$80,$d1,$5a,$01,$70,$14,$08,$00,$80,$d1,$5a
  db    $01,$70,$e7,$0f,$71,$ad,$eb,$0f,$01,$60,$62,$09,$03,$40,$4c,$09
  db    $01,$c0,$ee,$08,$74,$09,$05,$40,$01,$20,$03,$00,$30,$09,$01,$c0
  db    $ee,$08,$74,$09,$05,$40,$30,$09,$03,$00,$01,$20,$01,$c0,$2d,$61
  db    $dd,$cf,$01,$10,$79,$0f,$a1,$6a,$21,$b7,$7b,$12,$2d,$97,$ff,$ac
  db    $01,$fc,$a1,$6a,$21,$b7,$dd,$cd,$3b,$36,$01,$d7,$fd,$c1,$31,$36
  db    $e8,$08,$91,$7a,$c1,$72,$f1,$cf,$dd,$cf,$1f,$c0,$03,$c0,$01,$c0
  db    $d8,$09,$01,$2c,$f1,$cf,$1f,$c0,$07,$c0,$7d,$ad,$dd,$ac,$01,$70
  db    $f3,$0f,$ee,$08,$01,$50,$62,$09,$61,$aa,$01,$d7,$62,$09,$01,$a0
  db    $8a,$09,$71,$ad,$8a,$09,$7b,$ad,$dd,$cf,$01,$70,$e6,$09,$01,$70
  db    $07,$40,$71,$ad,$4c,$09,$71,$ad,$01,$70,$03,$40,$4c,$09,$01,$c0
  db    $f4,$09,$0b,$0f,$f4,$09,$01,$2c,$01,$ad,$07,$00,$db,$d6,$18,$08
  db    $01,$70,$f9,$8f,$c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$ee,$08,$01,$50
  db    $07,$40,$a1,$aa,$dd,$cf,$05,$00,$a1,$22,$db,$cf,$01,$c0,$a1,$6e
  db    $01,$d7,$c0,$09,$01,$c0,$01,$a0,$a1,$76,$23,$40,$d1,$a6,$01,$70
  db    $c0,$09,$d1,$a6,$01,$70,$c0,$09,$e2,$08,$3a,$09,$07,$40,$30,$09
  db    $30,$09,$01,$fc,$d1,$ea,$a1,$7e,$79,$d7,$01,$a0,$db,$0f,$38,$09
  db    $dd,$fc,$01,$c0,$01,$a0,$a1,$76,$25,$40,$d1,$a6,$b1,$7a,$a7,$72
  db    $a1,$d7,$21,$b7,$e2,$08,$07,$40,$38,$09,$db,$fc,$01,$c0,$e1,$cf
  db    $a1,$12,$01,$d7,$e1,$cf,$a1,$12,$79,$d7,$01,$a0,$d9,$0f,$38,$09
  db    $dd,$fc,$01,$c0,$b0,$09,$ed,$cf,$01,$c0,$14,$08,$01,$f0,$73,$a9
  db    $01,$c0,$14,$08,$04,$f0,$73,$ab,$fd,$c1,$3d,$36,$13,$c0,$eb,$0f
  db    $3f,$c0,$e7,$0f,$01,$60,$0f,$40,$d1,$a6,$01,$70,$c0,$09,$bc,$0a
  db    $7f,$ad,$79,$ad,$ef,$0f,$4f,$0e,$01,$76,$c0,$09,$7f,$ad,$71,$ad
  db    $ee,$08,$d6,$0a,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$86,$09
  db    $05,$40,$0d,$c0,$01,$12,$5f,$c0,$c1,$12,$00,$09,$73,$ab,$ee,$09
  db    $7b,$ad,$01,$60,$05,$40,$0c,$0b,$03,$00,$01,$20,$01,$70,$fe,$0a
  db    $99,$0f,$0c,$0b,$ab,$0f,$01,$60,$62,$09,$07,$40,$59,$c0,$bc,$0a
  db    $4c,$09,$0c,$0b,$9b,$0f,$dd,$cf,$10,$09,$73,$a9,$dd,$cf,$14,$09
  db    $73,$a9,$ff,$c3,$0c,$09,$73,$a9,$c4,$0a,$19,$6c,$58,$09,$d1,$a6
  db    $13,$7c,$58,$09,$e8,$08,$4e,$09,$51,$40,$0f,$6c,$58,$09,$d1,$a6
  db    $01,$70,$fd,$c0,$58,$09,$e8,$08,$1d,$40,$01,$20,$10,$09,$73,$ab
  db    $13,$40,$db,$cf,$10,$09,$b8,$09,$0f,$c0,$bc,$0a,$3f,$c0,$bc,$0a
  db    $0f,$c0,$bc,$0a,$23,$00,$10,$09,$73,$ab,$9b,$c0,$74,$09,$17,$40
  db    $01,$60,$bc,$0a,$ff,$c3,$10,$09,$73,$ab,$01,$12,$c4,$09,$df,$cf
  db    $10,$09,$b8,$09,$03,$00,$01,$20,$9f,$0f,$01,$2c,$14,$09,$73,$ab
  db    $10,$09,$73,$ab,$bd,$0d,$0c,$09,$73,$ab,$14,$09,$73,$ab,$01,$12
  db    $c0,$09,$01,$c0,$3f,$c0,$0c,$09,$73,$ab,$14,$09,$73,$ab,$01,$12
  db    $10,$09,$73,$ab,$14,$09,$73,$ab,$e2,$08,$e7,$cf,$01,$20,$ee,$08
  db    $01,$12,$0c,$09,$73,$ab,$e2,$08,$14,$09,$73,$a9,$9f,$c0,$94,$09
  db    $01,$60,$9f,$c4,$c4,$09,$9f,$c4,$d1,$ea,$ed,$7c,$bf,$c0,$ef,$cf
  db    $c4,$09,$9f,$c4,$01,$c0,$9f,$c4,$c0,$09,$01,$e0,$9f,$c4,$c4,$09
  db    $01,$c0,$9f,$c4,$c0,$09,$01,$80,$9f,$c4,$c4,$09,$01,$c0,$01,$60
  db    $c0,$09,$3d,$c0,$31,$36,$eb,$12,$2d,$b7,$01,$60,$c0,$09,$3d,$6c
  db    $31,$36,$e3,$cf,$a1,$12,$01,$d7,$bf,$c1,$31,$36,$bf,$c0,$58,$09
  db    $05,$40,$e1,$cf,$01,$12,$c1,$12,$9f,$c4,$f8,$08,$73,$ab,$f7,$cf
  db    $0d,$40,$24,$09,$73,$a9,$ef,$cf,$73,$ab,$df,$cf,$03,$00,$dd,$2c
  db    $01,$c0,$4a,$0c,$05,$40,$df,$cf,$01,$c0,$08,$0c,$4a,$0c,$05,$40
  db    $df,$cf,$01,$c0,$14,$0c,$dd,$cf,$01,$c0,$f4,$08,$73,$ab,$01,$c0
  db    $f4,$08,$b8,$09,$01,$c0,$7c,$0c,$73,$a9,$e1,$cf,$f3,$0f,$7c,$0c
  db    $c4,$09,$df,$cf,$eb,$0f,$7c,$0c,$df,$cf,$31,$36,$05,$40,$df,$cf
  db    $82,$0c,$01,$c0,$dd,$cf,$04,$09,$73,$a9,$01,$c0,$7c,$0c,$04,$09
  db    $73,$a9,$df,$cf,$88,$0c,$e3,$cf,$08,$09,$73,$a9,$01,$c0,$e3,$6c
  db    $58,$09,$09,$40,$01,$20,$14,$08,$00,$10,$01,$c0,$e1,$6c,$58,$09
  db    $07,$40,$01,$20,$ff,$c1,$01,$c0,$df,$cf,$58,$09,$05,$40,$1f,$c0
  db    $03,$00,$df,$cf,$01,$c0,$04,$09,$73,$ab,$4e,$09,$03,$40,$ae,$0c
  db    $08,$09,$73,$ab,$4e,$09,$0b,$40,$df,$6c,$31,$36,$05,$40,$a6,$0c
  db    $ae,$0c,$01,$60,$08,$09,$73,$ab,$c0,$0c,$e2,$09,$04,$09,$73,$ab
  db    $73,$ab,$e8,$08,$04,$09,$73,$ab,$73,$a9,$08,$09,$73,$ab,$01,$80
  db    $08,$09,$73,$a9,$e5,$6c,$58,$09,$d1,$a6,$0f,$7c,$58,$09,$e8,$08
  db    $08,$09,$73,$ab,$62,$09,$e8,$08,$71,$ad,$17,$c0,$58,$09,$e8,$08
  db    $03,$40,$a6,$0c,$01,$c0,$a6,$0c,$3d,$0f,$14,$08,$14,$08,$48,$0d
  db    $35,$0f,$04,$09,$73,$ab,$4e,$09,$03,$40,$ae,$0c,$11,$6c,$74,$09
  db    $05,$40,$e1,$cf,$03,$00,$df,$cf,$08,$09,$73,$ab,$71,$ad,$74,$09
  db    $05,$40,$a6,$0c,$ae,$0c,$19,$6c,$74,$09,$07,$40,$19,$c0,$e2,$08
  db    $05,$00,$17,$c0,$e2,$08,$08,$09,$73,$ab,$c0,$0c,$01,$6a,$b2,$09
  db    $01,$80,$31,$36,$b0,$09,$17,$7c,$e2,$09,$e8,$08,$04,$09,$73,$ab
  db    $73,$ab,$e8,$08,$04,$09,$73,$ab,$73,$a9,$f9,$0e,$01,$a0,$b2,$09
  db    $01,$70,$c0,$0c,$b2,$09,$ee,$08,$b2,$09,$6c,$09,$05,$40,$01,$20
  db    $03,$00,$e2,$08,$01,$60,$62,$09,$05,$40,$19,$c0,$03,$00,$17,$c0
  db    $01,$12,$54,$0d,$01,$c0,$01,$a6,$17,$c0,$58,$09,$13,$40,$01,$26
  db    $09,$40,$01,$67,$ae,$0d,$df,$cf,$05,$00,$01,$72,$e1,$cf,$01,$c0
  db    $61,$72,$07,$40,$e8,$0c,$dd,$cf,$03,$00,$df,$2c,$01,$c0,$30,$09
  db    $df,$6c,$58,$09,$03,$40,$dd,$2c,$01,$c0,$01,$80,$14,$08,$00,$10
  db    $ee,$09,$e3,$cf,$d8,$0d,$3a,$09,$05,$40,$00,$0e,$01,$c0,$ff,$c1
  db    $ee,$09,$e1,$cf,$d8,$0d,$3a,$09,$05,$40,$00,$0e,$01,$c0,$1f,$c0
  db    $ee,$09,$df,$cf,$d8,$0d,$3a,$09,$05,$40,$00,$0e,$01,$c0,$17,$6c
  db    $58,$09,$05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$e8,$0c,$03,$00
  db    $01,$20,$dd,$cf,$01,$c0,$b1,$6a,$01,$72,$0c,$0e,$71,$ad,$e1,$cf
  db    $a1,$12,$01,$d7,$e1,$cf,$58,$09,$ed,$4f,$01,$2c,$14,$08,$fe,$0f
  db    $3f,$36,$d1,$a6,$b1,$7a,$01,$72,$14,$08,$00,$f0,$31,$36,$a1,$12
  db    $a1,$d7,$2d,$97,$a6,$0c,$7c,$0c,$d1,$a6,$01,$70,$e2,$08,$e1,$cf
  db    $e2,$08,$d9,$0f,$a6,$0c,$71,$ad,$7c,$0c,$e1,$cf,$01,$12,$e2,$08
  db    $14,$08,$fe,$0f,$31,$36,$e8,$08,$df,$cf,$e8,$08,$d9,$0d,$a6,$0c
  db    $7c,$0c,$14,$08,$01,$40,$cf,$0d,$cb,$0f,$a6,$0c,$7c,$0c,$df,$cf
  db    $88,$0c,$71,$ad,$bf,$0f,$a6,$0c,$b1,$0d,$a6,$0c,$7c,$0c,$df,$cf
  db    $88,$0c,$7c,$0c,$7d,$ad,$14,$08,$00,$40,$b9,$0f,$ba,$0e,$14,$08
  db    $00,$80,$b1,$0f,$dd,$cf,$ad,$0f,$a6,$0c,$7c,$0c,$14,$08,$01,$40
  db    $88,$0c,$7d,$ad,$dd,$cf,$96,$0e,$8b,$0f,$14,$08,$d4,$08,$e1,$cf
  db    $01,$12,$58,$0e,$a6,$0c,$73,$0d,$14,$08,$38,$0a,$48,$0d,$14,$08
  db    $00,$40,$81,$0f,$df,$ac,$14,$09,$b8,$09,$7c,$0c,$dd,$cf,$90,$0c
  db    $ae,$0b,$0b,$40,$b8,$0b,$a1,$76,$58,$09,$4e,$09,$03,$00,$dd,$cf
  db    $0d,$40,$b8,$0b,$90,$0c,$df,$cf,$14,$09,$b8,$09,$e3,$0f,$df,$cf
  db    $14,$09,$b8,$09,$7c,$0c,$d1,$a6,$01,$70,$e2,$08,$01,$80,$71,$ad
  db    $c4,$09,$98,$0c,$c1,$72,$14,$08,$ea,$0a,$48,$0d,$43,$c0,$16,$0f
  db    $01,$c0,$ae,$0b,$0b,$40,$b8,$0b,$51,$c0,$58,$09,$4e,$09,$03,$00
  db    $dd,$cf,$09,$40,$df,$cf,$14,$09,$b8,$09,$e7,$0f,$df,$cf,$14,$09
  db    $b8,$09,$01,$c0,$14,$08,$64,$0f,$18,$08,$01,$c0,$10,$09,$73,$ab
  db    $14,$09,$73,$a9,$01,$c0,$14,$08,$8e,$0f,$18,$08,$01,$c0,$17,$c0
  db    $45,$0d,$f8,$08,$73,$ab,$20,$0c,$9d,$0d,$4c,$0d,$01,$c0,$a6,$0c
  db    $d2,$0a,$9f,$c4,$50,$0a,$d6,$0a,$ea,$0a,$02,$20,$3f,$00,$ce,$0a
  db    $10,$09,$73,$ab,$14,$09,$73,$a9,$fc,$08,$73,$ab,$17,$40,$1c,$09
  db    $73,$ab,$f4,$08,$73,$a9,$20,$09,$73,$ab,$f8,$08,$73,$a9,$dd,$cf
  db    $fc,$08,$73,$a9,$01,$c0,$9f,$c4,$c0,$09,$e3,$cf,$01,$12,$f8,$08
  db    $73,$ab,$71,$ad,$e2,$08,$01,$60,$f8,$08,$73,$a9,$9f,$c4,$c0,$09
  db    $d1,$a6,$01,$70,$c4,$09,$7b,$ad,$71,$6d,$9f,$c4,$c0,$09,$eb,$12
  db    $2f,$97,$9f,$c4,$d1,$ea,$01,$70,$9f,$c4,$c0,$09,$ed,$cf,$01,$c0
  db    $a6,$0c,$c6,$0b,$01,$20,$98,$0c,$7c,$0c,$bb,$0f,$b1,$7a,$c1,$72
  db    $a6,$0c,$7c,$0c,$1c,$09,$73,$a9,$f8,$08,$73,$ab,$20,$09,$73,$a9
  db    $22,$10,$df,$cf,$fc,$08,$73,$a9,$01,$c0,$d5,$0f,$17,$c0,$e8,$0c
  db    $dd,$cf,$fc,$08,$73,$a9,$01,$c0,$22,$10,$14,$08,$16,$08,$e7,$0c
  db    $c6,$0b,$01,$20,$64,$0c,$4e,$09,$05,$40,$b0,$0f,$dd,$cf,$01,$c0
  db    $62,$10,$4c,$0d,$01,$c0,$1f,$c0,$00,$09,$73,$a9,$01,$c0,$13,$c0
  db    $00,$09,$73,$a9,$01,$c0,$27,$09,$3f,$c0,$01,$c0,$01,$60,$bf,$c0
  db    $86,$09,$05,$40,$3f,$c0,$e2,$08,$5f,$c0,$e2,$08,$01,$60,$62,$09
  db    $05,$40,$db,$2c,$01,$c0,$11,$6c,$86,$09,$0f,$40,$21,$6c,$74,$09
  db    $05,$40,$db,$2c,$01,$c0,$0d,$c0,$e2,$08,$01,$60,$00,$09,$73,$ab
  db    $74,$09,$03,$40,$01,$c0,$db,$2c,$01,$c0,$dd,$cf,$18,$09,$73,$a9
  db    $a1,$6e,$01,$d7,$c0,$09,$d1,$a6,$01,$70,$c0,$09,$59,$c0,$58,$09
  db    $d1,$a6,$df,$7c,$86,$09,$31,$36,$0d,$40,$df,$cf,$18,$09,$73,$a9
  db    $01,$80,$7f,$ad,$71,$ad,$01,$60,$4e,$09,$09,$40,$38,$09,$dd,$cf
  db    $dd,$cf,$01,$c0,$dd,$cf,$d1,$aa,$a1,$77,$ab,$d7,$7b,$d7,$01,$d7
  db    $01,$60,$2b,$40,$01,$a6,$c0,$09,$8e,$10,$01,$60,$62,$09,$0b,$40
  db    $21,$22,$01,$72,$dd,$cf,$dd,$cf,$01,$c0,$d1,$aa,$a1,$77,$01,$d7
  db    $00,$09,$73,$ab,$e2,$09,$a1,$12,$e1,$d7,$01,$78,$d3,$0f,$01,$22
  db    $18,$09,$73,$ab,$03,$40,$4c,$09,$db,$cf,$01,$c0,$9f,$c4,$cc,$10
  db    $0d,$40,$fc,$08,$73,$ab,$03,$40,$4c,$0d,$db,$cf,$07,$00,$01,$20
  db    $b0,$0f,$dd,$cf,$01,$c0,$c6,$0b,$c0,$09,$37,$40,$fc,$08,$73,$ab
  db    $1f,$40,$08,$0c,$4a,$0c,$05,$40,$18,$08,$13,$00,$14,$0c,$4a,$0c
  db    $05,$40,$48,$0d,$09,$00,$4e,$11,$4e,$09,$03,$40,$01,$c0,$11,$00
  db    $4a,$0c,$05,$40,$18,$08,$09,$00,$4e,$11,$4e,$09,$03,$40,$01,$c0
  db    $c5,$0f,$01,$c0,$28,$09,$73,$ab,$0c,$09,$73,$ab,$d1,$a6,$91,$7a
  db    $01,$72,$10,$09,$73,$ab,$d1,$a6,$e1,$7c,$a1,$12,$21,$97,$14,$09
  db    $73,$ab,$d1,$a6,$e5,$7c,$a1,$12,$21,$97,$0b,$c0,$01,$12,$28,$09
  db    $73,$a9,$01,$c0,$28,$09,$73,$ab,$0b,$c0,$e2,$08,$01,$60,$28,$09
  db    $73,$a9,$b1,$6a,$01,$72,$0c,$09,$73,$a9,$e1,$6c,$a1,$12,$21,$b7
  db    $10,$09,$73,$a9,$e5,$cf,$a1,$12,$21,$b7,$14,$09,$73,$a9,$01,$c0
  db    $a6,$11,$10,$09,$73,$a9,$0c,$09,$73,$a9,$dd,$cf,$14,$09,$73,$a9
  db    $68,$11,$c1,$0f,$01,$70,$fc,$08,$73,$ab,$05,$40,$58,$0e,$03,$00
  db    $18,$08,$01,$c0,$01,$70,$50,$0a,$d7,$0f,$a6,$0c,$7c,$0c,$1c,$09
  db    $73,$a9,$f8,$08,$73,$ab,$20,$09,$73,$a9,$c6,$0b,$01,$20,$7c,$0c
  db    $e8,$0f,$08,$0c,$7c,$0c,$e8,$0f,$14,$08,$16,$12,$48,$0d,$df,$cf
  db    $fc,$08,$73,$a9,$01,$c0,$a6,$0c,$c6,$0b,$01,$20,$7c,$0c,$e8,$0f
  db    $08,$0c,$7c,$0c,$e8,$0f,$14,$08,$26,$12,$48,$0d,$75,$c0,$16,$0f
  db    $01,$c0,$dd,$cf,$71,$0a,$df,$cf,$6d,$0a,$e1,$cf,$69,$0a,$e3,$cf
  db    $65,$0a,$e5,$cf,$61,$0a,$09,$c0,$5d,$0a,$0b,$c0,$59,$0a,$0d,$c0
  db    $55,$0a,$0f,$c0,$51,$0a,$11,$c0,$4d,$0a,$13,$c0,$49,$0a,$15,$c0
  db    $45,$0a,$17,$c0,$41,$0a,$19,$c0,$3d,$0a,$1b,$c0,$39,$0a,$1d,$c0
  db    $35,$0a,$dd,$cf,$54,$0d,$01,$c0,$df,$cf,$54,$0d,$01,$c0,$e1,$cf
  db    $54,$0d,$01,$c0,$e3,$cf,$54,$0d,$01,$c0,$e5,$cf,$54,$0d,$01,$c0
  db    $09,$c0,$54,$0d,$01,$c0,$0b,$c0,$54,$0d,$01,$c0,$0d,$c0,$54,$0d
  db    $01,$c0,$0f,$c0,$54,$0d,$01,$c0,$11,$c0,$54,$0d,$01,$c0,$13,$c0
  db    $54,$0d,$01,$c0,$15,$c0,$54,$0d,$01,$c0,$17,$c0,$54,$0d,$01,$c0
  db    $19,$c0,$54,$0d,$01,$c0,$1b,$c0,$54,$0d,$01,$c0,$1d,$c0,$54,$0d
  db    $01,$c0,$3a,$09,$0b,$40,$01,$80,$7b,$ad,$14,$13,$01,$70,$88,$0c
  db    $01,$c0,$c6,$0b,$01,$20,$98,$0c,$01,$68,$b0,$09,$7c,$0c,$01,$12
  db    $e8,$0f,$01,$68,$3f,$c0,$e2,$09,$f8,$08,$73,$ab,$01,$60,$c0,$09
  db    $d1,$aa,$a1,$77,$01,$d7,$e8,$08,$71,$ad,$c4,$09,$14,$13,$01,$c0
  db    $b1,$7a,$c1,$72,$b1,$7a,$ad,$72,$e1,$7c,$a1,$12,$2d,$97,$e5,$7c
  db    $c1,$12,$01,$c0,$73,$a9,$01,$c0,$14,$08,$52,$13,$df,$cf,$24,$13
  db    $15,$09,$14,$08,$16,$08,$df,$cf,$24,$13,$dd,$cf,$09,$09,$14,$08
  db    $56,$13,$df,$cf,$24,$13,$14,$08,$64,$13,$fb,$08,$14,$08,$5a,$13
  db    $14,$08,$52,$13,$e1,$cf,$24,$13,$ed,$08,$14,$08,$5a,$13,$14,$08
  db    $56,$13,$e1,$cf,$24,$13,$df,$08,$14,$08,$60,$13,$14,$08,$5a,$13
  db    $14,$08,$52,$13,$e3,$cf,$24,$13,$cd,$08,$14,$08,$60,$13,$14,$08
  db    $5a,$13,$14,$08,$56,$13,$e3,$cf,$24,$13,$bb,$08,$c6,$0b,$01,$20
  db    $64,$0c,$4e,$09,$09,$40,$01,$20,$b0,$0f,$dd,$cf,$01,$c0,$24,$09
  db    $73,$ab,$c0,$09,$bf,$c1,$31,$36,$3f,$c0,$ee,$09,$30,$09,$d1,$aa
  db    $a1,$77,$6b,$d7,$74,$09,$09,$40,$21,$27,$b0,$0f,$dd,$cf,$01,$c0
  db    $01,$70,$b0,$09,$e2,$08,$01,$c0,$df,$cf,$ce,$13,$3a,$09,$03,$40
  db    $18,$08,$01,$c0,$e1,$cf,$ce,$13,$3a,$09,$03,$40,$18,$08,$01,$c0
  db    $df,$cf,$ce,$13,$3a,$09,$03,$40,$48,$0d,$01,$c0,$e1,$cf,$ce,$13
  db    $3a,$09,$03,$40,$48,$0d,$01,$c0,$62,$10,$e1,$cf,$a1,$12,$2d,$97
  db    $62,$10,$e1,$cf,$01,$12,$4c,$0d,$14,$08,$66,$13,$f9,$08,$14,$08
  db    $0a,$f0,$73,$ab,$fd,$c1,$3d,$36,$14,$08,$08,$f0,$73,$a9,$14,$08
  db    $08,$f0,$73,$ab,$fd,$c1,$31,$36,$4e,$09,$01,$c0,$dd,$cf,$2c,$09
  db    $73,$a9,$50,$14,$3a,$09,$35,$40,$13,$6c,$58,$09,$05,$40,$db,$2c
  db    $01,$c0,$19,$6c,$58,$09,$05,$40,$01,$20,$1f,$00,$2c,$09,$73,$ab
  db    $9b,$c0,$74,$09,$13,$40,$5f,$c5,$2c,$09,$73,$ab,$01,$12,$c4,$09
  db    $df,$cf,$2c,$09,$b8,$09,$03,$00,$01,$20,$c7,$0f,$2c,$09,$73,$ab
  db    $4e,$09,$4e,$09,$01,$c0,$5a,$14,$4e,$09,$0f,$40,$ea,$0a,$07,$6e
  db    $6f,$20,$66,$69,$6c,$65,$ce,$0a,$01,$c0,$6e,$14,$0b,$40,$5f,$c5
  db    $2c,$09,$73,$ab,$02,$12,$f3,$0f,$01,$c0,$c6,$0b,$b8,$14,$01,$c0
  db    $f8,$08,$73,$ab,$01,$60,$c0,$09,$15,$40,$01,$66,$c0,$09,$3d,$c0
  db    $3b,$36,$eb,$d7,$01,$d7,$d6,$0a,$d2,$0a,$2c,$0c,$e7,$0f,$01,$20
  db    $ce,$0a,$01,$c0,$38,$0b,$ce,$0a,$68,$11,$fc,$08,$73,$ab,$4e,$09
  db    $07,$40,$ea,$0a,$03,$20,$6f,$6b,$ce,$0a,$e9,$0f,$01,$c0,$f4,$08
  db    $73,$ab,$e1,$cf,$01,$12,$f8,$08,$73,$ab,$f4,$08,$73,$ab,$73,$ab
  db    $ed,$cf,$ea,$0a,$1f,$4e,$49,$42,$46,$4f,$52,$54,$48,$20,$6f,$6e
  db    $20,$4e,$56,$4d,$20,$28,$31,$36,$20,$6e,$69,$62,$62,$6c,$65,$20
  db    $6f,$70,$73,$29,$ce,$0a,$ad,$0f,$d6,$07,$04,$43,$4f,$4c,$44,$20
  db    $15,$04,$51,$55,$49,$54,$06,$15,$05,$57,$4f,$52,$44,$53,$e2,$14
  db    $04,$4c,$4f,$41,$44,$dc,$14,$07,$49,$4e,$43,$4c,$55,$44,$45,$b8
  db    $14,$05,$46,$4c,$49,$4e,$45,$6e,$14,$05,$46,$4f,$50,$45,$4e,$5a
  db    $14,$04,$46,$4b,$45,$59,$50,$14,$03,$49,$53,$60,$42,$14,$02,$49
  db    $53,$3a,$14,$03,$41,$54,$60,$2e,$14,$03,$54,$4f,$60,$22,$14,$02
  db    $41,$54,$16,$14,$02,$54,$4f,$0a,$14,$02,$4d,$54,$ce,$13,$05,$56
  db    $51,$55,$41,$4e,$bc,$13,$04,$51,$55,$41,$4e,$aa,$13,$06,$56,$45
  db    $43,$54,$4f,$52,$9c,$13,$05,$56,$41,$4c,$55,$45,$8e,$13,$05,$44
  db    $45,$46,$45,$52,$80,$13,$08,$56,$41,$52,$49,$41,$42,$4c,$45,$74
  db    $13,$08,$43,$4f,$4e,$53,$54,$41,$4e,$54,$6a,$13,$05,$53,$54,$4f
  db    $52,$45,$66,$13,$04,$4e,$4f,$4f,$50,$64,$13,$05,$41,$54,$41,$44
  db    $52,$60,$13,$05,$54,$4f,$53,$45,$54,$5a,$13,$06,$54,$4f,$47,$45
  db    $54,$58,$56,$13,$05,$54,$4f,$47,$45,$54,$52,$13,$04,$4d,$54,$48
  db    $44,$24,$13,$04,$2c,$41,$4c,$4c,$14,$13,$04,$51,$2d,$2f,$60,$0e
  db    $13,$05,$51,$21,$52,$2d,$60,$08,$13,$04,$51,$2b,$2a,$60,$02,$13
  db    $06,$51,$43,$40,$52,$2b,$60,$fc,$12,$06,$51,$43,$21,$52,$2b,$60
  db    $f6,$12,$03,$51,$4b,$60,$f0,$12,$06,$51,$43,$21,$52,$2d,$60,$ea
  db    $12,$06,$51,$46,$49,$4e,$44,$60,$e4,$12,$04,$51,$55,$3c,$60,$de
  db    $12,$04,$51,$45,$58,$60,$d8,$12,$04,$51,$41,$21,$60,$d2,$12,$04
  db    $51,$41,$40,$60,$cc,$12,$07,$51,$43,$4d,$4f,$56,$45,$60,$c6,$12
  db    $08,$51,$43,$4d,$4f,$56,$45,$55,$60,$c0,$12,$05,$51,$43,$4d,$50
  db    $60,$ba,$12,$06,$51,$50,$41,$52,$53,$60,$b4,$12,$07,$51,$52,$44
  db    $52,$4f,$50,$60,$b0,$12,$04,$51,$31,$50,$60,$ac,$12,$04,$51,$58
  db    $52,$60,$a8,$12,$05,$51,$52,$45,$54,$60,$a4,$12,$06,$51,$52,$4c
  db    $44,$50,$60,$a0,$12,$05,$51,$50,$53,$48,$60,$9c,$12,$06,$51,$52
  db    $53,$54,$50,$60,$98,$12,$05,$51,$49,$46,$4d,$60,$94,$12,$05,$51
  db    $50,$4f,$50,$60,$90,$12,$05,$51,$44,$55,$50,$60,$8c,$12,$05,$51
  db    $58,$4f,$52,$60,$88,$12,$04,$51,$49,$46,$60,$84,$12,$05,$51,$4e
  db    $4e,$44,$60,$80,$12,$06,$51,$44,$52,$4f,$50,$60,$7c,$12,$05,$51
  db    $50,$32,$44,$60,$78,$12,$05,$51,$4a,$4d,$50,$60,$74,$12,$02,$4d
  db    $3a,$58,$12,$02,$4e,$3a,$2c,$12,$05,$44,$4f,$54,$58,$54,$26,$12
  db    $05,$44,$4f,$4e,$49,$42,$16,$12,$04,$45,$56,$41,$4c,$02,$12,$05
  db    $49,$52,$45,$53,$54,$d6,$11,$05,$49,$53,$41,$56,$45,$a6,$11,$09
  db    $49,$4e,$54,$45,$52,$50,$52,$45,$54,$68,$11,$04,$3f,$4e,$55,$4d
  db    $4e,$11,$06,$4e,$55,$4d,$42,$45,$52,$cc,$10,$05,$44,$49,$47,$49
  db    $54,$8e,$10,$02,$42,$4c,$8a,$10,$05,$43,$45,$4c,$4c,$53,$88,$10
  db    $07,$44,$45,$43,$49,$4d,$41,$4c,$80,$10,$03,$48,$45,$58,$78,$10
  db    $04,$5b,$27,$5d,$60,$72,$10,$01,$27,$62,$10,$06,$43,$52,$45,$41
  db    $54,$45,$5a,$10,$02,$3b,$60,$4e,$10,$02,$3a,$60,$4c,$10,$01,$3a
  db    $32,$10,$05,$44,$4f,$43,$4f,$4e,$2e,$10,$06,$48,$45,$41,$44,$45
  db    $52,$22,$10,$08,$28,$48,$45,$41,$44,$45,$52,$29,$e8,$0f,$03,$45
  db    $52,$52,$b0,$0f,$08,$4c,$49,$54,$45,$52,$41,$4c,$60,$ac,$0f,$08
  db    $52,$45,$43,$55,$52,$53,$45,$60,$a4,$0f,$05,$45,$58,$49,$54,$60
  db    $a0,$0f,$02,$5c,$60,$98,$0f,$01,$5c,$8e,$0f,$02,$28,$60,$86,$0f
  db    $01,$28,$64,$0f,$03,$2e,$22,$60,$58,$0f,$04,$2c,$53,$54,$52,$16
  db    $0f,$05,$4c,$4f,$4f,$50,$60,$0a,$0f,$03,$44,$4f,$60,$fc,$0e,$07
  db    $52,$45,$50,$45,$41,$54,$60,$f6,$0e,$06,$57,$48,$49,$4c,$45,$60
  db    $ea,$0e,$06,$41,$47,$41,$49,$4e,$60,$e6,$0e,$06,$4e,$45,$58,$54
  db    $2d,$60,$de,$0e,$06,$55,$4e,$54,$49,$4c,$60,$d8,$0e,$05,$46,$4f
  db    $52,$2d,$60,$cc,$0e,$06,$42,$45,$47,$49,$4e,$60,$c8,$0e,$05,$45
  db    $4c,$53,$45,$60,$bc,$0e,$05,$54,$48,$45,$4e,$60,$ba,$0e,$03,$49
  db    $46,$60,$b0,$0e,$03,$3c,$42,$52,$96,$0e,$08,$3e,$52,$45,$53,$4f
  db    $4c,$56,$45,$86,$0e,$05,$50,$41,$54,$43,$48,$6e,$0e,$07,$49,$4e
  db    $4c,$49,$4e,$45,$2c,$58,$0e,$08,$43,$45,$4c,$4c,$2d,$4f,$50,$53
  db    $0c,$0e,$03,$46,$49,$4e,$00,$0e,$05,$4e,$49,$42,$4f,$50,$d8,$0d
  db    $05,$45,$53,$43,$4f,$50,$ae,$0d,$04,$45,$53,$43,$2c,$54,$0d,$04
  db    $4c,$49,$54,$2c,$4c,$0d,$05,$43,$41,$4c,$4c,$2c,$48,$0d,$03,$4f
  db    $50,$2c,$e8,$0c,$02,$57,$54,$c0,$0c,$04,$4f,$50,$45,$4e,$ae,$0c
  db    $05,$43,$4c,$4f,$53,$45,$a6,$0c,$05,$41,$4c,$49,$47,$4e,$98,$0c
  db    $02,$43,$2c,$90,$0c,$01,$2c,$88,$0c,$05,$41,$4c,$4c,$4f,$54,$82
  db    $0c,$04,$48,$45,$52,$45,$7c,$0c,$08,$46,$49,$4e,$44,$2d,$41,$4e
  db    $59,$64,$0c,$04,$46,$49,$4e,$44,$4a,$0c,$05,$4e,$45,$58,$54,$45
  db    $2c,$0c,$03,$3e,$58,$54,$20,$0c,$05,$2d,$54,$49,$43,$4b,$14,$0c
  db    $05,$2b,$54,$49,$43,$4b,$08,$0c,$04,$57,$4f,$52,$44,$c6,$0b,$02
  db    $43,$48,$b8,$0b,$04,$4d,$4f,$52,$45,$ae,$0b,$06,$41,$43,$43,$45
  db    $50,$54,$38,$0b,$01,$2e,$28,$0b,$02,$55,$2e,$24,$0b,$04,$55,$44
  db    $4f,$54,$0c,$0b,$07,$44,$49,$47,$49,$54,$3e,$43,$fe,$0a,$04,$28
  db    $2e,$22,$29,$ea,$0a,$04,$54,$59,$50,$45,$d6,$0a,$05,$53,$50,$41
  db    $43,$45,$d2,$0a,$02,$43,$52,$ce,$0a,$03,$4b,$45,$59,$c4,$0a,$04
  db    $45,$4d,$49,$54,$bc,$0a,$05,$4d,$4f,$56,$45,$57,$b6,$0a,$04,$43
  db    $4d,$50,$57,$86,$0a,$03,$43,$4d,$50,$58,$0a,$05,$43,$4f,$55,$4e
  db    $54,$50,$0a,$06,$28,$4c,$4f,$4f,$50,$29,$38,$0a,$06,$54,$49,$4d
  db    $45,$53,$7c,$2c,$0a,$05,$54,$49,$4d,$45,$53,$2a,$0a,$03,$4d,$4f
  db    $44,$26,$0a,$01,$2f,$22,$0a,$04,$2f,$4d,$4f,$44,$f4,$09,$05,$55
  db    $2f,$4d,$4f,$44,$ee,$09,$06,$55,$4d,$2f,$4d,$4f,$44,$e6,$09,$01
  db    $2a,$e2,$09,$03,$55,$4d,$2a,$d8,$09,$02,$43,$21,$c4,$09,$02,$43
  db    $40,$c0,$09,$02,$2b,$21,$b8,$09,$03,$55,$32,$2f,$b2,$09,$02,$32
  db    $2a,$b0,$09,$03,$4d,$41,$58,$a2,$09,$03,$4d,$49,$4e,$94,$09,$03
  db    $41,$42,$53,$8a,$09,$01,$3e,$86,$09,$01,$3c,$74,$09,$02,$55,$3c
  db    $6c,$09,$02,$30,$3c,$62,$09,$02,$3c,$3e,$5c,$09,$01,$3d,$58,$09
  db    $02,$30,$3d,$4e,$09,$06,$4e,$45,$47,$41,$54,$45,$4c,$09,$04,$2d
  db    $52,$4f,$54,$42,$09,$04,$3f,$44,$55,$50,$3a,$09,$05,$32,$44,$52
  db    $4f,$50,$38,$09,$04,$54,$55,$43,$4b,$34,$09,$03,$4e,$49,$50,$30
  db    $09,$03,$23,$4c,$42,$2c,$09,$03,$49,$53,$50,$28,$09,$02,$46,$45
  db    $24,$09,$07,$53,$41,$56,$45,$4c,$41,$54,$20,$09,$06,$53,$41,$56
  db    $45,$44,$50,$1c,$09,$04,$4e,$45,$47,$46,$18,$09,$03,$3e,$49,$4e
  db    $14,$09,$04,$23,$53,$52,$43,$10,$09,$03,$53,$52,$43,$0c,$09,$04
  db    $53,$4c,$4f,$54,$08,$09,$05,$43,$45,$4c,$4c,$50,$04,$09,$04,$42
  db    $41,$53,$45,$00,$09,$05,$53,$54,$41,$54,$45,$fc,$08,$06,$4c,$41
  db    $54,$45,$53,$54,$f8,$08,$02,$44,$50,$f4,$08,$04,$32,$44,$55,$50
  db    $ee,$08,$02,$4f,$52,$e8,$08,$01,$2d,$e2,$08,$01,$49,$de,$08,$01
  db    $4a,$da,$08,$05,$28,$44,$4f,$29,$60,$d4,$08,$04,$28,$44,$4f,$29
  db    $d4,$08,$03,$58,$52,$60,$d0,$08,$02,$58,$52,$d0,$08,$04,$21,$52
  db    $2b,$60,$cc,$08,$03,$21,$52,$2b,$cc,$08,$04,$40,$52,$2b,$60,$c8
  db    $08,$03,$40,$52,$2b,$c8,$08,$03,$2d,$2f,$60,$c2,$08,$02,$2d,$2f
  db    $c2,$08,$03,$2b,$2a,$60,$bc,$08,$02,$2b,$2a,$bc,$08,$03,$45,$58
  db    $60,$b6,$08,$02,$45,$58,$b6,$08,$07,$28,$50,$41,$52,$53,$29,$60
  db    $b0,$08,$06,$28,$50,$41,$52,$53,$29,$b0,$08,$07,$28,$46,$49,$4e
  db    $44,$29,$60,$aa,$08,$06,$28,$46,$49,$4e,$44,$29,$aa,$08,$07,$43
  db    $4d,$4f,$56,$45,$3e,$60,$a4,$08,$06,$43,$4d,$4f,$56,$45,$3e,$a4
  db    $08,$06,$43,$4d,$4f,$56,$45,$60,$9e,$08,$05,$43,$4d,$4f,$56,$45
  db    $9e,$08,$05,$43,$40,$52,$2b,$60,$98,$08,$04,$43,$40,$52,$2b,$98
  db    $08,$04,$58,$4f,$52,$60,$94,$08,$03,$58,$4f,$52,$94,$08,$03,$41
  db    $40,$60,$8e,$08,$02,$41,$40,$8e,$08,$03,$41,$21,$60,$88,$08,$02
  db    $41,$21,$88,$08,$02,$21,$60,$82,$08,$01,$21,$82,$08,$02,$40,$60
  db    $7c,$08,$01,$40,$7c,$08,$07,$52,$32,$53,$4b,$49,$50,$60,$76,$08
  db    $06,$52,$32,$53,$4b,$49,$50,$76,$08,$06,$52,$53,$4b,$49,$50,$60
  db    $72,$08,$05,$52,$53,$4b,$49,$50,$72,$08,$07,$52,$32,$44,$52,$4f
  db    $50,$60,$6e,$08,$06,$52,$32,$44,$52,$4f,$50,$6e,$08,$06,$52,$44
  db    $52,$4f,$50,$60,$6a,$08,$05,$52,$44,$52,$4f,$50,$6a,$08,$02,$4b
  db    $60,$64,$08,$01,$4b,$64,$08,$04,$4e,$45,$47,$60,$5e,$08,$03,$4e
  db    $45,$47,$5e,$08,$03,$31,$2b,$60,$5a,$08,$02,$31,$2b,$5a,$08,$03
  db    $31,$2d,$60,$54,$08,$02,$31,$2d,$54,$08,$02,$2b,$60,$50,$08,$01
  db    $2b,$50,$08,$04,$2b,$32,$2f,$60,$4c,$08,$03,$2b,$32,$2f,$4c,$08
  db    $04,$41,$4e,$44,$60,$48,$08,$03,$41,$4e,$44,$48,$08,$07,$49,$4e
  db    $56,$45,$52,$54,$60,$44,$08,$06,$49,$4e,$56,$45,$52,$54,$44,$08
  db    $05,$4e,$41,$4e,$44,$60,$40,$08,$04,$4e,$41,$4e,$44,$40,$08,$03
  db    $52,$40,$60,$3c,$08,$02,$52,$40,$3c,$08,$03,$52,$3e,$60,$38,$08
  db    $02,$52,$3e,$38,$08,$03,$3e,$52,$60,$34,$08,$02,$3e,$52,$34,$08
  db    $04,$52,$4f,$54,$60,$2c,$08,$03,$52,$4f,$54,$2c,$08,$05,$4f,$56
  db    $45,$52,$60,$26,$08,$04,$4f,$56,$45,$52,$26,$08,$05,$53,$57,$41
  db    $50,$60,$22,$08,$04,$53,$57,$41,$50,$22,$08,$05,$44,$52,$4f,$50
  db    $60,$1e,$08,$04,$44,$52,$4f,$50,$1e,$08,$04,$44,$55,$50,$60,$1a
  db    $08,$03,$44,$55,$50,$1a,$08,$07,$45,$58,$45,$43,$55,$54,$45,$18
  db    $08,$05,$44,$4f,$56,$41,$52,$16,$08,$03,$4c,$49,$54,$14,$08,$00
