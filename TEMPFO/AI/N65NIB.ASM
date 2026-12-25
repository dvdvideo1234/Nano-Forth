;======================================================================
; nano6502.asm  --  nano-forth vm for 6502
;
; implements all 16 nano-forth primitives.
; generic 6502 assembly syntax (dasm / ca65 / xa compatible).
;
; architecture:
;   data stack  : 6502 hardware stack  $0100-$01ff
;                 convention: push hi first, then lo.
;                 pla => lo byte;  second pla => hi byte.
;   return stack: page 0, indexed by x (rsp).
;                 x points to lo byte of tos; x+1 = hi byte.
;                 push: dex dex, sta $00,x (lo), sta $01,x (hi)
;                 pop : lda $00,x (lo), lda $01,x (hi), inx inx
;   y register  : held = 0 across the next loop for (pc_lo),y
;
;======================================================================

;----------------------------------------------------------------------
; zero-page equates
;----------------------------------------------------------------------
nibi    equ  $10    ; nibble index 0-3
pc_y    equ  $11
tmp     equ  $12
rsp_x   equ  $13
pc_lo   equ  $14    ; allways zero
pc_hi   equ  $15
ar_lo   equ  $16
ar_hi   equ  $17
cl_lo   equ  $18
cl_hi   equ  $19


rspbtm  equ  $80    ; circular return stack bottom - 128 bytes


;----------------------------------------------------------------------
; dispatch table tblop at $0300
; 16 entries, each 2 bytes: lo byte then hi byte of primitive address.
; indexed: y = nibble * 2;  lo = $0300,y;  hi = $0301,y
;----------------------------------------------------------------------
        org  $0300

tblop:
        dw    n_jmp              ;  0   jmp
        dw    n_p2div            ;  1   +2/
        dw    n_dup              ;  2   dup
        dw    n_j                ;  3   j
        dw    n_if               ;  4   if
        dw    n_pmul             ;  5   +*
        dw    n_xa               ;  6   xa
        dw    n_xr               ;  7   xr
        dw    n_ifm              ;  8   if-
        dw    n_sdiv             ;  9   -/
        dw    n_push             ; 10   push
        dw    n_rldp           ; 11   @r+
        dw    n_ret              ; 12   ;
        dw    n_nand             ; 13   nand
        dw    n_pop              ; 14   pop
        dw    n_rstp           ; 15   !r+

;       jmp   +2/   dup     j
;       if    +*    xa      xr
;       if-   -/    push    @r+
;       ;     nand  pop     !r+


;----------------------------------------------------------------------
; next -- inner interpreter loop
;
; fetches a 16-bit cell from [pc], advances pc by 2, then:
;   even cell (bit 0 = 0) -> call
;   odd  cell (bit 0 = 1) -> 4-nibble dispatch
;
;----------------------------------------------------------------------

  org   $800

  align 2

;----------------------------------------------------------------------
; init -- one-time setup; falls through to next
;----------------------------------------------------------------------
init:
  ldx   #$0     ; data stack empty (grows down)
  stx   pc_lo
  dex
  txs
  ldx   #$80
  stx   rsp_x   ;return stack empty (grows down / circular)
  lda   >tblop
  sta   jmp_a+2

nano_start:
        jsr to4th               ; 
;======================================================================
; test thread
;======================================================================

loop:   dw   e_dup, $0fff-4

e_dup:  dw   $2001              ; nibble3 = dup (2)
        dw   $c001              ; nibble3 = ;   (12)


nibs:
  sty  pc_y     ;3
  dex           ;2
  stx  cl_lo    ;3
  sta  cl_hi    ;3

  ldx  #3       ;2
nibdispatch:
  stx  nibi     ;3  56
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
  asl a         ;2
dispatch2:
  sta  jmp_a+1   ;3           ; index in table
jmp_a:
  db   #$6c,0,0

phay:
  pha
  tya
  pha
nibdone:
  ldx   nibi
  dex  
  bpl   nibdispatch

next:  
  ldy  pc_y             ; 4  

getw: 
  lda  (pc_lo),y; 5  fetch byte
  tax           ;2
  lsr a           ;2
  iny           ;2                   ; 5  
  lda  (pc_lo),y; 5  fetch byte
  iny           ;2                   ; 5  
  bne  next_tst ; 3  incr sweet16 pc for fetch
  inc  pc_hi            ;   

next_tst:
  bcs  nibs      ; 3   24       ; carry set -> odd -> nibble dispatch

  stx   cl_lo
  pha
  lda  pc_hi
  jsr   rpush
  ldy   cl_lo
  pla
  sta  pc_hi
  jmp  getw

n_rldp:
  ldx   rsp_x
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

n_j:
  ldx   rsp_x
  inx   
  inx   
  bmi   rphj
  ldx   #128
rphj:
  lda  1,x            ; 2nd element hi
  ldy  0,x            ; 2nd element lo
  jmp   phay

n_rstp:
  ldx   rsp_x
  pla
  jsr   stat
  pla
  jsr   stat
  jmp   nibdone

n_xr:
  ldx   rsp_x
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

n_xa:
  ldx   rsp_x
  lda   ar_lo
  ldy   0,x
  sty   ar_lo
  sta   0,x
  lda   ar_hi
  ldy   1,x
  sty   ar_hi
  sta   1,x
  jmp   nibdone

n_ifm:
  ; Първо 1- (16-битов декремент на TOP), после условен преход/обход
  pla                 ; top_lo
  tsx                 ; X сочи под top_hi ($0101,x = top_hi)
  sec
  sbc   #$01          ; lo - 1
  pha                 ; връща новия top_lo, SP остава балансиран
  bcs   _no_decrhi    ; няма заем -> не намалява hi
  dec   $0101,x       ; има заем -> hi - 1
_no_decrhi:
  lda   $0101,x       ; нов top_hi след 1-
  bpl   n_jmp         ; заобикаля блока при >= 0
  jmp   n_skip        ; влиза в блока при < 0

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

n_ret:
  jsr   rpop
  sty  pc_y
  sta  pc_hi
n_skip:
  jmp   next
 
n_nand:
  pla
  tsx
  inx
  inx
  and  $100,x      ;nxt_lo
  eor  #$ff               ; nand lo
  sta  $100,x      ;nxt_lo             ; top_lo = sum lo
  pla
  and  $101,x      ;nxt_hi
  eor  #$ff               ; nand hi
  sta  $101,x      ;nxt_hi
  jmp   nibdone

n_p2div:
  pla
  tsx
  inx
  inx
  clc
  adc  $100,x      ;nxt_lo
  sta  $100,x      ;nxt_lo             ; top_lo = sum lo
  tay
  pla
  adc  $101,x      ;nxt_hi
  sta  $101,x      ;nxt_hi
  ror  a           ;top_hi
  pha
  tya
  ror  a            ;top_lo
  pha
  jmp   nibdone

n_pmul:
  tsx
  inx
  txa
  tay             ; y points top
  inx
  inx             ; x points nxt
  lda  $100,x      ;nxt_lo           
  lsr a
  bcc  pmul_shift         ; c=0 -> nxt was even -> skip add
  clc
  pla
  adc  ar_lo
  pha
  lda  $101,y
  adc  ar_hi
  sta  $101,y
pmul_shift:
  ror  $101,y      ;top_hi
  ror  $100,y      ;top_lo
  ror  $101,x      ;nxt_hi 
  ror  $100,x      ;nxt_lo
  jmp   nibdone

n_sdiv:
    tsx
    inx
    txa
    tay
    inx
    inx
    asl     $0100,x                 ; NXT_LO
    rol     $0101,x                 ; NXT_HI
    rol     $0100,y                 ; TOP_LO
    rol     $0101,y                 ; TOP_HI
    bcs     _DSUB                   
    lda     $0101,y                 ; TOP_HI
    cmp     AR_HI
    bcc     sdiv_done              ; TOP < AREG -> skip
    bne     _DSUB
    lda     $0100,y                 ; TOP_LO
    cmp     AR_LO
    bcc     sdiv_done
_DSUB:
    lda     $0100,y                 ; TOP_LO
    sec
    sbc     AR_LO
    sta     $0100,y
    lda     $0101,y                 ; TOP_HI
    sbc     AR_HI
    sta     $0101,y
    inc     $0100,x                ; NXT_LO
sdiv_done:
  jmp   nibdone

;======================================================================
; helpers
;======================================================================

RPOP:             ; връща  A:Y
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

RPUSH:             ; ПРИЕМА  A:Y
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
inrz    inc  0,x          ;  zero
        bne  inr2           ;incr rx
        inc  1,x
inr2    rts

;----------------------------------------------------------------------
; rel_ofst -- извлича 4-, 8- или 12-битово отместване от CL_LO/CL_HI
;             и го разширява със знак до 16 бита в CL_LO (lo) и CL_HI (hi)
;
; Вход:
;   nibi = 3 -> 12-битово отместване (N2..N0, знак в бит 3 на CL_HI)
;   nibi = 2 ->  8-битово отместване (N1..N0, знак в бит 7 на CL_LO)
;   nibi = 1 ->  4-битово отместване (N0,     знак в бит 3 на CL_LO)
;----------------------------------------------------------------------
rel_ofst:
  cpx   #2
  beq   rel_8
  bcs   rel_12          ; nibi = 3

rel_4:                  ; nibi = 1 -> 4 бита (N0 в CL_LO битове 3..0)
  ldx   #$00
  lda   cl_lo
  and   #$0f            ; пази само N0
  bit   bit3_mask       ; проверява бит 3 (знака на N0)
  beq   rel_4_pos
  ora   #$f0            ; разширява знака в CL_LO
  dex
rel_4_pos:
  rts

rel_8:                  ; nibi = 2 -> 8 бита (N1..N0 в CL_LO)
  ldx   #$00
  lda   cl_lo
  bpl   rel_8_pos       ; бит 7 на CL_LO е знакът
  dex
rel_8_pos
  rts

rel_12:                 ; nibi = 3 -> 12 бита (N2 в CL_HI 3..0, N1..N0 в CL_LO)
  ldy   cl_lo
  lda   cl_hi
  and   #$0f            ; изчиства нибъла на самата инструкция (N3)
  bit   bit3_mask       ; проверява бит 3 на CL_HI (знака на N2)
  beq   rel_12_pos
  ora   #$f0            ; отрицателен -> старшият нибъл става $F
rel_12_pos:
  tax
  tya
  rts

bit3_mask:
  db    $08

to4th:      ; y & pc_hi  is set by call to this address 
  clc
  pla 
  adc #1
  tay
  pla   
  adc #0
  sta  pc_hi
  jmp   getw    ; after exit  y must be even

