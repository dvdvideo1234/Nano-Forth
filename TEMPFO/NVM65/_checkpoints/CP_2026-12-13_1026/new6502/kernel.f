\ ===================================================================
\ NIBFORTH kernel for the NVM (16 nibble ops, 4 per 16-bit cell)
\   dictionary: no links, [SSSSS LLL][name][SSSSS байта: xt, +MTD при 3], name` = immediate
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
CODE EXECUTE  QPSH QRET END-CODE
\ методи на думите със стойност [TOSET][xt: TOGET][стойност]:  "X" и "TO X" са по 1 клетка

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
MACRO C!R+  QC!R+ END-CODE
MACRO C!R-  QC!R- END-CODE
MACRO !R-   Q!R- END-CODE
MACRO (CMP) QCMP END-CODE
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

\ методи (тип 3 в заглавието + байт MTD = номер на метода): четат данните си от адреса на връщане
MTD: TOGET @R+ RDROP ;         \ ( -- x )  стойността след извикването
MTD: TOGETX @R+ RDROP >R ;     \ скок към адреса след извикването (DEFER / VECTOR)
MTD1: TOSET RSKIP !R+ RDROP ;  \ ( x -- )  запис в стойността (CMD_BIBL)
MTD1: SETPOINT RSKIP R> XR !R+ RDROP ;   \ TO на указател: записва адреса СЛЕД "TO X" и излиза от думата
MTD2: ATADR RSKIP RSKIP        \ адресът на данните на дума с 3 метода
MTD: DOVAR R> ;
: J K ;   \ K = 3-ти елемент на R; извикана, J дава 2-рия елемент на викащия
: I J ;   \ I = върхът на R на викащия
: - NEG + ;
: OR  DUP NAND >R XR R> DUP NAND NAND ;
: 2DUP OVER OVER ;

0 VALUE DP  0 VALUE LATEST  10 VALUE BASE          \ DP и LATEST се задават от nibforth при сглобяване
0 VALUE CELLP  0 VALUE SLOT
0 VALUE ETIB  0 VALUE LTIB  0 VALUE #TIB  0 VALUE SAVEDP  0 VALUE SAVELAT
0 VALUE FE  0 POINT FOUND  0 VALUE TOKA  0 VALUE TOKL  0 VALUE #LB   \ FOUND се задава от ,< в COLD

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
MACRO U< QU< END-CODE   \ машинен U< на VM-а (беше : U< SWAP INVERT +2/ NIP 0< ;)
: < $8000 XOR SWAP $8000 XOR SWAP U< ;
: > SWAP < ;
: ABS DUP 0< IF NEGATE THEN ;
: MIN 2DUP < IF DROP ELSE NIP THEN ;
: MAX 2DUP < IF NIP ELSE DROP THEN ;
: 2* DUP + ;
: U2/ 0 +2/ NIP ;
: +! DUP >R @ + R> ! ;
: C! >R C!R+ RDROP ;                 \ ( b a -- )
0 VECTOR ABORT                       \ ERR + QUIT; задава се след QUIT
MTD: RHOOK @R+ XR >R ;               \ xt-то след извикването се изпълнява при края на думата (кука)
: ?EMPTY ( n -- ) 0= IF ABORT THEN ;
\ една верига (както CMD_BIBL): TOKEN вика кода след THEN, после продължава в DUPC@ -> C@
: TOKEN? RHOOK ?EMPTY                \ ( -- wbuf )  празно име -> ABORT
: TOKEN CALL                         \ ( -- wbuf len )
: DUPC@ DUP
: C@ >R C@R+ RDROP EXIT
   THEN 7                            \ имената са до 7 знака (както WORD PARSE 7 UMIN във VM65); "`" е след тях
: (WORD) ( max -- wbuf ) >R   \ PARS (машинен код); имената са чувствителни към регистъра
   32 ETIB LTIB - LTIB (PARS) TO LTIB   ( adr len )   \ остатъкът е новият LTIB (разделителят е погълнат)
   2DUP TO TOKL TO TOKA  R> MIN
   DUP WBUF C!  WBUF 1+ SWAP CMOVE  96 A@ C!  WBUF ;   \ A = след името -> "`" за +TICK
: TOKN ( -- a n ) TOKA TOKL ;    \ целият последен токен (WBUF е отрязан до 7)
' TOKEN? =: WORD
: +C! >R C@R+ + C!R- RDROP ;          \ ( b a -- )  memb[a] += b   (CMD_BIBL)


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
: CMPW ( a1 a2 n -- a|0 ) 2*      \ сравнява n клетки
: CMP ( a1 a2 n -- a|0 ) (CMP) A@ ;   \ машинен CMP: 0 при равенство, иначе адресът в a2 на първата разлика
: MOVEW ( src dst n -- )  2* CMOVE ;

\ ---------- I/O ----------
: BEMIT OUTP ! ;
' BEMIT VECTOR EMIT
: BKEY INP @ $FF AND ;
' BKEY VECTOR KEY
: CR 10 EMIT ;
: SPACE 32 EMIT ;
: TYPE BEGIN DUP WHILE OVER C@ EMIT SWAP 1+ SWAP 1- REPEAT 2DROP ;
: (.") R> DUP C@ SWAP 1+ SWAP 2DUP TYPE + 1+ -2 AND >R ;
: DIGIT>C DUP 9 > IF 7 + THEN 48 + ;
: UDOT BASE U/MOD SWAP >R DUP IF RECURSE ELSE DROP THEN R> DIGIT>C EMIT ;
: U. UDOT SPACE ;
: . DUP 0< IF 45 EMIT NEGATE THEN UDOT SPACE ;

\ ---------- input ----------
: >TIB ( a n -- ) DUP TO LTIB + TO ETIB ;   \ входът: ETIB = краят, LTIB = колко остават (както VM65)
: ACCE 0 TO #TIB
   BEGIN BKEY DUP 13 = OVER 10 = OR 0=
   WHILE
      DUP 8 = OVER 127 = OR
      IF DROP #TIB IF #TIB 1- TO #TIB 8 BEMIT 32 BEMIT 8 BEMIT THEN
      ELSE #TIB 78 <
         IF DUP BEMIT TIB #TIB + C! #TIB 1+ TO #TIB ELSE DROP THEN
      THEN
   REPEAT DROP TIB #TIB >TIB ;
' ACCE VECTOR ACCEPT
: MORE LTIB ;
: CH ETIB LTIB - C@ ;
: +IN LTIB IF LTIB 1- TO LTIB THEN ;   \ следващият знак
: +TICK WBUF : INCB >R C@R+ 1+ C!R- RDROP ;   \ INCB ( a -- ) memb[a]++
: -TICK WBUF : DECB >R C@R+ 1- C!R- RDROP ;   \ DECB ( a -- ) memb[a]--

\ ---------- dictionary search (exact name; 16-bit compare) ----------
: >XT DUP C@ 7 AND + 1+ @ ;
: NEXTE DUP C@ DUP 7 AND SWAP 8 U/MOD NIP + 1+ + ;   \ 1 + LLL + SSSSS
: ,<` TO FOUND                 \ интерпретатор: FOUND := FIND (кодът веднага след това)
: FIND WBUF LATEST (FIND) IF TO FE A@ @ 1 ELSE DROP 0 THEN ;   \ A = след името = xt
: FIND-ANY FIND IF 1 EXIT THEN +TICK FIND IF 1 EXIT THEN -TICK 0 ;

\ ---------- режим без STATE (както VM65): FOUND = FIND (интерпретиране) или FINDC (компилиране) ----------
\   FIND  ( -- xt 1 | 0 )                 0 = число,   1 = изпълни
\   FINDC ( -- xt 1 | 2 | xt 3 )  първо "име`" -> 1;  после "име": 3 = компилирай извикване, 2 = литерал
: >, TO FOUND                  \ компилатор: FOUND := FINDC (кодът веднага след това)
: FINDC +TICK FIND -TICK IF 1 EXIT THEN FIND 2 OR ;   \ -TICK и в двата случая (VM65: INCBYTE FINDZ1 DECBYTE)
: COMPILING? ['] FOUND 2 + @ ['] FINDC = ;

\ ---------- compiler ----------
0 VALUE HOFS                 \ отместване: адрес в целта = адрес в паметта + HOFS (за ХКОМП)
: HERE DP HOFS + ;           \ целевият адрес (xt в заглавията); DP = където се пише
: ALLOT DP + TO DP ;
: , DP ! 2 ALLOT ;
: C, DP C! 1 ALLOT ;
: ALIGN DP 1 AND IF 1 ALLOT THEN ;
: CLOSE 0 TO CELLP ;
: OPEN DP TO CELLP 1 , 3 TO SLOT ;
: WT DUP 3 = IF DROP 4096 EXIT THEN DUP 2 = IF DROP 256 EXIT THEN 1 = IF 16 ELSE 1 THEN ;
: OP, CELLP 0= IF OPEN THEN
   SLOT 0= IF DUP 1 AND IF CLOSE OPEN THEN THEN
   DUP SLOT WT * CELLP @ OR CELLP !
   SLOT 1- TO SLOT
   DUP 4 = OVER 8 = OR SLOT 0< OR SWAP 12 = OR IF CLOSE THEN ;
: CALL, CLOSE , ;
: LIT, ['] LIT CALL, , ;
: ESC, ( id -- )
   CELLP 0= IF OPEN THEN
   DUP 9 < IF 2 ELSE 1 THEN SLOT SWAP < IF CLOSE OPEN THEN
   DUP 13 < IF 13 - ELSE 12 - THEN
   SLOT WT DUP >R U2/ 1- AND 2* R> 12 * OR
   CELLP @ OR CELLP ! CLOSE ;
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
: ?FAR ( off -- off ) DUP 2048 + 4096 U< 0= IF ABORT THEN ;   \ преходът е 12 бита: -2048..2046
: PATCH $0FFE AND 1+ OVER @ $F000 AND + SWAP ! ;
: THEN` CLOSE DUP @ 1 AND IF DP OVER - 2 - ?FAR PATCH EXIT THEN DP   \ клетка 0 = CALL`: абсолютен адрес
: SWAP! SWAP ! ;
: <BR CLOSE SWAP DP 2 + - ?FAR $0FFE AND OR 1 OR , ;
: IF` CLOSE DP $4001 , ;
: CALL` CLOSE DP 0 , ;               \ CALL` .. THEN` = извикване напред (THEN` записва DP)
: ELSE` CLOSE DP $0001 , SWAP THEN` ;
: BEGIN` CLOSE DP ;
: FOR-` CLOSE DP $0001 , DP SWAP ;  \ N FOR- .. NEXT- = точно N пъти, броячът е на D-стека (IF-)
: UNTIL` $4000 <BR ;
: NEXT-` THEN` $8000 <BR ;
: AGAIN` $0000 <BR ;
\ CASE` .. n OF` .. ENDOF` .. CASE;`   (CASE; = ENDCASE, имената са до 7 знака)
\   OF`: OVER XOR, при равенство IF прескача скока към следващото OF и DROP-ва селектора
: CASE` 0 ;
: OF` ['] OVER 2 + INLINE, ['] XOR 2 + INLINE, CLOSE $4003 , DP $0001 , 2 OP, ;
: ENDOF` ELSE` ;
: CASE;` 2 OP, BEGIN ?DUP WHILE THEN` REPEAT ;
: WHILE` CLOSE DP $4001 , SWAP ;
: REPEAT` $0000 <BR THEN` ;
: DO` ['] (DO) 2 + INLINE, CLOSE DP ;
: LOOP` ['] (LOOP) CALL, $4000 <BR ;
: ,STR >R DP 0 C,   \ интервалът след името вече е погълнат от WORD
   BEGIN MORE IF CH R@ = 0= ELSE 0 THEN WHILE CH C, +IN REPEAT
   +IN DP OVER - 1- SWAP C! ALIGN R> DROP ;
: ."` ['] (.") CALL, 34 ,STR ;
: ( BEGIN MORE IF CH 41 = 0= ELSE 0 THEN WHILE +IN REPEAT +IN ;
: (` ['] ( EXECUTE ;
: \ 0 TO LTIB ;
: \` ['] \ EXECUTE ;
: EXIT` 12 OP, ;
: RECURS` LATEST >XT CALL, ;
: LITERA` LIT, ;

: ERR CLOSE SPACE TOKN TYPE ."  ?" CR 0 TO LTIB
   COMPILING? IF SAVEDP TO DP SAVELAT TO LATEST ,<` THEN ;

\ ---------- headers ----------
\ запис [SSSSS LLL][име][SSSSS байта след името]: SSSSS = 2 (xt) по подразбиране, 3 = метод (xt + MTD)
: :`                                  \ :` = ":" при компилация: нов вход в същата дума (пропадане), без ";"
: =H CLOSE ALIGN HERE               \ заглавие с xt = HERE (както =H във VM65)
: =: ( xt -- )  TOKEN? DROP           \ дума с име от входа и адрес xt, SSSSS = 2
: (=:) ( xt -- )                      \ името вече е в WBUF
   WBUF C@ 3 + LATEST SWAP - DUP TO LATEST
   WBUF C@ 16 + OVER C!
   SWAP OVER WBUF C@ + 1+ !
   1+ WBUF 1+ SWAP WBUF C@ CMOVE ;
: DOCON R> @ ;
: SAVEH CLOSE DP TO SAVEDP LATEST TO SAVELAT ;   \ за ERR
: : SAVEH =H >, ;
: MTDN ( n -- ) SAVEH ALIGN TOKEN? DROP           \ името първо (празно -> ABORT без следи)
   LATEST 1- DUP TO LATEST C!  HERE (=:)  8 LATEST +C! >, ;   \ MTD, после [2|L][име][xt] и SSSSS 2 -> 3
: MTD: 0 MTDN ;  : MTD1: 1 MTDN ;  : MTD2: 2 MTDN ;   \ методи с номер 0 / 1 / 2, работят като ":"
: ;` 12 OP, ,<` ;
: CREATE =H ['] DOVAR CALL, ;
: ' WORD DROP FIND-ANY 0= IF ERR 0 THEN ;
: [']` ' LIT, ;
: HEX 16 TO BASE ;
: DECIMAL 10 TO BASE ;
: CELLS 2* ;
\ масиви (както VM65): думата с (WARY е самият масив - данните са клетките след извикването
MTD: (LARY DUP +                 \ ( i -- a )  4-байтови елементи
MTD: (WARY DUP +                 \ ( i -- a )  клетки
MTD: (BARY R> + ;                \ ( i -- a )  байтове; R> = началото на данните, връщането е към извикващия думата
: @EXEC @ >R ;                \ ( a -- )  изпълнява адреса от клетка a
: BL 32 ;

\ ---------- number parsing ----------
\ NUMBER ( a n -- u rest )  rest = 0 -> успех, иначе колко знака остават от първия грешен
\   основа 10 винаги (BASE е само за извеждане); "-" само в началото
\   "#" -> основа = натрупаното 1- 1- 255 AND 1+ 1+ (0# = 256, 2# = 2, 16# = 16), натрупаното = 0; и по средата
\   "$" -> основа 16; основа >= 256 -> всеки знак е цифра = кодът му (#A = 65, #AB = $4142)
\   поне 1 цифра: "#" / "$" не може да е последен; без проверка за препълване
\   основата е в регистъра A (A* = 0 16 +* DROP), низът се чете с C@R+ в TIMES|
: >DIG ( ch -- d | -1 ) 48 - DUP 10 U< IF EXIT THEN
   17 - $FFDF AND DUP 26 U< IF 10 + EXIT THEN DROP -1 ;
: (FAIL) ( acc -- acc rest )  \ R: .. r(U#) cont брояч retT ptr r(DIG) r(FAIL) -> излиза от (U#)
   RDROP RDROP RDROP RDROP R> 1+ RDROP RDROP ;
: (DIG) ( acc ch -- d acc*A | 0 0 )
   A@ $FF00 AND IF SWAP 0 16 +* DROP EXIT THEN
   DUP >DIG DUP A@ U< IF NIP SWAP 0 16 +* DROP EXIT THEN DROP
   DUP 35 = IF DROP 1- 1- 255 AND 1+ 1+ A! 0 0 EXIT THEN
   36 = IF DROP 16 A! 0 0 EXIT THEN (FAIL) ;
: (NUM) ( acc a n -- acc a' ) TIMES| >R C@R+ (DIG) + R> ;
: (U#) ( a n -- u rest ) DUP 0= IF 1+ EXIT THEN
   10 A! >R 0 SWAP R> (NUM)
   OVER IF DROP 0 EXIT THEN            \ натрупано <> 0 -> последният знак е цифра
   1- C@ DUP 35 = SWAP 36 = OR NEGATE ;  \ 0 и последен "#" / "$" -> грешка
: NUMBER ( a n -- u rest ) DUP IF OVER C@ 45 = IF 1- SWAP 1+ SWAP (U#) SWAP NEGATE SWAP EXIT THEN THEN (U#) ;

\ ---------- interpreter ----------
: NUMI TOKN NUMBER IF DROP ERR THEN ;            \ число при интерпретиране
: NUMC TOKN NUMBER IF DROP ERR EXIT THEN LIT, ;    \ число при компилиране
: OPER (WARY NUMI EXECUTE NUMC CALL, ;   \ ( r -- a )  0 число / 1 изпълни / 2 литерал / 3 компилирай
: IREST R> TO LTIB R> TO ETIB ;   \ влиза се само чрез куката от EVAL (R: .. ETIB LTIB)
: EVAL ( a n -- ) ETIB >R LTIB >R ['] IREST >R >TIB   \ входът на R-стека (вместо EVSTK); ";" на (EVAL) се връща в IREST
: (EVAL) BEGIN TOKEN SWAP DROP WHILE FOUND OPER @EXEC REPEAT ;   \ без запазване (QUIT)

\ ---------- macros ----------
MTD: DONIB R> INLINE, ;   \ входът "име`" на макроса; обикновеният вход сочи направо тялото
MTD: DOTXT R> COUNT EVAL ;
: N: CLOSE DP TO SAVEDP LATEST TO SAVELAT HERE 2 + =: +TICK HERE (=:)
   ['] DONIB CALL, >, ;
: M: =H +TICK HERE (=:) ['] DOTXT CALL, 59 ,STR ;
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
: QCMOVU` 2 ESC, ;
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
: MTHD ( xt1..xtn n -- )        \ [методи][xt: основният][данни]; броят не се пази (решение към Е2 / Ж3)
   ALIGN DUP 1- 2* HERE + =:
   ,ALL ;
: NOOP ;
: STORE ! ;
\ CREATOR (Ж3: MAKER / NM: от TCOMP2): строи дефинираща дума от методите
\   xt1 .. xtk k CREATOR ИМЕ ИНИЦ   ->   : ИМЕ ['] xt1 .. ['] xtk k MTHD ИНИЦ ;
\   ИНИЦ = думата, която запълва данните (както "3 MAKER QUAN ," в TCOMP2); без нея = ","
: ,LITS ( xt1..xtk k -- ) ?DUP IF 1- SWAP >R RECURSE R> LIT, THEN ;
: CREATOR ( xt1..xtk k -- ) ['] : EXECUTE DUP >R ,LITS R> LIT, ['] MTHD CALL,
   TOKEN SWAP DROP IF FIND-ANY 0= IF ERR EXIT THEN ELSE ['] , THEN CALL, 12 OP, ,<` ;
' TOGET 1 CREATOR CONST ,                 \ x CONST N
' DOVAR 1 CREATOR VAR ,                   \ x VAR N   (N = адресът на x)
' TOGETX 1 CREATOR DEFER ,                \ xt DEFER N
' TOSET ' TOGET 2 CREATOR VALUE ,
' TOSET ' TOGETX 2 CREATOR VECTOR ,
' SETPOINT ' TOGETX 2 CREATOR POINT ,     \ xt POINT N ; TO N = адресът след TO N
' ATADR ' TOSET ' TOGET 3 CREATOR QUAN ,
' ATADR ' TOSET ' TOGETX 3 CREATOR VQUAN ,
\ масиви (както TCOMP2 / 4TH.SCR): ' (WARY 1 CREATOR WARRAY ARY,   10 WARRAY W   3 W -> адреса на W[3]
: ERASE ( a n -- ) 0
: FILL ( a n b -- ) ROT ROT ?DUP IF >R TUCK C! DUP 1+ R> 1- CMOVE EXIT THEN 2DROP ;   \ CMOVE нагоре размножава байта
: CLARY ( n -- ) DP OVER ERASE ALLOT ;            \ n нулеви байта
: ARY, ( n -- ) DP 2 - EXECUTE DP - CLARY ;     \ размерът = адресът на елемент n минус началото
: MT ( k -- a|0 )               \ адресът на k-тия допълнителен метод = xt-2k, без проверка (както @ и !)
   WORD DROP FIND-ANY 0= IF DROP ERR 0 EXIT THEN
   SWAP 2* - ;
: TO 1 MT ?DUP IF EXECUTE THEN ;
: AT 2 MT ?DUP IF EXECUTE THEN ;
: TO` 1 MT ?DUP IF CALL, THEN ;
: AT` 2 MT ?DUP IF CALL, THEN ;
: IS ' 2 + ! ;
: IS` ' 2 + LIT, ['] STORE CALL, ;

\ ---------- files (host port: write name address to FPORT; read bytes from FBYTE, 0 = EOF) ----------
: FKEY FBYTE @ $FF AND ;
: FOPEN FPORT ! FPORT @ $FF AND 0= ;
: FLINE 0 TO #LB
   BEGIN FKEY ?DUP WHILE
      DUP 10 = IF DROP -1 EXIT THEN
      DUP 13 = IF DROP ELSE #LB 78 < IF LBUF #LB + C! #LB 1+ TO #LB ELSE DROP THEN THEN
   REPEAT #LB 0= 0= ;
: INCLUDE ( a -- ) FOPEN 0= IF ." no file" CR EXIT THEN
   BEGIN FLINE WHILE LBUF #LB EVAL REPEAT ;
: LOAD 80 (WORD) INCLUDE ;   \ името на файла не се реже

\ ---------- interpreter loop ----------
: WORDS LATEST
   BEGIN DUP C@ WHILE DUP DUP C@ 7 AND SWAP 1+ SWAP TYPE SPACE NEXTE REPEAT DROP CR ;
: QUIT BEGIN ACCEPT CR (EVAL) COMPILING? 0= IF ."  ok" THEN CR AGAIN ;
: COLD ,<` DP 2 + LATEST DP @ CMOVE
   ." NIBFORTH on NVM (16 nibble ops)" CR QUIT ;
: (ABORT) ERR QUIT ;
' (ABORT) TO ABORT
