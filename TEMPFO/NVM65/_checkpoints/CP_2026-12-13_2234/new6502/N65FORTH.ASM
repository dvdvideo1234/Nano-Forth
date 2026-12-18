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
        dw    n_jmp              ;  0   QJMP   (>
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

n_bios:           ; нибъл 0:  -> JMP към 6502 кода  (PC_HI:PCY)
  pla
  pla
  lda   pc_hi
  sta   tmp
  jmp   (pc_y)     ; машинният код се връща с JMP do_ret (край на думата) / JMP next / JSR to4th

  align
tobios:
  dw  $6655
  pla
  sta   ja
  pla
  sta   jah
  pla
  tay
  pla
  ;jsr sdfgsdfg
  db    $20
ja  db 0  
jah db 0  
  pha
  tya
  pha
  JMP   n_ret

n_if:
  ldx   nibi
  beq   n_bios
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
; Forth image  $0850-$1ECD (5758 bytes): code $0850-$15D1, glued dictionary $15D2-$1ECD
; COLD moves the dictionary to $7706-$7FFF (grows DOWN from $8000); free memory starts at $15D2
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $7a,$15,$01,$bc,$01,$ac,$f2,$12,$7d,$ad,$f2,$12,$d1,$a6,$01,$7c
  db    $f2,$12,$d1,$aa,$7d,$7d,$f2,$12,$a1,$ad,$7d,$d7,$f2,$12,$ad,$76
  db    $f2,$12,$c1,$63,$f2,$12,$3d,$36,$f2,$12,$c1,$12,$f2,$12,$01,$80
  db    $01,$c0,$f2,$12,$01,$80,$c1,$63,$f2,$12,$c1,$f2,$f2,$12,$c1,$b2
  db    $f2,$12,$33,$bb,$01,$c0,$f2,$12,$73,$ab,$01,$c0,$f2,$12,$73,$a9
  db    $01,$c0,$f2,$12,$7b,$ad,$01,$ac,$c1,$bf,$ad,$bf,$91,$b2,$01,$fc
  db    $71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf,$01,$c0,$b8,$08,$01,$c0
  db    $01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a
  db    $c1,$d7,$ac,$08,$a8,$08,$d2,$15,$ac,$08,$a8,$08,$06,$77,$ac,$08
  db    $a8,$08,$00,$00,$ac,$08,$a8,$08,$00,$00,$ac,$08,$a8,$08,$00,$00
  db    $ac,$08,$a8,$08,$00,$00,$ac,$08,$a8,$08,$00,$00,$ac,$08,$a8,$08
  db    $00,$00,$ac,$08,$a8,$08,$00,$00,$ac,$08,$a8,$08,$00,$00,$b0,$08
  db    $aa,$08,$00,$00,$ac,$08,$a8,$08,$00,$00,$ac,$08,$a8,$08,$00,$00
  db    $73,$ad,$01,$c0,$7b,$ad,$7d,$6d,$c1,$22,$01,$60,$03,$40,$01,$60
  db    $01,$c0,$ed,$63,$05,$40,$51,$66,$03,$00,$59,$66,$01,$c0,$01,$50
  db    $f3,$0f,$01,$50,$34,$09,$ed,$0f,$52,$08,$00,$80,$31,$36,$34,$09
  db    $e3,$0f,$01,$6c,$01,$2c,$01,$3c,$01,$5c,$01,$1c,$01,$ec,$f5,$cf
  db    $01,$c0,$ed,$cf,$01,$c0,$eb,$cf,$01,$c0,$52,$08,$00,$80,$d1,$5a
  db    $01,$70,$52,$08,$00,$80,$d1,$5a,$f5,$7c,$01,$c0,$71,$ad,$eb,$0f
  db    $01,$60,$48,$09,$03,$40,$32,$09,$01,$c0,$cc,$08,$6a,$09,$05,$40
  db    $01,$20,$03,$00,$20,$09,$01,$c0,$cc,$08,$6a,$09,$05,$40,$20,$09
  db    $03,$00,$01,$20,$01,$c0,$2d,$61,$51,$66,$01,$10,$73,$0f,$a1,$6a
  db    $21,$b7,$7b,$12,$2d,$97,$fd,$ac,$01,$fc,$b6,$08,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$ac,$08
  db    $aa,$08,$bc,$15,$ff,$cf,$71,$ad,$15,$40,$d1,$7a,$01,$70,$f6,$0c
  db    $09,$40,$fe,$08,$d2,$08,$04,$09,$d8,$08,$40,$0a,$6a,$15,$2f,$71
  db    $d9,$cf,$3b,$36,$01,$c0,$34,$09,$44,$0a,$01,$3f,$01,$c0,$01,$60
  db    $03,$40,$01,$c0,$c1,$b2,$ad,$bd,$f3,$cf,$01,$2c,$01,$60,$01,$bb
  db    $d1,$a6,$01,$70,$c0,$08,$01,$a0,$c0,$08,$f5,$7c,$01,$c0,$3f,$c0
  db    $01,$c0,$ec,$08,$f2,$08,$c0,$08,$f2,$08,$e7,$cf,$f0,$08,$cc,$08
  db    $1a,$09,$14,$09,$01,$c0,$76,$0a,$66,$0a,$b2,$0a,$01,$60,$ff,$ac
  db    $01,$fc,$8e,$0a,$0d,$c0,$01,$a0,$92,$0a,$01,$70,$8a,$09,$ba,$09
  db    $a7,$6a,$fd,$cf,$01,$d7,$ed,$cf,$01,$70,$78,$0a,$bf,$c0,$ef,$cf
  db    $7d,$a9,$16,$09,$1c,$09,$01,$c0,$ff,$ac,$c9,$12,$01,$fc,$f1,$cf
  db    $51,$66,$1f,$c0,$03,$c0,$01,$c0,$de,$0a,$01,$2c,$f1,$cf,$1f,$c0
  db    $07,$c0,$7d,$ad,$61,$a6,$01,$57,$f3,$0f,$cc,$08,$01,$50,$48,$09
  db    $61,$aa,$01,$d7,$48,$09,$01,$a0,$80,$09,$71,$ad,$80,$09,$7b,$ad
  db    $51,$66,$01,$70,$ec,$0a,$01,$70,$07,$40,$71,$ad,$32,$09,$71,$ad
  db    $01,$70,$03,$40,$32,$09,$01,$c0,$fa,$0a,$f5,$0d,$fa,$0a,$01,$2c
  db    $01,$ad,$07,$00,$db,$d6,$54,$08,$01,$70,$f9,$8f,$c1,$2f,$7b,$77
  db    $eb,$d7,$01,$d7,$cc,$08,$01,$50,$07,$40,$a7,$aa,$01,$65,$05,$00
  db    $a1,$22,$db,$cf,$01,$c0,$a1,$6e,$01,$d7,$ae,$0a,$01,$c0,$a6,$09
  db    $e9,$cf,$ef,$cf,$01,$c0,$a6,$09,$ed,$cf,$01,$c0,$52,$08,$00,$f0
  db    $94,$04,$01,$2c,$ac,$08,$aa,$08,$6c,$0b,$51,$66,$52,$08,$04,$f0
  db    $94,$04,$01,$60,$dd,$cd,$31,$36,$f1,$4f,$fd,$c1,$3d,$36,$ac,$08
  db    $aa,$08,$7a,$0b,$13,$c0,$76,$0b,$01,$c0,$3f,$c0,$76,$0b,$01,$c0
  db    $01,$60,$0f,$40,$d1,$a6,$01,$70,$ae,$0a,$76,$0b,$7f,$ad,$79,$ad
  db    $ef,$0f,$75,$0d,$01,$76,$ae,$0a,$7f,$ad,$71,$ad,$cc,$08,$a0,$0b
  db    $e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$7c,$09,$05,$40,$0d,$c0
  db    $01,$12,$5f,$c0,$c1,$12,$42,$14,$f4,$0a,$7b,$ad,$01,$60,$05,$40
  db    $d6,$0b,$03,$00,$01,$20,$01,$70,$c8,$0b,$76,$0b,$01,$c0,$d6,$0b
  db    $a9,$0f,$01,$60,$48,$09,$07,$40,$59,$c0,$76,$0b,$32,$09,$d6,$0b
  db    $99,$0f,$01,$60,$f0,$08,$01,$12,$ea,$08,$01,$c0,$61,$a6,$01,$50
  db    $f6,$08,$7a,$0b,$19,$6c,$3e,$09,$d1,$a6,$13,$7c,$3e,$09,$c6,$08
  db    $34,$09,$4d,$40,$0f,$6c,$3e,$09,$d1,$a6,$01,$70,$fd,$c0,$3e,$09
  db    $c6,$08,$1b,$40,$01,$20,$f8,$08,$13,$40,$f8,$08,$01,$80,$f6,$08
  db    $0f,$c0,$6c,$0b,$3f,$c0,$6c,$0b,$0f,$c0,$6c,$0b,$21,$00,$f8,$08
  db    $a1,$76,$6a,$09,$17,$40,$01,$60,$6c,$0b,$d1,$a6,$01,$70,$f8,$08
  db    $01,$12,$b6,$09,$f8,$08,$01,$e0,$f6,$08,$03,$00,$01,$20,$a3,$0f
  db    $01,$2f,$f8,$08,$25,$0f,$ac,$08,$aa,$08,$0c,$0c,$f2,$08,$01,$c0
  db    $ec,$08,$f2,$08,$c0,$08,$ae,$0a,$01,$c0,$f2,$08,$07,$40,$f2,$08
  db    $01,$80,$f0,$08,$01,$c0,$ff,$ac,$f9,$ec,$01,$fc,$ff,$ac,$01,$80
  db    $f9,$cf,$01,$fc,$01,$60,$ae,$0a,$0d,$c0,$31,$36,$eb,$12,$2d,$b7
  db    $01,$60,$ae,$0a,$0d,$6c,$3b,$36,$01,$d7,$0f,$c0,$f4,$0a,$20,$09
  db    $e1,$12,$c1,$12,$0e,$09,$da,$08,$f7,$cf,$0b,$40,$08,$09,$ef,$cf
  db    $73,$ab,$df,$cf,$05,$00,$61,$26,$01,$50,$01,$c0,$0e,$09,$6b,$6a
  db    $ff,$cf,$f9,$ec,$c6,$0c,$01,$70,$9c,$0c,$05,$40,$df,$fc,$01,$c0
  db    $01,$70,$c6,$0c,$c1,$ee,$52,$08,$10,$09,$e1,$cf,$a1,$12,$21,$b7
  db    $52,$08,$de,$0c,$39,$0c,$ac,$08,$a8,$08,$00,$00,$d4,$08,$08,$0d
  db    $c1,$12,$d4,$08,$01,$12,$d2,$08,$01,$c0,$d4,$08,$73,$a9,$e1,$cf
  db    $f1,$0f,$d4,$08,$b6,$09,$df,$cf,$e9,$0f,$d9,$ec,$3d,$36,$51,$66
  db    $de,$08,$0c,$0d,$df,$cf,$31,$36,$05,$40,$d3,$c1,$22,$0d,$01,$c0
  db    $d4,$08,$de,$08,$df,$cf,$1a,$0d,$e3,$cf,$e4,$08,$01,$c0,$e3,$6c
  db    $3e,$09,$09,$40,$01,$20,$52,$08,$00,$10,$01,$c0,$e1,$6c,$3e,$09
  db    $07,$40,$01,$20,$ff,$c1,$01,$c0,$df,$cf,$3e,$09,$05,$40,$1f,$c0
  db    $03,$00,$df,$cf,$01,$c0,$e0,$08,$34,$09,$03,$40,$40,$0d,$e6,$08
  db    $34,$09,$0b,$40,$df,$6c,$31,$36,$05,$40,$2e,$0d,$40,$0d,$01,$60
  db    $e6,$08,$4e,$0d,$e8,$0a,$e0,$08,$73,$ab,$c6,$08,$e0,$08,$73,$a9
  db    $e6,$08,$01,$80,$e4,$08,$e5,$6c,$3e,$09,$d1,$a6,$0f,$7c,$3e,$09
  db    $c6,$08,$e6,$08,$48,$09,$c6,$08,$71,$ad,$17,$c0,$3e,$09,$c6,$08
  db    $03,$40,$2e,$0d,$01,$c0,$2e,$0d,$51,$0f,$0b,$c0,$76,$0d,$0b,$c0
  db    $76,$0d,$09,$c0,$a1,$0f,$01,$60,$34,$09,$07,$40,$01,$20,$ca,$0d
  db    $01,$c0,$01,$6e,$34,$09,$19,$40,$e0,$08,$34,$09,$e6,$08,$e3,$cf
  db    $3e,$09,$c6,$08,$0b,$40,$01,$20,$ca,$0d,$0f,$c0,$76,$0d,$01,$c0
  db    $52,$08,$52,$08,$c6,$0d,$13,$0f,$e0,$08,$34,$09,$03,$40,$40,$0d
  db    $11,$6c,$6a,$09,$05,$40,$e1,$cf,$03,$00,$df,$cf,$e6,$08,$71,$ad
  db    $6a,$09,$05,$40,$2e,$0d,$40,$0d,$19,$6c,$6a,$09,$07,$40,$19,$c0
  db    $c0,$08,$05,$00,$17,$c0,$c0,$08,$e6,$08,$4e,$0d,$01,$6a,$a8,$09
  db    $01,$80,$31,$36,$a6,$09,$17,$7c,$e8,$0a,$c6,$08,$e0,$08,$73,$ab
  db    $c6,$08,$e0,$08,$73,$a9,$d7,$0e,$01,$a0,$a8,$09,$01,$70,$4e,$0d
  db    $a8,$09,$cc,$08,$a8,$09,$f5,$cf,$05,$40,$01,$20,$03,$00,$c0,$08
  db    $01,$60,$48,$09,$05,$40,$19,$c0,$03,$00,$17,$c0,$01,$12,$08,$0e
  db    $01,$c0,$01,$a6,$17,$c0,$3e,$09,$13,$40,$01,$26,$09,$40,$01,$67
  db    $58,$0e,$df,$cf,$05,$00,$01,$72,$e1,$cf,$01,$c0,$61,$72,$07,$40
  db    $76,$0d,$51,$66,$03,$00,$df,$2c,$01,$c0,$20,$09,$df,$6c,$3e,$09
  db    $05,$40,$61,$26,$01,$50,$01,$c0,$01,$80,$52,$08,$00,$10,$f4,$0a
  db    $e3,$cf,$82,$0e,$2a,$09,$05,$40,$aa,$0e,$01,$c0,$ff,$c1,$f4,$0a
  db    $e1,$cf,$82,$0e,$2a,$09,$05,$40,$aa,$0e,$01,$c0,$1f,$c0,$f4,$0a
  db    $df,$cf,$82,$0e,$2a,$09,$05,$40,$aa,$0e,$01,$c0,$17,$6c,$3e,$09
  db    $05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40,$76,$0d,$03,$00,$01,$20
  db    $5d,$66,$b1,$6a,$01,$72,$b8,$0e,$71,$ad,$e1,$cf,$a1,$12,$01,$d7
  db    $e1,$cf,$3e,$09,$ed,$4f,$01,$2c,$01,$60,$52,$08,$00,$08,$01,$12
  db    $52,$08,$00,$10,$f5,$cf,$3f,$0b,$52,$08,$fe,$0f,$3f,$36,$d1,$a6
  db    $b1,$7a,$01,$72,$52,$08,$00,$f0,$31,$36,$61,$12,$df,$cf,$3e,$09
  db    $07,$40,$01,$20,$52,$08,$01,$62,$7b,$ad,$2d,$97,$2e,$0d,$b1,$6a
  db    $01,$72,$df,$cf,$31,$36,$13,$40,$d4,$08,$d1,$a6,$01,$70,$c0,$08
  db    $e1,$cf,$c0,$08,$18,$0f,$28,$0f,$01,$c0,$0c,$0d,$7b,$ad,$2d,$97
  db    $2e,$0d,$71,$ad,$d4,$08,$e1,$cf,$01,$12,$c0,$08,$18,$0f,$52,$08
  db    $fe,$0f,$31,$36,$c6,$08,$df,$cf,$c6,$08,$8f,$0d,$2e,$0d,$d4,$08
  db    $52,$08,$01,$40,$85,$0d,$1b,$c0,$76,$0d,$2e,$0d,$d4,$08,$52,$08
  db    $01,$80,$77,$0d,$2e,$0d,$d4,$08,$51,$66,$6f,$0d,$2e,$0d,$d4,$08
  db    $df,$cf,$1a,$0d,$71,$ad,$4c,$0f,$01,$c0,$2e,$0d,$d4,$08,$01,$c0
  db    $2e,$0d,$d4,$08,$df,$cf,$1a,$0d,$d4,$08,$7d,$ad,$52,$08,$00,$40
  db    $9f,$0f,$4c,$0f,$52,$08,$00,$80,$97,$0f,$51,$66,$93,$0f,$5d,$66
  db    $52,$08,$5a,$08,$e1,$cf,$01,$12,$02,$0f,$09,$c0,$76,$0d,$2e,$0d
  db    $52,$08,$03,$40,$1a,$0d,$d4,$08,$df,$cf,$1a,$0d,$e1,$cf,$77,$0d
  db    $ab,$0f,$e1,$cf,$76,$0d,$2a,$09,$05,$40,$4c,$0f,$f9,$0f,$01,$c0
  db    $2e,$0d,$d4,$08,$52,$08,$01,$40,$1a,$0d,$7d,$ad,$51,$66,$70,$0f
  db    $4c,$0f,$01,$c0,$52,$08,$a2,$08,$e1,$cf,$01,$12,$02,$0f,$2e,$0d
  db    $d4,$08,$01,$c0,$52,$08,$3e,$0b,$c6,$0d,$52,$08,$00,$40,$31,$0f
  db    $01,$a0,$d4,$08,$51,$66,$22,$0d,$7c,$0c,$0b,$40,$80,$0c,$a1,$76
  db    $3e,$09,$34,$09,$03,$00,$51,$66,$09,$40,$80,$0c,$22,$0d,$8a,$0c
  db    $e7,$0f,$8a,$0c,$d4,$08,$d1,$a6,$01,$70,$c0,$08,$01,$80,$71,$ad
  db    $b6,$09,$32,$0d,$c1,$72,$52,$08,$b4,$0b,$c6,$0d,$43,$c0,$40,$10
  db    $01,$c0,$7c,$0c,$0b,$40,$80,$0c,$51,$c0,$3e,$09,$34,$09,$03,$00
  db    $51,$66,$05,$40,$8a,$0c,$eb,$0f,$f1,$0b,$52,$08,$82,$10,$54,$08
  db    $01,$c0,$51,$66,$f0,$08,$01,$c0,$52,$08,$a2,$10,$54,$08,$01,$c0
  db    $17,$c0,$c3,$0c,$da,$08,$a4,$0c,$0d,$0d,$d6,$0d,$01,$c0,$2e,$0d
  db    $32,$0d,$0c,$0d,$a6,$0a,$01,$20,$ba,$09,$ae,$0a,$e3,$cf,$01,$12
  db    $da,$08,$71,$ad,$c0,$08,$01,$60,$d8,$08,$ba,$09,$ae,$0a,$1f,$c0
  db    $a7,$12,$01,$d7,$b6,$09,$7b,$ad,$71,$6d,$ba,$09,$ae,$0a,$eb,$12
  db    $2f,$97,$ba,$09,$d1,$ea,$01,$70,$ba,$09,$ae,$0a,$ed,$cf,$01,$c0
  db    $b1,$7a,$c1,$72,$2e,$0d,$d4,$08,$fc,$08,$da,$08,$02,$09,$01,$c0
  db    $04,$11,$be,$10,$c7,$0b,$a6,$0a,$d1,$2a,$01,$70,$da,$08,$01,$80
  db    $01,$60,$d8,$08,$b6,$09,$c8,$10,$0f,$c0,$da,$08,$d8,$0a,$01,$c0
  db    $04,$11,$32,$0d,$0c,$0d,$16,$11,$a3,$0b,$0a,$09,$01,$60,$ae,$0a
  db    $0d,$c0,$31,$36,$01,$12,$e3,$cf,$01,$12,$ae,$0a,$01,$c0,$04,$11
  db    $32,$0d,$0c,$0d,$87,$0b,$51,$66,$d7,$0f,$df,$cf,$d3,$0f,$e1,$cf
  db    $cf,$0f,$17,$c0,$76,$0d,$5d,$0b,$be,$10,$52,$08,$b6,$08,$57,$0c
  db    $a6,$0a,$c6,$0c,$f1,$08,$70,$11,$d6,$0d,$01,$c0,$29,$08,$21,$61
  db    $21,$61,$2d,$71,$73,$ab,$01,$ac,$82,$11,$01,$02,$03,$04,$05,$06
  db    $07,$08,$09,$0a,$00,$00,$00,$00,$00,$00,$00,$0b,$0c,$0d,$0e,$0f
  db    $10,$11,$12,$13,$14,$15,$16,$17,$18,$19,$1a,$1b,$1c,$1d,$1e,$1f
  db    $20,$21,$22,$23,$24,$00,$00,$00,$00,$00,$00,$25,$26,$27,$28,$29
  db    $2a,$2b,$2c,$2d,$2e,$2f,$30,$31,$32,$33,$34,$35,$36,$37,$38,$39
  db    $3a,$3b,$3c,$3d,$3e,$ea,$01,$60,$7f,$c1,$f5,$cf,$19,$40,$7c,$0a
  db    $30,$00,$7b,$00,$0d,$40,$5f,$c0,$c0,$08,$88,$11,$ae,$0a,$01,$80
  db    $01,$c0,$db,$2c,$01,$c0,$03,$c1,$c0,$08,$01,$c0,$f1,$ff,$e1,$f7
  db    $c1,$ff,$ef,$cf,$dd,$cd,$31,$36,$0b,$40,$77,$ad,$01,$65,$1f,$c0
  db    $03,$c0,$01,$2c,$01,$60,$d6,$11,$ef,$6c,$f5,$cf,$0d,$40,$20,$09
  db    $77,$ad,$01,$65,$1f,$c0,$03,$c0,$01,$2c,$01,$26,$45,$c0,$3e,$09
  db    $0f,$40,$01,$28,$01,$80,$fd,$c1,$3f,$36,$f1,$ec,$57,$66,$c1,$65
  db    $47,$c0,$3e,$09,$09,$40,$1f,$2c,$f1,$cf,$57,$66,$c1,$65,$fc,$11
  db    $01,$c0,$32,$0b,$ff,$ac,$02,$12,$7d,$12,$01,$60,$34,$09,$03,$40
  db    $01,$ec,$13,$c0,$f1,$cf,$61,$a6,$d1,$5a,$01,$77,$52,$12,$d1,$a6
  db    $01,$70,$05,$40,$61,$26,$01,$5c,$01,$80,$ae,$0a,$45,$6c,$3e,$09
  db    $71,$ad,$47,$c0,$3e,$09,$c6,$08,$32,$09,$01,$c0,$01,$60,$1b,$40
  db    $d1,$a6,$01,$70,$ae,$0a,$59,$c0,$3e,$09,$0f,$40,$01,$80,$7f,$ad
  db    $71,$ad,$5a,$12,$71,$ad,$32,$09,$7d,$ad,$5a,$12,$01,$c0,$d2,$0a
  db    $8c,$12,$68,$0a,$01,$c0,$d2,$0a,$8c,$12,$68,$0a,$d6,$0d,$01,$c0
  db    $80,$11,$ae,$12,$54,$08,$b6,$12,$c6,$0d,$01,$70,$f0,$08,$01,$70
  db    $ea,$08,$01,$c0,$ec,$08,$01,$a0,$f2,$08,$01,$a0,$52,$08,$ca,$12
  db    $01,$a0,$02,$0c,$aa,$0a,$09,$40,$10,$09,$c0,$12,$84,$11,$f5,$0f
  db    $01,$2c,$01,$70,$0d,$0c,$01,$70,$56,$0b,$d4,$12,$01,$c0,$04,$11
  db    $be,$10,$52,$08,$f2,$12,$c6,$0d,$d3,$09,$be,$10,$52,$08,$f6,$12
  db    $c6,$0d,$75,$c0,$40,$10,$01,$c0,$f6,$12,$0a,$43,$41,$4c,$4c,$20
  db    $54,$48,$45,$4e,$20,$ea,$3a,$11,$1f,$6c,$6a,$09,$05,$40,$76,$0d
  db    $01,$c0,$1f,$c0,$c0,$08,$08,$0e,$01,$c0,$52,$08,$26,$13,$d7,$0d
  db    $2a,$09,$0b,$40,$01,$80,$7b,$ad,$40,$13,$01,$70,$1a,$0d,$01,$c0
  db    $32,$0d,$01,$68,$a6,$09,$0c,$0d,$01,$12,$c4,$10,$40,$13,$01,$c0
  db    $01,$c0,$73,$a9,$01,$c0,$2a,$09,$0b,$40,$01,$80,$7b,$ad,$66,$13
  db    $01,$70,$d6,$0d,$01,$c0,$52,$08,$10,$11,$54,$08,$01,$6a,$66,$13
  db    $01,$70,$d6,$0d,$52,$08,$50,$13,$c6,$0d,$aa,$0a,$07,$40,$c6,$0c
  db    $66,$0a,$07,$00,$01,$20,$52,$08,$1a,$0d,$c6,$0d,$52,$08,$32,$0d
  db    $c6,$0d,$17,$c0,$76,$0d,$1d,$09,$52,$08,$a8,$08,$df,$cf,$50,$13
  db    $1a,$0d,$32,$0d,$01,$c0,$52,$08,$b6,$08,$df,$cf,$50,$13,$1a,$0d
  db    $32,$0d,$01,$c0,$52,$08,$aa,$08,$df,$cf,$50,$13,$1a,$0d,$32,$0d
  db    $01,$c0,$52,$08,$ac,$08,$52,$08,$a8,$08,$e1,$cf,$50,$13,$1a,$0d
  db    $32,$0d,$01,$c0,$52,$08,$ac,$08,$52,$08,$aa,$08,$e1,$cf,$50,$13
  db    $1a,$0d,$32,$0d,$01,$c0,$52,$08,$b0,$08,$52,$08,$aa,$08,$e1,$cf
  db    $50,$13,$1a,$0d,$32,$0d,$01,$c0,$52,$08,$b4,$08,$52,$08,$ac,$08
  db    $52,$08,$a8,$08,$e3,$cf,$50,$13,$1a,$0d,$32,$0d,$01,$c0,$52,$08
  db    $b4,$08,$52,$08,$ac,$08,$52,$08,$aa,$08,$e3,$cf,$50,$13,$1a,$0d
  db    $32,$0d,$01,$c0,$01,$bf,$01,$80,$01,$80,$fd,$c1,$3f,$36,$01,$e0
  db    $ac,$08,$a8,$08,$0a,$00,$52,$08,$34,$14,$df,$cf,$50,$13,$1a,$0d
  db    $32,$0d,$01,$c0,$34,$14,$10,$00,$34,$14,$0a,$00,$51,$66,$a1,$ad
  db    $71,$d7,$2a,$09,$0d,$40,$01,$a0,$24,$09,$b6,$09,$79,$6e,$ed,$cf
  db    $01,$c0,$28,$09,$01,$c0,$d4,$08,$d1,$a6,$01,$70,$5c,$14,$93,$08
  db    $d4,$08,$e1,$cf,$c0,$08,$54,$08,$d4,$08,$c0,$08,$e9,$0f,$a6,$0a
  db    $c6,$0c,$66,$0a,$71,$ad,$a6,$09,$c0,$08,$01,$c0,$df,$cf,$8e,$14
  db    $2a,$09,$03,$40,$54,$08,$01,$c0,$e1,$cf,$8e,$14,$2a,$09,$03,$40
  db    $54,$08,$01,$c0,$df,$cf,$8e,$14,$2a,$09,$03,$40,$c6,$0d,$01,$c0
  db    $e1,$cf,$8e,$14,$2a,$09,$03,$40,$c6,$0d,$01,$c0,$70,$11,$e1,$cf
  db    $a1,$12,$2d,$97,$70,$11,$e1,$cf,$01,$12,$d6,$0d,$52,$08,$62,$13
  db    $e5,$08,$52,$08,$08,$f0,$94,$04,$34,$09,$01,$c0,$52,$08,$0c,$f0
  db    $94,$04,$01,$c0,$8e,$0a,$9f,$c0,$b6,$0a,$e2,$14,$34,$09,$44,$0a
  db    $07,$6e,$6f,$20,$66,$69,$6c,$65,$ff,$c3,$ff,$c1,$ec,$14,$01,$6e
  db    $05,$40,$d4,$12,$f3,$0f,$28,$09,$51,$66,$f0,$08,$01,$c0,$da,$08
  db    $01,$60,$ae,$0a,$15,$40,$01,$66,$ae,$0a,$0d,$c0,$3b,$36,$eb,$d7
  db    $01,$d7,$a0,$0b,$9a,$0b,$b0,$0c,$e7,$0f,$01,$20,$94,$0b,$01,$c0
  db    $b4,$0b,$03,$20,$4f,$6b,$94,$0b,$b4,$0b,$04,$56,$4d,$3e,$20,$ea
  db    $01,$c0,$ac,$08,$aa,$08,$40,$15,$2e,$0d,$58,$14,$c4,$0c,$51,$66
  db    $e2,$14,$01,$2c,$ac,$08,$aa,$08,$58,$15,$66,$15,$ff,$c3,$ff,$c1
  db    $78,$0c,$d4,$12,$54,$15,$f5,$0f,$01,$c0,$c4,$0c,$d4,$08,$e1,$cf
  db    $01,$12,$da,$08,$d4,$08,$73,$ab,$ed,$cf,$b4,$0b,$1f,$4e,$49,$42
  db    $46,$4f,$52,$54,$48,$20,$6f,$6e,$20,$4e,$56,$4d,$20,$28,$31,$36
  db    $20,$6e,$69,$62,$62,$6c,$65,$20,$6f,$70,$73,$29,$94,$0b,$bb,$0f
  db    $2e,$0d,$52,$08,$55,$66,$1a,$0d,$c4,$0c,$01,$c0,$9a,$0b,$d2,$0a
  db    $a0,$0b,$9a,$0b,$a0,$0b,$94,$0b,$b4,$0b,$04,$56,$4d,$3e,$20,$ea
  db    $01,$c0,$fa,$08,$16,$28,$45,$52,$52,$56,$29,$bc,$15,$14,$42,$49
  db    $4f,$53,$94,$04,$16,$43,$4f,$44,$45,$3e,$60,$b0,$15,$14,$43,$4f
  db    $4c,$44,$7a,$15,$15,$46,$4f,$52,$54,$48,$6a,$15,$15,$56,$49,$4e
  db    $49,$54,$66,$15,$16,$28,$49,$4e,$49,$54,$29,$58,$15,$13,$56,$4f
  db    $4b,$54,$15,$12,$4f,$4b,$40,$15,$15,$57,$4f,$52,$44,$53,$1e,$15
  db    $17,$49,$4e,$43,$4c,$55,$44,$45,$fa,$14,$14,$4c,$4f,$41,$44,$f4
  db    $14,$17,$46,$41,$43,$43,$45,$50,$54,$ec,$14,$15,$46,$4f,$50,$45
  db    $4e,$e2,$14,$13,$49,$53,$60,$d4,$14,$12,$49,$53,$cc,$14,$13,$41
  db    $54,$60,$c0,$14,$13,$54,$4f,$60,$b4,$14,$12,$41,$54,$a8,$14,$12
  db    $54,$4f,$9c,$14,$12,$4d,$54,$8e,$14,$14,$41,$52,$59,$2c,$80,$14
  db    $15,$43,$4c,$41,$52,$59,$76,$14,$14,$46,$49,$4c,$4c,$5e,$14,$15
  db    $45,$52,$41,$53,$45,$5c,$14,$17,$44,$45,$43,$49,$4d,$41,$4c,$58
  db    $14,$13,$48,$45,$58,$54,$14,$15,$42,$41,$53,$45,$44,$46,$14,$14
  db    $42,$41,$53,$45,$42,$14,$15,$42,$41,$53,$45,$21,$36,$14,$15,$56
  db    $51,$55,$41,$4e,$1e,$14,$14,$51,$55,$41,$4e,$08,$14,$15,$50,$4f
  db    $49,$4e,$54,$f6,$13,$16,$56,$45,$43,$54,$4f,$52,$e4,$13,$15,$56
  db    $41,$4c,$55,$45,$d2,$13,$15,$44,$45,$46,$45,$52,$c4,$13,$13,$56
  db    $41,$52,$b6,$13,$15,$43,$4f,$4e,$53,$54,$a8,$13,$17,$43,$52,$45
  db    $41,$54,$4f,$52,$76,$13,$15,$2c,$4c,$49,$54,$53,$66,$13,$15,$53
  db    $54,$4f,$52,$45,$62,$13,$14,$4e,$4f,$4f,$50,$60,$13,$14,$4d,$54
  db    $48,$44,$50,$13,$14,$2c,$41,$4c,$4c,$40,$13,$1b,$2d,$2f,$60,$26
  db    $13,$1f,$1c,$21,$52,$2d,$60,$26,$13,$1e,$1b,$2b,$2a,$60,$26,$13
  db    $1d,$1d,$43,$40,$52,$2b,$60,$26,$13,$1c,$1d,$43,$21,$52,$2b,$60
  db    $26,$13,$1b,$1a,$4b,$60,$26,$13,$1a,$1d,$43,$21,$52,$2d,$60,$26
  db    $13,$19,$1f,$28,$46,$49,$4e,$44,$29,$60,$26,$13,$18,$1b,$55,$3c
  db    $60,$26,$13,$17,$1b,$45,$58,$60,$26,$13,$16,$1b,$41,$21,$60,$26
  db    $13,$15,$1b,$41,$40,$60,$26,$13,$14,$1e,$43,$4d,$4f,$56,$45,$60
  db    $26,$13,$13,$1f,$43,$4d,$4f,$56,$45,$3e,$60,$26,$13,$12,$1e,$28
  db    $4d,$45,$4d,$3d,$60,$26,$13,$11,$1f,$28,$50,$41,$52,$53,$29,$60
  db    $26,$13,$10,$1e,$52,$44,$52,$4f,$50,$60,$26,$13,$0f,$1b,$31,$2b
  db    $60,$26,$13,$0e,$1b,$58,$52,$60,$26,$13,$0d,$1b,$28,$58,$60,$26
  db    $13,$0c,$1c,$40,$52,$2b,$60,$26,$13,$0b,$1b,$3e,$52,$60,$26,$13
  db    $0a,$1c,$21,$52,$2b,$60,$26,$13,$09,$1d,$28,$49,$46,$2d,$60,$26
  db    $13,$08,$1b,$52,$3e,$60,$26,$13,$07,$1c,$44,$55,$50,$60,$26,$13
  db    $06,$1c,$58,$4f,$52,$60,$26,$13,$05,$1c,$28,$49,$46,$60,$26,$13
  db    $04,$1d,$4e,$41,$4e,$44,$60,$26,$13,$03,$1d,$44,$52,$4f,$50,$60
  db    $26,$13,$02,$1c,$2b,$32,$2f,$60,$26,$13,$01,$1b,$28,$3e,$60,$26
  db    $13,$00,$16,$4f,$50,$43,$4f,$44,$45,$3a,$13,$13,$28,$4f,$50,$26
  db    $13,$16,$54,$57,$49,$43,$45,$60,$18,$13,$12,$4d,$3a,$0a,$13,$12
  db    $4e,$3a,$fe,$12,$1d,$44,$4f,$54,$58,$54,$f6,$12,$00,$1d,$44,$4f
  db    $4e,$49,$42,$f2,$12,$00,$16,$28,$45,$56,$41,$4c,$29,$e4,$12,$14
  db    $45,$56,$41,$4c,$d4,$12,$15,$49,$52,$45,$53,$54,$ca,$12,$14,$4f
  db    $50,$45,$52,$c0,$12,$14,$4e,$55,$4d,$43,$b6,$12,$14,$4e,$55,$4d
  db    $49,$ae,$12,$16,$4e,$55,$4d,$42,$45,$52,$8c,$12,$14,$28,$55,$23
  db    $29,$5a,$12,$15,$28,$4e,$55,$4d,$29,$52,$12,$15,$28,$44,$49,$47
  db    $29,$02,$12,$16,$28,$46,$41,$49,$4c,$29,$fc,$11,$14,$3e,$44,$49
  db    $47,$d6,$11,$14,$44,$49,$47,$54,$88,$11,$15,$40,$45,$58,$45,$43
  db    $84,$11,$1d,$28,$42,$41,$52,$59,$82,$11,$00,$1d,$28,$57,$41,$52
  db    $59,$80,$11,$00,$1d,$28,$4c,$41,$52,$59,$7e,$11,$00,$15,$43,$45
  db    $4c,$4c,$53,$7c,$11,$14,$5b,$27,$5d,$60,$76,$11,$11,$27,$70,$11
  db    $16,$43,$52,$45,$41,$54,$45,$68,$11,$12,$3b,$60,$62,$11,$15,$4d
  db    $54,$44,$32,$3a,$5e,$11,$15,$4d,$54,$44,$31,$3a,$5a,$11,$14,$4d
  db    $54,$44,$3a,$56,$11,$14,$4d,$54,$44,$3e,$4e,$11,$14,$4d,$54,$44
  db    $40,$3a,$11,$14,$4d,$54,$44,$4e,$30,$11,$12,$3d,$4d,$16,$11,$11
  db    $3a,$10,$11,$15,$53,$41,$56,$45,$48,$04,$11,$15,$44,$4f,$43,$4f
  db    $4e,$00,$11,$14,$28,$3d,$3a,$29,$c8,$10,$12,$3d,$3a,$c4,$10,$12
  db    $3d,$48,$be,$10,$12,$3a,$60,$be,$10,$17,$4c,$49,$54,$45,$52,$41
  db    $60,$ba,$10,$17,$52,$45,$43,$55,$52,$53,$60,$b4,$10,$15,$45,$58
  db    $49,$54,$60,$b0,$10,$12,$5c,$60,$a8,$10,$11,$5c,$a2,$10,$12,$28
  db    $60,$9a,$10,$11,$28,$82,$10,$13,$2e,$22,$60,$76,$10,$14,$2c,$53
  db    $54,$52,$40,$10,$15,$4c,$4f,$4f,$50,$60,$34,$10,$13,$44,$4f,$60
  db    $24,$10,$17,$52,$45,$50,$45,$41,$54,$60,$1c,$10,$16,$57,$48,$49
  db    $4c,$45,$60,$10,$10,$16,$43,$41,$53,$45,$3b,$60,$02,$10,$16,$45
  db    $4e,$44,$4f,$46,$60,$00,$10,$13,$4f,$46,$60,$e0,$0f,$15,$43,$41
  db    $53,$45,$60,$de,$0f,$16,$41,$47,$41,$49,$4e,$60,$da,$0f,$16,$4e
  db    $45,$58,$54,$2d,$60,$d2,$0f,$16,$55,$4e,$54,$49,$4c,$60,$cc,$0f
  db    $15,$46,$4f,$52,$2d,$60,$c0,$0f,$16,$42,$45,$47,$49,$4e,$60,$ba
  db    $0f,$15,$45,$4c,$53,$45,$60,$ac,$0f,$15,$43,$41,$4c,$4c,$60,$a4
  db    $0f,$14,$2d,$49,$46,$60,$96,$0f,$13,$49,$46,$60,$8c,$0f,$13,$3c
  db    $42,$52,$70,$0f,$15,$53,$57,$41,$50,$21,$6c,$0f,$15,$54,$48,$45
  db    $4e,$60,$4c,$0f,$15,$50,$41,$54,$43,$48,$28,$0f,$14,$3f,$46,$41
  db    $52,$18,$0f,$17,$49,$4e,$4c,$49,$4e,$45,$2c,$02,$0f,$17,$43,$45
  db    $4c,$4c,$2d,$4f,$50,$b8,$0e,$13,$46,$49,$4e,$aa,$0e,$15,$4e,$49
  db    $42,$4f,$50,$82,$0e,$15,$45,$53,$43,$4f,$50,$58,$0e,$14,$45,$53
  db    $43,$2c,$08,$0e,$14,$4c,$49,$54,$2c,$d6,$0d,$15,$30,$4c,$49,$54
  db    $2c,$ca,$0d,$15,$43,$41,$4c,$4c,$2c,$c6,$0d,$13,$4f,$50,$2c,$76
  db    $0d,$12,$57,$54,$4e,$0d,$14,$4f,$50,$45,$4e,$40,$0d,$15,$41,$4c
  db    $49,$47,$4e,$32,$0d,$15,$43,$4c,$4f,$53,$45,$2e,$0d,$17,$41,$4c
  db    $49,$47,$4e,$45,$44,$2a,$0d,$12,$43,$2c,$22,$0d,$11,$2c,$1a,$0d
  db    $15,$41,$4c,$4c,$4f,$54,$12,$0d,$14,$48,$45,$52,$45,$0c,$0d,$14
  db    $48,$4f,$46,$53,$08,$0d,$17,$43,$4f,$4d,$50,$49,$4c,$49,$f6,$0c
  db    $15,$46,$49,$4e,$44,$43,$de,$0c,$12,$3e,$2c,$dc,$0c,$14,$46,$49
  db    $4e,$44,$c6,$0c,$13,$2c,$3c,$60,$c4,$0c,$15,$4e,$45,$58,$54,$45
  db    $b0,$0c,$13,$3e,$58,$54,$a4,$0c,$14,$44,$45,$43,$42,$9c,$0c,$14
  db    $49,$4e,$43,$42,$96,$0c,$13,$2b,$49,$4e,$8a,$0c,$12,$43,$48,$80
  db    $0c,$14,$4d,$4f,$52,$45,$7c,$0c,$16,$41,$43,$43,$45,$50,$54,$78
  db    $0c,$14,$41,$43,$43,$45,$0c,$0c,$14,$3e,$54,$49,$42,$02,$0c,$11
  db    $2e,$f2,$0b,$12,$55,$2e,$ee,$0b,$14,$55,$44,$4f,$54,$d6,$0b,$17
  db    $44,$49,$47,$49,$54,$3e,$43,$c8,$0b,$14,$28,$2e,$22,$29,$b4,$0b
  db    $14,$54,$59,$50,$45,$a0,$0b,$15,$53,$50,$41,$43,$45,$9a,$0b,$12
  db    $43,$52,$94,$0b,$13,$4b,$45,$59,$90,$0b,$14,$42,$4b,$45,$59,$7a
  db    $0b,$14,$45,$4d,$49,$54,$76,$0b,$15,$42,$45,$4d,$49,$54,$6c,$0b
  db    $15,$4d,$4f,$56,$45,$57,$66,$0b,$15,$4d,$45,$4d,$43,$3d,$60,$0b
  db    $15,$4d,$45,$4d,$57,$3d,$5e,$0b,$15,$43,$4f,$55,$4e,$54,$56,$0b
  db    $16,$28,$4c,$4f,$4f,$50,$29,$3e,$0b,$16,$54,$49,$4d,$45,$53,$7c
  db    $32,$0b,$15,$54,$49,$4d,$45,$53,$30,$0b,$13,$4d,$4f,$44,$2c,$0b
  db    $11,$2f,$28,$0b,$14,$2f,$4d,$4f,$44,$fa,$0a,$15,$55,$2f,$4d,$4f
  db    $44,$f4,$0a,$16,$55,$4d,$2f,$4d,$4f,$44,$ec,$0a,$11,$2a,$e8,$0a
  db    $13,$55,$4d,$2a,$de,$0a,$13,$2b,$43,$21,$d8,$0a,$14,$54,$4f,$4b
  db    $4e,$d2,$0a,$12,$21,$2b,$d0,$0a,$14,$53,$3e,$22,$21,$c0,$0a,$15
  db    $50,$41,$52,$53,$3c,$b6,$0a,$14,$57,$4f,$52,$44,$b4,$0a,$12,$43
  db    $40,$ae,$0a,$15,$44,$55,$50,$43,$40,$ac,$0a,$15,$54,$4f,$4b,$45
  db    $4e,$aa,$0a,$16,$54,$4f,$4b,$45,$4e,$3f,$a6,$0a,$15,$50,$41,$52
  db    $53,$45,$92,$0a,$12,$42,$4c,$8e,$0a,$16,$57,$49,$54,$48,$49,$4e
  db    $80,$0a,$1e,$28,$3c,$3d,$2e,$3c,$3f,$7e,$0a,$00,$1f,$28,$44,$3c
  db    $3d,$2e,$3c,$3f,$7c,$0a,$00,$1d,$44,$52,$4f,$50,$7c,$78,$0a,$00
  db    $1d,$52,$48,$4f,$4f,$4b,$76,$0a,$00,$1d,$3f,$53,$4b,$49,$50,$6e
  db    $0a,$00,$16,$41,$42,$4f,$52,$54,$3f,$68,$0a,$17,$41,$42,$4f,$52
  db    $54,$3f,$5a,$66,$0a,$15,$45,$52,$52,$4f,$52,$4e,$0a,$1b,$28,$52
  db    $2e,$44,$0a,$00,$14,$45,$52,$52,$56,$40,$0a,$14,$54,$42,$55,$46
  db    $ba,$09,$12,$43,$21,$b6,$09,$12,$2b,$21,$ae,$09,$13,$55,$32,$2f
  db    $a8,$09,$12,$32,$2a,$a6,$09,$13,$4d,$41,$58,$98,$09,$13,$4d,$49
  db    $4e,$8a,$09,$13,$41,$42,$53,$80,$09,$11,$3e,$7c,$09,$11,$3c,$6a
  db    $09,$11,$21,$9e,$08,$11,$40,$98,$08,$13,$4e,$45,$47,$84,$08,$12
  db    $31,$2d,$7e,$08,$11,$2b,$7a,$08,$13,$41,$4e,$44,$76,$08,$16,$49
  db    $4e,$56,$45,$52,$54,$72,$08,$14,$2d,$52,$4f,$54,$68,$08,$13,$52
  db    $4f,$54,$62,$08,$14,$4f,$56,$45,$52,$5c,$08,$14,$53,$57,$41,$50
  db    $58,$08,$16,$43,$4d,$4f,$56,$45,$3e,$66,$09,$15,$43,$4d,$4f,$56
  db    $45,$62,$09,$12,$55,$3c,$5e,$09,$12,$31,$2b,$5c,$09,$13,$2b,$32
  db    $2f,$5a,$09,$13,$58,$4f,$52,$58,$09,$14,$4e,$41,$4e,$44,$56,$09
  db    $14,$44,$52,$4f,$50,$54,$09,$13,$44,$55,$50,$52,$09,$12,$30,$3c
  db    $48,$09,$12,$3c,$3e,$42,$09,$11,$3d,$3e,$09,$12,$30,$3d,$34,$09
  db    $16,$4e,$45,$47,$41,$54,$45,$32,$09,$14,$3f,$44,$55,$50,$2a,$09
  db    $15,$32,$44,$52,$4f,$50,$28,$09,$14,$54,$55,$43,$4b,$24,$09,$13
  db    $4e,$49,$50,$20,$09,$14,$54,$4f,$4b,$4c,$1c,$09,$14,$54,$4f,$4b
  db    $41,$16,$09,$15,$46,$4f,$55,$4e,$44,$10,$09,$12,$46,$45,$0a,$09
  db    $17,$53,$41,$56,$45,$4c,$41,$54,$04,$09,$16,$53,$41,$56,$45,$44
  db    $50,$fe,$08,$14,$23,$54,$49,$42,$f8,$08,$14,$4c,$54,$49,$42,$f2
  db    $08,$14,$45,$54,$49,$42,$ec,$08,$14,$53,$4c,$4f,$54,$e6,$08,$15
  db    $43,$45,$4c,$4c,$50,$e0,$08,$16,$4c,$41,$54,$45,$53,$54,$da,$08
  db    $12,$44,$50,$d4,$08,$14,$32,$44,$55,$50,$cc,$08,$12,$4f,$52,$c6
  db    $08,$11,$2d,$c0,$08,$11,$49,$bc,$08,$11,$4a,$b8,$08,$1d,$44,$4f
  db    $56,$41,$52,$b6,$08,$00,$1d,$41,$54,$41,$44,$52,$b4,$08,$02,$1f
  db    $53,$45,$54,$50,$4f,$49,$4e,$b0,$08,$01,$1d,$54,$4f,$53,$45,$54
  db    $ac,$08,$01,$1e,$54,$4f,$47,$45,$54,$58,$aa,$08,$00,$1d,$54,$4f
  db    $47,$45,$54,$a8,$08,$00,$15,$28,$44,$4f,$29,$60,$a2,$08,$12,$21
  db    $60,$9c,$08,$12,$40,$60,$96,$08,$17,$52,$32,$53,$4b,$49,$50,$60
  db    $90,$08,$16,$52,$53,$4b,$49,$50,$60,$8c,$08,$17,$52,$32,$44,$52
  db    $4f,$50,$60,$88,$08,$14,$4e,$45,$47,$60,$82,$08,$13,$31,$2d,$60
  db    $7c,$08,$12,$2b,$60,$78,$08,$14,$41,$4e,$44,$60,$74,$08,$17,$49
  db    $4e,$56,$45,$52,$54,$60,$70,$08,$13,$52,$40,$60,$6c,$08,$15,$2d
  db    $52,$4f,$54,$60,$66,$08,$14,$52,$4f,$54,$60,$60,$08,$15,$4f,$56
  db    $45,$52,$60,$5a,$08,$15,$53,$57,$41,$50,$60,$56,$08,$17,$45,$58
  db    $45,$43,$55,$54,$45,$54,$08,$13,$4c,$49,$54,$52,$08,$00
