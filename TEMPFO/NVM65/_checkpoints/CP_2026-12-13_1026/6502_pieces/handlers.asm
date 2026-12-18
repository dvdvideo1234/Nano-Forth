; ---------------------------------------------------------------------------
; new primary opcode handlers
; ---------------------------------------------------------------------------
n_drop:                   ; QDRP  ( x -- )
  pla
  pla
  jmp   nibdone

n_rdrop:                  ; QRDRP  R: ( x -- )
  jsr   rpop
  jmp   nibdone

n_xor:                    ; QXOR  ( a b -- a^b )
    pla
    tsx
    inx
    inx
    eor     $0100,x                 
    sta     $0100,x                 
    pla
    eor     $0101,x                 
    sta     $0101,x                 
  jmp   nibdone

n_inc1:                   ; Q1P  ( n -- n+1 )
  tsx
    inx
  inc   $100,x
  bne   inc1_e
  inc   $101,x
inc1_e:
  jmp   nibdone

; ---------------------------------------------------------------------------
; extended command handlers (they end with nibdone: n_ret zeroes nibi before the jump)
; ---------------------------------------------------------------------------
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
  tsx
  lda   $104,x
  cmp   $102,x
  bcc   ult_t
  bne   ult_f
  lda   $103,x
  cmp   $101,x
  bcc   ult_t
ult_f:
  lda   #0
  beq   ult_s
ult_t:
  lda   #$ff
ult_s:
  sta   $103,x
  sta   $104,x
  pla
  pla
  jmp   nibdone

x_crlp:                   ; C@R+  ( -- c )   read byte at [R], R + 1
  ldx   rsp_x
  jsr   ldat
  tay
  lda   #0
  jmp   phay

x_crsp:                   ; C!R+  ( c -- )   store byte at [R], R + 1
  ldx   rsp_x
  pla
  jsr   stat
  pla
  jmp   nibdone

x_crsm:                   ; C!R-  ( c -- )   R - 1, then store byte at [R]
  ldx   rsp_x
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
  ldx   rsp_x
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

x_k:                      ; K  ( -- x )   the THURD R-stack element (the old J)
  ldx   rsp_x
  inx
  inx
  bmi   xk_a
  ldx   #128
xk_a:
  inx                     ; FIX   the THURD  
  inx
  bmi   xk_a2
  ldx   #128
xk_a2:
  lda   1,x
  ldy   0,x
  jmp   phay

x_ex:                     ; EX  exchange the program counter (next cell) with the top of the R-stack
  ldx   rsp_x
  lda   pc_hi
  ldy   1,x
  sta   1,x
  sty   pc_hi
  lda   pc_y
  ldy   0,x
  sta   0,x
  sty   pc_y
  jmp   nibdone
