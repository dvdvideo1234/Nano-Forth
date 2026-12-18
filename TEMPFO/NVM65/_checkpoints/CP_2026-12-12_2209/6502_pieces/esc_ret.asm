; ---------------------------------------------------------------------------
; n_ret : QRET / escape.  nibi = slot k of the QRET nibble (3,2,1 have a field, 0 has none)
;   GETOFFS = rel_ofst  -> X:A = 2*f  (signed, even)
;   f = 0                         plain return
;   -13 <= f <= 3  (f <> 0)       command: table index = 32 + 2*id   (id = f+13 for f<0, f+12 for f>0)
;   otherwise                     short literal j = f+18 (f<0) or f+1 (f>0), pushed; execution continues
; ---------------------------------------------------------------------------
n_ret:
  ldx   nibi
  beq   rt_plain          ; slot 0: no field
  jsr   rel_ofst          ; GETOFFS: X:A = d = 2*f
  cpx   #$ff
  beq   rt_neg
  cpx   #0
  bne   rt_lit            ; big offset -> literal
  cmp   #0
  beq   rt_plain          ; d = 0 -> plain return
  cmp   #8
  bcs   rt_lit            ; d >= 8 (f >= 4) -> literal
  clc
  adc   #56               ; f = 1..3: index = 32 + d + 24  (ids 13..15)
  bne   rt_cmd            ; always
rt_neg:
  cmp   #$e6              ; d >= -26 ?
  bcc   rt_lit            ; d < -26 -> literal
  clc
  adc   #58               ; f = -13..-1: index = 32 + d + 26  (ids 0..12)
rt_cmd:
  sta   jmp_a+1           ; the extended commands are entries 16..31 of the main table (tblop+32 .. tblop+62)
  lda   #0
  sta   nibi              ; the command ends the cell: its nibdone falls through to next
  jmp   jmp_a             ; the same indirect jump as the nibble dispatch

rt_lit:                   ; X:A = d, literal j = d/2 + 18 (d<0) or d/2 + 1 (d>0)
  sta   tmp
  txa
  cmp   #$80              ; C = sign
  ror   a
  sta   tmpH
  ror   tmp               ; tmpH:tmp = f
  lda   tmpH
  bmi   rt_ln
  clc
  lda   tmp
  adc   #1
  sta   tmp
  bcc   rt_push
  inc   tmpH
  bne   rt_push           ; always
rt_ln:
  clc
  lda   tmp
  adc   #18
  sta   tmp
  bcc   rt_push
  inc   tmpH
rt_push:
  lda   tmpH
  pha
  lda   tmp
  pha
  jmp   next

rt_plain:
  jsr   rpop
  sty   pc_y
  sta   pc_hi
  jmp   next
