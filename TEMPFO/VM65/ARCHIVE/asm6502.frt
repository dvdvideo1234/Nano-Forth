\ ============================================================
\ VM6502-FORTH 6502 ASSEMBLER
\ Analog of the FIG-FORTH 8080 ASSEMBLER (asm8080.frt)
\ ============================================================
\
\ Syntax: operand first, then addressing mode, then the mnemonic.
\ All mnemonics end with a COMMA: the VM has ONE dictionary (no
\ vocabularies), so AND, DEC, NOP ... must not be redefined.
\
\    10 # LDA,       LDA #$10           1234 STA,     STA $1234
\    20 ,X LDA,      LDA $20,X          20 ,Y LDX,    LDX $20,Y
\    30 X) LDA,      LDA ($30,X)        30 )Y LDA,    LDA ($30),Y
\    1234 () JMP,    JMP ($1234)        A ASL,        ASL A
\    RTS,  NOP,  ... implied            target BNE,   relative branch
\
\ Control flow:  cc IF, ... ELSE, ... THEN,
\                BEGIN, ... cc UNTIL,       BEGIN, ... cc WHILE, ... REPEAT,
\                BEGIN, ... AGAIN,
\ Conditions:    EQ NE CS CC MI PL VS VC     NOT, inverts a condition
\
\ CODE name ... C;   machine-code primitive (its token is ODD)
\ LABEL name ...     constant = address where the code starts
\ NEXT,              JMP NEX  (NEX address is taken from the PRIMITIVE (DROP = P_DROP)
\ Errors (illegal mode, branch out of range) end with (ABORT.
\ Numbers inside this file are HEX; the file ends with DEC.
\ NOTE: A is the accumulator mode word, so the hex number ten must be
\ written 0A (the word A is found before any number).
\ Needs VM words: see names6502.cfg
\

( ---------------- SCREEN 1: helpers ---------------- )

: HEX  16 BASE! ;
HEX

: ALIGN  H ODD ALLOT ;
: C!  C!+ DROP ;
: OR  NOT SWAP NOT AND NOT ;
: '  TOKEN? FIND DROP @ ;

\ compile-time control words for this file; delete if you already have them
: IF`  COMPILE (IF  H  0 , ;
: THEN`  H SWAP ! ;
: ELSE`  COMPILE (BR  H  0 ,  SWAP  H SWAP ! ;
: BEGIN`  H ;
: UNTIL`  COMPILE (IF  , ;
: AGAIN`  COMPILE (BR  , ;
: WHILE`  COMPILE (IF  H  0 ,  SWAP ;
: REPEAT`  COMPILE (BR  ,  H SWAP ! ;

: ?ERR  IF (ABORT THEN ;

( ---------------- SCREEN 2: state and tables ---------------- )

CREATE MODE  0 ,
CREATE OPD  0 ,
CREATE TBL  0 ,
CREATE BAS  0 ,
CREATE IDX  0 ,

\ mode index: 0 (zp,X)  1 zp  2 #  3 abs  4 (zp),Y  5 zp,X  6 abs,Y  7 abs,X  8 A  9 (ind)  A zp,Y
\ one table per class: offset from the base opcode, FF = illegal mode
CREATE T-G1   00 C, 04 C, 08 C, 0C C, 10 C, 14 C, 18 C, 1C C, FF C, FF C, FF C, FF C,
CREATE T-STA  00 C, 04 C, FF C, 0C C, 10 C, 14 C, 18 C, 1C C, FF C, FF C, FF C, FF C,
CREATE T-SH   FF C, 04 C, FF C, 0C C, FF C, 14 C, FF C, 1C C, 08 C, FF C, FF C, FF C,
CREATE T-INC  FF C, 04 C, FF C, 0C C, FF C, 14 C, FF C, 1C C, FF C, FF C, FF C, FF C,
CREATE T-LDX  FF C, 04 C, 00 C, 0C C, FF C, FF C, 1C C, FF C, FF C, FF C, 14 C, FF C,
CREATE T-STX  FF C, 04 C, FF C, 0C C, FF C, FF C, FF C, FF C, FF C, FF C, 14 C, FF C,
CREATE T-LDY  FF C, 04 C, 00 C, 0C C, FF C, 14 C, FF C, 1C C, FF C, FF C, FF C, FF C,
CREATE T-STY  FF C, 04 C, FF C, 0C C, FF C, 14 C, FF C, FF C, FF C, FF C, FF C, FF C,
CREATE T-CP   FF C, 04 C, 00 C, 0C C, FF C, FF C, FF C, FF C, FF C, FF C, FF C, FF C,
CREATE T-BIT  FF C, 04 C, FF C, 0C C, FF C, FF C, FF C, FF C, FF C, FF C, FF C, FF C,
CREATE T-JMP  FF C, FF C, FF C, 0C C, FF C, FF C, FF C, FF C, FF C, 2C C, FF C, FF C,
CREATE T-JSR  FF C, FF C, FF C, 00 C, FF C, FF C, FF C, FF C, FF C, FF C, FF C, FF C,

\ addressing mode -> small (zero page) and large (absolute) index
CREATE CAND   01 C, 03 C, 05 C, 07 C, 0A C, 06 C, 02 C, 02 C,
              00 C, 00 C, 04 C, 04 C, 08 C, 08 C, 09 C, 09 C,
\ index -> operand size in bytes
CREATE SIZES  01 C, 01 C, 01 C, 02 C, 01 C, 01 C, 02 C, 02 C, 00 C, 02 C, 01 C, 00 C,

( ---------------- SCREEN 3: modes and code generator ---------------- )

: ,X   1 MODE ! ;
: ,Y   2 MODE ! ;
: #    3 MODE ! ;
: X)   4 MODE ! ;
: )Y   5 MODE ! ;
: A    0 6 MODE ! ;
: ()   7 MODE ! ;

: T@  ( i -- off )  TBL @ + C@ ;
: LEGAL?  ( i -- flag )  T@ FF = 0= ;
: ZP?  ( -- flag )  OPD @ 100 U< ;

: RESOLVE  ( -- idx )
   MODE @ 2* CAND +
   DUP C@  DUP LEGAL? ZP? AND
   IF  NIP  ELSE  DROP 1 + C@  THEN ;

: OP,  ( opnd base tbl -- )
   TBL !  BAS !  OPD !
   RESOLVE IDX !   0 MODE !
   IDX @ T@  DUP FF = ?ERR
   BAS @ + C,
   IDX @ SIZES + C@
   DUP 1 =  IF  DROP OPD @ C,
        ELSE  2 =  IF  OPD @ ,  THEN
   THEN ;

: (OP  ( opnd -- )  R> DUP @ SWAP 2 + @ OP, ;

: REL,  ( target -- )  H 1 + -  DUP 80 + 100 U< 0= ?ERR  C, ;
: (BRN  ( target -- )  R> @ C,  REL, ;

: MNEM  ( base tbl -- )  =H COMPILE (OP  SWAP , , ;
: IMPL  ( opcode -- )     =H COMPILE (;@C,  , ;
: BRN   ( opcode -- )     =H COMPILE (BRN  , ;

( ---------------- SCREEN 4: mnemonics ---------------- )

01 T-G1  MNEM ORA,     21 T-G1  MNEM AND,     41 T-G1  MNEM EOR,     61 T-G1  MNEM ADC,
81 T-STA MNEM STA,     A1 T-G1  MNEM LDA,     C1 T-G1  MNEM CMP,     E1 T-G1  MNEM SBC,

02 T-SH  MNEM ASL,     22 T-SH  MNEM ROL,     42 T-SH  MNEM LSR,     62 T-SH  MNEM ROR,
C2 T-INC MNEM DEC,     E2 T-INC MNEM INC,
A2 T-LDX MNEM LDX,     82 T-STX MNEM STX,
A0 T-LDY MNEM LDY,     80 T-STY MNEM STY,
C0 T-CP  MNEM CPY,     E0 T-CP  MNEM CPX,
20 T-BIT MNEM BIT,     40 T-JMP MNEM JMP,     20 T-JSR MNEM JSR,

00 IMPL BRK,   08 IMPL PHP,   18 IMPL CLC,   28 IMPL PLP,   38 IMPL SEC,
40 IMPL RTI,   48 IMPL PHA,   58 IMPL CLI,   60 IMPL RTS,   68 IMPL PLA,
78 IMPL SEI,   88 IMPL DEY,   8A IMPL TXA,   98 IMPL TYA,   9A IMPL TXS,
A8 IMPL TAY,   AA IMPL TAX,   B8 IMPL CLV,   BA IMPL TSX,   C8 IMPL INY,
CA IMPL DEX,   D8 IMPL CLD,   E8 IMPL INX,   EA IMPL NOP,   F8 IMPL SED,

10 BRN BPL,   30 BRN BMI,   50 BRN BVC,   70 BRN BVS,
90 BRN BCC,   B0 BRN BCS,   D0 BRN BNE,   F0 BRN BEQ,

( ---------------- SCREEN 5: conditions and structures ---------------- )

: EQ  D0 ;      : NE  F0 ;
: CS  90 ;      : CC  B0 ;
: MI  10 ;      : PL  30 ;
: VS  50 ;      : VC  70 ;
: NOT,  20 XOR ;

: IF,  ( cc -- a t )  C,  H  0 C,  1 ;

: THEN,  ( a t -- )
   1 =  IF
      H OVER -  1 -  DUP 80 + 100 U< 0= ?ERR  SWAP C!
   ELSE
      H SWAP !
   THEN ;

: ELSE,  ( a t -- a' t' )  4C C,  H  0 ,  3  >R >R  THEN,  R> R> ;
: BEGIN,  ( -- a )  H ;
: UNTIL,  ( a cc -- )  C,  REL, ;
: AGAIN,  ( a -- )  4C C, , ;
: WHILE,  ( a cc -- a a' t )  IF, ;
: REPEAT,  ( a a' t -- )  >R >R  AGAIN,  R> R>  THEN, ;

( ---------------- SCREEN 6: CODE, LABEL, NEXT ---------------- )

CREATE NEXAD  ' (DROP 2 + @ ,

: NEXT,  4C C,  NEXAD @ , ;
: CODE   ALIGN  H 1 +  =: ;
: C;     ALIGN ;
: LABEL  ALIGN  =H COMPILE (CNST  H 2 + , ;

DEC
