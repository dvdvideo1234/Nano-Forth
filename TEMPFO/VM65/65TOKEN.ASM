; 65TOKEN.ASM
; ВСЕКИ ЧЕТЕН АДРЕС МОЖЕ ДА Е ВХОДНА ТОЧКА  ЗА VM  - N_ДУМИ И P_ПРИМИТИВИ
; P_ПРИМИТИВИTE  ЗА ДА БЪДАТ ИЗПЪЛНЕНИ  СЕ КОДИРАТ  В ПОТОКА ОТ ИНСТРУКЦИИ P_(ИМЕ)+1
; 
; Четен ТОКЕН (Carry = 0 след LSR на low байта) -> NEST (вложена Forth дума / списък от адреси).
; Нечетен ТОКЕН (Carry = 1 след LSR на low байта) -> Примитив (машинен код на 6502, 
;     DEX връща четния адрес на кода, и JMP 0 с модифицирани JA_LO/JA_HI го изпълнява).; 
;
; Последователен речник с динамична стъпка L+3 РАСТЯЩ НАДОЛУ. L <= 252
; Формат на запис (хедър и тяло)
; 1   БАЙТ  - ДЪЛЖИНА НА ИМЕТО
; L   БАЙТА - СИМВОЛИ ОТ ИМЕТО
; 1   ДУМА  - ТОКЕН  (2 БАЙТА)
; L+3 БАЙТА ОБЩО

  
; =====================================================================
; Direct Micro-Forth  VM for 6502 
; =====================================================================
;   +      0       1       2       3      
;------------------------------------------
;   0      jmp     +2/     DUP     J       ;   MINIMAL COMMANDS
;   4      if      +*      XA      XR     
;   8      if-     -/      PUSH    @R+    
;  12      ;       NAND    POP     !R+    

align2      macro
  if * & 1
  nop
  endif
  endm


ANAME       macro   str     ; НЕ ПОДРАВНЯВА
local   s_beg, s_end
  db  s_end-s_beg
s_beg:
  db   str
s_end:
  endm

CLSTR       macro   str     ; ПОДРАВНЯВА
  ANAME     str
  align2
  endm

AENTRY   macro   STR, TOKEN    ; НЕ ПОДРАВНЯВА
  ANAME STR
  dw    TOKEN
  endm

skip1       macro
  db   $a9         ; опкод на lda #imm — прескача следващия 1 байт
  endm

skip2       macro
  db   $2c         ; опкод на bit abs — прескача следващите 2 байта
  endm


RSP_X   equ     $10
PC_LO   equ     $11     ; (PC_LO) MUST BE 0 ALLWAYS
PC_HI   equ     $12
SRC_LO  equ     $13
SRC_HI  equ     $14
AR_LO   equ     $15
AR_HI   equ     $16
LEN_LO  equ     $17
LEN_HI  equ     $18
PCY     equ     $19     ; REAL PC_LO
TMP     equ     $1A
TMP2    equ     $1B

; Важно за VM6502D IO:
; BACCEPT 	= $F00C  Подаване дължина на буфер  -- ( A:Y -- A:Y)
; BINCLUDE	= $F008  Подаване адрес на име на файл  -- A:Y  ВХОД
; BEMIT	    = $F000  Извеждане на един символ  -- REGY  ВХОД
; BKEY	    = $F004  Въвеждане на един символ  -- REGY  ИЗХОД
;   AREG <> 0  — символът е наличен.
;   AREG =  0  — няма наличен символ.
; CLRSCR          Изчистване на екрана CLRSCR	—	Извежда ^L ($0C) чрез BEMIT

    org $800

    jmp     P_INIT

; =====================================================================
; ПРОМЕНЛИВИ
; =====================================================================

    align2          
N_XDP:      ;  H| ИГРАЕ РОЛЯТА НА ОБВИВКА
  dw N_DP
  ; SOME INITIALIZAION ABOVE
  dw N_EX
  ; SOME FINALIZAION AFTER
N_TODP:
  dw N_TOVAL
N_DP:         ; H -- КРАЙ НА КОДА
  dw N_CNST, _END_CODE

N_XNUMPTR:
  dw N_NUMPTR,N_EX
N_TONUMPTR:
  dw N_TOVAL
N_NUMPTR:       ; ?C^
  dw N_CNST,FINAL

N_TOHOFS:
  dw N_TOVAL
N_HOFS:         ; HOFS --OFFSET OF COMPILING POINTER
  dw N_CNST, 0

N_SETBASEM:
  dw  P_DOES+1, N_FETCH
N_SETBASE:      ; BASE!
  dw  P_DEC2+1, P_WBB+1, P_DROP+1, P_INC2+1
N_TONUMBASE:    ; -- (SET METHOD)
  dw  N_TOVAL
N_NUMBASE:      ; BASE КОНСТАНТА (НАЧАЛНА СТОЙНОСТ 10)
  dw  N_CNST, 10

N_DEC:          ; DEC
  dw  N_SETBASEM, 10
N_HEX:          ; HEX
  dw  N_SETBASEM, 16
N_BIN:          ; BIN
  dw  N_SETBASEM, 2
N_B36:          ; B36
  dw  N_SETBASEM, 36

; : \  SKIPLINE ;
N_TILEND0:          ; \`
N_TILEND:           ; \
  dw P_ZERO+1, N_TOLTIB, P_RET+1

; : (  41 PARSE 2DROP ;
N_LEFTPAR0:         ; (`
N_LEFTPAR:          ; (
  dw  N_SKIPL, 41


N_XLTIB:      ; -- (GET/SET METHOD)
  dw N_LTIB, N_EX
N_TOLTIB:     ; -- (SET METHOD)
  dw N_TOVAL
N_LTIB:       ; LTIB (GET METHOD) ДЪЛЖИНА НА TIB
  dw N_CNST, $0200   

N_TOETIB:     ; -- (SET METHOD)
  dw N_TOVAL
N_ETIB:       ; ETIB (GET METHOD) КРАЙ НА TIB
  dw N_CNST, $0280   

N_XDICT:
  dw N_DICT,N_EX
N_TODICT:
  dw N_TOVAL
N_DICT:     ; T -- НАЧАЛО НА РЕЧНИКА
  dw N_CNST,$8000

N_GETCHAR:
  dw  N_XNUMPTR   ; fall-thru без ; -> направо в C@+
N_C_P:            ; C@+ 
  dw  P_PUSH+1, P_CRFETCHP+1, P_POP+1, P_RET+1

N_LLEN:      ;  LLN 
  dw  N_CNST, 256  ; $100
N_TIB:      ;  TIB 
  dw  N_CNST, $200  ; $200

N_ERRV:           ; ERRV
  dw  N_DFR, N_ERRDOT

N_END_INCLUDE:
  dw  P_INC+1   ; ZERO LEN DATA
N_SET_ACCEPT:   ; ACCEPT!
  dw  N_LIT, N_ZACCEPT
N_TOACCEPT:
  dw N_TOVAL
N_ACCEPT:         ; ACCEPT
  dw  N_DFR, N_ZACCEPT

N_OK:             ; OK
  dw  N_DFR, N_OKDOT

N_OKDOT:
  dw  N_CSDOT
  db  OKE-*-1
  db  " Ok", 13, 10, "VM: "
OKE:
  align2
  dw  P_RET+1
  
N_CLRSCR:         ; CLRSCR
  dw  N_LIT, 12
N_EMIT:           ; EMIT
  dw  N_DFR, N_VM_EMIT
N_KEY:            ; KEY
  dw  N_DFR, N_VM_KEY


    align2
N_TOFIND:
  dw  N_SETPOINT  ; (STPNT  - SET METHOD
N_FOUND:          ; FOUND
  dw  N_DOPOINT   ; (GTPNT  - GET METHOD
  dw  0           ; PENDING INITIALIZATION


N_TOINIT:
  dw  N_SETPOINT  ; (STPNT  - SET METHOD
N_INITED:         ; INITED
  dw  N_DOPOINT   ; (GTPNT  - GET METHOD
  dw  N_ONSTART   ; MUST BE INITIALIZATED

;------------------ COMPILER ------------------------------------
; WORD   MEANING   ACTION     REMARK ONLY FOR N_
; AT     2MTHD      \
; TO     1MTHD       >  FINDS & EXECUTES METHODS OF SOME WORD
; X'     0MTHD      / 
;    PFA DATA   

; AT`    2MTHD      \
; TO`    1MTHD       >  FINDS & COMPILES METHODS OF SOME WORD
; X,`    0MTHD      /   
;    PFA DATA   

; : '  TOKEN? FIND DROP @ ;
N_TICKN:
  dw  N_RHOOK, N_PRIMITIVE?
N_TICK:
  dw  N_RHOOK, N_FETCH
N_TICKZ:
  dw  N_TOKEN?, N_FIND, N_ABORT_QZ, P_RET+1

N_X0:   ; X'    - EXECUTES NEXT WORD
  dw  N_TICK, P_JMP+1, DO_EXEC
N_TO:   ; TO    - EXECUTES NEXT WORD 1MTHD
  dw  N_FINDEX, -2
N_AT:   ; AT    - EXECUTES NEXT WORD 2MTHD
  dw  N_FINDEX, -4

    align2
N_FINDEX:       ; (?X  - FINDEX METHOD
  dw P_RFETCHP+1,P_RDROP+1
  dw  N_TICKN, N_ADD, P_JMP+1, DO_EXEC

N_X0C:   ; X,`    - COMPILES NEXT WORD
  dw  N_TICK, N_COMMA, P_RET+1
N_TOC:   ; TO`    - COMPILES NEXT WORD 1MTHD
  dw  N_FINDCOM, -2
N_ATC:   ; AT`    - COMPILES NEXT WORD 2MTHD
  dw  N_FINDCOM, -4

N_FINDCOM:       ; (?X  - N_FINDCOM METHOD
  dw P_RFETCHP+1,P_RDROP+1    ; FETCH METHOD OFFSET
  dw  N_TICKN, N_ADD, N_COMMA, P_RET+1

N_QUAN:         ; QUAN
  dw  N_COMPILE, N_VAR2
N_VALUE:        ; VALUE
  dw  N_COMPILE, N_TOVAL
N_CONST:        ; CONST   
  dw  N_DPENTRY, N_COMPIF, N_CNST, N_COMMA
  
N_VQUAN:        ; VQUAN
  dw  N_COMPILE, N_VAR2
N_VECTOR:       ; VECTOR
  dw  N_COMPILE, N_TOVAL
N_DEFER:        ; DEFER 
  dw  N_DPENTRY, N_COMPIF, N_DFR, N_COMMA
  
N_COMPIF:
  dw  P_DOES+1, N_STR, N_COMMA, N__EXEC, P_RET+1

N_XSWAP:
  dw  N_EX, P_SWAP+1, P_RET+1

; : BEGIN`  H ;
N_BEGIN:        ; BEGIN`
N_HERE:         ; HERE
  dw  N_HOFS, N_DP
N_ADD:            ; +
  dw  P_P2DIV+1
N_DROP:           ; DROP
  dw  P_DROPX+1

N_XTHEN:        ; THEN|
  dw  N_EX
; : THEN`  H SWAP ! ;
N_THEN:        ; THEN`
  dw  N_DP
N_SWAPST:       ; SWAP!
  dw  P_SWAP+1, P_JMP+1, N_STORE

N_MARKF:         ; MARK>`
  dw  N_DP, P_ZERO+1, P_JMP+1, N_COMMA

; : ELSE`  COMPILE (BR  H  0 ,  SWAP  H SWAP ! ;
N_ELSE:           ; ELSE`
  dw  N_XTHEN, N_XSWAP
N_AHEAD:          ; AHEAD`
  dw  N_COMPIF, P_JMP+1, N_MARKF

; : WHILE`  COMPILE (IF  H  0 ,  SWAP ;
N_WHILE:            ; WHILE`
  dw  N_XSWAP
; : IF`  COMPILE (IF  H  0 , ;
N_IF:             ; IF`
  dw  N_COMPIF, P_IF+1, N_MARKF


; : REPEAT`  COMPILE (BR  ,  H SWAP ! ;
N_REPEAT:             ; REPEAT`
  dw  N_XTHEN
; : AGAIN`  COMPILE (BR  , ;
N_AGAIN:             ; AGAIN`
  dw  N_COMPIF, P_JMP+1, N_COMMA

; : UNTIL`  COMPILE (IF  , ;
N_UNTIL:             ; UNTIL`
  dw  N_COMPIF, P_IF+1, N_COMMA
 
; : ?ERR  IF (ABORT THEN ;
N_?ERR:     ; ?ERR 
  dw  N_ZIF, N_ABORT, P_RET+1

;---------------------- REFISTERS -----------------------------

    align2
P_I:      ; I
    ldx     RSP_X
    jmp     _ZPUSH

    align2
P_K:      ; K
    ldx     RSP_X
    inx     
    inx     
    bmi     P_J2
    ldx     #128
    bmi     P_J2

    align2
P_J:      ; J
    ldx     RSP_X
P_J2:
    inx     
    inx     
    bmi     _ZPUSH
    ldx     #128
_ZPUSH:
    lda     1,x                     ; 2nd element hi
    ldy     0,x                     ; 2nd element lo
    jmp     PHAY

    align2
P_AST:      ; A!
    ldx     #AR_LO
_ZP_ST:
    pla
    sta     0,x
    pla
    sta     1,x
    jmp     NEX1

    align2
P_SRCST:      ; SRC!
    ldx     #SRC_LO
    bne     _ZP_ST

    align2
P_ALD:            ; A@
    ldx     #AR_LO
    bne     _ZPUSH

    align2
P_SRCLD:          ; SRC@
    ldx     #SRC_LO
    bne     _ZPUSH

;---------------------- MEMORY -----------------------------

    align2
P_CRSTM:       ; C!R-
    ldx     RSP_X
    jsr     DECR
    pla
    sta     (0,x)
    jmp     _CDROP

    align2
P_CRSTOREP:           ; C!R+
    ldx     RSP_X
    pla
    jsr     STAT
_CDROP:                           
    pla                             
    jmp     NEX

    align2
P_CRFETCHP:        ; C@R+
    ldx     RSP_X
_CFETCHP:
    jsr     LDAT
    jmp     _PH0A

    align2
N_COUNT:      ; COUNT
  dw  P_PUSH+1,P_CRFETCHP+1,P_XR+1,P_POP+1,P_RET+1

    align2
P_AFETCHP:        ; @A+
    ldx   #AR_LO
    bne   _FETCHP

    align2
P_ASTOREP:           ; !A+               
    ldx     #AR_LO
    bne     _storeP

    align2
P_RSTOREP:           ; !R+
    ldx     RSP_X
_storeP:
    pla
    jsr     STAT
    pla
    jsr     STAT
    bcs     TONEX

    align2
P_RFETCHP:        ; @R+
    ldx     RSP_X
_FETCHP:
    jsr     LDD
    jmp     PHAY

CALNXT:
  pla
  tay
  pla
  jsr   RETAY
TONEX:
    jmp     NEX


;---------------------- STACK -----------------------------

    align2
P_SWAP:
    pla     
    tay
    pla
    tax
    pla
    sta     TMP 
    pla
    sta     TMP2 
    txa
    pha
    tya
    pha
_TMPBACK:
    ldx     #TMP
    jmp     _ZPUSH

    align2
P_PUSH:     ; PUSH
    pla                             ; lo
    tay
    pla                             ; hi
    jsr     RPUSH
    jmp     NEX

    align2
P_DOES2:    ; (DZ2
    jsr   RINC2
    nop                 ; FIX: 3 байта JSR + 1 = четно, без запълване от ALIGN

    align2
P_DOES1:    ; (DZ1
    jsr   RINC2
    nop                 ; FIX: 3 байта JSR + 1 = четно, без запълване от ALIGN

    align2
P_DOES:     ; (DZ
P_POP:      ; POP
    jsr     RPOP
    jmp     PHAY

    align2
P_WBB:      ; W>BB ( W -- BLO BHI) W 256/MOD
    pla
    tay
    pla
    tax
_PHNN:
    lda   #0
    pha
    tya   
    pha
_PH0X:
    lda   #0
_PHAX:                            
    pha
    txa
    pha
    jmp     NEX

    align2
P_BNN:      ; B>NN ( B_LO -- NLO NHI) B 16/MOD
    pla
    tay
    lsr a
    lsr a
    lsr a
    lsr a
    tax
    pla
    tya
    and   #15
    tay
    jmp   _PHNN

    align2
N_HC:
    pla
    and   #15
    tay
    cpy   #10
    pla
    tya
    bcc   less10
    adc   #6    ;+carry
less10:
    adc   #"0"   ; "0"  48
    jmp   _PH0A
    
    align2
N_2DUP:
    dw  P_OVER+1, P_RETCODE+1
P_OVER:     ; OVER
    tsx
    inx
    inx
    db      $A9   ; SKIP CODE BYTE

    align2
P_DUP:      ; DUP
    tsx
    inx
    ldy     $0100,x 
    lda     $0101,x
    jmp     PHAY

    align2
N_MROT:       ; -ROT
  dw  N_ROT
N_ROT:        ; ROT
  dw  P_PUSH+1,P_SWAP+1,P_POP+1,P_SWAP+1
N_NOP:            ; NOP
  dw  P_RET+1


;---------------- LOGIC ---------------------------------

    align2
P_ULESS?:             ; (U<? ( a b | a b f)  USED FOR UMIN,UMAX
    tsx
    jsr   DO_SUB
    jmp     _CARRY_F

    align2
P_ULESS:             ; U< ( a b | f)
    tsx
    jsr   DO_SUB
    txs
    jmp     _CARRY_F

    align2
P_LESS?:             ; (<? ( a b | a b f)  USED FOR MIN,MAX  - СЪС ЗНАК
    tsx
    jsr   DO_SUB
    jmp   _SLESS     ; JMP не пипа флаговете

    align2
P_LESS:     ; <  ( a b | f )  - СЪС ЗНАК
    tsx
    jsr   DO_SUB
    txs              ; TXS не пипа флаговете
_SLESS:
    bvc   _ZLESS     ; без препълване знакът на A е верен
;    eor   #$80       
    bvs   _ZLESS2     ; винаги (EOR не пипа V)  ; при препълване знакът е обърнат

    align2
P_ZLESS:    ; 0<
    pla                             ; lo
    pla                             ; hi
_ZLESS:
    eor     #$80                    
_ZLESS2:
    asl a
    jmp     _CARRY_F

    align2
P_EQU:      ; =
;    dw  P_XOR, P_RETCODE+1
    tsx
    jsr   DO_SUB
    txs
    jmp     _ZEQ

    align2
P_ZEQ:      ; 0=
    pla                             ; lo
    sta     TMP
    pla                             ; hi
_ZEQ:
    ora     TMP                     ; zero test
    beq     P_MONE

    align2
P_ZERO:     ; 0
    sec
    db      $A9   ; SKIP CODE BYTE
    
    align2
P_MONE:     ; -1
  clc
_CARRY_F:   ; CARRY TO FLAG
    lda     #0
    sbc     #0
    pha
    pha
    jmp     NEX

DO_SUB:
    txa
    tay
    inx
    inx
    sec
    jsr   DO_SUB1
    sta   TMP
DO_SUB1:
    inx
    iny
    lda   $100,x
    sbc   $100,y
    rts

    align2
N_NEG:      ; NEG
    dw  P_DEC+1, P_RETCODE+1
P_NOT:      ; NOT
    lda     #255
    pha
    pha
P_XOR:      ; XOR
    pla
    tsx
    inx
    inx
    eor     $0100,x                 
    sta     $0100,x                 
    pla
    eor     $0101,x                 
    sta     $0101,x                 
    jmp     NEX1                      

    align2
N_ANDLIT:     ; (#&
  dw  P_RFETCHP+1, P_RETCODE+1
P_AND:             ; AND
    pla
    tsx
    inx
    inx
    and     $0100,x                 ; NXT_LO
    sta     $0100,x                 ; TOP_LO = sum lo
    pla
    and     $0101,x                 ; NXT_HI
    sta     $0101,x                 ; NXT_HI
    jmp     NEX

    align2
P_OR:             ; OR
    pla
    tsx
    inx
    inx
    ora     $0100,x                 ; NXT_LO
    sta     $0100,x                 ; TOP_LO = sum lo
    pla
    ora     $0101,x                 ; NXT_HI
    sta     $0101,x                 ; NXT_HI
    jmp     NEX


;----------------------- MATH --------------------------

    align2
N_IPLUS:            ; IDO  ( -- DO_INDEX)  : IDO k j - ;
    dw      P_K+1, P_J+1, P_RETCODE+1

    align2
P_SUB:             ; - ( a b | A-B)
    tsx
    jsr   DO_SUB
    txs
    ldy   TMP
    jmp   PHAY

    align2
P_P2DIV:          ; +2/    (A B -- (A+B) (CARRY:(A+B) SHR 1)  )
    pla
    tsx
    inx
    inx
    clc
    adc     $0100,x                 ; NXT_LO
    sta     $0100,x                 ; TOP_LO = sum lo
    tay
    pla
    adc     $0101,x                 ; NXT_HI
    sta     $0101,x                 ; NXT_HI
_2DIV:
    ror a                            ; TOP_HI
    pha
    tya
    ror a                           ; TOP_LO
    pha
    jmp     NEX

    align2
P_2DIV:         ; 2/
    clc
    pla
    tay
    pla
    bcc     _2DIV

    align2
P_2MUL:             ; 2*
    tsx
    inx
    asl     $0100,x                 ; NXT_LO
    rol     $0101,x                 ; NXT_HI
    jmp     NEX

    align2
N_UMUL:          ; U*
  dw P_AST+1,P_SKIP+1
N_MULAN:     ; -- A* ( U B -- U*A B )
  dw  N_XEP
N_MULA:     ; A* ( U -- A*U )
  dw  P_ZERO+1,N_UMMULZ,P_DROPX+1

N_UMMULZ:          ; (UM*
    dw    P_SRCST+1, P_RETCODE+1 ;  TOP  Е В SRC
    tsx
    inx
    ldy   #16
_MULLP:
    lda     $0100,x                 ; NXT_LO         
    lsr a
    bcc     PMUL_SHIFT              ; C=0 -> NXT was even -> skip add
    clc
    lda     SRC_LO                  ; TOP_LO
    adc     AR_LO
    sta     SRC_LO
    lda     SRC_HI                  ; TOP_HI
    adc     AR_HI
    sta     SRC_HI
PMUL_SHIFT:
    ror     SRC_HI                 ; TOP_HI
    ror     SRC_LO                 ; TOP_LO
    ror     $0101,x                 ; NXT_HI 
    ror     $0100,x                 ; NXT_LO
    dey
    bne     _MULLP
    jmp     P_SRCLD

    align2
P_DEPTH:              ; DEPTH
    tsx
    txa
    eor     #255      
    lsr a
    tay
    lda     #0
    jmp     PHAY

    align2
N_UMDIVMOD:       ; UM/MOD
  dw P_AST+1,P_ZERO+1
N_UMDIVMODZ:     ; (UM/MOD
    dw    P_SRCST+1, P_RETCODE+1 ;  TOP  Е В SRC
    tsx
    inx
    ldy   #16
_DIVLP:
    asl     $0100,x                 ; NXT_LO
    rol     $0101,x                 ; NXT_HI
    rol     SRC_LO                  ; TOP_LO
    rol     SRC_HI                  ; TOP_HI 
    bcs     _DSUB                   ; FIX: 17-ти бит -> остатъкът със сигурност >= AREG
    lda     SRC_HI                  ; TOP_HI
    cmp     AR_HI
    bcc     _1DIV_DONE              ; TOP < AREG -> skip
    bne     _DSUB
    lda     SRC_LO                  ; TOP_LO
    cmp     AR_LO
    bcc     _1DIV_DONE
_DSUB:
    lda     SRC_LO                  ; TOP_LO
    sec
    sbc     AR_LO
    sta     SRC_LO
    lda     SRC_HI                  ; TOP_HI
    sbc     AR_HI
    sta     SRC_HI
    inc     $0100,x                ; NXT_LO
_1DIV_DONE:
    dey
    bne     _DIVLP
    jmp     P_SRCLD

    align2
P_DEC2:     ; 2-
    clc
    db      $A9   ; SKIP CODE BYTE
P_DEC:      ; 1-
    sec
    pla
    sbc     #1
    bcs     PHAR
    tsx
    dec     $0101,x      
    bcc     PHAR
          
    align2
P_INC2:     ; 2+
    sec
    db      $A9   ; SKIP CODE BYTE
P_INC:      ; 1+
    clc
    pla
    adc     #1
    bcc     PHAR
    tsx
    inc     $0101,x                
PHAR:
    pha
    jmp     NEX1                        
          
; N__ADDRET:    ; (;#+
;   dw  P_RFETCHP+1, N_ADD, P_RDROPX+1
;N__ANDRET:    ; (;#&
;  dw  P_RFETCHP+1, P_AND+1, P_RDROPX+1

N_SUBLIT:     ; (#-
  dw  P_RFETCHP+1, P_SUB+1, P_RET+1

;-------------------------------------------------
; COMPILING
;-------------------------------------------------
  
N_DZCOM:       ; (;@,
  dw  P_DOES+1
N__COMMA:       ; @,
  dw  N_FETCH
N_COMMA:      ; ,
  dw  N_XDP
N_STP:        ; !+
  dw  P_PUSH+1,P_RSTOREP+1,P_POP+1,P_RET+1
N_COMPILE:      ; COMPILE
  dw  P_RFETCHP+1, P_JMP+1, N_COMMA

N_DZCOMB:       ; (;@C,
  dw  P_DOES+1
N__COMMAB:      ; @C,
  dw  N_FETCH
N_COMMAB:      ; C,
  dw  N_XDP
N_STPB:        ; C!+
  dw  P_PUSH+1,P_CRSTOREP+1,P_POP+1,P_RET+1


; : ALIGN  H ODD ALLOT ;
N_ALIGN:        ; ALIGN
  dw  N_HERE, P_ODD+1
N_ALLOT:      ; ALLOT
  dw  N_XDP, N_ADD, P_RET+1

; : HEX  16 BASE! ;
; HEX

; : C!  C!+ DROP ;
N_STB:        ; C!
  dw  N_STPB, P_DROPX+1
; : '  TOKEN? FIND DROP @ ;

;------------------------------------------------------
;N_VM_INCLUDE:
;  dw  N_IOADR, $F008
;
;N_VM_EMIT:
;  dw  N_IOADR, $F000
;
;N_VM_K:
;  dw  N_IOADR, $F004
;
;N_VM_KEY:
;  dw  P_ZERO+1
;_KEY0:
;  dw  N_VM_K, P_WBB+1, P_IF+1, _KEY0, P_RET+1
;
;N_IOADR:
;  dw P_RFETCHP+1,P_RDRPCOD+1
;  pla
;  sta TMP
;  pla
;  sta TMP2
;  pla
;  tay
;  pla
;  jsr TMPJMP
;  pha
;  tya
;  pha
;  jmp   P_RET
;

;---------------------- IO ------------------------------

; : SKIPLINE  10 PARSE 2DROP ;  MAKE SENSE IF THERE IS CHAR(10)
; (SKIPL  - GET METHOD  SKIPLINE

N_SKIPL:     
  dw P_RFETCHP+1, P_RDROP+1 
N_SKIPLINE:
  dw N_PARSE, N_2DROP, P_RET+1

N_INCLUDE:                  ; INCLUDE ( -- )  INCLUDE име
  dw  N_TOKEN?, N_TILEND, N_LIT, N_VM_ACCEPT, N_TOACCEPT, P_IOINC+1, P_RET+1

N_VM_EMIT:
  dw  P_IOEMIT+1, P_DROPX+1

N_VM_KEY:
  dw  P_ZERO+1
_KEY0:
  dw  P_IOKEY+1, P_WBB+1, P_IF+1, _KEY0
  dw  P_RET+1

N_VM_ACCEPT:
  dw  P_BACCEPT+1, P_DUP+1, P_INC+1, P_IF+1, N_END_INCLUDE, P_RET+1

; BACCEPT ( MAXLEN -- NEWLEN) READLN FROM INCLUDE FILE
; ALL CTRLS BECAME " " (SPC)
; BUFFADR := $200; MAXLEN := $100;
; if newlen = -1  this means  end of include (nested)  
; therefor  we start using other primitive  of ACCEPT ( on error too)

  align2
P_BACCEPT:    
  lda #$C
  bne _IOINC

P_IOEMIT:
  lda #0
  beq _IOINC

  align2
P_IOKEY:
  lda #4
  bne _IOINC

  align2
P_IOINC:                    ; (INC ( adr -- )  $F008 - файл като вход
  clc
  lda #8
_IOINC:
  ldy #$F0
  sty TMP2
  sta TMP
  pla
  tay
  pla
  bcs _IOBYTES
  jsr TMPJMP
  jmp NEX
_IOBYTES:
  jsr TMPJMP
  jmp PHAY

;------------------- SPECIAL -------------------------

  align2
N_2LIT:       ; (2#  2LIT
  dw  P_RFETCHP+1
N_LIT:        ; (#   LIT
  dw  P_RFETCHP+1, P_RET+1
N_LITX:       ; (#;  
  dw  P_RFETCHP+1, P_RDROPX+1

N_XEP:        ; XEP
  dw  P_XR+1,N_EXECUTE
N_VAR:        ; (V  - VAR METHOD
  dw  P_DOES+1 ,P_RET+1
N_VAR2:       ; (VAR2  - VAR METHOD  (AT)
  dw  P_DOES2+1 ,P_RET+1

N_RHOOK:      ; (#| INJECT - ПОДПЪХВАНЕ НА АДРЕС ЗА ВРЪЩАНЕ -  САМО ЗА N_
  dw  P_RFETCHP+1, P_XR+1, P_PUSH+1, P_RET+1

N_FETCH:      ; @
  dw  P_PUSH+1
N_CNST:       ; (@  - GET METHOD
  dw P_RFETCHP+1,P_RDROPX+1

N_TOVAL:      ; (!  - SET METHOD (TO)
  dw P_DOES1+1
N_STORE:      ; !
  dw  P_PUSH+1,P_RSTOREP+1,P_RDROPX+1

N_DOPOINT:    ; (@X  - GET METHOD
  dw  P_DOES+1
N__EXECUTE:   ; @EXECUTE
  dw  N_FETCH, P_PUSH+1, P_RET+1
N_EX:         ; EX
  dw P_POP+1,P_XR+1
N_EXECUTE:    ; EXECUTE
  dw  P_PUSH+1,P_RET+1

N_SETPOINT:   ; (!X;  - SET METHOD
  dw P_DOES1+1, P_XR+1, P_RSTOREP+1, P_RDROPX+1


;----------------------------------------------------
; SPECIAL
;----------------------------------------------------

P_RETCODE:      ; (;F>  - СЛЕД  НЕГО - fall-thru  валиден машинен код за примитив
    ; FIX: адресът на машинния код (след токена) се запомня ПРЕДИ RPOP,
    ; иначе JMP (PCY) скача в нишката на извикващия (адреса за връщане).
    sty   TMP           ; TMP:TMP2 = PC_HI:PCY = кодът след (;#
    lda   PC_HI
    sta   TMP2
    jsr   RPOP          ; новият PC = адреса за връщане (A:Y)
    sta   PC_HI
    sty   PCY           ; Y = PCY, както при нормален вход в примитив
TMPJMP:
    jmp   (TMP)         ; C не е променен (=1, както при вход в примитив)

    align2
P_RDRPCOD:       ; (RF>  - СЛЕД  НЕГО - fall-thru  валиден машинен код за примитив RDROP
    ldx     RSP_X
    inx     
    inx     
    bmi     _RDRP
    ldx     #128
_RDRP:
    stx     RSP_X

    align2
P_TOCODE:       ; (F>  - СЛЕД  НЕГО - fall-thru  валиден машинен код за примитив
    lda   PC_HI
    sta   TMP
    jmp   (PCY)

    align2
N_DFR:        ; (DFR ; fall-thru 
  dw  P_DOES+1
N__EXEC:        ; @EXEC
  dw  N_FETCH
DO_EXEC:
  dw  P_RETCODE+1   ; fall-thru 

    align2
P_EXEC:         ; EXEC
  pla
  tax
  lsr a
  pla    ; РАЗГЛЕЖДАМЕ A:X КАТО ТОКЕН
  jmp     NEX2

;----------------------------------------------------
; MAIN
;----------------------------------------------------

    align2
N_MPLUS:         ; M+    ( A B / A+B CARRY )   LIKE EFORTH
    dw    P_P2DIV+1, P_ZLESS+1, P_RETCODE+1

    align2
P_ODD:          ; ODD
    pla                             ; lo
    lsr a
    pla                             ; hi
    nop

    align2
P_ONE:        ; 1 CARRY SET ON PRIMITIVES                  
_CARRY_I:     ; CARRY TO INT
    lda     #0
    rol a
_PH0A:
    tay
_PH0Y:
    lda     #0
PHAY:
    pha
    tya
    pha

NEX:
    ldy     PCY
NEX1:
    lda     (PC_LO),y
    tax
    lsr a
    iny
    lda     (PC_LO),y
    iny                 ; РАЗГЛЕЖДАМЕ A:X КАТО ТОКЕН
    bne     NEX2
    inc     PC_HI
NEX2:                   ; декомпозираме токена
    bcc     NEST

            ;  ЗА ВСИЧКИ ПРИМИТИВИ  CARRAY=1
    dex
PRIM:
    sty     PCY
    stx     TMP 
    sta     TMP2
    jmp     (TMP)

NEST:
    pha
    txa
    pha
    lda     PC_HI
    jsr     RPUSH
    pla
    tay
    pla
    sta     PC_HI
    jmp     NEX1

;----------------------------------------------------
; MAIN
;----------------------------------------------------


    align2
P_DROPX:        ; DROP;
    pla                             
    pla                             
P_RET:          ; ;
    jsr     RPOP
    sta     PC_HI
    jmp     NEX1

    align2
P_RDROPX:       ; RDROP;
    jsr     RPOP
    jmp     P_RET

    align2
N_IFM:      ; (IF-
    dw      P_DEC+1, P_RETCODE+1
P_MIF:          ; (-IF
    tsx
    inx
    lda   $101,x
    bmi     P_SKIP               
    jmp     P_JMP

    align2
N_DZIF:           ; (DUP0IF
    dw      P_DUP+1
N_ZIF:            ; (0IF
    dw      P_ZEQ+1, P_RETCODE+1
P_IF:             ; (IF
    pla                             ; lo
    sta     TMP
    pla                             ; hi
    ora     TMP                     ; zero test
    bne     P_SKIP

    align2
P_JMP:            ; (BR
    lda     (PC_LO),y   ; ВИНАГИ Е ЧЕТЕН Y
    tax
    iny
    lda     (PC_LO),y
    stx     PCY
    sta     PC_HI
    jmp     NEX

    align2
N_DO:               ; (DO+  ( LIMIT START -- )
  dw P_OVER+1, P_DEC+1, P_XR+1, P_PUSH+1, P_SUB+1, P_RETCODE+1
  
P_FOR:              ; (FOR ( COUNT -- ) (СЛЕДВАНО ОТ ЧЕТЕН АДРЕС)
    pla                             ; lo
    tay             ; ПОЛЗВА РЕГИСТЪР Y
    pla                             ; hi
    jsr     RPUSH   
    ldy     PCY     ; ЗАРЕЖДАНЕ НА РЕГИСТЪР Y
    jmp     P_JMP

    align2       ; IF RTOP-- < 0 THEN (JMP ELSE (SKIP 
P_NEXT:             ; (NEXT  (СЛЕДВАНО ОТ ЧЕТЕН АДРЕС) -- fall-thru R_DROP P_SKIP ON NEGATIVE ON RS
    ldx     RSP_X
    jsr     DECR    ; НЕ ПОЛЗВА РЕГИСТЪР Y
    lda     1,x
    bpl     P_JMP
    jsr     RPOP    ; ПОЛЗВА РЕГИСТЪР Y
    ldy     PCY     ; ЗАРЕЖДАНЕ НА РЕГИСТЪР Y

    align2
P_SKIP:             ; SKIP  -  ПРОПУСКА ТОКЕН ОТ ПОТОКА
    iny
    iny
    bne     NOINC1
    inc     PC_HI
NOINC1:
    jmp     NEX1

TO4TH:       ; (>F  извикване НА VM (JSR) към този адрес  ДА СТАВА ОТ НЕЧЕТЕН АДРЕС
    pla 
    tay
    pla      
    sta     PC_HI
    iny
    bne     NOINCHI               
    inc     PC_HI
NOINCHI: 
    jmp     NEX1                        

    align2
N_UMINLIT:  ; (#UMIN
    dw      P_RFETCHP+1
N_UMIN:     ; UMIN
    dw      P_ULESS?+1, P_IF+1, N_NIPZ

P_DROPZ:
    dw  P_SKIP+1
N_XDROP:
    dw  N_EX, P_RETCODE+1
P_DROP:     ; (DROP
    pla  
    pla                             
    jmp     NEX

    align2
N_XNIP:      ; NIP|
    dw  N_EX
N_NIPZ:
    dw  P_RETCODE+1
P_NIP:      ; NIP
    pla                             ; lo
    tay
    pla                             ; hi
    tax
    pla                             
    pla 
_PHXY:                            
    txa   
    jmp     PHAY


    align2
P_XR:                 ; XR ( A R: B  -- B R: A )
    ldx     RSP_X
    pla                             ; data TOS lo
    tay
    pla                             ; data TOS hi
    sta     TMP
    lda     1,x
    pha
    lda     0,x
    pha
    lda     TMP
    sta     1,x
    sty     0,x
    jmp     NEX

    align2     
P_SKIPSTR:          ; (SKIP"
    ldy #1
?_SKPS:
    lda     (RSP_X),y 
    pha
    sta AR_LO,y
    dey
    bpl ?_SKPS
    jsr     _AFTER
    lda #0
    jsr     _PDSTEP     
    nop

    align2     
P_XA:               ; XA ( AR R: B  -- B R: A )
    ldx     RSP_X
    lda     AR_LO
    ldy     0,x
    sty     AR_LO
    sta     0,x
    lda     AR_HI
    ldy     1,x
    sty     AR_HI
    sta     1,x
    jmp     NEX

    align2
P_MEMCPY:      ; CMOVE
    jsr     _GET3W          ; 1. Pull Source, Dest, and Length from stack
    ldx     LEN_HI          ; 2. Load high byte of length into X (page counter)
    inx
    ldy     LEN_LO          ; 3. Load low byte of length into Y (byte counter)
    beq     _ENDCPY         ; If low byte is 0, skip to multi-page handling
    jsr     _FIXUP          ; 4. Adjust base pointers for upward Y-indexing trick
    bcs     _ODDA

_EVENA:
    lda     (SRC_LO),y      ; Read byte from source
    sta     (AR_LO),y       ; Write byte to destination
    iny
_ODDA:
    lda     (SRC_LO),y      ; Unrolled loop for speed
    sta     (AR_LO),y
    iny
    bne     _EVENA          ; Loop until Y wraps around ($00)
    
    inc     AR_HI           ; Move destination pointer to next 256-byte page
    inc     SRC_HI          ; Move source pointer to next 256-byte page
_ENDCPY:
    dex                     ; Decrement high-byte page counter (X)
    bne     _EVENA          ; If more pages remain, continue copying
    jmp     NEX             ; Return to VM interpreter loop


    align2
P_MEMCPYM:     ; CMOVE>
    jsr       _GET3W          ; 1. Извлича Source, Dest (в AR) и Length от стека
    clc
    lda       SRC_HI
    adc       LEN_HI          ; Прибавя старшия байт на дължината към източника
    sta       SRC_HI          ; Сега SRC сочат към КРАЯ на източника
    ldx       LEN_HI          ; X става брояч на пълните 256-байтови страници
    inx                       ; Увеличаваме с 1 заради логиката на цикъла
    ldy       LEN_LO          ; Y става байтов брояч в рамките на текущата страница
    beq       _MCPYM          ; Ако ниският байт е 0, пропускаме байтовото копиране

    jsr       _FIXDN          ; Настройва началните позиции за декрементиране
    bcc       _EVENA2         ; Условни скокове за оптимизация на нечетни/четни дължини
    bcs       _ODDA2          ; Условни скокове за оптимизация на нечетни/четни дължини

_EVENA0:
    dec       AR_HI           ; Слизаме една страница надолу (напред към по-ниски адреси)
    dec       SRC_HI          ; за източника и дестинацията
_EVENA2:
    dey                       ; Декрементираме байтовия индекс Y
    lda       (SRC_LO),y      ; Четем байт от източника (отзад напред)
    sta       (AR_LO),y       ; Записваме го в дестинацията
_ODDA2:
    dey                       ; Втори декремент за развиване на цикъла (unrolling)
    lda       (SRC_LO),y      ; Четем следващия байт назад
    sta       (AR_LO),y       ; Записваме го
    tya
    bne       _EVENA2         ; Ако Y не е станал 0, повтаряме цикъла в същата страница
_MCPYM:
    dex       
    bne       _EVENA0 
    jmp       NEX             ; AR СОЧИ НАЧАЛОТО НА DEST

; =====================================================================
; HELPERS
; =====================================================================

_FIXUP:
    tya
    eor       #255
    tay
    iny
    sty       LEN_LO
    lda       SRC_LO
    sec   
    sbc       LEN_LO     
    sta       SRC_LO
    bcs       _FIXDN
    dec       SRC_HI
_FIXDN:
    lda       AR_LO
    sec   
    sbc       LEN_LO     
    sta       AR_LO
    bcs       _OKDST
    dec       AR_HI
_OKDST:
    tya
    lsr a
    rts


    ; (Може да се доразпише прецизно спрямо това дали TOS е в регистри/PLA или изцяло в хардуерния стек)

    align2
P_RDECR:          ; R1-
    jsr     CALNXT
DECR:
    lda     0,x
    bne     _DECR
    dec     1,x
_DECR:
    dec     0,x
    rts

P_RDROP:          ; RDROP
    jsr     CALNXT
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

STAT:   
    sta     (0,x)                   ; STORE BYTE INDIRECT
    jmp     INRZ        
       
  
RINC2:
    ldx     RSP_X
LDD:              ; връща  A:Y       ; LOAD INDIRECT (RX) WORD
    jsr     LDAT
    tay
LDAT:   
    lda     (0,x)                   ; LOAD INDIRECT (RX) BYTE
INRZ:                       ; INCR RX
    inc     0,x                     
    bne     _INR2                   
    inc     1,x
_INR2:   
    rts

    align2
P_NEXTDEA:    ; >DEA  (AR) -- (AR)
    jsr     CALNXT
DIN_STEP:     ; ДЪЛЖИНА НА ИМЕ <= 252
    ldy     #0
    lda     (AR_LO),y   
    beq     _DIN
    lda     #2              
_DSTEP:   
    ldy     #0
    sec
    adc     (AR_LO),y  
_PDSTEP:             
    adc     AR_LO
    sta     AR_LO
    bcc     _DIN
    inc     AR_HI
_DIN:
    lsr a
    rts

    align2
P_AFTER:    ; NAME>  (AR) -- (AR)
    jsr     CALNXT
_AFTER:   ; NAME>
  lda   #0
  beq   _DSTEP

_GET3W:
    clc
    db      $A9   ; SKIP CODE BYTE

_GET2W:           
    sec
    pla
    tay
    pla
    tax
    pla
    sta     LEN_LO
    pla
    sta     LEN_HI
    bcs   _2W
    pla
    sta     AR_LO 
    pla
    sta     AR_HI 
_2W:
    pla
    sta     SRC_LO
    pla
    sta     SRC_HI
    txa
RETAY:
    pha
    tya
    pha
    ldx     RSP_X
    rts

    align2
P_PARS:  ; (PARS
    ; Извличаме входните параметри през @GET3W:
    ; - LEN <- LTIB (ОСТАТЪЧНА Дължина на буфера)
    ; - AR  <- ETIB-LTIB (НАЧАЛО на буфера)
    ; - SRC <- знака-разделител
    jsr     _GET3W

    ; 1. Взимаме знака-разделител директно от SRC_LO
    ; 2. Започваме да търсим началото на токена (проскачаме разделителите)
_PARS_SKIP:
    lda     LEN_HI
    ora     LEN_LO
    beq     _SKIP_END     ; Край на буфера
    ldx     #LEN_LO
    jsr     DECR

    ldx     #AR_LO
    jsr     LDAT
    cmp     SRC_LO          ; Съвпада ли с разделителя?
    beq     _PARS_SKIP
    jsr     DECR            ; AR-- : ВРЪЩАМЕ СЕ НА ПЪРВИЯ СИМВОЛ
    ldx     #LEN_LO         ; FIX: И LEN++ , иначе последният символ в буфера се губи
    jsr     INRZ

_SKIP_END:
    ; Запазваме началния адрес на токена 
    lda     AR_HI
    pha                     ; Пазим началото HI
    lda     AR_LO
    pha                     ; Пазим началото LO
    lda     #0              ; НАТРУПАНА ДЪЛЖИНА В TMP:TMP2 (16 БИТА)
    sta     TMP
    sta     TMP2

_PARS_LOOP:
    lda     LEN_HI
    ora     LEN_LO
    beq     _PARS_FINISH    ; Край на буфера
    ldx     #LEN_LO
    jsr     DECR

    ldx     #AR_LO
    jsr     LDAT
    cmp     SRC_LO          ; Разделител -> край на токена (консумиран)
    beq     _PARS_FINISH
    inc     TMP             ; БРОИМ СИМВОЛИТЕ
    bne     _PARS_LOOP
    inc     TMP2
    bne     _PARS_LOOP      ; винаги

_PARS_FINISH:
    ; 1. Адрес (начало на низа)
    ; 2. Дължина на низа
    ; 3. Оставащи байтове 

    lda     TMP2
    pha                     ; Второ бутаме Дължината на низа  HI
    lda     TMP
    pha                     ;                                 LO

    ; Трето бутаме Оставащите байтове (LEN_HI, LEN_LO)

    align2
P_LDLEN:
    ldx     #LEN_LO
    jmp     _ZPUSH

; ПРИМИТИВ: MAKE  ( ОТКЪДЕ КОЛКО ( ДО 254 ) КЪДЕ -- КЪДЕ )
; =====================================================================

    align2
P_MAKE:     ; (S>"!
    ; 1. Извличаме параметрите от стека през @GET3W
    ;    (SRC получава ОТКЪДЕ, AR получава КОЛКО, LEN получава КЪДЕ)
    jsr     _GET3W      

    ; 2. Записваме дължината (AR) в първия байт на дестинацията (LEN) (C!+)  ДО 254 БАЙТА
    ldy     #0
    lda     AR_LO      
    sta     (LEN_LO),y      
    tax                 ; Прехвърляме дължината в X за брояч на цикъла
    beq     _m_term     ; Ако дължината е 0, отиваме директно към терминатора

_m_loop:
    lda     (SRC_LO),y  ; Четем от източника с текущия индекс Y
    iny                 ; Увеличаваме Y (прескачаме дължината и движим дестинацията)
    sta     (LEN_LO),y ; Записваме в дестинацията
    dex                 ; Декрементираме брояча в X
    bne     _m_loop     ; Ако не е нула, продължаваме

_m_term:
    iny
    lda     #'`'
    ; 3. Y в края со?чи идеално към първото свободно място за нулевия байт
    sta     (LEN_LO),y   
    jmp     P_LDLEN      ; 4. Връщаме крайния адрес (LEN) обратно на стека ( -- КЪДЕ )

  align2
P_DECBYTE:
    lda     #254 ; + CARRY = 255 - DEC
    bne _INCDEC

    align2
P_INCBYTE:      ; C SET
    lda     #0 ; + CARRY = 1 - INC
_INCDEC:
    ldx     RSP_X
    adc     (0,x)
    sta     (0,x)
    jmp     NEX

; =====================================================================
; ДОБАВЕНИ ПРИМИТИВИ 
; =====================================================================

    align2
N_2DIV:            ; 2/    -- UNSIGNED:
  dw  P_ZERO+1
N_AVG:            ; AVG
  dw  P_P2DIV+1, P_NIP+1, P_RET+1     ; FIX: P_RET -> P_RET+1

N_LARY:           ; (LARY PRIMITIVE  WORD ARRAY (  INDEX -- ADDRESS )
  dw  P_2MUL+1
N_WARY:           ; (WARY PRIMITIVE  WORD ARRAY (  INDEX -- ADDRESS )
  dw  P_2MUL+1
N_BARY:           ; (BARY PRIMITIVE  BYTE ARRAY (  INDEX -- ADDRESS )
  dw  P_POP+1, P_JMP+1, N_ADD

N_SKIP?:          ; SKIP?
  dw  N_DZIF, N_NOP, P_RFETCHP+1 
N_2DROP:          ; 2DROP
  dw  P_AND+1,P_DROPX+1

N_TIMES:          ; TIMES ( XT-ADR (ЧЕТЕН)  CNT -- )  -  ИЗПЪЛНЯВА XT  CNT ПЪТИ
	dw P_PUSH+1,P_XR+1
N_XTIMES:         ; TIMES|
  dw P_FOR+1,__LP2
__LP1   dw P_J+1,N_EXECUTE
__LP2	  dw P_NEXT+1,__LP1,P_RDROPX+1

N_XSPC:           ; ;SPC
  dw  N_EX
N_SPC:            ; SPC
  dw  N_LIT, 32, N_EMIT, P_RET+1

N_CSLIT:          ; ("#
  dw  P_SKIPSTR+1, P_RET+1

N_CSDOT:          ; (."
  dw  P_SKIPSTR+1, P_SKIP+1
N_IDOT:           ; ID.
  dw  N_XSPC
N_LTYPE:          ; ."
  dw  N_COUNT
N_TYPE:           ; TYPE
  dw  N_XDROP, N_XTIMES, N_COUNT, N_EMIT, P_RET+1

; =====================================================================
; ПРЕВОД НА ДУМАТА EVAL
; : EVAL DUP TO LTIB + TO ETIB BEGIN TOKEN  (IF DROP FOUND OPER @EXEC AGAIN ;
; =====================================================================

N_EVAL:                     ; EVAL  ( A L -- ? )  EVALUATE  A L
    dw  P_DUP+1             ; DUP - дублираме началото на TIB
    dw  N_TOLTIB            ; TOLTIB - записваме в LTIB
    dw  N_ADD               ; + - събираме с дължината
    dw  N_TOETIB            ; TOETIB - установяваме ETIB
__EVAL:                     ; BEGIN
    dw  N_TOKEN             ; TOKEN - взимаме следващия токен 
    dw  P_IF+1,N_DROP       ; 0 ИЗХОД ОТ EVAL
    dw  N_FOUND             ; FOUND - ( S T -- A 1 / S 0 ) търсим думата в речника
    dw  N_OPER              ; OPER - взимаме адреса на РЕЖИМА ЗА СЪОТВЕТНИЯ РЕЗУЛТАТ ОТ ТЪРСЕНЕТО
    dw  N__EXEC             ; @EXEC - четем съдържанието И го изпълняваме
    dw  P_JMP+1, __EVAL     ; AGAIN - повтаряме цикъла

N_OPER:         ; OPER[
  dw  N_WARY,N_GETNUM, N__EXEC, N_GETNUMC, N__COMMA

N_COLONT:     ; :` - START OF  FALL-THRU DEFINITION
N_COLON:      ; : - START OF WORD DEFINITION 
  dw  N_DPENTRY
N_RPAR:       ; >,  - COMPILER  (END OF INTERPRETATION)
  dw  N_TOFIND  ; 
N_FINDC:      ; -- ( S T -- A 1 // S 2 / A 3 ) търсим думата в речника
  dw  P_DUP+1, P_PUSH+1, P_INCBYTE+1, N_FINDZ1, P_DECBYTE+1, P_RDROP+1
  dw  N_SKIP?, P_RET+1, N_FINDZ1, P_SKIP+1
N_D2P:
  dw  N_DP, P_INC2+1, P_RET+1

N_STR:    ; STR   ( A -- A+2 W)
  dw  P_PUSH+1, P_RFETCHP+1, P_XR+1, P_POP+1, P_RET+1
  
N_SEMICOLON:  ; ;` - END OF WORD DEFINITION
  dw  N_COMPILE,P_RET+1
N_LPAR:       ; ,<` - INTERPRETTER  (END OF COMPILATION)
  dw  N_TOFIND  ; ( LSTR DICT )
N_FIND:         ; FIND - ( S T -- A 1 / S 0 ) търсим думата в речника
  dw N_DICT, P_AST+1, N_FINDZ2, P_RET+1

; =====================================================================
; P_FINDZ: Търсене в речник със залепени хедъри и динамична стъпка
; Вход в хардуерния стек ($01xx):
;   - Под върха (NXT): Адрес на търсения низ (Цел)
;   - На върха (TOS):  Стартов адрес на речника (DEA)
; Изход в стека (отдолу нагоре):
;   - При успех:  [ АДРЕС ТОКЕН, 1 ]  (TOS е 1, под него е ДЕА)
;   - При неуспех: [ АДРЕС ЦЕЛ, 0 ] (TOS е 0, под него е адресът на целта)
; =====================================================================

    align2
N_FINDZ1: 
  dw  N_DICT, P_AST+1, P_NEXTDEA+1
N_FINDZ2: 
    dw    P_SRCST+1, P_RETCODE+1 ;  NXT  Е В SRC
    ; (FIND (  АДРЕС РЕЧНИК -- АДРЕС ФЛАГ )
    ; TOS (стартов адрес на речника) E УСТАНОВЕН в AR регистъра 
    ; NXT (адрес на търсения низ / Цел) отива в SRC
    ; ВАЖНО: Запазваме го, защото при неуспех трябва да го върнем в стека!
    bcs     _FIND_LOOP

_NEXT_HEADER:
    ; 5. Изчисляване на динамичната стъпка (Размер = L + 3)
    jsr     DIN_STEP

_FIND_LOOP:           ; Продължаваме обхода нагоре по паметта
    ; 2. Проверяваме дължината на името в текущия хедър (отмесване 0)
    ldy     #0
    lda     (AR_LO),y       
    beq     _NOT_FOUND      ; Ако дължината е 0 -> достигнахме края на речника (горе)!
    ; 3. Сравняваме дължината на търсения низ с дължината в хедъра
    cmp     (SRC_LO),y      ; Y е 0 -> дължина на търсения низ
    bne     _NEXT_HEADER    ; Различни дължини -> прескачаме

    ; 4. Сравняваме символите байт по байт
    tay
_CMP_CHAR_LOOP:
    lda     (SRC_LO),y      
    cmp     (AR_LO),y       
    bne     _NEXT_HEADER    ; Различни символи -> прескачаме
    dey
    bne     _CMP_CHAR_LOOP  
    ; Ако цикълът приключи, значи имената съвпадат напълно!
    ; Първо бутаме ДЕА (AR_HI, AR_LO)
    jsr     _AFTER    ; ADDRESS OF TOKEN
    ldx     #AR_LO
    sec     ; @FOUND: ПРИ УСПЕХ: Връщаме [ ДЕА, 1=SEC ] ---
    bcs     _FIND_RESULT ; ВИНАГИ   

_NOT_FOUND:
    ; --- ПРИ НЕУСПЕХ: Връщаме [ АДРЕС ЦЕЛ, 0=CLC ] ---
    ; Първо бутаме запазения адрес на целта (SRC_HI, SRC_LO)
    clc
    ldx     #SRC_LO
_FIND_RESULT:
    lda     1,x
    pha
    lda     0,x
    pha
    jmp    _CARRY_I     ; CARRY TO INT


    align2           
N_PARSE:    ; PARSE ( CH -- ADR LEN )
  dw  N_ETIB, N_LTIB, P_SUB+1           ; ETIB - LTIB (ADDRESS)
  dw  N_XLTIB,P_PARS+1,P_RET+1

N_TOKEN?:   ; TOKEN?
  dw  N_RHOOK, N_ABORT_QZ    ; ZERO_LEN CHECK
N_TOKEN:    ; TOKEN ( -- ADR  )
  dw  N_TOKENZ
N_DUPC_:      ; DUPC@
  dw  P_DUP+1
N_C_:         ; C@
  dw  P_PUSH+1,P_CRFETCHP+1,P_RDROPX+1
N_TOKENZ:
  dw N_LIT,' '
N_WORD:     ; WORD ( CH -- ADR  )
  dw N_PARSE, N_UMINLIT, 252      ; ОГРАНИЧЕНИЕ НА ДЪЛЖИНАТА
N_DPSTR:   ; S>DP"  ( ADR LEN -- DP+2 )
  dw N_D2P, P_MAKE+1,P_RET+1
  
N_DUP_INR: ; -- (DUP<=.<? IN RANGE  - DW A ; DW B ; AFTER ( N -- N (N A B WITHIN)) ВРЪЩА ФЛАГ
  dw  P_DUP+1
N_INRANGE: ; -- (<=.<?   - DW DW AFTER 
  dw  P_RFETCHP+1, P_RFETCHP+1
N_WITHIN:       ; WITHIN ( x lo hi -- flag )
  dw P_OVER+1, P_SUB+1, P_PUSH+1, P_SUB+1, P_POP+1, P_ULESS+1, P_RET+1

    align2
N_TODIG:        ; >DIG ( char -- num -1 | ch 0 )
    dw  N_DUP_INR, $30, $3A, P_IF+1, _TODIG_ALPHA       
    dw  N_SUBLIT, $30, P_JMP+1, _TODIG_CHECK
_TODIG_ALPHA:
    dw  N_ANDLIT, $DF           ; малки букви -> главни ('A'..'Z')
    dw  N_DUP_INR, 'A', 'Z'+1, P_IF+1, N_EXPROC 
    dw  N_SUBLIT, $37           ; 'A' ($41) -> 10 ($0A)
_TODIG_CHECK:
    dw  P_DUP+1, N_NUMBASE, P_ULESS+1, P_RET+1

N_EXIT_GETNUM:  ; -- EXIT_GETNUM ( ... ch acc -- acc len_left )
  dw P_DROP+1, P_POP+1, P_INC+1, P_RET+1

N_COMPLIT:                        ; LIT,
  dw  N_RHOOK,N_COMMA   ;
  dw  N_COMPILE, N_LIT, P_RET+1
N_GETNUMC:       ; GETNUMC ( adr_lstr -- )  - COMPILE NUM LITERAL
  dw  N_RHOOK,N_COMPLIT   ;         ; CHK FOR SUCCSESS
N_GETNUM:       ; GETNUM ( adr_lstr -- num) 
  dw  N_RHOOK,N_ABORT_Q   ;         ; CHK FOR SUCCSESS
N_GETNUMZ:      ; GETNUMZ ( adr_lstr -- num len_left )  
  dw N_TONUMPTR, P_ZERO+1, N_GETCHAR, N_NUMBASE, P_AST+1, P_FOR+1, _GETNUM2
_GETNUM1:
  dw N_GETCHAR, N_TODIG, P_IF+1, N_EXIT_GETNUM   
  dw N_MULAN, N_ADD                              
_GETNUM2:
  dw P_NEXT+1, _GETNUM1
N_EXPROC:       ; -- EXPROC ( -- 0 )
N_ERR_DIG:      ; -- ERR_DIG ( -- 0 )
  dw P_ZERO+1, P_RET+1


;N_SKIPSTR:      ; ( R: RETA2 RETA1 -- RETA2 R: ALIGNED(RETA2+STR) RETA1 )  24 B
;  dw P_POP+1, P_POP+1, P_DUP+1, N_COUNT, N_ADD
;  dw P_DUP+1, P_ODD+1, N_ADD, P_PUSH+1, P_PUSH+1, P_XR+1, P_RET+1

N_PRIMITIVE?:   ; ERROR IF ODD - CAN'T  HAVE METHODS
  dw  P_DUP+1, P_ODD+1, P_SKIP+1
N_ABORT_QZ:     ; (A?0 ABORT?Z ( num -- ) ; <>0 - грешка
  dw P_ZEQ+1
N_ABORT_Q:      ; (A? ABORT? ( num -- ) ; 0 - не е грешка
  dw  N_ERRDT
  CLSTR  "?"
  dw  P_RET+1

N_ERRDT:        ; (R.
  dw P_SKIPSTR+1, P_SWAP+1
  dw P_IF+1, N_DROP, N_ERRV
N_ABORT:      ; ABORT
  dw P_INIT+1

N_ERRDOT:       ; 
  dw  N_D2P, N_IDOT, N_IDOT, P_RET+1

N_CREATE:       ; CREATE
  dw  N_LIT, N_VAR
N_CODECOM:      ; =M,   MAKE NAME & COMPILE 1 METHOD / 
  dw  N_RHOOK, N_COMMA
N_DPENTRY:      ; =H
  dw N_HERE
N_ENTRY:        ; =: ( xt -- ) ; PUSH ENTRY TO DICTIONARY
  dw N_TOKEN?, P_SWAP+1, N_XTDICT   ; PUSH TOKEN
N_PUSHSTR:      ; L">T  ( lstr -- )     
  dw  N_DUPC_, P_INC+1
N_MEMDICT:      ; S>T ( src len -- )   
  dw N_XDICT
N_PUSHMEM:        ; PUSHMEM ( src len dest -- dest' )
  dw  P_SWAP+1, P_MEMCPYM+1, P_ALD+1, P_RET+1

N_XTDICT:     ; >T    ( A -- )
  dw N_XDICT
N_STM:        ; !-    ( W A -- A-2 )
  dw P_PUSH+1,P_WBB+1,P_CRSTM+1,P_CRSTM+1,P_POP+1,P_RET+1

;N_CSTM:       ; C!-   ( C A -- A-1 )
;  dw P_PUSH+1,P_CRSTM+1,P_POP+1,P_RET+1
  
N_ONSTART:
  dw  N_DP, N_STR, N_MEMDICT;, P_ZERO+1, P_WBB+1 ; 0 0 EVAL
  dw  N_TIB, P_ZERO+1
  dw  N_CSLIT  ; N_CSLIT - PUSH ADR & SKIPSTR
  CLSTR "VOCAB"
  dw  N_RHOOK,N_INCLUDE+4
  dw  N_TOINIT    ; EXECUTES INCLUDE & CONTINUE WITH MAIN LOOP --> EVAL
  dw  N_TIB, N_LLEN, N_ACCEPT, P_RET+1 

; =====================================================================
; ZACCEPT ( a l -- l2 ) за 6502 Micro-Forth VM
; Каскада за изход чрез fall-thru: ZACCX3 -> ZACCX2 -> ZACCX1 -> P_RET+1
; =====================================================================

    align2
N_ZACCX3:
    dw  P_RDROP+1      ; сваля ch от R-стека, fall-thru в N_ZACCX2
N_ZACCX2:
    dw  P_RDROP+1      ; сваля ADR от R-стека, fall-thru в N_ZACCX1
N_ZACCX1:
    dw  P_RDROPX+1      ; сваля MAXADR от R връща от ZACCEPT с NEWLEN (l2) на стека

N_ZACCEPT:              ; (ACPT ( a l -- A NEWL )
  dw  N_XSPC    ; SPACE AFTER INPUT
    dw  P_OVER+1        ; ( a l a )
    dw  P_SWAP+1        ; ( a a l )   - DUPLICATE OF ADDRESS
    
    ; Вход: ( A A l ) -> R: MAXADR ADR | стек: ( NEWLEN=0 )
    dw  P_OVER+1          ; ( a l a )
    dw  N_ADD           ; ( a MAXADR )
    dw  P_PUSH+1        ; R: MAXADR        | стек: ( a )
    dw  P_PUSH+1        ; R: MAXADR ADR    | стек: ( a )
    dw  P_ZERO+1        ; ( 0 ) -> NEWLEN = 0
    dw  P_SKIP+1
_STARTACC0:
    dw  P_RDROP+1       ; сваля ch от R-стека, fall-thru в _STARTACC
_STARTACC:
    dw  P_I+1           ; ( NEWLEN ADR )
    dw  P_J+1           ; ( NEWLEN ADR MAXADR )
    dw  P_SUB+1           ; ( NEWLEN (ADR-MAXADR) )
    dw  P_IF+1, N_ZACCX2    ; при ADR == MAXADR -> изход през ZACCX2
    dw  N_KEY           ; ( NEWLEN ch )
    dw  P_PUSH+1        ; R: MAXADR ADR ch | стек: ( NEWLEN )
    dw  P_I+1           ; ( NEWLEN ch )
    dw  N_SUBLIT, 13    ; CR = 13? ; ( NEWLEN (ch-13) )
    dw  P_IF+1, N_ZACCX3    ; при ch == 13 -> изход през ZACCX3
    dw  P_I+1           ; ( NEWLEN ch )
    dw  N_SUBLIT, 8     ; BS = 8 ?
    dw  P_ZEQ+1         ; -1 при ch == 8, 0 иначе
    dw  P_IF+1, _NO_BS

    ; --- Обработка на BS (8) ---
    dw  P_DUP+1         ; ( NEWLEN NEWLEN )
    dw  P_RDROP+1       ; R: MAXADR ADR (сваля ch) | стек: ( NEWLEN NEWLEN )
    dw  P_IF+1, _BS_DONE    ; ако NEWLEN == 0 -> направо към _STARTACC
    dw  N_CSDOT
    db  3,8,32,8        ; 8 EMIT SPACE  8 EMIT
    dw  P_DEC+1         ; NEWLEN - 1
    dw  P_RDECR+1       ; R1- : връща ADR с 1 назад
_BS_DONE:
    dw  P_JMP+1, _STARTACC
_NO_BS:
    ; --- Филтър 31 I < (истина при I > 31) ---
    dw  N_LIT, 31       ; ( NEWLEN 31 )
    dw  P_I+1           ; ( NEWLEN 31 ch )
    dw  P_ULESS+1       ; ( NEWLEN (31 < ch) ) -> -1 при ch > 31, 0 при ch <= 31
    dw  P_IF+1, _STARTACC0  ; при ch <= 31 -> чисти ch и повтаря

    ; --- Запис и ехо на печатаем символ ---
    dw  P_I+1           ; ( NEWLEN ch )
    dw  N_EMIT          ; ( NEWLEN )
    dw  P_POP+1         ; R: MAXADR ADR | стек: ( NEWLEN ch )
    dw  P_CRSTOREP+1    ; записва ch в (ADR) и прави ADR++ -> ( NEWLEN )
    dw  P_INC+1         ; ( NEWLEN+1 )
    dw  P_JMP+1, _STARTACC

; : XEP   XR EXECUTE POP ;
; : TUCK XEP DUP ;

    align2
P_INIT:               ; (ABORT
    cld               ; FIX: ADC/SBC изискват двоичен режим
    nop               ; (запазва JSR TO4TH на НЕЧЕТЕН адрес)
    ldx     #0
    stx     PC_LO     ; ВИНАГИ 0
    dex
    txs               ;  S - ВИНАГИ НЕЧЕТНО
    dex
    stx     RSP_X     ; = 254 (RSP_X ЧЕТНО 128..254) return stack (grows down / CIRCULAR)

    jsr TO4TH  
    dw  INITER
_MAIN:
    dw  N_INITED    ; N_ONSTART  / LINEIN
    dw  N_EVAL, N_OK, P_JMP+1, _MAIN

INITER:
    dw  N_LPAR    ; TO INTERPRET
    dw  N_SET_ACCEPT  
; THERE IS NO NEED TO CHANCHE EMIT & KEY IF INCLUDE WORKS
; EMIT & KEY ARE LIKE BIOS INT
    dw  N_DEC  ; BASE := 10
    dw  P_RET+1, P_RET+1, P_RET+1, P_RET+1, P_RET+1, P_RET+1, P_RET+1, P_RET+1

; =====================================================================
; FORTH КОД - КРАЙ  
; =====================================================================

_END_CODE: 
  dw  FINAL-_END_CODE-2
  db  2,"=:"
  dw  N_ENTRY
  db  2,92,96            ; \`  (92 = \ , 96 = `)
  dw  N_TILEND
  db  1,92               ; \
  dw  N_TILEND
  db  0

FINAL:
