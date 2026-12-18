\ ===================================================================
\ NIBFORTH kernel for the NVM (16 nibble ops, 4 per 16-bit cell)
\   dictionary: no links, [len][name][pad][xt], name` = immediate
\   macros (N:) = packed nibble bodies, inlined;  M: = text macros via EVAL
\ ===================================================================
$F001 EQU OUTP
$F004 EQU INP
$F008 EQU FPORT
$F00A EQU FBYTE
$0200 EQU TIB
$0250 EQU WBUF
$02B0 EQU LBUF

\ ---------- runtime helpers (plain subroutines) ----------
CODE LIT      QRLDP QRET END-CODE
CODE DOVAR    QPOP QRET END-CODE
CODE EXECUTE  QPSH QRET END-CODE

\ ---------- primitives = nibble macros ----------
MACRO DUP   QDUP QRET END-CODE
MACRO DROP  QDROP END-CODE
MACRO SWAP  QPSH QXR QPOP QRET END-CODE
MACRO OVER  QPSH QDUP QXR QPOP QRET END-CODE
MACRO ROT   QPSH QPSH QXR QPOP QPOP QPSH QXR QPOP QRET END-CODE
MACRO >R    QPSH QRET END-CODE
MACRO R>    QPOP QRET END-CODE
MACRO R@    QPOP QDUP QPSH QRET END-CODE
MACRO NAND  QNND QRET END-CODE
MACRO INVERT QDUP QNND QRET END-CODE
MACRO AND   QNND QDUP QNND END-CODE
MACRO +2/   QP2D QRET END-CODE
MACRO +     QP2D QDROP END-CODE
MACRO 1-    QIFM QRET END-CODE
MACRO 1+    Q1P END-CODE
MACRO NEG   1- INVERT END-CODE
MACRO K     QK END-CODE
MACRO RDROP QRDROP END-CODE
MACRO R2DROP QRDROP QDROP END-CODE   \ ( x -- ) R: ( a -- ) : maха един R и един D елемент (напр. брояча на FOR-)
MACRO RSKIP QRLDP QDROP END-CODE
MACRO R2SKIP QRLDP QRLDP NAND QDROP END-CODE
MACRO @     QPSH QRLDP QPOP QDROP END-CODE
MACRO !     QPSH QRSTP QPOP QDROP END-CODE
MACRO A!    QA! END-CODE
MACRO A@    QA@ END-CODE
MACRO XOR   QXOR END-CODE
MACRO C@R+  QC@R+ END-CODE
MACRO CMOVE QCMOVE END-CODE
MACRO CMOVE> QCMOVEU END-CODE
MACRO (FIND) QFIND END-CODE
MACRO (PARS) QPARS END-CODE
MACRO EX    QEX END-CODE
MACRO +*    Q+* END-CODE
MACRO -/    Q-/ END-CODE
MACRO @R+   QRLDP QRET END-CODE
MACRO !R+   QRSTP QRET END-CODE
MACRO XR    QXR QRET END-CODE
MACRO (DO)  QPSH QXR QPOP QPSH QPSH QRET END-CODE

: J K ;   \ K = 3-ти елемент на R; извикана, J дава 2-рия елемент на викащия
: I J ;   \ I = върхът на R на викащия
: - NEG + ;
: OR  DUP NAND >R XR R> DUP NAND NAND ;
: 2DUP OVER OVER ;

VARIABLE DP  VARIABLE LATEST  VARIABLE STATE  VARIABLE BASE  INIT BASE 10
VARIABLE CELLP VARIABLE SLOT
VARIABLE SRC VARIABLE #SRC VARIABLE >IN VARIABLE NEGF VARIABLE SAVEDP VARIABLE SAVELAT
VARIABLE FE VARIABLE ISP INIT ISP $0274 VARIABLE #LB

: NIP SWAP DROP ;
: TUCK SWAP OVER ;
: 2DROP DROP DROP ;
: ?DUP DUP IF DUP THEN ;
: -ROT ROT ROT ;
: NEGATE INVERT 1+ ;
: 0= IF 0 ELSE -1 THEN ;
: = XOR 0= ;
: <> XOR 0= 0= ;
: 0< $8000 AND 0= 0= ;
: U< SWAP INVERT +2/ NIP 0< ;
: < $8000 XOR SWAP $8000 XOR SWAP U< ;
: > SWAP < ;
: ABS DUP 0< IF NEGATE THEN ;
: MIN 2DUP < IF DROP ELSE NIP THEN ;
: MAX 2DUP < IF NIP ELSE DROP THEN ;
: 2* DUP + ;
: U2/ 0 +2/ NIP ;
: +! DUP >R @ + R> ! ;
: C@ >R C@R+ RDROP ;
: C! DUP >R @ $FF00 AND SWAP $FF AND OR R> ! ;

: UM* A! 0 16 +* ;
: * UM* DROP ;
: UM/MOD A! 16 -/ SWAP ;
: U/MOD >R 0 R> UM/MOD ;
: /MOD 2DUP XOR 0< >R OVER 0< >R ABS SWAP ABS SWAP >R 0 R> UM/MOD
   R> IF SWAP NEGATE SWAP THEN R> IF NEGATE THEN ;
: / /MOD NIP ;
: MOD /MOD DROP ;

\ TIMES  ( xt n -- )  изпълнява xt n пъти
\ TIMES| ( n -- )     изпълнява n пъти остатъка от викащата дума, после излиза и от нея
\   XR DUP XR >R: копие на продължението на D, броячът под него на R (без J); 0 TIMES| не изпълнява нищо
: TIMES >R XR : TIMES| FOR- XR DUP XR >R EXECUTE R> NEXT- DROP RDROP ;

: (LOOP) R> R> R> SWAP 1+ SWAP 2DUP XOR
   IF >R >R >R 0 ELSE DROP DROP >R -1 THEN ;

\ ---------- fast block ops: pointer in R, second pointer in A (XA swaps) ----------
: COUNT DUP 1+ SWAP C@ ;
: CMP ( src dst n -- d )  \ сравнява n БАЙТА; d=0 при равенство
   >R BEGIN R@ WHILE
      OVER C@ OVER C@ - ?DUP IF NIP NIP RDROP EXIT THEN
      1+ SWAP 1+ SWAP R> 1- >R
   REPEAT 2DROP RDROP 0 ;
: CMPW ( src dst n -- d )  \ сравнява n клетки; d=0 при равенство
   >R BEGIN R@ WHILE
      OVER @ OVER @ - IF 2DROP RDROP -1 EXIT THEN
      2 + SWAP 2 + SWAP R> 1- >R
   REPEAT 2DROP RDROP 0 ;
: MOVEW ( src dst n -- )  2* CMOVE ;

\ ---------- I/O ----------
: EMIT OUTP ! ;
: KEY INP @ $FF AND ;
: CR 10 EMIT ;
: SPACE 32 EMIT ;
: TYPE BEGIN DUP WHILE OVER C@ EMIT SWAP 1+ SWAP 1- REPEAT 2DROP ;
: (.") R> DUP C@ SWAP 1+ SWAP 2DUP TYPE + 1+ -2 AND >R ;
: DIGIT>C DUP 9 > IF 7 + THEN 48 + ;
: UDOT BASE @ U/MOD SWAP >R DUP IF RECURSE ELSE DROP THEN R> DIGIT>C EMIT ;
: U. UDOT SPACE ;
: . DUP 0< IF 45 EMIT NEGATE THEN UDOT SPACE ;

\ ---------- input ----------
: ACCEPT 0 #SRC ! 0 >IN ! TIB SRC !
   BEGIN KEY DUP 13 = OVER 10 = OR 0=
   WHILE
      DUP 8 = OVER 127 = OR
      IF DROP #SRC @ IF -1 #SRC +! 8 EMIT 32 EMIT 8 EMIT THEN
      ELSE #SRC @ 78 <
         IF DUP EMIT TIB #SRC @ + C! 1 #SRC +! ELSE DROP THEN
      THEN
   REPEAT DROP ;
: MORE >IN @ #SRC @ < ;
: CH SRC @ >IN @ + C@ ;
: WORD ( -- wbuf )  \ PARS (машинен код, както във VM65); имената са чувствителни към регистъра
   32 SRC @ >IN @ + #SRC @ >IN @ - (PARS)    ( adr len rest )
   DROP 2DUP + SRC @ - >IN !  80 MIN               \ >IN = точно след името (,STR разчита на това)
   DUP WBUF C!  WBUF 1+ SWAP CMOVE  96 A@ C!  WBUF ;   \ A = след името -> "`" за +TICK
: +TICK WBUF C@ 1+ WBUF C! ;
: -TICK WBUF C@ 1- WBUF C! ;

\ ---------- dictionary search (exact name; 16-bit compare) ----------
: >XT DUP C@ $1F AND + 1+ @ ;
: NEXTE DUP C@ DUP $1F AND 3 + SWAP $E0 AND $60 = IF 2 + THEN + ;
: FIND WBUF LATEST @ (FIND) IF FE ! A@ @ 1 ELSE DROP 0 THEN ;   \ A = след името = xt
: FIND-ANY FIND IF 1 EXIT THEN +TICK FIND IF 1 EXIT THEN -TICK 0 ;

\ ---------- compiler ----------
: HERE DP @ ;
: ALLOT DP +! ;
: , HERE ! 2 ALLOT ;
: C, HERE C! 1 ALLOT ;
: ALIGN HERE 1 AND IF 1 ALLOT THEN ;
: CLOSE 0 CELLP ! ;
: OPEN HERE CELLP ! 1 , 3 SLOT ! ;
: WT DUP 3 = IF DROP 4096 EXIT THEN DUP 2 = IF DROP 256 EXIT THEN 1 = IF 16 ELSE 1 THEN ;
: OP, CELLP @ 0= IF OPEN THEN
   SLOT @ 0= IF DUP 1 AND IF CLOSE OPEN THEN THEN
   DUP SLOT @ WT * CELLP @ @ OR CELLP @ !
   SLOT @ 1- SLOT !
   DUP 4 = OVER 8 = OR SLOT @ 0< OR SWAP 12 = OR IF CLOSE THEN ;
: CALL, CLOSE , ;
: LIT, ['] LIT CALL, , ;
: ESC, ( id -- )
   CELLP @ 0= IF OPEN THEN
   DUP 9 < IF 2 ELSE 1 THEN SLOT @ SWAP < IF CLOSE OPEN THEN
   DUP 13 < IF 13 - ELSE 12 - THEN
   SLOT @ WT DUP >R U2/ 1- AND 2* R> 12 * OR
   CELLP @ @ OR CELLP @ ! CLOSE ;
: ESCOP ( rem k -- )
   >R U2/ R> WT U2/
   2DUP U2/ U< IF DROP ELSE - THEN
   DUP 0< IF 13 ELSE 12 THEN + ESC, ;
: NIBOP ( rem n k -- rem flag )
   >R DUP 12 = IF DROP DUP IF DUP R> ESCOP 1 ELSE R> DROP 2 THEN EXIT THEN R> DROP
   DUP IF OP, 0 ELSE DROP 1 THEN ;
: FIN NIP DUP 1 = IF DROP 0 THEN ;
: CELL-OPS 1- 4096 U/MOD 3 NIBOP ?DUP IF FIN EXIT THEN
   256 U/MOD 2 NIBOP ?DUP IF FIN EXIT THEN
   16 U/MOD 1 NIBOP ?DUP IF FIN EXIT THEN
   DUP 12 = IF DROP 2 EXIT THEN DUP IF OP, ELSE DROP THEN 0 ;
: INLINE, BEGIN DUP @ CELL-OPS SWAP 2 + SWAP 2 = UNTIL DROP ;
: PATCH $0FFE AND 1+ OVER @ $F000 AND + SWAP ! ;
: >RESOLVE CLOSE HERE OVER - 2 - PATCH ;
: <BR CLOSE SWAP HERE 2 + - $0FFE AND OR 1 OR , ;
: IF` CLOSE HERE $4001 , ;
: THEN` >RESOLVE ;
: ELSE` CLOSE HERE $0001 , SWAP >RESOLVE ;
: BEGIN` CLOSE HERE ;
: FOR-` CLOSE HERE $0001 , HERE SWAP ;  \ N FOR- .. NEXT- = точно N пъти, броячът е на D-стека (IF-)
: UNTIL` $4000 <BR ;
: NEXT-` THEN` $8000 <BR ;
: AGAIN` $0000 <BR ;
: WHILE` CLOSE HERE $4001 , SWAP ;
: REPEAT` $0000 <BR >RESOLVE ;
: DO` ['] (DO) 2 + INLINE, CLOSE HERE ;
: LOOP` ['] (LOOP) CALL, $4000 <BR ;
: ,STR >R 1 >IN +! HERE 0 C,
   BEGIN MORE IF CH R@ = 0= ELSE 0 THEN WHILE CH C, 1 >IN +! REPEAT
   1 >IN +! HERE OVER - 1- SWAP C! ALIGN R> DROP ;
: ."` ['] (.") CALL, 34 ,STR ;
: ( BEGIN MORE IF CH 41 = 0= ELSE 0 THEN WHILE 1 >IN +! REPEAT 1 >IN +! ;
: (` ['] ( EXECUTE ;
: \ #SRC @ >IN ! ;
: \` ['] \ EXECUTE ;
: EXIT` 12 OP, ;
: RECURSE` LATEST @ >XT CALL, ;
: LITERAL` LIT, ;

: ERR CLOSE SPACE WBUF COUNT TYPE ."  ?" CR #SRC @ >IN !
   STATE @ IF SAVEDP @ DP ! SAVELAT @ LATEST ! 0 STATE ! THEN ;

\ ---------- headers ----------
: (HEADER) ( xt -- )
   WBUF C@ 3 + LATEST @ SWAP - DUP LATEST !
   WBUF C@ OVER C!
   SWAP OVER WBUF C@ + 1+ !
   1+ WBUF 1+ SWAP WBUF C@ CMOVE ;
: HEADER CLOSE WORD DROP ALIGN HERE (HEADER) ;
: DOCON R> @ ;
: : CLOSE HERE SAVEDP ! LATEST @ SAVELAT ! HEADER 1 STATE ! ;
: :` HEADER ;   \ :` = ":" при компилация: нов вход в същата дума (пропадане), без ";"
: ;` 12 OP, 0 STATE ! ;
: CREATE HEADER ['] DOVAR CALL, ;
: ' WORD DROP FIND-ANY 0= IF ERR 0 THEN ;
: [']` ' LIT, ;
: HEX 16 BASE ! ;
: DECIMAL 10 BASE ! ;
: CELLS 2* ;
: BL 32 ;

\ ---------- number parsing ----------
: DIGIT DUP 96 > IF 32 - THEN 48 - DUP 0< IF DROP -1 EXIT THEN
   DUP 9 > IF DUP 17 < IF DROP -1 EXIT THEN 7 - THEN
   DUP BASE @ < IF EXIT THEN DROP -1 ;
: NUMBER 0 NEGF ! DUP 1+ SWAP C@
   OVER C@ 45 = OVER 1 > AND IF 1 NEGF ! 1- SWAP 1+ SWAP THEN
   DUP 0= IF 2DROP 0 0 EXIT THEN
   0 ROT ROT
   BEGIN DUP WHILE
      >R DUP C@ DIGIT
      DUP 0< IF DROP DROP DROP R> DROP 0 0 EXIT THEN
      ROT BASE @ * + SWAP 1+ R> 1-
   REPEAT DROP DROP NEGF @ IF NEGATE THEN -1 ;

\ ---------- interpreter ----------
: ?NUM WBUF NUMBER IF STATE @ IF LIT, THEN -1 ELSE DROP ERR 0 THEN ;
: INTERPRET
   BEGIN WORD C@ WHILE
      STATE @
      IF   +TICK FIND IF EXECUTE
           ELSE -TICK FIND IF CALL,
                ELSE ?NUM 0= IF EXIT THEN THEN THEN
      ELSE FIND IF EXECUTE
           ELSE ?NUM 0= IF EXIT THEN THEN
      THEN
   REPEAT ;
: ISAVE ISP @ SRC @ OVER ! #SRC @ OVER 2 + ! >IN @ OVER 4 + ! 6 + ISP ! ;
: IREST ISP @ 6 - DUP ISP ! DUP @ SRC ! DUP 2 + @ #SRC ! 4 + @ >IN ! ;
: EVAL ( a n -- ) ISAVE #SRC ! SRC ! 0 >IN ! INTERPRET IREST ;

\ ---------- macros ----------
: DONIB R> STATE @ IF INLINE, ELSE EXECUTE THEN ;
: DOTXT R> COUNT EVAL ;
: N: CLOSE HERE SAVEDP ! LATEST @ SAVELAT ! WORD DROP HERE (HEADER) +TICK HERE (HEADER)
   ['] DONIB CALL, 1 STATE ! ;
: M: CLOSE WORD DROP HERE (HEADER) +TICK HERE (HEADER) ['] DOTXT CALL, 59 ,STR ;
: QJMP` 0 OP, ;
: QP2D` 1 OP, ;
: QDROP` 2 OP, ;
: QNND` 3 OP, ;
: QIF` 4 OP, ;
: QXOR` 5 OP, ;
: QDUP` 6 OP, ;
: QPOP` 7 OP, ;
: QIFM` 8 OP, ;
: QRSTP` 9 OP, ;
: QPSH` 10 OP, ;
: QRLDP` 11 OP, ;
: QRET` 12 OP, ;
: QXR` 13 OP, ;
: Q1P` 14 OP, ;
: QRDROP` 15 OP, ;
: QPARS` 0 ESC, ;
: QCMP` 1 ESC, ;
: QCMOVEU` 2 ESC, ;
: QCMOVE` 3 ESC, ;
: QA@` 4 ESC, ;
: QA!` 5 ESC, ;
: QEX` 6 ESC, ;
: QU<` 7 ESC, ;
: QFIND` 8 ESC, ;
: QC!R-` 9 ESC, ;
: QK` 10 ESC, ;
: QC!R+` 11 ESC, ;
: QC@R+` 12 ESC, ;
: Q+*` 13 ESC, ;
: Q!R-` 14 ESC, ;
: Q-/` 15 ESC, ;

\ ---------- words with 1, 2 or 3 methods:  [ATMTD][TOMTD][xt: GETMTD][PFA] ----------
: ,ALL ?DUP IF 1- SWAP >R RECURSE R> , THEN ;
: MTHD ( xt1..xtn n -- )        \ count of additional methods (n-1) goes into bits 5-7 of the length byte
   WORD DROP ALIGN DUP 1- 2* HERE + (HEADER)
   DUP 1- 32 * LATEST @ DUP C@ ROT OR SWAP C!
   ,ALL ;
: TOGET R> @ ;
: TOGETX R> @ >R ;
: TOSET R> 2 + ! ;
: ATADR R> 4 + ;
: NOOP ;
: STORE ! ;
: CONSTANT ['] TOGET 1 MTHD , ;
: VARIABLE ['] DOVAR 1 MTHD 0 , ;
: DEFER ['] TOGETX 1 MTHD ['] NOOP , ;
: VALUE ['] TOSET ['] TOGET 2 MTHD , ;
: VECTOR ['] TOSET ['] TOGETX 2 MTHD , ;
: QUAN ['] ATADR ['] TOSET ['] TOGET 3 MTHD , ;
: VQUAN ['] ATADR ['] TOSET ['] TOGETX 3 MTHD , ;
: MT ( k -- a|0 )               \ address of the k-th additional method (xt-2k); needs count >= k
   WORD DROP FIND-ANY 0= IF DROP ERR 0 EXIT THEN
   FE @ C@ $E0 AND 32 U/MOD NIP ROT DUP >R <
   IF DROP R> DROP ERR 0 EXIT THEN
   R> 2* - ;
: TO 1 MT ?DUP IF EXECUTE THEN ;
: AT 2 MT ?DUP IF EXECUTE THEN ;
: TO` 1 MT ?DUP IF CALL, THEN ;
: AT` 2 MT ?DUP IF CALL, THEN ;
: IS ' 2 + ! ;
: IS` ' 2 + LIT, ['] STORE CALL, ;

\ ---------- files (host port: write name address to FPORT; read bytes from FBYTE, 0 = EOF) ----------
: FKEY FBYTE @ $FF AND ;
: FOPEN FPORT ! FPORT @ $FF AND 0= ;
: FLINE 0 #LB !
   BEGIN FKEY ?DUP WHILE
      DUP 10 = IF DROP -1 EXIT THEN
      DUP 13 = IF DROP ELSE #LB @ 78 < IF LBUF #LB @ + C! 1 #LB +! ELSE DROP THEN THEN
   REPEAT #LB @ 0= 0= ;
: INCLUDE ( a -- ) FOPEN 0= IF ." no file" CR EXIT THEN
   BEGIN FLINE WHILE LBUF #LB @ EVAL REPEAT ;
: LOAD WORD INCLUDE ;

\ ---------- interpreter loop ----------
: WORDS LATEST @
   BEGIN DUP C@ WHILE DUP DUP C@ $1F AND SWAP 1+ SWAP TYPE SPACE NEXTE REPEAT DROP CR ;
: QUIT BEGIN ACCEPT CR INTERPRET STATE @ 0= IF ."  ok" THEN CR AGAIN ;
: COLD DP @ 2 + LATEST @ DP @ @ CMOVE
   ." NIBFORTH on NVM (16 nibble ops)" CR QUIT ;
