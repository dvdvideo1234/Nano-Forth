skip1:
  sta   tmp
  txa
  lsr a
  lsr a
  lsr a
skip1z:
  sec
  adc   tmp
  adc   ar_lo
  sta   ar_lo
  bcc   skip2
  inc   ar_hi
skip2:
  rts

p_find:
  jsr   _GET3W
skipping?:
  lda   pl
  beq   chk_cmd
  lda   (ar_lo),y
  beq   fnd_no
  tax
  and   #7
  jsr   skip1
  dec   pl
  jmp   skipping?
chk_cmd:
  lda   ph      ;
  cmp   #1      ; carry on ph=0
  bcs   behind_name
  lda   (src_lo),y
  cmp   #8
  bcc   fnd_lp
  jmp   fnd_no

next_beh:
  lda   tmph
  jsr   skip1z
behind_name:
  ldy   #0
  lda   (ar_lo),y
  bne   bn_ok             ; FIX: beq fnd_no was out of branch range
  jmp   fnd_no
bn_ok:
  tax
  and   #7
  sta   tmp
  txa
  lsr a
  lsr a
  lsr a
  sta   tmph
  cmp   ph
  bcc   next_beh

  lda   tmp
  adc   ar_lo
  tay
  lda   ar_hi
  adc   #0
  sta   cl_hi
  sty   cl_lo
  ldy   ph
beh_loop:
  dey
  bmi   beh_ok
  lda   (src_lo),y
  cmp   (cl_lo),y
  beq   beh_loop
  jmp   next_beh
beh_ok:  
  ldy   cl_lo
  ldx   cl_hi
  jmp   push_set

fnd_next:
  txa                   ; FIX: A must be LLL here (the compare loop leaves a character in A)
  and   #7
  jsr   skip1
fnd_lp:
  ldy   #0
  lda   (ar_lo),y
  beq   fnd_no
  tax
  and   #7
  cmp   (src_lo),y
  bne   fnd_next
  tay
fnd_cmp:
  lda   (src_lo),y
  cmp   (ar_lo),y
  bne   fnd_next
  dey
  bne   fnd_cmp

  txa
  and   #7
  sec
  adc   ar_lo
  tay
  lda   ar_hi
  adc   #0
  tax
push_set:
  lda   ar_hi
  pha
  lda   ar_lo
  pha
  sty   ar_lo
  stx   ar_hi

  sec
  bcs   result
fnd_no:
  lda   src_hi
  ldy   src_lo
  clc
  pha
  tya
  pha
result:
  lda   #0
  pha
  rol   a
  pha
  jmp   nibdone
