\ ===================================================================
\ NIBFORTH kernel for the NVM (16 nibble ops, 4 per 16-bit cell)
\   dictionary: no links, [SSSSS LLL][name][SSSSS байта: xt, +MTD при 3], name` = immediate
\   macros (N:) = packed nibble bodies, inlined;  M: = text macros via EVAL
\ ===================================================================
\ вход и изход: BIOS ( ay adr -- ay' ) = JSR $F000 / $F004 / $F008 / $F00C с A:Y (както VM65)
$0200 EQU TIB

\ ---------- runtime helpers (plain subroutines) ----------
CODE LIT      QRLDP QRET END-CODE
CODE EXECUTE  QPSH QRET END-CODE
\ методи на думите със стойност [TOSET][xt: TOGET][стойност]:  "X" и "TO X" са по 1 клетка

\ ---------- primitives = nibble macros ----------
N: SWAP`  QPSH QXR QPOP QRET ;
N: OVER`  QPSH QDUP QXR QPOP QRET ;
N: ROT`   QPSH QPSH QXR QPOP QXR QPOP QRET ;   \ >R >R XR R> XR R> = 2 клетки
N: -ROT`  QPSH QXR QPSH QXR QPOP QPOP QRET ;   \ >R XR >R XR R> R> = 2 клетки ( a b c -- c a b )
N: R@`    QPOP QDUP QPSH QRET ;
N: INVERT` QDUP QNND QRET ;
N: AND`   QNND QDUP QNND ;
N: +`     QP2D QDROP ;
N: 1-`    QIFM QRET ;
N: NEG`   1- INVERT ;
N: R2DROP` QRDROP QDROP ;   \ ( x -- ) R: ( a -- ) : maха един R и един D елемент (напр. брояча на FOR-)
N: RSKIP` QRLDP QDROP ;
N: R2SKIP` QRLDP QRLDP NAND QDROP ;
N: @`     QPSH QRLDP QPOP QDROP ;
N: !`     QPSH QRSTP QPOP QDROP ;
N: (DO)`  QPSH QXR QPOP QPSH QPSH QRET ;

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

0 VALUE DP  0 VALUE LATEST                         \ DP и LATEST се задават от nibforth при сглобяване
0 VALUE CELLP  0 VALUE SLOT
0 VALUE ETIB  0 VALUE LTIB  0 VALUE #TIB  0 VALUE SAVEDP  0 VALUE SAVELAT
0 VALUE FE  0 POINT FOUND  0 VALUE TOKA  0 VALUE TOKL   \ FOUND се задава от ,< в COLD

: NIP SWAP DROP ;
: TUCK SWAP OVER ;
: 2DROP DROP DROP ;
: ?DUP DUP IF DUP THEN ;
: NEGATE INVERT 1+ ;
: 0= IF 0 ELSE -1 THEN ;
: = XOR 0= ;
: <> XOR 0= 0= ;
: 0< $8000 AND 0= 0= ;
\ макросите се пишат "N: име` нибъли ;" (компилираща дума с метод DONIB); второто име (интерпретиране, ', EXECUTE) се задава явно = тялото
\ вторите имена на опкодите (за интерпретиране / ' / EXECUTE) = кратки тела
CODE DUP QDUP QRET END-CODE
CODE DROP QDROP QRET END-CODE
CODE NAND QNND QRET END-CODE
CODE XOR QXOR QRET END-CODE
CODE +2/ QP2D QRET END-CODE
CODE 1+ Q1P QRET END-CODE
CODE U< QU< QRET END-CODE
CODE CMOVE QCMOVE QRET END-CODE
CODE CMOVE> QCMOVEU QRET END-CODE
' SWAP` 2 + =: SWAP
' OVER` 2 + =: OVER   ' ROT` 2 + =: ROT   ' -ROT` 2 + =: -ROT   
' INVERT` 2 + =: INVERT   ' AND` 2 + =: AND   
' +` 2 + =: +   ' 1-` 2 + =: 1-   
' NEG` 2 + =: NEG   ' @` 2 + =: @   ' !` 2 + =: !

: < $8000 XOR SWAP $8000 XOR SWAP U< ;
: > SWAP < ;
: ABS DUP 0< IF NEGATE THEN ;
: MIN 2DUP < IF DROP ELSE NIP THEN ;
: MAX 2DUP < IF NIP ELSE DROP THEN ;
: 2* DUP + ;
: U2/ 0 +2/ NIP ;
: +! DUP >R @ + R> ! ;
: C! >R C!R+ RDROP ;                 \ ( b a -- )
0 VAR TBUF 128 CLARY                 \ буфер за токена (ограничение 128)
\ грешки (както VM65): (R. взима вградения низ след извикването; f <> 0 -> ERROR (съобщение + рестарт)
0 VECTOR ERRV                        \ ( a n -- ) печата съобщението
MTD: (R. ( f -- ) C@R+ SWAP IF R> SWAP   \ R = низът: C@R+ = дължината, R -> знаците
: ERROR ( a n -- ) COMPILING? IF SAVEDP TO DP SAVELAT TO LATEST THEN
   ERRV FORTH THEN R> + 1+ -2 AND >R ;   \ FORTH: R- и D-стекът са кръгови; без грешка -> връщане след низа
: ABORT?Z 0=                         \ ( n -- )  n = 0 -> грешка
: ABORT? (R. ," ?" ;                 \ ( f -- )  f <> 0 -> грешка "?"
MTD: ?SKIP DUP IF EXIT THEN RSKIP ;   \ ( f -- f )  f = 0: прескача следващата клетка на извикващия (SKIP? във VM65)
MTD: RHOOK @R+ XR >R ;               \ xt-то след извикването се изпълнява при края на думата (кука)
MTD: DROP| EX DROP ;
\ обхват (VM65): (<=.<? ( x -- f ) и (D<=.<? ( x -- x f ) с две клетки A B след извикването: A <= x < B
MTD: (D<=.<? DUP
MTD: (<=.<? @R+ @R+
: WITHIN ( x lo hi -- f ) OVER - >R - R> U< ;                 \ остатъкът на извикващия се изпълнява, после DROP (CMD_BIBL)
: BL 32 ;
: PARSE ( char -- adr len )          \ PARS (машинен код); остатъкът е новият LTIB
   ETIB LTIB - LTIB (PARS) TO LTIB  2DUP TO TOKL TO TOKA ;   \ TOKA/TOKL = целият токен (за числата)
\ една верига (както CMD_BIBL): TOKEN вика кода след THEN, после продължава в DUPC@ -> C@
: TOKEN? RHOOK ABORT?Z              \ ( -- wbuf )  празно име -> грешка
: TOKEN CALL                         \ ( -- wbuf len )
: DUPC@ DUP
: C@ >R C@R+ RDROP EXIT
   THEN BL
: WORD ( char -- wbuf ) 7            \ имената са до 7 знака
: PARS< ( char limit -- wbuf )       \ ограничен токен в TBUF
   >R PARSE R> MIN TBUF
: S>"! ( src len dst -- dst )        \ MAKESTR: [len][знаци]["`" 0]
   DUP >R >R DUP C!R+ XR R> CMOVE R> DROP| 96 A@   \ A = след името (от CMOVE)
: !+ ( w a -- a+2 ) >R !R+ R> ;
: TOKN ( -- a n ) TOKA TOKL ;        \ целият последен токен (TBUF е отрязан до 7)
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
: MEMW= ( a1 a2 n -- a|0 ) 2*     \ сравнява n клетки
: MEMC= ( a1 a2 n -- a|0 ) (MEM= A@ ;   \ машинен (MEM=: 0 при равенство, иначе адресът в a2 на първата разлика
: MOVEW ( src dst n -- )  2* CMOVE ;

\ ---------- I/O ----------
: BEMIT ( c -- ) $F000 BIOS DROP ;
' BEMIT VECTOR EMIT
: BKEY ( -- c ) BEGIN 0 $F004 BIOS DUP $FF00 AND UNTIL $FF AND ;   \ A <> 0 -> има знак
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
: ACCE ( a n -- a len ) >R 0 TO #TIB
   BEGIN BKEY DUP 13 = OVER 10 = OR 0=
   WHILE
      DUP 8 = OVER 127 = OR
      IF DROP #TIB IF #TIB 1- TO #TIB 8 BEMIT 32 BEMIT 8 BEMIT THEN
      ELSE #TIB R@ <
         IF DUP BEMIT OVER #TIB + C! #TIB 1+ TO #TIB ELSE DROP THEN
      THEN
   REPEAT DROP RDROP #TIB SPACE ;     \ без CR: изходът е на същия ред
' ACCE VECTOR ACCEPT
: MORE LTIB ;
: CH ETIB LTIB - C@ ;
: +IN LTIB IF LTIB 1- TO LTIB THEN ;   \ следващият знак
: INCB >R C@R+ 1+ C!R- RDROP ;   \ INCB ( a -- ) memb[a]++
: DECB >R C@R+ 1- C!R- RDROP ;   \ DECB ( a -- ) memb[a]--

\ ---------- dictionary search (exact name; 16-bit compare) ----------
: >XT DUP C@ 7 AND + 1+ @ ;
: NEXTE DUP C@ DUP 7 AND SWAP 8 U/MOD NIP + 1+ + ;   \ 1 + LLL + SSSSS
: ,<` TO FOUND                 \ интерпретатор: FOUND := FIND (кодът веднага след това)
: FIND ( s -- xt 1 | 0 ) LATEST (FIND) IF TO FE A@ @ 1 ELSE DROP 0 THEN ;   \ A = след името = xt

\ ---------- режим без STATE (както VM65): FOUND = FIND (интерпретиране) или FINDC (компилиране) ----------
\   FIND  ( s -- xt 1 | 0 )                 0 = число,   1 = изпълни
\   FINDC ( s -- xt 1 | 2 | xt 3 )  първо "име`" -> 1;  после "име": 3 = компилирай извикване, 2 = литерал
: >, TO FOUND                  \ компилатор: FOUND := FINDC (кодът веднага след това)
: FINDC DUP >R DUP >R C@R+ 1+ C!R- FIND R> DECB   \ "име`" (дължина +1 на място), после връщане
   IF RDROP 1 EXIT THEN R> FIND 1+ 1+ ;  \ 0 -> 2 (литерал), 1 -> 3 (извикване)
: COMPILING? ['] FOUND 2 + @ ['] FINDC = ;

\ ---------- compiler ----------
0 VALUE HOFS                 \ отместване: адрес в целта = адрес в паметта + HOFS (за ХКОМП)
: HERE DP HOFS + ;           \ целевият адрес (xt в заглавията); DP = където се пише
: ALLOT DP + TO DP ;
: , DP ! 2 ALLOT ;
: C, DP C! 1 ALLOT ;
: ALIGNED ( a -- a' ) 1+ -2 AND ;
: CLOSE 0 TO CELLP                   \ всяка нова клетка код започва на четен адрес (след C, и низове)
: ALIGN HERE 1 AND IF $EA C, THEN ;  \ запълване с NOP на 6502 ($EA)
: OPEN DP TO CELLP 1 , 3 TO SLOT ;
: WT DUP 3 = IF DROP 4096 EXIT THEN DUP 2 = IF DROP 256 EXIT THEN 1 = IF 16 ELSE 1 THEN ;
: OP, CELLP 0= IF OPEN THEN
   SLOT 0= IF DUP 1 AND IF CLOSE OPEN THEN THEN
   DUP SLOT WT * CELLP @ OR CELLP !
   SLOT 1- TO SLOT
   DUP 4 = OVER 8 = OR SLOT 0< OR SWAP 12 = OR IF CLOSE THEN ;
: CALL, CLOSE , ;
: 0LIT, 6 OP, 6 OP, 5 OP, ;          \ 0 = DUP DUP XOR (3 нибъла)
: LIT, ( x -- ) DUP 0= IF DROP 0LIT, EXIT THEN
   DUP 1+ 0= IF CELLP 0= SLOT 3 = OR IF DROP 0LIT, 8 OP, EXIT THEN THEN   \ -1 на границата = 1 клетка
   ['] LIT CALL, , ;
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
: ?FAR ( off -- off ) DUP 2048 + 4096 U< ABORT?Z ;   \ преходът е 12 бита: -2048..2046
: PATCH $0FFE AND 1+ OVER @ $F000 AND + DUP 1 = IF DROP $6201 THEN SWAP ! ;   \ преход +0 ($0001 = машинен код) -> DUP DROP
: THEN` CLOSE DUP @ 1 AND IF DP OVER - 2 - ?FAR PATCH EXIT THEN HERE   \ клетка 0 = CALL`: пише се на маркера (DP), стойността е целевият адрес
: SWAP! SWAP ! ;
: <BR CLOSE SWAP DP 2 + - ?FAR $0FFE AND OR 1 OR , ;
: IF` CLOSE DP $4001 , ;
: -IF` 14 OP, CLOSE DP $8001 , ;   \ 1+ IF- : блокът е при x < 0, x остава на стека
: CALL` CLOSE DP 0 , ;               \ CALL` .. THEN` = извикване напред (THEN` записва HERE на маркера)
: ELSE` CLOSE DP $0001 , SWAP THEN` ;
: BEGIN` CLOSE DP ;
: FOR-` CLOSE DP $0001 , DP SWAP ;  \ N FOR- .. NEXT- = точно N пъти, броячът е на D-стека (IF-)
: UNTIL` $4000 <BR ;
: NEXT-` THEN` $8000 <BR ;
: AGAIN` $0000 <BR ;
\ CASE` .. n OF` .. ENDOF` .. CASE;`   (CASE; = ENDCASE, имената са до 7 знака)
\   OF`: OVER XOR, при равенство IF прескача скока към следващото OF и DROP-ва селектора
: CASE` 0 ;
: OF` ['] OVER 2 + INLINE, 5 OP, CLOSE $4003 , DP $0001 , 2 OP, ;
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


\ ---------- headers ----------
\ запис [SSSSS LLL][име][SSSSS байта след името]: SSSSS = 2 (xt) по подразбиране, 3 = метод (xt + MTD)
: :`                                  \ :` = ":" при компилация: нов вход в същата дума (пропадане), без ";"
: =H CLOSE ALIGN HERE               \ заглавие с xt = HERE (както =H във VM65)
: =: ( xt -- )  TOKEN? DROP           \ дума с име от входа и адрес xt, SSSSS = 2
: (=:) ( xt -- )                      \ името вече е в TBUF
   TBUF C@ 3 + LATEST SWAP - DUP TO LATEST
   TBUF C@ 16 + OVER C!
   SWAP OVER TBUF C@ + 1+ !
   1+ TBUF 1+ SWAP TBUF C@ CMOVE ;
: DOCON R> @ ;
: SAVEH CLOSE DP TO SAVEDP LATEST TO SAVELAT ;   \ за ERROR
: : SAVEH =H >, ;
: =M ( n xt -- ) TOKEN? DROP SWAP             \ запис [3|L][име][xt][n]; името първо (празно -> грешка без следи)
   LATEST 1- DUP TO LATEST C!  (=:)  8 LATEST +C! ;   \ байт n, после [2|L][име][xt] и SSSSS 2 -> 3
: MTDN ( n -- ) SAVEH ALIGN HERE =M >, ;
: MTD@ ( -- n ) FE DUP C@ 7 AND + 3 + C@ ;   \ байтът MTD на току-що намерената дума
: MTD> ( -- xt ) SAVEH ALIGN HERE >, ;   \ безименен метод: xt на стека, компилира до ; или ,<
: MTD: 0 MTDN ;  : MTD1: 1 MTDN ;  : MTD2: 2 MTDN ;   \ методи с номер 0 / 1 / 2, работят като ":"
: ;` 12 OP, ,<` ;
: CREATE =H ['] DOVAR CALL, ;
: ' TOKEN? FIND ABORT?Z ;
: [']` ' LIT, ;
: CELLS 2* ;
\ масиви (както VM65): думата с (WARY е самият масив - данните са клетките след извикването
MTD: (LARY DUP +                 \ ( i -- a )  4-байтови елементи
MTD: (WARY DUP +                 \ ( i -- a )  клетки
MTD: (BARY R> + ;                \ ( i -- a )  байтове; R> = началото на данните, връщането е към извикващия думата
: @EXEC @ >R ;                \ ( a -- )  изпълнява адреса от клетка a


\ ---------- number parsing ----------
\ NUMBER ( a n -- u rest )  rest = 0 -> успех, иначе колко знака остават от първия грешен
\   основа 10 винаги (BASE е само за извеждане); "-" само в началото
\   "#" -> основа = натрупаното 1- 1- 255 AND 1+ 1+ (0# = 256, 2# = 2, 16# = 16), натрупаното = 0; и по средата
\   "$" -> основа 16; основа >= 256 -> всеки знак е цифра = кодът му (#A = 65, #AB = $4142)
\   поне 1 цифра: "#" / "$" не може да е последен; без проверка за препълване
\   основата е в регистъра A (A* = 0 16 +* DROP), низът се чете с C@R+ в TIMES|
: DIGT (BARY   \ номерата на знаците $30..$7A (CP1251): 0..9 A..Z a..z = 1..62, другите 0
   1 2 3 4 5 6 7 8 9 10 0 0 0 0 0 0 0 11 12 13 14 15 16 17 18
   19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 0 0 0 0 0 0 37
   38 39 40 41 42 43 44 45 46 47 48 49 50 51 52 53 54 55 56 57 58 59 60 61 62 ;
: >DIG ( ch -- d | -1 )                 \ 0..9 A..Z a..z А..я = 0..125
   DUP $C0 U< IF (D<=.<? $30 $7B IF $30 - DIGT C@ 1- EXIT THEN DROP -1 EXIT THEN
   130 - ;                              \ А..я ($C0..$FF) = 62..125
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
: NUMI TOKN NUMBER ABORT? ;            \ число при интерпретиране
: NUMC TOKN NUMBER ABORT? LIT, ;    \ число при компилиране
: OPER (WARY NUMI EXECUTE NUMC CALL, ;   \ ( r -- a )  0 число / 1 изпълни / 2 литерал / 3 компилирай
: IREST R> TO LTIB R> TO ETIB ;   \ влиза се само чрез куката от EVAL (R: .. ETIB LTIB)
: EVAL ( a n -- ) ETIB >R LTIB >R ['] IREST >R >TIB   \ входът на R-стека (вместо EVSTK); ";" на (EVAL) се връща в IREST
: (EVAL) BEGIN TOKEN WHILE FOUND OPER @EXEC REPEAT DROP ;

\ ---------- macros ----------
MTD: DONIB R> INLINE, ;   \ входът "име`" на макроса; обикновеният вход сочи направо тялото
MTD: DOTXT R> COUNT EVAL ;
: N: SAVEH =H ['] DONIB CALL, >, ;   \ N: ИМЕ` тяло ;  (името е както е написано); второ име: ' ИМЕ` 2 + =: ИМЕ
: M: =H ['] DOTXT CALL, 59 ,STR ;        \ M: ИМЕ` текст ;  (името е както е написано)
M: TWICE` CALL THEN ;                 \ остатъкът на думата се изпълнява два пъти (CMD_BIBL)
: (OP ( -- ) MTD@ DUP 16 < IF OP, EXIT THEN 16 - ESC, ;   \ 0-15 основни, 16-31 разширени
: OPCODE ( n -- ) ['] (OP =M ;   \ n OPCODE ИМЕ` : опкод-дума, номерът е в байта MTD
0 OPCODE (>`
1 OPCODE +2/`
2 OPCODE DROP`
3 OPCODE NAND`
4 OPCODE (IF`
5 OPCODE XOR`
6 OPCODE DUP`
7 OPCODE R>`
8 OPCODE (IF-`
9 OPCODE !R+`
10 OPCODE >R`
11 OPCODE @R+`
12 OPCODE (X`
13 OPCODE XR`
14 OPCODE 1+`
15 OPCODE RDROP`
16 OPCODE (PARS)`
17 OPCODE (MEM=`
18 OPCODE CMOVE>`
19 OPCODE CMOVE`
20 OPCODE A@`
21 OPCODE A!`
22 OPCODE EX`
23 OPCODE U<`
24 OPCODE (FIND)`
25 OPCODE C!R-`
26 OPCODE K`
27 OPCODE C!R+`
28 OPCODE C@R+`
29 OPCODE +*`
30 OPCODE !R-`
31 OPCODE -/`

\ ---------- words with 1, 2 or 3 methods:  [ATMTD][TOMTD][xt: GETMTD][PFA] ----------
: ,ALL ?DUP IF 1- SWAP >R RECURSE R> , THEN ;
: MTHD ( xt1..xtn n -- )        \ [методи][xt: основният][данни]; броят не се пази (решение към Е2 / Ж3)
   ALIGN DUP 1- 2* HERE + =:
   ,ALL ;
: NOOP ;
: STORE ! ;
\ CREATOR (Ж3: MAKER / NM: от TCOMP2): строи дефинираща дума от методите
\   xt1 .. xtk k CREATOR ИМЕ ИНИЦ   ->   : ИМЕ ['] xt1 .. ['] xtk k MTHD ИНИЦ ALIGN ;
\   ИНИЦ = думата, която запълва данните (както "3 MAKER QUAN ," в TCOMP2); без нея = ","
: ,LITS ( xt1..xtk k -- ) ?DUP IF 1- SWAP >R RECURSE R> LIT, THEN ;
: CREATOR ( xt1..xtk k -- ) ['] : EXECUTE DUP >R ,LITS R> LIT, ['] MTHD CALL,
   TOKEN IF FIND ABORT?Z ELSE DROP ['] , THEN CALL, ['] ALIGN CALL, 12 OP, ,<` ;   \ накрая ALIGN (след C, и др.)
' TOGET 1 CREATOR CONST ,                 \ x CONST N
' DOVAR 1 CREATOR VAR ,                   \ x VAR N   (N = адресът на x)
' TOGETX 1 CREATOR DEFER ,                \ xt DEFER N
' TOSET ' TOGET 2 CREATOR VALUE ,
' TOSET ' TOGETX 2 CREATOR VECTOR ,
' SETPOINT ' TOGETX 2 CREATOR POINT ,     \ xt POINT N ; TO N = адресът след TO N
' ATADR ' TOSET ' TOGET 3 CREATOR QUAN ,
' ATADR ' TOSET ' TOGETX 3 CREATOR VQUAN ,
MTD> @R+ RDROP                       \ методът на BASED: числото след извикването, пада в BASE!
: BASE! ( n -- ) 1- 1- 255 AND 1+ 1+ ,<   \ 0 -> 256; без RET: пада в метода TO на BASE
10 VALUE BASE
1 CREATOR BASED
16 BASED HEX   10 BASED DECIMAL
\ масиви (както TCOMP2 / 4TH.SCR): ' (WARY 1 CREATOR WARRAY ARY,   10 WARRAY W   3 W -> адреса на W[3]
: ERASE ( a n -- ) 0
: FILL ( a n b -- ) -ROT ?DUP IF >R TUCK C! DUP 1+ R> 1- CMOVE EXIT THEN 2DROP ;   \ CMOVE нагоре размножава байта
: CLARY ( n -- ) DP OVER ERASE ALLOT ;            \ n нулеви байта
: ARY, ( n -- ) DP 2 - EXECUTE DP - CLARY ;     \ размерът = адресът на елемент n минус началото
: MT ( k -- a|0 )               \ адресът на k-тия допълнителен метод = xt-2k, без проверка (както @ и !)
   TOKEN? FIND ABORT?Z SWAP 2* - ;
: TO 1 MT ?DUP IF EXECUTE THEN ;
: AT 2 MT ?DUP IF EXECUTE THEN ;
: TO` 1 MT ?DUP IF CALL, THEN ;
: AT` 2 MT ?DUP IF CALL, THEN ;
: IS ' 2 + ! ;
: IS` ' 2 + LIT, ['] STORE CALL, ;

\ ---------- files (BIOS: $F008 = отваряне на файл, $F00C = ред от файла в $200, както BINCLUDE / BACCEPT във VM65) ----------
: FOPEN ( name -- f ) $F008 BIOS 0= ;                    \ 0 = затваря всички файлове
: FACCEPT ( a n -- a len|-1 ) $F00C BIOS ;          \ редът е в $200; управляващите знаци -> интервал; -1 = край
: LOAD BL 80 PARS<                                       \ LOAD ИМЕ (името не се реже) - пада в INCLUDE
: INCLUDE ( name -- ) FOPEN 0= (R. ," no file"           \ отделен цикъл: ред до 256 байта в буфера на ACCEPT, EVAL, без OK и ехо
   BEGIN $200 $100 FACCEPT DUP 1+ WHILE EVAL REPEAT 2DROP
   0 TO LTIB ;                                            \ буферът е презаписан: останалото от реда с INCLUDE отпада

\ ---------- interpreter loop ----------
: WORDS LATEST
   BEGIN DUP C@ WHILE DUP DUP C@ 7 AND SWAP 1+ SWAP TYPE SPACE NEXTE REPEAT DROP CR ;
: OK ."  Ok" CR ." VM> " ;
' OK VECTOR vOK
: (INIT) CLOSE DECIMAL ,<` 0 FOPEN DROP ;   \ при грешка всички файлове се затварят      \ при старт и след грешка
' (INIT) VECTOR vINIT
: FORTH vINIT BEGIN $200 $100 ACCEPT EVAL vOK AGAIN ;
: COLD ,<` DP 2 + LATEST DP @ CMOVE
   ." NIBFORTH on NVM (16 nibble ops)" CR FORTH ;
: CODE>` CLOSE $6655 , ,<` ;   \ токен $6655 = DUP DUP XOR IF (IF в слот 0): VM-ът скача към машинния код след клетката
' TOBIOS =: BIOS                   \ BIOS ( ay adr -- ay' ) : JSR adr с A:Y = ay (в VM-а: tobios)
: (ERRV) ( a n -- ) SPACE TOKN TYPE SPACE TYPE CR ." VM> " ;
' (ERRV) TO ERRV
