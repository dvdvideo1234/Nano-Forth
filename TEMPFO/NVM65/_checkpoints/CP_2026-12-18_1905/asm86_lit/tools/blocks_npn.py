B = {}
B[86] = r"""( assembler  -  control words   )   ( + LITERAL MODE )
F83 ONLY ASSEMBLER  ALSO DEFINITIONS \ VOCABULARY  ASSEMBLER
HEX 0 VALUE DISP 0 QUAN FLAGS   ( xxxxxxccOMIAGSDW )
| : SHORT? ( n - f)  -80 80 WITHIN ;   : DB, C, ; : DW, , ;
: BEGIN, ( - a) HERE ;   | : ?A DUP SHORT? 0= A" SH-ADR?" ;
: IF,    ( OPC - A) , HERE ;     : NOT, 1 XOR ;
: WHILE, ( A OPC -) IF, SWAP ; | : -?A - ?A EX 1- C! ;
: THEN,  ( A -) HERE OVER -?A SWAP ;
: UNTIL, ( a opc) IF, -?A HERE ;
: ELSE, EB WHILE, THEN, ;
    1L | WARY BRANCHES
: FBI 0 1L FOR R@ BRANCHES 0 @SWAP IF R@ .. 7 EMIT 1+ THEN
           NEXT  ?DUP IF DUP CR .. A" UNRESOLVED !" THEN ;
: ASM-RESET 2 TO FLAGS  0 TO DISP ;
0 VALUE LIT?   ( 0 = OPTIMIZE  1 = LITERAL: JMP, IS ALWAYS E9 )
"""
B[91] = r"""HEX ( #, orW modDISP, )  ( D8/ D16/ FORCE DISPLACEMENT SIZE )
| : R>M ( reg -r/m) 2/ 2/ 2/ ;   | : 1REG? 100 F-GET ;
| : 16/ R>M 2/ ;  : B#,  24 F-SET ; : W#, B#, 4 F-CLR ;
  : #, ( n1 - n1) 20 OVER SHORT? 04 AND OR F-SET  ;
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
\   DECIMAL  84 LOAD
| : NAME? ; IMMEDIATE
"""
B[92] = r"""HEX     ( one byte opcodes with no variables ) ( ,IMM + SX/ )
| : IMM? ( -f) 20 F-GET  ;  | : ACC? ( -f) 10 F-GET ;
| : ,IMM ( n -) 5 F-GET 4 = 2000 F-GET OR IF C, ELSE , THEN ;
  : W/ ( -)  1 F-SET  ; ( WORD PTR - the default is byte )
| : 2REGS? ( -f) 308 F-GET DUP 200 = SWAP 108 = OR ;
| : M1 ( n -) ( -)  CREATE C, DOES> NAME? C@ C, ASM-RESET ;
5 NFAMILY M1  D7 XLAT,  CF IRET,  C3 RET,  CB RETF,  90 NOP,
2 NFAMILY M1  53 DUP,  5B DROP,
1 A4 4 FAMILY M1  MOVSB, MOVSW, CMPSB, CMPSW,
1 AA 6 FAMILY M1  STOSB, STOSW, LODSB, LODSW, SCASB, SCASW,
1 98 8 FAMILY M1  CBW, CWD, _ WAIT, PUSHF, POPF, SAHF, LAHF,
1 F8 6 FAMILY M1  CLC, STC, CLI, STI, CLD, STD,
1 F0 6 FAMILY M1  LOCK: _ REP: REPZ: HALT: CMC,
8 26 4 FAMILY M1  ES: CS: SS: DS:
\ 8  6 4 FAMILY M1  ES> CS> SS> DS>
\ 8  7 4 FAMILY M1  ES< PROT: SS< DS<
"""
B[93] = r"""( 2 operand instructions such as ADD,  ) ( LONG/ SX/ REV/ )
HEX     | : M2 ( n -) ( various - ) CREATE C,
  DOES> NAME? C@ PUSH  IMM?
   IF ACC? 3000 F-GET 0= AND IF  DROP  POP orW 4 OR C,
           ELSE   1REG? IF R>M THEN  80 orW
                  2000 F-GET IF 2 OR THEN C,
                  POP 38 AND OR  modDISP,
           THEN  ,IMM
   ELSE  2REGS?  IF 4000 F-GET IF R>M 2 F-CLR
                   ELSE SWAP R>M THEN THEN
         POP orDW C, OR modDISP,    THEN  ASM-RESET  ;
 8 0 8 FAMILY M2  ADD, OR, ADC, SBB, AND, SUB, XOR, CMP,
HEX  | : M3 ( n -) ( reg -) CREATE C, DOES> NAME? C@
       orW C, DROP ASM-RESET   ;
7 NFAMILY M3  A6 CMPS,  AC LODS,  A4 MOVS,
              AE SCAS,  AA STOS,  6C INS,  6E OUTS,
"""
B[94] = r"""HEX ( MOV,) ( LONG/ REV/ )
: MOV, NAME? IMM?
  IF  1REG? 1000 F-GET 0= AND
      IF   R>M B0 OR 1 F-GET  2* 2* 2* OR C,
      ELSE 1REG? IF R>M THEN C6 orW C, modDISP, THEN ,IMM
  ELSE 90 F-GET 90 = 1000 F-GET 0= AND
  IF   DROP DROP A0 2 F-FLIP orDW C, DISP ,
  ELSE  2REGS? IF 4000 F-GET IF 2 F-CLR ELSE
          2 F-GET ( ie D) IF SWAP THEN THEN  R>M  THEN
   8 F-GET ( ie G) IF 1 F-CLR 8C ELSE 88 THEN  orDW C,
   OR  modDISP,  THEN THEN  ASM-RESET ;
HEX  | : M6 ( n -) ( n# r/m | r/m    - ) CREATE C,
 DOES> NAME? C@ IMM? 16/  2 XOR  1 F-GET ( ie W) OR D0 OR C,
    1REG? IF SWAP R>M THEN OR modDISP,  IMM? IF DROP THEN
          ASM-RESET  ;     38 M6 SAR,
8 0 6  FAMILY M6  ROL, ROR, RCL, RCR, SHL, SHR,
"""
B[97] = r"""HEX ( INC, & DEC, instructions ) ( LONG/ ) ( IN, OUT, instr )
| : M7 ( n -) ( r1 | r/m  -) CREATE C,
   DOES> NAME? C@ SWAP  1REG? IF  ( opc r1) R>M THEN
   1REG? 100 =  1 F-GET AND  1000 F-GET 0= AND
   IF  ( opc rX)  OR 40 OR C,  ( opc mem | opc rH | opc rL )
   ELSE FE orW C,  OR modDISP, THEN  ASM-RESET  ;
08 M7 DEC,   00 M7 INC,
| : M9 ( n# r1 | r1) CREATE C,  DOES> NAME? C@  orW NIP
     IMM? IF ( n# opc)  C, ( n#) ELSE ( opc) 8 OR THEN C,
     ASM-RESET ;  E4 M9 IN,   E6 M9 OUT,
"""
B[98] = r"""( PUSH, & POP, instructions ) HEX  ( LONG/ = FF /6  8F /0 )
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
| : M10 CREATE , DOES> NAME? @ , ;
8 NFAMILY M10   21CD DOS,  16CD KBD,  10CD VIDEO,  0AD4 AAM,
            0AD5 AAD,  13CD DISK,   E587 X,  10D4 AAH,
"""
B[99] = r"""HEX ( XCHG )  ( TEST, )  ( LONG/ REV/ )
: TEST,  ( various - ) NAME? IMM?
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
| : M13 CREATE C, DOES> NAME? C@ C, HERE 2+ - , ;
E8  M13  CALLI,    E9 M13 JMPI,      ( lay down 3byte jump)
"""
B[101] = r"""( JMP, instr  &  NXT, )    HEX  ( SHORT/ LONG/ ASM-LIT )
: JMP, NAME?
       ( various -) 140 F-GET ( ie R or M  intra-seg indirect )
   IF ( mem | reg  -)  1REG?  IF R>M  THEN
      FF C,  20 OR modDISP, ( eg 0 [BX] JMP, DX JMP, )
   ELSE  ( a) HERE 3 + -
    8000 F-GET IF 1+ DUP SHORT? 0= A" SHORT?" EB C, C, ELSE
    LIT? 1000 F-GET OR IF E9 C, , ELSE
    DUP SHORT? IF 1+ EB C, C, ELSE  E9 C,  ,  THEN THEN THEN
 THEN  ASM-RESET ;   : AGAIN, JMP, ;
 ' NOP @   TO ?NEXT
: NEXT, ( -) ?NEXT JMP, ;
DECIMAL 115 LOAD  HEX   ( LITERAL MODE & MISSING INSTRUCTIONS )
PREVIOUS
FORTH                     F83 ( 96 LOAD)
"""
B[115] = r"""( LITERAL MODE: D8/ D16/ LONG/ SX/ REV/ SHORT/ ASM-LIT ) HEX
( + DAA DAS AAA AAS INTO INT3 RET# RETF# JMPFI CALLFI ... )
: D8/ 400 F-SET ;   : D16/ 800 F-SET ;   : LONG/ 1000 F-SET ;
: SX/ 2000 F-SET ;  : REV/ 4000 F-SET ;  : SHORT/ 8000 F-SET ;
: ASM-LIT 1 TO LIT? ;   : ASM-OPT 0 TO LIT? ;
6 NFAMILY M1  27 DAA,  2F DAS,  37 AAA,  3F AAS,  CE INTO,
              CC INT3,
| : M14 CREATE C, DOES> NAME? C@ C, , ASM-RESET ;
C2 M14 RET#,   CA M14 RETF#,       ( n RET#, = RET n )
| : M15 CREATE C, DOES> NAME? C@ C, , , ASM-RESET ;
EA M15 JMPFI,  9A M15 CALLFI,      ( seg off JMPFI, )
| : M16 CREATE C, DOES> NAME? C@ SWAP 1REG? IF R>M THEN
      FF C, OR modDISP, ASM-RESET ;
18 M16 CALLFO, 28 M16 JMPFO,       ( 0 /BX JMPFO, = JMP FAR )
| : M17 CREATE C, DOES> NAME? C@ C, C, ASM-RESET ;
D4 M17 AAM#,  D5 M17 AAD#,
"""
