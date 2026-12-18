; FIND ( s t p -- a 1 | s 0 )         p = two bytes: PL (low) = entries to skip, PH (high) = AFTER prefix length
;   entry = [SSSSS LLL][name: LLL bytes][after: SSSSS bytes]     LLL = bits 0-2, SSSSS = bits 3-7, size = 1 + LLL + SSSSS
;   PH = 0 : search by name  (s = counted string, first byte = LLL)
;   PH <> 0: search by LEFT(AFTER, PH)  (s = PH key bytes), the entry needs SSSSS >= PH
;   a = address of the entry (first byte)
p_find:
  pla
  sta   tmp               ; PL
  pla
  sta   tmph              ; PH
  pla
  sta   ar_lo
  pla
  sta   ar_hi             ; t
  pla
  sta   src_lo
  pla
  sta   src_hi            ; s
fnd_lp:
  ldy   #0
  lda   (ar_lo),y
  beq   fnd_no            ; 0 = end of the dictionary
  tax                     ; x = header byte
  lda   tmp
  beq   fnd_try
  dec   tmp               ; skip this entry
  jmp   fnd_next
fnd_try:
  lda   tmph
  bne   fnd_after
  txa                     ; ---- by name
  and   #7
  cmp   (src_lo),y        ; y = 0 : length of the searched name
  bne   fnd_next
  tay
fnd_cmp:
  lda   (src_lo),y
  cmp   (ar_lo),y
  bne   fnd_next
  dey
  bne   fnd_cmp
fnd_hit:
  lda   ar_hi
  pha
  lda   ar_lo
  pha
  lda   #0
  pha
  lda   #1
  pha
  jmp   nibdone
fnd_after:                ; ---- by LEFT(AFTER, PH)
  txa
  lsr   a
  lsr   a
  lsr   a                 ; SSSSS
  cmp   tmph
  bcc   fnd_next          ; the entry has less than PH bytes after the name
  txa
  and   #7
  sec
  adc   ar_lo             ; ar + LLL + 1
  sta   len_lo
  lda   ar_hi
  adc   #0
  sta   len_hi
  ldy   tmph
fa_cmp:
  dey
  lda   (src_lo),y
  cmp   (len_lo),y
  bne   fnd_next
  tya
  bne   fa_cmp
  beq   fnd_hit           ; always
fnd_next:
  txa
  lsr   a
  lsr   a
  lsr   a
  sta   len_lo            ; SSSSS
  txa
  and   #7
  sec
  adc   len_lo            ; LLL + SSSSS + 1
  clc
  adc   ar_lo
  sta   ar_lo
  bcc   fnd_lp
  inc   ar_hi
  jmp   fnd_lp
fnd_no:
  lda   src_hi
  pha
  lda   src_lo
  pha
  lda   #0
  pha
  pha
  jmp   nibdone
