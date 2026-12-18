x_find:
  tsx
  jsr   get3           ; cnt = r, dst = t, src = s; y=0
  txs
  lda  cnt_hi         ; r.hi = 0  и  r.lo (без бит 7) = 3..4:
  bne  xf_go          ;   ключът е s + още една клетка от стека
  lda  cnt_lo
  and  #127
  cmp  #3
  bcc  xf_go
  cmp  #5
  bcs  xf_go
  pla                 ; клетката се взима ТУК, преди JSR fl_all
  sta  cl_lo
  pla
  sta  cl_hi
xf_go:
  jsr   fl_all         ; 
  ldx  #0
  bcc  fl_noz
  lda  dst_hi         ; намерено: h = dst (A и Y може да са развалени)
  ldy  dst_lo
  bcs  fl_res         ; винаги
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

an_next:
  txa
  jsr  tonext
an_lp:                ; aftername
  ldy  #0
  lda  (dst_lo),y
  bne  an_hdr
  clc                 ; край на речника
  rts
an_hdr:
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
  rts   ; carry set by cmp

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
  jmp fl_lp

fl_all:             ; 
  lda  cnt_hi         ; k за прескачане < 255
  beq  fl_lpz
  cmp  #255
  bne  fl_skipz
fl_tofcomp:
  jsr  fl_skip1?      ; най-новото име е скрито
  bcs  fl_ret2        ; празен речник: f = 2
  sty  cnt_hi         ; pure name search
  sty  cnt_lo         ; only name search
  lda  dst_hi
  pha
  lda  dst_lo
  pha
  lda  (src_lo),y
  tax
  inx
  txa
  sta  (src_lo),y     ; "име`"
  jsr  fl_lp
  ldy  #0
  lda  (src_lo),y
  tax
  dex
  txa
  sta  (src_lo),y
  pla
  tay
  pla
  tax
  bcs  fl_rts         ; "име`" намерено: f = 1
  sty  dst_lo
  stx  dst_hi
  jsr  fl_lp          ; "име"
  jmp  fl_ret1        ; f = 3 намерено / 2 не е

fl_skips:
  inc   src_lo        ; s = брояч на подминатите записи
  bne   fl_skp
  inc   src_hi
fl_skp:
  dec   cnt_hi
  beq   fl_skipx
fl_skipz:             ; r.hi = k (1..254): подминава до k записа
  jsr   fl_skip1?     ; C=1: dst е на завършващата 0
  bcc   fl_skips
  bcs   fl_ret2
fl_skipx:
  lda   (dst_lo),y    ; y = 0: следващият запис края ли е?
  beq   fl_ret2       ; f = 2: A = края
fl_rts:
  rts                 ; C = 0 (от tonext): f = 0, A = следващия запис
fl_ret2:
  clc                 ; f = 2, без търсене
fl_ret1:              ; f = 2 + C: X = 1 и прескачане на "ldx #0" след JSR fl_all
  tsx                 ; (идва се с JMP/Bxx от нивото на fl_all; INC не пипа C)
  inc   $101,x
  bne   fr1
  inc   $102,x
fr1:
  inc   $101,x
  bne   fr2
  inc   $102,x
fr2:
  ldx   #1
  rts

an_main:            ; 
  sta   cnt_lo
  pha
  lda   src_lo
  sta   tmph
  lda   src_hi
  sta   tmph2
  pla
  cmp   #5
  bcs   no_targ           ; 1..4: ключът е в tmph.. (cl_lo/cl_hi вече са попълнени)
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
  rts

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
fl_end:
  sec
  rts

fl_skip1?:
  lda  (dst_lo),y     ; y = 0 
  beq  fl_end
  tax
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
  bcc   tonex1
  inc   dst_hi
fl_no:
  clc
tonex1:
  rts


