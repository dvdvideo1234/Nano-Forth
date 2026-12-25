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
;       0       1       2       3       +
;       jmp     +2/     DUP     J           ;   MINIMAL COMMANDS
;       if      +*      XA      XR      +4
;       if-     -/      PUSH    @R+     +8
;       ;       NAND    POP     !R+     +12

PC_LO   EQU     $10     ; (PC_LO) MUST BE 0
PC_HI   EQU     $11
SRC_LO  EQU     $12
SRC_HI  EQU     $13
AR_LO   EQU     $14
AR_HI   EQU     $15
LEN_LO  EQU     $16
LEN_HI  EQU     $17
RSP_X   EQU     $18
PCY     EQU     $19     ; REAL PC_LO
TMP     EQU     $1A
TMP2    EQU     $1B
COUT    EQU     $FDED

    ORG $800

    jmp     P_INIT

    ALIGN   2
N_LIT:        ; LIT
  DW  P_RFETCHP+1,P_RET+1

N_RHOOK:       
; INJECT - ПОДПЪХВАНЕ НА АДРЕС ЗА ВРЪЩАНЕ -  САМО ЗА N_
  DW  P_RFETCHP+1, P_XR+1, P_PUSH+1, P_RET+1

N_CNST:         ; (CNST  - GET METHOD
  DW P_DOES+1
N_FETCH:        ; @
  DW  P_PUSH+1,P_RFETCHP+1,P_RDROPX+1

N_TOVAL:      ; (TOVAL  - SET METHOD
  DW P_DOES1+1
N_STORE:      ; !
  DW  P_PUSH+1,P_RSTOREP+1,P_RDROPX+1

N_DOPOINT:         ; (GTPNT  - GET METHOD
  DW  P_DOES+1
N_@EXECUTE:
  DW  N_FETCH, P_PUSH+1, P_RET+1

N_SETPOINT:         ; (STPNT  - SET METHOD
  DW P_DOES1+1, P_XR+1, P_RSTOREP+1, P_RDROPX+1

N_@ADDRET:
  DW  P_RFETCHP+1, N_ADD, P_RDROPX+1

;----------------------------------------------------
; SPECIAL
;----------------------------------------------------

P_RETCODE:      ; (;#  - СЛЕД  НЕГО - fall-thru  валиден машинен код за примитив
    JSR   RPOP
    STA   PC_HI
    STY   PCY

    ALIGN   2
P_TOCODE:       ; (#  - СЛЕД  НЕГО - fall-thru  валиден машинен код за примитив
    LDA   PC_HI
    STA   TMP
    JMP   (PCY)

    ALIGN   2
N_DEFER:        ; (DEFER ; fall-thru 
  DW  P_DOES+1
N_@EXEC:        ; @EXEC
  DW  N_FETCH,P_RETCODE+1   ; fall-thru 

    ALIGN   2
P_EXEC:         ; EXEC
  PLA
  TAX
  LSR
  PLA    ; РАЗГЛЕЖДАМЕ A:X:C КАТО ТОКЕН
  JMP     NEX2

CALNXT:
  PLA
  TAY
  PLA
  JSR   RETAY

NEX:
    LDY     PCY
NEX1:
    LDA     (PC_LO),Y
    TAX
    LSR
    INY
    LDA     (PC_LO),Y
    INY     ; РАЗГЛЕЖДАМЕ A:X:C КАТО ТОКЕН
    BNE     NEX2
    INC     PC_HI
NEX2:
    BCC     NEST

            ;  ЗА ВСИЧКИ ПРИМИТИВИ  CARRAY=1
    DEX
    STY     PCY
    STX     JA_LO 
    STA     JA_HI
    DB      $4C     ; JMP     
JA_LO DB 0
JA_HI DB 0

NEST:
    PHA
    TXA
    PHA
    LDA     PC_HI
    JSR     RPUSH
    PLA
    TAY
    PLA
@SETPCHI:
    STA     PC_HI
    JMP     NEX1

    ALIGN   2
P_DROPX:        ; DROP;
    PLA                             
    PLA                             
P_RET:
    JSR     RPOP
    jmp     @SETPCHI

    ALIGN   2
P_RDROPX:       ; RDROP;
    JSR     RPOP
    jmp     P_RET

    ALIGN   2
P_IFM:          ; (IF-
    SEC
    PLA      
    SBC     #1                      ; lo
    TAX
    PLA                             ; hi
    SBC     #0
    PHA
    ASL
    TXA
    PHA
    BCS     P_SKIP               
    JMP     P_JMP

    ALIGN   2
P_IF:             ; (IF
    PLA                             ; lo
    STA     TMP
    PLA                             ; hi
    ORA     TMP                     ; zero test
    BNE     P_SKIP

    ALIGN   2
P_JMP:            ; (BR
    LDA     (PC_LO),Y   ; ВИНАГИ Е ЧЕТЕН Y
    TAX
    INY
    LDA     (PC_LO),Y
    STX     PCY
    STA     PC_HI
    jmp     NEX

    ALIGN   2
P_FOR:              ; (FOR (СЛЕДВАНО ОТ ЧЕТЕН АДРЕС)
    PLA                             ; lo
    TAY
    PLA                             ; hi
    JSR     RPUSH   ; ПОЛЗВА РЕГИСТЪР Y
    LDY     PCY     ; ЗАРЕЖДАНЕ НА РЕГИСТЪР Y
    jmp     P_JMP

    ALIGN   2       ; IF RTOP-- < 0 THEN (JMP ELSE (SKIP 
P_NEXT:             ; (NEXT  (СЛЕДВАНО ОТ ЧЕТЕН АДРЕС) -- fall-thru R_DROP P_SKIP ON NEGATIVE ON RS
    LDX     RSP_X
    JSR     DECR    ; НЕ ПОЛЗВА РЕГИСТЪР Y
    LDA     1,X
    BPL     P_JMP
    JSR     RPOP    ; ПОЛЗВА РЕГИСТЪР Y
    LDY     PCY     ; ЗАРЕЖДАНЕ НА РЕГИСТЪР Y

    ALIGN   2
P_SKIP:             ; SKIP  -  ПРОПУСКА ТОКЕН ОТ ПОТОКА
    INY
    INY
    BNE     NOINC1
    INC     PC_HI
NOINC1:
    jmp     NEX1

TO4TH:       ;  извикване НА VM (JSR) към този адрес  ДА СТАВА ОТ НЕЧЕТЕН АДРЕС
    PLA 
    TAY
    PLA      
    STA     PC_HI
    INY
    BNE     NOINCHI               
    INC     PC_HI
NOINCHI: 
    Jmp     NEX1                        

    ALIGN   2
P_DEC:
    TSX
    INX
    LDA     $0100,X 
    BNE     NODEC
    DEC     $0101,X                
NODEC:
    DEC     $0100,X      
    Jmp     NEX1                        
          
    ALIGN   2
P_INC:
    TSX
    INX
    INC     $0100,X      
    BNE     NOINC
    INC     $0101,X                
NOINC:
    Jmp     NEX1                        
          
    ALIGN   2
P_NOT:
    LDA     #255
    PHA
    PHA
P_XOR:
    PLA
    TSX
    INX
    INX
    EOR     $0100,X                 ; Коригирано от XOR към EOR
    STA     $0100,X                 
    PLA
    EOR     $0101,X                 ; Коригирано от XOR към EOR
    STA     $0101,X                 
    Jmp     NEX1                      

    ALIGN   2
P_PUSH:
    PLA                             ; lo
    TAY
    PLA                             ; hi
    JSR     RPUSH
    JMP     NEX



    ALIGN   2
P_DOES2:
    JSR   RINC2

    ALIGN   2
P_DOES1:
    JSR   RINC2

    ALIGN   2
P_DOES:
P_POP:
    JSR     RPOP
    JMP     PHAY

    ALIGN   2
P_OVER:
    TSX
    INX
    INX
    DB      $A9   ; SKIP CODE BYTE

    ALIGN   2
P_DUP:
    TSX
    INX
    LDY     $0100,X 
    LDA     $0101,X
    JMP     PHAY

    ALIGN   2
P_NIP:
    PLA                             ; lo
    TAY
    PLA                             ; hi
    TAX
    PLA                             
    PLA 
@PHXY:                            
    TXA   
    PHA
    TYA   
    PHA
    JMP     NEX

    ALIGN   2
P_WBB:      ; W>BB ( W -- BLO BHI)
    PLA
    TAY
    PLA
    TAX
    LDA   #0
    PHA
    TYA   
    PHA
@PH0X:
    LDA   #0
@PHAX:                            
    PHA
    TXA
    PHA
    JMP     NEX

    ALIGN   2
P_CRSTM:       ; C!R-
    LDX     RSP_X
    JSR     DECR
    PLA
    STA     (0,X)
    JMP     P_DROP+1

    ALIGN   2
P_DROP:     ; DROP
    PLA  
    PLA                             
    JMP     NEX

    ALIGN   2
P_CRSTOREP:           ; C!R+
    LDX     RSP_X
    PLA
    JSR     STAT
@CDROP:                           
    PLA                             
    JMP     NEX


    ALIGN   2
P_I:      ; I
    LDX     RSP_X
    JMP     @ZPUSH

    ALIGN   2
P_J:      ; J
    LDX     RSP_X
    INX     
    INX     
    BMI     @ZPUSH
    LDX     #128
@ZPUSH:
    LDA     1,X                     ; 2nd element hi
    LDY     0,X                     ; 2nd element lo
    JMP     PHAY

    ALIGN   2
P_ALD:            ; A@
    LDX     #AR_LO
    BNE     @ZPUSH

    ALIGN   2
P_AFETCHP:        ; @A+
    LDX   #AR_LO
    JMP   @FETCHP

    ALIGN   2
P_RFETCHP:        ; @R+
    LDX     RSP_X
@FETCHP:
    JSR     LDD
    JMP     PHAY

    ALIGN   2
P_CRFETCHP:        ; C@R+
    LDX     RSP_X
@CFETCHP:
    JSR     LDAT
@PH0A:
    TAY
@PH0Y:
    LDA     #0
PHAY:
    PHA
    TYA
    PHA
    JMP     NEX

    ALIGN   2
P_ODD:          ; ODD
    PLA                             ; lo
    LSR
    PLA                             ; hi
    NOP
P_ONE:        ; CARRY SET ON PRIMITIVES                  
@CARRY_I:     ; CARRY TO INT
    LDA     #0
    ROL
    TAY
    JMP     @PH0Y

    ALIGN   2
P_AST:      ; A!
    LDX     #AR_LO
@ZP_ST:
    PLA
    STA     0,X
    PLA
    STA     1,X
    JMP     NEX1

    ALIGN   2
P_ASTOREP:           ; !A+               
    LDX     #AR_LO
    jmp     @storeP

    ALIGN   2
P_RSTOREP:           ; !R+
    LDX     RSP_X
@storeP:
    PLA
    JSR     STAT
    PLA
    JSR     STAT
    JMP     NEX

    ALIGN   2
P_XR:                 ; XR ( A R: B  -- B R: A )
    LDX     RSP_X
    PLA                             ; data TOS lo
    TAY
    PLA                             ; data TOS hi
    STA     TMP
    LDA     1,X
    PHA
    LDA     0,X
    PHA
    LDA     TMP
    STA     1,X
    STY     0,X
    JMP     NEX

    ALIGN   2
P_XA:
    LDX     RSP_X
    LDA     AR_LO
    LDY     0,X
    STY     AR_LO
    STA     0,X
    LDA     AR_HI
    LDY     1,X
    STY     AR_HI
    STA     1,X
    JMP     NEX

    ALIGN   2
P_NAND:
    PLA
    TSX
    INX
    INX
    AND     $0100,X                 ; NXT_LO
    EOR     #$FF                    ; NAND lo
    STA     $0100,X                 ; TOP_LO = sum lo
    PLA
    AND     $0101,X                 ; NXT_HI
    EOR     #$FF                    ; NAND HI
    STA     $0101,X                 ; NXT_HI
    JMP     NEX

    ALIGN   2
P_P2DIV:          ; +2/    (A B -- (A+B) (CARRY:(A+B) SHR 1)  )
    PLA
    TSX
    INX
    INX
    CLC
    ADC     $0100,X                 ; NXT_LO
    STA     $0100,X                 ; TOP_LO = sum lo
    TAY
    PLA
    ADC     $0101,X                 ; NXT_HI
    STA     $0101,X                 ; NXT_HI
    ROR                             ; TOP_HI
    PHA
    TYA
    ROR                             ; TOP_LO
    PHA
    JMP     NEX

    ALIGN   2
P_UMMUL:          ; UM*
    JSR   @GETW ; TOP  Е В SRC
    LDY   #16
@MULLP:
    LDA     $0100,X                 ; NXT_LO         
    LSR
    BCC     PMUL_SHIFT              ; C=0 -> NXT was even -> skip add
    CLC
    LDA     SRC_LO                  ; TOP_LO
    ADC     AR_LO
    STA     SRC_LO
    LDA     SRC_HI                  ; TOP_HI
    ADC     AR_HI
    STA     SRC_HI
PMUL_SHIFT:
    ROR     SRC_HI                 ; TOP_HI
    ROR     SRC_LO                 ; TOP_LO
    ROR     $0101,X                 ; NXT_HI 
    ROR     $0100,X                 ; NXT_LO
    DEY
    BNE     @MULLP
@LDSRC:
    LDX     #SRC_LO
    JMP     @ZPUSH

    ALIGN   2
P_DEPTH:
    TSX
    TXA
    EOR     #255       ; Коригирано от XOR към EOR
    LSR
    TAY
    LDA     #0
    JMP     PHAY

    ALIGN   2
P_UMDIVMOD:     ; UM/MOD
    JSR   @GETW ; TOP  Е В SRC,    TSX,    INX
    LDY   #16
@DIVLP:
    ASL     $0100,X                 ; NXT_LO
    ROL     $0101,X                 ; NXT_HI
    ROL     SRC_LO                  ; TOP_LO
    ROL     SRC_HI                  ; TOP_HI 
    SEC
    LDA     SRC_LO                  ; TOP_LO
    SBC     AR_LO
    STA     TMP                       
    LDA     SRC_HI                  ; TOP_HI
    SBC     AR_HI
    BCC     @1DIV_DONE               ; borrow -> TOP < AREG -> skip
    STA     SRC_HI                 ; TOP_HI
    LDA     TMP
    STA     SRC_LO                 ; TOP_LO
    INC     $0100,X                ; NXT_LO
@1DIV_DONE:
    DEY
    BNE     @DIVLP
    JMP     @LDSRC

    ALIGN   2
P_SWAP:
    PLA     
    TAY
    PLA
    TAX
    PLA
    STA     TMP 
    PLA
    STA     TMP2 
    TXA
    PHA
    TYA
    PHA
@TMPBACK:
    LDX     #TMP
    JMP     @ZPUSH

    ALIGN   2
P_MEMCPY:      ; CMOVE
    JSR     @GET3W          ; 1. Pull Source, Dest, and Length from stack
    LDX     LEN_HI          ; 2. Load high byte of length into X (page counter)
    INX
    LDY     LEN_LO          ; 3. Load low byte of length into Y (byte counter)
    BEQ     @ENDCPY         ; If low byte is 0, skip to multi-page handling
    JSR     @FIXUP          ; 4. Adjust base pointers for upward Y-indexing trick
    BCS     @ODDA

@EVENA:
    LDA     (SRC_LO),Y      ; Read byte from source
    STA     (AR_LO),Y       ; Write byte to destination
    INY
@ODDA:
    LDA     (SRC_LO),Y      ; Unrolled loop for speed
    STA     (AR_LO),Y
    INY
    BNE     @EVENA          ; Loop until Y wraps around ($00)
    
    INC     AR_HI           ; Move destination pointer to next 256-byte page
    INC     SRC_HI          ; Move source pointer to next 256-byte page
@ENDCPY:
    DEX                     ; Decrement high-byte page counter (X)
    BNE     @EVENA          ; If more pages remain, continue copying
    JMP     NEX             ; Return to VM interpreter loop


    ALIGN   2
P_MEMCPYM:     ; CMOVE>
    JSR       @GET3W          ; 1. Извлича Source, Dest (в AR) и Length от стека
    CLC
    LDA       SRC_HI
    ADC       LEN_HI          ; Прибавя старшия байт на дължината към източника
    STA       SRC_HI          ; Сега SRC сочат към КРАЯ на източника
    LDX       LEN_HI          ; X става брояч на пълните 256-байтови страници
    INX                       ; Увеличаваме с 1 заради логиката на цикъла
    LDY       LEN_LO          ; Y става байтов брояч в рамките на текущата страница
    BEQ       @MCPYM          ; Ако ниският байт е 0, пропускаме байтовото копиране

    JSR       @FIXDN          ; Настройва началните позиции за декрементиране
    BCC       @EVENA2         ; Условни скокове за оптимизация на нечетни/четни дължини
    BCS       @ODDA2          ; Условни скокове за оптимизация на нечетни/четни дължини

@EVENA0:
    DEC       AR_HI           ; Слизаме една страница надолу (напред към по-ниски адреси)
    DEC       SRC_HI          ; за източника и дестинацията
@EVENA2:
    DEY                       ; Декрементираме байтовия индекс Y
    LDA       (SRC_LO),Y      ; Четем байт от източника (отзад напред)
    STA       (AR_LO),Y       ; Записваме го в дестинацията
@ODDA2:
    DEY                       ; Втори декремент за развиване на цикъла (unrolling)
    LDA       (SRC_LO),Y      ; Четем следващия байт назад
    STA       (AR_LO),Y       ; Записваме го
    TYA
    BNE       @EVENA2         ; Ако Y не е станал 0, повтаряме цикъла в същата страница
@MCPYM:
    DEX       
    BNE       @EVENA0 
    JMP       NEX             ; AR СОЧИ НАЧАЛОТО НА DEST

; =====================================================================
; HELPERS
; =====================================================================

@FIXUP:
    TYA
    EOR       #255
    TAY
    INY
    STY       LEN_LO
    LDA       SRC_LO
    SEC   
    SBC       LEN_LO     
    STA       SRC_LO
    BCS       @FIXDN
    DEC       SRC_HI
@FIXDN:
    LDA       AR_LO
    SEC   
    SBC       LEN_LO     
    STA       AR_LO
    BCS       @OKDST
    DEC       AR_HI
@OKDST:
    TYA
    LSR
    RTS


    ; (Може да се доразпише прецизно спрямо това дали TOS е в регистри/PLA или изцяло в хардуерния стек)

;    ALIGN   2
;P_RDECR:
;    JSR     CALNXT
;    LDX     RSP_X

DECR:
    LDA     0,X
    BNE     @DECR
    DEC     1,X
@DECR:
    DEC     0,X
    RTS

RPOP:             ; връща  A:Y
    LDX     RSP_X
    LDA     1,X
    LDY     0,X
    INX     
    INX     
    BMI     RPH2
    LDX     #128
RPH2:
    STX     RSP_X
    RTS

RPUSH:             ; ПРИЕМА  A:Y
    LDX     RSP_X
    DEX     
    DEX     
    BMI     RPH1
    LDX     #254
RPH1:
    STA     1,X
    STY     0,X
    STX     RSP_X
    RTS

STAT:   
    STA     (0,X)                   ; STORE BYTE INDIRECT
    JMP     INRZ        
         
LDD:              ; връща  A:Y
    LDA     (0,X)                   ; LOAD INDIRECT (RX) WORD
    TAY
RINC2:
    JSR     INRZ
LDAT:   
    LDA     (0,X)                   ; LOAD INDIRECT (RX) BYTE
INRZ:                       ; INCR RX
    INC     0,X                     
    BNE     @INR2                   
    INC     1,X
@INR2:   
    RTS

    ALIGN   2
P_NEXTDEA:    ; >DEA  (AR) -- (AR)
    JSR     CALNXT
DIN_STEP:     ; ДЪЛЖИНА НА ИМЕ <= 252
    LDY     #0
    LDA     (AR_LO),Y   
    BEQ     @DIN
    LDA     #2              
@DSTEP:   
    LDY     #0
    SEC
    ADC     (AR_LO),Y            
    ADC     AR_LO
    STA     AR_LO
    BCC     @DIN
    INC     AR_HI
    CLC
@DIN:
    RTS

@AFTER:   ; NAME
  LDA   #0
  BEQ   @DSTEP

@GET3W:
    CLC
    LDA     #0
    ORG $-1
@GETW:
    SEC
    PLA
    TAY
    PLA
    TAX
    BCS   @1W
    PLA
    STA     LEN_LO
    PLA
    STA     LEN_HI
    PLA
    STA     AR_LO 
    PLA
    STA     AR_HI 
@1W:
    PLA
    STA     SRC_LO
    PLA
    STA     SRC_HI
    TXA
    TSX
    INX
RETAY:
    PHA
    TYA
    PHA
    RTS



    ALIGN   2
N_EQU:      ; =
    DW  N_SUB, P_RETCODE+1
P_ZEQ:      ; 0=
    PLA                             ; lo
    STA     TMP
    PLA                             ; hi
    ORA     TMP                     ; zero test
    BEQ     P_MONE

    ALIGN   2
P_ZERO:     ; 0
    SEC
    DB      $A9   ; SKIP CODE BYTE
    
    ALIGN   2
P_MONE:     ; -1
  CLC
@CARRY_F:   ; CARRY TO FLAG
    LDA     #0
    SBC     #0
    PHA
    PHA
    JMP     NEX

    ALIGN   2
N_LESS:      ; <
    DW  N_SUB, P_RETCODE+1
P_ZLESS:          ; 0<
    PLA                             ; lo
    PLA                             ; hi
    ASL
    JMP     @CARRY_F

    ALIGN   2
P_PARS:
    ; Извличаме входните параметри през @GET3W:
    ; - LEN <- LTIB (ОСТАТЪЧНА Дължина на буфера)
    ; - AR  <- ETIB-LTIB (НАЧАЛО на буфера)
    ; - SRC <- знака-разделител
    JSR     @GET3W

    ; 1. Взимаме знака-разделител директно от SRC_LO
    ; 2. Започваме да търсим началото на токена (проскачаме разделителите)
@PARS_SKIP:
    LDA     LEN_HI
    ORA     LEN_LO
    BEQ     @SKIP_END     ; Край на буфера
    LDX     #LEN_LO
    JSR     DECR

    LDX     #AR_LO
    JSR     LDAT
    CMP     SRC_LO          ; Съвпада ли с разделителя?
    BEQ     @PARS_SKIP
    JSR     DECR

@SKIP_END:
    ; Запазваме началния адрес на токена 
    LDA     AR_HI
    PHA                     ; Пазим началото HI
    LDA     AR_LO
    PHA                     ; Пазим началото LO
    ; НАТРУПАНА ДЪЛЖИНА В Y
    LDY   #255

@PARS_LOOP:
    INY                     ; БРОИМ СИМВОЛИТЕ
    LDA     LEN_HI
    ORA     LEN_LO
    BEQ     @PARS_FINISH    ; Край на буфера
    LDX     #LEN_LO
    JSR     DECR

    LDX     #AR_LO
    JSR     LDAT
    CMP     SRC_LO          ; Съвпада ли с разделителя?
    BNE     @PARS_LOOP    ; Да -> край на токена
;    JSR     DECR

@PARS_FINISH:
    ; 1. Адрес (начало на низа)
    ; 2. Дължина на низа
    ; 3. Оставащи байтове 

    LDA   #0
    PHA       ; Второ бутаме Дължината на низа 
    TYA
    PHA

    ; Трето бутаме Оставащите байтове (LEN_HI, LEN_LO)
@PUSHLEN:
    LDX     #LEN_LO
    JMP     @ZPUSH

; ПРИМИТИВ: MAKE  ( ОТКЪДЕ КОЛКО ( ДО 254 ) КЪДЕ -- КЪДЕ )
; =====================================================================

    ALIGN   2
P_MAKE:
    ; 1. Извличаме параметрите от стека през @GET3W
    ;    (SRC получава ОТКЪДЕ, AR получава КОЛКО, LEN получава КЪДЕ)
    JSR     @GET3W      

    ; 2. Записваме дължината (AR) в първия байт на дестинацията (LEN) (C!+)  ДО 254 БАЙТА
    LDY     #0
    LDA     AR_LO      
    STA     (LEN_LO),Y      
    TAX                 ; Прехвърляме дължината в X за брояч на цикъла
    BEQ     @m_term     ; Ако дължината е 0, отиваме директно към терминатора

@m_loop:
    LDA     (SRC_LO),Y  ; Четем от източника с текущия индекс Y
    INY                 ; Увеличаваме Y (прескачаме дължината и движим дестинацията)
    STA     (LEN_LO),Y ; Записваме в дестинацията
    DEX                 ; Декрементираме брояча в X
    BNE     @m_loop     ; Ако не е нула, продължаваме

@m_term:
    INY
    LDA     #'`'
    ; 3. Y в края со?чи идеално към първото свободно място за нулевия байт
    STA     (LEN_LO),Y   
    LDX     #LEN_LO
    JMP     @PUSHLEN      ; 4. Връщаме крайния адрес (LEN) обратно на стека ( -- КЪДЕ )

  ALIGN 2
P_DECBYTE:
    LDA     #254 ; + CARRY = 255 - DEC
    BNE @INCDEC

    ALIGN   2
P_INCBYTE:      ; C SET
    LDA     #0 ; + CARRY = 1 - INC
@INCDEC:
    LDX     RSP_X
    ADC     (0,X)
    STA     (0,X)
    JMP     NEX
; =====================================================================
; ПРОМЕНЛИВИ
; =====================================================================

N_XLTIB:      ; (GET/SET METHOD)
  DW N_LTIB, N_EX
N_TOLTIB:     ; (SET METHOD)
  DW N_TOVAL
N_LTIB:       ; (GET METHOD) ДЪЛЖИНА НА TIB
  DW N_CNST, $0200   

N_TOETIB:     ; (SET METHOD)
  DW N_TOVAL
N_ETIB:       ; (GET METHOD) КРАЙ НА TIB
  DW N_CNST, $0280   



N_XDICT:
  DW N_DICT,N_EX
N_TODICT:
  DW N_TOVAL
N_DICT:     ; НАЧАЛО НА РЕЧНИКА
  DW N_CNST,$8000

N_XNUMPTR:
  DW N_NUMPTR,N_EX
N_TONUMPTR 
  DW N_TOVAL
N_NUMPTR 
  DW N_CNST,FINAL

N_GETCHAR:
  DW  N_XNUMPTR   ; fall-thru без ; -> направо в C@+
N_C@P:            ; C@+ 
  DW  P_PUSH+1, P_CRFETCHP+1, P_POP+1, P_RET+1

N_TONUMBASE:    ; (SET METHOD)
  DW  N_TOVAL
N_NUMBASE:      ; КОНСТАНТА (НАЧАЛНА СТОЙНОСТ 10)
  DW  N_CNST, 10


N_XDP:      ;  ИГРАЕ РОЛЯТА НА ОБВИВКА
  DW N_DP
  ; SOME INITIALIZAION ABOVE
  DW N_EX
  ; SOME FINALIZAION AFTER
N_TODP:
  DW N_TOVAL
N_DP:         ; КРАЙ НА КОДА
  DW N_CNST, @END_CODE

N_ERRV:
  DW  N_DEFER, N_DROP
N_ACCEPT:
  DW  N_DEFER, N_NOP
N_OK:
  DW  N_DEFER, N_NOP
N_EMIT:
  DW  N_DEFER, N_DROP


N_TOFIND:
  DW  N_SETPOINT        ; (STPNT  - SET METHOD
N_FOUND:
  DW  N_DOPOINT         ; (GTPNT  - GET METHOD
  DW  0   ; PENDING INITIALIZATION


N_TOINIT:
  DW  N_SETPOINT        ; (STPNT  - SET METHOD
N_INITED:
  DW  N_DOPOINT         ; (GTPNT  - GET METHOD
  DW  N_ONSTART       ; MUST BE INITIALIZATED

; =====================================================================
; ДОБАВЕНИ ПРИМИТИВИ 
; =====================================================================

    ALIGN   2
N_DUPC@:      ; DUPC@
  DW  P_DUP+1
N_C@:         ; C@
  DW  P_PUSH+1,P_CRFETCHP+1,P_RDROPX+1
N_COUNT:      ; COUNT
  DW  P_PUSH+1,P_CRFETCHP+1,P_XR+1,P_POP+1,P_RET+1
N_EX:         ; EX
  DW P_POP+1,P_XR+1
N_EXECUTE:    ; EXECUTE
  DW  P_PUSH+1,P_RET+1

N_MROT:       ; -ROT
  DW  N_ROT
N_ROT:        ; ROT
  DW  P_PUSH+1,P_SWAP+1,P_POP+1,P_SWAP+1,P_RET+1
N_ASTORE:     ; А!
  DW  P_PUSH+1,P_XA+1,P_RDROPX+1
N_AFETCH:     ; А@
  DW  P_XA+1,P_I+1,P_XA+1,P_RET+1
N_NEG:          ; NEG
  DW  P_DEC+1,P_NOT+1,P_RET+1
N_NAND:           ; NAND
  DW  P_NAND+1
N_NOP:            ; NOP
  DW  P_RET+1

;N_GETFREEMEM:
;  DW N_DICT,N_DP      ; ВЕКТОРИЗИРАНИ ПРОМЕНЛИВИ
N_SUBLIT:
  DW  P_RFETCHP+1
N_SUB:            ; -
  DW  N_NEG,P_P2DIV+1,P_DROPX+1

N_2MUL            ; 2*
  DW  P_DUP+1
N_ADD:            ; +
  DW  P_P2DIV+1
N_DROP:           ; DROP
  DW  P_DROPX+1

N_2DIV            ; 2/
  DW  P_ZERO+1
N_AVG:            ; AVG
  DW  P_P2DIV+1, P_NIP+1, P_RET

N_WARY:           ; PRIMITIVE  WORD ARRAY (  INDEX -- ADDRESS )
  DW  N_2MUL
N_BARY:           ; PRIMITIVE  BYTE ARRAY (  INDEX -- ADDRESS )
  DW  P_POP+1,P_JMP+1,N_ADD

N_SKIP?:
  DW  P_DUP+1, P_ZEQ+1, P_IF, N_NOP, P_RFETCHP+1
N_DROP2:
  DW  P_NAND+1,P_DROPX+1

N_TIMES:          ; ( XT-ADR (ЧЕТЕН)  CNT -- )  -  ИЗПЪЛНЯВА XT  CNT ПЪТИ
	dw P_push+1,P_xr+1
N_xTIMES:
  DW P_FOR+1,@@LP2
@@LP1   DW P_J+1,N_EXECUTE
@@LP2	  DW P_NEXT+1,@@LP1,P_RDROPX+1

N_MUMUL:
  DW P_AST+1,P_ZERO+1,P_UMMUL+1,P_RET+1 
N_UMDIVMOD:
  DW P_AST+1,P_ZERO+1,P_UMDIVMOD+1,P_RET+1 

N_MULAN:     ; A* ( U B -- U*A B )
  DW  N_XEP
N_MULA:     ; A* ( U -- A*U )
  DW  P_ZERO+1,P_UMMUL+1,P_DROPX+1
  
N_COMPILE:      ; COMPILE
  DW  P_RFETCHP+1
N_COMMA:      ; ,
  DW  N_XDP
N_STP:        ; !+
  DW  P_PUSH+1,P_RSTOREP+1,P_POP+1,P_RET+1

N_COMMAB:      ; ,
  DW  N_XDP
N_STPB:        ; !+
  DW  P_PUSH+1,P_CRSTOREP+1,P_POP+1,P_RET+1

N_XTDICT:
  DW N_XDICT
N_STM:        ; !-
  DW P_PUSH+1,P_WBB+1,P_CRSTM+1,P_CRSTM+1,P_POP+1,P_RET+1

N_CSTM:       ; C!-
  DW P_PUSH+1,P_CRSTM+1,P_POP+1,P_RET+1
  
; =====================================================================
; ПРЕВОД НА ДУМАТА EVAL
; : EVAL DUP TOLTIB + TOETIB BEGIN TOKEN DUP C@ (IF N_DROP FOUND OPER @EXEC AGAIN ;
; =====================================================================

N_EVAL:
    DW  P_DUP+1             ; DUP - дублираме началото на TIB
    DW  N_TOLTIB            ; TOLTIB - записваме в LTIB
    DW  N_ADD               ; + - събираме с дължината
    DW  N_TOETIB            ; TOETIB - установяваме ETIB
@@EVAL:                     ; BEGIN
    DW  N_TOKEN             ; TOKEN - взимаме следващия токен 
    DW  N_DUPC@             ; DUP C@ - четем байта (дължина/символ)
    DW  P_IF+1,N_DROP       ; 0 ИЗХОД ОТ EVAL
    DW  N_FOUND             ; FOUND - търсим думата в речника
    DW  N_OPER              ; OPER - взимаме адреса на РЕЖИМА ЗА СЪОТВЕТНИЯ РЕЗУЛТАТ ОТ ТЪРСЕНЕТО
    DW  N_@EXEC             ; @EXEC - четем съдържанието И го изпълняваме
    DW  P_JMP+1, @@EVAL     ; AGAIN - повтаряме цикъла

N_OPER:
  DW  N_WARY,N_GETNUM, N_@EXEC, N_GETNUMC, N_@COMMA

N_COLON:      ; : - START OF WORD DEFINITION (OR FALL-THRU)
  DW  N_DPENTRY
N_RPAR:       ; >,  - COMPILER
  DW  N_TOFIND  ; 
  DW  N_FINDC, N_SKIP?, N_NOP,  N_FINDZ1
N_2P:
  DW  N_@ADDRET,2

N_FINDC:    ;  ( LSTR @AFTER(DICT) )
  DW  P_DUP+1, P_PUSH+1, P_INCBYTE+1, N_FINDZ1, P_DECBYTE+1, P_RDROPX+1

N_STR:    ; STR   ( A -- A+2 W)
  DW  P_PUSH+1, P_RFETCHP+1, P_XR+1, P_POP+1, P_RET+1
  
N_SEMICOLON:  ; ; - END OF WORD DEFINITION
  DW  N_COMPILE,P_RET+1
N_LPAR:       ; ,< - INTERPRETTER
  DW  N_TOFIND  ; ( LSTR DICT )
N_FIND:         ; FIND
  DW N_DICT, P_AST+1, N_FINDZ2, P_RET+1

; =====================================================================
; P_FINDZ: Търсене в речник със залепени хедъри и динамична стъпка
; Вход в хардуерния стек ($01xx):
;   - Под върха (NXT): Адрес на търсения низ (Цел)
;   - На върха (TOS):  Стартов адрес на речника (DEA)
; Изход в стека (отдолу нагоре):
;   - При успех:  [ АДРЕС ТОКЕН, 1 ]  (TOS е 1, под него е ДЕА)
;   - При неуспех: [ АДРЕС ЦЕЛ, 0 ] (TOS е 0, под него е адресът на целта)
; =====================================================================

    ALIGN   2
N_FINDZ1: 
  DW  N_DICT, P_AST+1, P_NEXTDEA+1
N_FINDZ2: 
  DW  P_RETCODE+1
    ; (FIND (  АДРЕС РЕЧНИК -- АДРЕС ФЛАГ )
    ; TOS (стартов адрес на речника) E УСТАНОВЕН в AR регистъра 
    ; NXT (адрес на търсения низ / Цел) отива в SRC
    ; ВАЖНО: Запазваме го, защото при неуспех трябва да го върнем в стека!
    JSR     @GETW   ; SET SRC, SEC
    BCS     @FIND_LOOP

@NEXT_HEADER:
    ; 5. Изчисляване на динамичната стъпка (Размер = L + 3)
    JSR     DIN_STEP

@FIND_LOOP:           ; Продължаваме обхода нагоре по паметта
    ; 2. Проверяваме дължината на името в текущия хедър (отмесване 0)
    LDY     #0
    LDA     (AR_LO),Y       
    BEQ     @NOT_FOUND      ; Ако дължината е 0 -> достигнахме края на речника (горе)!
    ; 3. Сравняваме дължината на търсения низ с дължината в хедъра
    CMP     (SRC_LO),Y      ; Y е 0 -> дължина на търсения низ
    BNE     @NEXT_HEADER    ; Различни дължини -> прескачаме

    ; 4. Сравняваме символите байт по байт
    TAY
@CMP_CHAR_LOOP:
    LDA     (SRC_LO),Y      
    CMP     (AR_LO),Y       
    BNE     @NEXT_HEADER    ; Различни символи -> прескачаме
    DEY
    BNE     @CMP_CHAR_LOOP  
    ; Ако цикълът приключи, значи имената съвпадат напълно!
    ; Първо бутаме ДЕА (AR_HI, AR_LO)
    JSR     @AFTER    ; ADDRESS OF TOKEN
    LDX     #AR_LO
    SEC     ; @FOUND: ПРИ УСПЕХ: Връщаме [ ДЕА, 1=SEC ] ---
    BCS     @FIND_RESULT ; ВИНАГИ   

@NOT_FOUND:
    ; --- ПРИ НЕУСПЕХ: Връщаме [ АДРЕС ЦЕЛ, 0=CLC ] ---
    ; Първо бутаме запазения адрес на целта (SRC_HI, SRC_LO)
    CLC
    LDX     #SRC_LO
@FIND_RESULT:
    LDA     1,X
    PHA
    LDA     0,X
    PHA
    JMP    @CARRY_I:     ; CARRY TO INT



N_PARSE:    ( CH -- ADR LEN )
  DW  N_ETIB,N_LTIB,N_SUB           ; ETIB - LTIB (ADDRESS)
  DW  N_XLTIB,P_PARS+1,P_RET+1

N_XEP:
  DW  P_XR+1,N_EXECUTE,P_POP+1,P_RET+1

N_TOKEN?:
  DW  N_RHOOK,N_XTOK_Q ; ZERO_LEN CHECK
N_TOKEN:    ; TOKEN ( -- ADR  )
  DW N_LIT,' '
N_WORD:     ; WORD ( CH -- ADR  )
  DW N_PARSE
N_DPSTR:   ; S>DP"  ( ADR LEN -- DP )
  DW N_DP 
N_MAKESTR:  ; S>"  ( ADR LEN DST -- DST )
  DW  P_MAKE+1,P_RET+1
  
N_DUP_INR: ; (DUP<=.<? IN RANGE  - DW A ; DW B ; AFTER ( N -- N (N A B WITHIN)) ВРЪЩА ФЛАГ
  DW  P_DUP+1
N_INRANGE: ; (<=.<?   - DW DW AFTER 
  DW  P_RFETCHP+1, P_RFETCHP+1
N_WITHIN:       ; ( x lo hi -- flag )
  DW P_OVER+1, N_SUB, P_PUSH+1,N_SUB,P_POP+1
N_ULESS:        ; U< ( u1 u2 -- flag )
  DW P_SWAP+1, P_NOT+1,P_P2DIV+1,P_NIP+1,P_ZLESS+1, P_RET+1

N_ANDLIT:
  DW  P_RFETCHP+1
N_AND:
  DW  P_NAND+1, P_NOT+1, P_RET+1

    ALIGN 2
N_TODIG:        ; >DIG ( char -- num -1 | ch 0 )
    DW  N_DUP_INR, $30, $3A, N_WITHIN, P_IF+1, @TODIG_ALPHA
    DW  N_SUBLIT, $30, P_JMP+1, @TODIG_CHECK
@TODIG_ALPHA:
    DW  N_LIT, $DF, N_AND           ; малки букви -> главни ('A'..'Z')
    DW  N_DUP_INR, 'A', 'Z'+1, N_WITHIN, P_IF+1, N_EXPROC ; NE ('A'..'Z') -> грешка
    DW  N_SUBLIT, $37           ; 'A' ($41) -> 10 ($0A)
@TODIG_CHECK:
    DW  P_DUP+1, N_NUMBASE, N_ULESS, P_RET+1

N_EXIT_GETNUM:  ; EXIT_GETNUM ( ... ch acc -- acc len_left )
  DW P_DROP+1, P_POP+1, P_INC+1, P_RET+1

N_COMPLIT:
  DW  N_RHOOK,N_COMMA   ;         ; CHK FOR SUCCSESS
  DW  N_COMPILE, N_LIT, P_RET+1
N_GETNUMC:       ; GETNUM ( adr_lstr -- )  - COMPILE NUM LITERAL
  DW  N_RHOOK,N_COMPLIT   ;         ; CHK FOR SUCCSESS
N_GETNUM:       ; GETNUM ( adr_lstr -- num) 
  DW  N_RHOOK,N_ABORT_Q   ;         ; CHK FOR SUCCSESS
N_GETNUMZ:      ; GETNUMZ ( adr_lstr -- num len_left )  
  DW N_TONUMPTR, P_ZERO+1, N_GETCHAR, N_NUMBASE, P_AST+1, P_FOR+1, @GETNUM2
@GETNUM1:
  DW N_GETCHAR, N_TODIG, P_ZEQ+1, P_IF+1, N_EXIT_GETNUM
  DW P_SWAP+1, P_DROPX+1
  DW N_MULAN, N_ADD
@GETNUM2:
  DW P_NEXT+1, @GETNUM1
N_EXPROC:       ; EXPROC ( -- 0 )
N_ERR_DIG:      ; ERR_DIG ( -- 0 )
  DW P_ZERO+1, P_RET+1


N_SKIPSTR:      ; ( R: RETA2 RETA1 -- RETA2 R: ALIGNED(RETA2+STR) RETA1 )
  DW P_POP+1, P_POP+1, P_DUP+1, N_COUNT, N_ADD
  DW P_DUP+1, P_ODD+1, N_ADD, P_PUSH+1, P_PUSH+1, P_XR+1, P_RET+1

N_XTOK_Q:       ; XTOC? ( LSTR -- LSTR L )
  DW N_DUPC@
N_ABORT_QZ:     ; ABORT?Z ( num -- flag ) ; <>0 - грешка
  DW P_ZEQ+1
N_ABORT_Q:      ; ABORT? ( num -- ) ; 0 - не е грешка
  DW  N_ERRDOT
  DB  1,'?'
  DW  P_RET+1

N_ERRDOT:
  DW N_SKIPSTR, P_SWAP+1
  DW P_IF+1, N_DROP, N_ERRV, P_INIT+1   ; ABORT

N_CODECOM:
  DW  N_RHOOK, N_COMMA
N_DPENTRY:
  DW N_DP
N_ENTRY:        ; =: ( xt -- ) ; PUSH ENTRY TO DICTIONARY
  DW N_TOKEN?, P_SWAP+1, P_PUSH+1, N_DUPC@, P_INC+1, P_POP+1
  DW N_XDICT, N_STM     ; PUSH TOKEN
N_PUSHSTR:              ; PUSHSTR ( src len dest -- dest' )
  DW P_SWAP+1, P_MEMCPYM+1, N_AFETCH, P_RET+1

N_DICTPUSH:
  DW N_STR, N_XDICT, N_PUSHSTR, P_RET+1

N_ONSTART:
  DW  N_DP, N_DICTPUSH, N_NUMPTR, N_STR, N_RHOOK, N_EVAL, N_TOINIT
  DW  N_LIT, 128, N_LIT, 80, N_ACCEPT, N_LIT, ' ', N_EMIT, P_RET+1

N_@COMMA:
  DW  N_FETCH, N_COMMA, P_RET+1
  

    ALIGN 2
P_INIT:               ; (ABORT
    LDX     #0
    STX     PC_LO     ; ВИНАГИ 0
    DEX
    TXS               ;  S - ВИНАГИ НЕЧЕТНО
    DEX
    STX     RSP_X     ; = 254 (RSP_X ЧЕТНО 128..254) return stack (grows down / CIRCULAR)

    JSR     TO4TH  
    DW  N_LPAR    ; TO INTERPRET
    DW  N_LIT, 10, N_TONUMBASE  ; BASE := 10
@MAIN:
    DW  N_INITED    ; N_ONSTART  / LINEIN
    DW  N_EVAL, N_OK, P_JMP+1, @MAIN

; =====================================================================
; ПРИМЕРЕН FORTH КОД 
; =====================================================================

@END_CODE:
  DW  FINAL-2-@END_CODE
  DB  2,"=:"
  DW  N_ENTRY
  DB  0

FINAL:
  ; TEXT FOR PARSING
  DW  FREEMEM-FINAL-2   ; РАЗМЕР НА ТЕКСТА
  DB " 2 =: +   4 =: -   6 =: AND"
FREEMEM:

