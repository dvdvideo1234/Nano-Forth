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
  lda   pcy           ; y = pcy, както при нормален вход в примитив
  sta   tmp           ; tmp:tmp2 = pc_hi:pcy = кодът след (;#
  lda   pc_hi
  sta   tmph
  jsr   rpop          ; новият pc = адреса за връщане (a:y)
  sta   pc_hi
  sty   pcy           ; y = pcy, както при нормален вход в примитив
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

x_cmove:                  ; CMOVE  ( src dst n -- )  ascending, A = dst+n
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

x_cmovu:                  ; CMOVE>  ( src dst n -- )  descending, A = dst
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

x_cmp:                    ; CMP  ( a1 a2 n -- 0 / diff)  A = a2 if not equal, - the address first difference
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
cp_diff:
  dec  cnt_hi
cp_ok:
  lda  cnt_hi
  jmp  nxphay

x_pars:                   ; PARS ( delim start len -- adr toklen rest )  A = the first unread byte
  tsx                     ; cnt = len, dst = start, src_lo = delim ; y = 0
  jsr  get3               ;   skips leading delimiters, takes the token, consumes ONE delimiter after it
  txs                     ; drop the 3 cells
  lda  dst_lo             ; pointer = dst_hi:Y  (dst_lo = 0)
  sty  tmp      ; counter = 0
  sty  tmph
  sty  dst_lo
  tay
  ldx  cnt_lo
  JMP  ps_s1
ps_skip:
  jsr  incdec?
  beq  ps_tok            ; the buffer is exhausted before a token
ps_s1:
  lda  (dst_lo),y
  cmp  src_lo
  beq  ps_skip
ps_tok:
  lda  dst_hi
  pha
  tya
  pha                     ; token start
  txa
  ora  cnt_hi
  beq  ps_end             ; the buffer ends 
addch:                    ; toklen +=1
  inc  tnp
  bne  ps_11
  inc  tmph
ps_11:
  jsr  incdec?
  beq  ps_end             ; the buffer ends inside the token
  lda  (ar_lo),y
  cmp  src_lo
  bne  addch
  jsr  ps_dec?
ps_end:
  lda  tmph     ; token len
  pha
  lda  tmp
  pha
  lda  cnt_hi            ; rest = -counter  (the delimiter is consumed)
  pha
  txa
  pha     
  jmp  next

;x_find:     ; FIND ( s t r -- a 1 | s 0 ) s - target; t - top of dictionary; r - regim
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
  bcs  fl_res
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
  ldx #2
  rts
fl_found:
  pla
  pla
fl_yes:
  lda  dst_hi
  ldy  dst_lo
  ldx  #0
  sec
  ret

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
    bne  inr2         ;decr 0,x
    dec  1,x
inr2:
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
; Forth image  $084C-$1FE3 (6040 bytes): code $084C-$16BF, glued dictionary $16C0-$1FE3
; COLD moves the dictionary to $76DE-$7FFF (grows DOWN from $8000); free memory starts at $16C0
; generated by build.py from kernel.f.  first cell = call COLD
;======================================================================
forth:
  db    $6a,$16,$01,$bc,$01,$ac,$12,$13,$7d,$ad,$12,$13,$d1,$a6,$01,$7c
  db    $12,$13,$d1,$aa,$7d,$7d,$12,$13,$a1,$ad,$7d,$d7,$12,$13,$ad,$76
  db    $12,$13,$c1,$63,$12,$13,$3d,$36,$12,$13,$c1,$12,$12,$13,$01,$80
  db    $01,$c0,$12,$13,$01,$80,$c1,$63,$12,$13,$c1,$f2,$12,$13,$c1,$b2
  db    $12,$13,$33,$bb,$01,$c0,$12,$13,$73,$ab,$01,$c0,$12,$13,$73,$a9
  db    $01,$c0,$12,$13,$7b,$ad,$01,$ac,$c1,$bf,$ad,$bf,$91,$b2,$01,$fc
  db    $71,$b2,$fd,$d9,$b3,$b2,$01,$7c,$fb,$cf,$01,$c0,$b4,$08,$01,$c0
  db    $01,$80,$13,$63,$01,$c0,$a1,$63,$61,$d7,$c1,$33,$d1,$a6,$61,$7a
  db    $c1,$d7,$d4,$08,$f3,$cf,$a8,$08,$a4,$08,$c0,$16,$de,$08,$f3,$cf
  db    $a8,$08,$a4,$08,$00,$80,$a8,$08,$a4,$08,$00,$00,$a8,$08,$a4,$08
  db    $00,$00,$a8,$08,$a4,$08,$00,$00,$a8,$08,$a4,$08,$00,$00,$a8,$08
  db    $a4,$08,$00,$00,$a8,$08,$a4,$08,$00,$00,$a8,$08,$a4,$08,$00,$00
  db    $a8,$08,$a4,$08,$00,$00,$ac,$08,$a6,$08,$00,$00,$a8,$08,$a4,$08
  db    $00,$00,$a8,$08,$a4,$08,$00,$00,$12,$13,$73,$ad,$01,$c0,$7b,$ad
  db    $7d,$6d,$12,$13,$c1,$22,$01,$60,$03,$40,$01,$60,$01,$c0,$12,$13
  db    $ed,$63,$05,$40,$51,$66,$03,$00,$59,$66,$01,$c0,$01,$50,$f3,$0f
  db    $01,$50,$3e,$09,$ed,$0f,$4e,$08,$00,$80,$31,$36,$3e,$09,$e3,$0f
  db    $01,$6c,$01,$2c,$01,$3c,$01,$5c,$01,$1c,$01,$ec,$f5,$cf,$01,$c0
  db    $ed,$cf,$01,$c0,$eb,$cf,$01,$c0,$01,$80,$01,$80,$01,$c0,$4e,$08
  db    $00,$80,$d1,$5a,$01,$70,$4e,$08,$00,$80,$d1,$5a,$f5,$7c,$01,$c0
  db    $71,$ad,$eb,$0f,$01,$60,$52,$09,$03,$40,$e1,$63,$01,$c0,$c8,$08
  db    $7a,$09,$05,$40,$01,$20,$03,$00,$73,$ad,$01,$c0,$c8,$08,$7a,$09
  db    $05,$40,$73,$ad,$03,$00,$01,$20,$01,$c0,$12,$13,$2d,$61,$51,$66
  db    $d1,$1a,$c1,$72,$a1,$6a,$21,$b7,$7b,$12,$2d,$97,$fd,$ac,$01,$fc
  db    $ef,$cf,$ff,$ac,$f1,$7c,$01,$c0,$b2,$08,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$a8,$08,$a6,$08
  db    $aa,$16,$02,$09,$d2,$08,$08,$09,$dc,$08,$01,$c0,$ff,$cf,$71,$ad
  db    $0f,$40,$d1,$7a,$01,$70,$26,$0d,$03,$40,$5e,$0a,$5a,$0a,$5a,$16
  db    $2f,$71,$d9,$cf,$3b,$36,$01,$c0,$3e,$09,$68,$0a,$01,$3f,$01,$c0
  db    $01,$60,$03,$40,$01,$c0,$c1,$b2,$ad,$bd,$f3,$cf,$01,$2c,$01,$60
  db    $01,$bb,$d1,$a6,$01,$70,$bc,$08,$01,$a0,$bc,$08,$f5,$7c,$01,$c0
  db    $3f,$c0,$01,$c0,$f0,$08,$f6,$08,$bc,$08,$f6,$08,$e7,$cf,$f4,$08
  db    $c8,$08,$1e,$09,$18,$09,$01,$c0,$94,$0a,$84,$0a,$d0,$0a,$01,$60
  db    $ff,$ac,$01,$fc,$ac,$0a,$0d,$c0,$01,$a0,$b0,$0a,$01,$70,$9a,$09
  db    $d4,$09,$a7,$6a,$fd,$cf,$01,$d7,$ed,$cf,$01,$70,$96,$0a,$bf,$c0
  db    $ef,$cf,$7d,$a9,$1a,$09,$20,$09,$01,$c0,$ff,$ac,$c9,$12,$01,$fc
  db    $ef,$cf,$01,$da,$f3,$cf,$f1,$7c,$01,$c0,$fc,$0a,$96,$0a,$c8,$14
  db    $f1,$cf,$51,$66,$1f,$c0,$03,$c0,$01,$c0,$0c,$0b,$01,$2c,$f1,$cf
  db    $1f,$c0,$07,$c0,$7d,$ad,$61,$a6,$01,$57,$f3,$0f,$c8,$08,$01,$50
  db    $52,$09,$61,$aa,$01,$d7,$52,$09,$01,$a0,$90,$09,$71,$ad,$90,$09
  db    $7b,$ad,$51,$66,$01,$70,$1a,$0b,$01,$70,$07,$40,$77,$ad,$a1,$3e
  db    $01,$d7,$01,$70,$03,$40,$e1,$63,$01,$c0,$28,$0b,$73,$ad,$01,$c0
  db    $28,$0b,$01,$2c,$01,$ad,$07,$00,$db,$d6,$50,$08,$01,$70,$f9,$8f
  db    $c1,$2f,$7b,$77,$eb,$d7,$01,$d7,$c8,$08,$01,$50,$07,$40,$a7,$aa
  db    $01,$65,$05,$00,$a1,$22,$db,$cf,$01,$c0,$a1,$6e,$01,$d7,$cc,$0a
  db    $01,$c0,$21,$61,$e9,$cf,$ef,$cf,$01,$c0,$21,$61,$ed,$cf,$01,$c0
  db    $4e,$08,$00,$f0,$92,$04,$01,$2c,$a8,$08,$a6,$08,$9c,$0b,$51,$66
  db    $4e,$08,$04,$f0,$92,$04,$01,$60,$dd,$cd,$31,$36,$f1,$4f,$fd,$c1
  db    $3d,$36,$a8,$08,$a6,$08,$aa,$0b,$13,$c0,$a6,$0b,$01,$c0,$3f,$c0
  db    $a6,$0b,$01,$c0,$01,$60,$0f,$40,$d1,$a6,$01,$70,$cc,$0a,$a6,$0b
  db    $7f,$ad,$79,$ad,$ef,$0f,$c1,$22,$01,$76,$cc,$0a,$7f,$ad,$71,$ad
  db    $c8,$08,$d0,$0b,$e1,$12,$d9,$cf,$3b,$36,$01,$c0,$11,$6c,$8c,$09
  db    $05,$40,$0d,$c0,$01,$12,$5f,$c0,$c1,$12,$c8,$14,$22,$0b,$7b,$ad
  db    $01,$60,$05,$40,$06,$0c,$03,$00,$01,$20,$01,$70,$f8,$0b,$a6,$0b
  db    $01,$c0,$06,$0c,$a9,$0f,$01,$60,$52,$09,$07,$40,$59,$c0,$a6,$0b
  db    $e1,$63,$06,$0c,$99,$0f,$01,$60,$f4,$08,$01,$12,$ee,$08,$01,$c0
  db    $61,$a6,$01,$50,$fa,$08,$aa,$0b,$19,$6c,$48,$09,$d1,$a6,$13,$7c
  db    $48,$09,$c2,$08,$3e,$09,$4d,$40,$0f,$6c,$48,$09,$d1,$a6,$01,$70
  db    $fd,$c0,$48,$09,$c2,$08,$1b,$40,$01,$20,$fc,$08,$13,$40,$fc,$08
  db    $01,$80,$fa,$08,$0f,$c0,$9c,$0b,$3f,$c0,$9c,$0b,$0f,$c0,$9c,$0b
  db    $21,$00,$fc,$08,$a1,$76,$7a,$09,$17,$40,$01,$60,$9c,$0b,$d1,$a6
  db    $01,$70,$fc,$08,$01,$12,$c8,$09,$fc,$08,$01,$e0,$fa,$08,$03,$00
  db    $01,$20,$a3,$0f,$01,$2f,$fc,$08,$25,$0f,$a8,$08,$a6,$08,$3c,$0c
  db    $f6,$08,$01,$c0,$f0,$08,$f6,$08,$bc,$08,$cc,$0a,$01,$c0,$f6,$08
  db    $07,$40,$f6,$08,$01,$80,$f4,$08,$01,$c0,$ff,$ac,$f9,$ec,$01,$fc
  db    $ff,$ac,$01,$80,$f9,$cf,$01,$fc,$01,$60,$cc,$0a,$0d,$c0,$31,$36
  db    $eb,$12,$2d,$b7,$01,$60,$cc,$0a,$0d,$6c,$3b,$36,$01,$d7,$ba,$09
  db    $ba,$09,$ba,$09,$e1,$12,$c1,$12,$12,$09,$de,$08,$f7,$cf,$0b,$40
  db    $0c,$09,$ef,$cf,$73,$ab,$df,$cf,$05,$00,$61,$26,$01,$50,$01,$c0
  db    $12,$09,$6b,$6a,$ff,$cf,$f9,$ec,$f6,$0c,$01,$70,$cc,$0c,$05,$40
  db    $df,$fc,$01,$c0,$01,$70,$f6,$0c,$c1,$ee,$4e,$08,$14,$09,$e1,$cf
  db    $a1,$12,$21,$b7,$4e,$08,$0e,$0d,$13,$0c,$a8,$08,$a4,$08,$00,$00
  db    $d4,$08,$38,$0d,$c1,$12,$d4,$08,$01,$12,$d2,$08,$01,$c0,$d4,$08
  db    $73,$a9,$e1,$cf,$f1,$0f,$d4,$08,$c8,$09,$df,$cf,$e9,$0f,$d9,$ec
  db    $3d,$36,$51,$66,$e2,$08,$3c,$0d,$df,$cf,$31,$36,$05,$40,$d3,$c1
  db    $52,$0d,$01,$c0,$d4,$08,$e2,$08,$df,$cf,$4a,$0d,$e3,$cf,$e8,$08
  db    $01,$c0,$e3,$6c,$48,$09,$09,$40,$01,$20,$4e,$08,$00,$10,$01,$c0
  db    $e1,$6c,$48,$09,$07,$40,$01,$20,$ff,$c1,$01,$c0,$df,$cf,$48,$09
  db    $05,$40,$1f,$c0,$03,$00,$df,$cf,$01,$c0,$e4,$08,$3e,$09,$03,$40
  db    $70,$0d,$ea,$08,$3e,$09,$0b,$40,$df,$6c,$31,$36,$05,$40,$5e,$0d
  db    $70,$0d,$01,$60,$ea,$08,$7e,$0d,$16,$0b,$e4,$08,$73,$ab,$c2,$08
  db    $e4,$08,$73,$a9,$ea,$08,$01,$80,$e8,$08,$e5,$6c,$48,$09,$d1,$a6
  db    $0f,$7c,$48,$09,$c2,$08,$ea,$08,$52,$09,$c2,$08,$71,$ad,$17,$c0
  db    $48,$09,$c2,$08,$03,$40,$5e,$0d,$01,$c0,$5e,$0d,$64,$13,$4f,$0f
  db    $0b,$c0,$a6,$0d,$0b,$c0,$a6,$0d,$09,$c0,$9f,$0f,$01,$60,$3e,$09
  db    $07,$40,$01,$20,$fc,$0d,$01,$c0,$01,$6e,$3e,$09,$19,$40,$e4,$08
  db    $3e,$09,$ea,$08,$e3,$cf,$48,$09,$c2,$08,$0b,$40,$01,$20,$fc,$0d
  db    $0f,$c0,$a6,$0d,$01,$c0,$4e,$08,$4e,$08,$f6,$0d,$11,$0f,$e4,$08
  db    $3e,$09,$03,$40,$70,$0d,$11,$6c,$7a,$09,$05,$40,$e1,$cf,$03,$00
  db    $df,$cf,$ea,$08,$71,$ad,$7a,$09,$05,$40,$5e,$0d,$70,$0d,$19,$6c
  db    $7a,$09,$07,$40,$19,$c0,$bc,$08,$05,$00,$17,$c0,$bc,$08,$ea,$08
  db    $7e,$0d,$01,$6a,$ba,$09,$01,$80,$37,$36,$71,$12,$17,$c0,$16,$0b
  db    $c2,$08,$e4,$08,$73,$ab,$c2,$08,$e4,$08,$73,$a9,$d5,$0e,$01,$a0
  db    $ba,$09,$01,$70,$7e,$0d,$ba,$09,$c8,$08,$ba,$09,$f5,$cf,$05,$40
  db    $01,$20,$03,$00,$bc,$08,$01,$60,$52,$09,$05,$40,$19,$c0,$03,$00
  db    $17,$c0,$01,$12,$3a,$0e,$01,$c0,$01,$a6,$17,$c0,$48,$09,$13,$40
  db    $01,$26,$09,$40,$01,$67,$8a,$0e,$df,$cf,$05,$00,$01,$72,$e1,$cf
  db    $01,$c0,$61,$72,$07,$40,$a6,$0d,$51,$66,$03,$00,$df,$2c,$01,$c0
  db    $73,$ad,$df,$6c,$48,$09,$05,$40,$61,$26,$01,$50,$01,$c0,$01,$80
  db    $4e,$08,$00,$10,$22,$0b,$e3,$cf,$b4,$0e,$32,$09,$05,$40,$dc,$0e
  db    $01,$c0,$ff,$c1,$22,$0b,$e1,$cf,$b4,$0e,$32,$09,$05,$40,$dc,$0e
  db    $01,$c0,$1f,$c0,$22,$0b,$df,$cf,$b4,$0e,$32,$09,$05,$40,$dc,$0e
  db    $01,$c0,$17,$6c,$48,$09,$05,$40,$e1,$2c,$01,$c0,$01,$60,$05,$40
  db    $a6,$0d,$03,$00,$01,$20,$5d,$66,$b1,$6a,$01,$72,$ea,$0e,$71,$ad
  db    $e1,$cf,$a1,$12,$01,$d7,$e1,$cf,$48,$09,$ed,$4f,$01,$2c,$01,$60
  db    $4e,$08,$00,$08,$01,$12,$4e,$08,$00,$10,$f5,$cf,$2b,$0b,$4e,$08
  db    $fe,$0f,$3f,$36,$d1,$a6,$b1,$7a,$01,$72,$4e,$08,$00,$f0,$31,$36
  db    $61,$12,$df,$cf,$48,$09,$07,$40,$01,$20,$4e,$08,$01,$62,$7b,$ad
  db    $2d,$97,$5e,$0d,$b1,$6a,$01,$72,$df,$cf,$31,$36,$13,$40,$d4,$08
  db    $d1,$a6,$01,$70,$bc,$08,$e1,$cf,$bc,$08,$4a,$0f,$5a,$0f,$01,$c0
  db    $3c,$0d,$7b,$ad,$2d,$97,$5e,$0d,$71,$ad,$d4,$08,$e1,$cf,$01,$12
  db    $bc,$08,$4a,$0f,$4e,$08,$fe,$0f,$31,$36,$c2,$08,$df,$cf,$c2,$08
  db    $8d,$0d,$5e,$0d,$d4,$08,$4e,$08,$01,$40,$83,$0d,$1b,$c0,$a6,$0d
  db    $5e,$0d,$d4,$08,$4e,$08,$01,$80,$75,$0d,$5e,$0d,$d4,$08,$51,$66
  db    $6d,$0d,$5e,$0d,$d4,$08,$df,$cf,$4a,$0d,$71,$ad,$7e,$0f,$01,$c0
  db    $5e,$0d,$d4,$08,$01,$c0,$5e,$0d,$d4,$08,$df,$cf,$4a,$0d,$d4,$08
  db    $7d,$ad,$4e,$08,$00,$40,$9f,$0f,$7e,$0f,$4e,$08,$00,$80,$97,$0f
  db    $51,$66,$93,$0f,$5d,$66,$4e,$08,$56,$08,$e1,$cf,$01,$12,$34,$0f
  db    $09,$c0,$a6,$0d,$5e,$0d,$4e,$08,$03,$40,$4a,$0d,$d4,$08,$df,$cf
  db    $4a,$0d,$e1,$cf,$75,$0d,$ab,$0f,$e1,$cf,$a6,$0d,$32,$09,$05,$40
  db    $7e,$0f,$f9,$0f,$01,$c0,$5e,$0d,$d4,$08,$4e,$08,$01,$40,$4a,$0d
  db    $7d,$ad,$51,$66,$a2,$0f,$7e,$0f,$01,$c0,$4e,$08,$9e,$08,$e1,$cf
  db    $01,$12,$34,$0f,$5e,$0d,$d4,$08,$01,$c0,$4e,$08,$6e,$0b,$f6,$0d
  db    $4e,$08,$00,$40,$31,$0f,$01,$a0,$d4,$08,$51,$66,$52,$0d,$ac,$0c
  db    $0b,$40,$b0,$0c,$a1,$76,$48,$09,$3e,$09,$03,$00,$51,$66,$09,$40
  db    $b0,$0c,$52,$0d,$ba,$0c,$e7,$0f,$ba,$0c,$d4,$08,$d1,$a6,$01,$70
  db    $bc,$08,$01,$80,$71,$ad,$c8,$09,$62,$0d,$c1,$72,$4e,$08,$e4,$0b
  db    $f6,$0d,$43,$c0,$72,$10,$01,$c0,$ac,$0c,$0b,$40,$b0,$0c,$51,$c0
  db    $48,$09,$3e,$09,$03,$00,$51,$66,$05,$40,$ba,$0c,$eb,$0f,$ef,$0b
  db    $4e,$08,$b4,$10,$50,$08,$01,$c0,$51,$66,$f4,$08,$01,$c0,$4e,$08
  db    $d4,$10,$50,$08,$01,$c0,$17,$c0,$c1,$0c,$de,$08,$d4,$0c,$0b,$0d
  db    $08,$0e,$01,$c0,$5e,$0d,$62,$0d,$3c,$0d,$c4,$0a,$01,$20,$94,$0a
  db    $1c,$11,$16,$11,$d4,$09,$ca,$0a,$01,$e0,$d8,$08,$d1,$a6,$01,$70
  db    $bc,$08,$a1,$6a,$01,$d7,$ed,$cf,$01,$7c,$d8,$08,$05,$ac,$01,$7c
  db    $1f,$c0,$de,$08,$f6,$0a,$01,$c0,$b1,$7a,$c1,$72,$5e,$0d,$d4,$08
  db    $00,$09,$de,$08,$06,$09,$01,$c0,$28,$11,$f0,$10,$d3,$0b,$c4,$0a
  db    $d1,$2a,$01,$70,$de,$08,$01,$80,$01,$60,$dc,$08,$c8,$09,$fa,$10
  db    $0f,$c0,$de,$08,$f6,$0a,$01,$c0,$28,$11,$62,$0d,$3c,$0d,$3a,$11
  db    $af,$0b,$0e,$09,$01,$60,$cc,$0a,$0d,$c0,$31,$36,$01,$12,$e3,$cf
  db    $01,$12,$cc,$0a,$01,$c0,$28,$11,$62,$0d,$3c,$0d,$93,$0b,$df,$cf
  db    $d7,$0f,$e1,$cf,$d3,$0f,$17,$c0,$a6,$0d,$6d,$0b,$28,$11,$f0,$10
  db    $4e,$08,$b2,$08,$65,$0c,$01,$70,$de,$08,$d4,$0c,$38,$0d,$bc,$08
  db    $73,$a9,$01,$c0,$4e,$08,$92,$11,$51,$0c,$c4,$0a,$f6,$0c,$d9,$08
  db    $a6,$11,$08,$0e,$01,$c0,$2d,$61,$21,$61,$21,$61,$2d,$71,$73,$ab
  db    $01,$ac,$b8,$11,$01,$02,$03,$04,$05,$06,$07,$08,$09,$0a,$00,$00
  db    $00,$00,$00,$00,$00,$0b,$0c,$0d,$0e,$0f,$10,$11,$12,$13,$14,$15
  db    $16,$17,$18,$19,$1a,$1b,$1c,$1d,$1e,$1f,$20,$21,$22,$23,$24,$00
  db    $00,$00,$00,$00,$00,$25,$26,$27,$28,$29,$2a,$2b,$2c,$2d,$2e,$2f
  db    $30,$31,$32,$33,$34,$35,$36,$37,$38,$39,$3a,$3b,$3c,$3d,$3e,$ea
  db    $01,$60,$7f,$c1,$f5,$cf,$19,$40,$9a,$0a,$30,$00,$7b,$00,$0d,$40
  db    $5f,$c0,$bc,$08,$be,$11,$cc,$0a,$01,$80,$01,$c0,$db,$2c,$01,$c0
  db    $03,$c1,$bc,$08,$01,$c0,$f1,$ff,$f1,$7e,$01,$fc,$c8,$14,$dd,$cd
  db    $31,$36,$07,$40,$71,$ad,$06,$0b,$c1,$12,$01,$60,$0c,$12,$01,$60
  db    $c8,$14,$f5,$cf,$07,$40,$73,$ad,$40,$12,$01,$c0,$01,$26,$45,$c0
  db    $48,$09,$07,$40,$01,$20,$bc,$14,$5d,$66,$47,$c0,$48,$09,$07,$40
  db    $01,$20,$d4,$14,$5d,$66,$32,$12,$01,$c0,$62,$0b,$cc,$09,$bd,$0f
  db    $01,$60,$3e,$09,$03,$40,$01,$ec,$71,$ad,$f1,$cf,$5b,$66,$01,$d7
  db    $76,$12,$01,$60,$03,$40,$5d,$66,$ef,$cf,$01,$80,$cc,$0a,$45,$6c
  db    $48,$09,$71,$ad,$47,$c0,$48,$09,$c2,$08,$ed,$63,$fc,$0a,$dc,$14
  db    $01,$60,$1b,$40,$d1,$a6,$01,$70,$cc,$0a,$59,$c0,$48,$09,$0f,$40
  db    $01,$80,$7f,$ad,$71,$ad,$7c,$12,$77,$ad,$a1,$3e,$c1,$d7,$7c,$12
  db    $01,$c0,$f0,$0a,$a8,$12,$86,$0a,$01,$c0,$f0,$0a,$a8,$12,$86,$0a
  db    $08,$0e,$01,$c0,$b6,$11,$ce,$12,$50,$08,$d6,$12,$f6,$0d,$01,$70
  db    $f4,$08,$01,$70,$ee,$08,$01,$c0,$f0,$08,$01,$a0,$f6,$08,$01,$a0
  db    $4e,$08,$ea,$12,$01,$a0,$32,$0c,$c8,$0a,$09,$40,$14,$09,$e0,$12
  db    $ba,$11,$f5,$0f,$01,$2c,$01,$70,$1f,$0c,$01,$70,$86,$0b,$f4,$12
  db    $01,$c0,$28,$11,$f0,$10,$4e,$08,$12,$13,$f6,$0d,$e3,$09,$f0,$10
  db    $4e,$08,$16,$13,$f6,$0d,$75,$c0,$72,$10,$01,$c0,$16,$13,$0a,$43
  db    $41,$4c,$4c,$20,$54,$48,$45,$4e,$20,$ea,$5e,$11,$1f,$6c,$7a,$09
  db    $05,$40,$a6,$0d,$01,$c0,$1f,$c0,$bc,$08,$3a,$0e,$01,$c0,$4e,$08
  db    $46,$13,$db,$0d,$01,$c0,$a8,$08,$a6,$08,$60,$13,$73,$a9,$01,$c0
  db    $25,$6e,$68,$85,$1d,$68,$85,$1e,$68,$85,$1b,$68,$85,$1c,$a0,$00
  db    $b1,$1d,$f0,$3b,$aa,$29,$07,$38,$65,$1d,$85,$17,$a5,$1e,$69,$00
  db    $85,$18,$a4,$20,$88,$b1,$1b,$d1,$17,$d0,$12,$98,$d0,$f6,$a5,$1e
  db    $48,$a5,$1d,$48,$a9,$00,$48,$a9,$01,$48,$4c,$9e,$03,$8a,$4a,$4a
  db    $4a,$18,$65,$17,$85,$1d,$a5,$18,$69,$00,$85,$1e,$4c,$7a,$13,$a5
  db    $1d,$85,$17,$a5,$1e,$85,$18,$a5,$1c,$48,$a5,$1b,$48,$a9,$00,$48
  db    $48,$4c,$9e,$03,$b2,$08,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00,$00
  db    $00,$00,$00,$00,$00,$00,$00,$00,$d0,$13,$73,$a9,$d0,$13,$de,$08
  db    $ff,$c3,$6c,$13,$01,$c0,$71,$ad,$f4,$13,$3e,$09,$05,$40,$67,$22
  db    $01,$5c,$cc,$0a,$ef,$c1,$31,$36,$2f,$c0,$48,$09,$3e,$09,$05,$40
  db    $61,$26,$01,$5c,$ef,$cf,$e1,$cf,$01,$12,$cc,$0a,$48,$09,$01,$c0
  db    $a6,$11,$1b,$09,$88,$11,$01,$60,$4a,$0d,$17,$00,$01,$60,$0f,$40
  db    $c8,$08,$02,$14,$01,$60,$3e,$09,$03,$40,$5e,$0a,$84,$0a,$71,$ad
  db    $4a,$0d,$e9,$8f,$01,$20,$2c,$14,$92,$11,$62,$0d,$01,$b0,$05,$00
  db    $01,$b0,$4a,$0d,$fb,$8f,$01,$20,$3c,$0d,$74,$09,$f6,$10,$2d,$bd
  db    $56,$14,$01,$00,$a4,$08,$4a,$0d,$56,$14,$01,$00,$b2,$08,$4a,$0d
  db    $56,$14,$01,$00,$a6,$08,$4a,$0d,$56,$14,$02,$00,$a8,$08,$a4,$08
  db    $4a,$0d,$56,$14,$02,$00,$a8,$08,$a6,$08,$4a,$0d,$56,$14,$02,$00
  db    $ac,$08,$a6,$08,$4a,$0d,$56,$14,$03,$00,$b0,$08,$a8,$08,$a4,$08
  db    $4a,$0d,$56,$14,$03,$00,$b0,$08,$a8,$08,$a6,$08,$4a,$0d,$01,$bf
  db    $01,$80,$01,$80,$fd,$c1,$3f,$36,$01,$e0,$a8,$08,$a4,$08,$0a,$00
  db    $56,$14,$01,$00,$ba,$14,$4a,$0d,$ba,$14,$10,$00,$ba,$14,$0a,$00
  db    $c8,$14,$01,$da,$f3,$cf,$01,$70,$c6,$14,$01,$c0,$51,$66,$a1,$ad
  db    $71,$d7,$32,$09,$0d,$40,$01,$a0,$2a,$09,$c8,$09,$79,$6e,$ed,$cf
  db    $01,$c0,$c1,$22,$d4,$08,$d1,$a6,$01,$70,$e8,$14,$39,$08,$d4,$08
  db    $e1,$cf,$bc,$08,$50,$08,$d4,$08,$bc,$08,$e9,$0f,$c4,$0a,$f6,$0c
  db    $84,$0a,$77,$ad,$01,$12,$bc,$08,$01,$c0,$df,$cf,$18,$15,$32,$09
  db    $03,$40,$50,$08,$01,$c0,$e1,$cf,$18,$15,$32,$09,$03,$40,$50,$08
  db    $01,$c0,$df,$cf,$18,$15,$32,$09,$03,$40,$f6,$0d,$01,$c0,$e1,$cf
  db    $18,$15,$32,$09,$03,$40,$f6,$0d,$01,$c0,$a6,$11,$e1,$cf,$a1,$12
  db    $2d,$97,$a6,$11,$e1,$cf,$01,$12,$08,$0e,$4e,$08,$68,$13,$8b,$08
  db    $4e,$08,$08,$f0,$92,$04,$3e,$09,$01,$c0,$4e,$08,$0c,$f0,$92,$04
  db    $01,$c0,$4e,$08,$14,$f0,$92,$04,$3e,$09,$01,$c0,$d0,$13,$e1,$cf
  db    $a1,$12,$21,$97,$d0,$13,$73,$a9,$d0,$13,$4e,$08,$18,$f0,$92,$04
  db    $01,$2c,$ac,$0a,$9f,$c0,$d4,$0a,$7e,$15,$3e,$09,$68,$0a,$07,$6e
  db    $6f,$20,$66,$69,$6c,$65,$88,$15,$51,$66,$7e,$15,$01,$2c,$ac,$0a
  db    $9f,$c0,$d4,$0a,$6c,$15,$3e,$09,$68,$0a,$07,$6e,$6f,$20,$66,$69
  db    $6c,$65,$d4,$08,$4e,$08,$10,$f0,$92,$04,$01,$20,$d4,$08,$e1,$cf
  db    $01,$12,$d4,$08,$73,$ab,$23,$0b,$ac,$0a,$9f,$c0,$d4,$0a,$6c,$15
  db    $3e,$09,$68,$0a,$07,$6e,$6f,$20,$66,$69,$6c,$65,$ff,$c3,$ff,$c1
  db    $76,$15,$01,$6e,$05,$40,$f4,$12,$f3,$0f,$67,$22,$01,$50,$f4,$08
  db    $01,$c0,$de,$08,$01,$60,$cc,$0a,$15,$40,$01,$66,$cc,$0a,$0d,$c0
  db    $3b,$36,$eb,$d7,$01,$d7,$d0,$0b,$ca,$0b,$e0,$0c,$e7,$0f,$01,$20
  db    $c4,$0b,$01,$c0,$e4,$0b,$03,$20,$4f,$6b,$c4,$0b,$e4,$0b,$04,$56
  db    $4d,$3e,$20,$ea,$01,$c0,$a8,$08,$a6,$08,$30,$16,$5e,$0d,$d8,$14
  db    $f4,$0c,$51,$66,$6c,$15,$01,$2c,$a8,$08,$a6,$08,$48,$16,$56,$16
  db    $ff,$c3,$ff,$c1,$a8,$0c,$f4,$12,$44,$16,$f5,$0f,$01,$c0,$f4,$0c
  db    $d4,$08,$e1,$cf,$01,$12,$d4,$08,$73,$ab,$06,$11,$e4,$0b,$1f,$4e
  db    $49,$42,$46,$4f,$52,$54,$48,$20,$6f,$6e,$20,$4e,$56,$4d,$20,$28
  db    $31,$36,$20,$6e,$69,$62,$62,$6c,$65,$20,$6f,$70,$73,$29,$c4,$0b
  db    $bd,$0f,$5e,$0d,$4e,$08,$25,$6e,$4a,$0d,$f4,$0c,$01,$c0,$ca,$0b
  db    $f0,$0a,$d0,$0b,$ca,$0b,$d0,$0b,$c4,$0b,$e4,$0b,$04,$56,$4d,$3e
  db    $20,$ea,$01,$c0,$22,$09,$16,$28,$45,$52,$52,$56,$29,$aa,$16,$14
  db    $42,$49,$4f,$53,$92,$04,$16,$43,$4f,$44,$45,$3e,$60,$9e,$16,$14
  db    $43,$4f,$4c,$44,$6a,$16,$15,$46,$4f,$52,$54,$48,$5a,$16,$15,$56
  db    $49,$4e,$49,$54,$56,$16,$16,$28,$49,$4e,$49,$54,$29,$48,$16,$13
  db    $56,$4f,$4b,$44,$16,$12,$4f,$4b,$30,$16,$15,$57,$4f,$52,$44,$53
  db    $0e,$16,$17,$49,$4e,$43,$4c,$55,$44,$45,$ea,$15,$14,$4c,$4f,$41
  db    $44,$e4,$15,$15,$49,$4e,$43,$4c,$56,$c0,$15,$15,$4c,$4f,$41,$44
  db    $56,$ba,$15,$14,$53,$41,$56,$45,$9e,$15,$16,$46,$57,$52,$49,$54
  db    $45,$88,$15,$17,$46,$43,$52,$45,$41,$54,$45,$7e,$15,$17,$46,$41
  db    $43,$43,$45,$50,$54,$76,$15,$15,$46,$4f,$50,$45,$4e,$6c,$15,$13
  db    $49,$53,$60,$5e,$15,$12,$49,$53,$56,$15,$13,$41,$54,$60,$4a,$15
  db    $13,$54,$4f,$60,$3e,$15,$12,$41,$54,$32,$15,$12,$54,$4f,$26,$15
  db    $12,$4d,$54,$18,$15,$14,$41,$52,$59,$2c,$0a,$15,$15,$43,$4c,$41
  db    $52,$59,$00,$15,$14,$46,$49,$4c,$4c,$ea,$14,$15,$45,$52,$41,$53
  db    $45,$e8,$14,$16,$28,$42,$41,$53,$45,$29,$dc,$14,$17,$44,$45,$43
  db    $49,$4d,$41,$4c,$d8,$14,$13,$48,$45,$58,$d4,$14,$15,$42,$41,$53
  db    $45,$44,$cc,$14,$14,$42,$41,$53,$45,$c8,$14,$15,$42,$41,$53,$45
  db    $21,$bc,$14,$15,$56,$51,$55,$41,$4e,$ae,$14,$14,$51,$55,$41,$4e
  db    $a2,$14,$15,$50,$4f,$49,$4e,$54,$98,$14,$16,$56,$45,$43,$54,$4f
  db    $52,$8e,$14,$15,$56,$41,$4c,$55,$45,$84,$14,$15,$44,$45,$46,$45
  db    $52,$7c,$14,$13,$56,$41,$52,$74,$14,$15,$43,$4f,$4e,$53,$54,$6c
  db    $14,$17,$43,$52,$45,$41,$54,$4f,$52,$30,$14,$12,$2c,$27,$2c,$14
  db    $14,$4d,$54,$44,$3f,$02,$14,$13,$3f,$58,$54,$f4,$13,$16,$54,$41
  db    $52,$47,$45,$54,$d0,$13,$17,$28,$46,$49,$4e,$44,$58,$29,$6c,$13
  db    $13,$58,$4c,$54,$64,$13,$14,$4e,$4f,$4f,$50,$60,$13,$1b,$2d,$2f
  db    $60,$46,$13,$1f,$1c,$21,$52,$2d,$60,$46,$13,$1e,$1b,$2b,$2a,$60
  db    $46,$13,$1d,$1d,$43,$40,$52,$2b,$60,$46,$13,$1c,$1d,$43,$21,$52
  db    $2b,$60,$46,$13,$1b,$1a,$4b,$60,$46,$13,$1a,$1d,$43,$21,$52,$2d
  db    $60,$46,$13,$19,$1f,$28,$46,$49,$4e,$44,$29,$60,$46,$13,$18,$1b
  db    $55,$3c,$60,$46,$13,$17,$1b,$45,$58,$60,$46,$13,$16,$1b,$41,$21
  db    $60,$46,$13,$15,$1b,$41,$40,$60,$46,$13,$14,$1e,$43,$4d,$4f,$56
  db    $45,$60,$46,$13,$13,$1f,$43,$4d,$4f,$56,$45,$3e,$60,$46,$13,$12
  db    $1e,$28,$4d,$45,$4d,$3d,$60,$46,$13,$11,$1f,$28,$50,$41,$52,$53
  db    $29,$60,$46,$13,$10,$1e,$52,$44,$52,$4f,$50,$60,$46,$13,$0f,$1b
  db    $31,$2b,$60,$46,$13,$0e,$1b,$58,$52,$60,$46,$13,$0d,$1b,$28,$58
  db    $60,$46,$13,$0c,$1c,$40,$52,$2b,$60,$46,$13,$0b,$1b,$3e,$52,$60
  db    $46,$13,$0a,$1c,$21,$52,$2b,$60,$46,$13,$09,$1d,$28,$49,$46,$2d
  db    $60,$46,$13,$08,$1b,$52,$3e,$60,$46,$13,$07,$1c,$44,$55,$50,$60
  db    $46,$13,$06,$1c,$58,$4f,$52,$60,$46,$13,$05,$1c,$28,$49,$46,$60
  db    $46,$13,$04,$1d,$4e,$41,$4e,$44,$60,$46,$13,$03,$1d,$44,$52,$4f
  db    $50,$60,$46,$13,$02,$1c,$2b,$32,$2f,$60,$46,$13,$01,$1b,$28,$3e
  db    $60,$46,$13,$00,$16,$4f,$50,$43,$4f,$44,$45,$5a,$13,$13,$28,$4f
  db    $50,$46,$13,$16,$54,$57,$49,$43,$45,$60,$38,$13,$12,$4d,$3a,$2a
  db    $13,$12,$4e,$3a,$1e,$13,$15,$44,$4f,$54,$58,$54,$16,$13,$15,$44
  db    $4f,$4e,$49,$42,$12,$13,$16,$28,$45,$56,$41,$4c,$29,$04,$13,$14
  db    $45,$56,$41,$4c,$f4,$12,$16,$4e,$55,$4d,$42,$45,$52,$a8,$12,$14
  db    $3e,$44,$49,$47,$0c,$12,$15,$40,$45,$58,$45,$43,$ba,$11,$15,$28
  db    $42,$41,$52,$59,$b8,$11,$15,$28,$57,$41,$52,$59,$b6,$11,$15,$28
  db    $4c,$41,$52,$59,$b4,$11,$15,$43,$45,$4c,$4c,$53,$b2,$11,$14,$5b
  db    $27,$5d,$60,$ac,$11,$11,$27,$a6,$11,$16,$44,$4f,$45,$53,$3e,$60
  db    $a0,$11,$17,$28,$44,$4f,$45,$53,$3e,$29,$92,$11,$16,$43,$52,$45
  db    $41,$54,$45,$88,$11,$12,$3b,$60,$82,$11,$15,$4d,$54,$44,$32,$3a
  db    $7e,$11,$15,$4d,$54,$44,$31,$3a,$7a,$11,$14,$4d,$54,$44,$3a,$34
  db    $11,$14,$4d,$54,$44,$3e,$72,$11,$14,$4d,$54,$44,$40,$5e,$11,$14
  db    $4d,$54,$44,$4e,$54,$11,$12,$3d,$4d,$3a,$11,$11,$3a,$34,$11,$15
  db    $53,$41,$56,$45,$48,$28,$11,$15,$44,$4f,$43,$4f,$4e,$24,$11,$12
  db    $21,$2d,$18,$11,$15,$3e,$44,$49,$43,$54,$16,$11,$14,$3e,$4d,$45
  db    $4d,$08,$11,$13,$53,$3e,$54,$06,$11,$14,$4c,$22,$3e,$54,$02,$11
  db    $14,$28,$3d,$3a,$29,$fa,$10,$12,$3d,$3a,$f6,$10,$12,$3d,$48,$f0
  db    $10,$12,$3a,$60,$f0,$10,$17,$4c,$49,$54,$45,$52,$41,$60,$ec,$10
  db    $17,$52,$45,$43,$55,$52,$53,$60,$e6,$10,$15,$45,$58,$49,$54,$60
  db    $e2,$10,$12,$5c,$60,$da,$10,$11,$5c,$d4,$10,$12,$28,$60,$cc,$10
  db    $11,$28,$b4,$10,$13,$2e,$22,$60,$a8,$10,$14,$2c,$53,$54,$52,$72
  db    $10,$15,$4c,$4f,$4f,$50,$60,$66,$10,$13,$44,$4f,$60,$56,$10,$17
  db    $52,$45,$50,$45,$41,$54,$60,$4e,$10,$16,$57,$48,$49,$4c,$45,$60
  db    $42,$10,$16,$43,$41,$53,$45,$3b,$60,$34,$10,$16,$45,$4e,$44,$4f
  db    $46,$60,$32,$10,$13,$4f,$46,$60,$12,$10,$15,$43,$41,$53,$45,$60
  db    $10,$10,$16,$41,$47,$41,$49,$4e,$60,$0c,$10,$16,$4e,$45,$58,$54
  db    $2d,$60,$04,$10,$16,$55,$4e,$54,$49,$4c,$60,$fe,$0f,$15,$46,$4f
  db    $52,$2d,$60,$f2,$0f,$16,$42,$45,$47,$49,$4e,$60,$ec,$0f,$15,$45
  db    $4c,$53,$45,$60,$de,$0f,$15,$43,$41,$4c,$4c,$60,$d6,$0f,$14,$2d
  db    $49,$46,$60,$c8,$0f,$13,$49,$46,$60,$be,$0f,$13,$3c,$42,$52,$a2
  db    $0f,$15,$53,$57,$41,$50,$21,$9e,$0f,$15,$54,$48,$45,$4e,$60,$7e
  db    $0f,$14,$3f,$46,$41,$52,$4a,$0f,$17,$49,$4e,$4c,$49,$4e,$45,$2c
  db    $34,$0f,$14,$45,$53,$43,$2c,$3a,$0e,$14,$4c,$49,$54,$2c,$08,$0e
  db    $15,$43,$41,$4c,$4c,$2c,$f6,$0d,$13,$4f,$50,$2c,$a6,$0d,$15,$41
  db    $4c,$49,$47,$4e,$62,$0d,$15,$43,$4c,$4f,$53,$45,$5e,$0d,$17,$41
  db    $4c,$49,$47,$4e,$45,$44,$5a,$0d,$12,$43,$2c,$52,$0d,$11,$2c,$4a
  db    $0d,$15,$41,$4c,$4c,$4f,$54,$42,$0d,$14,$48,$45,$52,$45,$3c,$0d
  db    $14,$48,$4f,$46,$53,$38,$0d,$17,$43,$4f,$4d,$50,$49,$4c,$49,$26
  db    $0d,$15,$46,$49,$4e,$44,$43,$0e,$0d,$12,$3e,$2c,$0c,$0d,$14,$46
  db    $49,$4e,$44,$f6,$0c,$13,$2c,$3c,$60,$f4,$0c,$15,$4e,$45,$58,$54
  db    $45,$e0,$0c,$13,$3e,$58,$54,$d4,$0c,$14,$44,$45,$43,$42,$cc,$0c
  db    $14,$49,$4e,$43,$42,$c6,$0c,$13,$2b,$49,$4e,$ba,$0c,$12,$43,$48
  db    $b0,$0c,$14,$4d,$4f,$52,$45,$ac,$0c,$16,$41,$43,$43,$45,$50,$54
  db    $a8,$0c,$14,$41,$43,$43,$45,$3c,$0c,$14,$3e,$54,$49,$42,$32,$0c
  db    $11,$2e,$22,$0c,$12,$55,$2e,$1e,$0c,$14,$55,$44,$4f,$54,$06,$0c
  db    $17,$44,$49,$47,$49,$54,$3e,$43,$f8,$0b,$14,$28,$2e,$22,$29,$e4
  db    $0b,$14,$54,$59,$50,$45,$d0,$0b,$15,$53,$50,$41,$43,$45,$ca,$0b
  db    $12,$43,$52,$c4,$0b,$13,$4b,$45,$59,$c0,$0b,$14,$42,$4b,$45,$59
  db    $aa,$0b,$14,$45,$4d,$49,$54,$a6,$0b,$15,$42,$45,$4d,$49,$54,$9c
  db    $0b,$15,$4d,$4f,$56,$45,$57,$96,$0b,$15,$4d,$45,$4d,$43,$3d,$90
  db    $0b,$15,$4d,$45,$4d,$57,$3d,$8e,$0b,$15,$43,$4f,$55,$4e,$54,$86
  db    $0b,$16,$28,$4c,$4f,$4f,$50,$29,$6e,$0b,$16,$54,$49,$4d,$45,$53
  db    $7c,$62,$0b,$15,$54,$49,$4d,$45,$53,$60,$0b,$13,$4d,$4f,$44,$5c
  db    $0b,$11,$2f,$56,$0b,$14,$2f,$4d,$4f,$44,$28,$0b,$15,$55,$2f,$4d
  db    $4f,$44,$22,$0b,$16,$55,$4d,$2f,$4d,$4f,$44,$1a,$0b,$11,$2a,$16
  db    $0b,$13,$55,$4d,$2a,$0c,$0b,$12,$42,$2a,$06,$0b,$13,$28,$41,$29
  db    $fc,$0a,$13,$2b,$43,$21,$f6,$0a,$14,$54,$4f,$4b,$4e,$f0,$0a,$12
  db    $21,$2b,$ee,$0a,$14,$53,$3e,$22,$21,$de,$0a,$15,$50,$41,$52,$53
  db    $3c,$d4,$0a,$14,$57,$4f,$52,$44,$d2,$0a,$12,$43,$40,$cc,$0a,$15
  db    $44,$55,$50,$43,$40,$ca,$0a,$15,$54,$4f,$4b,$45,$4e,$c8,$0a,$16
  db    $54,$4f,$4b,$45,$4e,$3f,$c4,$0a,$15,$50,$41,$52,$53,$45,$b0,$0a
  db    $12,$42,$4c,$ac,$0a,$16,$57,$49,$54,$48,$49,$4e,$9e,$0a,$16,$28
  db    $3c,$3d,$2e,$3c,$3f,$9c,$0a,$17,$28,$44,$3c,$3d,$2e,$3c,$3f,$9a
  db    $0a,$15,$44,$52,$4f,$50,$7c,$96,$0a,$15,$52,$48,$4f,$4f,$4b,$94
  db    $0a,$15,$3f,$53,$4b,$49,$50,$8c,$0a,$16,$41,$42,$4f,$52,$54,$3f
  db    $86,$0a,$17,$41,$42,$4f,$52,$54,$3f,$5a,$84,$0a,$15,$45,$52,$52
  db    $4f,$52,$72,$0a,$13,$28,$52,$2e,$68,$0a,$14,$55,$4e,$44,$4f,$5e
  db    $0a,$14,$45,$52,$52,$56,$5a,$0a,$14,$54,$42,$55,$46,$d4,$09,$14
  db    $43,$40,$41,$2b,$cc,$09,$12,$43,$21,$c8,$09,$12,$2b,$21,$c0,$09
  db    $13,$55,$32,$2f,$ba,$09,$12,$32,$2a,$b8,$09,$13,$32,$2a,$60,$b6
  db    $09,$13,$4d,$41,$58,$a8,$09,$13,$4d,$49,$4e,$9a,$09,$13,$41,$42
  db    $53,$90,$09,$11,$3e,$8c,$09,$11,$3c,$7a,$09,$11,$21,$9a,$08,$11
  db    $40,$94,$08,$13,$4e,$45,$47,$80,$08,$12,$31,$2d,$76,$09,$12,$32
  db    $2d,$74,$09,$11,$2b,$76,$08,$13,$41,$4e,$44,$72,$08,$16,$49,$4e
  db    $56,$45,$52,$54,$6e,$08,$14,$2d,$52,$4f,$54,$64,$08,$13,$52,$4f
  db    $54,$5e,$08,$14,$4f,$56,$45,$52,$58,$08,$14,$53,$57,$41,$50,$54
  db    $08,$16,$43,$4d,$4f,$56,$45,$3e,$70,$09,$15,$43,$4d,$4f,$56,$45
  db    $6c,$09,$12,$55,$3c,$68,$09,$12,$31,$2b,$66,$09,$13,$2b,$32,$2f
  db    $64,$09,$13,$58,$4f,$52,$62,$09,$14,$4e,$41,$4e,$44,$60,$09,$14
  db    $44,$52,$4f,$50,$5e,$09,$13,$44,$55,$50,$5c,$09,$12,$30,$3c,$52
  db    $09,$12,$3c,$3e,$4c,$09,$11,$3d,$48,$09,$12,$30,$3d,$3e,$09,$16
  db    $4e,$45,$47,$41,$54,$45,$3c,$09,$17,$4e,$45,$47,$41,$54,$45,$60
  db    $3a,$09,$14,$3f,$44,$55,$50,$32,$09,$15,$32,$44,$52,$4f,$50,$30
  db    $09,$16,$32,$44,$52,$4f,$50,$60,$2e,$09,$14,$54,$55,$43,$4b,$2a
  db    $09,$13,$4e,$49,$50,$26,$09,$14,$4e,$49,$50,$60,$24,$09,$14,$54
  db    $4f,$4b,$4c,$20,$09,$14,$54,$4f,$4b,$41,$1a,$09,$15,$46,$4f,$55
  db    $4e,$44,$14,$09,$12,$46,$45,$0e,$09,$17,$53,$41,$56,$45,$4c,$41
  db    $54,$08,$09,$16,$53,$41,$56,$45,$44,$50,$02,$09,$14,$23,$54,$49
  db    $42,$fc,$08,$14,$4c,$54,$49,$42,$f6,$08,$14,$45,$54,$49,$42,$f0
  db    $08,$14,$53,$4c,$4f,$54,$ea,$08,$15,$43,$45,$4c,$4c,$50,$e4,$08
  db    $11,$54,$de,$08,$12,$58,$54,$d8,$08,$11,$48,$d4,$08,$12,$58,$48
  db    $ce,$08,$14,$32,$44,$55,$50,$c8,$08,$12,$4f,$52,$c2,$08,$11,$2d
  db    $bc,$08,$11,$49,$b8,$08,$11,$4a,$b4,$08,$15,$44,$4f,$56,$41,$52
  db    $b2,$08,$1d,$41,$54,$41,$44,$52,$b0,$08,$02,$1f,$53,$45,$54,$50
  db    $4f,$49,$4e,$ac,$08,$01,$1d,$54,$4f,$53,$45,$54,$a8,$08,$01,$16
  db    $54,$4f,$47,$45,$54,$58,$a6,$08,$15,$54,$4f,$47,$45,$54,$a4,$08
  db    $15,$28,$44,$4f,$29,$60,$9e,$08,$12,$21,$60,$98,$08,$12,$40,$60
  db    $92,$08,$17,$52,$32,$53,$4b,$49,$50,$60,$8c,$08,$16,$52,$53,$4b
  db    $49,$50,$60,$88,$08,$17,$52,$32,$44,$52,$4f,$50,$60,$84,$08,$14
  db    $4e,$45,$47,$60,$7e,$08,$13,$31,$2d,$60,$78,$08,$12,$2b,$60,$74
  db    $08,$14,$41,$4e,$44,$60,$70,$08,$17,$49,$4e,$56,$45,$52,$54,$60
  db    $6c,$08,$13,$52,$40,$60,$68,$08,$15,$2d,$52,$4f,$54,$60,$62,$08
  db    $14,$52,$4f,$54,$60,$5c,$08,$15,$4f,$56,$45,$52,$60,$56,$08,$15
  db    $53,$57,$41,$50,$60,$52,$08,$17,$45,$58,$45,$43,$55,$54,$45,$50
  db    $08,$13,$4c,$49,$54,$4e,$08,$00
