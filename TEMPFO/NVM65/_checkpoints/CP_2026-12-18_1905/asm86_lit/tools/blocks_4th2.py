B = {}
B[88] = r"""\ LIST OF  LOADERS

\ : -ASM AT ASSEMBLER TO 0 LIT RECURCE 2- @ forget ;


DECIMAL        8 LOAD      \ DEFORTHER
DECIMAL   90 105 THRU      \ ASSEMBLER  ( 105 = LITERAL MODE )
\ DECIMAL      297 LOAD      \ TARGET STUFF
"""
B[94] = r"""HEX ( #, orW modDISP, )  ( D8/ D16/ FORCE DISPLACEMENT SIZE )
( | : R>M ( reg -r/m( 2/ 2/ 2/ ;)   | : 1REG? 100 F-GET ;
  : #, ( n1 - n1) 20 OVER SHORT? 04 AND OR F-SET  ;
  : B#,  24 F-SET ; : W#, B#, 4 F-CLR ;   0 VALUE LIT?
| : orW ( --opc---   -  --opc--w)  1 F-GET  OR ;
| : orDW ( --opc---  -  --opc-dw)  3 F-GET  OR ;
| : ,D8 DISP DUP SHORT? 0= A" D8?" C, ;
| : modDISP, ( 2nd - ) 40 F-GET 0= IF C0 OR C, ELSE
  80 F-GET IF C, DISP , ELSE               ( DIRECT ADDRESS )
  800 F-GET IF 80 OR C, DISP , ELSE        ( D16/ )
  400 F-GET IF 40 OR C, ,D8 ELSE           ( D8/  )
  DISP  OVER 7 AND 6 = OR             ( disp<>0 or [BP] )
  IF DISP SHORT? IF 40 OR C, DISP C, ELSE 80 OR C, DISP , THEN
  ELSE C, THEN THEN THEN THEN THEN ;
| : NAME? ; IMMEDIATE
"""
B[96] = r"""( 2 operand instructions such as ADD,  ) ( LONG/ SX/ REV/ )
HEX
| : M2 ( n -) ( various - ) CREATE ,
  DOES> NAME? @ PUSH  IMM?
   IF ACC? 3000 F-GET 0= AND IF  DROP  POP orW 4 OR C,
           ELSE   1REG? IF R>M THEN  80 orW
                  2000 F-GET IF 2 OR THEN C,
                  POP 38 AND OR  modDISP,
           THEN  ,IMM
   ELSE  2REGS?  IF 4000 F-GET IF R>M 2 F-CLR
                   ELSE SWAP R>M THEN THEN
         POP orDW C, OR modDISP,
   THEN  ASM-RESET  ;
10 M2 ADC,  00 M2 ADD,  20 M2 AND,  38 M2 CMP,   08 M2 OR,
18 M2 SBB,  28 M2 SUB,  30 M2 XOR,
"""
B[97] = r"""HEX ( MOV,) ( LONG/ REV/ ) ( string instructions )
: MOV, NAME? IMM?
  IF  1REG? 1000 F-GET 0= AND
      IF   R>M B0 OR 1 F-GET AT 2*  OR C,
      ELSE 1REG? IF R>M THEN C6 orW C, modDISP, THEN ,IMM
  ELSE 90 F-GET 90 = 1000 F-GET 0= AND
  IF   2DROP A0 2 F-FLIP orDW C, DISP ,
  ELSE  2REGS? IF 4000 F-GET IF 2 F-CLR ELSE
          2 F-GET ( ie D) IF SWAP THEN THEN  R>M  THEN
   8 F-GET ( ie G) IF 1 F-CLR 8C ELSE 88 THEN  orDW C,
   OR  modDISP,
  THEN THEN  ASM-RESET ;
HEX  | : M3 ( n -) ( reg -) CREATE C, DOES> NAME? C@
       orW C, DROP ASM-RESET   ;
A6 M3 CMPS,  AC M3 LODS,    A4 M3 MOVS,
AE M3 SCAS,  AA M3 STOS,    6C M3  INS,   6E M3 OUTS,
"""
B[100] = r"""HEX ( INC, & DEC, instructions ) ( LONG/ ) ( IN, OUT, )
| : M7 ( n -) ( r1 | r/m  -) CREATE C,
   DOES> NAME? C@ SWAP  1REG? IF  ( opc r1) R>M THEN
         1REG? 100 =  1 F-GET AND  1000 F-GET 0= AND
         IF  ( opc rX)  OR 40 OR C,
         ELSE  ( opc mem | opc rH | opc rL )
            FE orW C,  OR modDISP,
         THEN  ASM-RESET  ;
08 M7 DEC,   00 M7 INC,

| : M9 ( n -) ( n# r1 | r1  -) CREATE C,
  DOES> NAME? C@  orW NIP
     IMM? IF ( n# opc)  C, ( n#) ELSE ( opc) 8 OR THEN C,
     ASM-RESET ;
E4 M9 IN,   E6 M9 OUT,
"""
B[101] = r"""( PUSH, & POP, instructions )  ( LONG/ = FF /6  8F /0 )

HEX
| : M8 ( n -) ( reg | seg | r/m  -)  CREATE ,
   DOES> NAME? @  8 F-GET
     IF  ( seg opc ) 16/ 1 AND 1 XOR 6 OR OR C,
     ELSE 1REG? 1000 F-GET 0= AND
     IF  ( reg opc ) 2/ 8 AND 8 XOR 50 OR SWAP R>M OR C,
     ELSE ( r/m opc) 1REG? IF SWAP R>M SWAP THEN
          DUP 100 U/ FF AND C,  OR modDISP,
     THEN  THEN  ASM-RESET ;

FF30 M8 PUSH,  8F00 M8 POP,

( use   port #, AL IN,  or  port #, AX IN,  for 8 bit ports )
( or    AL IN,  or  AX IN,   for port in the DX register  )
"""
B[102] = r"""( XCHG )  ( TEST, )  ( LONG/ REV/ )   HEX
: TEST,  ( various - ) NAME?
   IMM?
   IF ACC? 1000 F-GET 0= AND IF  DROP  A8 orW C,
           ELSE   1REG? IF R>M THEN  F6 orW C,  modDISP,
           THEN  ,IMM
   ELSE  2REGS?  IF 4000 F-GET IF R>M ELSE SWAP R>M THEN THEN
         84 orW C, OR modDISP,
   THEN  ASM-RESET  ;
: XCHG,  ( reg mem | mem reg | reg1 reg2   -)   NAME?
  211 F-GET 211 =  1000 F-GET 0= AND ( 2 regs, one is AX)
  IF  ?DUP IF NIP THEN ( r1 ) R>M  90 OR C,
  ELSE  2REGS? IF 4000 F-GET IF SWAP THEN R>M THEN
        OR  86 orW C, modDISP,
  THEN  ASM-RESET ;
"""
B[104] = r"""( JMP, instr  &  NXT, )    HEX  ( SHORT/ LONG/ ASM-LIT )
: JMP, NAME?
       ( various -) 140 F-GET ( ie R or M  intra-seg indirect )
   IF ( mem | reg  -)  1REG?  IF R>M  THEN
      FF C,  20 OR modDISP, ( eg 0 [BX] JMP, DX JMP, )
   ELSE  ( a) HERE 3+ -
    8000 F-GET IF 1+ DUP SHORT? 0= A" SHORT?" EB C, C, ELSE
    LIT? 1000 F-GET OR IF E9 C, , ELSE
    DUP SHORT? IF 1+ EB C, C, ELSE  E9 C,  ,  THEN THEN THEN
 THEN  ASM-RESET ;
: LJMP, ( a -)  E9 C,  HERE 2+ - ,  ;  ( lay down 3byte jump)
 ' ORIGIN+ 2+ 2+ @   TO ?NEXT
: NEXT, ( -) ?NEXT JMP, ;
PREVIOUS
FORTH                     F83 ( 96 LOAD)
"""
B[105] = r"""( LITERAL MODE: FORCED ENCODINGS & MISSING 8086 INSTR )
ASSEMBLER ALSO DEFINITIONS   HEX
: D8/ 400 F-SET ;   : D16/ 800 F-SET ;   : LONG/ 1000 F-SET ;
: SX/ 2000 F-SET ;  : REV/ 4000 F-SET ;  : SHORT/ 8000 F-SET ;
: ASM-LIT 1 TO LIT? ;   : ASM-OPT 0 TO LIT? ;
27 M1 DAA,  2F M1 DAS,  37 M1 AAA,  3F M1 AAS,  CE M1 INTO,
CC M1 INT3, F4 M1 HLT,  9B M1 WAIT, F0 M1 LOCK, F2 M1 REPNE,
| : M14 CREATE C, DOES> NAME? C@ C, , ASM-RESET ;
C2 M14 RET#,   CA M14 RETF#,       ( n RET#, = RET n )
| : M15 CREATE C, DOES> NAME? C@ C, , , ASM-RESET ;
EA M15 JMPFI,  9A M15 CALLFI,      ( seg off JMPFI, )
| : M16 CREATE C, DOES> NAME? C@ SWAP 1REG? IF R>M THEN
      FF C, OR modDISP, ASM-RESET ;
18 M16 CALLFO, 28 M16 JMPFO,       ( 0 /BX JMPFO, = JMP FAR )
| : M17 CREATE C, DOES> NAME? C@ C, C, ASM-RESET ;
D4 M17 AAM#,  D5 M17 AAD#,  CD M17 INT#,  PREVIOUS FORTH F83
"""
B[95] = r"""( one byte opcodes with no variables )  ( ,IMM + SX/ )
HEX
| : IMM? ( -f) 20 F-GET  ;  | : ACC? ( -f) 10 F-GET ;
| : ,IMM ( n -) 5 F-GET 4 = 2000 F-GET OR IF C, ELSE , THEN ;
  : W/ ( -)  1 F-SET  ; ( WORD PTR - the default is byte )
| : 2REGS? ( -f) 308 F-GET DUP 200 = SWAP 108 = OR ;

HEX
| : M1 ( n -) ( -)  CREATE C, DOES> NAME? C@ C, ASM-RESET ;
98 M1 CBW,  F8 M1 CLC,  FC M1 CLD,  0FA M1 CLI,  F5 M1 CMC,
99 M1 CWD,  CF M1 IRET, 90 M1 NOP,  C3 M1 RET,  CB M1 RETF,
F9 M1 STC,  FD M1 STD,  FB M1 STI,  D7 M1 XLAT, 9E M1 SAHF,
F3 M1 REP,  F3 M1 REPZ, F2 M1 REPNZ, AF M1 SCASW, 9F M1 LAHF,
B9 M1 SKIP2,   B1 M1 SKIP1,  AB M1 STOSW,  AD M1 LODSW,
9C M1 PUSHF,   9D M1 POPF,
26 M1 ES:   2E M1 CS:   36 M1 SS:   3E M1 DS:
"""
