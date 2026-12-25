; =====================================================================
; Direct Micro-Forth  VM for 6502 
; =====================================================================
;       0     1     2     3     +
;       jmp   +2/   DUP   J         ;     MINIMAL COMMANDS
;       if    +*    XA    XR    +4
;       if-   -/    PUSH  @R+   +8
;       ;     NAND  POP   !R+   +12


AR_LO   EQU     $10
AR_HI   EQU     $11
RSP_X   EQU     $12
PHXY    EQU     $13
PHAY    EQU     $14
NEX     EQU     $17
NEX1    EQU     $19
EXE     EQU     $1F
PC_LO   EQU     $20
PC_HI   EQU     $21
TMP     EQU     $22

    ORG $800

    jmp     INIT

N_IFM:
    SEC
    PLA     
    SBC     #1                      ; lo
    TAY
    PLA                             ; hi
    SBC     #0
    PHA
    ASL
    TYA
    PHA
    BCS     N_SKIP               
    JMP     N_JMP

N_IF:
    PLA                             ; lo
    STA     TMP
    PLA                             ; hi
    ORA     TMP                     ; zero test
    BNE     N_SKIP

N_JMP:
    LDY     #3
    LDA     (PC_LO),Y
    TAX
    DEY
    LDA     (PC_LO),Y
    STX     PC_LO
    STA     PC_HI
    jmp     EXE

N_LIT:
    LDY     #3
    LDA     (PC_LO),Y
    TAX
    DEY
    LDA     (PC_LO),Y
    PHA
    TXA
    PHA

N_SKIP:
    LDA     PC_LO
    CLC
    ADC     #4
    STA     PC_LO
    BCC     NOINC1
    INC     PC_HI
NOINC1:
    jmp     EXE

N_RET:
    JSR     RPOP
N_SETPC:
    STY     PC_LO
    STA     PC_HI
    JMP     NEX
    
NEST:
    LDY     PC_LO
    LDA     PC_HI
    JSR     RPUSH

TO4TH:      ; PC_LO & PC_HI  is set BY CALL TO THIS ADDRESS 
    PLA     
    STA     PC_LO
    LSR
    PLA     
    STA     PC_HI
    BCS     START1
START0: Jmp     NEX
START1: Jmp     NEX1     

N_XOR:
    PLA
    TSX
    INX
    INX
    EOR     $0100,X                 
    STA     $0100,X                 
    PLA
    EOR     $0101,X                 
    STA     $0101,X                 
    JMP     NEX

N_PUSH:
    PLA                             ; lo
    TAY
    PLA                             ; hi
    JSR     RPUSH
    JMP     NEX

N_POP:
    JSR     RPOP
    JMP     PHAY

N_DUP:
    TSX
    INX
    LDY     $0100,X 
    LDA     $0101,X
    JMP     PHAY

N_NIP:
    PLA                             ; lo
    TAY
    PLA                             ; hi
    TAX
    PLA                             
    PLA                             
    JMP     PHXY

N_DROP:
    PLA                             
    PLA                             
    JMP     NEX

N_J:
    LDX     RSP_X
    INX     
    INX     
    BMI     RPHJ
    LDX     #128
RPHJ:
    LDA     1,X                ; 2nd element hi
    LDY     0,X                ; 2nd element lo
    JMP     PHAY

N_RSTORE:
    LDX     RSP_X
@store:
    PLA
    JSR     STAT
    PLA
    JSR     STAT
    JMP     NEX

N_RSTORE:
    LDX     #AR_LO
    jmp     @store

N_AFETCH:
    LDX   #AR_LO
    JMP   @FETCH

N_FETCH:
    LDX     RSP_X
@FETCH:
    JSR     LDAT
    TAY
    JSR     LDAT
PHAY:
    PHA
    TYA
    PHA
    JMP     NEX

N_XR:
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

N_XA:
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

N_NAND:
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

N_P2DIV:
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

N_PMUL:
    TSX
    INX
    LDA     $0102,X                 ; NXT_LO          
    LSR
    BCC     PMUL_SHIFT              ; C=0 -> NXT was even -> skip add
    CLC
    PLA                             ; TOP_LO
    ADC     AR_LO
    TAY
    PLA                             ; TOP_HI
    ADC     AR_HI
    PHA
    TYA
    PHA
PMUL_SHIFT:
    ROR     $0101,X                 ; TOP_HI
    ROR     $0100,X                 ; TOP_LO
    ROR     $0103,X                 ; NXT_HI 
    ROR     $0102,X                 ; NXT_LO
    JMP     NEX

N_DEPTH:
    TSX
    TXA
    EOR     #255
    LSR
    TAY
    LDA     #0
    JMP     PHAY

N_SDIV:
    TSX
    INX
    ASL     $0102,X                 ; NXT_LO
    ROL     $0103,X                 ; NXT_HI 
    ROL     $0100,X                 ; TOP_LO
    ROL     $0101,X                 ; TOP_HI
    SEC
    LDA     $0100,X                 ; TOP_LO
    SBC     AR_LO
    TAY                             ; save lo of (TOP - AREG)
    LDA     $0101,X                 ; TOP_HI
    SBC     AR_HI
    BCC     SDIV_DONE               ; borrow -> TOP < AREG -> skip
    STY     $0100,X                 ; TOP_LO
    STA     $0101,X                 ; TOP_HI
    INC     $0102,X                 ; NXT_LO
SDIV_DONE:
    JMP     NEX

; =====================================================================
; HELPERS
; =====================================================================

RPUSH:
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

RPOP:
    LDX     RSP_X
    INX     
    INX     
    BMI     RPH2
    LDX     #128+2
RPH2:
    LDA     1-2,X
    LDY     0-2,X
    STX     RSP_X
    RTS

STAT:   
    STA     (0,X)                   ; STORE BYTE INDIRECT
    JMP     INRZ        
         
LDAT:   
    LDA     (0,X)                   ; LOAD INDIRECT (RX)
INRZ:   
    INC     0,X                     ; ZERO
    BNE     INR2                    ; INCR RX
    INC     1,X
INR2:   
    RTS

INZPAGE:
    TXA
    PHA
    TYA
    PHA
    INC     PC_LO
    INC     PC_LO
    BNE     @@EXE
    INC     PC_HI
@@EXE:
    DB      $4C                     ; jmp (0)

FIXZP:  
    LDX     #EXE-PHXY
@@1:    
    LDA     INZPAGE,X
    STA     PHXY,X
    DEX
    BPL     @@1
    RTS

INIT:   
    JSR     FIXZP
    TXS
    DEX
    STX     RSP_X                   ; return stack empty (grows down / CIRCULAR)

NANO_START:
    JSR     TO4TH                   
    ALIGN   2

