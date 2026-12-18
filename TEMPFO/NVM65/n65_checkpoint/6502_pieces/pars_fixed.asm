; PARS2 ( delim start len -- adr toklen rest )  -- uses _GET3W of the original
;   skips leading delimiters, takes the token, consumes ONE delimiter after it, rest = unread bytes
pars2:
  jsr   _GET3W            ; AR = start, SRC_LO = delimiter, LEN = len   (X, TMP, Y are not used here)
  lda   #0
  sta   tmp
  sta   tmph              ; token length
ps_skip:
  lda   len_lo
  ora   len_hi
  beq   ps_none           ; buffer exhausted before a token
  ldy   #0
  lda   (ar_lo),y
  cmp   src_lo
  bne   ps_tok
  jsr   ps_adv
  jmp   ps_skip
ps_tok:
  lda   ar_hi
  pha
  lda   ar_lo
  pha                     ; token start
ps_loop:
  lda   len_lo
  ora   len_hi
  beq   ps_fin
  ldy   #0
  lda   (ar_lo),y
  cmp   src_lo
  beq   ps_delim
  jsr   ps_adv
  inc   tmp
  bne   ps_loop
  inc   tmph
  bne   ps_loop
ps_delim:
  jsr   ps_adv            ; the delimiter after the token is consumed
  jmp   ps_fin
ps_none:
  lda   ar_hi
  pha
  lda   ar_lo
  pha
ps_fin:
  lda   tmph
  pha
  lda   tmp
  pha                     ; token length
  lda   len_hi
  pha
  lda   len_lo
  pha                     ; rest
  jmp   nibdone

ps_adv:                   ; AR + 1, LEN - 1
  inc   ar_lo
  bne   ps_a1
  inc   ar_hi
ps_a1:
  lda   len_lo
  bne   ps_a2
  dec   len_hi
ps_a2:
  dec   len_lo
  rts
